#!/bin/bash
# Build a separate package with seven exact service filters active.
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf 'Build prerequisite: %s\n' "$1" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail 'Use macOS with full Xcode for arm64e.'
[[ -n "${THEOS:-}" && -f "$THEOS/makefiles/common.mk" ]] || fail 'Set THEOS.'
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || fail 'Select full Xcode.'
[[ -f "$THEOS/lib/iphone/rootless/libsandy.dylib" || -f "$THEOS/lib/iphone/rootless/libsandy.tbd" ]] || fail 'Install rootless libSandy SDK.'
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
python3 - "$project_dir" "$scratch/project" <<'PYTHON'
import shutil, sys
from pathlib import Path
src, dst = map(Path, sys.argv[1:]); dst.mkdir()
for name in ('Makefile','control','entitlements.plist','DaemonHooks','MiOSTweak',
             'MiOSApp','Recovery','Resources','Shared','Tests','scripts','layout','Lab'):
    path=src/name
    if path.is_dir():
        shutil.copytree(path,dst/name,ignore=shutil.ignore_patterns(
            '.theos','packages','LabBuild.*','__pycache__','*.o','*.dylib','*.deb','*.a'))
    else: shutil.copy2(path,dst/name)
for path in src.glob('MiOS*.plist'): shutil.copy2(path,dst/path.name)
PYTHON
cd "$scratch/project"
unset THEOS_OBJ_DIR THEOS_STAGING_DIR THEOS_PACKAGE_DIR THEOS_BUILD_DIR _THEOS_LOCAL_DATA_DIR
/bin/bash scripts/test-portable.sh
python3 scripts/prepare-active-daemons.py "$PWD"
python3 scripts/check-direct-abi.py
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
shopt -s nullglob
built=(packages/com.mios.tweak_*.deb)
[[ ${#built[@]} == 1 ]] || fail 'Expected exactly one fresh package.'
python3 scripts/check-package.py --active-daemons "${built[0]}" | tee "$scratch/active-package-audit.json"
mkdir -p "$project_dir/packages"
cp "${built[0]}" "$scratch/active-package-audit.json" "$project_dir/packages/"
printf 'Built pass-through preview (7 active filters, no functional service hooks): %s\n' "$project_dir/${built[0]}"
