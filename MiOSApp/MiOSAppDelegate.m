#import "MiOSAppDelegate.h"
#import "Controllers/MiOSHomeViewController.h"
#import "Controllers/MiOSAppListViewController.h"
#import "Controllers/MiOSGPSViewController.h"
#import "Controllers/MiOSSettingsViewController.h"
#import "UI/MiOSTheme.h"
#import <libSandy.h>

@implementation MiOSAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // The target-app profile is read-only. Only this signing identifier gets the writer profile.
    int profileResult = libSandy_applyProfile("MiOS-SettingsWriter");
    if (profileResult != kLibSandySuccess)
        NSLog(@"[miOS] Settings writer profile failed: %d. File operations will report their actual errors.", profileResult);
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSArray *controllers = @[[MiOSHomeViewController new], [MiOSAppListViewController new],
                              [[MiOSAppListViewController alloc] initWithLocationMode:YES], [MiOSSettingsViewController new]];
    NSArray *titles = @[@"Overview", @"Apps", @"Location", @"Settings"];
    NSArray *symbols = @[@"square.grid.2x2", @"app.badge", @"location", @"gearshape"];
    NSArray *selected = @[@"square.grid.2x2.fill", @"app.badge.fill", @"location.fill", @"gearshape.fill"];
    NSMutableArray *tabs = [NSMutableArray new];
    for (NSUInteger i = 0; i < controllers.count; i++) {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controllers[i]];
        nav.navigationBar.prefersLargeTitles = YES;
        [MiOSTheme styleNavigationBar:nav.navigationBar];
        nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:titles[i]
            image:[UIImage systemImageNamed:symbols[i]] selectedImage:[UIImage systemImageNamed:selected[i]]];
        [tabs addObject:nav];
    }
    UITabBarController *root = [UITabBarController new];
    root.viewControllers = tabs;
    UITabBarAppearance *appearance = [UITabBarAppearance new];
    [appearance configureWithDefaultBackground];
    appearance.backgroundColor = [MiOSTheme primaryBackground];
    root.tabBar.standardAppearance = appearance;
    root.tabBar.scrollEdgeAppearance = appearance;
    root.tabBar.tintColor = [MiOSTheme accentColor];
    self.window.rootViewController = root;
    self.window.tintColor = [MiOSTheme accentColor];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
