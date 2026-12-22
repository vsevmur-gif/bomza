// MiOSMediaServerd.m
#import "MiOSDaemonContext.h"
#import "../Shared/MiOSDeviceProfile.h"
#include "../Shared/MiOSMetadataBuffer.h"
#import <CFNetwork/CFNetwork.h>
#import <substrate.h>
#include <sys/sysctl.h>
static void (*nativeSetHeader)(CFHTTPMessageRef, CFStringRef, CFStringRef);
static CFReadStreamRef (*nativeCreateStream)(CFAllocatorRef, CFHTTPMessageRef);
static CFTypeRef (*nativeMGCopyAnswerWithError)(CFStringRef, CFErrorRef *);
static int (*nativeSysctlbyname)(const char *, void *, size_t *, void *, size_t);
static CFPropertyListRef (*nativeCreatePropertyList)(CFAllocatorRef, CFDataRef, CFOptionFlags, CFPropertyListFormat *, CFErrorRef *);
static NSString *metadataValue(NSString *key, MiOSDaemonContext *ctx) {
    if (!ctx || ctx.blocked || ![key isKindOfClass:NSString.class]) return nil;
    MiOSDeviceProfile *profile = [MiOSDeviceProfile profileWithSettings:ctx.settings[@"deviceProfile"] error:NULL];
    if (!profile.enabled) return nil;
    if ([key isEqual:@"ProductVersion"] || [key isEqual:@"kern.osproductversion"]) return profile.version;
    if ([key isEqual:@"BuildVersion"] || [key isEqual:@"kern.osversion"]) return profile.build;
    if ([key isEqual:@"ProductType"] || [key isEqual:@"hw.machine"]) return profile.machine;
    if ([key isEqual:@"DeviceClass"]) return profile.family;
    if ([key isEqual:@"hw.model"]) return profile.hardware && profile.hardware->board ? [NSString stringWithUTF8String:profile.hardware->board] : nil;
    return nil;
}
static CFTypeRef scopedMGCopyAnswerWithError(CFStringRef key, CFErrorRef *error) {
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    if (ctx.blocked) { MiOSRejectCurrentConnection(); return NULL; }
    if (key && CFGetTypeID(key) == CFStringGetTypeID()) {
        NSString *value = metadataValue((__bridge NSString *)key, ctx);
        if (value.length) {
            MiOSDaemonRecordOperation(@"media-device-mg", ctx);
            if (error) *error = NULL;
            return CFBridgingRetain(value);
        }
    }
    return nativeMGCopyAnswerWithError(key, error);
}
static int scopedSysctlbyname(const char *name, void *out, size_t *length, void *newValue, size_t newLength) {
    int status = nativeSysctlbyname(name, out, length, newValue, newLength);
    if (status || !name || !out || !length || newValue || newLength) return status;
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    if (ctx.blocked) { MiOSRejectCurrentConnection(); return -1; }
    NSString *key = [NSString stringWithUTF8String:name];
    NSString *value = metadataValue(key, ctx);
    if (!value.length) return status;
    size_t required = strlen(value.UTF8String) + 1;
    // The native call already succeeded, but its buffer may be smaller than
    // the selected profile's value. In that case preserve the native result.
    if (*length < required) return status;
    MiOSDaemonRecordOperation(@"media-device-sysctl", ctx);
    return MiOSCopyMetadata(value.UTF8String, out, length);
}
static CFPropertyListRef scopedCreatePropertyList(CFAllocatorRef allocator, CFDataRef data, CFOptionFlags options,
                                                   CFPropertyListFormat *format, CFErrorRef *error) {
    CFPropertyListRef original = nativeCreatePropertyList(allocator, data, options, format, error);
    if (!original || CFGetTypeID(original) != CFDictionaryGetTypeID()) return original;
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    if (!ctx || ctx.blocked) return original;
    CFDictionaryRef dictionary = (CFDictionaryRef)original;
    if (!CFDictionaryContainsKey(dictionary, CFSTR("ProductVersion")) ||
        !CFDictionaryContainsKey(dictionary, CFSTR("ProductBuildVersion")) ||
        !CFDictionaryContainsKey(dictionary, CFSTR("ProductName"))) return original;
    NSString *version = metadataValue(@"ProductVersion", ctx);
    NSString *build = metadataValue(@"BuildVersion", ctx);
    if (!version.length && !build.length) return original;
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(allocator, 0, dictionary);
    if (!copy) return original;
    if (version.length) CFDictionarySetValue(copy, CFSTR("ProductVersion"), (__bridge CFStringRef)version);
    if (build.length) CFDictionarySetValue(copy, CFSTR("ProductBuildVersion"), (__bridge CFStringRef)build);
    CFRelease(original);
    MiOSDaemonRecordOperation(@"media-system-plist", ctx);
    return copy;
}
static NSString *rewrite(NSString *value, MiOSDaemonContext *ctx) {
    MiOSDaemonRecordOperation(@"media-user-agent", ctx);
    MiOSDeviceProfile *profile = [MiOSDeviceProfile profileWithSettings:ctx.settings[@"deviceProfile"] error:NULL];
    if (!profile.enabled) return value;
    NSString *out = [profile rewriteUserAgent:value];
    if (profile.build.length) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"(?<=AppleCoreMedia/)[0-9]+\\.[0-9]+\\.[0-9]+\\.[A-Za-z0-9]+" options:0 error:NULL];
        NSTextCheckingResult *match = [regex firstMatchInString:out options:0 range:NSMakeRange(0, out.length)];
        if (match) {
            NSString *token = [out substringWithRange:match.range];
            NSRange dot = [token rangeOfString:@"." options:NSBackwardsSearch];
            NSString *replacement = [[token substringToIndex:dot.location + 1] stringByAppendingString:profile.build];
            out = [out stringByReplacingCharactersInRange:match.range withString:replacement];
        }
    }
    return out;
}
static void setHeader(CFHTTPMessageRef message, CFStringRef field, CFStringRef value) {
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    if (ctx.blocked) { MiOSRejectCurrentConnection(); return; }
    if (ctx && value && field && CFGetTypeID(value) == CFStringGetTypeID() && CFGetTypeID(field) == CFStringGetTypeID() &&
        [(__bridge NSString *)field caseInsensitiveCompare:@"User-Agent"] == NSOrderedSame) {
        NSString *out = rewrite((__bridge NSString *)value, ctx);
        nativeSetHeader(message, field, (__bridge CFStringRef)out);
    } else nativeSetHeader(message, field, value);
}
static CFReadStreamRef createStream(CFAllocatorRef allocator, CFHTTPMessageRef message) {
    MiOSDaemonContext *ctx = MiOSCurrentDaemonContext();
    if (ctx.blocked) { MiOSRejectCurrentConnection(); return NULL; }
    if (!ctx || !message) return nativeCreateStream(allocator, message);
    CFHTTPMessageRef copy = CFHTTPMessageCreateCopy(allocator, message);
    if (!copy) return NULL;
    NSString *ua = CFBridgingRelease(CFHTTPMessageCopyHeaderFieldValue(copy, CFSTR("User-Agent")));
    if (ua) nativeSetHeader(copy, CFSTR("User-Agent"), (__bridge CFStringRef)rewrite(ua, ctx));
    CFReadStreamRef stream = nativeCreateStream(allocator, copy); CFRelease(copy); return stream;
}
void MiOSInstallDaemonModule(void) {
    if (!nativeSetHeader) {
        void *set = MiOSDaemonSymbol("CFHTTPMessageSetHeaderFieldValue");
        if (set) MSHookFunction(set, (void *)setHeader, (void **)&nativeSetHeader);
    }
    if (!nativeCreateStream) {
        void *create = MiOSDaemonSymbol("CFReadStreamCreateForHTTPRequest");
        if (create) MSHookFunction(create, (void *)createStream, (void **)&nativeCreateStream);
    }
    if (!nativeMGCopyAnswerWithError) {
        void *symbol = MiOSDaemonSymbol("MGCopyAnswerWithError");
        if (symbol) MSHookFunction(symbol, (void *)scopedMGCopyAnswerWithError, (void **)&nativeMGCopyAnswerWithError);
    }
    if (!nativeSysctlbyname) {
        void *symbol = MiOSDaemonSymbol("sysctlbyname");
        if (symbol) MSHookFunction(symbol, (void *)scopedSysctlbyname, (void **)&nativeSysctlbyname);
    }
    if (!nativeCreatePropertyList) {
        void *symbol = MiOSDaemonSymbol("CFPropertyListCreateWithData");
        if (symbol) MSHookFunction(symbol, (void *)scopedCreatePropertyList, (void **)&nativeCreatePropertyList);
    }
    MiOSDaemonCapability(@"media-user-agent", nativeSetHeader && nativeCreateStream);
    MiOSDaemonCapability(@"media-device-metadata", nativeMGCopyAnswerWithError && nativeSysctlbyname);
    MiOSDaemonCapability(@"media-system-plist", nativeCreatePropertyList != NULL);
}
