#!/bin/sh
# Read-only diagnostic. No raw log lines, user identifiers or plist dumps.
set -u
PATH=/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin
export PATH
LC_ALL=C
export LC_ALL
libs=
bootstrap=$(CDPATH= cd -P /var/jb 2>/dev/null && pwd -P) || bootstrap=
if [ -n "$bootstrap" ]; then
    candidate="$bootstrap/Library/MobileSubstrate/DynamicLibraries"
    if [ ! -e "$candidate" ] && [ ! -L "$candidate" ]; then
        candidate="$bootstrap/usr/lib/TweakInject"
    fi
    physical=$(CDPATH= cd -P "$candidate" 2>/dev/null && pwd -P) || physical=
    case "$physical" in
        "$bootstrap/Library/MobileSubstrate/DynamicLibraries"|"$bootstrap/usr/lib/TweakInject") libs="$physical" ;;
    esac
fi
if [ -z "$libs" ]; then
    echo "loader=unavailable-or-unexpected"
elif [ -L "$candidate" ]; then
    echo "loader=recognized-link"
else
    echo "loader=directory"
fi
prefs=/var/mobile/Library/Preferences/MiOS
reports=$prefs/daemon-status
logs=/var/mobile/Library/MiOS
regular() { [ ! -L "$1" ] && [ -f "$1" ] && [ -r "$1" ]; }
safe_dir() { [ ! -L "$1" ] && [ -d "$1" ] && [ -r "$1" ] && [ -x "$1" ]; }
filter_state() {
    a=$1; b=$1.mios-disabled
    if [ -L "$a" ] || [ -L "$b" ]; then echo invalid
    elif [ -e "$a" ] && [ -e "$b" ]; then echo conflict
    elif regular "$a"; then echo active
    elif regular "$b"; then echo parked
    elif [ -e "$a" ] || [ -e "$b" ]; then echo unreadable
    else echo missing; fi
}
# Read a standard two-slice universal header and then the inner Mach-O header.
# Unrecognised layouts are unknown, never treated as ABI-compatible.
abi() {
    command -v od >/dev/null 2>&1 || { echo unknown; return; }
    offset=$(od -An -v -tu1 -N48 "$1" 2>/dev/null | awk '
        {for(i=1;i<=NF;i++) b[++n]=$i}
        function be(j){return ((b[j]*256+b[j+1])*256+b[j+2])*256+b[j+3]}
        END{if(n==48 && be(1)==3405691582 && be(5)==2)
            for(j=9;j<=29;j+=20) if(be(j)==16777228 && be(j+4)%16777216==2 &&
                be(j+8)>=48 && be(j+8)<67108864 && be(j+12)>=16){print be(j+8);exit}}')
    [ -n "$offset" ] || { echo unknown; return; }
    od -An -v -tu1 -j "$offset" -N16 "$1" 2>/dev/null | awk '
        {for(i=1;i<=NF;i++) b[++n]=$i}
        function le(j){return ((b[j+3]*256+b[j+2])*256+b[j+1])*256+b[j]}
        END{if(n==16 && le(1)==4277009103 && le(5)==16777228 && le(13)==6){
            if(le(9)==2147483650){print "0x80000002";exit}
            if(le(9)==2){print "old-0x2";exit}}
            print "unknown"}'
}
command -v awk >/dev/null 2>&1 || { echo 'awk unavailable'; exit 1; }
version=$(dpkg-query -W -f='${Version}' com.mios.tweak 2>/dev/null | awk 'NR==1 && /^[0-9][0-9.-]*$/ && length($0)<32 {print}')
pkg_status=$(dpkg-query -W -f='${Status}' com.mios.tweak 2>/dev/null | awk '
    NR==1 && NF==3 && $3~/^(not-installed|config-files|half-installed|unpacked|half-configured|triggers-awaited|triggers-pending|installed)$/ {print $3}')
case "$version" in
    1.5.19-4) variant=pass-through-preview ;;
    1.5.19-3) variant=rollback ;;
    1.5.19-2) variant=service-preview ;;
    1.5.19|1.5.18|1.5.18-1) variant=recovery ;;
    *) variant=unknown ;;
esac
echo "miOS package=${version:-unknown} status=${pkg_status:-unknown} variant-hint=$variant (files only, not live process state)"
directory_state() {
    if [ -L "$1" ]; then echo link-rejected
    elif [ ! -e "$1" ]; then echo missing-or-inaccessible
    elif [ ! -d "$1" ]; then echo unexpected-type
    elif ! safe_dir "$1"; then echo unreadable
    elif [ -w "$1" ]; then echo readable-writable
    else echo readable-only; fi
}
echo "boot-directory=$(directory_state "$logs")"
if safe_dir "$prefs"; then echo "status-directory=$(directory_state "$reports")"
else echo 'status-directory=parent-unavailable'; fi
# Emit only the target compatibility tuple. Never dump a device identifier.
os=unknown; build=unknown; pac=unknown
if command -v sysctl >/dev/null 2>&1; then
    [ "$(sysctl -n kern.osproductversion 2>/dev/null)" != 15.3.1 ] || os=15.3.1
    [ "$(sysctl -n kern.osversion 2>/dev/null)" != 19D52 ] || build=19D52
    [ "$(sysctl -n hw.optional.arm.FEAT_PAuth 2>/dev/null)" != 1 ] || pac=1
fi
printf 'os=%s build=%s pauth=%s\n' "$os" "$build" "$pac"
mobile=$(id -u mobile 2>/dev/null) || mobile=
case $mobile in *[!0-9]*) mobile= ;; esac
for pair in MiOSTweak:app MiOSSecurityd:securityd MiOSCfPrefsd:cfprefsd MiOSContainermanagerd:containermanagerd MiOSLsd:lsd MiOSAccountsd:accountsd MiOSMediaServerd:mediaserverd MiOSSpringBoard:SpringBoard; do
    module=${pair%:*}; name=${pair#*:}
    state=unavailable; cpu=unknown; report=unavailable
    if safe_dir "$libs"; then
        state=$(filter_state "$libs/$module.plist")
        if regular "$libs/$module.dylib"; then cpu=$(abi "$libs/$module.dylib")
        else cpu=missing-or-unreadable; fi
    fi
    case "$name" in
        app) report=n/a; path= ;;
        lsd|cfprefsd) path=; [ -z "$mobile" ] || path="$reports/$name-$mobile.plist" ;;
        *) path="$reports/$name.plist" ;;
    esac
    if [ -n "$path" ] && safe_dir "$prefs" && safe_dir "$reports"; then
        report=missing-or-unreadable
        if regular "$path"; then
            report=present
            if command -v plutil >/dev/null 2>&1; then
                if plutil -lint "$path" >/dev/null 2>&1; then report=plist-readable
                else report=unverified; fi
            fi
        fi
    fi
    printf '%s filter=%s arm64e=%s report=%s\n' "$name" "$state" "${cpu:-unknown}" "$report"
done
# Read both approved locations even if the primary directory is missing.
# PID reuse across userspace restarts can append a new run to the same file.
# Split on constructor, module or PID changes. Keep the latest 24 recognised
# events per run, then at most two recent runs per module. Never print a PID.
summarize_boot_dir() {
    safe_dir "$1" || return 0
    for file in "$1"/daemon-*-*.log; do
        regular "$file" || continue
        head -c 65536 "$file" 2>/dev/null | awk -v source="$2" '
        function emit(  i,start,stages) {
            if (!count) return
            start = count > 24 ? count-24 : 0
            stages = start ? " truncated" : ""
            for (i=start; i<count; i++) stages=stages " " history[i%24]
            print first " " module stages " source=" source
            count = 0
        }
        NF==3 { $4="module=unknown" }
        NF==4 && $1~/^[0-9]+$/ && length($1)==10 && $2~/^pid=[0-9]+$/ &&
        $3~/^stage=(constructor-enter|startup-worker-enter|springboard-deferred-enter|profile-request-enter|profile-granted|profile-rejected|module-dispatch|xpc-hook-enter|xpc-hook-return|xpc-symbol-unavailable|xpc-hook-unavailable|module-install-enter|module-install-return|module-capability-ready|module-capability-unavailable|report-directory-failed|report-write-failed|report-write-ok|image-registration-enter|image-registration-return|image-retry-enter|image-retry-return|timed-retry-enter|timed-retry-return|file-log-unavailable)$/ &&
        $4~/^module=(securityd|cfprefsd|containermanagerd|lsd|accountsd|mediaserverd|SpringBoard|unknown)$/ {
            if (count && ($3=="stage=constructor-enter" || module!=$4 || process!=$2)) emit()
            if (!count) {first=$1; module=$4; process=$2}
            history[count%24]=substr($3,7)
            count++
        }
        END{emit()}'
    done
}
{
    summarize_boot_dir "$logs" primary
    if safe_dir "$prefs"; then summarize_boot_dir "$reports" daemon-status; fi
} | sort -rn | awk 'seen[$2]++ < 2 {print "boot " $0} END{if(!NR) print "no readable boot stages"}'
