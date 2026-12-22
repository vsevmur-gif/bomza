// MiOSContainermanagerd.m
#import "MiOSDaemonContext.h"
#import "MiOSDaemonHooking.h"

static MiOSDaemonHook slots[MIOS_HOOK_SLOT_COUNT];
static unsigned used, installed;
static id scopedURL(MiOSDaemonHook *h, id receiver) {
    if (!h->original) { MiOSRejectCurrentConnection(); return nil; }
    id native = h->direct ? ((id (*)(id))h->original)(receiver) : ((id (*)(id, SEL))h->original)(receiver, h->selector);
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    MiOSDaemonRecordOperation(h->direct ? @"direct-container-path" : @"container-path", ctx);
    if (!ctx || ![native isKindOfClass:NSURL.class] || ![native isFileURL]) return native;
    NSString *path = MiOSDaemonMapPath(ctx, [native path], YES);
    if (!path) { MiOSRejectCurrentConnection(); return nil; }
    return [NSURL fileURLWithPath:path isDirectory:YES];
}
#define URL_SLOT(N) \
static id message_##N(id receiver, SEL command) { return scopedURL(&slots[N], receiver); } \
static id direct_##N(id receiver) { return scopedURL(&slots[N], receiver); }
MIOS_HOOK_SLOTS(URL_SLOT)
#undef URL_SLOT
#define M(N) (IMP)message_##N,
#define D(N) (void *)direct_##N,
static IMP messages[] = { MIOS_HOOK_SLOTS(M) };
static void *directs[] = { MIOS_HOOK_SLOTS(D) };
#undef M
#undef D

void MiOSInstallDaemonModule(void) {
    SEL selectors[] = {NSSelectorFromString(@"containerRootURL"), NSSelectorFromString(@"containerDataURL")};
    unsigned count = 0; Class *classes = objc_copyClassList(&count);
    for (unsigned i = 0; i < count; ++i) {
        if (![NSStringFromClass(classes[i]) hasPrefix:@"MCM"]) continue;
        for (unsigned s = 0; s < 2; ++s) {
            MiOSDaemonHook candidate = {0};
            if (!MiOSDaemonPrepareHook(classes[i], selectors[s], "@", @[], "@@:", &candidate)) continue;
            if (used >= MIOS_HOOK_SLOT_COUNT) { MiOSDaemonHookCapacityExceeded(classes[i], selectors[s]); continue; }
            unsigned index = used++; slots[index] = candidate;
            if (MiOSDaemonInstallHook(&slots[index], messages[index], directs[index])) installed++;
        }
    }
    free(classes);
    MiOSDaemonCapability(@"container-paths", installed > 0 && MiOSDaemonHooksHealthy());
}
