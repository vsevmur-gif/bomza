#!/bin/bash
# Rebuild the link-time libSandy SDK and miOS with the same minimum iOS.
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mios_sandy_source="${MIOS_LIBSANDY_SOURCE:-$HOME/Developer/libSandy}"
fail() { printf 'Build prerequisite: %s\n' "$1" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail 'Use macOS with full Xcode.'
[[ -n "${THEOS:-}" && -f "$THEOS/makefiles/common.mk" ]] || fail 'Set THEOS to your installed Theos directory.'
[[ -d "$THEOS/sdks/iPhoneOS16.5.sdk" ]] || fail 'Install the Theos iPhoneOS16.5.sdk used for libSandy first (see BUILD_RU.md).'
[[ -f "$mios_sandy_source/Makefile" && -f "$mios_sandy_source/headers/xpc/xpc.h" ]] || fail 'libSandy source or its local XPC headers are missing (see BUILD_RU.md).'
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || fail 'Select full Xcode with xcode-select.'

make -C "$mios_sandy_source" clean ONLY_LIBRARY=1 THEOS_PACKAGE_SCHEME=rootless TARGET=iphone:clang:16.5:15.3 SDKVERSION=16.5 ARCHS="arm64 arm64e"
make -C "$mios_sandy_source" FINALPACKAGE=1 ONLY_LIBRARY=1 THEOS_PACKAGE_SCHEME=rootless TARGET=iphone:clang:16.5:15.3 SDKVERSION=16.5 ARCHS="arm64 arm64e"
[[ -f "$mios_sandy_source/.theos/obj/libsandy.dylib" ]] || fail 'libSandy did not produce the expected library.'
mkdir -p "$THEOS/lib/iphone/rootless" "$THEOS/include"
cp "$mios_sandy_source/.theos/obj/libsandy.dylib" "$THEOS/lib/iphone/rootless/"
cp "$mios_sandy_source/libSandy.h" "$THEOS/include/"

cd "$project_dir"
/bin/bash scripts/build-rootless.sh
