#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 3 || ! -d $1 || ! -d $2 || ! -d $3 ]]; then
    printf 'Usage: bash %s RECIPE_DIRECTORY SOURCE_ARTIFACT_DIRECTORY EXISTING_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi

recipe_dir=$(cd -- "$1" && pwd)
package_name=${recipe_dir##*/}
source_dir=$(cd -- "$2" && pwd)
output_dir=$(cd -- "$3" && pwd)
# shellcheck source=strongswan/recipe.env
source "$recipe_dir/recipe.env"
target_arch=${TARGET_ARCH:-amd64}

# This script runs as root in a fresh Debian container. Build as an unprivileged user.
# shellcheck source=/dev/null
. /etc/os-release
test "$ID" = debian
test "$VERSION_CODENAME" = "$suite"
test "$(dpkg --print-architecture)" = "$target_arch"
dsc="$source_dir/${package_name}_$package_version.dsc"

apt-get build-dep --yes "$dsc"

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
chown nobody:nogroup "$work_dir"
cd "$work_dir"

source_tree="$package_name-$upstream_version"
runuser -u nobody -- dpkg-source -x "$dsc" "$source_tree"
(
    cd "$source_tree"
    runuser -u nobody -- env HOME="$work_dir" dpkg-buildpackage --build=binary --no-sign
)

# Catch missing packages, mixed versions, and the omission of arch:all output.
for deb in *.deb; do
    test "$(dpkg-deb --field "$deb" Version)" = "$package_version"
    case "$(dpkg-deb --field "$deb" Architecture)" in
        "$target_arch"|all) ;;
        *) printf 'Unexpected architecture: %s\n' "$deb" >&2; exit 1 ;;
    esac
    dpkg-deb --field "$deb" Package
done > binary-packages
sed -n 's/^Binary: //p' "$dsc" | tr ',' '\n' | sed 's/^ *//' | sort > expected
grep -v -- '-dbgsym$' binary-packages | sort > actual
diff -u expected actual

cp -- ./*.deb ./*.buildinfo ./*.changes "$output_dir/"
