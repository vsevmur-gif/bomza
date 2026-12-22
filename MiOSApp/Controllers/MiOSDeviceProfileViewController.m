#import "MiOSDeviceProfileViewController.h"
#import "MiOSChoiceViewController.h"
#import "../../Shared/MiOSDeviceProfile.h"
#import "../Models/MiOSDeviceCatalog.h"
#import "../UI/MiOSTheme.h"
#import "../UI/MiOSAlerts.h"

@interface MiOSDeviceProfileViewController ()
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, strong) NSMutableDictionary *settings;
@property (nonatomic, copy) BOOL (^saveHandler)(NSDictionary *, NSError **);
@end
@implementation MiOSDeviceProfileViewController
- (instancetype)initWithBundleID:(NSString *)bundle settings:(NSDictionary *)settings save:(BOOL (^)(NSDictionary *, NSError **))save {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _bundleID = [bundle copy]; _settings = [settings isKindOfClass:NSDictionary.class] ? [settings mutableCopy] : [NSMutableDictionary new]; _saveHandler = [save copy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"Device & iOS";
    self.tableView.backgroundColor = [MiOSTheme primaryBackground];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 68;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Save" style:UIBarButtonItemStyleDone target:self action:@selector(saveProfile)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 2 ? 4 : section == 3 ? ([_bundleID isEqual:@"com.burbn.instagram"] ? 2 : [MiOSDeviceProfile isMetaBundle:_bundleID] ? 1 : 0) : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 2 ? @"DEVICE CONFIGURATION" : section == 3 ? @"APP COMPATIBILITY" : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return @"Saved to this container. Reopen the target app after activating it.";
    if (section == 2) return @"Choose a model, then an iOS release. The build is filled automatically from that release. These reported values do not install another iOS.";
    if (section == 3 && [_bundleID isEqual:@"com.burbn.instagram"]) return @"Native Instagram UA is experimental and depends on the Instagram version. An incompatible private signature may crash the app.";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = [MiOSTheme cardBackground]; cell.tintColor = [MiOSTheme accentColor];
    cell.textLabel.font = [MiOSTheme headlineFont]; cell.detailTextLabel.font = [MiOSTheme captionFont];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.textColor = [MiOSTheme secondaryText];
    if (indexPath.section == 0) {
        cell.imageView.image = [UIImage systemImageNamed:@"iphone" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:38 weight:UIImageSymbolWeightLight]];
        cell.textLabel.text = [MiOSDeviceCatalog device:_settings[@"machine"]][@"name"] ?: (_settings[@"machine"] ?: @"Your iPhone");
        if (!cell.textLabel.text.length) cell.textLabel.text = @"Your iPhone";
        cell.detailTextLabel.text = [_settings[@"version"] length] ? [NSString stringWithFormat:@"iOS %@  ·  %@", _settings[@"version"], _settings[@"build"] ?: @"Select a release"] : @"Real device · Native iOS";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 2) {
        NSArray *titles = @[@"Device", @"iOS version", @"Build number", @"Device name"];
        cell.textLabel.text = titles[indexPath.row];
        NSArray *keys = @[@"machine", @"version", @"build", @"deviceName"];
        NSString *value = [_settings[keys[indexPath.row]] isKindOfClass:NSString.class] ? _settings[keys[indexPath.row]] : @"";
        cell.detailTextLabel.text = value.length ? value : @"Use real value";
        if (indexPath.row == 0) cell.detailTextLabel.text = [MiOSDeviceCatalog device:value][@"name"] ?: cell.detailTextLabel.text;
        cell.imageView.image = [UIImage systemImageNamed:@[@"iphone", @"square.stack.3d.up", @"link", @"textformat"] [indexPath.row]];
        cell.accessoryType = indexPath.row == 2 ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
        if (indexPath.row == 2) { cell.detailTextLabel.font = [MiOSTheme monoFont]; cell.selectionStyle = UITableViewCellSelectionStyleNone; }
    } else {
        NSString *key = indexPath.section == 1 ? @"enabled" : indexPath.row == 0 ? @"metaUserAgent" : @"instagramNativeUA";
        cell.textLabel.text = indexPath.section == 1 ? @"Device profile" : indexPath.row == 0 ? @"Meta User-Agent" : @"Instagram device compatibility";
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = [MiOSTheme accentColor];
        toggle.on = _settings[key] ? ([_settings[key] isKindOfClass:NSNumber.class] && [_settings[key] boolValue]) : indexPath.section == 3;
        toggle.tag = indexPath.section == 1 ? 0 : indexPath.row + 1; toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}
- (void)toggle:(UISwitch *)sender { _settings[sender.tag == 0 ? @"enabled" : sender.tag == 1 ? @"metaUserAgent" : @"instagramNativeUA"] = @(sender.on); }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 2 || indexPath.row == 2) return;
    __weak typeof(self) weakSelf = self;
    if (indexPath.row == 0) {
        NSMutableArray *items = [NSMutableArray arrayWithObject:@{@"id":@"", @"title":@"Real device & iOS", @"subtitle":@"Use the values from this iPhone"}];
        for (NSDictionary *device in [MiOSDeviceCatalog devices]) [items addObject:@{@"id":device[@"identifier"], @"title":device[@"name"], @"subtitle":device[@"identifier"]}];
        MiOSChoiceViewController *picker = [[MiOSChoiceViewController alloc] initWithTitle:@"Choose Device" items:items selected:_settings[@"machine"] choose:^(NSDictionary *item) {
            typeof(self) strongSelf = weakSelf; if (!strongSelf) return;
            strongSelf.settings[@"machine"] = item[@"id"];
            strongSelf.settings[@"enabled"] = @([item[@"id"] length] > 0);
            NSArray *releases = [MiOSDeviceCatalog releasesForDevice:item[@"id"]];
            NSDictionary *selected = nil;
            for (NSDictionary *release in releases) if ([release[@"version"] isEqual:strongSelf.settings[@"version"]] && [release[@"build"] isEqual:strongSelf.settings[@"build"]]) { selected = release; break; }
            selected = selected ?: releases.firstObject;
            strongSelf.settings[@"version"] = selected[@"version"] ?: @"";
            strongSelf.settings[@"build"] = selected[@"build"] ?: @"";
            [strongSelf.tableView reloadData];
        }];
        [self.navigationController pushViewController:picker animated:YES];
    } else if (indexPath.row == 1) {
        NSArray *releases = [MiOSDeviceCatalog releasesForDevice:_settings[@"machine"]];
        if (!releases.count) {
            [MiOSAlerts showError:[NSError errorWithDomain:@"com.mios.catalog" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Choose a device from the list first."}] title:@"Choose Device" on:self]; return;
        }
        NSMutableArray *items = [NSMutableArray new];
        for (NSDictionary *release in releases) [items addObject:@{@"id":release[@"build"], @"title":[@"iOS " stringByAppendingString:release[@"version"]], @"subtitle":[@"Build " stringByAppendingString:release[@"build"]], @"release":release}];
        MiOSChoiceViewController *picker = [[MiOSChoiceViewController alloc] initWithTitle:@"Choose iOS" items:items selected:_settings[@"build"] choose:^(NSDictionary *item) {
            weakSelf.settings[@"enabled"] = @YES;
            weakSelf.settings[@"version"] = item[@"release"][@"version"];
            weakSelf.settings[@"build"] = item[@"release"][@"build"];
            [weakSelf.tableView reloadData];
        }];
        [self.navigationController pushViewController:picker animated:YES];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Device Name" message:@"Leave empty to use the real name." preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = self.settings[@"deviceName"]; field.placeholder = @"iPhone"; }];
        __weak UIAlertController *weakAlert = alert;
        [alert addAction:[UIAlertAction actionWithTitle:@"Apply" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            weakSelf.settings[@"deviceName"] = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
            [weakSelf.tableView reloadData];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
- (void)saveProfile {
    NSError *error = nil;
    BOOL valid = [MiOSDeviceProfile profileWithSettings:_settings error:&error] != nil;
    if (valid && [_settings[@"enabled"] boolValue] && ([_settings[@"machine"] length] || [_settings[@"version"] length] || [_settings[@"build"] length])) {
        valid = [MiOSDeviceCatalog containsVersion:_settings[@"version"] build:_settings[@"build"] device:_settings[@"machine"]];
        if (!valid) error = [NSError errorWithDomain:@"com.mios.catalog" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Choose a device and matching iOS release from the lists. Existing custom values have not been overwritten."}];
    }
    if (valid && _saveHandler && _saveHandler([_settings copy], &error)) { [self.navigationController popViewControllerAnimated:YES]; return; }
    [MiOSAlerts showError:error title:@"Could Not Save Profile" on:self];
}
@end
