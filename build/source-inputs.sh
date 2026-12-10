#!/usr/bin/env bash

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

verify_upstream_release() {
    local tarball=$1 key=$2 fingerprint=$3
    mkdir -m 700 gnupg
    gpg --homedir "$PWD/gnupg" --batch --import "$key"
    gpg --homedir "$PWD/gnupg" --batch --status-fd 1 \
        --verify "$tarball.asc" "$tarball" > signature.status
    awk -v signer="$fingerprint" '
        $1 == "[GNUPG:]" && $2 == "VALIDSIG" && ($3 == signer || $NF == signer) { valid = 1 }
        END { exit !valid }
    ' signature.status
}
