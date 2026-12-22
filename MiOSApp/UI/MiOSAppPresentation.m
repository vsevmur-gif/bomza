#import "MiOSAppPresentation.h"
@interface NSObject (MiOSAppNaming)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSString *)localizedName;
@end
@implementation MiOSAppPresentation
+ (NSString *)nameForBundleID:(NSString *)bundleID {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    if ([proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
        id proxy = [proxyClass applicationProxyForIdentifier:bundleID];
        if ([proxy respondsToSelector:@selector(localizedName)]) {
            NSString *name = [proxy localizedName];
            if (name.length) return name;
        }
    }
    return bundleID ?: @"Unknown app";
}
@end
