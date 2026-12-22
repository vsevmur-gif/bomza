#import "MiOSPreferences.h"

@implementation MiOSPreferences
+ (NSError *)error:(NSError *)error path:(NSString *)path {
    NSMutableDictionary *info = [error.userInfo mutableCopy] ?: [NSMutableDictionary new];
    if (!info[NSFilePathErrorKey]) info[NSFilePathErrorKey] = path;
    return [NSError errorWithDomain:error.domain ?: @"com.mios.preferences" code:error ? error.code : 1 userInfo:info];
}
+ (NSMutableDictionary *)readDictionaryAtPath:(NSString *)path defaults:(NSDictionary *)defaults error:(NSError **)error {
    NSError *failure = nil;
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&failure];
    if (!data && [failure.domain isEqual:NSCocoaErrorDomain] && failure.code == NSFileReadNoSuchFileError)
        return [defaults mutableCopy];
    id value = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:&failure] : nil;
    if (value && ![value isKindOfClass:NSDictionary.class]) {
        failure = [NSError errorWithDomain:@"com.mios.preferences" code:1 userInfo:@{NSLocalizedDescriptionKey:@"The settings file is not a dictionary. It was not overwritten."}];
        value = nil;
    }
    if (!value) {
        if (error) *error = [self error:failure path:path];
        return nil;
    }
    return [value mutableCopy];
}
+ (BOOL)writeDictionary:(NSDictionary *)value toPath:(NSString *)path error:(NSError **)error {
    NSError *failure = nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *directory = [path stringByDeletingLastPathComponent];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListXMLFormat_v1_0 options:0 error:&failure];
    BOOL success = data && [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:&failure]
        && [data writeToFile:path options:NSDataWritingAtomic error:&failure];
    if (!success && error) *error = [self error:failure path:path];
    return success;
}
+ (BOOL)resetDirectory:(NSString *)path error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *failure = nil;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:&failure];
    if (!attrs) {
        if ([failure.domain isEqual:NSCocoaErrorDomain] && failure.code == NSFileReadNoSuchFileError) return YES;
        if (error) *error = [self error:failure path:path];
        return NO;
    }
    if (![attrs[NSFileType] isEqual:NSFileTypeDirectory]) {
        if (error) *error = [NSError errorWithDomain:@"com.mios.preferences" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Settings root must be a real directory.", NSFilePathErrorKey:path}];
        return NO;
    }
    NSArray *names = [fm contentsOfDirectoryAtPath:path error:&failure];
    if (!names) { if (error) *error = [self error:failure path:path]; return NO; }
    for (NSString *name in names) {
        NSString *child = [path stringByAppendingPathComponent:name];
        if (![fm removeItemAtPath:child error:&failure]) {
            if (error) *error = [self error:failure path:child];
            return NO;
        }
    }
    // Keep the installed root so the directory owner and the sandbox grant remain valid.
    return YES;
}
+ (NSString *)describeError:(NSError *)error {
    if (!error) return @"The operation could not be completed.";
    NSMutableString *message = [NSMutableString stringWithFormat:@"%@\n\n%@ (%ld)", error.localizedDescription, error.domain, (long)error.code];
    NSString *path = error.userInfo[NSFilePathErrorKey];
    if (path.length) [message appendFormat:@"\n%@", path];
    NSError *underlying = error.userInfo[NSUnderlyingErrorKey];
    if (underlying) [message appendFormat:@"\n%@: %ld", underlying.domain, (long)underlying.code];
    return message;
}
@end
