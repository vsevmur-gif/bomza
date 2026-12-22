#import <UIKit/UIKit.h>

@interface MiOSAlerts : NSObject
+ (void)showError:(NSError *)error title:(NSString *)title on:(UIViewController *)controller;
@end
