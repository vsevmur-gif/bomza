#import "MiOSProfileStore.h"
#import "MiOSPreferences.h"
#import "../../Shared/MiOSProfileConfiguration.h"

@interface MiOSProfileStore ()
@property (nonatomic, copy) NSString *directory;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *path;
@end
@implementation MiOSProfileStore
- (instancetype)initWithBundleID:(NSString *)bundleID preferencesDirectory:(NSString *)directory {
    NSCharacterSet *valid = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"];
    if (!bundleID.length || [bundleID rangeOfCharacterFromSet:valid.invertedSet].location != NSNotFound || !directory.isAbsolutePath) return nil;
    if ((self = [super init])) {
        _directory = [directory copy]; _bundleID = [bundleID copy];
        _path = [[directory stringByAppendingPathComponent:@"apps"] stringByAppendingPathComponent:[bundleID stringByAppendingString:@".plist"]];
    }
    return self;
}
- (NSMutableDictionary *)documentWithError:(NSError **)error {
    NSMutableDictionary *doc = [MiOSPreferences readDictionaryAtPath:_path defaults:@{} error:error];
    if (!doc || !MiOSResolveProfileSettings(doc, @"DEFAULT", error)) return nil;
    if (doc[@"schemaVersion"]) return doc;
    NSMutableDictionary *seed = [MiOSResolveProfileSettings(doc, @"DEFAULT", error) mutableCopy];
    if (!seed) return nil;
    if (doc.count) {
        // Snapshot legacy global GPS once. Subsequent edits in A never change B's template.
        NSDictionary *location = [MiOSPreferences readDictionaryAtPath:[_directory stringByAppendingPathComponent:@"com.mios.locationprefs.plist"] defaults:seed[@"location"] error:error];
        NSDictionary *saved = [MiOSPreferences readDictionaryAtPath:[_directory stringByAppendingPathComponent:@"com.mios.savedlocations.plist"] defaults:@{} error:error];
        NSDictionary *core = [MiOSPreferences readDictionaryAtPath:[_directory stringByAppendingPathComponent:@"com.mios.core.plist"] defaults:@{} error:error];
        if (!location || !saved || !core) return nil;
        if (!MiOSResolveProfileSettings(@{@"location":location, @"savedLocations":saved}, @"DEFAULT", error)) return nil;
        NSMutableDictionary *scopedLocation = [location mutableCopy];
        BOOL targetMatches = ![location[@"targetBundleID"] isKindOfClass:NSString.class] || ![location[@"targetBundleID"] length] || [location[@"targetBundleID"] isEqual:_bundleID];
        BOOL gpsEnabled = targetMatches && ([core[@"mode"] isEqual:@"global"] || [seed[@"gpsEnabled"] boolValue]) && [location[@"enabled"] boolValue];
        scopedLocation[@"enabled"] = @(gpsEnabled);
        [scopedLocation removeObjectForKey:@"targetBundleID"];
        seed[@"location"] = scopedLocation;
        seed[@"savedLocations"] = saved;
        seed[@"gpsEnabled"] = @(gpsEnabled);
    }
    return [@{@"schemaVersion":@2, @"legacyTemplate":[seed copy], @"profiles":@{@"DEFAULT":[seed copy]}} mutableCopy];
}
- (NSDictionary *)settingsForContainer:(NSString *)identifier error:(NSError **)error {
    NSDictionary *doc = [self documentWithError:error];
    return doc ? MiOSResolveProfileSettings(doc, identifier, error) : nil;
}
- (BOOL)registerDataRoot:(NSString *)path error:(NSError **)error {
    @synchronized (MiOSProfileStore.class) {
        if (!path.isAbsolutePath) return NO;
        NSMutableDictionary *doc = [self documentWithError:error]; if (!doc) return NO;
        doc[@"dataRoot"] = path.stringByStandardizingPath;
        return [MiOSPreferences writeDictionary:doc toPath:_path error:error];
    }
}
- (BOOL)saveSettings:(NSDictionary *)settings container:(NSString *)identifier error:(NSError **)error {
    @synchronized (MiOSProfileStore.class) {
        if (!MiOSValidContainerIdentifier(identifier) || ![settings isKindOfClass:NSDictionary.class]) {
            if (error) *error = [NSError errorWithDomain:@"com.mios.container-profile" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Invalid container profile."}];
            return NO;
        }
        NSMutableDictionary *doc = [self documentWithError:error];
        if (!doc) return NO;
        NSMutableDictionary *profiles = [doc[@"profiles"] mutableCopy];
        profiles[identifier] = [settings copy];
        doc[@"profiles"] = profiles;
        if (!MiOSResolveProfileSettings(doc, identifier, error)) return NO;
        return [MiOSPreferences writeDictionary:doc toPath:_path error:error];
    }
}
- (BOOL)setValue:(id)value forSetting:(NSString *)key container:(NSString *)identifier error:(NSError **)error {
    @synchronized (MiOSProfileStore.class) {
        NSMutableDictionary *settings = [[self settingsForContainer:identifier error:error] mutableCopy];
        if (!settings) return NO;
        if (value) settings[key] = value; else [settings removeObjectForKey:key];
        return [self saveSettings:settings container:identifier error:error];
    }
}
- (BOOL)resetContainer:(NSString *)identifier error:(NSError **)error {
    NSDictionary *previous = [self settingsForContainer:identifier error:error];
    if (!previous) return NO;
    NSMutableDictionary *defaults = [MiOSDefaultProfileSettings() mutableCopy];
    if (previous[@"identifiers"]) defaults[@"identifiers"] = previous[@"identifiers"];
    if (previous[@"dataResetToken"]) defaults[@"dataResetToken"] = previous[@"dataResetToken"];
    return [self saveSettings:defaults container:identifier error:error];
}
- (BOOL)activateProfileForContainer:(NSString *)identifier error:(NSError **)error {
    NSMutableDictionary *settings = [[self settingsForContainer:identifier error:error] mutableCopy];
    if (!settings) return NO;
    settings[@"enabled"] = @YES;
    settings[@"activationToken"] = NSUUID.UUID.UUIDString;
    settings[@"containerEnabled"] = @YES;
    settings[@"keychainEnabled"] = @YES;
    settings[@"appGroupsEnabled"] = @YES;
    return [self saveSettings:settings container:identifier error:error];
}
- (BOOL)requestDataResetForContainer:(NSString *)identifier error:(NSError **)error {
    @synchronized (MiOSProfileStore.class) {
        NSMutableDictionary *settings = [[self settingsForContainer:identifier error:error] mutableCopy];
        if (!settings) return NO;
        settings[@"dataResetToken"] = NSUUID.UUID.UUIDString;
        settings[@"activationToken"] = NSUUID.UUID.UUIDString;
        for (NSString *key in @[@"enabled", @"containerEnabled", @"keychainEnabled", @"appGroupsEnabled"]) settings[key] = @YES;
        if (![self saveSettings:settings container:identifier error:error]) return NO;
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFSTR("com.mios.container-selection-changed"), NULL, NULL, true);
        return YES;
    }
}
- (BOOL)regenerateIdentifier:(NSString *)key container:(NSString *)identifier error:(NSError **)error {
    if ([identifier isEqual:@"DEFAULT"] || ![@[@"idfv", @"idfa"] containsObject:key]) return NO;
    NSMutableDictionary *settings = [[self settingsForContainer:identifier error:error] mutableCopy];
    NSMutableDictionary *identity = [settings[@"identifiers"] mutableCopy];
    if (!identity) return NO;
    identity[key] = NSUUID.UUID.UUIDString;
    settings[@"identifiers"] = identity;
    return [self saveSettings:settings container:identifier error:error];
}
- (BOOL)removeContainer:(NSString *)identifier error:(NSError **)error {
    // Tombstone avoids reviving legacy settings if an old identifier is ever requested again.
    return [self resetContainer:identifier error:error];
}
@end
