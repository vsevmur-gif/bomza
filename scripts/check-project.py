#!/usr/bin/env python3
"""Validate package inputs without an iOS SDK. Does not claim runtime compatibility."""
from pathlib import Path
import plistlib
import re
import sys

root = Path(__file__).resolve().parents[1]
failures = []

def check(condition, message):
    if not condition:
        failures.append(message)

makefile = (root / "Makefile").read_text()
control = dict(line.split(": ", 1) for line in (root / "control").read_text().splitlines() if ": " in line)
info = plistlib.loads((root / "Resources/Info.plist").read_bytes())
filter_path = root / "MiOSTweak.plist"
check(filter_path.is_file(), "Theos needs MiOSTweak.plist at the project root.")
if filter_path.exists():
    filt = plistlib.loads(filter_path.read_bytes())
    check(filt == {"Filter":{"Bundles":["com.mios.recovery.inactive"]}}, "Recovery must never target UIKit or a live app.")
check(not (root / "MiOSTweak/MiOSTweak.plist").exists(), "Remove the duplicate nested filter.")
check('after-stage::\n\tpython3 scripts/park-recovery-filters.py "$(THEOS_STAGING_DIR)"' in makefile, "Recovery must park all staged filters.")
check("THEOS_PACKAGE_SCHEME ?= rootless" in makefile, "Expected a rootless default.")
check("TARGET := iphone:clang:latest:15.3" in makefile, "Expected deployment target 15.3.")
check(info["MinimumOSVersion"] == "15.3", "Info.plist minimum OS mismatch.")
check("firmware (>= 15.3)" in control["Depends"], "Package minimum OS mismatch.")
check(control["Architecture"] == "iphoneos-arm64", "Package architecture must be iphoneos-arm64.")
check(info["CFBundleVersion"] == info["CFBundleShortVersionString"] == control["Version"].split("-", 1)[0], "Version mismatch.")
check(info["CFBundleExecutable"] == "MiOS", "Executable name mismatch.")
check("com.opa334.libundirect (>= 1.1.5)" in control["Depends"], "Missing libundirect runtime dependency.")
check("com.opa334.libsandy" in control["Depends"], "Missing libSandy dependency.")
check(re.findall(r"^MiOSTweak_.*$", makefile, re.M) == ["MiOSTweak_FILES = Recovery/MiOSRecovery.c"], "Recovery must compile only the inert C marker.")
check((root / "Recovery/MiOSRecovery.c").is_file(), "Missing recovery marker.")
check("MiOS_LIBRARIES = sandy" in makefile, "The settings UI needs libSandy linkage.")
check("MiOS_CODESIGN_FLAGS = -Sentitlements.plist -Icom.mios.app" in makefile, "Writer profile requires the explicit com.mios.app signing identifier.")
check(control["Name"] == "MiOS Recovery", "Package must be labelled as recovery.")
profile = plistlib.loads((root / "layout/Library/libSandy/MiOS-Profile.plist").read_bytes())
check(profile["Extensions"] == [{"type": "file", "extension_class": "com.apple.app-sandbox.read", "path": "/var/mobile/Library/Preferences/MiOS"}], "Unexpected libSandy permissions.")
writer = plistlib.loads((root / "layout/Library/libSandy/MiOS-SettingsWriter.plist").read_bytes())
check(writer["AllowedProcesses"] == ["com.mios.app"], "Settings write access must be limited to the UI signing identifier.")
check(writer["Extensions"] == [{"type": "file", "extension_class": "com.apple.app-sandbox.read-write", "path": "/var/mobile/Library/Preferences/MiOS"}], "Writer scope must be the miOS settings directory only.")
check((root / "layout/usr/libexec/mios-reload-services").stat().st_mode & 0o111, "Activation helper must be executable.")
check((root / "layout/DEBIAN/postinst").stat().st_mode & 0o111, "postinst must be executable.")
for path in root.rglob("*.plist"):
    plistlib.loads(path.read_bytes())
# Ensure quoted local source includes resolve from the including file.
for path in list(root.rglob("*.m")) + list(root.rglob("*.h")) + list(root.rglob("*.x")):
    for include in re.findall(r'^#(?:import|include)\s+"([^"\n]+)"', path.read_text(), re.M):
        check((path.parent / include).is_file(), f"Missing include {include} in {path.relative_to(root)}")

daemons = {"MiOSSecurityd":"securityd", "MiOSCfPrefsd":"cfprefsd", "MiOSContainermanagerd":"containermanagerd", "MiOSLsd":"lsd", "MiOSAccountsd":"accountsd", "MiOSMediaServerd":"mediaserverd", "MiOSSpringBoard":"SpringBoard"}
for target, executable in daemons.items():
    filt = plistlib.loads((root / (target + ".plist")).read_bytes())
    check(filt == {"Filter":{"Executables":[executable]}}, f"Wrong daemon filter for {target}")
    flags = re.findall(rf"^{target}_CFLAGS = (.*)$", makefile, re.M)
    flags = flags[0].split() if len(flags) == 1 else []
    check([f for f in flags if f.startswith("-DMIOS_EXPECTED_DAEMON=")] == [f"-DMIOS_EXPECTED_DAEMON={executable}"],
          f"Compiled process guard must match filter for {target}")
    check([f for f in flags if f.startswith(("-DMIOS_RECOVERY_NO_APP_LEASE", "-UMIOS_RECOVERY_NO_APP_LEASE"))] ==
          ["-DMIOS_RECOVERY_NO_APP_LEASE=1"], f"Recovery requires pass-through for {target}")
    check(("-DMIOS_SPRINGBOARD_NO_XPC=1" in flags) == (executable == "SpringBoard"),
          f"Wrong request-context mode for {target}")
    check(f"{target}_FILES = " in makefile and f"DaemonHooks/{target}.m" in makefile, f"Unlinked module {target}")
for target in ["MiOSCfPrefsd", "MiOSContainermanagerd", "MiOSLsd"]:
    check(f"{target}_FILES = DaemonHooks/MiOSDaemonHooking.m " in makefile, f"Direct hook adapter not linked in {target}")
    check(f"{target}_LIBRARIES = sandy substrate root" in makefile, f"Missing libroot in {target}")
profile = plistlib.loads((root / "layout/Library/libSandy/MiOS-Daemons.plist").read_bytes())
check("*" not in profile["AllowedProcesses"] and len(profile["AllowedProcesses"]) == 7, "Daemon permissions must be restricted to named system services")
check([e["path"] for e in profile["Extensions"] if e["extension_class"].endswith("read-write")] == ["/var/mobile/Library/Preferences/MiOS/daemon-status", "/var/mobile/Library/MiOS"], "Daemon write grants must be limited to reports and boot diagnostics")

if failures:
    print("\n".join("FAIL: " + item for item in failures), file=sys.stderr)
    sys.exit(1)
print("PASS: filter placement, package metadata, deployment target, libSandy profile, source includes")
