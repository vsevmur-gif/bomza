#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "${1:-}" == --check-opt-in ]]; then
    shift
    exec python3 "$project_dir/scripts/check-opt-in.py" "$@"
fi
[[ $# == 0 ]] || { echo 'Expected no arguments for Recovery or --check-opt-in for offline review.' >&2; exit 2; }
fail() { printf 'Build prerequisite: %s\n' "$1" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail 'Use macOS with full Xcode for this arm64/arm64e build.'
[[ -n "${THEOS:-}" && -f "$THEOS/makefiles/common.mk" ]] || fail 'Set THEOS to your installed Theos directory.'
command -v python3 >/dev/null || fail 'Install Python 3.'
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || fail 'Select full Xcode with xcode-select; Command Line Tools alone are not sufficient.'
[[ -f "$THEOS/lib/iphone/rootless/libsandy.dylib" || -f "$THEOS/lib/iphone/rootless/libsandy.tbd" ]] || fail 'Install the rootless libSandy SDK into Theos (see BUILD_RU.md).'
# Use only source inputs in a new tree. make clean alone can leave a
# different schema's objects and previous package files in the workspace.
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
python3 - "$project_dir" "$scratch/project" <<'PYTHON'
import shutil, sys
from pathlib import Path
src, dst = map(Path, sys.argv[1:])
dst.mkdir()
for name in ('Makefile', 'control', 'entitlements.plist', 'DaemonHooks',
             'MiOSTweak', 'MiOSApp', 'Recovery', 'Resources', 'Shared',
             'Tests', 'scripts', 'layout', 'Lab'):
    path = src / name
    if path.is_dir():
        shutil.copytree(path, dst / name, ignore=shutil.ignore_patterns(
            '.theos', 'packages', 'LabBuild.*', '__pycache__', '*.o', '*.dylib', '*.deb', '*.a'))
    else:
        shutil.copy2(path, dst / name)
for path in src.glob('MiOS*.plist'):
    shutil.copy2(path, dst / path.name)
PYTHON
cd "$scratch/project"
unset THEOS_OBJ_DIR THEOS_STAGING_DIR THEOS_PACKAGE_DIR THEOS_BUILD_DIR _THEOS_LOCAL_DATA_DIR
/bin/bash scripts/test-portable.sh
# Verify actual linked C slices with Xcode before spending time on the package.
for arch in arm64 arm64e; do
    xcrun --sdk iphoneos clang -arch "$arch" -miphoneos-version-min=15.3 \
        -dynamiclib Recovery/MiOSRecovery.c -o "$scratch/$arch.dylib"
done
python3 - "$scratch" <<'PYABI'
from pathlib import Path
import runpy,sys
audit=runpy.run_path("scripts/check-package.py")
for arch in ("arm64","arm64e"):
    image=(Path(sys.argv[1])/(arch+".dylib")).read_bytes()
    if audit["macho_arches"](image,6,recovery=True)!={arch}:
        raise SystemExit("Incorrect Xcode architecture: "+arch)
PYABI
python3 scripts/check-direct-abi.py
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
shopt -s nullglob
built=(packages/com.mios.tweak_*.deb)
[[ ${#built[@]} == 1 ]] || fail 'Expected exactly one fresh package.'
python3 scripts/check-package.py "${built[0]}" | tee "$scratch/package-audit.json"
mkdir -p "$project_dir/packages"
cp "${built[0]}" "$scratch/package-audit.json" "$project_dir/packages/"
printf '\nVerified recovery package: %s\n' "$project_dir/${built[0]}"
