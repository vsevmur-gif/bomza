#import <UIKit/UIKit.h>
@interface MiOSAppConfigViewController : UITableViewController
- (instancetype)initWithBundleID:(NSString *)bundleID appDataPath:(NSString *)path containerID:(NSString *)identifier name:(NSString *)name;
@end
