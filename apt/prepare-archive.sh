#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 || ! -d $1 || -e $2 ]]; then
    printf 'Usage: bash %s BUILD_ARTIFACT_DIRECTORY NEW_APTLY_DIRECTORY\n' "$0" >&2
    exit 2
fi

: "${APT_SIGNING_KEY:?Set the armored APT signing key}"
: "${APT_SIGNING_FINGERPRINT:?Set the primary APT key fingerprint}"
: "${PAGES_URL:?Set the public GitHub Pages URL}"
: "${GITHUB_REPOSITORY:?Set the GitHub repository as OWNER/REPO}"

signing_key=$APT_SIGNING_KEY
signing_passphrase=${APT_SIGNING_PASSPHRASE:-}
unset APT_SIGNING_KEY APT_SIGNING_PASSPHRASE

project_dir=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=strongswan/recipe.env
source "$project_dir/strongswan/recipe.env"

fingerprint=${APT_SIGNING_FINGERPRINT^^}
[[ $fingerprint =~ ^[0-9A-F]{40}$ ]]
archive_suite="boxforming-$suite"
# Git refs do not allow the tilde in the Debian version.
tag="strongswan-${package_version//\~/-}"
git check-ref-format "refs/tags/$tag"

shopt -s nullglob
packages=("$1"/binary/*.deb)
if (( ${#packages[@]} == 0 )) || [[ ! -f $1/source/strongswan_$package_version.dsc ]]; then
    printf 'Missing binary packages or source for strongswan %s\n' "$package_version" >&2
    exit 1
fi
for package in "${packages[@]}"; do
    test "$(dpkg-deb --field "$package" Version)" = "$package_version"
    case "$(dpkg-deb --field "$package" Architecture)" in
        "$target_arch"|all) ;;
        *) printf 'Unexpected architecture: %s\n' "$package" >&2; exit 1 ;;
    esac
done

mkdir -- "$2"
root=$(cd -- "$2" && pwd)
python3 - "$root" > "$root/config.json" <<'PY'
import json
import sys

json.dump({"rootDir": sys.argv[1]}, sys.stdout)
PY

aptly -config="$root/config.json" repo create -distribution="$archive_suite" -component=main strongswan
aptly -config="$root/config.json" repo add strongswan "${packages[@]}"
aptly -config="$root/config.json" snapshot create "$tag" from repo strongswan
aptly -config="$root/config.json" publish snapshot \
    -architectures="$target_arch" -origin=Boxforming -label=Boxforming \
    -notautomatic=yes -butautomaticupgrades=yes -acquire-by-hash -skip-signing "$tag"

export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill gpg-agent || true; rm -rf -- "$GNUPGHOME"' EXIT
printf '%s\n' "$signing_key" | gpg --batch --import
site="$root/public"
release="$site/dists/$archive_suite/Release"
gpg --batch --export "$fingerprint" > "$site/boxforming-archive-keyring.gpg"
test -s "$site/boxforming-archive-keyring.gpg"
gpg --batch --pinentry-mode loopback --passphrase-fd 3 --local-user "$fingerprint" \
    --output "${release%/*}/InRelease" --clearsign "$release" \
    3<<<"$signing_passphrase"
gpg --batch --pinentry-mode loopback --passphrase-fd 3 --local-user "$fingerprint" \
    --output "$release.gpg" --detach-sign "$release" \
    3<<<"$signing_passphrase"

pages_url=${PAGES_URL%/}
cat > "$site/boxforming.sources" <<EOF
Types: deb
URIs: $pages_url/
Suites: $archive_suite
Components: main
Architectures: $target_arch
Signed-By: /etc/apt/keyrings/boxforming-archive-keyring.gpg
EOF

python3 "$project_dir/apt/render-index.py" "$pages_url" "$fingerprint" \
    "$package_version" "$archive_suite" "$target_arch" \
    "https://github.com/$GITHUB_REPOSITORY/releases/tag/$tag" > "$site/index.html"

if [[ -n ${GITHUB_OUTPUT:-} ]]; then
    printf 'version=%s\ntag=%s\n' "$package_version" "$tag" >> "$GITHUB_OUTPUT"
fi
