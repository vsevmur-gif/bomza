#import <UIKit/UIKit.h>

@interface MiOSContainerDetailViewController : UIViewController
@property (nonatomic) BOOL locationMode;
- (instancetype)initWithBundleID:(NSString *)bundleID appDataPath:(NSString *)path;
@end
