#import "MiOSDeviceCatalog.h"
@implementation MiOSDeviceCatalog
+ (NSArray<NSDictionary *> *)devices {
    static NSArray *devices;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *catalog = [NSDictionary dictionaryWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"DeviceCatalog" ofType:@"plist"]];
        devices = [catalog[@"devices"] isKindOfClass:NSArray.class] ? catalog[@"devices"] : @[];
        devices = [devices sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [b[@"identifier"] compare:a[@"identifier"] options:NSNumericSearch];
        }];
    });
    return devices;
}
+ (NSDictionary *)device:(NSString *)identifier {
    for (NSDictionary *device in self.devices) if ([device[@"identifier"] isEqual:identifier]) return device;
    return nil;
}
+ (NSArray<NSDictionary *> *)releasesForDevice:(NSString *)identifier { return [self device:identifier][@"releases"] ?: @[]; }
+ (BOOL)containsVersion:(NSString *)version build:(NSString *)build device:(NSString *)identifier {
    for (NSDictionary *release in [self releasesForDevice:identifier]) if ([release[@"version"] isEqual:version] && [release[@"build"] isEqual:build]) return YES;
    return NO;
}
@end
