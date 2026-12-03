#!/bin/bash
# Runs inside the systemd container started by run_in_systemd_container.sh.
# Tests that an upgrade over a modified node.options keeps the operator's changes and
# that the server still runs with the Node.js options the dashboard needs, which the
# launchers pass.
#
# - DEB: node.options is a conffile, kept as an operator who answers "keep" would.
# - RPM: node.options is %config(noreplace), kept and the new one written as .rpmnew.
#
# Usage: test-upgrade-node-options.sh <package-name> <previous-version> <current-version>

set -euo pipefail

PACKAGE_NAME="$1"
PREVIOUS="$2"
VERSION="$3"

NAME="wazuh-dashboard"
CONFIG_DIR="/etc/wazuh-dashboard"
INSTALL_DIR="/usr/share/wazuh-dashboard"
NODE_OPTIONS_FILE="${CONFIG_DIR}/node.options"
USER_OPT="--max-old-space-size=3072"
REQUIRED_OPTS="--max-semi-space-size=64 --unhandled-rejections=warn"

fail() {
  echo "ERROR: $*"
  exit 1
}

if command -v dpkg >/dev/null 2>&1; then
  FAMILY=deb
elif command -v rpm >/dev/null 2>&1; then
  FAMILY=rpm
else
  fail "neither dpkg nor rpm is available"
fi

# The server's Node runs with <option>: use_node passes the options on its command line.
server_runs_with() {
  local pid
  pid=$(systemctl show -p MainPID --value "${NAME}" 2>/dev/null)
  [ -n "${pid}" ] && [ "${pid}" != 0 ] || return 1
  tr '\0' '\n' <"/proc/${pid}/cmdline" | grep -qxF -- "$1"
}

wait_for_server() {
  for _ in $(seq 1 30); do
    if systemctl is-active --quiet "${NAME}" && server_runs_with "$1"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

echo "Installing ${NAME} ${PREVIOUS}"
case "${FAMILY}" in
  deb)
    apt-get update
    apt-get install -y tar curl libcap2-bin gnupg apt-transport-https
    curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH |
      gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import
    chmod 644 /usr/share/keyrings/wazuh.gpg
    echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" |
      tee /etc/apt/sources.list.d/wazuh.list
    apt-get update
    apt-get -y install "${NAME}=${PREVIOUS}"
    ;;
  rpm)
    rpm --import https://packages.wazuh.com/key/GPG-KEY-WAZUH
    cat >/etc/yum.repos.d/wazuh.repo <<'EOF'
[wazuh]
gpgcheck=1
gpgkey=https://packages.wazuh.com/key/GPG-KEY-WAZUH
enabled=1
name=EL-$releasever - Wazuh
baseurl=https://packages.wazuh.com/4.x/yum/
protect=1
EOF
    dnf install -y "${NAME}-${PREVIOUS}"
    ;;
esac

systemctl daemon-reload
systemctl enable "${NAME}"
systemctl start "${NAME}"

echo "Changing node.options as an operator would, leaving out the options the package needs"
printf '%s\n' "${USER_OPT}" >"${NODE_OPTIONS_FILE}"

echo "Upgrading to ${VERSION} keeping the changed node.options"
case "${FAMILY}" in
  # As an operator who answers "keep" to the conffile prompt
  deb) dpkg -i --force-confdef --force-confold "/test-packages/${PACKAGE_NAME}" ;;
  rpm) dnf install -y "/test-packages/${PACKAGE_NAME}" ;;
esac

case "${FAMILY}" in
  deb) installed=$(dpkg-query -W -f='${Version}' "${NAME}") ;;
  rpm) installed=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "${NAME}") ;;
esac
case "${installed}" in
  "${VERSION}"*) echo "Package upgraded to ${installed}" ;;
  *) fail "installed version is ${installed}, expected ${VERSION}" ;;
esac

grep -qxF -- "${USER_OPT}" "${NODE_OPTIONS_FILE}" ||
  fail "node.options lost the operator's ${USER_OPT}"
echo "node.options keeps the operator's ${USER_OPT}"
echo "node.options files: $(cd "${CONFIG_DIR}" && echo node.options*)"

case "${FAMILY}" in
  deb)
    grep -qxF "${NODE_OPTIONS_FILE}" "/var/lib/dpkg/info/${NAME}.conffiles" ||
      fail "node.options is not a conffile"
    echo "node.options is a conffile"
    ;;
  rpm)
    # Capture first: piping into grep -q would close the pipe early, rpm would get SIGPIPE and
    # pipefail would fail the check even when the line matches.
    rpm_files=$(rpm -q --qf '[%{FILENAMES} %{FILEFLAGS:fflags}\n]' "${NAME}")
    grep -qxF "${NODE_OPTIONS_FILE} cn" <<<"${rpm_files}" ||
      fail "node.options is not %config(noreplace)"
    echo "node.options is %config(noreplace)"
    [ -f "${NODE_OPTIONS_FILE}.rpmnew" ] || fail "node.options.rpmnew was not written"
    echo "node.options.rpmnew was written"
    ;;
esac

for launcher in opensearch-dashboards opensearch-dashboards-plugin opensearch-dashboards-keystore; do
  grep -qF "OSD_NODE_OPTS_PREFIX=\"${REQUIRED_OPTS}" "${INSTALL_DIR}/bin/${launcher}" ||
    fail "bin/${launcher} does not pass ${REQUIRED_OPTS}"
  echo "bin/${launcher} passes ${REQUIRED_OPTS}"
done

systemctl restart "${NAME}"
wait_for_server "${USER_OPT}" ||
  fail "the server does not run with the operator's ${USER_OPT}"
echo "The server runs with the operator's ${USER_OPT}"
for opt in ${REQUIRED_OPTS}; do
  server_runs_with "${opt}" || fail "the server does not run with ${opt}"
  echo "The server runs with ${opt}"
done
