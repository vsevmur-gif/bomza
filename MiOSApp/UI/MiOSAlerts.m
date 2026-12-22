#import "MiOSAlerts.h"
#import "../Models/MiOSPreferences.h"

@implementation MiOSAlerts
+ (void)showError:(NSError *)error title:(NSString *)title on:(UIViewController *)controller {
    __weak UIViewController *weakController = controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *host = weakController;
        if (!host.viewIfLoaded.window) return;
        void (^present)(void) = ^{
            if (!host.viewIfLoaded.window || host.presentedViewController) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                message:[MiOSPreferences describeError:error] preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [host presentViewController:alert animated:YES completion:nil];
        };
        UIViewController *current = host.presentedViewController;
        if ([current isKindOfClass:UIAlertController.class]) {
            if (current.isBeingDismissed && current.transitionCoordinator) {
                [current.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { present(); }];
            } else [host dismissViewControllerAnimated:YES completion:present];
        } else present();
    });
}
@end
