#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
export base="https://raw.githubusercontent.com/dkaraush/tinyasr/$revision"
mkdir -p .build/tinyasr/{src/lid,include,models}
cd .build/tinyasr
fetch_tinyasr_blob() {
    local hash="$1" path="$2"
    if [[ -f "$path" && "$(git hash-object --no-filters "$path")" == "$hash" ]]; then return 0; fi
    curl --retry 3 -fsSL "$base/$path" -o "$path.part" || return 1
    if [[ "$(git hash-object --no-filters "$path.part")" != "$hash" ]]; then
        echo "Checksum mismatch for $path" >&2
        return 1
    fi
    mv "$path.part" "$path"
}
export -f fetch_tinyasr_blob
xargs -n2 -P5 /bin/bash -ec 'fetch_tinyasr_blob "$1" "$2"' _ < ../../Scripts/upstream.lock
MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --release --offline --features c-api
