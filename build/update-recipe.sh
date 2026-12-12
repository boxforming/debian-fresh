#!/usr/bin/env bash
set -euo pipefail

package=${1:?Pass nginx or strongswan}
version=${2:?Pass the new upstream version}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
case "$package" in nginx|strongswan) ;; *) exit 2 ;; esac

project_dir=$(cd -- "$(dirname -- "$0")/.." && pwd)
recipe_dir="$project_dir/$package"
# shellcheck source=nginx/recipe.env
source "$recipe_dir/recipe.env"
# shellcheck source=build/source-inputs.sh
source "$project_dir/build/source-inputs.sh"
dpkg --compare-versions "$version" gt "$upstream_version"

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
cd "$work_dir"

case "$package" in
    nginx)
        url="https://nginx.org/download/nginx-$version.tar.gz"
        signature_url="$url.asc"
        ;;
    strongswan)
        url="https://download.strongswan.org/strongswan-$version.tar.bz2"
        signature_url="$url.sig"
        ;;
esac
tarball=${url##*/}
curl -fsSL --retry 2 --max-time 120 -o "$tarball" "$url"
curl -fsSL --retry 2 --max-time 60 -o "$tarball.asc" "$signature_url"

if [[ $package == nginx ]]; then
    mkdir -m 700 gnupg
    while read -r fingerprint key_url; do
        case "$fingerprint" in ''|\#*) continue ;; esac
        curl -fsSL --retry 2 --max-time 60 -o "$fingerprint.key" "$key_url"
        gpg --homedir "$PWD/gnupg" --batch --import "$fingerprint.key"
    done < "$recipe_dir/release-keys.list"
    gpg --homedir "$PWD/gnupg" --batch --status-fd 1 \
        --verify "$tarball.asc" "$tarball" > signature.status
    signer=$(awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }' signature.status)
    key_url=$(awk -v signer="$signer" '$1 == signer { print $2 }' "$recipe_dir/release-keys.list")
    if [[ -z $key_url ]]; then
        printf 'NGINX release signer is not pinned: %s\n' "$signer" >&2
        exit 1
    fi
    key_hash=$(sha256sum "$signer.key" | cut -d ' ' -f 1)

    [[ $module_revision =~ ^\+boxforming13\.([1-9][0-9]*)$ ]]
    next_module_revision="+boxforming13.$((BASH_REMATCH[1] + 1))"
else
    stable_tarball="strongswan_$stable_version.debian.tar.xz"
    download "https://security.debian.org/debian-security/pool/updates/main/s/strongswan/$stable_tarball" \
        "$stable_tarball" "$stable_packaging_sha256" "$stable_packaging_snapshot"
    tar -xf "$stable_tarball" debian/upstream/signing-key.asc
    verify_upstream_release "$tarball" debian/upstream/signing-key.asc "$upstream_signer"
fi

new_package_version="$version-0+boxforming13.1"
tarball_hash=$(sha256sum "$tarball" | cut -d ' ' -f 1)
signature_hash=$(sha256sum "$tarball.asc" | cut -d ' ' -f 1)

# Apply changes only after the release signature has passed verification.
edits=(
    -e "s|^upstream_version=.*|upstream_version=$version|"
    -e "s|^package_version=.*|package_version=$new_package_version|"
    -e "s|^upstream_tarball_sha256=.*|upstream_tarball_sha256=$tarball_hash|"
    -e "s|^upstream_signature_sha256=.*|upstream_signature_sha256=$signature_hash|"
)
if [[ $package == nginx ]]; then
    edits+=(
        -e "s|^module_revision=.*|module_revision=$next_module_revision|"
        -e "s|^upstream_key_url=.*|upstream_key_url=$key_url|"
        -e "s|^upstream_key_sha256=.*|upstream_key_sha256=$key_hash|"
        -e "s|^upstream_signer=.*|upstream_signer=$signer|"
    )
fi
sed "${edits[@]}" "$recipe_dir/recipe.env" > recipe.env
cp recipe.env "$recipe_dir/recipe.env"

{
    printf '%s (%s) %s; urgency=medium\n\n' "$package" "$new_package_version" "$suite"
    printf '  * Update to upstream %s.\n\n' "$version"
    printf ' -- Boxforming Package Builder <packages@boxforming.invalid>  %s\n\n' "$(LC_ALL=C date -Ru)"
    cat "$recipe_dir/changelog-entry"
} > changelog-entry
cp changelog-entry "$recipe_dir/changelog-entry"

python3 - "$package_version" "$new_package_version" "$upstream_version" "$version" \
    "$project_dir/README.md" "$recipe_dir/README.md" <<'PY'
from pathlib import Path
import sys

old_package, new_package, old_upstream, new_upstream, *documents = sys.argv[1:]
for document in documents:
    path = Path(document)
    text = path.read_text()
    updated = text.replace(old_package, new_package).replace(
        f"[{old_upstream}](https://nginx.org/en/download.html)",
        f"[{new_upstream}](https://nginx.org/en/download.html)",
    ).replace(f"nginx-abi-{old_upstream}-1", f"nginx-abi-{new_upstream}-1")
    if updated != text:
        path.write_text(updated)
PY
