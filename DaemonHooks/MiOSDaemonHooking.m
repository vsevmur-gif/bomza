#import "MiOSDaemonHooking.h"
#include <dlfcn.h>
#include <string.h>
#ifndef MIOS_HOOK_TESTING
#import <substrate.h>
#import <rootless.h>
#endif

static NSMutableDictionary<NSString *, NSValue *> *attempts;
static NSMutableSet<NSValue *> *targets;
static BOOL unhealthy;
static void *(*findDirect)(NSString *, Class, SEL);
static void (*hookMessage)(Class, SEL, IMP, IMP *);
static void (*hookFunction)(void *, void *, void **);
static const char *(*classImage)(Class);
static NSString *(*symbolImage)(void *);
static void *(*findNamed)(NSString *, NSString *);
static void *undirectHandle;

static NSString *imageOf(void *symbol) {
    Dl_info info = {0};
    return symbol && dladdr(symbol, &info) && info.dli_fname ? @(info.dli_fname) : nil;
}
#ifndef MIOS_HOOK_TESTING
static void *namedInImage(NSString *path, NSString *symbol) {
    MSImageRef image = MSGetImageByName(path.fileSystemRepresentation);
    return image ? MSFindSymbol(image, symbol.UTF8String) : NULL;
}
#endif
static NSString *keyFor(Class cls, SEL selector) {
    return [NSString stringWithFormat:@"%c[%@ %@]", class_isMetaClass(cls) ? '+' : '-', NSStringFromClass(cls), NSStringFromSelector(selector)];
}
static void initialize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        attempts = [NSMutableDictionary new]; targets = [NSMutableSet new];
#ifndef MIOS_HOOK_TESTING
        hookMessage = MSHookMessageEx; hookFunction = MSHookFunction;
        classImage = class_getImageName; symbolImage = imageOf;
        findNamed = namedInImage;
#endif
    });
}
static BOOL loadUndirect(void) {
    if (findDirect) return YES;
#ifndef MIOS_HOOK_TESTING
    // Keep the handle alive. Retry after late image loading; do not cache failure.
    if (!undirectHandle) undirectHandle = dlopen(ROOT_PATH("/usr/lib/libundirect.dylib"), RTLD_NOW | RTLD_LOCAL);
    if (undirectHandle) findDirect = dlsym(undirectHandle, "libundirect_dsc_find");
#endif
    return findDirect != NULL;
}
static void detail(Class cls, SEL selector, NSString *kind, NSString *status, NSString *encoding) {
    NSMutableDictionary *value = [@{@"kind":kind, @"status":status,
        @"abiSource":[kind isEqual:@"direct"] ? @"source-contract" : @"runtime-metadata"} mutableCopy];
    if (encoding) value[@"encoding"] = encoding;
    MiOSDaemonHookDetail(keyFor(cls, selector), value);
}
static BOOL matches(Method method, const char *result, NSArray<NSString *> *arguments) {
    if (!method || method_getNumberOfArguments(method) != arguments.count + 2) return NO;
    char *type = method_copyReturnType(method);
    BOOL valid = type && type[0] && strchr(result, type[0]); free(type);
    for (unsigned i = 0; valid && i < arguments.count; ++i) {
        type = method_copyArgumentType(method, i + 2);
        if ([arguments[i] isEqual:@"@CFString"]) {
            // CFString is toll-free bridged, but its runtime encoding is a
            // specific C pointer, not '@'. Do not accept arbitrary pointers.
            valid = type && (type[0] == '@' || (strncmp(type, "^{__CFString", 12) == 0 && (type[12] == '=' || type[12] == '}')));
        } else {
            valid = type && type[0] && [arguments[i] containsString:[NSString stringWithFormat:@"%c", type[0]]];
        }
        free(type);
    }
    return valid;
}
BOOL MiOSDaemonPrepareHook(Class cls, SEL selector, const char *result,
                          NSArray<NSString *> *arguments, const char *sourceEncoding, MiOSDaemonHook *slot) {
    return MiOSDaemonPrepareCategoryHook(cls, selector, nil, result, arguments, sourceEncoding, slot);
}
BOOL MiOSDaemonPrepareCategoryHook(Class cls, SEL selector, NSString *category, const char *result,
                                  NSArray<NSString *> *arguments, const char *sourceEncoding, MiOSDaemonHook *slot) {
    initialize();
    if (!cls || !selector || !slot || slot->attempted) return NO;
    NSString *key = keyFor(cls, selector);
    if (attempts[key]) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    Class parent = class_getSuperclass(cls);
    BOOL own = method && (!parent || class_getInstanceMethod(parent, selector) != method);
    memset(slot, 0, sizeof(*slot)); slot->cls = cls; slot->selector = selector;
    if (own) {
        if (!matches(method, result, arguments)) {
            unhealthy = YES;
            detail(cls, selector, @"message", @"abi-mismatch", @(method_getTypeEncoding(method)));
            return NO;
        }
        slot->target = (void *)method_getImplementation(method);
        detail(cls, selector, @"message", @"resolved", @(method_getTypeEncoding(method)));
        return slot->target != NULL;
    }
    // No method metadata exists for objc_direct. Only the explicit source ABI
    // contract is permitted; a symbol name alone cannot validate a private ABI.
    slot->direct = YES;
    if (!sourceEncoding || !*sourceEncoding) {
        detail(cls, selector, @"direct", @"missing-abi-contract", nil); return NO;
    }
    if (!loadUndirect()) {
        detail(cls, selector, @"direct", @"libundirect-unavailable", @(sourceEncoding)); return NO;
    }
    const char *path = classImage ? classImage(cls) : NULL;
    NSString *image = path ? @(path) : nil;
    if (!image.length) { detail(cls, selector, @"direct", @"image-unavailable", @(sourceEncoding)); return NO; }
    void *symbol = findDirect(image.lastPathComponent, cls, selector);
    if (!symbol && category.length && findNamed) {
        NSString *name = [NSString stringWithFormat:@"%c[%@(%@) %@]", class_isMetaClass(cls) ? '+' : '-', NSStringFromClass(cls), category, NSStringFromSelector(selector)];
        symbol = findNamed(image, name);
    }
    if (!symbol) { detail(cls, selector, @"direct", @"symbol-unavailable", @(sourceEncoding)); return NO; }
    // libundirect can fall back to a global search. Never accept a symbol from
    // another image, even if its spelling happens to match.
    NSString *foundImage = symbolImage ? symbolImage(symbol) : nil;
    if (![foundImage.stringByStandardizingPath isEqual:image.stringByStandardizingPath]) {
        unhealthy = YES; detail(cls, selector, @"direct", @"wrong-image", @(sourceEncoding)); return NO;
    }
    slot->target = symbol;
    detail(cls, selector, @"direct", @"resolved", @(sourceEncoding));
    return YES;
}
BOOL MiOSDaemonInstallHook(MiOSDaemonHook *slot, IMP messageReplacement, void *directReplacement) {
    initialize();
    if (!slot || !slot->target || slot->attempted || !messageReplacement || !directReplacement) return NO;
    NSString *key = keyFor(slot->cls, slot->selector);
    if (attempts[key]) return NO;
    slot->attempted = YES;
    attempts[key] = [NSValue valueWithPointer:slot];
    NSValue *address = [NSValue valueWithPointer:slot->target];
    NSString *kind = slot->direct ? @"direct" : @"message";
    if ([targets containsObject:address]) {
        unhealthy = YES; detail(slot->cls, slot->selector, kind, @"duplicate-target", nil); return NO;
    }
    [targets addObject:address];
    if (slot->direct) {
        if (hookFunction) hookFunction(slot->target, directReplacement, (void **)&slot->original);
    } else {
        if (hookMessage) hookMessage(slot->cls, slot->selector, messageReplacement, &slot->original);
    }
    slot->installed = slot->original && (void *)slot->original != directReplacement && slot->original != messageReplacement;
    if (!slot->installed) unhealthy = YES;
    // Successful installation is not evidence that a request reached the hook.
    detail(slot->cls, slot->selector, kind, slot->installed ? @"installed" : @"original-unavailable", nil);
    return slot->installed;
}
BOOL MiOSDaemonHooksHealthy(void) { initialize(); return !unhealthy; }
void MiOSDaemonHookCapacityExceeded(Class cls, SEL selector) {
    unhealthy = YES; detail(cls, selector, @"unknown", @"slot-capacity-exceeded", nil);
}
#ifdef MIOS_HOOK_TESTING
void MiOSDaemonSetTestHookBackend(MiOSDaemonTestHookBackend backend) {
    initialize(); [attempts removeAllObjects]; [targets removeAllObjects]; unhealthy = NO;
    findDirect = backend.find; hookMessage = backend.message; hookFunction = backend.function;
    classImage = backend.classImage; symbolImage = backend.symbolImage;
    findNamed = backend.findNamed;
}
#endif
