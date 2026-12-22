#!/bin/sh
# Standalone recovery for previously installed miOS packages.
# Run as root in a jailbroken session with tweak injection disabled.
set -eu
mios_root=/var/jb
prefs=/var/mobile/Library/Preferences/MiOS
[ "$(id -u)" = 0 ] || { echo 'Root required' >&2; exit 1; }
# Resolve the bootstrap symlink once. Only the two exact physical loader
# directories below this bootstrap are valid, never arbitrary link targets.
mios_root=$(CDPATH= cd -P "$mios_root" && pwd -P) || { echo "miOS: cannot resolve bootstrap root" >&2; exit 1; }
filters="$mios_root/Library/MobileSubstrate/DynamicLibraries"
alternate="$mios_root/usr/lib/TweakInject"
if [ ! -e "$filters" ] && [ ! -L "$filters" ]; then
    filters="$alternate"
fi

[ -d "$filters" ] || { echo "miOS: loader directory is missing, broken or not a directory" >&2; exit 1; }
filters=$(CDPATH= cd -P "$filters" && pwd -P) || { echo "miOS: cannot resolve loader directory" >&2; exit 1; }
case "$filters" in
    "$mios_root/Library/MobileSubstrate/DynamicLibraries"|"$mios_root/usr/lib/TweakInject") ;;
    *) echo "miOS: unexpected loader directory target outside the approved paths" >&2; exit 1 ;;
esac
[ -r "$filters" ] && [ -x "$filters" ] || { echo "miOS: cannot inspect loader directory" >&2; exit 1; }

[ -d "$prefs" ] && [ ! -L "$prefs" ] || { echo 'miOS settings directory unavailable' >&2; exit 1; }
marker="$prefs/.injection-disabled"
[ ! -L "$marker" ] || { echo 'Invalid recovery marker' >&2; exit 1; }
# Preflight every target before the first move. Never reuse an occupied slot.
mios_legacy_target() {
    slot=0
    while [ "$slot" -le 32 ]; do
        target="$1.mios-legacy"
        [ "$slot" -eq 0 ] || target="$target.$slot"
        [ ! -L "$target" ] || { echo "Invalid legacy link: $target" >&2; return 1; }
        [ -e "$target" ] || return 0
        [ -f "$target" ] || { echo "Invalid legacy path: $target" >&2; return 1; }
        slot=$((slot + 1))
    done
    echo "No free miOS backup slot: $1" >&2
    return 1
}
mios_park_file() {
    [ ! -L "$1" ] && [ -f "$1" ] && [ ! -L "$2" ] && [ ! -e "$2" ] || {
        echo "miOS: source or backup changed before parking ${1##*/}" >&2; return 1;
    }
    # POSIX mv -i, EOF on stdin rejects a conflicting destination. Absolute
    # paths cannot be interpreted as switches. Check for a skipped move too.
    mv -i "$1" "$2" </dev/null || {
        echo "miOS: move failed for ${1##*/}, check directory write permissions" >&2; return 1;
    }
    [ ! -e "$1" ] && [ ! -L "$1" ] && [ -f "$2" ] && [ ! -L "$2" ] || {
        echo "miOS: parking incomplete for ${1##*/}" >&2; return 1;
    }
}
modules='MiOSTweak MiOSSecurityd MiOSCfPrefsd MiOSContainermanagerd MiOSLsd MiOSAccountsd MiOSMediaServerd MiOSSpringBoard'
for module in $modules; do
    active="$filters/$module.plist"; parked="$active.mios-disabled"
    [ ! -L "$active" ] && [ ! -L "$parked" ] || { echo "Invalid filter link: $module" >&2; exit 1; }
    if [ -f "$active" ] && [ -f "$parked" ]; then
        mios_legacy_target "$active" || exit 1
    fi
    for candidate in "$active" "$parked"; do
        [ ! -e "$candidate" ] || [ -f "$candidate" ] || { echo "Invalid filter type: $module" >&2; exit 1; }
    done
done
if [ ! -e "$marker" ]; then
    (set -C; : > "$marker") || exit 1
elif [ ! -f "$marker" ]; then
    echo 'Invalid miOS marker type' >&2
    exit 1
fi
for module in $modules; do
    active="$filters/$module.plist"
    if [ -f "$active" ]; then
        target="$active.mios-disabled"
        [ ! -e "$target" ] || mios_legacy_target "$active" || exit 1
        mios_park_file "$active" "$target" || exit 1
    fi
done
echo 'miOS injection filters parked. Other tweaks and existing settings were not changed.'
echo 'The change applies only when each process next starts.'
