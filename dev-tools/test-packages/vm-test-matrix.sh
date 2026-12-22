#!/bin/bash
# Copyright (C) 2015, Wazuh Inc.
#
# This program is free software; you can redistribute it
# and/or modify it under the terms of the GNU General Public
# License (version 2) as published by the FSF - Free Software
# Foundation.
#
# Runs a matrix of install / start / credentials / certificates / removal cases against a built
# wazuh-dashboard package on a disposable VM, and prints a summary. Works on Debian-based (.deb)
# and RPM-based (.rpm) hosts: the family is taken from the package extension.
#
# Case IDs say what they need:
#   Dnn  dashboard only (--dashboard; D19/D20 also need --dashboard-previous).
#   Fnn  FULL setup: the dashboard with wazuh-indexer and wazuh-manager (--manager and --indexer),
#        installed in different orders. Only the dashboard's behaviour is asserted; what the
#        indexer and the manager do is recorded as [INFO]. With only --dashboard, no F case runs.
#
# Without the sibling packages, the cases stand in for them: they publish credentials.env and
# ca.pem in /etc/wazuh-indexer/export and /etc/wazuh-manager/export, as the indexer and the
# manager do.
#
# THE HOST IS WIPED AFTER EVERY CASE: the packages are purged and /etc/wazuh-dashboard,
# /usr/share/wazuh-dashboard, the peers' export/ directories, /etc/wazuh and the wazuh-dashboard
# user are removed -- and, when their packages were given, everything of wazuh-manager and
# wazuh-indexer. Run it only on a throwaway VM.
#
# Usage:
#   sudo ./vm-test-matrix.sh --dashboard <wazuh-dashboard.deb|.rpm> [options]
#   sudo ./vm-test-matrix.sh --dashboard <file> --manager <file> --indexer <file> [options]
#   sudo ./vm-test-matrix.sh --clean-only [--dashboard <file>] [--manager <file> --indexer <file>] [--force]
#
# Options:
#   --dashboard <file>    Dashboard package under test (required unless --list or --clean-only).
#   --dashboard-previous <file>
#                         Older 5.x dashboard package of the same family; enables the upgrade cases.
#   --manager <file>      wazuh-manager package; with --indexer, enables the FULL (F) cases.
#   --indexer <file>      wazuh-indexer package; with --manager, enables the FULL (F) cases.
#   --cases <ids>         Comma-separated case IDs to run (default: all), e.g. D01,F03.
#   --list                List the cases and exit.
#   --clean-only          Only wipe the host (the same cleanup every case ends with) and exit; no
#                         case runs. The family is taken from the packages when given, else from
#                         the host's package manager. wazuh-manager and wazuh-indexer are purged
#                         too only with --manager / --indexer (the files are not read) or --force.
#   --log-dir <dir>       Where per-case logs and the summary go (default: ./vm-test-results-<ts>).
#   --start-timeout <s>   Seconds to wait for the service to become active / serve TLS (default 180).
#   --skip-tls            Do not check that the dashboard serves its certificate over HTTPS.
#   --verbose             Also print each case's log to the console.
#   --force               Run even when wazuh-indexer or wazuh-manager is installed although
#                         their packages were not given; they are purged with everything else.
#
# Exit status: 0 when no case failed, 1 otherwise, 2 on a usage or pre-flight error.

set -uo pipefail

readonly NAME="wazuh-dashboard"
readonly INSTALL_DIR="/usr/share/${NAME}"
readonly CONFIG_DIR="/etc/${NAME}"
readonly CERTS_DIR="${CONFIG_DIR}/certs"
readonly CONFIG_FILE="${CONFIG_DIR}/opensearch_dashboards.yml"
readonly RESOLVER="${INSTALL_DIR}/bin/resolve-credentials"
readonly KEYSTORE_BIN="${INSTALL_DIR}/bin/opensearch-dashboards-keystore"
readonly LOCAL_ENV="${CONFIG_DIR}/local.env"
readonly CA_DIR="${CONFIG_DIR}/ca"
readonly EXPORT_DIR="${CONFIG_DIR}/export"
readonly CA_MINT_MARKER=".wazuh-dashboard-bootstrap-ca"
readonly INDEXER_CA_FILE="${CERTS_DIR}/indexer-ca.pem"
# What the indexer and the manager publish for their peers.
readonly INDEXER_EXPORT="/etc/wazuh-indexer/export"
readonly MANAGER_EXPORT="/etc/wazuh-manager/export"
# The pre-5.0 shared directory: no package of this build may create it.
readonly LEGACY_WAZUH_DIR="/etc/wazuh"
# Both packages ship the unit's environment file here; the unit also reads /etc/sysconfig.
readonly ENV_FILE="/etc/default/${NAME}"

# Keeps the certificate detail in the install output, which the cases assert on.
export WAZUH_DASHBOARD_VERBOSE=1

readonly KIBANA_PASS="TestKibana1Password"
readonly WUI_PASS="TestWui1Password"

DASHBOARD_PKG=""
DASHBOARD_PREV_PKG=""
MANAGER_PKG=""
INDEXER_PKG=""
# 1 when cleanup may purge wazuh-manager / wazuh-indexer too: their packages were given, or --force.
SIBLINGS_MANAGED=0
CASE_STARTED=0
SELECTED=""
LIST_ONLY=0
CLEAN_ONLY=0
LOG_DIR=""
START_TIMEOUT=180
SKIP_TLS=0
VERBOSE=0
FORCE=0
FAMILY=""

# -----------------------------------------------------------------------------------------
# Case registry: ID | title | function | needs (dashboard, dashboard-previous or full)
# -----------------------------------------------------------------------------------------

CASES=(
  "D01|Fresh install on an empty host|case_fresh_install|dashboard"
  "D02|Start without credentials is refused|case_start_without_credentials|dashboard"
  "D03|Peers' exports published before install|case_credentials_before_install|dashboard"
  "D04|Credentials added after install|case_credentials_after_install|dashboard"
  "D05|Credentials from the unit environment (aliases)|case_credentials_env_aliases|dashboard"
  "D06|Environment wins over the peers' exports|case_env_beats_file|dashboard"
  "D07|Values the keystore would not store verbatim|case_invalid_values|dashboard"
  "D08|Refused local.env (bad mode)|case_refused_credentials_file|dashboard"
  "D09|A peer's changed export replaces the stored password on restart|case_keystore_wins|dashboard"
  "D10|Password configured in opensearch_dashboards.yml|case_yml_password|dashboard"
  "D11|Operator-staged dashboard CA with key is reused|case_existing_ca|dashboard"
  "D12|Operator-staged CA without its key|case_anchor_only_ca|dashboard"
  "D13|Operator-supplied certificate pair is kept|case_operator_pair|dashboard"
  "D14|Partial certificate pair is refused|case_partial_pair|dashboard"
  "D15|Custom SANs|case_custom_sans|dashboard"
  "D16|resolve-credentials --clear|case_clear|dashboard"
  "D17|Package removal / purge cleans the host|case_remove|dashboard"
  "D18|Reinstall after removal starts|case_reinstall|dashboard"
  "D19|Upgrade while running|case_upgrade_running|dashboard-previous"
  "D20|Upgrade while stopped|case_upgrade_stopped|dashboard-previous"
  "D21|No wazuh_core default host: wazuh-internal-client not needed|case_no_wazuh_host|dashboard"
  "D22|--clear refuses a certs/ symlink|case_clear_symlinked_certs|dashboard"
  "D23|Service-user children: no terminal, no root environment|case_children_isolated|dashboard"
  "D24|Declared dependencies, package scripts and payload|case_declared_dependencies|dashboard"
  "D25|Session cookie password is generated once and never rotated|case_cookie_password_stable|dashboard"
  "D26|Session cookie password configured in opensearch_dashboards.yml|case_yml_cookie_password|dashboard"
  "D27|Upgrade keeps a changed node.options|case_upgrade_keeps_node_options|dashboard-previous"
  "F01|Install order: indexer, manager, dashboard|case_order_imd|full"
  "F02|Install order: indexer, dashboard, manager|case_order_idm|full"
  "F03|Install order: manager, indexer, dashboard|case_order_mid|full"
  "F04|Install order: manager, dashboard, indexer|case_order_mdi|full"
  "F05|Install order: dashboard, indexer, manager|case_order_dim|full"
  "F06|Install order: dashboard, manager, indexer|case_order_dmi|full"
  "F07|Dashboard purge with the manager and indexer left|case_full_remove|full"
  "F08|Dashboard reinstall with the manager and indexer|case_full_reinstall|full"
)

# -----------------------------------------------------------------------------------------
# Output and assertions
# -----------------------------------------------------------------------------------------

info() { echo "  [INFO] $*"; }
step() { echo; echo "==> $*"; }

# check <description> <command...>: runs the command; a failure aborts the case (set -e).
check() {
  local desc="$1"
  shift
  if "$@"; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc}"
    return 1
  fi
}

# check_not <description> <command...>: the command must fail.
check_not() {
  local desc="$1"
  shift
  if "$@"; then
    echo "  [FAIL] ${desc}"
    return 1
  else
    echo "  [PASS] ${desc}"
  fi
}

contains() { grep -qF -- "$2" <<<"$1"; }
perm_is() { [ "$(stat -c '%U:%G:%a' "$1" 2>/dev/null)" = "$2" ]; }
# The configuration directory is root's; the service reads it through its group.
check_config_dir_ownership() {
  check "${CONFIG_DIR} is root:${NAME} 750" perm_is "${CONFIG_DIR}" "root:${NAME}:750"
  local f
  for f in opensearch_dashboards.yml node.options opensearch_dashboards.keystore; do
    check "${f} is root:${NAME} 640" perm_is "${CONFIG_DIR}/${f}" "root:${NAME}:640"
  done
  check "certs/ is root:${NAME} 750" perm_is "${CERTS_DIR}" "root:${NAME}:750"
}
absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
same_file() { cmp -s "$1" "$2"; }
fingerprint() { openssl x509 -in "$1" -noout -fingerprint -sha256 2>/dev/null; }
sha() { sha256sum "$1" | awk '{print $1}'; }

# -----------------------------------------------------------------------------------------
# Package family driver
# -----------------------------------------------------------------------------------------

pkg_manager_rpm() {
  if command -v dnf >/dev/null 2>&1; then echo dnf
  elif command -v yum >/dev/null 2>&1; then echo yum
  else echo rpm
  fi
}

# Installs the package file $1. Output goes to ${WORK}/install.out and to the log.
pkg_install() {
  local rc=0
  case "${FAMILY}" in
    deb) dpkg -i "$1" >"${WORK}/install.out" 2>&1 || rc=$? ;;
    rpm) rpm -ivh "$1" >"${WORK}/install.out" 2>&1 || rc=$? ;;
  esac
  cat "${WORK}/install.out"
  return "${rc}"
}

pkg_upgrade() {
  local rc=0
  case "${FAMILY}" in
    deb) dpkg -i "$1" >"${WORK}/install.out" 2>&1 || rc=$? ;;
    rpm) rpm -Uvh "$1" >"${WORK}/install.out" 2>&1 || rc=$? ;;
  esac
  cat "${WORK}/install.out"
  return "${rc}"
}

pkg_remove() {
  case "${FAMILY}" in
    deb) DEBIAN_FRONTEND=noninteractive apt-get purge -y "${NAME}" ;;
    rpm)
      local pm
      pm=$(pkg_manager_rpm)
      if [ "${pm}" = rpm ]; then rpm -e "${NAME}"; else "${pm}" remove -y "${NAME}"; fi
      ;;
  esac
}

# Installed, or (deb) removed with its configuration files still on the host.
pkg_present() {
  case "${FAMILY}" in
    deb)
      local status
      status=$(dpkg-query -W -f='${db:Status-Status}' "${NAME}" 2>/dev/null) || return 1
      [ -n "${status}" ] && [ "${status}" != "not-installed" ]
      ;;
    rpm) rpm -q --quiet "${NAME}" ;;
  esac
}

pkg_installed() {
  case "${FAMILY}" in
    deb) dpkg-query -W -f='${Status}' "${NAME}" 2>/dev/null | grep -q "install ok installed" ;;
    rpm) rpm -q --quiet "${NAME}" ;;
  esac
}

pkg_installed_version() {
  case "${FAMILY}" in
    deb) dpkg-query -W -f='${Version}' "${NAME}" 2>/dev/null ;;
    rpm) rpm -q --qf '%{VERSION}-%{RELEASE}' "${NAME}" 2>/dev/null ;;
  esac
}

pkg_file_version() {
  case "${FAMILY}" in
    deb) dpkg-deb -f "$1" Version 2>/dev/null ;;
    rpm) rpm -qp --qf '%{VERSION}-%{RELEASE}' "$1" 2>/dev/null ;;
  esac
}

# The same operations for any package name (the siblings), $1 the package name.
pkgname_present() {
  case "${FAMILY}" in
    deb)
      local status
      status=$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) || return 1
      [ -n "${status}" ] && [ "${status}" != "not-installed" ]
      ;;
    rpm) rpm -q --quiet "$1" ;;
  esac
}

pkgname_remove() {
  case "${FAMILY}" in
    deb) DEBIAN_FRONTEND=noninteractive apt-get purge -y "$1" ;;
    rpm)
      local pm
      pm=$(pkg_manager_rpm)
      if [ "${pm}" = rpm ]; then rpm -e "$1"; else "${pm}" remove -y "$1"; fi
      ;;
  esac
}

sibling_installed() {
  local sibling
  for sibling in wazuh-indexer wazuh-manager; do
    case "${FAMILY}" in
      deb) dpkg-query -W -f='${Status}' "${sibling}" 2>/dev/null | grep -q "installed" && return 0 ;;
      rpm) rpm -q --quiet "${sibling}" && return 0 ;;
    esac
  done
  return 1
}

# -----------------------------------------------------------------------------------------
# Service, keystore and resolver helpers
# -----------------------------------------------------------------------------------------

svc_start() {
  systemctl daemon-reload
  timeout 120 systemctl start "${NAME}"
}

# Restart=always keeps retrying a failed start, and StartLimitBurst then blocks the next one:
# stop it and clear the rate limit.
svc_stop() {
  systemctl stop "${NAME}" >/dev/null 2>&1 || true
  systemctl reset-failed "${NAME}" >/dev/null 2>&1 || true
}

svc_start_refused() {
  if svc_start; then
    svc_stop
    return 1
  fi
  svc_stop
  return 0
}

# Active, and still active with no restart after a settle period.
wait_active() {
  local deadline=$((SECONDS + START_TIMEOUT)) restarts
  until [ "$(systemctl is-active "${NAME}" 2>/dev/null)" = active ]; do
    [ "${SECONDS}" -lt "${deadline}" ] || return 1
    sleep 2
  done
  restarts=$(systemctl show -p NRestarts --value "${NAME}" 2>/dev/null || echo 0)
  sleep 10
  [ "$(systemctl is-active "${NAME}" 2>/dev/null)" = active ] &&
    [ "$(systemctl show -p NRestarts --value "${NAME}" 2>/dev/null || echo 0)" = "${restarts}" ]
}

server_port() {
  local port
  port=$(awk -F: '/^server\.port:/ { gsub(/[ \t'"'"'"]/, "", $2); print $2 }' "${CONFIG_FILE}" 2>/dev/null)
  echo "${port:-443}"
}

# The dashboard serves HTTPS with certs/dashboard.pem (it listens even without an indexer).
wait_tls() {
  local deadline=$((SECONDS + START_TIMEOUT)) port expected served
  port=$(server_port)
  expected=$(fingerprint "${CERTS_DIR}/dashboard.pem")
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    served=$(openssl s_client -connect "127.0.0.1:${port}" -servername localhost </dev/null 2>/dev/null |
      openssl x509 -noout -fingerprint -sha256 2>/dev/null || true)
    if [ -n "${served}" ]; then
      [ "${served}" = "${expected}" ]
      return
    fi
    sleep 3
  done
  return 1
}

# Non-root, with only CAP_NET_BIND_SERVICE (0x400), granted by the unit (CapAmb) and bounded by it (CapBnd).
proc_caps_ok() {
  local pid
  pid=$(systemctl show -p MainPID --value "${NAME}" 2>/dev/null)
  [ -n "${pid}" ] && [ "${pid}" != 0 ] || return 1
  awk -v want=0000000000000400 '/^Uid:/ { uid = $2 } /^Cap(Eff|Amb|Bnd):/ { cap[$1] = $2 }
    END { exit !(uid != 0 && cap["CapEff:"] == want && cap["CapAmb:"] == want && cap["CapBnd:"] == want) }' \
    "/proc/${pid}/status"
}

no_file_caps() {
  local node="${INSTALL_DIR}/node/bin/node" caps
  [ -e "${node}" ] || return 1
  caps=$(getcap "${node}") || return 1
  [ -z "${caps}" ]
}

check_running() {
  check "service is active and stable" wait_active
  check "runs as non-root with only CAP_NET_BIND_SERVICE, from the unit" proc_caps_ok
  if command -v getcap >/dev/null 2>&1; then
    check "node binary has no file capability" no_file_caps
  fi
  if [ "${SKIP_TLS}" -eq 0 ]; then
    check "HTTPS on port $(server_port) serves certs/dashboard.pem" wait_tls
  fi
}

# Prints the keystore entry names. Stderr goes to ${WORK}/keystore.err, so a failed call can be
# told apart from a missing entry.
ks_list() {
  (cd / && runuser -u "${NAME}" -- "${KEYSTORE_BIN}" list) </dev/null 2>"${WORK}/keystore.err"
}

# The listing is captured before it is searched, and a miss says why: the CLI's exit status, its
# stderr and the entry names it printed (names only, never values).
ks_has() {
  local keys rc=0
  keys=$(ks_list) || rc=$?
  if [ "${rc}" -eq 0 ] && grep -qxF -- "$1" <<<"${keys}"; then
    return 0
  fi
  echo "  [DEBUG] $(date -u +%H:%M:%S.%N | cut -c1-12) keystore has no $1 (list exit status ${rc})"
  [ -s "${WORK}/keystore.err" ] && sed 's/^/  [DEBUG]   stderr: /' "${WORK}/keystore.err"
  sed 's/^/  [DEBUG]   entry: /' <<<"${keys}"
  return 1
}

# SHA-256 of the keystore file, for telling whether anything wrote to it. The keystore CLI has no
# command that reads a value back, and it re-encrypts the whole file with a fresh salt on every
# save, so an unchanged hash proves that no entry was added, replaced or removed: a generated
# secret that never rotates leaves the file as it was.
ks_file_sha() {
  sha256sum "${CONFIG_DIR}/opensearch_dashboards.keystore" 2>/dev/null | awk '{print $1}' | grep .
}

# The cookie password exists once the new version has started, and a further restart leaves the
# keystore as it was (compared by the hash of the file), so the value is not rotated.
check_cookie_password_kept_across_restart() {
  check "session cookie password generated" ks_has opensearch_security.cookie.password
  local before
  before=$(ks_file_sha) || before=""
  check "keystore file is readable" test -n "${before}"
  check "systemctl restart succeeds (cookie password stability)" \
    timeout 120 systemctl restart "${NAME}"
  check_running
  check "keystore not rewritten by the restart" test "$(ks_file_sha)" = "${before}"
}

# Removes a keystore entry, e.g. to stand in for a host that never had it. As root, as the resolver
# does: the service user can only read the keystore. The CLI saves it 0600, so the mode the
# resolver keeps (root:wazuh-dashboard 0640) is put back for the service user's listing.
ks_remove() {
  (cd / && "${KEYSTORE_BIN}" remove "$1" --allow-root) </dev/null >/dev/null 2>&1 &&
    chmod 0640 "${CONFIG_DIR}/opensearch_dashboards.keystore"
}

# Runs the pre-start step by hand; sets PRE_OUT and PRE_RC. Extra arguments are VAR=value pairs.
PRE_OUT=""
PRE_RC=0
prestart() {
  PRE_RC=0
  PRE_OUT=$(env "$@" "${RESOLVER}" --prestart 2>&1) || PRE_RC=$?
  echo "${PRE_OUT}"
  echo "  (prestart exit status ${PRE_RC})"
}

prestart_rc_is() { [ "${PRE_RC}" -eq "$1" ]; }

# A test CA certificate for the peers to publish, made once per case.
peer_ca() {
  if [ ! -f "${WORK}/peer-ca.pem" ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 30 -subj "/CN=Test Peer CA" \
      -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign \
      -keyout "${WORK}/peer-ca.key" -out "${WORK}/peer-ca.pem" >/dev/null 2>&1
  fi
  echo "${WORK}/peer-ca.pem"
}

# write_creds <kibanaserver> <wazuh-internal-client>: publishes them, with a CA, in the indexer's
# and the manager's export/ directories, as those packages do. An empty value leaves the key out.
write_creds() {
  local dir
  install -d -m 0700 -o root -g root "${INDEXER_EXPORT}" "${MANAGER_EXPORT}"
  [ -n "$1" ] && printf 'WAZUH_INDEXER_KIBANASERVER_PASSWORD=%s\n' "$1" >"${INDEXER_EXPORT}/credentials.env"
  [ -n "$2" ] && printf 'WAZUH_MANAGER_WUI_PASSWORD=%s\n' "$2" >"${MANAGER_EXPORT}/credentials.env"
  for dir in "${INDEXER_EXPORT}" "${MANAGER_EXPORT}"; do
    install -m 0644 -o root -g root "$(peer_ca)" "${dir}/ca.pem"
    if [ -f "${dir}/credentials.env" ]; then
      chown root:root "${dir}/credentials.env"
      chmod 0600 "${dir}/credentials.env"
    fi
  done
}

install_ok() {
  check "package installs" pkg_install "$1"
  check "package is registered as installed" pkg_installed
}

journal_since() {
  journalctl -u "${NAME}" --since "@$1" --no-pager 2>/dev/null || true
}

# Checks every entry, so a failure names each one that is missing.
has_all_consumed_entries() {
  local entry rc=0
  for entry in opensearch.username opensearch.password wazuh_core.hosts.default.password; do
    ks_has "${entry}" || rc=1
  done
  return "${rc}"
}

# Stages a self-signed CA and a leaf pair signed by it into certs/ (operator-supplied material).
# $1: "pair" (dashboard.pem + key + indexer-ca.pem, the CA the operator trusts the indexer with) or
# "cert-only" (dashboard.pem alone).
stage_operator_certs() {
  local what="$1" d="${WORK}/operator"
  mkdir -p "${d}"
  openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 30 \
    -keyout "${d}/ca.key" -out "${d}/ca.pem" -subj "/CN=Test Operator CA" >/dev/null 2>&1
  openssl req -new -newkey rsa:2048 -nodes -sha256 \
    -keyout "${d}/leaf.key" -out "${d}/leaf.csr" -subj "/CN=operator-dashboard" >/dev/null 2>&1
  printf '%s\n' 'basicConstraints=CA:FALSE' 'keyUsage=digitalSignature,keyEncipherment' \
    'extendedKeyUsage=serverAuth,clientAuth' 'subjectAltName=DNS:localhost,IP:127.0.0.1' \
    >"${d}/leaf.ext"
  openssl x509 -req -sha256 -days 30 -in "${d}/leaf.csr" -CA "${d}/ca.pem" -CAkey "${d}/ca.key" \
    -CAcreateserial -extfile "${d}/leaf.ext" -out "${d}/leaf.pem" >/dev/null 2>&1

  # The resolver only reads files owned by root, so they are root's; the service reads them through
  # its group, as the package leaves certs/. Before an install there is no group yet: root only,
  # and the package opens them to the group.
  local group=root dir_mode=0700 file_mode=0400
  if getent group "${NAME}" >/dev/null 2>&1; then
    group="${NAME}" dir_mode=0750 file_mode=0640
  fi
  [ -d "${CONFIG_DIR}" ] || install -d -m 0755 "${CONFIG_DIR}"
  install -d -m "${dir_mode}" -o root -g "${group}" "${CERTS_DIR}"
  install -m "${file_mode}" -o root -g "${group}" "${d}/leaf.pem" "${CERTS_DIR}/dashboard.pem"
  if [ "${what}" = pair ]; then
    install -m "${file_mode}" -o root -g "${group}" "${d}/leaf.key" "${CERTS_DIR}/dashboard-key.pem"
    install -m "${file_mode}" -o root -g "${group}" "${d}/ca.pem" "${INDEXER_CA_FILE}"
  fi
}

# Saves the CA minted by an install into ${WORK}/saved-ca, with the modes of the directory and
# files. The resolver requires root:root, which the restore sets explicitly rather than trusting the
# copy: a copy that went through a shared folder (vboxsf, 9p) comes back owned by someone else.
save_minted_ca() {
  rm -rf "${WORK}/saved-ca"
  mkdir -m 0700 "${WORK}/saved-ca"
  cp -p "${CA_DIR}"/root-ca.* "${WORK}/saved-ca/"
  {
    stat -c '%a %n' "${CA_DIR}"
    stat -c '%a %n' "${CA_DIR}"/root-ca.*
  } >"${WORK}/saved-ca.modes"
  cat "${WORK}/saved-ca.modes"
}

saved_mode() { awk -v p="$1" '$2 == p { print $1 }' "${WORK}/saved-ca.modes"; }

# restore_ca <file...>: stages the saved CA directory in an empty ${CONFIG_DIR}, as an operator
# would, with the saved modes, root:root, and puts back only the named files (root-ca.pem,
# root-ca.key, ...). Without the mint marker, the CA is the operator's.
restore_ca() {
  local f
  install -d -m 0755 -o root -g root "${CONFIG_DIR}"
  install -d -m "$(saved_mode "${CA_DIR}")" -o root -g root "${CA_DIR}"
  for f in "$@"; do
    install -m "$(saved_mode "${CA_DIR}/${f}")" -o root -g root "${WORK}/saved-ca/${f}" "${CA_DIR}/${f}"
  done
  ls -la "${CA_DIR}"
}

# -----------------------------------------------------------------------------------------
# Host cleanup
# -----------------------------------------------------------------------------------------

readonly MANAGER="wazuh-manager"
readonly INDEXER="wazuh-indexer"
readonly MANAGER_DIR="/var/wazuh-manager"
# What the indexer installs with its demo certificates, for an operator to trust it with.
readonly INDEXER_OWN_CA="/etc/wazuh-indexer/certs/root-ca.pem"
readonly INDEXER_SECURITY_INIT="/usr/share/wazuh-indexer/bin/indexer-security-init.sh"

# Purges the manager and the indexer and whatever their packages leave behind.
clean_siblings() {
  local sib
  for sib in "${MANAGER}" "${INDEXER}"; do
    systemctl stop "${sib}" >/dev/null 2>&1 || true
    systemctl disable "${sib}" >/dev/null 2>&1 || true
    systemctl reset-failed "${sib}" >/dev/null 2>&1 || true
    if pkgname_present "${sib}"; then
      pkgname_remove "${sib}" >/dev/null 2>&1 || true
      if [ "${FAMILY}" = deb ] && pkgname_present "${sib}"; then
        dpkg --purge --force-all "${sib}" >/dev/null 2>&1 || true
      fi
      if [ "${FAMILY}" = rpm ] && pkgname_present "${sib}"; then
        rpm -e --noscripts "${sib}" >/dev/null 2>&1 || true
      fi
    fi
    if id "${sib}" >/dev/null 2>&1; then userdel -f "${sib}" >/dev/null 2>&1 || true; fi
    if getent group "${sib}" >/dev/null 2>&1; then groupdel "${sib}" >/dev/null 2>&1 || true; fi
  done
  rm -rf "${MANAGER_DIR}" /etc/wazuh-manager /etc/wazuh-indexer /usr/share/wazuh-indexer \
    /var/lib/wazuh-indexer /var/log/wazuh-indexer /run/wazuh-indexer
}

clean_host() {
  if [ "${SIBLINGS_MANAGED}" -eq 1 ]; then clean_siblings; fi
  systemctl stop "${NAME}" >/dev/null 2>&1 || true
  systemctl disable "${NAME}" >/dev/null 2>&1 || true
  systemctl reset-failed "${NAME}" >/dev/null 2>&1 || true

  if pkg_present; then
    pkg_remove >/dev/null 2>&1 || true
    if [ "${FAMILY}" = deb ] && pkg_present; then
      dpkg --purge --force-all "${NAME}" >/dev/null 2>&1 || true
    fi
    if [ "${FAMILY}" = rpm ] && pkg_present; then
      rpm -e --noscripts "${NAME}" >/dev/null 2>&1 || true
    fi
  fi

  rm -rf "${CONFIG_DIR}" "${INSTALL_DIR}" "${LEGACY_WAZUH_DIR}" "/run/${NAME}" "/var/run/${NAME}" \
    "/var/log/${NAME}" "/var/lib/${NAME}"
  # The stand-ins for the siblings' export/ directories (their packages are not installed here).
  if [ "${SIBLINGS_MANAGED}" -eq 0 ]; then rm -rf /etc/wazuh-indexer /etc/wazuh-manager; fi
  rm -f "${ENV_FILE}" "/etc/sysconfig/${NAME}" "/etc/init.d/${NAME}" \
    "/etc/systemd/system/${NAME}.service" "/usr/lib/systemd/system/${NAME}.service" \
    "/lib/systemd/system/${NAME}.service"
  if id "${NAME}" >/dev/null 2>&1; then userdel -f "${NAME}" >/dev/null 2>&1 || true; fi
  if getent group "${NAME}" >/dev/null 2>&1; then groupdel "${NAME}" >/dev/null 2>&1 || true; fi
  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl reset-failed "${NAME}" >/dev/null 2>&1 || true

  # Self-check: the next case must start from a clean host.
  local dirty=""
  pkg_present && dirty="${dirty} package"
  for p in "${CONFIG_DIR}" "${INSTALL_DIR}" "${LEGACY_WAZUH_DIR}" "${INDEXER_EXPORT}" "${MANAGER_EXPORT}"; do
    absent "${p}" || dirty="${dirty} ${p}"
  done
  id "${NAME}" >/dev/null 2>&1 && dirty="${dirty} user"
  getent group "${NAME}" >/dev/null 2>&1 && dirty="${dirty} group"
  if [ "${SIBLINGS_MANAGED}" -eq 1 ]; then
    local sib
    for sib in "${MANAGER}" "${INDEXER}"; do
      pkgname_present "${sib}" && dirty="${dirty} ${sib}"
      id "${sib}" >/dev/null 2>&1 && dirty="${dirty} ${sib}-user"
    done
    for p in "${MANAGER_DIR}" /etc/wazuh-manager /etc/wazuh-indexer /usr/share/wazuh-indexer; do
      absent "${p}" || dirty="${dirty} ${p}"
    done
  fi
  if [ -n "${dirty}" ]; then
    echo "  [FAIL] host not clean after cleanup:${dirty}"
    return 1
  fi
  echo "  [INFO] host cleaned"
}

# -----------------------------------------------------------------------------------------
# Cases
# -----------------------------------------------------------------------------------------

case_fresh_install() {
  step "Install on an empty host"
  WAZUH_DASHBOARD_VERBOSE=0 install_ok "${DASHBOARD_PKG}"
  check "user ${NAME} exists" id "${NAME}"
  check "resolver is root:root 750" perm_is "${RESOLVER}" root:root:750
  check "resolver program is root:root 644" perm_is "${RESOLVER}.js" root:root:644
  check_not "no lib/ in ${INSTALL_DIR}" test -e "${INSTALL_DIR}/lib"
  check "${INSTALL_DIR} is root:root 755" perm_is "${INSTALL_DIR}" root:root:755
  check "data/ is ${NAME} 750" perm_is "${INSTALL_DIR}/data" "${NAME}:${NAME}:750"
  check "${ENV_FILE} is root:${NAME} 640" perm_is "${ENV_FILE}" "root:${NAME}:640"
  check "${LEGACY_WAZUH_DIR} not created" absent "${LEGACY_WAZUH_DIR}"
  check "no local.env created" absent "${LOCAL_ENV}"

  step "Install output says how to log in, without the certificate detail"
  local out
  out=$(cat "${WORK}/install.out")
  check "prints the dashboard URL" contains "${out}" "Wazuh dashboard: https://"
  check "names the login user and password" \
    contains "${out}" "Log in as admin, with WAZUH_INDEXER_ADMIN_PASSWORD"
  check "says how to start and enable the service" contains "${out}" "systemctl enable --now ${NAME}"
  check_not "hides the certificate detail" contains "${out}" "SHA-256"

  step "Certificates issued from a freshly minted dashboard CA, published in export/"
  check "ca/ is root:root 700" perm_is "${CA_DIR}" root:root:700
  check "CA certificate minted, root:root 644" perm_is "${CA_DIR}/root-ca.pem" root:root:644
  check "CA key minted, root:root 400" perm_is "${CA_DIR}/root-ca.key" root:root:400
  check "mint recorded by the dashboard's marker" test -f "${CA_DIR}/${CA_MINT_MARKER}"
  check "export/ is root:root 700" perm_is "${EXPORT_DIR}" root:root:700
  check "export/ca.pem is the dashboard CA" same_file "${CA_DIR}/root-ca.pem" "${EXPORT_DIR}/ca.pem"
  check "certs/ is root:${NAME} 750" perm_is "${CERTS_DIR}" "root:${NAME}:750"
  local f
  for f in dashboard.pem dashboard-key.pem; do
    check "certs/${f} is root:${NAME} 640" perm_is "${CERTS_DIR}/${f}" "root:${NAME}:640"
  done
  check "no indexer-ca.pem without an indexer" absent "${INDEXER_CA_FILE}"
  check "dashboard.pem chains to the dashboard CA for server use" \
    openssl verify -purpose sslserver -CAfile "${CA_DIR}/root-ca.pem" "${CERTS_DIR}/dashboard.pem"

  step "Keystore after install without credentials"
  check "keystore exists" test -f "${CONFIG_DIR}/opensearch_dashboards.keystore"
  check_config_dir_ownership
  check "AI assistant encryption key generated" ks_has wazuh_ai_assistant.encryptionKey
  check "session cookie password generated" ks_has opensearch_security.cookie.password
  check_not "opensearch.password not stored" ks_has opensearch.password
  check_not "wazuh_core.hosts.default.password not stored" ks_has wazuh_core.hosts.default.password
}

case_start_without_credentials() {
  install_ok "${DASHBOARD_PKG}"
  systemctl enable "${NAME}" >/dev/null 2>&1
  step "Start without the peers' exports"
  check "systemctl start is refused" svc_start_refused
  prestart
  check "prestart exits 1" prestart_rc_is 1
  check "reports MISSING WAZUH_INDEXER_KIBANASERVER_PASSWORD" \
    contains "${PRE_OUT}" "MISSING WAZUH_INDEXER_KIBANASERVER_PASSWORD"
  check "reports MISSING WAZUH_MANAGER_WUI_PASSWORD" \
    contains "${PRE_OUT}" "MISSING WAZUH_MANAGER_WUI_PASSWORD"
  check "reports MISSING indexer-ca.pem" contains "${PRE_OUT}" "MISSING ${INDEXER_CA_FILE}"
  check "a missing manager-ca.pem is only a warning" \
    contains "${PRE_OUT}" "warning: MISSING ${CERTS_DIR}/manager-ca.pem"
}

case_credentials_before_install() {
  step "The peers publish before the dashboard is installed"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  check "install stored opensearch.password" ks_has opensearch.password
  check "install stored opensearch.username" ks_has opensearch.username
  check "install stored wazuh_core.hosts.default.password" ks_has wazuh_core.hosts.default.password
  check "install imported the indexer CA" same_file "${INDEXER_EXPORT}/ca.pem" "${INDEXER_CA_FILE}"
  check "the import is marked" test -f "${CERTS_DIR}/.indexer-ca.imported"
  check "install imported the manager CA" same_file "${MANAGER_EXPORT}/ca.pem" "${CERTS_DIR}/manager-ca.pem"
  check "the indexer's credentials.env was left untouched" \
    grep -qx "WAZUH_INDEXER_KIBANASERVER_PASSWORD=${KIBANA_PASS}" "${INDEXER_EXPORT}/credentials.env"
  step "Start"
  systemctl enable "${NAME}" >/dev/null 2>&1
  check "systemctl start succeeds" svc_start
  check_running
}

case_credentials_after_install() {
  install_ok "${DASHBOARD_PKG}"
  step "First start without credentials"
  check "systemctl start is refused" svc_start_refused
  step "The indexer and the manager publish their exports later"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  check "systemctl start succeeds" svc_start
  check_running
  check "keystore holds every consumed entry" has_all_consumed_entries
  check "the start imported the indexer CA" same_file "${INDEXER_EXPORT}/ca.pem" "${INDEXER_CA_FILE}"
}

case_credentials_env_aliases() {
  install_ok "${DASHBOARD_PKG}"
  step "Credentials through the unit's EnvironmentFile, wazuh-docker aliases"
  # Only the CAs are published; the passwords come from the environment.
  write_creds "" ""
  printf 'INDEXER_PASSWORD=%s\nAPI_PASSWORD=%s\n' "${KIBANA_PASS}" "${WUI_PASS}" >>"${ENV_FILE}"
  local ts
  ts=$(date +%s)
  check "systemctl start succeeds" svc_start
  check_running
  check "keystore holds every consumed entry" has_all_consumed_entries
  local journal
  journal=$(journal_since "${ts}")
  if [ -n "${journal}" ]; then
    check "journal says the value came from INDEXER_PASSWORD" \
      contains "${journal}" "from the environment (INDEXER_PASSWORD)"
    check "journal says the value came from API_PASSWORD" \
      contains "${journal}" "from the environment (API_PASSWORD)"
  else
    info "journal not available; source of the values not checked"
  fi
}

case_env_beats_file() {
  install_ok "${DASHBOARD_PKG}"
  step "Valid values in the environment, an invalid one in the indexer's export"
  write_creds "123456789e10" "${WUI_PASS}"
  printf 'WAZUH_INDEXER_KIBANASERVER_PASSWORD=%s\n' "${KIBANA_PASS}" >>"${ENV_FILE}"
  check "systemctl start succeeds (the environment wins)" svc_start
  check_running
  check "keystore holds every consumed entry" has_all_consumed_entries
}

case_invalid_values() {
  install_ok "${DASHBOARD_PKG}"
  local value
  for value in '123456789e10' 'true' '"Quoted1Password"' '[1]' ' Leading1Password' \
    'Trailing1Password '; do
    step "kibanaserver password <${value}> from the environment"
    prestart WAZUH_INDEXER_KIBANASERVER_PASSWORD="${value}" WAZUH_MANAGER_WUI_PASSWORD="${WUI_PASS}"
    check "prestart exits 1" prestart_rc_is 1
    check "reports INVALID WAZUH_INDEXER_KIBANASERVER_PASSWORD" \
      contains "${PRE_OUT}" "INVALID WAZUH_INDEXER_KIBANASERVER_PASSWORD"
    check_not "opensearch.password was not stored" ks_has opensearch.password
    case "${value}" in
      true|'[1]') ;;
      *) check_not "the value is never printed" contains "${PRE_OUT}" "${value}" ;;
    esac
  done

  step "Invalid value in the indexer's export blocks the service"
  write_creds "123456789e10" "${WUI_PASS}"
  check "systemctl start is refused" svc_start_refused
  prestart
  check "reports INVALID WAZUH_INDEXER_KIBANASERVER_PASSWORD" \
    contains "${PRE_OUT}" "INVALID WAZUH_INDEXER_KIBANASERVER_PASSWORD"
}

case_refused_credentials_file() {
  install_ok "${DASHBOARD_PKG}"
  step "local.env readable by everyone (0644)"
  # Only the CAs are published; the passwords come from the operator's local.env.
  write_creds "" ""
  printf 'WAZUH_INDEXER_KIBANASERVER_PASSWORD=%s\nWAZUH_MANAGER_WUI_PASSWORD=%s\n' \
    "${KIBANA_PASS}" "${WUI_PASS}" >"${LOCAL_ENV}"
  chown root:root "${LOCAL_ENV}"
  chmod 0644 "${LOCAL_ENV}"
  check "systemctl start is refused" svc_start_refused
  prestart
  check "prestart exits 1" prestart_rc_is 1
  check "reports the file as UNSAFE" \
    contains "${PRE_OUT}" "UNSAFE ${LOCAL_ENV}: it is group- or world-readable"
  check_not "opensearch.password was not stored" ks_has opensearch.password
  step "Fixing the mode lets it start"
  chmod 0600 "${LOCAL_ENV}"
  check "systemctl start succeeds" svc_start
  check_running
}

case_keystore_wins() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  check "systemctl start succeeds" svc_start
  check_running
  step "The peers were reinstalled: their exports hold new passwords; restart"
  sleep 1
  write_creds "${KIBANA_PASS}New1" "${WUI_PASS}New1"
  check "systemctl restart succeeds" timeout 120 systemctl restart "${NAME}"
  check_running
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "the start logged the replacement of both passwords" \
    contains "$(journalctl -u "${NAME}" --no-pager 2>&1)" "replaced wazuh_core.hosts.default.password in the keystore"
  step "An export that would not be stored as text is refused, not left to fail with 401"
  sleep 1
  write_creds "123456789e10" "${WUI_PASS}New1"
  prestart
  check "prestart exits 1" prestart_rc_is 1
  check "reports INVALID" contains "${PRE_OUT}" "INVALID WAZUH_INDEXER_KIBANASERVER_PASSWORD"
}

case_yml_password() {
  install_ok "${DASHBOARD_PKG}"
  step "opensearch.password set by the operator in opensearch_dashboards.yml"
  printf '\nopensearch.password: YmlKibana1Password\n' >>"${CONFIG_FILE}"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "reports the yml setting" contains "${PRE_OUT}" "opensearch.password is set in opensearch_dashboards.yml"
  check_not "opensearch.password not written to the keystore" ks_has opensearch.password
  check_not "opensearch.username not written to the keystore" ks_has opensearch.username
  check "wazuh_core.hosts.default.password stored" ks_has wazuh_core.hosts.default.password
  check "systemctl start succeeds" svc_start
  check_running
}

# The session cookie password is generated at install, and then never touched: a pre-start, a
# restart and a second pre-start all leave the keystore as it was (compared by the hash of the file).
case_cookie_password_stable() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  step "Generated by the install"
  check "session cookie password generated" ks_has opensearch_security.cookie.password
  local before
  before=$(ks_file_sha) || before=""
  check "keystore file is readable" test -n "${before}"
  step "Pre-start twice by hand"
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "reports the entry as already in the keystore" \
    contains "${PRE_OUT}" "opensearch_security.cookie.password is already in the keystore"
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "keystore not rewritten by the pre-starts" \
    test "$(ks_file_sha)" = "${before}"
  step "Start and restart"
  check "systemctl start succeeds" svc_start
  check_running
  check "systemctl restart succeeds" timeout 120 systemctl restart "${NAME}"
  check_running
  check "keystore not rewritten by the restart" \
    test "$(ks_file_sha)" = "${before}"
}

# An operator-supplied cookie password in the yml is theirs: nothing is generated over it. The
# install has already generated one, so it is removed first, as on a host that never had one.
case_yml_cookie_password() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  step "opensearch_security.cookie.password set by the operator in opensearch_dashboards.yml"
  check "the install generated the entry" ks_has opensearch_security.cookie.password
  check "entry removed to model a host without one" ks_remove opensearch_security.cookie.password
  check_not "entry is gone" ks_has opensearch_security.cookie.password
  printf '\nopensearch_security.cookie.password: %s\n' "YmlCookiePassword-0123456789abcdefgh" \
    >>"${CONFIG_FILE}"
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "reports the yml setting" contains "${PRE_OUT}" \
    "opensearch_security.cookie.password is set in opensearch_dashboards.yml"
  check_not "session cookie password not written to the keystore" \
    ks_has opensearch_security.cookie.password
  check "AI assistant encryption key still generated" ks_has wazuh_ai_assistant.encryptionKey
  check "systemctl start succeeds" svc_start
  check_running
}

case_existing_ca() {
  step "Mint a CA with a first install, then wipe everything and stage that CA as the operator's"
  install_ok "${DASHBOARD_PKG}"
  save_minted_ca
  local ca_fp
  ca_fp=$(fingerprint "${CA_DIR}/root-ca.pem")
  clean_host
  restore_ca root-ca.pem root-ca.key

  step "Install with a CA staged in ${CA_DIR}"
  install_ok "${DASHBOARD_PKG}"
  check "install uses the staged CA" contains "$(cat "${WORK}/install.out")" "using the CA in ${CA_DIR}"
  check "staged CA is unchanged" test "$(fingerprint "${CA_DIR}/root-ca.pem")" = "${ca_fp}"
  check "export/ca.pem is the staged CA" same_file "${CA_DIR}/root-ca.pem" "${EXPORT_DIR}/ca.pem"
  check "dashboard.pem chains to the staged CA" \
    openssl verify -purpose sslserver -CAfile "${CA_DIR}/root-ca.pem" "${CERTS_DIR}/dashboard.pem"
  check "no mint marker for a staged CA" absent "${CA_DIR}/${CA_MINT_MARKER}"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  check "systemctl start succeeds" svc_start
  check_running

  step "--clear keeps a CA this dashboard did not mint"
  svc_stop
  local out rc=0
  out=$("${RESOLVER}" --clear 2>&1) || rc=$?
  echo "${out}"
  check "--clear succeeds" test "${rc}" -eq 0
  check "explains why the CA is kept" contains "${out}" "this dashboard did not mint it"
  check "staged CA key kept" test -f "${CA_DIR}/root-ca.key"
  check "staged CA is unchanged" test "$(fingerprint "${CA_DIR}/root-ca.pem")" = "${ca_fp}"
  check "certs/dashboard.pem removed" absent "${CERTS_DIR}/dashboard.pem"
}

case_anchor_only_ca() {
  step "Mint a CA, then stage only its certificate (a CA managed elsewhere)"
  install_ok "${DASHBOARD_PKG}"
  save_minted_ca
  clean_host
  restore_ca root-ca.pem

  step "Install with a CA certificate but no key in ${CA_DIR}"
  check "package installs despite the missing CA key" pkg_install "${DASHBOARD_PKG}"
  local out
  out=$(cat "${WORK}/install.out")
  check "install refuses to complete the CA" \
    contains "${out}" "only one of root-ca.pem and root-ca.key exists in ${CA_DIR}"
  check "install warns the dashboard has no certificates" \
    contains "${out}" "the dashboard has no TLS certificates"
  check "no dashboard.pem issued" absent "${CERTS_DIR}/dashboard.pem"
  check "no dashboard-key.pem issued" absent "${CERTS_DIR}/dashboard-key.pem"
  check "no CA key was created" absent "${CA_DIR}/root-ca.key"
  check "nothing published" absent "${EXPORT_DIR}/ca.pem"
}

case_operator_pair() {
  step "Operator stages their own certificate pair and indexer CA before installing"
  stage_operator_certs pair
  local cert_sha key_sha ca_sha
  cert_sha=$(sha "${CERTS_DIR}/dashboard.pem")
  key_sha=$(sha "${CERTS_DIR}/dashboard-key.pem")
  ca_sha=$(sha "${INDEXER_CA_FILE}")
  install_ok "${DASHBOARD_PKG}"
  check "install keeps the existing pair" \
    contains "$(cat "${WORK}/install.out")" "already holds a certificate pair"
  check "dashboard.pem unchanged" test "$(sha "${CERTS_DIR}/dashboard.pem")" = "${cert_sha}"
  check "dashboard-key.pem unchanged" test "$(sha "${CERTS_DIR}/dashboard-key.pem")" = "${key_sha}"
  check "no dashboard CA minted over operator material" absent "${CA_DIR}/root-ca.pem"

  step "The staged directory is opened to the service's group and the dashboard starts with it"
  local f
  for f in dashboard.pem dashboard-key.pem indexer-ca.pem; do
    check "certs/${f} is root:${NAME} 640" perm_is "${CERTS_DIR}/${f}" "root:${NAME}:640"
  done
  check_config_dir_ownership
  # The indexer publishes another CA: the staged one (no import marker) must win.
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  check "systemctl start succeeds" svc_start
  check_running
  check "staged indexer-ca.pem unchanged by the indexer's export" \
    test "$(sha "${INDEXER_CA_FILE}")" = "${ca_sha}"
  check "no import marker over the staged indexer-ca.pem" absent "${CERTS_DIR}/.indexer-ca.imported"
  check "the running service owns nothing under ${CONFIG_DIR}" \
    test -z "$(find "${CONFIG_DIR}" -user "${NAME}" -print -quit)"
}

case_partial_pair() {
  step "Only dashboard.pem is staged before installing"
  stage_operator_certs cert-only
  check "package installs" pkg_install "${DASHBOARD_PKG}"
  check "install refuses to complete the pair" \
    contains "$(cat "${WORK}/install.out")" "refusing to complete it"
  check "no dashboard-key.pem created" absent "${CERTS_DIR}/dashboard-key.pem"
  check "no dashboard CA minted" absent "${CA_DIR}/root-ca.pem"
}

case_custom_sans() {
  step "Install with WAZUH_DASHBOARD_CERT_SANS"
  export WAZUH_DASHBOARD_CERT_SANS="DNS:dash.test,IP:10.9.8.7"
  install_ok "${DASHBOARD_PKG}"
  unset WAZUH_DASHBOARD_CERT_SANS
  local sans subject count
  sans=$(openssl x509 -in "${CERTS_DIR}/dashboard.pem" -noout -text |
    sed -n '/X509v3 Subject Alternative Name:/{n;s/^ *//p;}')
  subject=$(openssl x509 -in "${CERTS_DIR}/dashboard.pem" -noout -subject)
  info "SANs: ${sans}"
  info "${subject}"
  check "CN is the short host name" contains "${subject}" "CN = $(hostname -s)"
  check "SAN DNS:dash.test" contains "${sans}" "DNS:dash.test"
  check "SAN IP 10.9.8.7" contains "${sans}" "IP Address:10.9.8.7"
  check "SAN DNS:localhost (always added)" contains "${sans}" "DNS:localhost"
  check "SAN IP 127.0.0.1 (always added)" contains "${sans}" "IP Address:127.0.0.1"
  count=$(tr ',' '\n' <<<"${sans}" | grep -c ':')
  check "exactly 5 SANs (the list plus loopback, no discovery)" test "${count}" -eq 5
}

case_clear() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  check "systemctl start succeeds" svc_start
  check_running
  step "--clear while the dashboard runs"
  local out rc=0
  out=$("${RESOLVER}" --clear 2>&1) || rc=$?
  echo "${out}"
  check "--clear is refused" test "${rc}" -ne 0
  check "refusal is explained" contains "${out}" "refusing to clear credentials while the dashboard is running"
  check "keystore still holds the entries" has_all_consumed_entries
  step "--clear after stopping"
  svc_stop
  rc=0
  out=$("${RESOLVER}" --clear 2>&1) || rc=$?
  echo "${out}"
  check "--clear succeeds" test "${rc}" -eq 0
  local entry
  for entry in opensearch.username opensearch.password wazuh_core.hosts.default.password \
    wazuh_ai_assistant.encryptionKey opensearch_security.cookie.password; do
    check_not "${entry} removed" ks_has "${entry}"
  done
  local f
  for f in dashboard.pem dashboard-key.pem indexer-ca.pem .indexer-ca.imported manager-ca.pem \
    .manager-ca.imported; do
    check "certs/${f} removed" absent "${CERTS_DIR}/${f}"
  done
  check "minted CA removed" absent "${CA_DIR}/root-ca.key"
  check "mint marker removed" absent "${CA_DIR}/${CA_MINT_MARKER}"
  check "export/ca.pem removed" absent "${EXPORT_DIR}/ca.pem"
  check "the indexer's export kept (the sibling's)" test -f "${INDEXER_EXPORT}/credentials.env"
  check "the manager's export kept (the sibling's)" test -f "${MANAGER_EXPORT}/credentials.env"
}

case_remove() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  check "systemctl start succeeds" svc_start
  check_running
  step "Remove the package (${FAMILY}: $([ "${FAMILY}" = deb ] && echo purge || echo erase))"
  check "package removal succeeds" pkg_remove
  check_not "package no longer registered" pkg_present
  check_not "service no longer active" systemctl is-active --quiet "${NAME}"
  check "${INSTALL_DIR} removed" absent "${INSTALL_DIR}"
  check "the indexer's export left alone" test -f "${INDEXER_EXPORT}/credentials.env"
  check "the manager's export left alone" test -f "${MANAGER_EXPORT}/credentials.env"
  check "${LEGACY_WAZUH_DIR} not created" absent "${LEGACY_WAZUH_DIR}"
  check_not "user ${NAME} removed" id "${NAME}"
  check_not "group ${NAME} removed" getent group "${NAME}"
  if [ "${FAMILY}" = deb ]; then
    check "${CONFIG_DIR} removed by purge" absent "${CONFIG_DIR}"
  else
    check "${CONFIG_DIR} kept by erase" test -d "${CONFIG_DIR}"
    check "${CA_DIR} removed" absent "${CA_DIR}"
    check "${EXPORT_DIR} removed" absent "${EXPORT_DIR}"
    check "${CONFIG_DIR} is root's, with no group or other access" \
      test -z "$(find "${CONFIG_DIR}" \( ! -user root -o ! -group root -o -perm /077 \) ! -type l)"
  fi
}

case_reinstall() {
  install_ok "${DASHBOARD_PKG}"
  cp "${CA_DIR}/root-ca.pem" "${WORK}/ca-before-removal.pem"
  step "Remove with the package's own scripts, then reinstall"
  check "package removal succeeds" pkg_remove
  check "${LEGACY_WAZUH_DIR} not created" absent "${LEGACY_WAZUH_DIR}"
  # rpm keeps ${CONFIG_DIR} without ca/; the reinstall must take it back and keep the pair.
  install_ok "${DASHBOARD_PKG}"
  check "${CONFIG_DIR} readable by ${NAME} again" test "$(stat -c '%G:%a' "${CONFIG_DIR}")" = "${NAME}:750"
  local ca_file="${CA_DIR}/root-ca.pem"
  if [ "${FAMILY}" = rpm ]; then
    ca_file="${WORK}/ca-before-removal.pem"
    if [ -f "${EXPORT_DIR}/ca.pem" ]; then
      info "export/ca.pem published again by the reinstall"
    else
      info "export/ca.pem not published again: the kept pair is reused, and its CA was removed"
    fi
  fi
  check "dashboard.pem chains to the CA" \
    openssl verify -purpose sslserver -CAfile "${ca_file}" "${CERTS_DIR}/dashboard.pem"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  check "systemctl start succeeds" svc_start
  check_running
}

# Installs --dashboard-previous with credentials and makes sure it has certificates (an older 5.x build may
# not issue them), leaving it stopped. The credentials are published both ways: in the peers'
# export/ directories and in the pre-rework /etc/wazuh/credentials.env, which an older build reads.
install_previous() {
  step "Install the previous package ($(pkg_file_version "${DASHBOARD_PREV_PKG}"))"
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install -d -m 0700 -o root -g root "${LEGACY_WAZUH_DIR}"
  install -m 0600 -o root -g root /dev/null "${LEGACY_WAZUH_DIR}/credentials.env"
  printf 'WAZUH_INDEXER_KIBANASERVER_PASSWORD=%s\nWAZUH_MANAGER_WUI_PASSWORD=%s\n' \
    "${KIBANA_PASS}" "${WUI_PASS}" >"${LEGACY_WAZUH_DIR}/credentials.env"
  install_ok "${DASHBOARD_PREV_PKG}"
  if [ ! -f "${CERTS_DIR}/dashboard.pem" ]; then
    info "the previous package issued no certificates; staging an operator pair"
    rm -rf "${CERTS_DIR}"
    stage_operator_certs pair
    # A pre-rework build trusts the indexer with certs/root-ca.pem.
    if grep -q 'certs/root-ca.pem' "${CONFIG_FILE}"; then
      cp -p "${INDEXER_CA_FILE}" "${CERTS_DIR}/root-ca.pem"
    fi
  fi
  systemctl enable "${NAME}" >/dev/null 2>&1
  # The upgrade cases model a host whose previous version had no session cookie password. A build
  # that already generates one gets it removed, so what the upgrade does about it is what is tested.
  if ks_has opensearch_security.cookie.password >/dev/null 2>&1; then
    info "the previous package generated opensearch_security.cookie.password; removing it"
    check "the previous package's cookie password entry is removed" \
      ks_remove opensearch_security.cookie.password
    check_not "the entry is gone" ks_has opensearch_security.cookie.password
  fi
}

case_upgrade_running() {
  install_previous
  check "previous version starts" svc_start
  check "previous version is active" wait_active
  local cert_sha key_sha expected
  cert_sha=$(sha "${CERTS_DIR}/dashboard.pem")
  key_sha=$(sha "${CERTS_DIR}/dashboard-key.pem")
  expected=$(pkg_file_version "${DASHBOARD_PKG}")
  step "Upgrade to ${expected} while running"
  check "upgrade succeeds" pkg_upgrade "${DASHBOARD_PKG}"
  check "installed version is ${expected}" test "$(pkg_installed_version)" = "${expected}"
  check_running
  check "dashboard.pem unchanged by the upgrade" test "$(sha "${CERTS_DIR}/dashboard.pem")" = "${cert_sha}"
  check "dashboard-key.pem unchanged by the upgrade" test "$(sha "${CERTS_DIR}/dashboard-key.pem")" = "${key_sha}"
  check "keystore holds every consumed entry" has_all_consumed_entries
  check "indexer-ca.pem present after the upgrade" test -f "${INDEXER_CA_FILE}"
  step "The upgrade takes the configuration directory back to root"
  check_config_dir_ownership
  # The upgrade itself generates nothing; the start does. Restart once, in case the package manager
  # left the old process running, so that a pre-start of the new version has certainly run.
  step "The first start of the new version generates the session cookie password"
  check "systemctl restart succeeds" timeout 120 systemctl restart "${NAME}"
  check_running
  check_cookie_password_kept_across_restart
}

case_upgrade_stopped() {
  install_previous
  local expected
  expected=$(pkg_file_version "${DASHBOARD_PKG}")
  step "Upgrade to ${expected} while stopped"
  check "upgrade succeeds" pkg_upgrade "${DASHBOARD_PKG}"
  check "installed version is ${expected}" test "$(pkg_installed_version)" = "${expected}"
  sleep 5
  check_not "service was not started by the upgrade" systemctl is-active --quiet "${NAME}"
  check_not "the upgrade did not generate the session cookie password" \
    ks_has opensearch_security.cookie.password
  check "systemctl start succeeds" svc_start
  check_running
  step "The first start of the new version generated the session cookie password"
  check_cookie_password_kept_across_restart
}

# The server's Node runs with <option>: use_node passes the options on its command line.
server_runs_with() {
  local pid
  pid=$(systemctl show -p MainPID --value "${NAME}" 2>/dev/null)
  [ -n "${pid}" ] && [ "${pid}" != 0 ] || return 1
  tr '\0' '\n' <"/proc/${pid}/cmdline" | grep -qxF -- "$1"
}

case_upgrade_keeps_node_options() {
  install_previous
  local opts="${CONFIG_DIR}/node.options" user_opt="--max-old-space-size=3072" expected
  step "Change node.options as an operator would"
  printf '%s\n' "${user_opt}" >>"${opts}"
  expected=$(pkg_file_version "${DASHBOARD_PKG}")
  step "Upgrade to ${expected} keeping the changed node.options"
  case "${FAMILY}" in
    # As an operator who answers "keep" to the conffile prompt
    deb) check "upgrade succeeds" dpkg -i --force-confdef --force-confold "${DASHBOARD_PKG}" ;;
    rpm) check "upgrade succeeds" pkg_upgrade "${DASHBOARD_PKG}" ;;
  esac
  check "installed version is ${expected}" test "$(pkg_installed_version)" = "${expected}"
  check "node.options keeps the operator's option" grep -qxF -- "${user_opt}" "${opts}"
  info "node.options files: $(cd "${CONFIG_DIR}" && echo node.options*)"
  check "systemctl start succeeds" svc_start
  check_running
  step "The server gets both the operator's options and the package's"
  check "the server runs with the operator's ${user_opt}" server_runs_with "${user_opt}"
  check "the server runs with --unhandled-rejections=warn" \
    server_runs_with --unhandled-rejections=warn
}

case_no_wazuh_host() {
  install_ok "${DASHBOARD_PKG}"
  # wazuh_core.hosts itself is required by the plugin's config schema (the dashboard exits with a
  # fatal ValidationError without it), so the host is renamed rather than removed, and carries its
  # own password in the yml.
  step "Rename the wazuh_core default host in opensearch_dashboards.yml; publish only kibanaserver"
  sed -i '/^wazuh_core\.hosts:/,$ s/^  default:$/  manager:/' "${CONFIG_FILE}"
  printf '    password: YmlWui1Password\n' >>"${CONFIG_FILE}"
  sed -n '/^wazuh_core\.hosts:/,$p' "${CONFIG_FILE}"
  check "the yml has no wazuh_core.hosts.default" test -z "$(grep -n '^  default:$' "${CONFIG_FILE}")"
  write_creds "${KIBANA_PASS}" ""
  prestart
  check "prestart exits 0" prestart_rc_is 0
  check "reports wazuh-internal-client is not needed" contains "${PRE_OUT}" "WAZUH_MANAGER_WUI_PASSWORD is not needed"
  check_not "no wazuh_core password written" ks_has wazuh_core.hosts.default.password
  check "systemctl start succeeds" svc_start
  check_running
}

case_clear_symlinked_certs() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  step "The service user cannot replace certs/ any more"
  check_not "${NAME} cannot move certs/ in the root-owned ${CONFIG_DIR}" \
    runuser -u "${NAME}" -- sh -c "cd '${CONFIG_DIR}' && mv certs certs.moved"
  step "certs/ replaced by a symlink anyway, then root runs --clear"
  # Files with the names --clear removes, in a directory the service user has no rights over.
  local decoy="${WORK}/decoy" f
  install -d -m 0700 -o root -g root "${decoy}"
  for f in dashboard.pem dashboard-key.pem; do echo "not the dashboard's" >"${decoy}/${f}"; done
  mv "${CERTS_DIR}" "${CONFIG_DIR}/certs.moved"
  ln -s "${decoy}" "${CERTS_DIR}"
  local out rc=0
  out=$("${RESOLVER}" --clear 2>&1) || rc=$?
  echo "${out}"
  check "--clear fails rather than reporting a clear" test "${rc}" -ne 0
  check "the refusal names certs/" contains "${out}" "UNSAFE ${CERTS_DIR}: it is a symbolic link"
  for f in dashboard.pem dashboard-key.pem; do
    check "${f} in the symlink's target is kept" test -f "${decoy}/${f}"
  done
}

case_children_isolated() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  step "Run --prestart from a terminal, with a secret in root's environment"
  # node.options is read by every Node the package starts, and the keystore's Node loads what it
  # names -- the probe records what a child of the resolver could reach. It lives in the
  # configuration directory, which the host cleanup removes.
  local probe="${CONFIG_DIR}/probe.js" probe_log="${CONFIG_DIR}/probe.log"
  cat >"${probe}" <<'EOF'
const fs = require('fs');
let tty = 'none';
try { fs.closeSync(fs.openSync('/dev/tty', 'r')); tty = 'open'; } catch (e) {}
try {
  fs.appendFileSync(__dirname + '/probe.log',
    `tty=${tty} canary=${'ROOT_CANARY' in process.env} env=${Object.keys(process.env).sort().join(',')}\n`);
} catch (e) {}
EOF
  : >"${probe_log}"
  chown "${NAME}:${NAME}" "${probe}" "${probe_log}"
  cp -p "${CONFIG_DIR}/node.options" "${WORK}/node.options"
  printf -- '--require=%s\n' "${probe}" >>"${CONFIG_DIR}/node.options"
  # script(1) gives the resolver a controlling terminal, as an interactive dpkg or rpm would.
  script -q -e -c "env ROOT_CANARY=1 ${RESOLVER} --prestart" /dev/null </dev/null || true
  cp -p "${WORK}/node.options" "${CONFIG_DIR}/node.options"
  sed 's/^/  [INFO] probe: /' "${probe_log}"
  check "the probe ran in the keystore's Node" test -s "${probe_log}"
  check_not "no child opened root's terminal" grep -q 'tty=open' "${probe_log}"
  check_not "no child saw root's environment" grep -q 'canary=true' "${probe_log}"
}

# The package scripts, without comment lines, as the package manager stored them.
pkg_scripts() {
  case "${FAMILY}" in
    deb) cat /var/lib/dpkg/info/"${NAME}".{preinst,postinst,prerm,postrm} 2>/dev/null ;;
    rpm) rpm -q --scripts "${NAME}" ;;
  esac | grep -v '^[[:space:]]*#'
}

# runs_tool <tool...>: stdin, without comment lines, runs one of the tools as a command: by name
# or path, quoted or not, after ; & | ( or a backquote and before ; ) a quote, a space or the
# line end. Matched on a variable: grep -q in a pipe can fail the pipe (pipefail) on a match.
runs_tool() {
  local tools text
  tools=$(IFS='|'; echo "$*")
  text=$(grep -v '^[[:space:]]*#')
  grep -Eq "(^|[;&|(\`\"'/[:space:]])(${tools})([;)\"'[:space:]]|\$)" <<<"${text}"
}

# calls <tool...>: a package script runs one of the tools as a command.
calls() {
  local scripts
  scripts=$(pkg_scripts)
  runs_tool "$@" <<<"${scripts}"
}

# shipped_test_dirs: the listed paths that are a test/ or tests/ directory of a bundled npm
# package, or lie inside one. A file named test or tests does not count, and neither does a
# test/ directory of src/ or of a plugin's own code, which the packages keep.
shipped_test_dirs() {
  local path
  while IFS= read -r path; do
    case "${path}" in
      */node_modules/*/test/* | */node_modules/*/tests/*) echo "${path}" ;;
      */node_modules/*/test | */node_modules/*/tests) if [ -d "${path}" ]; then echo "${path}"; fi ;;
    esac
  done
}

case_declared_dependencies() {
  write_creds "${KIBANA_PASS}" "${WUI_PASS}"
  install_ok "${DASHBOARD_PKG}"
  step "Declared dependencies"
  case "${FAMILY}" in
    deb)
      # preinst creates the account, so passwd is a Pre-Depends
      info "Pre-Depends: $(dpkg-query -W -f='${Pre-Depends}' "${NAME}"); Depends: $(dpkg-query -W -f='${Depends}' "${NAME}")"
      check "Pre-Depends is passwd only and there is no Depends" \
        [ "$(dpkg-query -W -f='${Pre-Depends}|${Depends}' "${NAME}")" = "passwd|" ]
      ;;
    rpm)
      local requires
      requires=$(rpm -qR "${NAME}" | grep -v '^rpmlib(' | sed 's/[[:space:]]*$//' | sort -u | tr '\n' ' ')
      info "Requires (without rpmlib): ${requires}"
      check "Requires is /bin/sh and the account tools only" \
        [ "${requires}" = "/bin/sh /usr/sbin/groupadd /usr/sbin/groupdel /usr/sbin/useradd /usr/sbin/userdel " ]
      ;;
  esac
  step "Package scripts run only builtins, coreutils and the declared tools"
  # An empty or missing script would pass every check_not below
  local script
  case "${FAMILY}" in
    deb)
      for script in preinst postinst prerm postrm; do
        check "dpkg keeps the ${script} script" test -s "/var/lib/dpkg/info/${NAME}.${script}"
      done
      ;;
  esac
  check "the package scripts are not empty" [ -n "$(pkg_scripts)" ]
  check_not "no script calls awk, ps, pgrep, openssl, curl, runuser or setcap" \
    calls awk ps pgrep openssl curl runuser setcap
  # grep and sed are Essential on Debian, but no script uses them any more
  check_not "no script calls grep, sed or find" calls grep sed find
  # The unit's launcher sources use_node, which reads node.options on every start
  check "use_node exists" test -f "${INSTALL_DIR}/bin/use_node"
  check_not "use_node reads node.options without grep or xargs" \
    runs_tool grep xargs <"${INSTALL_DIR}/bin/use_node"
  case "${FAMILY}" in
    deb)
      check_not "no script calls adduser or addgroup" calls adduser addgroup
      check "the SysV script exists" test -f "/usr/lib/systemd/system/${NAME}"
      check_not "the SysV script does not call ps" runs_tool ps <"/usr/lib/systemd/system/${NAME}"
      check "the service user has no login shell" \
        [ "$(getent passwd "${NAME}" | cut -d: -f6-7)" = "/nonexistent:/usr/sbin/nologin" ]
      ;;
    rpm)
      check "the scriptlets keep the %% operators" pkg_scripts_have '${json%%' '${INSTALLED_VER%%.*}'
      ;;
  esac
  step "node.options is kept on upgrade and the launchers carry the required Node.js options"
  case "${FAMILY}" in
    deb)
      check "node.options is a conffile" \
        grep -qxF "${CONFIG_DIR}/node.options" "/var/lib/dpkg/info/${NAME}.conffiles"
      ;;
    rpm)
      check "node.options is %config(noreplace)" \
        contains "$(rpm -q --qf '[%{FILENAMES} %{FILEFLAGS:fflags}\n]' "${NAME}")" \
        "${CONFIG_DIR}/node.options cn"
      ;;
  esac
  local launcher
  for launcher in opensearch-dashboards opensearch-dashboards-plugin opensearch-dashboards-keystore; do
    check "bin/${launcher} passes --unhandled-rejections=warn" \
      grep -qF 'OSD_NODE_OPTS_PREFIX="--unhandled-rejections=warn' "${INSTALL_DIR}/bin/${launcher}"
  done
  step "Payload"
  local list found
  case "${FAMILY}" in
    deb) list=$(dpkg -L "${NAME}") ;;
    rpm) list=$(rpm -ql "${NAME}") ;;
  esac
  check "the package lists its files" [ -n "${list}" ]
  found=$(shipped_test_dirs <<<"${list}")
  if [ -n "${found}" ]; then info "first test path: ${found%%$'\n'*}"; fi
  check "no test/ or tests/ directory of a bundled npm package is shipped" [ -z "${found}" ]
}

# pkg_scripts_have <text...>: every text is in the package scripts.
pkg_scripts_have() {
  local scripts text
  scripts=$(pkg_scripts)
  for text in "$@"; do
    contains "${scripts}" "${text}" || return 1
  done
}

# -----------------------------------------------------------------------------------------
# FULL setup: the dashboard with the manager and the indexer
#
# Only the dashboard is asserted. The siblings are installed with a check (a case means nothing
# without them), but whether they start is recorded as [INFO]: the manager does not start without
# WAZUH_INDEXER_MANAGER_PASSWORD, and the indexer may not publish everything -- theirs to fix. The
# dashboard is expected to follow the peers' export/ directories exactly: what is published there
# (or set by the operator in local.env) is resolved, what is not is named, and it starts only when
# both of its keys and the indexer CA are resolved.
# -----------------------------------------------------------------------------------------

# published <key>: the sibling that owns the key publishes it in its export/credentials.env.
published() {
  local file="${MANAGER_EXPORT}/credentials.env"
  case "$1" in WAZUH_INDEXER_*) file="${INDEXER_EXPORT}/credentials.env" ;; esac
  [ -f "${file}" ] && grep -Eq "^(export )?$1=" "${file}"
}

# available <key>: published by its sibling, or set by the operator in local.env.
available() {
  published "$1" || { [ -f "${LOCAL_ENV}" ] && grep -Eq "^(export )?$1=" "${LOCAL_ENV}"; }
}

# indexer_ca_available: the indexer publishes its CA, or the operator staged indexer-ca.pem.
indexer_ca_available() {
  [ -f "${INDEXER_EXPORT}/ca.pem" ] ||
    { [ -f "${INDEXER_CA_FILE}" ] && absent "${CERTS_DIR}/.indexer-ca.imported"; }
}

# sib_install <file> <name> [VAR=value...]: installs a sibling package. Its output goes to the log
# and to ${WORK}/install-<name>.out; the dashboard's install.out is left alone.
sib_install() {
  local file="$1" name="$2" rc=0
  shift 2
  case "${FAMILY}" in
    deb) env "$@" dpkg -i "${file}" >"${WORK}/install-${name}.out" 2>&1 || rc=$? ;;
    rpm) env "$@" rpm -ivh "${file}" >"${WORK}/install-${name}.out" 2>&1 || rc=$? ;;
  esac
  cat "${WORK}/install-${name}.out"
  return "${rc}"
}

# Installs the indexer with its demo certificates, starts it, waits for 9200 and initialises its
# security index. Everything after the install is [INFO].
indexer_up() {
  step "Install and start ${INDEXER}"
  check "${INDEXER} installs" sib_install "${INDEXER_PKG}" "${INDEXER}" GENERATE_CERTS=true
  if published WAZUH_INDEXER_KIBANASERVER_PASSWORD; then
    info "${INDEXER} published WAZUH_INDEXER_KIBANASERVER_PASSWORD"
  else
    info "${INDEXER} did not publish WAZUH_INDEXER_KIBANASERVER_PASSWORD"
  fi
  if [ -f "${INDEXER_EXPORT}/ca.pem" ]; then
    info "${INDEXER} published ${INDEXER_EXPORT}/ca.pem"
  else
    info "${INDEXER} did not publish ${INDEXER_EXPORT}/ca.pem"
  fi
  systemctl daemon-reload
  if timeout 200 systemctl enable --now "${INDEXER}" >/dev/null 2>&1; then
    info "${INDEXER} started"
  else
    info "${INDEXER} did not start: $(systemctl is-active "${INDEXER}" 2>/dev/null)"
    return 0
  fi
  local deadline=$((SECONDS + START_TIMEOUT)) code="000"
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    code=$(curl -sk -o /dev/null -w '%{http_code}' https://127.0.0.1:9200 2>/dev/null || true)
    [ "${code}" != "000" ] && break
    sleep 3
  done
  info "${INDEXER} on 9200 answers HTTP ${code}"
  if [ -x "${INDEXER_SECURITY_INIT}" ] &&
     timeout 300 "${INDEXER_SECURITY_INIT}" >"${WORK}/indexer-security-init.out" 2>&1; then
    info "indexer-security-init.sh succeeded"
  else
    info "indexer-security-init.sh failed or is missing: $(tail -n 1 "${WORK}/indexer-security-init.out" 2>/dev/null)"
  fi
}

# Installs the manager and tries to start it; the start is [INFO].
manager_up() {
  step "Install and start ${MANAGER}"
  check "${MANAGER} installs" sib_install "${MANAGER_PKG}" "${MANAGER}"
  if published WAZUH_MANAGER_WUI_PASSWORD; then
    info "${MANAGER} published WAZUH_MANAGER_WUI_PASSWORD"
  else
    info "${MANAGER} did not publish WAZUH_MANAGER_WUI_PASSWORD"
  fi
  systemctl daemon-reload
  local ts
  ts=$(date +%s)
  if timeout 120 systemctl start "${MANAGER}" >/dev/null 2>&1; then
    info "${MANAGER} started"
  else
    info "${MANAGER} did not start:"
    journalctl -u "${MANAGER}" --since "@${ts}" --no-pager 2>/dev/null |
      grep -E 'MISSING|INVALID|Unresolved|ERROR' | tail -n 5 | sed 's/^/  [INFO]   /' || true
  fi
}

# Installs the dashboard. It mints its own CA (the siblings no longer share one), unless rpm kept
# the certificate pair of a previous install.
dashboard_install() {
  step "Install ${NAME}"
  local kept_pair=0
  [ -f "${CERTS_DIR}/dashboard.pem" ] && kept_pair=1
  install_ok "${DASHBOARD_PKG}"
  if [ "${kept_pair}" -eq 1 ]; then
    check "the install keeps the pair rpm kept" \
      contains "$(cat "${WORK}/install.out")" "already holds a certificate pair"
  else
    check "the install log says: created the dashboard CA" \
      contains "$(cat "${WORK}/install.out")" "created the dashboard CA in ${CA_DIR}"
    check "export/ca.pem is the dashboard CA" same_file "${CA_DIR}/root-ca.pem" "${EXPORT_DIR}/ca.pem"
  fi
  check "${LEGACY_WAZUH_DIR} not created by ${NAME}" absent "${LEGACY_WAZUH_DIR}/ca"
  systemctl enable "${NAME}" >/dev/null 2>&1 || true
}

# expect_dashboard <label>: the pre-start verdict and the start outcome must match what the peers'
# export/ directories and local.env hold at this moment.
expect_dashboard() {
  local label="$1" key missing="" ca_missing=0
  step "Dashboard ${label}"
  for key in WAZUH_INDEXER_KIBANASERVER_PASSWORD WAZUH_MANAGER_WUI_PASSWORD; do
    if available "${key}"; then
      info "${key} is published: expected resolved"
    else
      info "${key} is not published: expected MISSING"
      missing="${missing} ${key}"
    fi
  done
  if indexer_ca_available; then
    info "the indexer CA is available: expected imported"
  else
    info "the indexer CA is not available: expected MISSING"
    ca_missing=1
  fi
  prestart
  check_not "no INVALID key" contains "${PRE_OUT}" "INVALID "
  check_not "nothing UNSAFE" contains "${PRE_OUT}" "UNSAFE "
  for key in WAZUH_INDEXER_KIBANASERVER_PASSWORD WAZUH_MANAGER_WUI_PASSWORD; do
    case " ${missing} " in
      *" ${key} "*) check "reports MISSING ${key}" contains "${PRE_OUT}" "MISSING ${key}" ;;
      *) check_not "does not report MISSING ${key}" contains "${PRE_OUT}" "MISSING ${key}" ;;
    esac
  done
  if [ "${ca_missing}" -eq 1 ]; then
    check "reports MISSING indexer-ca.pem" contains "${PRE_OUT}" "MISSING ${INDEXER_CA_FILE}"
  else
    check "indexer-ca.pem is in place" test -f "${INDEXER_CA_FILE}"
  fi
  case " ${missing} " in
    *" WAZUH_MANAGER_WUI_PASSWORD "*) ;;
    *) check "wazuh_core.hosts.default.password is in the keystore" ks_has wazuh_core.hosts.default.password ;;
  esac
  case " ${missing} " in
    *" WAZUH_INDEXER_KIBANASERVER_PASSWORD "*) ;;
    *) check "opensearch.password is in the keystore" ks_has opensearch.password ;;
  esac
  if [ -z "${missing}" ] && [ "${ca_missing}" -eq 0 ]; then
    check "prestart exits 0" prestart_rc_is 0
    check "systemctl start succeeds" svc_start
    check_running
  else
    check "prestart exits 1" prestart_rc_is 1
    check "systemctl start is refused" svc_start_refused
  fi
}

# [INFO] only: which CA each component publishes, whether the dashboard can reach the indexer, and
# the state of the three services.
full_info() {
  step "Setup state"
  local f conn
  for f in "${INDEXER_EXPORT}/ca.pem" "${MANAGER_EXPORT}/ca.pem"; do
    if [ ! -f "${f}" ]; then
      info "${f}: absent"
    else
      info "${f}: $(fingerprint "${f}")"
    fi
  done
  if absent "${LEGACY_WAZUH_DIR}"; then
    info "${LEGACY_WAZUH_DIR}: absent"
  else
    info "${LEGACY_WAZUH_DIR} exists (created by a sibling): $(ls -A "${LEGACY_WAZUH_DIR}" | tr '\n' ' ')"
  fi
  if curl -s -o /dev/null --cacert "${INDEXER_CA_FILE}" https://127.0.0.1:9200 2>/dev/null; then
    info "the indexer's TLS verifies against the dashboard's indexer-ca.pem"
  else
    info "the indexer's TLS does NOT verify against the dashboard's indexer-ca.pem (or it is down)"
  fi
  conn=$(journal_since "${CASE_STARTED}" | grep -cE 'ConnectionError|self.signed|unable to verify|certificate' || true)
  info "dashboard journal lines about the indexer connection or certificates: ${conn:-0}"
  for f in "${INDEXER}" "${MANAGER}" "${NAME}"; do
    info "${f}: $(systemctl is-active "${f}" 2>/dev/null)"
  done
}

# The kibanaserver password the indexer ships with, set the way an operator would when the indexer
# did not publish it.
readonly INDEXER_DEFAULT_KIBANA_PASS="kibanaserver"

# local_env_add <key> <value>: what an operator does when a sibling did not publish the key.
local_env_add() {
  install -m 0600 -o root -g root /dev/null "${LOCAL_ENV}.new"
  [ -f "${LOCAL_ENV}" ] && cat "${LOCAL_ENV}" >"${LOCAL_ENV}.new"
  printf '%s=%s\n' "$1" "$2" >>"${LOCAL_ENV}.new"
  mv "${LOCAL_ENV}.new" "${LOCAL_ENV}"
}

# run_order "<I|M|D> <I|M|D> <I|M|D>": installs the three in that order and checks the dashboard
# after every step once it is installed; then supplies what is still missing as an operator would
# and checks that the dashboard runs.
run_order() {
  local pkg installed_d=0 after=""
  for pkg in $1; do
    case "${pkg}" in
      I) indexer_up; after="${after:+${after}, }indexer" ;;
      M) manager_up; after="${after:+${after}, }manager" ;;
      D) dashboard_install; installed_d=1; after="${after:+${after}, }dashboard" ;;
    esac
    if [ "${installed_d}" -eq 1 ]; then expect_dashboard "after installing: ${after}"; fi
  done

  step "Certificates"
  check "dashboard.pem chains to the dashboard CA" \
    openssl verify -purpose sslserver -CAfile "${CA_DIR}/root-ca.pem" "${CERTS_DIR}/dashboard.pem"
  if [ -f "${INDEXER_EXPORT}/ca.pem" ]; then
    check "indexer-ca.pem is the indexer's published CA" same_file "${INDEXER_EXPORT}/ca.pem" "${INDEXER_CA_FILE}"
  else
    info "the indexer has no ${INDEXER_EXPORT}/ca.pem"
  fi
  if [ -f "${MANAGER_EXPORT}/ca.pem" ]; then
    check "manager-ca.pem is the manager's published CA" \
      same_file "${MANAGER_EXPORT}/ca.pem" "${CERTS_DIR}/manager-ca.pem"
  else
    info "the manager has no ${MANAGER_EXPORT}/ca.pem"
  fi

  if ! available WAZUH_INDEXER_KIBANASERVER_PASSWORD; then
    step "Operator supplies WAZUH_INDEXER_KIBANASERVER_PASSWORD (the indexer's default) in local.env"
    local_env_add WAZUH_INDEXER_KIBANASERVER_PASSWORD "${INDEXER_DEFAULT_KIBANA_PASS}"
  fi
  if ! available WAZUH_MANAGER_WUI_PASSWORD; then
    step "Operator supplies WAZUH_MANAGER_WUI_PASSWORD in local.env"
    local_env_add WAZUH_MANAGER_WUI_PASSWORD "${WUI_PASS}"
  fi
  if ! indexer_ca_available && [ -f "${INDEXER_OWN_CA}" ]; then
    step "Operator stages the indexer's own CA as indexer-ca.pem"
    rm -f "${CERTS_DIR}/.indexer-ca.imported"
    install -m 0640 -o root -g "${NAME}" "${INDEXER_OWN_CA}" "${INDEXER_CA_FILE}"
  fi
  expect_dashboard "with every credential available"
  full_info
}

case_order_imd() { run_order "I M D"; }
case_order_idm() { run_order "I D M"; }
case_order_mid() { run_order "M I D"; }
case_order_mdi() { run_order "M D I"; }
case_order_dim() { run_order "D I M"; }
case_order_dmi() { run_order "D M I"; }

# Installs the three without starting the siblings: removal and reinstall only need their files.
install_all_quiet() {
  step "Install ${INDEXER}, ${MANAGER} and ${NAME} (not started)"
  check "${INDEXER} installs" sib_install "${INDEXER_PKG}" "${INDEXER}"
  check "${MANAGER} installs" sib_install "${MANAGER_PKG}" "${MANAGER}"
  dashboard_install
}

case_full_remove() {
  install_all_quiet
  local f exported=()
  for f in "${INDEXER_EXPORT}"/* "${MANAGER_EXPORT}"/*; do
    [ -f "${f}" ] && exported+=("${f}")
  done
  info "files in the peers' export/ before the purge: ${exported[*]:-none}"
  step "Purge ${NAME}, the manager and the indexer still installed"
  check "${NAME} purge succeeds" pkg_remove
  check_not "${NAME} no longer registered" pkg_present
  for f in "${exported[@]}"; do
    check "${f} kept" test -f "${f}"
  done
  if [ "${FAMILY}" = deb ]; then
    check "${CONFIG_DIR} removed by purge" absent "${CONFIG_DIR}"
  else
    check "${EXPORT_DIR} removed by erase" absent "${EXPORT_DIR}"
  fi
}

case_full_reinstall() {
  install_all_quiet
  step "Purge and reinstall ${NAME}"
  check "${NAME} purge succeeds" pkg_remove
  dashboard_install
  if published WAZUH_MANAGER_WUI_PASSWORD; then
    # deb purged the keystore, so it is resolved again; rpm kept it.
    check "wazuh-internal-client is in the keystore again" ks_has wazuh_core.hosts.default.password
  else
    info "the manager did not publish WAZUH_MANAGER_WUI_PASSWORD; nothing to resolve again"
  fi
  if [ -f "${INDEXER_EXPORT}/ca.pem" ]; then
    check "the reinstall imported the indexer CA again" same_file "${INDEXER_EXPORT}/ca.pem" "${INDEXER_CA_FILE}"
  else
    info "the indexer did not publish ${INDEXER_EXPORT}/ca.pem; nothing to import again"
  fi
}

# -----------------------------------------------------------------------------------------
# Runner
# -----------------------------------------------------------------------------------------

RESULTS=()
PASSED=0
FAILED=0
SKIPPED=0

is_selected() {
  [ -z "${SELECTED}" ] && return 0
  case ",${SELECTED}," in *",$1,"*) return 0 ;; esac
  return 1
}

record() {
  RESULTS+=("$1|$2|$3|$4")
  case "$3" in
    PASS) PASSED=$((PASSED + 1)) ;;
    SKIP) SKIPPED=$((SKIPPED + 1)) ;;
    *) FAILED=$((FAILED + 1)) ;;
  esac
  printf '%-4s %-52s %-11s %s\n' "$1" "$2" "$3" "$4"
}

run_case() {
  local id="$1" title="$2" fn="$3" needs="$4"
  local log="${LOG_DIR}/${id}.log" rc started elapsed result

  if [ "${needs}" = dashboard-previous ] && [ -z "${DASHBOARD_PREV_PKG}" ]; then
    echo "SKIP: needs --dashboard-previous" >"${log}"
    record "${id}" "${title}" SKIP "-"
    return
  fi

  # Scratch data stays on a local filesystem: modes and root ownership must survive, which they do
  # not on a shared folder such as /vagrant.
  WORK=$(mktemp -d "/var/tmp/vm-test-matrix-${id}.XXXXXX")
  chmod 0700 "${WORK}"
  export WORK
  started=${SECONDS}
  local started_epoch
  started_epoch=$(date +%s)
  CASE_STARTED=${started_epoch}
  {
    echo "### ${id} ${title}"
    echo "### $(date -u '+%Y-%m-%dT%H:%M:%SZ') dashboard=${DASHBOARD_PKG}${DASHBOARD_PREV_PKG:+ previous=${DASHBOARD_PREV_PKG}}"
    if [ "${needs}" = full ]; then echo "### manager=${MANAGER_PKG} indexer=${INDEXER_PKG}"; fi
  } >"${log}"

  if [ "${VERBOSE}" -eq 1 ]; then
    (set -e; "${fn}") 2>&1 | tee -a "${log}"
    rc=${PIPESTATUS[0]}
  else
    (set -e; "${fn}") >>"${log}" 2>&1
    rc=$?
  fi

  if [ "${rc}" -ne 0 ]; then
    {
      echo
      echo "### case aborted with status ${rc}; diagnostics"
      systemctl status "${NAME}" --no-pager 2>&1 | head -20
      if [ "${needs}" = full ]; then
        systemctl status "${MANAGER}" "${INDEXER}" --no-pager 2>&1 | grep -E '^[^ ] |Active:'
      fi
      journalctl -u "${NAME}" --since "@${started_epoch}" --no-pager 2>/dev/null |
        grep -v 'agentkeepalive:deprecated' | tail -120
      ls -la "${CERTS_DIR}" "${CA_DIR}" "${EXPORT_DIR}" "${INDEXER_EXPORT}" "${MANAGER_EXPORT}" 2>&1
    } >>"${log}"
  fi

  echo >>"${log}"
  echo "### cleanup" >>"${log}"
  local clean_rc=0
  clean_host >>"${log}" 2>&1 || clean_rc=$?
  rm -rf "${WORK}"

  elapsed="$((SECONDS - started))s"
  if [ "${rc}" -eq 0 ] && [ "${clean_rc}" -eq 0 ]; then
    result=PASS
  elif [ "${rc}" -eq 0 ]; then
    result="FAIL(dirty)"
  else
    result=FAIL
  fi
  echo "### result: ${result} (${elapsed})" >>"${log}"
  record "${id}" "${title}" "${result}" "${elapsed}"
  if [ "${result}" != PASS ]; then
    grep -m1 '\[FAIL\]' "${log}" | sed 's/^ */       /' || true
    echo "       log: ${log}"
  fi
}

list_cases() {
  local entry id title fn needs note
  printf '%-4s %-52s %s\n' ID CASE NEEDS
  for entry in "${CASES[@]}"; do
    IFS='|' read -r id title fn needs <<<"${entry}"
    case "${needs}" in
      dashboard) note="--dashboard" ;;
      dashboard-previous) note="--dashboard, --dashboard-previous" ;;
      *) note="--dashboard, --manager, --indexer" ;;
    esac
    printf '%-4s %-52s %s\n' "${id}" "${title}" "${note}"
  done
}

usage() {
  sed -n '/^# Usage:/,/^# Exit status/p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
  echo "vm-test-matrix: $*" >&2
  exit 2
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --dashboard) DASHBOARD_PKG="${2-}"; shift 2 ;;
      --dashboard-previous) DASHBOARD_PREV_PKG="${2-}"; shift 2 ;;
      --manager) MANAGER_PKG="${2-}"; shift 2 ;;
      --indexer) INDEXER_PKG="${2-}"; shift 2 ;;
      --cases) SELECTED="${2-}"; shift 2 ;;
      --list) LIST_ONLY=1; shift ;;
      --clean-only) CLEAN_ONLY=1; shift ;;
      --log-dir) LOG_DIR="${2-}"; shift 2 ;;
      --start-timeout) START_TIMEOUT="${2-}"; shift 2 ;;
      --skip-tls) SKIP_TLS=1; shift ;;
      --verbose) VERBOSE=1; shift ;;
      --force) FORCE=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown option: $1 (see --help)" ;;
    esac
  done
}

family_of() {
  case "$1" in
    *.deb) echo deb ;;
    *.rpm) echo rpm ;;
    *) echo "" ;;
  esac
}

# dpkg first: a Debian-based host can have rpm installed as well.
detect_family() {
  if command -v dpkg-query >/dev/null 2>&1; then echo deb
  elif command -v rpm >/dev/null 2>&1; then echo rpm
  fi
}

# Checks shared by test runs and --clean-only. FAMILY must be set.
preflight_host() {
  [ "$(id -u)" = 0 ] || die "must run as root"
  local tool
  case "${FAMILY}" in
    deb) for tool in dpkg dpkg-query dpkg-deb apt-get; do
           command -v "${tool}" >/dev/null 2>&1 || die "${tool} not found: is this a Debian-based host?"
         done ;;
    rpm) command -v rpm >/dev/null 2>&1 || die "rpm not found: is this an RPM-based host?" ;;
  esac
  for tool in systemctl journalctl openssl runuser sha256sum timeout awk sed flock; do
    command -v "${tool}" >/dev/null 2>&1 || die "${tool} not found"
  done
  [ "$(cat /proc/1/comm 2>/dev/null)" = systemd ] || die "PID 1 is not systemd"

  if sibling_installed && [ "${SIBLINGS_MANAGED}" -ne 1 ]; then
    die "wazuh-indexer or wazuh-manager is installed but --manager/--indexer were not given; cleaning purges them. Use --force on a throwaway host"
  fi
}

preflight() {
  [ -n "${DASHBOARD_PKG}" ] || die "--dashboard is required"
  [ -f "${DASHBOARD_PKG}" ] || die "dashboard package not found: ${DASHBOARD_PKG}"
  DASHBOARD_PKG=$(readlink -f "${DASHBOARD_PKG}")
  FAMILY=$(family_of "${DASHBOARD_PKG}")
  [ -n "${FAMILY}" ] || die "cannot tell the package family from ${DASHBOARD_PKG} (.deb or .rpm)"
  if [ -n "${DASHBOARD_PREV_PKG}" ]; then
    [ -f "${DASHBOARD_PREV_PKG}" ] || die "previous dashboard package not found: ${DASHBOARD_PREV_PKG}"
    DASHBOARD_PREV_PKG=$(readlink -f "${DASHBOARD_PREV_PKG}")
    [ "$(family_of "${DASHBOARD_PREV_PKG}")" = "${FAMILY}" ] || die "--dashboard-previous must be a .${FAMILY} package"
  fi
  if [ -n "${MANAGER_PKG}${INDEXER_PKG}" ]; then
    [ -n "${MANAGER_PKG}" ] && [ -n "${INDEXER_PKG}" ] ||
      die "--manager and --indexer go together: the FULL cases need both"
    [ -f "${MANAGER_PKG}" ] || die "manager package not found: ${MANAGER_PKG}"
    [ -f "${INDEXER_PKG}" ] || die "indexer package not found: ${INDEXER_PKG}"
    MANAGER_PKG=$(readlink -f "${MANAGER_PKG}")
    INDEXER_PKG=$(readlink -f "${INDEXER_PKG}")
    [ "$(family_of "${MANAGER_PKG}")" = "${FAMILY}" ] || die "--manager must be a .${FAMILY} package"
    [ "$(family_of "${INDEXER_PKG}")" = "${FAMILY}" ] || die "--indexer must be a .${FAMILY} package"
    command -v curl >/dev/null 2>&1 || die "curl not found (needed by the FULL cases)"
  fi
  [[ "${START_TIMEOUT}" =~ ^[0-9]+$ ]] || die "--start-timeout must be a number of seconds"
  if [ -n "${SELECTED}" ]; then
    local id known entry
    for id in ${SELECTED//,/ }; do
      known=0
      for entry in "${CASES[@]}"; do [ "${entry%%|*}" = "${id}" ] && known=1; done
      [ "${known}" = 1 ] || die "unknown case: ${id} (see --list)"
      case "${id}" in
        F*) [ -n "${MANAGER_PKG}" ] || die "${id} is a FULL case: it needs --manager and --indexer" ;;
      esac
    done
  fi

  preflight_host

  local fstype
  fstype=$(stat -f -c '%T' "${LOG_DIR:-$(pwd)}" 2>/dev/null || echo unknown)
  case "${fstype}" in
    vboxsf|v9fs|9p|nfs*|fuse*|smb*|cifs)
      echo "vm-test-matrix: note: logs go to a ${fstype} mount; scratch data is kept in /var/tmp" >&2 ;;
  esac

}

print_summary() {
  local summary="${LOG_DIR}/summary.txt" entry id title result elapsed os
  os=$(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME}")
  {
    echo "wazuh-dashboard package test matrix"
    echo "Date:     $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "Host:     $(hostname) - ${os:-unknown} ($(uname -m)), family ${FAMILY}"
    echo "Dashboard: $(basename "${DASHBOARD_PKG}") ($(pkg_file_version "${DASHBOARD_PKG}"))"
    [ -n "${DASHBOARD_PREV_PKG}" ] && echo "Previous:  $(basename "${DASHBOARD_PREV_PKG}") ($(pkg_file_version "${DASHBOARD_PREV_PKG}"))"
    [ -n "${MANAGER_PKG}" ] && echo "Manager:   $(basename "${MANAGER_PKG}") ($(pkg_file_version "${MANAGER_PKG}"))"
    [ -n "${INDEXER_PKG}" ] && echo "Indexer:   $(basename "${INDEXER_PKG}") ($(pkg_file_version "${INDEXER_PKG}"))"
    [ -z "${MANAGER_PKG}" ] && echo "FULL cases not run: --manager and --indexer not given"
    echo
    printf '%-4s %-52s %-11s %s\n' ID CASE RESULT TIME
    printf '%s\n' "--------------------------------------------------------------------------------"
    for entry in "${RESULTS[@]}"; do
      IFS='|' read -r id title result elapsed <<<"${entry}"
      printf '%-4s %-52s %-11s %s\n' "${id}" "${title}" "${result}" "${elapsed}"
    done
    printf '%s\n' "--------------------------------------------------------------------------------"
    echo "Total: ${#RESULTS[@]}  Passed: ${PASSED}  Failed: ${FAILED}  Skipped: ${SKIPPED}"
    echo "Logs:  ${LOG_DIR}"
  } >"${summary}"
  echo
  cat "${summary}"
}

# Two runs on one host install and purge the same package under each other, and a cleanup must not
# run under a matrix either.
take_lock() {
  exec 9>/run/vm-test-matrix.lock
  flock -n 9 || die "another vm-test-matrix run is in progress on this host"
}

main() {
  parse_args "$@"
  if [ "${LIST_ONLY}" -eq 1 ]; then
    list_cases
    exit 0
  fi
  if [ -n "${MANAGER_PKG}${INDEXER_PKG}" ] || [ "${FORCE}" -eq 1 ]; then
    SIBLINGS_MANAGED=1
  fi
  if [ "${CLEAN_ONLY}" -eq 1 ]; then
    local given
    given=$(printf '%s\n' "${DASHBOARD_PKG}" "${MANAGER_PKG}" "${INDEXER_PKG}" | grep -m1 . || true)
    if [ -n "${given}" ]; then
      FAMILY=$(family_of "${given}")
      [ -n "${FAMILY}" ] || die "cannot tell the package family from ${given} (.deb or .rpm)"
    else
      FAMILY=$(detect_family)
      [ -n "${FAMILY}" ] || die "neither dpkg nor rpm found: cannot tell the package family of this host"
    fi
    preflight_host
    take_lock
    echo "Cleaning the host (family ${FAMILY}$([ "${SIBLINGS_MANAGED}" -eq 1 ] && echo ', with wazuh-manager and wazuh-indexer'))"
    if clean_host; then
      echo "Host clean"
      exit 0
    fi
    echo "Host NOT clean"
    exit 1
  fi

  preflight
  take_lock

  LOG_DIR="${LOG_DIR:-$(pwd)/vm-test-results-$(date +%Y%m%d-%H%M%S)}"
  mkdir -p "${LOG_DIR}" || die "cannot create ${LOG_DIR}"
  LOG_DIR=$(readlink -f "${LOG_DIR}")

  echo "Cleaning the host before the first case"
  clean_host >"${LOG_DIR}/initial-cleanup.log" 2>&1 ||
    die "the host could not be cleaned; see ${LOG_DIR}/initial-cleanup.log"

  echo
  printf '%-4s %-52s %-11s %s\n' ID CASE RESULT TIME
  local entry id title fn needs full_left=0
  for entry in "${CASES[@]}"; do
    IFS='|' read -r id title fn needs <<<"${entry}"
    is_selected "${id}" || continue
    if [ "${needs}" = full ] && [ -z "${MANAGER_PKG}" ]; then
      full_left=$((full_left + 1))
      continue
    fi
    run_case "${id}" "${title}" "${fn}" "${needs}"
  done
  if [ "${full_left}" -gt 0 ]; then echo "FULL cases not run: --manager and --indexer not given"; fi

  print_summary
  [ "${FAILED}" -eq 0 ]
}

main "$@"
