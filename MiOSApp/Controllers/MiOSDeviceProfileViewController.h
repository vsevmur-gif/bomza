#import <UIKit/UIKit.h>

@interface MiOSDeviceProfileViewController : UITableViewController
- (instancetype)initWithBundleID:(NSString *)bundle settings:(NSDictionary *)settings
    save:(BOOL (^)(NSDictionary *settings, NSError **error))save;
@end
