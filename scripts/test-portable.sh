#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/hook_policy_test.c" -o "$test_dir/hook-policy"
"$test_dir/hook-policy"
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/metadata_buffer_test.c" -o "$test_dir/metadata-buffer"
"$test_dir/metadata-buffer"
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/hardware_catalog_test.c" -o "$test_dir/hardware-catalog"
"$test_dir/hardware-catalog"
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/map_projection_test.c" -lm -o "$test_dir/map-projection"
"$test_dir/map-projection"
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/path_routing_test.c" -o "$test_dir/path-routing"
"$test_dir/path-routing"
cc -std=c11 -Wall -Wextra -Werror "$project_dir/Tests/advertising_policy_test.c" -o "$test_dir/advertising-policy"
"$test_dir/advertising-policy"
cc -std=gnu11 -Wall -Wextra -Werror -pthread "$project_dir/Tests/daemon_startup_test.c" -o "$test_dir/daemon-startup"
"$test_dir/daemon-startup"
cc -std=gnu11 -Wall -Wextra -Werror -pthread "$project_dir/Tests/lease_io_test.c" -o "$test_dir/lease-io"
"$test_dir/lease-io"
python3 "$project_dir/scripts/check-project.py"
python3 "$project_dir/Tests/preinst_test.py"
python3 "$project_dir/Tests/rollback_test.py"
python3 "$project_dir/Tests/opt_in_test.py"
python3 "$project_dir/Tests/lab_test.py"
python3 "$project_dir/Tests/postinst_test.py"
python3 "$project_dir/Tests/injection_control_test.py"
python3 "$project_dir/Tests/staged_services_test.py"
python3 "$project_dir/Tests/diagnose_daemons_test.py"
python3 "$project_dir/Tests/boot_summary_test.py"
python3 "$project_dir/Tests/boot_events_test.py"
python3 "$project_dir/Tests/service_activation_test.py"
python3 "$project_dir/Tests/catalog_test.py"
python3 "$project_dir/Tests/package_contents_test.py"
if [[ "$(uname -s)" == Darwin ]]; then
    xcrun --sdk macosx clang -fobjc-arc -fblocks -framework Foundation \
        "$project_dir/Shared/MiOSCookieNamespace.m" \
        "$project_dir/Tests/cookie_namespace_test.m" -o "$test_dir/cookie-namespace"
    "$test_dir/cookie-namespace"
    xcrun --sdk macosx clang -fobjc-arc -fblocks -DMIOS_HOOK_TESTING=1 -framework Foundation \
        "$project_dir/DaemonHooks/MiOSDaemonHooking.m" \
        "$project_dir/Tests/daemon_hooking_test.m" -o "$test_dir/daemon-hooking"
    "$test_dir/daemon-hooking"
    for module in cfprefs mcm lsd; do
        xcrun --sdk macosx clang -fobjc-arc -fblocks -framework Foundation \
            "$project_dir/Tests/daemon_forwarding_${module}_test.m" -o "$test_dir/daemon-forwarding-$module"
        "$test_dir/daemon-forwarding-$module"
    done
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSDiagnostics.m" \
        "$project_dir/Tests/diagnostics_test.m" -o "$test_dir/diagnostics"
    "$test_dir/diagnostics"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSProcessLease.m" \
        "$project_dir/Shared/MiOSDaemonReadiness.m" \
        "$project_dir/Shared/MiOSProfileConfiguration.m" \
        "$project_dir/Tests/process_lease_test.m" -o "$test_dir/process-lease"
    "$test_dir/process-lease"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSDeviceProfile.m" \
        "$project_dir/Shared/MiOSDeviceRewriter.m" \
        "$project_dir/Tests/device_rewriter_test.m" -o "$test_dir/device-rewriter"
    "$test_dir/device-rewriter"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSRuntimeStatus.m" \
        "$project_dir/Tests/runtime_status_test.m" -o "$test_dir/runtime-status"
    "$test_dir/runtime-status"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/MiOSApp/Models/MiOSPreferences.m" \
        "$project_dir/Tests/preferences_test.m" -o "$test_dir/preferences"
    "$test_dir/preferences"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/MiOSApp/Models/MiOSPreferences.m" \
        "$project_dir/MiOSApp/Models/MiOSProfileStore.m" \
        "$project_dir/Shared/MiOSProfileConfiguration.m" \
        "$project_dir/Tests/profile_store_test.m" -o "$test_dir/profile-store"
    "$test_dir/profile-store"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSPlaceResults.m" \
        "$project_dir/Tests/place_results_test.m" -o "$test_dir/place-results"
    "$test_dir/place-results"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/MiOSApp/Models/MiOSContainerStore.m" \
        "$project_dir/Shared/MiOSContainerIdentity.m" \
        "$project_dir/MiOSApp/Models/MiOSProfileStore.m" \
        "$project_dir/Shared/MiOSProfileConfiguration.m" \
        "$project_dir/MiOSApp/Models/MiOSPreferences.m" \
        "$project_dir/Tests/container_store_test.m" -o "$test_dir/container-store"
    "$test_dir/container-store"
    xcrun --sdk macosx clang -fobjc-arc -fblocks -framework Foundation \
        "$project_dir/MiOSApp/Models/MiOSContainerStore.m" \
        "$project_dir/MiOSApp/Models/MiOSProfileStore.m" \
        "$project_dir/MiOSApp/Models/MiOSPreferences.m" \
        "$project_dir/Shared/MiOSContainerIdentity.m" \
        "$project_dir/Shared/MiOSProfileConfiguration.m" \
        "$project_dir/Shared/MiOSProcessLease.m" \
        "$project_dir/Tests/profile_session_test.m" -o "$test_dir/profile-session"
    for phase in first-A first-B return-A; do
        "$test_dir/profile-session" "$test_dir" "$phase"
    done
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation -framework Security \
        "$project_dir/MiOSTweak/MiOSKeychainNamespace.m" \
        "$project_dir/MiOSTweak/MiOSKeychainTransport.m" \
        "$project_dir/Tests/keychain_namespace_test.m" -o "$test_dir/keychain-namespace"
    "$test_dir/keychain-namespace"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/MiOSTweak/MiOSAppGroupIsolation.m" \
        "$project_dir/MiOSTweak/MiOSContainerReset.m" \
        "$project_dir/Tests/app_group_isolation_test.m" -o "$test_dir/app-groups"
    "$test_dir/app-groups"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSDeviceProfile.m" \
        "$project_dir/Tests/device_profile_test.m" -o "$test_dir/device-profile"
    "$test_dir/device-profile"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSPreferenceNamespace.m" \
        "$project_dir/Tests/preference_namespace_test.m" -o "$test_dir/preference-namespace"
    "$test_dir/preference-namespace"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/MiOSTweak/MiOSContainerReset.m" \
        "$project_dir/Tests/container_reset_test.m" -o "$test_dir/container-reset"
    "$test_dir/container-reset"
    xcrun --sdk macosx clang -fobjc-arc -framework Foundation \
        "$project_dir/Shared/MiOSContainerIdentity.m" \
        "$project_dir/Tests/container_identity_test.m" -o "$test_dir/container-identity"
    "$test_dir/container-identity"
else
    printf '%s\n' 'SKIP: Foundation/Keychain mock/App Group tests require macOS.'
fi
