#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 || ! -d $1 ]]; then
    printf 'Usage: bash %s EXISTING_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi

recipe_dir=$(cd -- "$(dirname -- "$0")" && pwd)
output_dir=$(cd -- "$1" && pwd)
# shellcheck source=recipe.env
source "$recipe_dir/recipe.env"

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
cd "$work_dir"

download() {
    local url=$1 file=$2 checksum=$3 fallback=${4:-}
    if ! curl --fail --silent --show-error --location --retry 2 --output "$file" "$url"; then
        if [[ -z $fallback ]]; then
            return 1
        fi
        curl --fail --silent --show-error --location --retry 2 --output "$file" "$fallback"
    fi
    printf '%s  %s\n' "$checksum" "$file" | sha256sum --check
}

source_tree="strongswan-$upstream_version"
orig_tarball="strongswan_$upstream_version.orig.tar.bz2"
stable_tarball="strongswan_$stable_version.debian.tar.xz"
reference_tarball="strongswan_$reference_version.debian.tar.xz"
security_pool=https://security.debian.org/debian-security/pool/updates/main/s/strongswan
debian_pool=https://deb.debian.org/debian/pool/main/s/strongswan
upstream_url="https://download.strongswan.org/$source_tree.tar.bz2"

download "$security_pool/$stable_tarball" "$stable_tarball" \
    "$stable_packaging_sha256" "$stable_packaging_snapshot"
download "$debian_pool/$reference_tarball" "$reference_tarball" \
    "$reference_packaging_sha256" "$reference_packaging_snapshot"
download "$upstream_url" "$orig_tarball" "$upstream_tarball_sha256"
download "$upstream_url.sig" "$orig_tarball.asc" "$upstream_signature_sha256"

mkdir stable reference
tar -xf "$stable_tarball" -C stable
tar -xf "$reference_tarball" -C reference

mkdir -m 700 gnupg
gpg --homedir "$PWD/gnupg" --batch --import stable/debian/upstream/signing-key.asc
gpg --homedir "$PWD/gnupg" --batch --status-fd 1 \
    --verify "$orig_tarball.asc" "$orig_tarball" > signature.status
awk -v signer="$upstream_signer" '
    $1 == "[GNUPG:]" && $2 == "VALIDSIG" && ($3 == signer || $NF == signer) { valid = 1 }
    END { exit !valid }
' signature.status

tar -xf "$orig_tarball"
cp -a stable/debian "$source_tree/"
while IFS= read -r path; do
    case "$path" in
        ''|\#*) continue ;;
    esac
    cp -p "reference/debian/$path" "$source_tree/debian/$path"
done < "$recipe_dir/packaging-overlay.list"

patch_directory="$source_tree/debian/patches"
while IFS= read -r patch_name; do
    if ! grep -Fxq -- "$patch_name" "$recipe_dir/patch-series"; then
        rm -- "$patch_directory/$patch_name"
    fi
done < "$patch_directory/series"
cp "$recipe_dir/patch-series" "$patch_directory/series"

patch --batch --fuzz=0 --directory "$source_tree" -p1 < "$recipe_dir/rules.patch"

cat "$recipe_dir/changelog-entry" stable/debian/changelog > "$source_tree/debian/changelog"
test "$(dpkg-parsechangelog --file "$source_tree/debian/changelog" --show-field Version)" = "$package_version"
test "$(dpkg-parsechangelog --file "$source_tree/debian/changelog" --show-field Distribution)" = "$suite"
dpkg --compare-versions "$stable_version" lt "$package_version"
# Debian's generated library dependencies use the bare upstream version as a floor.
dpkg --compare-versions "$upstream_version" le "$package_version"
dpkg --compare-versions "$package_version" lt "$reference_version"

dpkg-source --before-build "$source_tree"
dpkg-source -b "$source_tree"
cp "strongswan_$package_version.dsc" "strongswan_$package_version.debian.tar.xz" \
    "$orig_tarball" "$orig_tarball.asc" "$output_dir/"
