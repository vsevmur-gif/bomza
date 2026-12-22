THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = MiOS
ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:15.3

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MiOSTweak MiOSSecurityd MiOSCfPrefsd MiOSContainermanagerd MiOSLsd MiOSAccountsd MiOSMediaServerd MiOSSpringBoard
# Recovery only. An application-side +load check runs too late to prevent
# Objective-C class registration in processes matched by a broad filter.
MiOSTweak_FILES = Recovery/MiOSRecovery.c

# Recovery has no application-side lease writer. All seven exact-filter
# targets must pass requests through untouched, even in a service preview.
MiOSSecurityd_FILES = DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSSecurityd.m MiOSTweak/MiOSKeychainNamespace.m MiOSTweak/MiOSKeychainTransport.m
MiOSSecurityd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=securityd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSSecurityd_LIBRARIES = sandy substrate
MiOSSecurityd_FRAMEWORKS = Foundation CoreFoundation Security

MiOSCfPrefsd_FILES = DaemonHooks/MiOSDaemonHooking.m DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSCfPrefsd.m
MiOSCfPrefsd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=cfprefsd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSCfPrefsd_LIBRARIES = sandy substrate root
MiOSCfPrefsd_FRAMEWORKS = Foundation CoreFoundation

MiOSContainermanagerd_FILES = DaemonHooks/MiOSDaemonHooking.m DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSContainermanagerd.m
MiOSContainermanagerd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=containermanagerd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSContainermanagerd_LIBRARIES = sandy substrate root
MiOSContainermanagerd_FRAMEWORKS = Foundation CoreFoundation

MiOSLsd_FILES = DaemonHooks/MiOSDaemonHooking.m DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSLsd.m
MiOSLsd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=lsd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSLsd_LIBRARIES = sandy substrate root
MiOSLsd_FRAMEWORKS = Foundation CoreFoundation

MiOSAccountsd_FILES = DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSAccountsd.m
MiOSAccountsd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=accountsd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSAccountsd_LIBRARIES = sandy substrate
MiOSAccountsd_FRAMEWORKS = Foundation CoreFoundation

MiOSMediaServerd_FILES = DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSMediaServerd.m Shared/MiOSDeviceProfile.m
MiOSMediaServerd_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=mediaserverd -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOSMediaServerd_LIBRARIES = sandy substrate
MiOSMediaServerd_FRAMEWORKS = Foundation CoreFoundation CFNetwork

MiOSSpringBoard_FILES = DaemonHooks/MiOSDaemonHooking.m DaemonHooks/MiOSDaemonContext.m Shared/MiOSDaemonReadiness.m Shared/MiOSProcessLease.m Shared/MiOSProfileConfiguration.m DaemonHooks/MiOSSpringBoard.m
MiOSSpringBoard_CFLAGS = -DMIOS_RECOVERY_NO_APP_LEASE=1 -DMIOS_EXPECTED_DAEMON=SpringBoard -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new -DMIOS_SPRINGBOARD_NO_XPC=1
MiOSSpringBoard_LIBRARIES = sandy substrate
MiOSSpringBoard_FRAMEWORKS = Foundation CoreFoundation

APPLICATION_NAME = MiOS
MiOS_ARCHS = arm64
MiOS_FILES = $(filter-out MiOSApp/Models/MiOSMapTiles.m,$(wildcard MiOSApp/*.m) $(wildcard MiOSApp/Controllers/*.m) $(wildcard MiOSApp/Views/*.m) $(wildcard MiOSApp/Models/*.m) $(wildcard MiOSApp/Utils/*.m) $(wildcard MiOSApp/UI/*.m) $(wildcard Shared/*.m))
MiOS_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Werror=unguarded-availability-new
MiOS_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreLocation
MiOS_LIBRARIES = sandy
MiOS_INSTALL_PATH = /Applications
MiOS_CODESIGN_FLAGS = -Sentitlements.plist -Icom.mios.app

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/application.mk


# Ship no active filters. A postinst-only switch is too late during unpack.
after-stage::
	python3 scripts/park-recovery-filters.py "$(THEOS_STAGING_DIR)"
