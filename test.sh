#!/bin/zsh
set -eu
cd "$(dirname "$0")"

temporary_root="${TMPDIR:-/tmp}"
test_binary=$(mktemp "${temporary_root%/}/AppAtlasCatalogChecks.XXXXXXXX")
trap 'rm -f "$test_binary"' EXIT

swiftc -swift-version 5 \
    -module-cache-path "${temporary_root%/}/AppAtlasSwiftCache" \
    Sources/AppCatalog.swift Sources/Library.swift Tests/CatalogChecks.swift \
    -o "$test_binary"
"$test_binary"
