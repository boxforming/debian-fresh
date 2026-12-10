#!/usr/bin/env bash
set -euo pipefail

output_dir=${1:?Pass the module source output directory}
recipe_dir=$(cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=nginx/recipe.env
source "$recipe_dir/recipe.env"

mkdir -- "$output_dir"
output_dir=$(cd -- "$output_dir" && pwd)
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
cd "$work_dir"

# APT checks each pinned source against Debian's signed index and checksums.
printf 'deb-src http://deb.debian.org/debian %s main\n' "$suite" > /etc/apt/sources.list.d/module-sources.list
apt-get update -o APT::Update::Error-Mode=any
specs=()
while read -r module debian_version; do
    case "$module" in ''|\#*) continue ;; esac
    specs+=("$module=$debian_version")
done < "$recipe_dir/modules.list"
apt-get source --download-only "${specs[@]}"

release_date=$(dpkg-parsechangelog --file "$recipe_dir/changelog-entry" --show-field Date)
for spec in "${specs[@]}"; do
    module=${spec%%=*}
    debian_version=${spec#*=}
    version="$debian_version$module_revision"
    dpkg-source -x "${module}_${debian_version#*:}.dsc" "$module"
    mv "$module/debian/changelog" original-changelog
    {
        printf '%s (%s) %s; urgency=medium\n\n' "$module" "$version" "$suite"
        printf '  * Rebuild against Boxforming NGINX %s.\n\n' "$upstream_version"
        printf ' -- Boxforming Package Builder <packages@boxforming.invalid>  %s\n\n' "$release_date"
        cat original-changelog
    } > "$module/debian/changelog"

    dpkg-source -b "$module"
    mkdir "$output_dir/$module"
    cp "${module}_${version#*:}.dsc" "${module}_${version#*:}".debian.tar.* \
        "${module}"_*.orig*.tar.* "$output_dir/$module/"
done
