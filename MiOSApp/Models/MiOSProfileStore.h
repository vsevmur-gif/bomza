#import <Foundation/Foundation.h>

@interface MiOSProfileStore : NSObject
- (instancetype)initWithBundleID:(NSString *)bundleID preferencesDirectory:(NSString *)directory;
- (NSDictionary *)settingsForContainer:(NSString *)identifier error:(NSError **)error;
- (BOOL)registerDataRoot:(NSString *)path error:(NSError **)error;
- (BOOL)saveSettings:(NSDictionary *)settings container:(NSString *)identifier error:(NSError **)error;
- (BOOL)setValue:(id)value forSetting:(NSString *)key container:(NSString *)identifier error:(NSError **)error;
- (BOOL)resetContainer:(NSString *)identifier error:(NSError **)error;
- (BOOL)removeContainer:(NSString *)identifier error:(NSError **)error;
- (BOOL)activateProfileForContainer:(NSString *)identifier error:(NSError **)error;
- (BOOL)requestDataResetForContainer:(NSString *)identifier error:(NSError **)error;
- (BOOL)regenerateIdentifier:(NSString *)key container:(NSString *)identifier error:(NSError **)error;
@end
