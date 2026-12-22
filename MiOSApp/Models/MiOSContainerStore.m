#import "MiOSContainerStore.h"
#import "MiOSPreferences.h"
#import "MiOSProfileStore.h"
#import "../../Shared/MiOSContainerIdentity.h"

static NSString *const MiOSStoreErrorDomain = @"com.mios.container-store";
static NSString *const MiOSStorageDirectory = @"___MiOS_Containers";

@interface MiOSContainerStore ()
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *dataPath;
@property (nonatomic, copy) NSString *preferencesPath;
@end

@implementation MiOSContainerStore
- (instancetype)initWithBundleID:(NSString *)bundleID appDataPath:(NSString *)path preferencesPath:(NSString *)preferencesPath {
    NSCharacterSet *valid = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"];
    if (!bundleID.length || [bundleID rangeOfCharacterFromSet:valid.invertedSet].location != NSNotFound ||
        !path.isAbsolutePath || !preferencesPath.isAbsolutePath) return nil;
    if ((self = [super init])) {
        _bundleID = [bundleID copy];
        _dataPath = [[path stringByStandardizingPath] stringByResolvingSymlinksInPath];
        _preferencesPath = [preferencesPath copy];
    }
    return self;
}
- (BOOL)fail:(NSString *)message error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:MiOSStoreErrorDomain code:1
        userInfo:@{NSLocalizedDescriptionKey: message}];
    return NO;
}
- (NSString *)basePath { return [_dataPath stringByAppendingPathComponent:MiOSStorageDirectory]; }
- (BOOL)checkStorageWithError:(NSError **)error {
    BOOL directory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:_dataPath isDirectory:&directory] || !directory)
        return [self fail:@"The app data directory is no longer available." error:error];
    NSString *base = self.basePath;
    if (![[base stringByResolvingSymlinksInPath] isEqualToString:base])
        return [self fail:@"The container directory must not be a symbolic link." error:error];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:base error:nil];
    if (attrs && ![attrs[NSFileType] isEqual:NSFileTypeDirectory])
        return [self fail:@"The container storage path is not a directory." error:error];
    return YES;
}
- (NSString *)pathForIdentifier:(NSString *)identifier error:(NSError **)error {
    if (![[NSUUID alloc] initWithUUIDString:identifier]) {
        [self fail:@"Invalid container identifier." error:error];
        return nil;
    }
    if (![self checkStorageWithError:error]) return nil;
    NSString *path = [self.basePath stringByAppendingPathComponent:identifier];
    if (![[path stringByResolvingSymlinksInPath] isEqualToString:path]) {
        [self fail:@"Symbolic links cannot be used as containers." error:error];
        return nil;
    }
    return path;
}
- (NSMutableDictionary *)readPreferencesWithError:(NSError **)error {
    if (![[NSFileManager defaultManager] fileExistsAtPath:_preferencesPath]) return [NSMutableDictionary new];
    NSData *data = [NSData dataWithContentsOfFile:_preferencesPath options:0 error:error];
    if (!data) return nil;
    id value = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:error];
    if (!value) return nil;
    if (![value isKindOfClass:NSDictionary.class] ||
        (value[@"activeContainers"] && ![value[@"activeContainers"] isKindOfClass:NSDictionary.class])) {
        [self fail:@"Container preferences are damaged. The file was not overwritten." error:error];
        return nil;
    }
    return [value mutableCopy];
}
- (BOOL)writeSelection:(NSString *)identifier error:(NSError **)error {
    NSMutableDictionary *prefs = [self readPreferencesWithError:error];
    if (!prefs) return NO;
    NSMutableDictionary *active = [prefs[@"activeContainers"] mutableCopy] ?: [NSMutableDictionary new];
    active[_bundleID] = identifier;
    prefs[@"activeContainers"] = active;
    if (![MiOSPreferences writeDictionary:prefs toPath:_preferencesPath error:error]) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.mios.container-selection-changed"), NULL, NULL, true);
    return YES;
}
- (NSArray<NSDictionary *> *)containersWithError:(NSError **)error {
    if (![self checkStorageWithError:error]) return nil;
    NSMutableArray *result = [NSMutableArray arrayWithObject:@{@"id": @"DEFAULT", @"name": @"Default"}];
    if (![[NSFileManager defaultManager] fileExistsAtPath:self.basePath]) return result;
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.basePath error:error];
    if (!names) return nil;
    for (NSString *identifier in names) {
        if (![[NSUUID alloc] initWithUUIDString:identifier]) continue;
        NSString *path = [self pathForIdentifier:identifier error:NULL];
        if (!path) continue;
        BOOL directory = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory] || !directory) continue;
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@".mios_container_meta.plist"]];
        if (![metadata[@"bundleID"] isEqual:_bundleID] || ![metadata[@"name"] isKindOfClass:NSString.class]) continue;
        [result addObject:@{@"id": identifier, @"name": metadata[@"name"]}];
    }
    if (result.count > 2) {
        NSArray *sorted = [[result subarrayWithRange:NSMakeRange(1, result.count - 1)] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        }];
        [result replaceObjectsInRange:NSMakeRange(1, result.count - 1) withObjectsFromArray:sorted];
    }
    return result;
}
- (NSString *)activeIdentifierWithError:(NSError **)error {
    NSDictionary *prefs = [self readPreferencesWithError:error];
    if (!prefs) return nil;
    id identifier = prefs[@"activeContainers"][_bundleID];
    if (!identifier) {
        NSString *enrollment = [self.basePath stringByAppendingPathComponent:@".mios_enrollment.plist"];
        if ([NSFileManager.defaultManager fileExistsAtPath:enrollment]) {
            [self fail:@"The saved selection is missing. Select a container explicitly; Default was not activated." error:error];
            return nil;
        }
        return @"DEFAULT";
    }
    if (![identifier isKindOfClass:NSString.class]) {
        [self fail:@"The saved container selection is invalid." error:error];
        return nil;
    }
    NSArray *containers = [self containersWithError:error];
    if (!containers) return nil;
    for (NSDictionary *item in containers) if ([item[@"id"] isEqual:identifier]) return identifier;
    [self fail:@"The selected container is missing or damaged. Default was not activated." error:error];
    return nil;
}
- (NSString *)createContainerWithName:(NSString *)name error:(NSError **)error {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) { [self fail:@"Enter a container name." error:error]; return nil; }
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSString *path = [self pathForIdentifier:identifier error:error];
    if (!path) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *directories = @[@"Documents", @"Library/Preferences", @"Library/Caches", @"Library/Application Support", @"Library/SplashBoard", @"SystemData", @"tmp"];
    for (NSString *directory in directories) {
        if (![fm createDirectoryAtPath:[path stringByAppendingPathComponent:directory] withIntermediateDirectories:YES attributes:nil error:error]) {
            [fm removeItemAtPath:path error:nil];
            return nil;
        }
    }
    NSDictionary *meta = @{@"name":name, @"bundleID":_bundleID, @"createdAt":NSDate.date};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:meta format:NSPropertyListXMLFormat_v1_0 options:0 error:error];
    if (!data || ![data writeToFile:[path stringByAppendingPathComponent:@".mios_container_meta.plist"] options:NSDataWritingAtomic error:error]) {
        [fm removeItemAtPath:path error:nil];
        return nil;
    }
    MiOSProfileStore *profiles = [[MiOSProfileStore alloc] initWithBundleID:_bundleID preferencesDirectory:_preferencesPath.stringByDeletingLastPathComponent];
    if (![profiles resetContainer:identifier error:error]) {
        [fm removeItemAtPath:path error:nil];
        return nil;
    }
    return identifier;
}
- (NSDictionary *)identityForContainer:(NSString *)identifier error:(NSError **)error {
    NSString *path = [self pathForIdentifier:identifier error:error];
    return path ? MiOSLoadContainerIdentity([NSURL fileURLWithPath:path isDirectory:YES], error) : nil;
}
- (NSDictionary *)regenerateIdentityKey:(NSString *)key container:(NSString *)identifier error:(NSError **)error {
    NSString *path = [self pathForIdentifier:identifier error:error];
    return path ? MiOSRegenerateContainerIdentifier([NSURL fileURLWithPath:path isDirectory:YES], key, error) : nil;
}
- (BOOL)selectContainer:(NSString *)identifier error:(NSError **)error {
    NSArray *containers = [self containersWithError:error];
    if (!containers) return NO;
    for (NSDictionary *item in containers) if ([item[@"id"] isEqual:identifier]) {
        if (![identifier isEqual:@"DEFAULT"] && ![self identityForContainer:identifier error:error]) return NO;
        MiOSProfileStore *profiles = [[MiOSProfileStore alloc] initWithBundleID:_bundleID preferencesDirectory:_preferencesPath.stringByDeletingLastPathComponent];
        if (![profiles registerDataRoot:_dataPath error:error]) return NO;
        if (![NSFileManager.defaultManager createDirectoryAtPath:self.basePath withIntermediateDirectories:YES attributes:nil error:error]) return NO;
        NSString *enrollment = [self.basePath stringByAppendingPathComponent:@".mios_enrollment.plist"];
        if (![[enrollment stringByResolvingSymlinksInPath] isEqual:enrollment]) return [self fail:@"Enrollment path is a symbolic link." error:error];
        if (![MiOSPreferences writeDictionary:@{@"schema":@1, @"owner":_bundleID, @"requiresConfiguration":@YES} toPath:enrollment error:error]) return NO;
        return [self writeSelection:identifier error:error];
    }
    return [self fail:@"The selected container no longer exists." error:error];
}
- (BOOL)deleteContainer:(NSString *)identifier error:(NSError **)error {
    if ([identifier isEqual:@"DEFAULT"]) return [self fail:@"The default container cannot be deleted." error:error];
    NSString *path = [self pathForIdentifier:identifier error:error];
    if (!path) return NO;
    NSArray *containers = [self containersWithError:error];
    if (!containers) return NO;
    BOOL found = NO;
    for (NSDictionary *item in containers) if ([item[@"id"] isEqual:identifier]) { found = YES; break; }
    if (!found) return [self fail:@"The container is missing or its metadata is invalid." error:error];
    NSString *active = [self activeIdentifierWithError:error];
    if (!active) return NO;
    // Persist the safe selection before removing an active directory.
    if ([active isEqual:identifier] && ![self writeSelection:@"DEFAULT" error:error]) return NO;
    if (![[NSFileManager defaultManager] removeItemAtPath:path error:error]) return NO;
    MiOSProfileStore *profiles = [[MiOSProfileStore alloc] initWithBundleID:_bundleID preferencesDirectory:_preferencesPath.stringByDeletingLastPathComponent];
    return [profiles removeContainer:identifier error:error];
}
- (BOOL)deleteAllContainersWithError:(NSError **)error {
    NSArray *containers = [self containersWithError:error];
    if (!containers) return NO;
    for (NSDictionary *item in containers) {
        if ([item[@"id"] isEqual:@"DEFAULT"]) continue;
        if (![self deleteContainer:item[@"id"] error:error]) return NO;
    }
    return YES;
}
@end
