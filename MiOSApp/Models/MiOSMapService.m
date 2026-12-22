#import "MiOSMapService.h"
#import "../../Shared/MiOSPlaceResults.h"
#import <CoreLocation/CoreLocation.h>
#include <math.h>

@interface MiOSMapService ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSCache *searchCache;
@property (nonatomic, strong) NSDate *lastSearch;
@end
@implementation MiOSMapService
+ (instancetype)shared { static id instance; static dispatch_once_t once; dispatch_once(&once, ^{ instance = [self new]; }); return instance; }
- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.requestCachePolicy = NSURLRequestUseProtocolCachePolicy;
        config.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:8 * 1024 * 1024 diskCapacity:64 * 1024 * 1024 diskPath:@"/var/mobile/Library/Preferences/MiOS/NetworkCache"];
        config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 20;
        config.HTTPMaximumConnectionsPerHost = 4; config.HTTPCookieStorage = nil; config.URLCredentialStorage = nil;
        config.HTTPAdditionalHeaders = @{@"User-Agent":[NSString stringWithFormat:@"miOS/%@ (com.mios.app; interactive location picker)", [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.2.0"]};
        _session = [NSURLSession sessionWithConfiguration:config];
        _searchCache = [NSCache new]; _searchCache.countLimit = 64;
    }
    return self;
}
+ (NSError *)failure:(NSString *)text code:(NSInteger)code {
    return [NSError errorWithDomain:@"com.mios.map-network" code:code userInfo:@{NSLocalizedDescriptionKey:text}];
}
+ (NSError *)httpError:(NSURLResponse *)response data:(NSData *)data {
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    if (status != 200) return [self failure:[NSString stringWithFormat:@"%@ returned HTTP %ld.", response.URL.host ?: @"Map service", (long)status] code:status];
    if (!data.length) return [self failure:@"The map service returned an empty response." code:1];
    return nil;
}
- (NSURLSessionDataTask *)tileAtZoom:(NSUInteger)zoom x:(NSUInteger)x y:(NSUInteger)y completion:(void (^)(UIImage *, NSError *))completion {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://tile.openstreetmap.org/%lu/%lu/%lu.png", (unsigned long)zoom, (unsigned long)x, (unsigned long)y]];
    NSURLSessionDataTask *task = [_session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSError *failure = error ?: [MiOSMapService httpError:response data:data];
        UIImage *image = failure ? nil : [UIImage imageWithData:data];
        if (!failure && !image) failure = [MiOSMapService failure:@"Map response is not a valid image." code:2];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(image, failure); });
    }];
    [task resume]; return task;
}
 + (NSArray<NSDictionary *> *)placesFromData:(NSData *)data error:(NSError **)error {
    return MiOSParsePlaceResults(data, error);
}
- (NSURLSessionDataTask *)search:(NSString *)query completion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    // Only explicit user submissions; no autocomplete, polling or bulk requests.
    NSDictionary *network = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/MiOS/com.mios.network.plist"];
    NSString *endpoint = [network[@"searchEndpoint"] isKindOfClass:NSString.class] ? network[@"searchEndpoint"] : @"https://photon.komoot.io/api/";
    NSURLComponents *url = [NSURLComponents componentsWithString:endpoint];
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%@", endpoint, query.lowercaseString];
    NSArray *cached = [_searchCache objectForKey:cacheKey];
    if (cached) { dispatch_async(dispatch_get_main_queue(), ^{ completion(cached, nil); }); return nil; }
    if (![url.scheme isEqual:@"https"] || !url.host.length || url.user.length || url.password.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, [MiOSMapService failure:@"Set a valid HTTPS Photon search endpoint in Settings." code:4]); }); return nil;
    }
    if (_lastSearch && -_lastSearch.timeIntervalSinceNow < 2.0) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, [MiOSMapService failure:@"Wait two seconds before searching again." code:5]); }); return nil;
    }
    _lastSearch = [NSDate date];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"q" value:query], [NSURLQueryItem queryItemWithName:@"limit" value:@"6"]];
    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [_session dataTaskWithURL:url.URL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSError *failure = error ?: [MiOSMapService httpError:response data:data];
        NSArray *places = failure ? nil : [MiOSMapService placesFromData:data error:&failure];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (places) [weakSelf.searchCache setObject:places forKey:cacheKey];
            completion(places, failure);
        });
    }];
    [task resume]; return task;
}
@end
