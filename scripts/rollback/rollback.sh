#!/var/jb/bin/sh
# The builder fixes the phase independently for each maintainer script.
# No package helper is required before unpack. Never run a service command.
set -eu
PATH=/var/jb/usr/bin:/var/jb/bin:/var/jb/usr/sbin:/var/jb/sbin:/usr/bin:/bin
export PATH
phase=utility
case "$phase" in
    preinst)
        case "${1:-}" in
            install) ;;
            upgrade)
                dpkg --compare-versions "${2:-}" le '1.5.19-3' || {
                    echo 'miOS rollback: cannot verify upgrade from installed version' >&2
                    exit 1
                } ;;
            *) exit 0 ;;
        esac ;;
    postinst) [ "${1:-}" = configure ] || exit 0 ;;
    utility)
        case "${1:-status}" in
            status|disable) phase=${1:-status} ;;
            *) echo 'Usage: mios-rollback [status|disable]' >&2; exit 2 ;;
        esac ;;
    *) exit 2 ;;
esac
[ "$phase" = status ] || [ "$(id -u)" = 0 ] || { echo 'Root required' >&2; exit 1; }

# Only store fixed stage names and counters in an existing bootstrap log
# directory. Missing storage or a full disk must never obstruct rollback.
mios_root=/var/jb
mios_root=$(CDPATH= cd -P "$mios_root" && pwd -P) || { echo 'miOS rollback: bootstrap unavailable' >&2; exit 1; }
log=
if [ "$phase" != status ]; then
    log_dir="$mios_root/var/log"
    if [ -d "$log_dir" ] && [ "$(CDPATH= cd -P "$log_dir" && pwd -P)" = "$log_dir" ]; then
        log=$(umask 077; mktemp "$log_dir/mios-rollback-$phase.XXXXXX" 2>/dev/null) || log=
    fi
fi
record() {
    printf 'miOS rollback %s: %s\n' "$phase" "$1"
    if [ -n "$log" ] && [ -f "$log" ] && [ ! -L "$log" ]; then
        (printf '%s %s\n' "$phase" "$1" >>"$log") 2>/dev/null || :
    fi
}
fail() { record "$1" >&2; exit 1; }
record begin
primary="$mios_root/Library/MobileSubstrate/DynamicLibraries"
alternate="$mios_root/usr/lib/TweakInject"
first=
second=
for candidate in "$primary" "$alternate"; do
    if [ ! -e "$candidate" ] && [ ! -L "$candidate" ]; then
        # A missing leaf differs from an inaccessible or redirected ancestor.
        parent=${candidate%/*}
        while [ "$parent" != "$mios_root" ] && [ ! -e "$parent" ] && [ ! -L "$parent" ]; do
            parent=${parent%/*}
        done
        [ -d "$parent" ] && [ -x "$parent" ] && [ "$(CDPATH= cd -P "$parent" && pwd -P)" = "$parent" ] ||
            fail 'loader parent unavailable'
        continue
    fi
    physical=$(CDPATH= cd -P "$candidate" && pwd -P) || fail 'cannot resolve loader'
    case "$physical" in
        "$primary"|"$alternate") ;;
        *) fail 'unexpected loader target' ;;
    esac
    [ -r "$physical" ] && [ -x "$physical" ] || fail 'cannot inspect loader'
    if [ -z "$first" ]; then first=$physical
    elif [ "$first" != "$physical" ]; then second=$physical
    fi
done

modules='MiOSTweak MiOSSecurityd MiOSCfPrefsd MiOSContainermanagerd MiOSLsd MiOSAccountsd MiOSMediaServerd MiOSSpringBoard'
# Give dpkg a chance to remove obsolete, package-owned binaries at unpack.
# Only quarantine residual libraries after that step or on explicit disable.
extensions=plist
[ "$phase" = preinst ] || extensions='plist dylib'
destination() {
    slot=0
    while [ "$slot" -le 32 ]; do
        backup="$1.mios-legacy"
        [ "$slot" -eq 0 ] || backup="$backup.$slot"
        [ ! -L "$backup" ] || fail "linked backup: ${1##*/}"
        [ -e "$backup" ] || return 0
        [ -f "$backup" ] || fail "invalid backup: ${1##*/}"
        slot=$((slot + 1))
    done
    fail "backup slots full: ${1##*/}"
}
moved=0
# Validate both directories completely before moving anything. Never restore
# active names after interruption. Another run resumes the remaining work.
for pass in inspect park verify; do
    count=0
    for folder in "$first" "$second"; do
        [ -n "$folder" ] || continue
        [ "$(CDPATH= cd -P "$folder" && pwd -P)" = "$folder" ] || fail 'loader changed'
        for module in $modules; do
            for ext in $extensions; do
                file="$folder/$module.$ext"
                [ ! -L "$file" ] || fail "linked file: $module.$ext"
                [ -e "$file" ] || continue
                [ -f "$file" ] || fail "invalid file: $module.$ext"
                count=$((count + 1))
                [ "$phase" != status ] || continue
                [ "$pass" != verify ] || fail "still present: $module.$ext"
                destination "$file"
                [ "$pass" = park ] || continue
                mv -i "$file" "$backup" </dev/null || fail "cannot park: $module.$ext"
                [ ! -e "$file" ] && [ ! -L "$file" ] && [ -f "$backup" ] && [ ! -L "$backup" ] ||
                    fail "parking incomplete: $module.$ext"
                moved=$((moved + 1))
            done
        done
    done
    [ "$phase" != status ] || break
done
record "parked=$moved remaining=$count"
[ "$count" -eq 0 ] || exit 1
