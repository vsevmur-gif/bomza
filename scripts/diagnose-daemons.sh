#!/bin/sh
set -eu
mios_status=/var/mobile/Library/Preferences/MiOS/daemon-status
mios_libs=/var/jb/Library/MobileSubstrate/DynamicLibraries
mios_errors=0
printf '%s\n' 'Filter files affect future launches. Report files may be stale and do not prove readiness.'
for mios_pair in MiOSSecurityd:securityd MiOSCfPrefsd:cfprefsd MiOSContainermanagerd:containermanagerd MiOSLsd:lsd MiOSAccountsd:accountsd MiOSMediaServerd:mediaserverd MiOSSpringBoard:SpringBoard; do
    mios_module=${mios_pair%%:*}
    mios_process=${mios_pair#*:}
    printf '\n%s\n' "$mios_process"
    if [ -f "$mios_libs/$mios_module.dylib" ]; then
        printf '%s\n' 'library: present'
    else
        printf '%s\n' 'library: missing at standard rootless path'
    fi
    active="$mios_libs/$mios_module.plist"
    parked="$active.mios-disabled"
    if [ -L "$active" ] || [ -L "$parked" ] ||
       { [ -e "$active" ] && [ ! -f "$active" ]; } ||
       { [ -e "$parked" ] && [ ! -f "$parked" ]; }; then
        echo 'filter: invalid'
    elif [ -f "$active" ] && [ -f "$parked" ]; then echo 'filter: conflict'
    elif [ -f "$active" ]; then echo 'filter: active'
    elif [ -f "$parked" ]; then echo 'filter: parked'
    else echo 'filter: missing'; fi
    case "$mios_process" in
        cfprefsd|lsd)
            if ! uid_mobile=$(id -u mobile); then
                echo 'report: cannot resolve mobile UID'
                mios_errors=1
                continue
            fi
            mios_report="$mios_status/$mios_process-$uid_mobile.plist" ;;
        *) mios_report="$mios_status/$mios_process.plist" ;;
    esac
    if [ -L "$mios_report" ] || { [ -e "$mios_report" ] && [ ! -f "$mios_report" ]; }; then
        echo 'report: invalid file type'
        mios_errors=1
    elif [ -f "$mios_report" ]; then
        if ! plutil -p "$mios_report"; then
            echo 'report: cannot display plist'
            mios_errors=1
        fi
    else
        printf '%s\n' 'report: missing (cause unknown)'
    fi
done
exit "$mios_errors"
