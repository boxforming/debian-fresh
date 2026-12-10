#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 || ! -d $1 ]]; then
    printf 'Usage: bash %s EXISTING_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi

recipe_dir=$(cd -- "$(dirname -- "$0")" && pwd)
output_dir=$(cd -- "$1" && pwd)
# shellcheck source=nginx/recipe.env
source "$recipe_dir/recipe.env"
# shellcheck source=build/source-inputs.sh
source "$recipe_dir/../build/source-inputs.sh"

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
cd "$work_dir"

source_tree="nginx-$upstream_version"
orig_tarball="nginx_$upstream_version.orig.tar.gz"
stable_tarball="nginx_$stable_version.debian.tar.xz"
reference_tarball="nginx_$reference_version.debian.tar.xz"
security_pool=https://security.debian.org/debian-security/pool/updates/main/n/nginx
debian_pool=https://deb.debian.org/debian/pool/main/n/nginx
upstream_url="https://nginx.org/download/$source_tree.tar.gz"

download "$security_pool/$stable_tarball" "$stable_tarball" \
    "$stable_packaging_sha256" "$stable_packaging_snapshot"
download "$debian_pool/$reference_tarball" "$reference_tarball" \
    "$reference_packaging_sha256" "$reference_packaging_snapshot"
download "$upstream_url" "$orig_tarball" "$upstream_tarball_sha256"
download "$upstream_url.asc" "$orig_tarball.asc" "$upstream_signature_sha256"
download "$upstream_key_url" upstream.key "$upstream_key_sha256"
verify_upstream_release "$orig_tarball" upstream.key "$upstream_signer"

mkdir stable reference
tar -xf "$stable_tarball" -C stable
tar -xf "$reference_tarball" -C reference
tar -xf "$orig_tarball"

debian_dir="$source_tree/debian"
cp -a stable/debian "$debian_dir"
cat upstream.key >> "$debian_dir/upstream/signing-key.asc"
cp reference/debian/nginx-doc.docs "$debian_dir/"

# The listed Trixie CVE backports are already covered by the new stable release.
while IFS= read -r patch_name; do
    if [[ $patch_name == CVE-* ]]; then
        grep -Fq -- "${patch_name%%.*}" "$source_tree/CHANGES"
    fi
    if [[ $patch_name != nginx-fix-pidfile.patch ]]; then
        rm -- "$debian_dir/patches/$patch_name"
    fi
done < stable/debian/patches/series
cp reference/debian/patches/nginx-ssl_cert_cb_yield.patch "$debian_dir/patches/"
printf '%s\n' nginx-fix-pidfile.patch nginx-ssl_cert_cb_yield.patch > "$debian_dir/patches/series"

# Trixie's separately packaged modules depend on the old nginx ABI.
awk 'BEGIN { RS = ""; ORS = "\n\n" } !/^Package: nginx-(extras|full|light)\n/' \
    stable/debian/control > "$debian_dir/control"
cp "$recipe_dir/tests-control" "$debian_dir/tests/control"
sed -i "s/^nginx:abi=.*/nginx:abi=nginx-abi-$upstream_version-1/" "$debian_dir/libnginx-mod.abisubstvars"

cat "$recipe_dir/changelog-entry" stable/debian/changelog > "$debian_dir/changelog"
test "$(dpkg-parsechangelog --file "$debian_dir/changelog" --show-field Version)" = "$package_version"
test "$(dpkg-parsechangelog --file "$debian_dir/changelog" --show-field Distribution)" = "$suite"
dpkg --compare-versions "$stable_version" lt "$package_version"
dpkg --compare-versions "$upstream_version" le "$package_version"

dpkg-source --before-build "$source_tree"
dpkg-source -b "$source_tree"
cp "nginx_$package_version.dsc" "nginx_$package_version.debian.tar.xz" \
    "$orig_tarball" "$orig_tarball.asc" "$output_dir/"
