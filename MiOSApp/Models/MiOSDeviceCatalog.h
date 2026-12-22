#import <Foundation/Foundation.h>
@interface MiOSDeviceCatalog : NSObject
+ (NSArray<NSDictionary *> *)devices;
+ (NSDictionary *)device:(NSString *)identifier;
+ (NSArray<NSDictionary *> *)releasesForDevice:(NSString *)identifier;
+ (BOOL)containsVersion:(NSString *)version build:(NSString *)build device:(NSString *)identifier;
@end
