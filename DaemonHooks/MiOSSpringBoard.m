// MiOSSpringBoard.m
#import "MiOSDaemonContext.h"
#import "MiOSDaemonHooking.h"
#import "../Shared/MiOSProcessLease.h"
#import "../Shared/MiOSProfileConfiguration.h"
#import <objc/message.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <signal.h>
#include <unistd.h>
static NSDictionary *previousSelection;
static dispatch_queue_t selectionQueue;
static MiOSDaemonHook launchHooks[3];
static BOOL launchInstalled[3];

static NSString *normalizedPath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) return nil;
    NSString *value = path.stringByStandardizingPath;
    return [value hasPrefix:@"/private/var/"] ? [value substringFromIndex:8] : value;
}
static BOOL ownedDirectory(NSString *path, uid_t owner) {
    struct stat status;
    return path && lstat(path.fileSystemRepresentation, &status) == 0 &&
        S_ISDIR(status.st_mode) && status.st_uid == owner;
}
static BOOL objectGetter(id object, SEL selector) {
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    return signature && signature.numberOfArguments == 2 && signature.methodReturnType[0] == '@';
}
static void prepareLaunch(id request) {
    SEL contextGetter = @selector(context), bundleGetter = @selector(bundleIdentifier);
    if (!objectGetter(request, contextGetter)) return;
    id context = ((id (*)(id, SEL))objc_msgSend)(request, contextGetter);
    if (!objectGetter(context, bundleGetter)) return;
    NSString *owner = ((id (*)(id, SEL))objc_msgSend)(context, bundleGetter);
    if (!MiOSValidProfileOwner(owner)) return;
    SEL environmentGetter = NSSelectorFromString(@"_additionalEnvironment");
    SEL environmentSetter = NSSelectorFromString(@"_setAdditionalEnvironment:");
    NSMethodSignature *setter = [context methodSignatureForSelector:environmentSetter];
    if (!objectGetter(context, environmentGetter) || !setter || setter.numberOfArguments != 3 ||
        setter.methodReturnType[0] != 'v' || [setter getArgumentTypeAtIndex:2][0] != '@') return;
    NSString *base = @"/var/mobile/Library/Preferences/MiOS";
    NSDictionary *document = [NSDictionary dictionaryWithContentsOfFile:[[base stringByAppendingPathComponent:@"apps"]
        stringByAppendingPathComponent:[owner stringByAppendingString:@".plist"]]];
    NSDictionary *selection = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"com.mios.containerprefs.plist"]];
    NSDictionary *core = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"com.mios.core.plist"]];
    if (![document isKindOfClass:NSDictionary.class] ||
        (core[@"enabled"] && ![core[@"enabled"] isEqual:@YES])) return;
    NSString *identifier = nil;
    NSDictionary *settings = MiOSResolveRuntimeProfile(document, selection, owner, NO, &identifier, NULL);
    if (![settings[@"enabled"] boolValue] || ![settings[@"containerEnabled"] boolValue] ||
        !MiOSValidContainerIdentifier(identifier) || [identifier isEqual:@"DEFAULT"]) return;
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL lookup = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (!proxyClass || ![proxyClass respondsToSelector:lookup]) return;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyClass, lookup, owner);
    SEL dataURL = NSSelectorFromString(@"dataContainerURL");
    if (!objectGetter(proxy, dataURL)) return;
    NSURL *url = ((id (*)(id, SEL))objc_msgSend)(proxy, dataURL);
    if (![url isKindOfClass:NSURL.class] || !url.isFileURL) return;
    NSString *home = normalizedPath(url.path);
    NSString *recorded = normalizedPath(document[@"dataRoot"]);
    if (![home isEqual:recorded] || ![home.stringByDeletingLastPathComponent isEqual:@"/var/mobile/Containers/Data/Application"] ||
        ![[NSUUID alloc] initWithUUIDString:home.lastPathComponent]) return;
    struct stat native;
    if (lstat(home.fileSystemRepresentation, &native) || !S_ISDIR(native.st_mode) ||
        ![normalizedPath([home stringByResolvingSymlinksInPath]) isEqual:home]) return;
    NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:[home stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
    if (![metadata[@"MCMMetadataIdentifier"] isEqual:owner]) return;
    NSString *root = [[home stringByAppendingPathComponent:@"___MiOS_Containers"] stringByAppendingPathComponent:identifier];
    NSString *temporary = [root stringByAppendingPathComponent:@"tmp"];
    if (!ownedDirectory([home stringByAppendingPathComponent:@"___MiOS_Containers"], native.st_uid) ||
        !ownedDirectory(root, native.st_uid) || !ownedDirectory(temporary, native.st_uid)) return;
    id existing = ((id (*)(id, SEL))objc_msgSend)(context, environmentGetter);
    if (existing && ![existing isKindOfClass:NSDictionary.class]) return;
    NSMutableDictionary *environment = [existing mutableCopy] ?: [NSMutableDictionary new];
    environment[@"MIOS_NATIVE_HOME"] = home;
    environment[@"HOME"] = root;
    environment[@"CFFIXED_USER_HOME"] = root;
    environment[@"TMPDIR"] = temporary;
    ((void (*)(id, SEL, id))objc_msgSend)(context, environmentSetter, environment);
}
static id launchError0(id receiver, SEL selector, id request, NSError **error) {
    prepareLaunch(request);
    return ((id (*)(id, SEL, id, NSError **))launchHooks[0].original)(receiver, selector, request, error);
}
static id launchError1(id receiver, SEL selector, id request, NSError **error) {
    prepareLaunch(request);
    return ((id (*)(id, SEL, id, NSError **))launchHooks[1].original)(receiver, selector, request, error);
}
static void launchCompletion(id receiver, SEL selector, id request, id completion) {
    prepareLaunch(request);
    ((void (*)(id, SEL, id, id))launchHooks[2].original)(receiver, selector, request, completion);
}
static void installLaunchHooks(void) {
    Class manager = NSClassFromString(@"RBProcessManager");
    if (!manager) { MiOSDaemonCapability(@"launch-environment", NO); return; }
    NSArray *selectors = @[@"executeLaunchRequest:withError:", @"_executeLaunchRequest:withError:",
        @"executeLaunchRequest:withCompletion:"];
    IMP implementations[] = {(IMP)launchError0, (IMP)launchError1, (IMP)launchCompletion};
    for (NSUInteger i = 0; i < selectors.count; ++i) {
        if (launchInstalled[i]) continue;
        SEL selector = NSSelectorFromString(selectors[i]);
        if (!class_getInstanceMethod(manager, selector)) continue;
        MiOSDaemonHook candidate = {0};
        if (!MiOSDaemonPrepareHook(manager, selector, i == 2 ? "v" : "@", i == 2 ? @[@"@", @"@"] : @[@"@", @"^"], NULL, &candidate)) continue;
        launchHooks[i] = candidate;
        launchInstalled[i] = MiOSDaemonInstallHook(&launchHooks[i], implementations[i], (void *)implementations[i]);
    }
    MiOSDaemonCapability(@"launch-environment", launchInstalled[0] || launchInstalled[1] || launchInstalled[2]);
}
static NSDictionary *selectionSnapshot(void) {
    NSString *base = @"/var/mobile/Library/Preferences/MiOS";
    NSDictionary *selection = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"com.mios.containerprefs.plist"]];
    NSDictionary *selected = selection[@"activeContainers"];
    if (![selected isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *out = [NSMutableDictionary new];
    for (NSString *owner in selected) {
        if (!MiOSValidProfileOwner(owner)) continue;
        NSString *path = [[base stringByAppendingPathComponent:@"apps"] stringByAppendingPathComponent:[owner stringByAppendingString:@".plist"]];
        NSDictionary *profile = [NSDictionary dictionaryWithContentsOfFile:path];
        NSString *identifier = nil;
        NSDictionary *settings = MiOSResolveRuntimeProfile(profile, selection, owner, YES, &identifier, NULL);
        if (!settings || !profile[@"dataRoot"]) continue;
        out[owner] = @[identifier, settings[@"activationToken"] ?: @""];
    }
    return out;
}
static void selectionChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(selectionQueue, ^{
        NSDictionary *current = selectionSnapshot();
        // Missing, unreadable or malformed preferences are never explicit
        // changes to Default. Act only on a validated, persisted selection.
        if (!current) return;
        if (!previousSelection) { previousSelection = current; return; }
        NSMutableSet *changed = [NSMutableSet new];
        for (NSString *owner in current)
            if (![current[owner] isEqual:previousSelection[owner]]) [changed addObject:owner];
        previousSelection = current;
        if (!changed.count) return;
        int mib[] = {CTL_KERN,KERN_PROC,KERN_PROC_ALL}; size_t length = 0;
        if (sysctl(mib, 3, NULL, &length, NULL, 0) || !length) return;
        struct kinfo_proc *list = calloc(1, length); if (!list) return;
        if (sysctl(mib, 3, list, &length, NULL, 0) == 0) {
            for (size_t i = 0; i < length / sizeof(*list); ++i) {
                pid_t pid = list[i].kp_proc.p_pid; if (pid <= 1 || pid == getpid()) continue;
                NSString *birth = [NSString stringWithFormat:@"%lld-%d", (long long)list[i].kp_proc.p_starttime.tv_sec, (int)list[i].kp_proc.p_starttime.tv_usec];
                NSString *owner = MiOSOwnerForPID(pid);
                if (owner.length && [changed containsObject:owner] && ![owner isEqual:@"com.mios.app"] && [birth isEqual:MiOSProcessBirth(pid)]) {
                    if (kill(pid, SIGTERM) != 0 && errno != ESRCH) NSLog(@"[miOS] Unable to terminate selected app process (%d).", errno);
                }
            }
        }
        free(list);
    });
}
void MiOSInstallDaemonModule(void) {
    installLaunchHooks();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        selectionQueue = dispatch_queue_create("com.mios.selection", DISPATCH_QUEUE_SERIAL);
        dispatch_async(selectionQueue, ^{
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, selectionChanged,
                CFSTR("com.mios.container-selection-changed"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            previousSelection = selectionSnapshot();
            MiOSDaemonCapability(@"selection-coordinator", YES);
        });
    });
}
