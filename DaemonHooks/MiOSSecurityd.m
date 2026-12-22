// MiOSSecurityd.m
#import "MiOSDaemonContext.h"
#import "../MiOSTweak/MiOSKeychainNamespace.h"
#import "../MiOSTweak/MiOSKeychainTransport.h"
#import <substrate.h>
#include <stdbool.h>
#include <stdio.h>

// Published Apple SecItemServer.h signatures. SecurityClient remains opaque:
// all native access groups, authorization and cryptographic operations stay native.
static bool (*serverAdd)(CFDictionaryRef, void *, CFTypeRef *, CFErrorRef *);
static bool (*serverCopy)(CFDictionaryRef, void *, CFTypeRef *, CFErrorRef *);
static bool (*serverUpdate)(CFDictionaryRef, CFDictionaryRef, void *, CFErrorRef *);
static bool (*serverDelete)(CFDictionaryRef, void *, CFErrorRef *);
static __thread unsigned backendDepth;
@interface MiOSServerKeychain : NSObject <MiOSKeychainBackend>
@property (nonatomic) void *client;
@property (nonatomic, strong) NSError *lastError;
@end
@implementation MiOSServerKeychain
- (OSStatus)finish:(BOOL)success error:(CFErrorRef)error {
    self.lastError = CFBridgingRelease(error);
    return success ? errSecSuccess : self.lastError ? (OSStatus)self.lastError.code : errSecInternalComponent;
}
- (OSStatus)add:(NSDictionary *)attributes result:(id __autoreleasing *)result {
    CFTypeRef value = NULL; CFErrorRef error = NULL; bool ok; backendDepth++;
    @try { ok = serverAdd((__bridge CFDictionaryRef)attributes, self.client, result ? &value : NULL, &error); }
    @finally { backendDepth--; }
    id object = CFBridgingRelease(value); if (result) *result = object;
    return [self finish:ok error:error];
}
- (OSStatus)copyMatching:(NSDictionary *)query result:(id __autoreleasing *)result {
    CFTypeRef value = NULL; CFErrorRef error = NULL; bool ok; backendDepth++;
    @try { ok = serverCopy((__bridge CFDictionaryRef)query, self.client, result ? &value : NULL, &error); }
    @finally { backendDepth--; }
    id object = CFBridgingRelease(value); if (result) *result = object;
    return [self finish:ok error:error];
}
- (OSStatus)update:(NSDictionary *)query attributes:(NSDictionary *)attributes {
    CFErrorRef error = NULL; bool ok; backendDepth++;
    @try { ok = serverUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attributes, self.client, &error); }
    @finally { backendDepth--; }
    return [self finish:ok error:error];
}
- (OSStatus)deleteMatching:(NSDictionary *)query {
    CFErrorRef error = NULL; bool ok; backendDepth++;
    @try { ok = serverDelete((__bridge CFDictionaryRef)query, self.client, &error); }
    @finally { backendDepth--; }
    return [self finish:ok error:error];
}
@end
static bool finish(OSStatus status, MiOSServerKeychain *backend, CFErrorRef *error) {
    if (status == errSecSuccess) return true;
    if (error) *error = backend.lastError && backend.lastError.code == status ?
        (CFErrorRef)CFBridgingRetain(backend.lastError) : CFErrorCreate(kCFAllocatorDefault, kCFErrorDomainOSStatus, status, NULL);
    return false;
}
static bool run(unsigned operation, CFDictionaryRef raw, CFDictionaryRef update, void *client, CFTypeRef *result, CFErrorRef *error) {
    MiOSDaemonContext *ctx = backendDepth ? nil : MiOSCurrentDaemonContext();
    if (!ctx || !raw || CFGetTypeID(raw) != CFDictionaryGetTypeID()) {
        if (operation == 0) return serverAdd(raw, client, result, error);
        if (operation == 1) return serverCopy(raw, client, result, error);
        if (operation == 2) return serverUpdate(raw, update, client, error);
        return serverDelete(raw, client, error);
    }
    if (ctx.blocked) return finish(errSecNotAvailable, nil, error);
    MiOSDaemonRecordOperation(@[@"secitem-add", @"secitem-copy", @"secitem-update", @"secitem-delete"][operation], ctx);
    MiOSServerKeychain *backend = [MiOSServerKeychain new]; backend.client = client;
    MiOSKeychainNamespace *space = [[MiOSKeychainNamespace alloc] initWithBundleID:ctx.owner containerID:ctx.containerID backend:backend];
    NSString *marker = MiOSKeychainWirePrefix(ctx.owner, ctx.containerID);
    NSDictionary *query = MiOSKeychainLogicalAttributes((__bridge NSDictionary *)raw, marker);
    NSDictionary *changes = update && CFGetTypeID(update) == CFDictionaryGetTypeID() ? MiOSKeychainLogicalAttributes((__bridge NSDictionary *)update, marker) : nil;
    if (!space || !query || (operation == 2 && !changes)) return finish(errSecParam, backend, error);
    id value = nil; OSStatus status;
    if (operation == 0) status = [space add:query result:result ? &value : NULL];
    else if (operation == 1) status = [space copyMatching:query result:result ? &value : NULL];
    else if (operation == 2) status = [space update:query attributes:changes];
    else status = [space deleteMatching:query];
    if (status == errSecSuccess && result) *result = value ? CFBridgingRetain(MiOSKeychainWireResult(value, marker)) : NULL;
    return finish(status, backend, error);
}
static bool add(CFDictionaryRef q, void *c, CFTypeRef *r, CFErrorRef *e) { return run(0, q, NULL, c, r, e); }
static bool copy(CFDictionaryRef q, void *c, CFTypeRef *r, CFErrorRef *e) { return run(1, q, NULL, c, r, e); }
static bool update(CFDictionaryRef q, CFDictionaryRef a, void *c, CFErrorRef *e) { return run(2, q, a, c, NULL, e); }
static bool removeItem(CFDictionaryRef q, void *c, CFErrorRef *e) { return run(3, q, NULL, c, NULL, e); }
static void *securitydItemSymbol(MSImageRef image, const char *name) {
    if (!image) return NULL;
    char symbol[64];
    // securityd has used both spellings in its private symbol table.
    snprintf(symbol, sizeof(symbol), "__%s", name);
    void *result = MSFindSymbol(image, symbol);
    if (result) return result;
    snprintf(symbol, sizeof(symbol), "_%s", name);
    return MSFindSymbol(image, symbol);
}
void MiOSInstallDaemonModule(void) {
    static BOOL attempted;
    if (attempted) return;
    // Prefer securityd's SecItem entry points, which receive the SecClient
    // context and are where Doritos installs its four operation hooks.
    MSImageRef image = MSGetImageByName("/usr/libexec/securityd");
    void *a = securitydItemSymbol(image, "SecItemAdd");
    void *c = securitydItemSymbol(image, "SecItemCopyMatching");
    void *u = securitydItemSymbol(image, "SecItemUpdate");
    void *d = securitydItemSymbol(image, "SecItemDelete");
    if (!a || !c || !u || !d) {
        // Keep support for versions exposing the SecServerItem entry points.
        a = MiOSDaemonSymbol("SecServerItemAdd"); c = MiOSDaemonSymbol("SecServerItemCopyMatching");
        u = MiOSDaemonSymbol("SecServerItemUpdate"); d = MiOSDaemonSymbol("SecServerItemDelete");
    }
    if (a && c && u && d) {
        attempted = YES;
        MSHookFunction(a, (void *)add, (void **)&serverAdd); MSHookFunction(c, (void *)copy, (void **)&serverCopy);
        MSHookFunction(u, (void *)update, (void **)&serverUpdate); MSHookFunction(d, (void *)removeItem, (void **)&serverDelete);
    }
    MiOSDaemonCapability(@"password-namespace", serverAdd && serverCopy && serverUpdate && serverDelete);
}
