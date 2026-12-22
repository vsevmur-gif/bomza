#import <Foundation/Foundation.h>

@interface MiOSPreferences : NSObject
+ (NSMutableDictionary *)readDictionaryAtPath:(NSString *)path defaults:(NSDictionary *)defaults error:(NSError **)error;
+ (BOOL)writeDictionary:(NSDictionary *)value toPath:(NSString *)path error:(NSError **)error;
+ (BOOL)resetDirectory:(NSString *)path error:(NSError **)error;
+ (NSString *)describeError:(NSError *)error;
@end
