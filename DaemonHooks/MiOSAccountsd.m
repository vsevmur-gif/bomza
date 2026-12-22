// MiOSAccountsd.m
#import "MiOSDaemonContext.h"
void MiOSInstallDaemonModule(void) {
    // Apple Accounts is a device-wide store, not Instagram's login store.
    // Isolated processes cannot read OR mutate that shared store. Their app
    // logins remain in the file/Keychain namespaces. Native Default is unchanged.
    MiOSDaemonBlockSharedStore();
    MiOSDaemonCapability(@"shared-account-store-gate", YES);
}
