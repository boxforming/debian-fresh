#!/usr/bin/env bash
set -euo pipefail

version=${1:?Pass the expected Debian package version}
arch=${2:?Pass the expected Debian package architecture}
test "$(dpkg --print-architecture)" = "$arch"
install -D -m 0644 /archive/boxforming-archive-keyring.gpg /etc/apt/keyrings/boxforming-archive-keyring.gpg
sed 's|^URIs: .*|URIs: file:/archive/|' /archive/boxforming.sources > /etc/apt/sources.list.d/boxforming.sources

# Test the packages and dependencies in a container without running the VPN daemon.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d

apt-get update -o APT::Update::Error-Mode=any
apt-get install -y -t boxforming-trixie strongswan charon-systemd strongswan-swanctl
for package in strongswan charon-systemd strongswan-swanctl libstrongswan strongswan-libcharon; do
    installed=$(dpkg-query -W -f='${Version}' "$package")
    if [[ $installed != "$version" ]]; then
        printf 'Expected %s %s, installed %s\n' "$package" "$version" "$installed" >&2
        exit 1
    fi
done
apt-get check
