#import "MiOSSettingsViewController.h"
#import "../Models/MiOSPreferences.h"
#import "../UI/MiOSAlerts.h"
#import "../Views/MiOSSectionCardView.h"
#import "../Views/MiOSToggleCell.h"
#import "../UI/MiOSTheme.h"

@interface MiOSSettingsViewController ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@end

@implementation MiOSSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Settings";
    self.view.backgroundColor = [MiOSTheme primaryBackground];
    [self setupUI];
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
    _mainStack.spacing = 20;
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

    [self buildAboutSection];
    [self buildDataSection];
    [self buildNetworkSection];
    [self buildInfoSection];
}

- (void)buildAboutSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"About"];

    UIView *aboutContainer = [[UIView alloc] init];
    aboutContainer.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *nameLabel = [[UILabel alloc] init];
    nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    nameLabel.text = @"miOS";
    nameLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    nameLabel.textColor = [MiOSTheme primaryText];
    [aboutContainer addSubview:nameLabel];

    UILabel *verLabel = [[UILabel alloc] init];
    verLabel.translatesAutoresizingMaskIntoConstraints = NO;
    verLabel.text = [@"Version " stringByAppendingString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"—"];
    verLabel.font = [MiOSTheme captionFont];
    verLabel.textColor = [MiOSTheme secondaryText];
    [aboutContainer addSubview:verLabel];

    UILabel *descLabel = [[UILabel alloc] init];
    descLabel.translatesAutoresizingMaskIntoConstraints = NO;
    descLabel.text = @"App containerization & GPS spoofing tweak for iOS.";
    descLabel.font = [MiOSTheme bodyFont];
    descLabel.textColor = [MiOSTheme secondaryText];
    descLabel.numberOfLines = 0;
    [aboutContainer addSubview:descLabel];

    [NSLayoutConstraint activateConstraints:@[
        [nameLabel.topAnchor constraintEqualToAnchor:aboutContainer.topAnchor constant:16],
        [nameLabel.leadingAnchor constraintEqualToAnchor:aboutContainer.leadingAnchor constant:16],
        [verLabel.leadingAnchor constraintEqualToAnchor:nameLabel.trailingAnchor constant:8],
        [verLabel.bottomAnchor constraintEqualToAnchor:nameLabel.bottomAnchor constant:-2],
        [descLabel.topAnchor constraintEqualToAnchor:nameLabel.bottomAnchor constant:8],
        [descLabel.leadingAnchor constraintEqualToAnchor:aboutContainer.leadingAnchor constant:16],
        [descLabel.trailingAnchor constraintEqualToAnchor:aboutContainer.trailingAnchor constant:-16],
        [descLabel.bottomAnchor constraintEqualToAnchor:aboutContainer.bottomAnchor constant:-16],
    ]];
    [section addCellView:aboutContainer];
    [_mainStack addArrangedSubview:section];
}

- (void)buildDataSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Data"];

    __weak typeof(self) weakSelf = self;

    MiOSNavigationCell *resetCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Reset All Settings"
             subtitle:@"Reset preferences; keep container files"
                 icon:@"trash.fill"
                color:[MiOSTheme destructive]];
    resetCell.tapAction = ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Reset All Settings"
            message:@"This resets settings and saved locations, and turns miOS off. Container files remain. Reopen configured apps afterwards."
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Erase All" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            NSError *error = nil;
            NSString *path = @"/var/mobile/Library/Preferences/MiOS";
            if (![MiOSPreferences resetDirectory:path error:&error] ||
                ![MiOSPreferences writeDictionary:@{@"enabled":@NO} toPath:[path stringByAppendingPathComponent:@"com.mios.core.plist"] error:&error]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIAlertController *failure = [UIAlertController alertControllerWithTitle:@"Reset Failed"
                        message:[MiOSPreferences describeError:error] preferredStyle:UIAlertControllerStyleAlert];
                    [failure addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                    [weakSelf presentViewController:failure animated:YES completion:nil];
                });
                return;
            }
            UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
            [h impactOccurred];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf presentViewController:alert animated:YES completion:nil];
    };
    [section addCellView:resetCell];
    [section addSeparator];

    MiOSNavigationCell *applyCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Apply Changes"
             subtitle:@"Close and reopen the configured apps"
                 icon:@"arrow.clockwise"
                color:[MiOSTheme accentColor]];
    applyCell.tapAction = ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Reopen Your Apps"
            message:@"Fully close each configured app from the app switcher and open it again. Settings and container selection are loaded at launch."
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [weakSelf presentViewController:alert animated:YES completion:nil];
    };
    [section addCellView:applyCell];

    [_mainStack addArrangedSubview:section];
}

- (void)buildNetworkSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Location search"];
    MiOSNavigationCell *cell = [[MiOSNavigationCell alloc] initWithTitle:@"Search provider"
        subtitle:@"Photon endpoint for occasional address searches" icon:@"network" color:[MiOSTheme accentColor]];
    __weak typeof(self) weakSelf = self;
    cell.tapAction = ^{
        NSString *path = @"/var/mobile/Library/Preferences/MiOS/com.mios.network.plist";
        NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:path];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Photon Search Endpoint"
            message:@"Use an HTTPS Photon /api/ URL. The public server is for occasional searches; use your own instance for frequent use."
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.text = settings[@"searchEndpoint"] ?: @"https://photon.komoot.io/api/";
            field.keyboardType = UIKeyboardTypeURL; field.autocapitalizationType = UITextAutocapitalizationTypeNone; field.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
        __weak UIAlertController *weakAlert = alert;
        [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *value = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            NSURLComponents *url = [NSURLComponents componentsWithString:value];
            NSError *error = nil;
            if (![url.scheme isEqual:@"https"] || !url.host.length || url.user.length || url.password.length)
                error = [NSError errorWithDomain:@"com.mios.network" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Enter an HTTPS endpoint without embedded credentials."}];
            else [MiOSPreferences writeDictionary:@{@"searchEndpoint":value} toPath:path error:&error];
            if (error) [MiOSAlerts showError:error title:@"Could Not Save Provider" on:weakSelf];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf presentViewController:alert animated:YES completion:nil];
    };
    [section addCellView:cell]; [_mainStack addArrangedSubview:section];
}

- (void)buildInfoSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@""];

    UIView *footerContainer = [[UIView alloc] init];
    footerContainer.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *footerLabel = [[UILabel alloc] init];
    footerLabel.translatesAutoresizingMaskIntoConstraints = NO;
    footerLabel.text = @"miOS\nApp Containers & Location";
    footerLabel.font = [MiOSTheme captionFont];
    footerLabel.textColor = [MiOSTheme tertiaryText];
    footerLabel.textAlignment = NSTextAlignmentCenter;
    footerLabel.numberOfLines = 0;
    [footerContainer addSubview:footerLabel];

    [NSLayoutConstraint activateConstraints:@[
        [footerLabel.topAnchor constraintEqualToAnchor:footerContainer.topAnchor constant:12],
        [footerLabel.centerXAnchor constraintEqualToAnchor:footerContainer.centerXAnchor],
        [footerLabel.bottomAnchor constraintEqualToAnchor:footerContainer.bottomAnchor constant:-12],
    ]];
    [section addCellView:footerContainer];
    [_mainStack addArrangedSubview:section];
}

@end
