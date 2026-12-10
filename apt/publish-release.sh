#!/usr/bin/env bash
set -euo pipefail

artifact=${1:?Pass the downloaded build artifact directory}
: "${RELEASE_TAG:?Set the release tag}"
: "${PACKAGE_VERSION:?Set the Debian package version}"
: "${BUILD_SHA:?Set the source build commit}"
: "${RUN_ID:?Set the source build run ID}"
export GH_REPO=${GITHUB_REPOSITORY:?Set the GitHub repository as OWNER/REPO}

if ! tag_commit=$(gh api "repos/$GH_REPO/commits/tags/$RELEASE_TAG" --jq .sha) ||
    [[ $tag_commit != "$BUILD_SHA" ]]; then
    printf 'Tag %s must point to build commit %s.\n' "$RELEASE_TAG" "$BUILD_SHA" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
package_name=${PACKAGE_NAME:-strongswan}
asset="$package_name-trixie-amd64-arm64.tar.gz"
mkdir -p "$work/bundle/binary"
cp -a "$artifact/$package_name-trixie-amd64/source" "$work/bundle/source"
for arch in amd64 arm64; do
    cp -a "$artifact/$package_name-trixie-$arch/binary" "$work/bundle/binary/$arch"
done
# Use the same archive bytes if an approved publish is retried.
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -C "$work/bundle" -cf - source binary | gzip -n > "$work/$asset"
cd "$work"
sha256sum "$asset" > SHA256SUMS

if gh release view "$RELEASE_TAG" >/dev/null; then
    mkdir existing
    gh release download "$RELEASE_TAG" --pattern "$asset" --dir existing
    if ! cmp -s "$asset" "existing/$asset"; then
        printf 'Release %s already contains a different build; bump the Debian revision.\n' "$RELEASE_TAG" >&2
        exit 1
    fi
else
    gh release create "$RELEASE_TAG" "$asset" SHA256SUMS \
        --verify-tag --title "$package_name $PACKAGE_VERSION for Trixie (amd64 and arm64)" \
        --notes "Source and binary packages from [build run $RUN_ID]($GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$RUN_ID)."
fi
