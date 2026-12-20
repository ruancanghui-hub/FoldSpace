#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
app="$PWD/dist/FoldSpace.app"
bin="$app/Contents/MacOS/FoldSpace"
helper="$app/Contents/Helpers/FoldSpaceCheck.app"
configuration="${CONFIGURATION:-release}"
mkdir -p dist .build
if [[ "$mode" != "--package" ]]; then
    if pgrep -x FoldSpace >/dev/null; then pkill -x FoldSpace || true; sleep 0.35; fi
fi
if [[ "${UNIVERSAL:-0}" = "1" ]]; then
    for arch in arm64 x86_64; do
        ./script/swiftpm.sh build -c "$configuration" --arch "$arch" -j 4
        output="$(./script/swiftpm.sh build -c "$configuration" --arch "$arch" --show-bin-path)"
        cp "$output/FoldSpace" ".build/FoldSpace.$arch"
        cp "$output/FoldSpaceCheck" ".build/FoldSpaceCheck.$arch"
    done
    lipo -create .build/FoldSpace.arm64 .build/FoldSpace.x86_64 -output .build/FoldSpace.universal
    product=".build/FoldSpace.universal"
    lipo -create .build/FoldSpaceCheck.arm64 .build/FoldSpaceCheck.x86_64 -output .build/FoldSpaceCheck.universal
    probe=".build/FoldSpaceCheck.universal"
else
    ./script/swiftpm.sh build -c "$configuration" -j 4
    product="$(./script/swiftpm.sh build -c "$configuration" --show-bin-path)/FoldSpace"
    probe="$(dirname "$product")/FoldSpaceCheck"
fi
mkdir -p "$helper/Contents/MacOS"
install -m 755 "$probe" "$helper/Contents/MacOS/FoldSpaceCheck"
cp Resources/Check-Info.plist "$helper/Contents/Info.plist"
codesign -f -s "${SIGN_IDENTITY:--}" --options runtime "$helper"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$product" "$bin"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ -s Resources/FoldSpace.icns ]]; then cp Resources/FoldSpace.icns "$app/Contents/Resources/"; fi
plutil -lint "$app/Contents/Info.plist"
codesign -f -s "${SIGN_IDENTITY:--}" --options runtime "$app"
codesign -v --strict --deep "$app"
case "$mode" in
    --package) echo "$app"; exit 0 ;;
    --debug) exec lldb -- "$bin" ;;
    run|--verify|--logs|--telemetry) /usr/bin/open -n "$app" ;;
    *) echo 'Usage: ./script/build_and_run.sh [--verify|--package|--logs|--telemetry|--debug]'; exit 2 ;;
esac
case "$mode" in
    --verify) sleep 2; pgrep -x FoldSpace ;;
    --logs) /usr/bin/log stream --style compact --predicate 'process == "FoldSpace"' ;;
    --telemetry) /usr/bin/log stream --style compact --predicate 'subsystem == "com.foldspace.desktop"' ;;
esac

