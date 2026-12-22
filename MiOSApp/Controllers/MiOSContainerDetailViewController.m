#import "MiOSContainerDetailViewController.h"
#import "MiOSAppConfigViewController.h"
#import "MiOSGPSViewController.h"
#import "../Models/MiOSProfileStore.h"
#import "../Models/MiOSDeviceCatalog.h"
#import "../Models/MiOSPreferences.h"
#import "../UI/MiOSAlerts.h"
#import "../Views/MiOSSectionCardView.h"
#import "../Views/MiOSToggleCell.h"
#import "../UI/MiOSTheme.h"
#import "../UI/MiOSAppPresentation.h"
#import "../Models/MiOSContainerStore.h"

static NSString *const kMiOSContainerPrefsPath = @"/var/mobile/Library/Preferences/MiOS/com.mios.containerprefs.plist";

@interface MiOSContainerDetailViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *appDataPath;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSMutableArray *containers;
@property (nonatomic, copy) NSString *activeContainerID;
@property (nonatomic, strong) MiOSContainerStore *store;
@end

@implementation MiOSContainerDetailViewController

- (instancetype)initWithBundleID:(NSString *)bundleID appDataPath:(NSString *)path {
    if (self = [super init]) {
        _bundleID = [bundleID copy];
        _appDataPath = [path copy];
        _store = [[MiOSContainerStore alloc] initWithBundleID:bundleID appDataPath:path preferencesPath:kMiOSContainerPrefsPath];
        if (!_store) return nil;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [MiOSAppPresentation nameForBundleID:_bundleID];
    self.view.backgroundColor = [MiOSTheme primaryBackground];
    [self setupUI];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self loadContainers];
}

- (void)showError:(NSError *)error {
    [MiOSAlerts showError:error title:@"Could Not Complete Action" on:self];
}

- (void)loadContainers {
    NSError *error = nil;
    NSArray *containers = [_store containersWithError:&error];
    NSString *active = containers ? [_store activeIdentifierWithError:&error] : nil;
    if (!containers) {
        _containers = [NSMutableArray new];
        _activeContainerID = nil;
        [_tableView reloadData];
        [self showError:error];
        return;
    }
    _containers = [containers mutableCopy];
    _activeContainerID = active;
    [_tableView reloadData];
    if (!active && error) [self showError:error]; // Keep profiles visible so selection can be repaired.
}

- (void)setupUI {
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [UIColor clearColor];
    _tableView.separatorColor = [MiOSTheme separator];
    [_tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"Cell"];
    [self.view addSubview:_tableView];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                             target:self
                             action:@selector(addContainer)];

    [NSLayoutConstraint activateConstraints:@[
        [_tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"CONTAINER PROFILES" : @"Actions";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? _containers.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Cell" forIndexPath:indexPath];
    cell.contentConfiguration = nil;
    cell.backgroundColor = [MiOSTheme cardBackground];
    cell.textLabel.textColor = [MiOSTheme primaryText];
    cell.textLabel.font = [MiOSTheme bodyFont];

    if (indexPath.section == 0) {
        NSDictionary *container = _containers[indexPath.row];
        BOOL isActive = [container[@"id"] isEqualToString:_activeContainerID];
        MiOSProfileStore *profiles = [[MiOSProfileStore alloc] initWithBundleID:_bundleID preferencesDirectory:@"/var/mobile/Library/Preferences/MiOS"];
        NSDictionary *settings = [profiles settingsForContainer:container[@"id"] error:NULL];
        NSDictionary *device = settings[@"deviceProfile"];
        NSString *model = [MiOSDeviceCatalog device:device[@"machine"]][@"name"] ?: @"Real device";
        UIListContentConfiguration *content = [cell defaultContentConfiguration];
        content.text = container[@"name"];
        content.secondaryText = [NSString stringWithFormat:@"%@ · %@%@", isActive ? @"Active" : @"Saved", model,
            [device[@"version"] length] ? [@" · iOS " stringByAppendingString:device[@"version"]] : @""];
        content.textProperties.font = [MiOSTheme headlineFont];
        content.secondaryTextProperties.font = [MiOSTheme captionFont];
        content.secondaryTextProperties.numberOfLines = 0;
        content.secondaryTextProperties.color = [MiOSTheme secondaryText];
        content.image = [UIImage systemImageNamed:isActive ? @"checkmark.circle.fill" : @"square.stack.3d.up"];
        content.imageProperties.tintColor = isActive ? [MiOSTheme accentColor] : [MiOSTheme secondaryText];
        cell.contentConfiguration = content;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.tintColor = [MiOSTheme accentColor];
    } else {
        cell.textLabel.text = @"Delete Additional Container Folders";
        cell.textLabel.textColor = [MiOSTheme destructive];
        cell.imageView.image = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 0) {
        NSDictionary *container = _containers[indexPath.row];
        UIViewController *vc = _locationMode
            ? [[MiOSGPSViewController alloc] initWithBundleID:_bundleID containerID:container[@"id"] name:container[@"name"]]
            : [[MiOSAppConfigViewController alloc] initWithBundleID:_bundleID appDataPath:_appDataPath containerID:container[@"id"] name:container[@"name"]];
        [self.navigationController pushViewController:vc animated:YES];
    } else {
        [self confirmDeleteAll];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row == 0) return nil;

    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:@"Delete files" handler:^(UIContextualAction *action, UIView *srcView, void (^handler)(BOOL)) {
            NSError *error = nil;
            BOOL deleted = [self.store deleteContainer:self.containers[indexPath.row][@"id"] error:&error];
            handler(deleted);
            if (deleted) [self loadContainers];
            else { [self.tableView reloadData]; [self showError:error]; }
        }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

- (void)addContainer {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"New Container"
                                                                  message:@"Close the target app before changing its containers."
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Container name...";
    }];

    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = weakAlert.textFields.firstObject.text;
        if (name.length == 0) return;
        [weakSelf createContainerWithName:name];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)createContainerWithName:(NSString *)name {
    NSError *error = nil;
    NSString *identifier = [_store createContainerWithName:name error:&error];
    if (!identifier) { [self showError:error]; return; }
    [self loadContainers];
    MiOSAppConfigViewController *vc = [[MiOSAppConfigViewController alloc] initWithBundleID:_bundleID appDataPath:_appDataPath containerID:identifier name:name];
    dispatch_async(dispatch_get_main_queue(), ^{ [self.navigationController pushViewController:vc animated:YES]; });
}

- (void)confirmDeleteAll {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Delete Additional Container Folders"
        message:[NSString stringWithFormat:@"This deletes additional container folders for %@. Default, Keychain records, App Group files and extension data are retained. To clear login data, use Clear container data inside the required profile and start that profile. This cannot be undone.", _bundleID]
        preferredStyle:UIAlertControllerStyleAlert];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSError *error = nil;
        if (![weakSelf.store deleteAllContainersWithError:&error]) {
            // Some removals may already have succeeded; refresh without reporting false success.
            weakSelf.containers = [[weakSelf.store containersWithError:NULL] mutableCopy] ?: [NSMutableArray new];
            weakSelf.activeContainerID = [weakSelf.store activeIdentifierWithError:NULL];
            [weakSelf.tableView reloadData];
            [weakSelf showError:error];
            return;
        }
        [weakSelf loadContainers];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (UIImage *)circleImageWithColor:(UIColor *)color size:(CGFloat)size {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    [color setFill];
    UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, size, size)];
    [path fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@end
