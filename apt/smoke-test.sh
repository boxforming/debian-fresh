#!/usr/bin/env bash
set -euo pipefail

arch=${1:?Pass the expected Debian package architecture}
nginx_version=${2:?Pass the expected nginx version}
strongswan_version=${3:?Pass the expected strongSwan version}
test "$(dpkg --print-architecture)" = "$arch"

# Prevent maintainer scripts from starting services in the test container.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d

# Start from Debian's nginx-extras and verify the upgrade preserves a local edit.
apt-get update -o APT::Update::Error-Mode=any
apt-get install -y --no-install-recommends nginx-extras curl ca-certificates
printf '\n# Boxforming upgrade fixture\n' >> /etc/nginx/nginx.conf

install -D -m 0644 /archive/boxforming-archive-keyring.gpg /etc/apt/keyrings/boxforming-archive-keyring.gpg
sed 's|^URIs: .*|URIs: file:/archive/|' /archive/boxforming.sources > /etc/apt/sources.list.d/boxforming.sources
apt-get update -o APT::Update::Error-Mode=any
mapfile -t nginx_modules < <(
    gzip -dc "/archive/dists/boxforming-trixie/main/binary-$arch/Packages.gz" |
        awk '/^Package: (libnginx-mod-|njs$)/ && $2 !~ /-dbgsym$/ { print $2 }'
)
apt-get install -y -t boxforming-trixie nginx nginx-core nginx-light nginx-full nginx-extras "${nginx_modules[@]}" \
    strongswan charon-systemd strongswan-swanctl

check_versions() {
    local version=$1 package installed
    shift
    for package in "$@"; do
        installed=$(dpkg-query -W -f='${Version}' "$package")
        if [[ $installed != "$version" ]]; then
            printf 'Expected %s %s, installed %s\n' "$package" "$version" "$installed" >&2
            return 1
        fi
    done
}

check_versions "$nginx_version" nginx nginx-common nginx-core nginx-light nginx-full nginx-extras libnginx-mod-stream
check_versions "$strongswan_version" strongswan charon-systemd strongswan-swanctl libstrongswan strongswan-libcharon
grep -Fx '# Boxforming upgrade fixture' /etc/nginx/nginx.conf
apt-get check
nginx -t
njs -v
nginx
trap 'nginx -s quit' EXIT
curl --silent --show-error --fail --retry 5 --retry-connrefused http://127.0.0.1/ >/dev/null
