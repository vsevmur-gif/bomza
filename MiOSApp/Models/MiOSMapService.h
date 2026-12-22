#import <UIKit/UIKit.h>
@interface MiOSMapService : NSObject
+ (instancetype)shared;
- (NSURLSessionDataTask *)tileAtZoom:(NSUInteger)zoom x:(NSUInteger)x y:(NSUInteger)y completion:(void (^)(UIImage *, NSError *))completion;
- (NSURLSessionDataTask *)search:(NSString *)query completion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion;
+ (NSArray<NSDictionary *> *)placesFromData:(NSData *)data error:(NSError **)error;
@end
