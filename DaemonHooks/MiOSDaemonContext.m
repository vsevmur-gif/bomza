// MiOSDaemonContext.m
#import "MiOSDaemonContext.h"
#import "../Shared/MiOSBuild.h"
#import "../Shared/MiOSProcessLease.h"
#import "../Shared/MiOSDaemonReadiness.h"
#import "../Shared/MiOSProfileConfiguration.h"
#import "../Shared/MiOSPathRouting.h"
#import <substrate.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <sys/stat.h>
#include <unistd.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <os/log.h>
#include <fcntl.h>
#include <stdio.h>
#include <time.h>

#include <stdlib.h>
#include "MiOSDaemonStartup.h"
#ifndef MIOS_EXPECTED_DAEMON
#error Each service must define MIOS_EXPECTED_DAEMON to match its exact executable filter.
#endif
#define MIOS_STRING_INNER(value) #value
#define MIOS_STRING(value) MIOS_STRING_INNER(value)
#ifndef MIOS_RECOVERY_NO_APP_LEASE
#error The build must explicitly declare whether Recovery has no lease writer.
#endif
#if MIOS_RECOVERY_NO_APP_LEASE
// The package audit checks this exact process-specific marker in both slices.
__attribute__((used, visibility("default")))
const char MiOSDaemonPreviewMarker[] = "miOS-daemon-preview-no-interception-v1:" MIOS_STRING(MIOS_EXPECTED_DAEMON);
#endif
extern int libSandy_applyProfile(const char *);
@implementation MiOSDaemonContext @end
static __thread void *requestContext;
static __thread void *requestConnection;
static __thread BOOL resolving;
static NSCache *contexts;
static NSRecursiveLock *contextLock;
static NSMutableDictionary *capabilities;
static NSMutableDictionary *traffic;
static NSMutableDictionary *hookDetails;
static BOOL reportPending, capabilityReportPending;
static dispatch_queue_t reportQueue;
#ifndef MIOS_SPRINGBOARD_NO_XPC
static void (*nativeSetHandler)(void *, void (^)(void *));
static pid_t (*connectionPID)(void *);
static void *(*objectType)(void *);
static void *dictionaryType;
#endif
static void (*cancelConnection)(void *);
static NSMutableSet *claimedMethods;
static atomic_bool blockSharedStore;
#ifndef MIOS_SPRINGBOARD_NO_XPC
static MiOSDaemonRetryState imageRetries;
#endif
static dispatch_queue_t installationQueue;
static BOOL profileGranted;
static const char *bootModule = "unknown";
static MiOSBootJournal bootJournal;
static char bootQueueKey;
static atomic_uint queuedBootEvents;

// This function runs only on the private serial worker, never on a loader
// thread, in a dyld callback, in an XPC handler or on SpringBoard's main queue.
static void persistBootEvent(const char *stage, long timestamp) {
    static bool earlyWarning, lateWarning, flushWarning;
    if (!MiOSBootRecord(&bootJournal, "/var/mobile/Library/MiOS",
                        "/var/mobile/Library/Preferences/MiOS/daemon-status", bootModule, stage, timestamp)) {
        bool *warned = profileGranted ? &lateWarning : &earlyWarning;
        if (!*warned) {
            *warned = true;
            os_log_error(OS_LOG_DEFAULT, "miOS boot: file-log-unavailable module=%{public}s pid=%d granted=%d",
                         bootModule, getpid(), (int)profileGranted);
        }
    }
    if (bootJournal.flushFailed && !flushWarning) {
        flushWarning = true;
        os_log_error(OS_LOG_DEFAULT, "miOS boot: file-flush-unavailable module=%{public}s pid=%d", bootModule, getpid());
    }
}

static void MiOSBootEventAt(const char *stage, long timestamp) {
    if (!MiOSBootStageKnown(stage)) return;
    os_log(OS_LOG_DEFAULT, "miOS boot: %{public}s module=%{public}s pid=%d", stage, bootModule, getpid());
    if (dispatch_get_specific(&bootQueueKey) == &bootQueueKey) {
        // Record a checkpoint before this worker enters a potentially
        // blocking call. No synchronous dispatch to another queue.
        persistBootEvent(stage, timestamp);
        return;
    }
    if (atomic_fetch_add(&queuedBootEvents, 1) >= 32) {
        atomic_fetch_sub(&queuedBootEvents, 1);
        return;
    }
    dispatch_async(installationQueue, ^{
        persistBootEvent(stage, timestamp);
        atomic_fetch_sub(&queuedBootEvents, 1);
    });
}
static void MiOSBootEvent(const char *stage) {
    MiOSBootEventAt(stage, (long)time(NULL));
}
static void recordProfileResult(int status) {
    profileGranted = status == 0;
    MiOSBootEvent(profileGranted ? "profile-granted" : "profile-rejected");
    if (status != 0)
        os_log_error(OS_LOG_DEFAULT, "miOS boot: profile status=%d module=%{public}s pid=%d", status, bootModule, getpid());
}
// Report queue only. Avoid emitting periodic traffic and repeated failures.
static void reportOutcome(const char *stage) {
    static const char *last;
    if (last && strcmp(last, stage) == 0) return;
    last = stage;
    MiOSBootEvent(stage);
}
static NSString *daemonName(void) { return [NSString stringWithUTF8String:bootModule]; }
void MiOSDaemonBlockSharedStore(void) { blockSharedStore = YES; }
BOOL MiOSDaemonClaimMethod(Method method) {
    NSValue *key = [NSValue valueWithPointer:method];
    @synchronized (claimedMethods) {
        if ([claimedMethods containsObject:key]) return NO;
        [claimedMethods addObject:key]; return YES;
    }
}
BOOL MiOSDaemonObjectReplyBlock(id block) {
    Class blockClass = NSClassFromString(@"NSBlock");
    if (!block || !blockClass || ![block isKindOfClass:blockClass]) return NO;
    // Read the documented Blocks ABI signature; never invoke an unknown reply ABI.
    struct BlockLayout { void *isa; int flags; int reserved; void *invoke; void *descriptor; };
    const struct BlockLayout *layout = (__bridge const void *)block;
    if (!(layout->flags & (1 << 30)) || !layout->descriptor) return NO;
    const unsigned char *descriptor = layout->descriptor;
    descriptor += 2 * sizeof(unsigned long);
    if (layout->flags & (1 << 25)) descriptor += 2 * sizeof(void *);
    const char *encoding = *(const char *const *)descriptor;
    if (!encoding) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:encoding];
    return signature.numberOfArguments == 3 && signature.methodReturnType[0] == 'v' &&
        [signature getArgumentTypeAtIndex:1][0] == '@' && [signature getArgumentTypeAtIndex:2][0] == '@';
}

static NSString *canonical(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) return nil;
    NSString *out = path.stringByStandardizingPath;
    return [out hasPrefix:@"/private/var/"] ? [out substringFromIndex:8] : out;
}
static NSString *bundlePathForPID(pid_t pid) {
    typedef int (*PIDPath)(int, void *, uint32_t);
    PIDPath fn = (PIDPath)dlsym(RTLD_DEFAULT, "proc_pidpath");
    char buffer[4096] = {0};
    if (!fn || fn(pid, buffer, sizeof(buffer)) <= 0) return nil;
    NSString *path = [[NSString stringWithUTF8String:buffer] stringByDeletingLastPathComponent];
    while (path.length > 1 && ![path.pathExtension isEqual:@"app"]) path = path.stringByDeletingLastPathComponent;
    return [path.pathExtension isEqual:@"app"] ? path : nil;
}
NSString *MiOSOwnerForPID(pid_t pid) {
    NSString *bundle = bundlePathForPID(pid);
    id owner = bundle ? [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"] : nil;
    return MiOSValidProfileOwner(owner) ? owner : nil;
}
static BOOL validHome(NSString *path, NSString *owner) {
    if (![path isKindOfClass:NSString.class]) return NO;
    NSString *normalized = canonical(path);
    NSString *base = normalized.stringByDeletingLastPathComponent;
    if (![@[@"/var/mobile/Containers/Data/Application", @"/var/mobile/Containers/Data/PluginKitPlugin"] containsObject:base]) return NO;
    if (![[NSUUID alloc] initWithUUIDString:normalized.lastPathComponent]) return NO;
    if (![canonical([normalized stringByResolvingSymlinksInPath]) isEqual:normalized]) return NO;
    NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:[normalized stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
    return [metadata[@"MCMMetadataIdentifier"] isEqual:owner];
}
static NSString *extensionHome(pid_t pid) {
    typedef int (*PIDPath)(int, void *, uint32_t);
    PIDPath fn = (PIDPath)dlsym(RTLD_DEFAULT, "proc_pidpath"); char buffer[4096] = {0};
    if (!fn || fn(pid, buffer, sizeof(buffer)) <= 0) return nil;
    NSString *bundle = [[NSString stringWithUTF8String:buffer] stringByDeletingLastPathComponent];
    if (![bundle.pathExtension isEqual:@"appex"]) return nil;
    NSString *identifier = [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"];
    if (![identifier isKindOfClass:NSString.class] || !identifier.length) return nil;
    NSString *base = @"/var/mobile/Containers/Data/PluginKitPlugin";
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:base error:NULL]) {
        NSString *candidate = [base stringByAppendingPathComponent:name];
        if (validHome(candidate, identifier)) return candidate;
    }
    return nil;
}
MiOSDaemonContext *MiOSContextForPID(pid_t pid) {
    if (MIOS_RECOVERY_NO_APP_LEASE || resolving || pid <= 1 || pid == getpid()) return nil;
    resolving = YES;
    @try {
        NSString *birth = MiOSProcessBirth(pid);
        NSString *owner = MiOSOwnerForPID(pid);
        if (!owner.length || [owner hasPrefix:@"com.apple."] || [owner isEqual:@"com.mios.app"]) return nil;
        NSString *key = [NSString stringWithFormat:@"%d/%@", pid, birth ?: @"unknown"];
        [contextLock lock];
        @try {
            MiOSDaemonContext *cached = [contexts objectForKey:key];
            if (cached) return cached;
            NSString *base = @"/var/mobile/Library/Preferences/MiOS";
            NSString *documentPath = [[base stringByAppendingPathComponent:@"apps"] stringByAppendingPathComponent:[owner stringByAppendingString:@".plist"]];
            NSDictionary *document = [NSDictionary dictionaryWithContentsOfFile:documentPath];
            if (!document && ![NSFileManager.defaultManager fileExistsAtPath:documentPath]) return nil;
            NSDictionary *core = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"com.mios.core.plist"]];
            NSDictionary *selection = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"com.mios.containerprefs.plist"]];
            NSString *selected = nil;
            NSDictionary *current = MiOSResolveRuntimeProfile(document, selection, owner, NO, &selected, NULL);
            NSString *home = document[@"dataRoot"];
            NSString *pluginHome = extensionHome(pid);
            BOOL homeValid = pluginHome != nil || validHome(home, owner);
            if (pluginHome) home = pluginHome;
            NSDictionary *lease = nil;
            if (birth && homeValid) lease = MiOSReadProcessLease(canonical(home), owner, pid, birth);
            BOOL invalidCore = core[@"enabled"] && ![core[@"enabled"] isKindOfClass:NSNumber.class];
            // Existing leases survive UI selection changes and global disable.
            // A missing lease never redirects a configured process to Default.
            BOOL enabled = lease ? [lease[@"settings"][@"enabled"] boolValue] && [lease[@"settings"][@"containerEnabled"] boolValue] :
                (!document || !current || invalidCore ||
                ((!core[@"enabled"] || [core[@"enabled"] boolValue]) && [current[@"enabled"] boolValue] && [current[@"containerEnabled"] boolValue]));
            if (!enabled) return nil;
            MiOSDaemonContext *ctx = [MiOSDaemonContext new];
            ctx.pid = pid; ctx.owner = owner; ctx.birth = birth;
            ctx.blocked = !lease; ctx.home = canonical(home);
            ctx.containerID = lease[@"containerID"]; ctx.settings = lease[@"settings"];
            // A blocked bootstrap request may be retried after +load writes the
            // lease. Never cache failure or a half-created record.
            if (lease) [contexts setObject:ctx forKey:key];
            return ctx;
        } @finally { [contextLock unlock]; }
    } @finally { resolving = NO; }
}
MiOSDaemonContext *MiOSCurrentDaemonContext(void) {
    if (MIOS_RECOVERY_NO_APP_LEASE) return nil;
    if (requestContext) return (__bridge MiOSDaemonContext *)requestContext;
    Class cls = NSClassFromString(@"NSXPCConnection");
    SEL current = NSSelectorFromString(@"currentConnection");
    if (![cls respondsToSelector:current]) return nil;
    id connection = ((id (*)(id, SEL))objc_msgSend)(cls, current);
    SEL pid = NSSelectorFromString(@"processIdentifier");
    return [connection respondsToSelector:pid] ? MiOSContextForPID(((pid_t (*)(id, SEL))objc_msgSend)(connection, pid)) : nil;
}
void MiOSWithDaemonContext(MiOSDaemonContext *context, void (^body)(void)) {
    void *previous = requestContext;
    requestContext = (__bridge void *)context;
    @try { body(); } @finally { requestContext = previous; }
}
void MiOSRejectCurrentConnection(void) {
    if (MIOS_RECOVERY_NO_APP_LEASE) return;
    if (requestConnection && cancelConnection) { cancelConnection(requestConnection); return; }
    Class cls = NSClassFromString(@"NSXPCConnection");
    SEL current = NSSelectorFromString(@"currentConnection");
    if ([cls respondsToSelector:current]) {
        id connection = ((id (*)(id, SEL))objc_msgSend)(cls, current);
        if ([connection respondsToSelector:@selector(invalidate)]) [connection invalidate];
    }
}
static BOOL prepareDestination(NSString *root, NSString *destination) {
    struct stat attributes;
    if (lstat(root.fileSystemRepresentation, &attributes) || !S_ISDIR(attributes.st_mode)) return NO;
    NSString *cursor = root;
    NSString *relative = [destination substringFromIndex:root.length];
    for (NSString *part in relative.pathComponents) {
        if ([part isEqual:@"/"] || !part.length) continue;
        cursor = [cursor stringByAppendingPathComponent:part];
        struct stat existing;
        if (lstat(cursor.fileSystemRepresentation, &existing) == 0) {
            if (!S_ISDIR(existing.st_mode) || existing.st_uid != attributes.st_uid) return NO;
            continue;
        }
        if (errno != ENOENT) return NO;
        if (mkdir(cursor.fileSystemRepresentation, 0700) != 0) {
            if (errno == EEXIST && lstat(cursor.fileSystemRepresentation, &existing) == 0 &&
                S_ISDIR(existing.st_mode) && existing.st_uid == attributes.st_uid) continue;
            return NO;
        }
        if (chown(cursor.fileSystemRepresentation, attributes.st_uid, attributes.st_gid) != 0) return NO;
    }
    return YES;
}
NSString *MiOSDaemonMapPath(MiOSDaemonContext *context, NSString *path, BOOL create) {
    if (!context || [context.containerID isEqual:@"DEFAULT"]) return path;
    if (context.blocked || ![path isKindOfClass:NSString.class] || !path.isAbsolutePath) return nil;
    NSString *native = canonical(path), *root = context.home, *destination = nil;
    if (MiOSPathInRoot(native.UTF8String, root.UTF8String))
        destination = [[root stringByAppendingPathComponent:@"___MiOS_Containers"] stringByAppendingPathComponent:context.containerID];
    else {
        NSString *groups = @"/var/mobile/Containers/Shared/AppGroup/";
        if ([native hasPrefix:groups]) {
            NSString *uuid = [[native substringFromIndex:groups.length] componentsSeparatedByString:@"/"].firstObject;
            if (![[NSUUID alloc] initWithUUIDString:uuid]) return nil;
            root = [groups stringByAppendingString:uuid];
            if (!MiOSPathInRoot(native.UTF8String, root.UTF8String)) return path;
            destination = [[[root stringByAppendingPathComponent:@"___MiOS_Containers"] stringByAppendingPathComponent:context.owner] stringByAppendingPathComponent:context.containerID];
        }
    }
    if (!destination) return path;
    if (create && !prepareDestination(root, destination)) return nil;
    char routed[PATH_MAX];
    int result = MiOSRoutePath(native.UTF8String, root.UTF8String, destination.UTF8String, routed, sizeof(routed));
    return result < 0 ? nil : result ? [NSString stringWithUTF8String:routed] : path;
}
BOOL MiOSDaemonMethodMatches(Method method, const char *result, NSArray<NSString *> *arguments) {
    if (!method || method_getNumberOfArguments(method) != arguments.count + 2) return NO;
    char *type = method_copyReturnType(method); BOOL valid = result && type && *type && strchr(result, type[0]); free(type);
    for (unsigned i = 0; valid && i < arguments.count; ++i) {
        type = method_copyArgumentType(method, i + 2);
        valid = type && *type && [arguments[i] containsString:[NSString stringWithFormat:@"%c", type[0]]]; free(type);
    }
    return valid;
}
void *MiOSDaemonSymbol(const char *name) {
    void *symbol = dlsym(RTLD_DEFAULT, name);
    if (symbol) return symbol;
    char label[256]; snprintf(label, sizeof(label), "_%s", name);
    return MSFindSymbol(NULL, label);
}
// Called only on reportQueue. Copy nested mutable entries under the lock,
// then release it before Foundation performs any I/O or process lookups.
static void writeDaemonReport(BOOL capabilityUpdate) {
    NSDictionary *flags, *counts, *hooks;
    @synchronized (capabilities) {
        if (capabilityUpdate) capabilityReportPending = NO;
        else reportPending = NO;
        flags = [capabilities copy];
        counts = [[NSDictionary alloc] initWithDictionary:traffic copyItems:YES];
        hooks = [[NSDictionary alloc] initWithDictionary:hookDetails copyItems:YES];
    }
    NSString *daemon = daemonName();
    NSString *key = MiOSRequiredDaemonCapabilities()[daemon];
    NSNumber *ready = key ? flags[key] : nil;
    static NSNumber *lastReady;
    if (ready && ![ready isEqual:lastReady]) {
        lastReady = ready;
        MiOSBootEvent(ready.boolValue ? "module-capability-ready" : "module-capability-unavailable");
    }
    NSString *directory = @"/var/mobile/Library/Preferences/MiOS/daemon-status";
    if (![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL]) {
        reportOutcome("report-directory-failed");
        return;
    }
    NSDictionary *report = @{@"schema":@1, @"buildID":MIOS_BUILD_ID, @"version":MIOS_BUILD_VERSION, @"daemon":daemon, @"pid":@(getpid()), @"uid":@(getuid()),
        @"birth":MiOSProcessBirth(getpid()) ?: @"", @"updatedAt":NSDate.date, @"capabilities":flags, @"traffic":counts, @"hooks":hooks};
    BOOL written = [report writeToFile:[directory stringByAppendingPathComponent:MiOSDaemonReportFilename(daemon, getuid())] atomically:YES];
    reportOutcome(written ? "report-write-ok" : "report-write-failed");
}
void MiOSDaemonRecordOperation(NSString *operation, MiOSDaemonContext *context) {
    if (MIOS_RECOVERY_NO_APP_LEASE) return;
    if (!context.owner.length || !operation.length) return;
    @synchronized (capabilities) {
        if (!traffic[context.owner] && traffic.count >= 32) return;
        NSMutableDictionary *counts = traffic[context.owner];
        if (!counts) { counts = [NSMutableDictionary new]; traffic[context.owner] = counts; }
        counts[operation] = @([counts[operation] unsignedLongLongValue] + 1);
        if (reportPending) return;
        reportPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), reportQueue, ^{
            @autoreleasepool { writeDaemonReport(NO); }
        });
    }
}
void MiOSDaemonHookDetail(NSString *key, NSDictionary *detail) {
    if (MIOS_RECOVERY_NO_APP_LEASE) return;
    @synchronized (capabilities) {
        if (!key.length || !detail) return;
        // Keep installed entries even when a framework has many absent candidates.
        if (!hookDetails[key] && hookDetails.count >= 512 && ![detail[@"status"] isEqual:@"installed"]) return;
        NSMutableDictionary *entry = [hookDetails[key] mutableCopy] ?: [NSMutableDictionary new];
        [entry addEntriesFromDictionary:detail]; hookDetails[key] = entry;
    }
}
void MiOSDaemonCapability(NSString *name, BOOL installed) {
    if (MIOS_RECOVERY_NO_APP_LEASE) return;
    @synchronized (capabilities) {
        capabilities[name] = @(installed);
        if (!profileGranted) return;
        // A pending traffic report must never delay a readiness update.
        if (capabilityReportPending) return;
        capabilityReportPending = YES;
        dispatch_async(reportQueue, ^{
            @autoreleasepool { writeDaemonReport(YES); }
        });
    }
}
#ifndef MIOS_SPRINGBOARD_NO_XPC
static void scopedSetHandler(void *connection, void (^handler)(void *)) {
    if (MIOS_RECOVERY_NO_APP_LEASE || !handler) { nativeSetHandler(connection, handler); return; }
    nativeSetHandler(connection, ^(void *event) {
        if (objectType(event) != dictionaryType) { handler(event); return; }
        @autoreleasepool {
            MiOSDaemonContext *ctx = MiOSContextForPID(connectionPID(connection));
            MiOSDaemonRecordOperation(ctx.blocked ? @"rejected-no-lease" : @"request", ctx);
            if (ctx.blocked || (ctx && blockSharedStore && ![ctx.containerID isEqual:@"DEFAULT"])) { MiOSDaemonRecordOperation(@"rejected-request", ctx); cancelConnection(connection); return; }
            void *previous = requestConnection; requestConnection = connection;
            @try { MiOSWithDaemonContext(ctx, ^{ handler(event); }); }
            @finally { requestConnection = previous; }
        }
    });
}
#endif
static void timedRetry(void) {
    @autoreleasepool {
        MiOSBootEvent("timed-retry-enter");
        MiOSInstallDaemonModule();
        MiOSBootEvent("timed-retry-return");
    }
}
#ifndef MIOS_SPRINGBOARD_NO_XPC
static void imageAdded(const struct mach_header *header, intptr_t slide) {
    if (!MiOSDaemonQueueImageRetry(&imageRetries)) return;
    dispatch_async(installationQueue, ^{
        if (!MiOSDaemonBeginImageRetry(&imageRetries)) return;
        @autoreleasepool {
            // Many images can arrive during launch. Trace only the first retry.
            static BOOL traced;
            BOOL first = !traced;
            traced = YES;
            if (first) MiOSBootEvent("image-retry-enter");
            MiOSInstallDaemonModule();
            if (first) MiOSBootEvent("image-retry-return");
        }
    });
}
#endif

// libSandy may wait for a synchronous XPC reply. Keep it off both the
// dynamic loader's initializer and SpringBoard's main queue. A stalled or
// rejected request must never lead to a module install or any retries.
static void prepareDaemon(void) {
    MiOSBootEvent("startup-worker-enter");
    @autoreleasepool {
        contexts = [NSCache new]; contexts.countLimit = 1024;
        contextLock = [NSRecursiveLock new]; capabilities = [NSMutableDictionary new];
        traffic = [NSMutableDictionary new]; hookDetails = [NSMutableDictionary new];
        reportQueue = dispatch_queue_create("com.mios.daemon-reports", DISPATCH_QUEUE_SERIAL);
        claimedMethods = [NSMutableSet new];
#ifdef MIOS_SPRINGBOARD_NO_XPC
        MiOSBootEvent("springboard-deferred-enter");
#endif
        MiOSBootEvent("profile-request-enter");
        uint64_t started = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
        int status = libSandy_applyProfile("MiOS-Daemons");
        if (!MiOSDaemonGrantInTime(started, clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)))
            status = ETIMEDOUT;
        recordProfileResult(status);
        MiOSDaemonCapability(@"configuration-access", status == 0);
#ifdef MIOS_SPRINGBOARD_NO_XPC
        MiOSDaemonCapability(@"request-context", NO);
        if (!MiOSDaemonMayInstall(status == 0, true, false)) return;
        // The worker can persist the handoff even if the main queue never
        // gets a chance to enter the installer itself.
        MiOSBootEvent("module-dispatch");
        dispatch_async(dispatch_get_main_queue(), ^{
            @autoreleasepool {
                MiOSBootEvent("module-install-enter");
                MiOSInstallDaemonModule();
                MiOSBootEvent("module-install-return");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                               dispatch_get_main_queue(), ^{ timedRetry(); });
            }
        });
#else
        if (status != 0) {
            MiOSDaemonCapability(@"request-context", NO);
            return;
        }
        connectionPID = dlsym(RTLD_DEFAULT, "xpc_connection_get_pid");
        cancelConnection = dlsym(RTLD_DEFAULT, "xpc_connection_cancel");
        objectType = dlsym(RTLD_DEFAULT, "xpc_get_type");
        dictionaryType = dlsym(RTLD_DEFAULT, "_xpc_type_dictionary");
        void *set = dlsym(RTLD_DEFAULT, "xpc_connection_set_event_handler");
        if (set && connectionPID && cancelConnection && objectType && dictionaryType) {
            MiOSBootEvent("xpc-hook-enter");
            MSHookFunction(set, (void *)scopedSetHandler, (void **)&nativeSetHandler);
            MiOSBootEvent("xpc-hook-return");
            if (!nativeSetHandler) MiOSBootEvent("xpc-hook-unavailable");
        } else {
            MiOSBootEvent("xpc-symbol-unavailable");
        }
        MiOSDaemonCapability(@"request-context", nativeSetHandler != NULL);
        if (!MiOSDaemonMayInstall(status == 0, false, nativeSetHandler != NULL)) return;
        MiOSBootEvent("module-install-enter");
        MiOSInstallDaemonModule();
        MiOSBootEvent("module-install-return");
        MiOSBootEvent("image-registration-enter");
        _dyld_register_func_for_add_image(imageAdded);
        MiOSBootEvent("image-registration-return");
        atomic_store(&imageRetries.listening, true);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), installationQueue, ^{
            atomic_store(&imageRetries.listening, false);
            timedRetry();
        });
#endif
    }
}
__attribute__((constructor)) static void MiOSDaemonStart(void) {
#ifdef MIOS_SPRINGBOARD_NO_XPC
    const bool springboard = true;
#else
    const bool springboard = false;
#endif
    const char *actual = getprogname();
    MiOSDaemonStartupMode mode = MiOSDaemonModeForProcess(MIOS_STRING(MIOS_EXPECTED_DAEMON),
                                                         actual, springboard, !MIOS_RECOVERY_NO_APP_LEASE);
    if (mode == MiOSDaemonSkip) return;
    bootModule = MiOSBootModule(actual);
    installationQueue = dispatch_queue_create("com.mios.daemon-installation", DISPATCH_QUEUE_SERIAL);
    if (!installationQueue) return;
    dispatch_queue_set_specific(installationQueue, &bootQueueKey, &bootQueueKey, NULL);
    // Only the private queue logs. A build without an application lease
    // writer cannot distinguish unavailable leases from failed enrollment.
    // Leave native connections and SpringBoard launches entirely untouched.
    long started = (long)time(NULL);
    dispatch_async(installationQueue, ^{
        MiOSBootEventAt("constructor-enter", started);
        if (mode == MiOSDaemonPassThrough) {
            os_log(OS_LOG_DEFAULT, "miOS boot: preview-pass-through module=%{public}s pid=%d", bootModule, getpid());
            MiOSBootEvent("module-capability-unavailable");
        }
    });
    if (mode != MiOSDaemonStartWithLeases) return;
#ifdef MIOS_SPRINGBOARD_NO_XPC
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        dispatch_async(installationQueue, ^{ prepareDaemon(); });
    });
#else
    dispatch_async(installationQueue, ^{ prepareDaemon(); });
#endif
}
