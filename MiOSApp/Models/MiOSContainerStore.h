#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// UI-side file management. Does not read credentials or change OS access checks.
@interface MiOSContainerStore : NSObject
- (nullable instancetype)initWithBundleID:(NSString *)bundleID
                             appDataPath:(NSString *)path
                         preferencesPath:(NSString *)preferencesPath;
- (nullable NSArray<NSDictionary *> *)containersWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSString *)activeIdentifierWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSString *)createContainerWithName:(NSString *)name error:(NSError * _Nullable * _Nullable)error;
- (BOOL)selectContainer:(NSString *)identifier error:(NSError * _Nullable * _Nullable)error;
- (BOOL)deleteContainer:(NSString *)identifier error:(NSError * _Nullable * _Nullable)error;
- (BOOL)deleteAllContainersWithError:(NSError * _Nullable * _Nullable)error;
- (NSDictionary *)identityForContainer:(NSString *)identifier error:(NSError **)error;
- (NSDictionary *)regenerateIdentityKey:(NSString *)key container:(NSString *)identifier error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
