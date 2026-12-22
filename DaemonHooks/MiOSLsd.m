// MiOSLsd.m
#import "MiOSDaemonContext.h"
#import "MiOSDaemonHooking.h"
static id isolatedIdentifier(id native, id error, MiOSDaemonContext *ctx) {
    if (!ctx || [ctx.containerID isEqual:@"DEFAULT"] || error || !native) return native;
    if (ctx.blocked) return nil;
    NSUUID *value = [native isKindOfClass:NSUUID.class] ? native : nil;
    if (!value) return native;
    if ([value.UUIDString isEqual:@"00000000-0000-0000-0000-000000000000"]) return native;
    // Do not guess the meaning of private numeric identifier types. Every
    // successful nonzero UUID gets the container's stable UUID. Native errors
    // and denied/zero identifiers remain unchanged.
    return [[NSUUID alloc] initWithUUIDString:ctx.settings[@"identifiers"][@"idfv"]];
}

static MiOSDaemonHook slots[2];
static unsigned installed;
static void callBasic(MiOSDaemonHook *h, id receiver, long long type, id reply) {
    if (h->direct) ((void (*)(id,long long,id))h->original)(receiver, type, reply);
    else ((void (*)(id,SEL,long long,id))h->original)(receiver, h->selector, type, reply);
}
static void callFull(MiOSDaemonHook *h, id receiver, long long type, id vendor, id bundle, id reply) {
    if (h->direct) ((void (*)(id,long long,id,id,id))h->original)(receiver, type, vendor, bundle, reply);
    else ((void (*)(id,SEL,long long,id,id,id))h->original)(receiver, h->selector, type, vendor, bundle, reply);
}
static void basic(id receiver, long long type, id reply) {
    MiOSDaemonHook *h = &slots[0];
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    MiOSDaemonRecordOperation(h->direct ? @"direct-identifier-request" : @"identifier-request", ctx);
    if (!h->original) { MiOSRejectCurrentConnection(); return; }
    if (!ctx) { callBasic(h, receiver, type, reply); return; }
    if (ctx.blocked || !MiOSDaemonObjectReplyBlock(reply)) { MiOSRejectCurrentConnection(); return; }
    void (^completion)(id,id) = reply;
    callBasic(h, receiver, type, ^(id value, id error) {
        completion(isolatedIdentifier(value, error, ctx), error);
    });
}
static void full(id receiver, long long type, id vendor, id bundle, id reply) {
    MiOSDaemonHook *h = &slots[1];
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    MiOSDaemonRecordOperation(h->direct ? @"direct-identifier-request" : @"identifier-request", ctx);
    if (!h->original) { MiOSRejectCurrentConnection(); return; }
    if (!ctx) { callFull(h, receiver, type, vendor, bundle, reply); return; }
    if (ctx.blocked || !MiOSDaemonObjectReplyBlock(reply)) { MiOSRejectCurrentConnection(); return; }
    void (^completion)(id,id) = reply;
    callFull(h, receiver, type, vendor, bundle, ^(id value, id error) {
        completion(isolatedIdentifier(value, error, ctx), error);
    });
}
static void messageBasic(id receiver, SEL command, long long type, id reply) { basic(receiver, type, reply); }
static void messageFull(id receiver, SEL command, long long type, id vendor, id bundle, id reply) { full(receiver, type, vendor, bundle, reply); }

void MiOSInstallDaemonModule(void) {
    Class cls = NSClassFromString(@"_LSDDeviceIdentifierClient");
    if (!cls) { MiOSDaemonCapability(@"identifier-replies", NO); return; }
    SEL basicSelector = NSSelectorFromString(@"getIdentifierOfType:completionHandler:");
    if (MiOSDaemonPrepareHook(cls, basicSelector, "v", @[@"qQ",@"@"], "v@:q@?", &slots[0])) {
        if (MiOSDaemonInstallHook(&slots[0], (IMP)messageBasic, (void *)basic)) installed++;
    }
    SEL fullSelector = NSSelectorFromString(@"getIdentifierOfType:vendorName:bundleIdentifier:completionHandler:");
    if (MiOSDaemonPrepareHook(cls, fullSelector, "v", @[@"qQ",@"@",@"@",@"@"], "v@:q@@@?", &slots[1])) {
        if (MiOSDaemonInstallHook(&slots[1], (IMP)messageFull, (void *)full)) installed++;
    }
    MiOSDaemonCapability(@"identifier-replies", installed > 0 && MiOSDaemonHooksHealthy());
}
