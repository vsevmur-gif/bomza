#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo 'Requires macOS with iOS Simulator SDK.' >&2; exit 1; }
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
app="$scratch/MiOSLab.app"
mkdir "$app"
cp Info.plist "$app/"
python3 select_lab.py selection.json "$app" > "$scratch/LabSelectionFilter.h"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios15.3-simulator" \
    -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -fobjc-arc -I"$scratch" \
    -framework Foundation -framework UIKit MiOSLab.c main.m -o "$app/MiOSLab"
codesign --force --sign - "$app"
codesign --verify "$app"
out="$(mktemp -d "$PWD/LabBuild.XXXXXX")"
cp -R "$app" "$out/"
printf 'Simulator-only app built at %s\n' "$out/MiOSLab.app"
if [[ "${1:-}" == --run ]]; then
    xcrun simctl install booted "$out/MiOSLab.app"
    xcrun simctl launch --terminate-running-process booted org.example.MiOSLab
fi
