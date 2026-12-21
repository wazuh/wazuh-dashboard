#!/bin/bash

# Wazuh package generator
# Copyright (C) 2022, Wazuh Inc.
#
# This program is a free software; you can redistribute it
# and/or modify it under the terms of the GNU General Public
# License (version 2) as published by the FSF - Free Software
# Foundation.

set -e

# Inputs
version="$1"
revision="$2"
architecture="$3"
verbose="$4"

source /usr/local/lib/wazuh/run-with-retry.sh

if [ "$verbose" = "debug" ]; then
  set -x
fi

# Folders
tmp_dir="/tmp"
out_dir="/output"
config_path="${tmp_dir}/config"
applications_dir="${tmp_dir}/applications"
base_dir="${tmp_dir}/base"

log() {
  if [ "$verbose" = "info" ] || [ "$verbose" = "debug" ]; then
    echo "$@"
  fi
}

clean() {
  exit_code=$?
  # Clean the files
  rm -rf "${applications_dir}" "${base_dir}"
  trap '' EXIT
  exit ${exit_code}
}

trap clean INT
trap clean EXIT

js-file() {
  echo "./plugins/$1/target/public/$1.$2.js"
}

# Set modes from content, not from the npm archives or the build umask:
# directories 755, files 644, scripts (#!) and ELF binaries 755.
normalize-modes() {
  find "$1" -type d -exec chmod 755 {} +
  find "$1" -type f -exec chmod 644 {} +
  find "$1" -type f -print0 | (
    export LC_ALL=C
    while IFS= read -r -d '' file; do
      magic=''
      IFS= read -r -N 4 magic <"$file" || true
      if [[ "$magic" == '#!'* || "$magic" == $'\x7fELF' ]]; then
        printf '%s\0' "$file"
      fi
    done
  ) | xargs -0 -r chmod 755
}

# Paths
current_path="$(
  cd $(dirname $0)
  pwd -P
)"

# -----------------------------------------------------------------------------
cd $tmp_dir

rm -rf "${applications_dir}" "${base_dir}"
mkdir -p "${applications_dir}" "${base_dir}"

log
log "Extracting packages"
log

packages_list=(app base security reportPlugin securityAnalytics alerting notifications)
packages_names=("Wazuh plugins" "Wazuh Dashboard" "Security plugin" "Report plugin" "Security analytics plugin" "Alerting plugin" "Notifications plugin")

for i in "${!packages_list[@]}"; do
  package_var="${packages_list[$i]}"
  package_name="${packages_names[$i]}"
  if [[ "$package_var" == "base" ]]; then
    wzd_package_name=$(unzip -l "packages/${package_var}.zip" | awk 'NR==4 {print $4}')
    unzip -o -q "packages/${package_var}.zip" -d "${base_dir}"
  else
    unzip -o -q "packages/${package_var}.zip" -d "${applications_dir}"
  fi
done

cd "${base_dir}"

log
log "Installing plugins"
log

tar -zxf $wzd_package_name
directory_name=$(ls -td */ | head -1)
cd $directory_name
plugins=$(ls $tmp_dir/applications)' '$(cat $current_path/plugins)
for plugin in $plugins; do
  if [[ $plugin =~ .*\.zip ]]; then
    install="file://${tmp_dir}/applications/${plugin}"
  else
    install=$plugin
  fi
  log "Installing ${plugin} plugin"
  if ! run_with_retry bin/opensearch-dashboards-plugin install "${install}" --allow-root >/dev/null; then
    echo "Plugin ${plugin} installation failed"
    exit 1
  fi
  log "Plugin ${plugin} installed successfully"
  log
done

log
log "Replacing application categories"
log

category_explore='{id:"explore",label:"Explore",order:100,euiIconType:"search"}'
category_label_indexer_management='defaultMessage:"Indexer management"'

# Replace app category to Maps app
sed -i -e "s|category:{id:\"opensearch\",label:\"OpenSearch Plugins\",order:2e3}|category:${category_explore}|" $(js-file "customImportMapDashboards" "plugin")

# Replace app category to Index Management app
sed -i -e "s|defaultMessage:\"Management\"|${category_label_indexer_management}|g" $(js-file "indexManagementDashboards" "plugin")

log
log "Recreating plugin files"
log

# Generate compressed files
files_to_recreate=(
  $(js-file "customImportMapDashboards" "plugin")
  $(js-file "indexManagementDashboards" "plugin")
)

for value in "${files_to_recreate[@]}"; do
  gzip -c -9 "$value" >"$value.gz"
  brotli -c -q 11 -f "$value" >"$value.br"
done

log
log "Patching the Reporting plugin"
log

# Backport of opensearch-project/dashboards-reporting#649, released in 3.4.0.0 and not in 2.x:
# a saved search report failed with "Cannot read properties of undefined (reading 'length')"
# when a hit had no value for a date field of the index pattern, for example when a selected
# column is named like an unselected top-level date field (predecoder.timestamp and timestamp).
# This is server code, so there are no compressed files to recreate.
reporting_data_helpers=./plugins/reportsDashboards/server/routes/utils/dataReportHelpers.js
sed -i -e 's|dateValue\.length !== 0|dateValue?.length !== 0|g' "$reporting_data_helpers"
if grep -q 'dateValue\.length !== 0' "$reporting_data_helpers" ||
  ! grep -q 'dateValue?\.length !== 0' "$reporting_data_helpers"; then
  echo "Could not patch the date checks of ${reporting_data_helpers}"
  exit 1
fi

log
log "Adding configuration files"
log

cp -f $config_path/opensearch_dashboards.prod.yml config/opensearch_dashboards.yml
cp -f $config_path/node.options.prod config/node.options

# The options the dashboard needs go into the launchers, not into node.options: the
# packages keep a modified node.options on upgrade, which would then miss a new option.
# use_node reads node.options after OSD_NODE_OPTS_PREFIX, so a value set there still wins.
required_node_opts="--unhandled-rejections=warn"
sed -i "s|OSD_NODE_OPTS_PREFIX=\"|OSD_NODE_OPTS_PREFIX=\"${required_node_opts} |" \
  bin/opensearch-dashboards bin/opensearch-dashboards-plugin
sed -i "s|^OSD_USE_NODE_JS_FILE_PATH=|OSD_NODE_OPTS_PREFIX=\"${required_node_opts}\" OSD_USE_NODE_JS_FILE_PATH=|" \
  bin/opensearch-dashboards-keystore
for launcher in opensearch-dashboards opensearch-dashboards-plugin opensearch-dashboards-keystore; do
  if ! grep -q -- "OSD_NODE_OPTS_PREFIX=\"${required_node_opts}" "bin/${launcher}"; then
    echo "Could not add the required Node.js options to bin/${launcher}"
    exit 1
  fi
done

log
log "Adding credentials resolver"
log

# The credentials resolver: a launcher and the program it runs on the bundled Node.
install -m 750 "${tmp_dir}/credentials/resolve-credentials" bin/resolve-credentials
install -m 644 "${tmp_dir}/credentials/resolve-credentials.js" bin/resolve-credentials.js

log
log "Adding credentials resolver"
log

# The credentials resolver: a launcher and the program it runs on the bundled Node.
install -m 750 "${tmp_dir}/credentials/resolve-credentials" bin/resolve-credentials
install -m 644 "${tmp_dir}/credentials/resolve-credentials.js" bin/resolve-credentials.js

log
log "Adding credentials resolver"
log

# The credentials resolver: a launcher and the program it runs on the bundled Node.
install -m 750 "${tmp_dir}/credentials/resolve-credentials" bin/resolve-credentials
install -m 644 "${tmp_dir}/credentials/resolve-credentials.js" bin/resolve-credentials.js

log
log "Fixing shebangs"
log
# TODO: investigate to remove this if possible
# Fix ambiguous shebangs (necessary for RPM building)
grep -rnwl './node_modules/' './plugins/' -e '#!/usr/bin/env python$' | xargs -I {} sed -i 's/#!\/usr\/bin\/env python/#!\/usr\/bin\/env python3/g' {}
grep -rnwl './node_modules/' './plugins/' -e '#!/usr/bin/python$' | xargs -I {} sed -i 's/#!\/usr\/bin\/python/#!\/usr\/bin\/python3/g' {}

log
log "Normalizing file modes"
log

mkdir -p $out_dir
cp ${current_path}/VERSION.json .
normalize-modes .

log
log "Compressing final package"
log

tar -czf $out_dir/wazuh-dashboard-$version-$revision-linux-$architecture.tar.gz *

log Done!
