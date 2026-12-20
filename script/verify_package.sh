#!/bin/bash
# Check the packaged app without accessing other applications or the user's desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/FoldSpace.app"
if [[ $# -gt 0 ]]; then app="$1"; fi
bin="$app/Contents/MacOS/FoldSpace"
test -x "$bin"
helper="$app/Contents/Helpers/FoldSpaceCheck.app"
test -x "$helper/Contents/MacOS/FoldSpaceCheck"
test "$(plutil -extract CFBundleIdentifier raw "$helper/Contents/Info.plist")" = com.foldspace.desktop.check
codesign --verify --strict --all-architectures "$helper"
lipo "$helper/Contents/MacOS/FoldSpaceCheck" -verify_arch $(lipo -archs "$bin")
test -s "$app/Contents/Resources/FoldSpace.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --verify --strict --deep --all-architectures --verbose=2 "$app"
lipo -archs "$bin"
"$bin" --self-check
