#!/bin/zsh
set -eu
cd "$(dirname "$0")"
bundle="应用集.app/Contents"
temporary_root="${TMPDIR:-/tmp}"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" -module-cache-path "${temporary_root%/}/AppAtlasSwiftCache" Sources/*.swift -o "$bundle/MacOS/AppAtlas"
cp Info.plist "$bundle/"
cp Resources/AppAtlas.icns "$bundle/Resources/"
codesign --force --sign - "应用集.app"
