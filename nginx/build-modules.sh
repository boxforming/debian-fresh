#!/usr/bin/env bash
set -euo pipefail

source_dir=${1:?Pass the module source directory}
binary_dir=${2:?Pass the binary output directory}
recipe_dir=$(cd -- "$(dirname -- "$0")" && pwd)

printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d
apt-get install -y --no-install-recommends \
    "$binary_dir"/nginx_*.deb "$binary_dir"/nginx-common_*.deb \
    "$binary_dir"/nginx-dev_*.deb "$binary_dir"/libnginx-mod-stream_*.deb

while read -r module _; do
    case "$module" in ''|\#*) continue ;; esac
    bash "$recipe_dir/../build/build-binary.sh" "$source_dir/$module/"*.dsc "$binary_dir"
    if [[ $module == libnginx-mod-http-ndk ]]; then
        apt-get install -y --no-install-recommends \
            "$binary_dir"/libnginx-mod-http-ndk_*.deb "$binary_dir"/libnginx-mod-http-ndk-dev_*.deb
    fi
done < "$recipe_dir/modules.list"
