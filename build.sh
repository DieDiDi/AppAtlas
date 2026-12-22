#!/bin/zsh
set -eu
cd "$(dirname "$0")"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--universal" ) ]]; then
    print -u2 "Usage: $0 [--universal]"
    exit 2
fi

temporary_root="${TMPDIR:-/tmp}"
work_dir="$(mktemp -d "${temporary_root%/}/AppAtlasBuild.XXXXXX")"
trap 'rm -rf -- "$work_dir"' EXIT
cache_dir="${temporary_root%/}/AppAtlasSwiftCache"
architectures=("$(uname -m)")
if [[ ${1:-} == "--universal" ]]; then
    architectures=(arm64 x86_64)
fi

for arch in "${architectures[@]}"; do
    swiftc -swift-version 5 -O -target "$arch-apple-macos14.0" \
        -module-cache-path "$cache_dir" Sources/*.swift -o "$work_dir/$arch"
done

bundle="应用集.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
if [[ ${1:-} == "--universal" ]]; then
    lipo -create "$work_dir/arm64" "$work_dir/x86_64" -output "$bundle/MacOS/AppAtlas"
else
    install -m 755 "$work_dir/${architectures[1]}" "$bundle/MacOS/AppAtlas"
fi
cp Info.plist "$bundle/"
cp Resources/AppAtlas.icns "$bundle/Resources/"
cp LICENSE "$bundle/Resources/LICENSE.txt"
codesign --force --sign - "应用集.app"
codesign --verify --strict "应用集.app"
