#!/usr/bin/env bash
set -euo pipefail

package=${1:?Pass nginx or strongswan}
: "${GITHUB_REPOSITORY:?Set the GitHub repository as OWNER/REPO}"
: "${BASE_BRANCH:?Set the default branch}"

project_dir=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"

case "$package" in
    nginx)
        version=$(curl -fsSL --retry 2 --max-time 60 https://nginx.org/en/download.html |
            python3 -c '
import re
import sys

page = sys.stdin.read()
section = re.search(r"<h4>\s*Stable version\s*</h4>(.*?)(?:<h4\b|$)", page, re.S)
if not section:
    sys.exit("NGINX stable download section not found")
versions = set(re.findall(r"href=\"/download/nginx-([0-9]+\.[0-9]+\.[0-9]+)\.tar\.gz\"", section[1]))
if len(versions) != 1:
    sys.exit("Expected exactly one NGINX stable source version")
print(versions.pop())
')
        upstream_page=https://nginx.org/en/download.html
        ;;
    strongswan)
        version=$(gh api 'repos/strongswan/strongswan/releases?per_page=100' |
            jq -er '
                [ .[] | select(.draft == false and .prerelease == false) | .tag_name
                  | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$")) ]
                | max_by(split(".") | map(tonumber))
            ')
        upstream_page="https://github.com/strongswan/strongswan/releases/tag/$version"
        ;;
    *) printf 'Unsupported package: %s\n' "$package" >&2; exit 2 ;;
esac
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]

current=$(sed -n 's/^upstream_version=//p' "$package/recipe.env")
[[ $current =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if ! dpkg --compare-versions "$version" gt "$current"; then
    printf '%s: upstream %s, pinned %s. No update.\n' "$package" "$version" "$current"
    exit 0
fi

branch="updates/$package-$version"
title="Update $package to $version"
existing=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/pulls?state=all&per_page=100" |
    jq -r --arg branch "$branch" --arg package "$package" --arg version "$version" '
        ($version | gsub("\\."; "[.]")) as $exact_version
        | [ .[][] | select(
            .head.ref == $branch or
            (.title | ascii_downcase |
                test("(^|[^a-z0-9-])" + $package + "($|[^a-z0-9-])") and
                test("(^|[^0-9.])" + $exact_version + "($|[^a-z0-9.])"))
        ) | .html_url ] | first // empty
    ')
if [[ -n $existing ]]; then
    printf '%s %s already has a pull request: %s\n' "$package" "$version" "$existing"
    exit 0
fi

# If a previous run pushed the branch but did not open the PR, pick up that branch.
remote_branch=$(git ls-remote --heads origin "refs/heads/$branch")
if [[ -n $remote_branch ]]; then
    git fetch origin "refs/heads/$branch"
    git switch --detach FETCH_HEAD
    grep -Fxq "upstream_version=$version" "$package/recipe.env"
else
    git switch -c "$branch"
    bash build/update-recipe.sh "$package" "$version"
    git add -- "$package/recipe.env" "$package/changelog-entry" "$package/README.md" README.md
    git -c user.name='github-actions[bot]' \
        -c user.email='41898282+github-actions[bot]@users.noreply.github.com' commit -m "$title"
    git push origin "HEAD:refs/heads/$branch"
fi

# A dispatch runs automatically even when the PR event would need approval.
sha=$(git rev-parse HEAD)
build_url=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow "$package.yml" \
    --branch "$branch" --commit "$sha" --event workflow_dispatch --limit 1 \
    --json url --jq '.[0].url // empty')
if [[ -z $build_url ]]; then
    build_url=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$package.yml/dispatches" \
        -f ref="$branch" -F return_run_details=true --jq .html_url)
fi
[[ $build_url == https://github.com/"$GITHUB_REPOSITORY"/actions/runs/* ]]

gh pr create --repo "$GITHUB_REPOSITORY" --base "$BASE_BRANCH" --head "$branch" \
    --draft --title "$title" --body "$(cat <<EOF
Detected upstream [$package $version]($upstream_page), newer than the pinned $current.

The upstream tarball signature was verified before updating the recipe. Review the packaging patches and the [candidate build on amd64 and arm64]($build_url) before merging.

Publishing to the signed APT repository remains a separate manual workflow.
EOF
)"
