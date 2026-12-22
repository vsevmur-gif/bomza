// MiOSCfPrefsd.m
#import "MiOSDaemonContext.h"
#import "MiOSDaemonHooking.h"
#include <dlfcn.h>

// Some cfprefsd requests reach the daemon method without an NSXPC
// currentConnection. The incoming dictionary carries its XPC connection.
// Resolve that connection for the duration of this synchronous method call.
static MiOSDaemonHook messageHook;
static BOOL messageHookInstalled;
static void (*messageOriginal)(id, SEL, id, id);
static void sourceMessage(id receiver, SEL selector, id event, id reply) {
    if (!messageOriginal) return;
    typedef void *(*GetValue)(void *, const char *);
    typedef void *(*GetType)(void *);
    typedef pid_t (*GetPID)(void *);
    static GetValue getValue;
    static GetType getType;
    static GetPID getPID;
    static void *dictionaryType, *connectionType;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        getValue = (GetValue)dlsym(RTLD_DEFAULT, "xpc_dictionary_get_value");
        getType = (GetType)dlsym(RTLD_DEFAULT, "xpc_get_type");
        getPID = (GetPID)dlsym(RTLD_DEFAULT, "xpc_connection_get_pid");
        dictionaryType = dlsym(RTLD_DEFAULT, "_xpc_type_dictionary");
        connectionType = dlsym(RTLD_DEFAULT, "_xpc_type_connection");
    });
    if (!event || !getValue || !getType || !getPID || !dictionaryType || !connectionType ||
        getType((__bridge void *)event) != dictionaryType) {
        messageOriginal(receiver, selector, event, reply); return;
    }
    void *connection = getValue((__bridge void *)event, "connection");
    if (!connection || getType(connection) != connectionType) {
        messageOriginal(receiver, selector, event, reply); return;
    }
    MiOSDaemonContext *context = MiOSContextForPID(getPID(connection));
    MiOSDaemonRecordOperation(@"preferences-message", context);
    MiOSWithDaemonContext(context, ^{ messageOriginal(receiver, selector, event, reply); });
}

static BOOL isPrivateDomain(id domain) {
    return !([domain isKindOfClass:NSString.class] && ([domain hasPrefix:@"com.apple."] || [domain hasPrefix:@"NS"] || [domain isEqual:@".GlobalPreferences"] || [domain isEqual:@"kCFPreferencesAnyApplication"]));
}
static id scopedContainer(id domain, id container, MiOSDaemonContext *ctx) {
    if (!ctx || [ctx.containerID isEqual:@"DEFAULT"]) return container;
    if (ctx.blocked) return nil;
    if (!isPrivateDomain(domain)) return container;
    BOOL url = [container isKindOfClass:NSURL.class];
    NSString *path = url ? [container path] : [container isKindOfClass:NSString.class] ? container : ctx.home;
    NSString *scoped = MiOSDaemonMapPath(ctx, path, YES);
    return scoped ? (url ? [NSURL fileURLWithPath:scoped isDirectory:YES] : scoped) : nil;
}

static MiOSDaemonHook slots[2][MIOS_HOOK_SLOT_COUNT];
static unsigned used[2], installed;

static void source0(MiOSDaemonHook *h, id receiver, id domain, id container, id user, BOOL host, BOOL managed, BOOL managedContainer, id entitlement, id configuration, id perform, id after) {
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    MiOSDaemonRecordOperation(h->direct ? @"direct-preferences-source" : @"preferences-source", ctx);
    id scoped = scopedContainer(domain, container, ctx);
    if (!h->original || (ctx && (ctx.blocked || (!scoped && isPrivateDomain(domain) && ![ctx.containerID isEqual:@"DEFAULT"])))) { MiOSRejectCurrentConnection(); return; }
    if (h->direct) ((void (*)(id,id,id,id,BOOL,BOOL,BOOL,id,id,id,id))h->original)(receiver, domain, scoped, user, host, managed, managedContainer, entitlement, configuration, perform, after);
    else ((void (*)(id,SEL,id,id,id,BOOL,BOOL,BOOL,id,id,id,id))h->original)(receiver, h->selector, domain, scoped, user, host, managed, managedContainer, entitlement, configuration, perform, after);
}
#define SOURCE0(N) \
static void message0_##N(id receiver, SEL command, id domain, id container, id user, BOOL host, BOOL managed, BOOL managedContainer, id entitlement, id configuration, id perform, id after) { source0(&slots[0][N], receiver, domain, container, user, host, managed, managedContainer, entitlement, configuration, perform, after); } \
static void direct0_##N(id receiver, id domain, id container, id user, BOOL host, BOOL managed, BOOL managedContainer, id entitlement, id configuration, id perform, id after) { source0(&slots[0][N], receiver, domain, container, user, host, managed, managedContainer, entitlement, configuration, perform, after); }
MIOS_HOOK_SLOTS(SOURCE0)
#undef SOURCE0
#define M0(N) (IMP)message0_##N,
#define D0(N) (void *)direct0_##N,
static IMP message0[] = { MIOS_HOOK_SLOTS(M0) };
static void *direct0[] = { MIOS_HOOK_SLOTS(D0) };
#undef M0
#undef D0

static void source1(MiOSDaemonHook *h, id receiver, id domain, id container, id user, BOOL host, BOOL managed, id entitlement, id configuration, id perform, id after) {
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    MiOSDaemonRecordOperation(h->direct ? @"direct-preferences-source" : @"preferences-source", ctx);
    id scoped = scopedContainer(domain, container, ctx);
    if (!h->original || (ctx && (ctx.blocked || (!scoped && isPrivateDomain(domain) && ![ctx.containerID isEqual:@"DEFAULT"])))) { MiOSRejectCurrentConnection(); return; }
    if (h->direct) ((void (*)(id,id,id,id,BOOL,BOOL,id,id,id,id))h->original)(receiver, domain, scoped, user, host, managed, entitlement, configuration, perform, after);
    else ((void (*)(id,SEL,id,id,id,BOOL,BOOL,id,id,id,id))h->original)(receiver, h->selector, domain, scoped, user, host, managed, entitlement, configuration, perform, after);
}
#define SOURCE1(N) \
static void message1_##N(id receiver, SEL command, id domain, id container, id user, BOOL host, BOOL managed, id entitlement, id configuration, id perform, id after) { source1(&slots[1][N], receiver, domain, container, user, host, managed, entitlement, configuration, perform, after); } \
static void direct1_##N(id receiver, id domain, id container, id user, BOOL host, BOOL managed, id entitlement, id configuration, id perform, id after) { source1(&slots[1][N], receiver, domain, container, user, host, managed, entitlement, configuration, perform, after); }
MIOS_HOOK_SLOTS(SOURCE1)
#undef SOURCE1
#define M1(N) (IMP)message1_##N,
#define D1(N) (void *)direct1_##N,
static IMP message1[] = { MIOS_HOOK_SLOTS(M1) };
static void *direct1[] = { MIOS_HOOK_SLOTS(D1) };
#undef M1
#undef D1

void MiOSInstallDaemonModule(void) {
    Class daemon = NSClassFromString(@"CFPrefsDaemon");
    SEL messageSelector = NSSelectorFromString(@"handleSourceMessage:replyHandler:");
    // The binary uses a method hook here. Never infer an objc_direct ABI from
    // its selector alone: only install when the runtime publishes the method.
    if (!messageHookInstalled && daemon && class_getInstanceMethod(daemon, messageSelector)) {
        MiOSDaemonHook candidate = {0};
        if (MiOSDaemonPrepareHook(daemon, messageSelector, "v", @[@"@", @"@"], NULL, &candidate)) {
            messageHook = candidate;
            messageHookInstalled = MiOSDaemonInstallHook(&messageHook, (IMP)sourceMessage, (void *)sourceMessage);
            if (messageHookInstalled) messageOriginal = (void (*)(id, SEL, id, id))messageHook.original;
        }
    }
    MiOSDaemonCapability(@"preference-message-context", messageHookInstalled);
    NSArray *names = @[
        @"withSourceForDomain:inContainer:user:byHost:managed:managedUsesContainer:cloudStoreEntitlement:cloudConfigurationPath:performWithSourceLock:afterReleasingSourceLock:",
        @"withSourceForDomain:inContainer:user:byHost:managed:cloudStoreEntitlement:cloudConfigurationPath:performWithSourceLock:afterReleasingSourceLock:"];
    const char *encodings[] = {"v@:^{__CFString=}^{__CFString=}^{__CFString=}BBB@^{__CFString=}@?@?", "v@:^{__CFString=}^{__CFString=}^{__CFString=}BB@^{__CFString=}@?@?"};
    unsigned count = 0; Class *classes = objc_copyClassList(&count);
    for (unsigned i = 0; i < count; ++i) {
        if (classes[i] != NSClassFromString(@"CFPrefsDaemon")) continue;
        for (unsigned variant = 0; variant < names.count; ++variant) {
            SEL selector = NSSelectorFromString(names[variant]);
            NSArray *types = variant == 0 ? @[@"@CFString",@"@CFString",@"@CFString",@"Bc",@"Bc",@"Bc",@"@",@"@CFString",@"@",@"@"] :
                @[@"@CFString",@"@CFString",@"@CFString",@"Bc",@"Bc",@"@",@"@CFString",@"@",@"@"];
            MiOSDaemonHook candidate = {0};
            if (!MiOSDaemonPrepareCategoryHook(classes[i], selector, @"SourceSupport", "v", types, encodings[variant], &candidate)) continue;
            if (used[variant] >= MIOS_HOOK_SLOT_COUNT) { MiOSDaemonHookCapacityExceeded(classes[i], selector); continue; }
            unsigned index = used[variant]++;
            slots[variant][index] = candidate;
            IMP message = variant ? message1[index] : message0[index];
            void *direct = variant ? direct1[index] : direct0[index];
            if (MiOSDaemonInstallHook(&slots[variant][index], message, direct)) installed++;
        }
    }
    free(classes);
    MiOSDaemonCapability(@"preference-paths", installed > 0 && MiOSDaemonHooksHealthy());
}
