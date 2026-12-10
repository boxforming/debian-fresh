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

package_name=${PACKAGE_NAME:-strongswan}
case "$package_name" in
    nginx|strongswan) ;;
    *) printf 'Unsupported package: %s\n' "$package_name" >&2; exit 2 ;;
esac

signing_key=$APT_SIGNING_KEY
signing_passphrase=${APT_SIGNING_PASSPHRASE:-}
unset APT_SIGNING_KEY APT_SIGNING_PASSPHRASE

project_dir=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=nginx/recipe.env
source "$project_dir/$package_name/recipe.env"

fingerprint=${APT_SIGNING_FINGERPRINT^^}
[[ $fingerprint =~ ^[0-9A-F]{40}$ ]]
archive_suite="boxforming-$suite"
pages_url=${PAGES_URL%/}
# Git refs do not allow the tilde in the Debian version.
tag="$package_name-${package_version//\~/-}"
git check-ref-format "refs/tags/$tag"

shopt -s nullglob
amd64_artifact="$1/$package_name-$suite-amd64"
arm64_artifact="$1/$package_name-$suite-arm64"
if [[ ! -f $amd64_artifact/source/${package_name}_$package_version.dsc ]]; then
    printf 'Missing source package for %s %s\n' "$package_name" "$package_version" >&2
    exit 1
fi
diff -qr "$amd64_artifact/source" "$arm64_artifact/source"

declare -A versions=(["$package_name"]="$package_version")
retain_query="!\$Source ($package_name)"
if [[ $package_name == nginx ]]; then
    while read -r module debian_version; do
        case "$module" in ''|\#*) continue ;; esac
        version="$debian_version$module_revision"
        dsc="$amd64_artifact/source/modules/$module/${module}_${version#*:}.dsc"
        test "$(sed -n 's/^Version: //p' "$dsc")" = "$version"
        versions[$module]=$version
        retain_query+=", !\$Source ($module)"
    done < "$project_dir/nginx/modules.list"
fi

packages=()
for arch in amd64 arm64; do
    declare -A seen_sources=()
    candidates=("$1/$package_name-$suite-$arch"/binary/*.deb)
    if (( ${#candidates[@]} == 0 )); then
        printf 'Missing %s binary packages\n' "$arch" >&2
        exit 1
    fi
    for package in "${candidates[@]}"; do
        source_package=$(dpkg-deb --field "$package" Source)
        if [[ -z $source_package ]]; then
            source_package=$(dpkg-deb --field "$package" Package)
        fi
        source_package=${source_package%% *}
        test "$(dpkg-deb --field "$package" Version)" = "${versions[$source_package]:-}"
        seen_sources[$source_package]=1
        case "$(dpkg-deb --field "$package" Architecture)" in
            "$arch") packages+=("$package") ;;
            all)
                # Import the architecture-independent packages once.
                if [[ $arch == amd64 ]]; then
                    packages+=("$package")
                fi
                ;;
            *) printf 'Unexpected architecture: %s\n' "$package" >&2; exit 1 ;;
        esac
    done
    for source_package in "${!versions[@]}"; do
        if [[ ! ${seen_sources[$source_package]:-} ]]; then
            printf 'Missing %s binaries for %s\n' "$arch" "$source_package" >&2
            exit 1
        fi
    done
    unset seen_sources
done

mkdir -- "$2"
root=$(cd -- "$2" && pwd)
python3 - "$root" > "$root/config.json" <<'PY'
import json
import sys

json.dump({"rootDir": sys.argv[1]}, sys.stdout)
PY

export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill gpg-agent || true; rm -rf -- "$GNUPGHOME"' EXIT
printf '%s\n' "$signing_key" | gpg --batch --import
keyring="$root/boxforming-archive-keyring.gpg"
gpg --batch --export "$fingerprint" > "$keyring"
test -s "$keyring"

# Retain packages from the live, signed archive except for the sources being replaced.
aptly -config="$root/config.json" mirror create -architectures=amd64,arm64 \
    -keyring="$keyring" live "$pages_url" "$archive_suite" main
aptly -config="$root/config.json" mirror update -keyring="$keyring" live
aptly -config="$root/config.json" repo create -distribution="$archive_suite" -component=main boxforming
aptly -config="$root/config.json" repo import live boxforming "$retain_query"
aptly -config="$root/config.json" repo add boxforming "${packages[@]}"

nginx_version=$(aptly -config="$root/config.json" repo search -format='{{.Version}}' boxforming nginx | sort -u)
strongswan_version=$(aptly -config="$root/config.json" repo search -format='{{.Version}}' boxforming strongswan | sort -u)
test -n "$nginx_version"
test -n "$strongswan_version"
[[ $nginx_version != *$'\n'* && $strongswan_version != *$'\n'* ]]

aptly -config="$root/config.json" snapshot create "$tag" from repo boxforming
aptly -config="$root/config.json" publish snapshot \
    -architectures=amd64,arm64 -origin=Boxforming -label=Boxforming \
    -notautomatic=yes -butautomaticupgrades=yes -acquire-by-hash -skip-signing "$tag"

site="$root/public"
release="$site/dists/$archive_suite/Release"
cp "$keyring" "$site/"
gpg --batch --pinentry-mode loopback --passphrase-fd 3 --local-user "$fingerprint" \
    --output "${release%/*}/InRelease" --clearsign "$release" \
    3<<<"$signing_passphrase"
gpg --batch --pinentry-mode loopback --passphrase-fd 3 --local-user "$fingerprint" \
    --output "$release.gpg" --detach-sign "$release" \
    3<<<"$signing_passphrase"

cat > "$site/boxforming.sources" <<EOF
Types: deb
URIs: $pages_url/
Suites: $archive_suite
Components: main
Signed-By: /etc/apt/keyrings/boxforming-archive-keyring.gpg
EOF

python3 "$project_dir/apt/render-index.py" "$pages_url" "$fingerprint" \
    "$archive_suite" "$nginx_version" "$strongswan_version" \
    "https://github.com/$GITHUB_REPOSITORY/releases" > "$site/index.html"

if [[ -n ${GITHUB_OUTPUT:-} ]]; then
    printf 'version=%s\ntag=%s\nnginx_version=%s\nstrongswan_version=%s\n' \
        "$package_version" "$tag" "$nginx_version" "$strongswan_version" >> "$GITHUB_OUTPUT"
fi
