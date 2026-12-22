#import "MiOSHomeViewController.h"
#import "../Models/MiOSPreferences.h"
#import "../UI/MiOSAlerts.h"
#import "MiOSGPSViewController.h"
#import "MiOSContainerListViewController.h"
#import "MiOSAppListViewController.h"
#import "MiOSSettingsViewController.h"
#import "../Views/MiOSHeroBannerView.h"
#import "../Views/MiOSSectionCardView.h"
#import "../Views/MiOSToggleCell.h"
#import "../UI/MiOSTheme.h"

static NSString *const kMiOSCorePrefsPath = @"/var/mobile/Library/Preferences/MiOS/com.mios.core.plist";

@interface MiOSHomeViewController ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) MiOSHeroBannerView *heroBanner;
@property (nonatomic, strong) NSMutableDictionary *corePrefs;
@property (nonatomic, strong) NSError *loadError;
@property (nonatomic, copy) NSDictionary *persistedPrefs;
@end

@implementation MiOSHomeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"miOS";
    self.view.backgroundColor = [MiOSTheme primaryBackground];
    [MiOSTheme styleNavigationBar:self.navigationController.navigationBar];
    [self loadPreferences];
    [self setupUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadPreferences];
    [_heroBanner setEnabled:[_corePrefs[@"enabled"] boolValue] animated:NO];
}

- (void)loadPreferences {
    NSError *readError = nil;
    NSDictionary *defaults = @{@"enabled": @YES, @"mode": @"local"};
    _corePrefs = [MiOSPreferences readDictionaryAtPath:kMiOSCorePrefsPath defaults:defaults error:&readError] ?: [defaults mutableCopy];
    _loadError = readError;
    _persistedPrefs = [_corePrefs copy];
}

- (void)savePreferences {
    NSError *error = _loadError;
    if (!error && [MiOSPreferences writeDictionary:_corePrefs toPath:kMiOSCorePrefsPath error:&error]) {
        _persistedPrefs = [_corePrefs copy];
        return;
    }
    _corePrefs = [_persistedPrefs mutableCopy];
    [_heroBanner setEnabled:[_corePrefs[@"enabled"] boolValue] animated:YES];
    [MiOSAlerts showError:error title:@"Could Not Save Settings" on:self];
}

- (void)setupUI {
    _scrollView = [[UIScrollView alloc] init];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:_scrollView];

    _mainStack = [[UIStackView alloc] init];
    _mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.spacing = 24;
    [_scrollView addSubview:_mainStack];

    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_mainStack.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:16],
        [_mainStack.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor constant:20],
        [_mainStack.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-40],
        [_mainStack.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor constant:-20],
        [_mainStack.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-32],
    ]];

    [self buildHeroBanner];
    [self buildModulesSection];
    [self buildQuickActionsSection];
    [self buildInfoSection];
}

- (void)buildHeroBanner {
    _heroBanner = [[MiOSHeroBannerView alloc] init];
    [_heroBanner setEnabled:[_corePrefs[@"enabled"] boolValue] animated:NO];
    __weak typeof(self) weakSelf = self;
    _heroBanner.onToggle = ^(BOOL enabled) {
        weakSelf.corePrefs[@"enabled"] = @(enabled);
        [weakSelf savePreferences];
    };
    [_mainStack addArrangedSubview:_heroBanner];
}

- (void)buildModulesSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Workspace"];

    __weak typeof(self) weakSelf = self;

    MiOSNavigationCell *gpsCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Location"
             subtitle:@"Choose a container’s location"
                 icon:@"location.fill"
                color:[UIColor systemBlueColor]];
    gpsCell.tapAction = ^{
        MiOSAppListViewController *vc = [[MiOSAppListViewController alloc] initWithLocationMode:YES];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [section addCellView:gpsCell];
    [section addSeparator];

    MiOSNavigationCell *containerCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Containers"
             subtitle:@"Manage app sandboxes and data"
                 icon:@"square.stack.3d.up.fill"
                color:[UIColor systemPurpleColor]];
    containerCell.tapAction = ^{
        MiOSContainerListViewController *vc = [[MiOSContainerListViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [section addCellView:containerCell];
    [section addSeparator];

    MiOSNavigationCell *appsCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"App Manager"
             subtitle:@"Choose apps to configure"
                 icon:@"square.grid.2x2.fill"
                color:[UIColor systemOrangeColor]];
    appsCell.tapAction = ^{
        MiOSAppListViewController *vc = [[MiOSAppListViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [section addCellView:appsCell];

    [_mainStack addArrangedSubview:section];
}

- (void)buildQuickActionsSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Container profiles"];
    MiOSNavigationCell *cell = [[MiOSNavigationCell alloc] initWithTitle:@"Device, iOS & location"
        subtitle:@"Choose an app, then a container to edit its settings" icon:@"slider.horizontal.3" color:[MiOSTheme accentColor]];
    __weak typeof(self) weakSelf = self;
    cell.tapAction = ^{ [weakSelf.navigationController pushViewController:[MiOSAppListViewController new] animated:YES]; };
    [section addCellView:cell];
    [_mainStack addArrangedSubview:section];
}

- (void)buildInfoSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@""];

    __weak typeof(self) weakSelf = self;

    MiOSNavigationCell *settingsCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Settings"
             subtitle:nil
                 icon:@"gearshape.fill"
                color:[MiOSTheme secondaryText]];
    settingsCell.tapAction = ^{
        MiOSSettingsViewController *vc = [[MiOSSettingsViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [section addCellView:settingsCell];

    [_mainStack addArrangedSubview:section];
}

@end
