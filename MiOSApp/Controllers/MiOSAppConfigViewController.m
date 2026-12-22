#import "MiOSAppConfigViewController.h"
#import "MiOSDeviceProfileViewController.h"
#import "MiOSGPSViewController.h"
#import "../Models/MiOSContainerStore.h"
#import "../Models/MiOSProfileStore.h"
#import "../Models/MiOSDeviceCatalog.h"
#import "../../Shared/MiOSProfileConfiguration.h"
#import "../../Shared/MiOSRuntimeStatus.h"
#import "../../Shared/MiOSDiagnostics.h"
#import "../../Shared/MiOSDaemonReadiness.h"
#include <unistd.h>
#import "../Models/MiOSPreferences.h"
#import "../UI/MiOSTheme.h"
#import "../UI/MiOSAlerts.h"
#import "../UI/MiOSAppPresentation.h"

@interface MiOSAppConfigViewController ()
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *containerID;
@property (nonatomic, copy) NSString *containerName;
@property (nonatomic, strong) MiOSContainerStore *containers;
@property (nonatomic, strong) MiOSProfileStore *profiles;
@property (nonatomic, copy) NSDictionary *settings;
@property (nonatomic, strong) NSError *loadError;
@property (nonatomic) BOOL active;
@property (nonatomic, copy) NSDictionary *identity;
@property (nonatomic, copy) NSString *runtimePath;
@property (nonatomic, copy) NSString *bootstrapPath;
@property (nonatomic, copy) NSString *startupSummary;
@end
@implementation MiOSAppConfigViewController
- (instancetype)initWithBundleID:(NSString *)bundleID appDataPath:(NSString *)path containerID:(NSString *)identifier name:(NSString *)name {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _bundleID = [bundleID copy]; _containerID = [identifier copy]; _containerName = [name copy];
        _runtimePath = MiOSRuntimeStatusPath(path);
        _bootstrapPath = MiOSBootstrapStatusPath(path);
        NSString *base = @"/var/mobile/Library/Preferences/MiOS";
        _containers = [[MiOSContainerStore alloc] initWithBundleID:bundleID appDataPath:path preferencesPath:[base stringByAppendingPathComponent:@"com.mios.containerprefs.plist"]];
        _profiles = [[MiOSProfileStore alloc] initWithBundleID:bundleID preferencesDirectory:base];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = _containerName;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Copy diagnostics" style:UIBarButtonItemStylePlain target:self action:@selector(copyDiagnostics)];
    self.tableView.backgroundColor = [MiOSTheme primaryBackground];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 70;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadProfile) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadProfile]; }
- (void)copyDiagnostics {
    NSMutableDictionary *reports = [NSMutableDictionary new];
    for (NSString *name in MiOSRequiredDaemonCapabilities()) {
        NSString *path = [@"/var/mobile/Library/Preferences/MiOS/daemon-status" stringByAppendingPathComponent:MiOSDaemonReportFilename(name, getuid())];
        reports[name] = [NSDictionary dictionaryWithContentsOfFile:path] ?: @{};
    }
    NSMutableDictionary *payload = [MiOSDiagnosticSummary(_bundleID, _settings,
        [NSDictionary dictionaryWithContentsOfFile:_bootstrapPath], [NSDictionary dictionaryWithContentsOfFile:_runtimePath], reports) mutableCopy];
    NSDictionary *core = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/MiOS/com.mios.core.plist"];
    payload[@"globalEnabled"] = @(!core[@"enabled"] || [core[@"enabled"] boolValue]);
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:NSJSONWritingPrettyPrinted error:NULL];
    if (data) {
        UIPasteboard.generalPasteboard.string = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        self.navigationItem.rightBarButtonItem.title = @"Copied";
    }
}
- (void)reloadProfile {
    NSError *error = nil;
    _settings = [_profiles settingsForContainer:_containerID error:&error] ?: MiOSDefaultProfileSettings();
    _loadError = error;
    _identity = _settings[@"identifiers"];
    if (!_loadError && ![_containerID isEqual:@"DEFAULT"] && !_identity) {
        _identity = [_containers identityForContainer:_containerID error:&error];
        if (_identity && [_profiles setValue:_identity forSetting:@"identifiers" container:_containerID error:&error])
            _settings = [_profiles settingsForContainer:_containerID error:&error];
        if (error) _loadError = error;
    }
    NSString *active = [_containers activeIdentifierWithError:&error];
    _active = [active isEqual:_containerID];
    NSDictionary *status = [NSDictionary dictionaryWithContentsOfFile:_runtimePath];
    NSDictionary *bootstrap = [NSDictionary dictionaryWithContentsOfFile:_bootstrapPath];
    NSDictionary *core = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/MiOS/com.mios.core.plist"];
    if (core[@"enabled"] && ![core[@"enabled"] boolValue]) _startupSummary = @"Global miOS switch is off. Enable it in Settings.";
    else if (![_settings[@"enabled"] boolValue]) _startupSummary = @"This profile is disabled.";
    else if (!_active) _startupSummary = @"Select this container before starting the app.";
    else if (!MiOSRuntimeStatusMatches(status, _bundleID, _containerID, _settings) ||
        ([bootstrap[@"recordedAt"] isKindOfClass:NSDate.class] && [status[@"recordedAt"] isKindOfClass:NSDate.class] &&
         [bootstrap[@"recordedAt"] compare:status[@"recordedAt"]] == NSOrderedDescending &&
         ![bootstrap[@"stage"] isEqual:@"Configured hooks initialized"])) {
        if ([bootstrap[@"bundleID"] isEqual:_bundleID] && [bootstrap[@"recordedAt"] isKindOfClass:NSDate.class]) {
            NSString *when = [NSDateFormatter localizedStringFromDate:bootstrap[@"recordedAt"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
            _startupSummary = [NSString stringWithFormat:@"No verified startup for this selection.\nLast injection: %@ · miOS %@\n%@", when, bootstrap[@"version"] ?: @"unknown", bootstrap[@"stage"] ?: @"Unknown stage"];
        } else _startupSummary = @"No MiOSTweak injection report. Check the installed package and the app's tweak-loader settings. Container selection alone does not confirm isolation.";
    }
    else {
        NSString *state = [status[@"state"] isEqual:@"ready"] ? @"Configured app hooks initialized" :
            [status[@"state"] isEqual:@"failed"] ? @"Startup stopped" : @"Startup did not finish";
        NSString *date = [NSDateFormatter localizedStringFromDate:status[@"recordedAt"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
        _startupSummary = [NSString stringWithFormat:@"%@ · %@\n%@\nAuthorized App Groups: %@", state, date,
            [status[@"stage"] isKindOfClass:NSString.class] ? status[@"stage"] : @"Unknown stage", status[@"authorizedGroupCount"] ?: @0];
        NSDictionary *device = status[@"deviceHooks"];
        if ([device isKindOfClass:NSDictionary.class]) _startupSummary = [_startupSummary stringByAppendingFormat:@"\nDevice profile: %@ · %@ · iOS %@", [device[@"enabled"] boolValue] ? ([device[@"checksPassed"] boolValue] ? @"API checks passed" : @"CHECKS FAILED") : @"OFF", device[@"sysctlMachine"] ?: @"native", device[@"systemVersion"] ?: @"native"];
        NSDictionary *native = status[@"nativeInstagramHooks"];
        if ([native[@"requested"] boolValue]) _startupSummary = [_startupSummary stringByAppendingFormat:@"\nInstagram native hooks: product %@, version %@, UA %@ (installation only)", native[@"productGetter"], native[@"versionGetter"], native[@"nativeUA"]];
    }
    if (error) [MiOSAlerts showError:error title:@"Could Not Load Container" on:self];
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 7; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 1 || section == 2 || section == 4 || section == 5 ? 2 : section == 3 ? 3 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 2 ? @"IDENTITY & LOCATION" : section == 3 ? @"ISOLATION" : section == 4 ? @"CONTAINER IDENTIFIERS" : section == 6 ? @"LAST APP STARTUP" : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 4) return @"Tap an identifier to regenerate it. Restart the target app afterwards. IDFA stays zero when iOS denies tracking access. Default uses native identifiers.";
    return section == 1 ? @"Every setting on this screen belongs to this container. Fully close the target app before switching, then reopen it." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = [MiOSTheme cardBackground]; cell.tintColor = [MiOSTheme accentColor];
    cell.textLabel.font = [MiOSTheme headlineFont]; cell.detailTextLabel.font = [MiOSTheme captionFont];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.textColor = [MiOSTheme secondaryText];
    NSString *key = nil;
    if (indexPath.section == 0) {
        cell.imageView.image = [UIImage systemImageNamed:@"square.stack.3d.up.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightLight]];
        cell.textLabel.text = _containerName;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@\n%@", [MiOSAppPresentation nameForBundleID:_bundleID], _active ? @"SELECTED CONTAINER" : @"SAVED CONTAINER"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        cell.textLabel.text = _active && [_settings[@"enabled"] boolValue] ? @"Reactivate this container" : @"Activate this container";
        cell.imageView.image = [UIImage systemImageNamed:_active ? @"checkmark.circle.fill" : @"play.circle.fill"];
        cell.textLabel.textColor = [MiOSTheme accentColor];
    } else if (indexPath.section == 1) {
        key = @"enabled"; cell.textLabel.text = @"Enable miOS"; cell.detailTextLabel.text = @"Apply this container’s settings";
        cell.imageView.image = [UIImage systemImageNamed:@"power"];
    } else if (indexPath.section == 2) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (indexPath.row == 0) {
            NSDictionary *device = _settings[@"deviceProfile"];
            cell.textLabel.text = @"Device & iOS";
            NSString *model = [MiOSDeviceCatalog device:device[@"machine"]][@"name"] ?: @"Real device";
            cell.detailTextLabel.text = [device[@"enabled"] boolValue] ? [NSString stringWithFormat:@"%@ · iOS %@", model, [device[@"version"] length] ? device[@"version"] : @"native"] : @"Real device & iOS";
            cell.imageView.image = [UIImage systemImageNamed:@"iphone"];
        } else {
            cell.textLabel.text = @"Location";
            NSDictionary *location = _settings[@"location"];
            cell.detailTextLabel.text = [_settings[@"gpsEnabled"] boolValue] && [location[@"enabled"] boolValue] ? [NSString stringWithFormat:@"%.5f, %.5f", [location[@"latitude"] doubleValue], [location[@"longitude"] doubleValue]] : @"Real location";
            cell.imageView.image = [UIImage systemImageNamed:@"location.fill"];
        }
    } else if (indexPath.section == 3) {
        key = @[@"containerEnabled", @"keychainEnabled", @"appGroupsEnabled"][indexPath.row];
        cell.textLabel.text = @[@"File container", @"Keychain passwords", @"App Group files"][indexPath.row];
        cell.detailTextLabel.text = @[@"Use this container for app data", @"Separate login items when file containers are on", @"Separate shared files when file containers are on"][indexPath.row];
        cell.imageView.image = [UIImage systemImageNamed:@[@"folder.fill", @"key.fill", @"person.2.fill"][indexPath.row]];
    } else if (indexPath.section == 4) {
        NSString *identifierKey = indexPath.row == 0 ? @"idfv" : @"idfa";
        cell.textLabel.text = indexPath.row == 0 ? @"IDFV · Regenerate" : @"IDFA · Regenerate";
        cell.detailTextLabel.text = _identity[identifierKey] ?: @"Native identifier";
        cell.detailTextLabel.font = [MiOSTheme monoFont];
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.triangle.2.circlepath"];
    } else if (indexPath.section == 5 && indexPath.row == 0) {
        cell.textLabel.text = @"Clear container data"; cell.textLabel.textColor = [MiOSTheme destructive];
        NSDictionary *status = [NSDictionary dictionaryWithContentsOfFile:_runtimePath];
        BOOL completed = _settings[@"dataResetToken"] && MiOSRuntimeStatusMatches(status, _bundleID, _containerID, _settings) &&
            [status[@"state"] isEqual:@"ready"] && [status[@"dataResetCompleted"] isEqual:_settings[@"dataResetToken"]];
        cell.detailTextLabel.text = completed ? @"Main app cleanup completed at the last matching startup" :
            _settings[@"dataResetToken"] ? @"Clear pending. Start this container with global miOS enabled." :
            [_containerID isEqual:@"DEFAULT"] ? @"Clear original app data and accessible local login records; keep other miOS containers" :
            @"Remove local accounts, files, caches and scoped preferences; keep Device & iOS and Location";
        cell.imageView.image = [UIImage systemImageNamed:@"trash"];
    } else if (indexPath.section == 6) {
        cell.textLabel.text = @"Startup status";
        cell.detailTextLabel.text = _startupSummary;
        cell.imageView.image = [UIImage systemImageNamed:@"info.circle"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"Reset this profile"; cell.textLabel.textColor = [MiOSTheme destructive];
        cell.detailTextLabel.text = @"Reset settings; keep this container’s files";
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.counterclockwise"];
    }
    if (key) {
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = [MiOSTheme accentColor]; toggle.on = [_settings[key] boolValue];
        toggle.accessibilityIdentifier = key; toggle.accessibilityLabel = cell.textLabel.text; toggle.enabled = !_loadError && indexPath.section != 3;
        if (indexPath.section == 3) cell.detailTextLabel.text = @"Required for isolation · activate to enable all modules";
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}
- (void)toggle:(UISwitch *)sender {
    NSError *error = nil;
    if (![_profiles setValue:@(sender.on) forSetting:sender.accessibilityIdentifier container:_containerID error:&error]) [MiOSAlerts showError:error title:@"Could Not Save" on:self];
    [self reloadProfile];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_loadError) { [MiOSAlerts showError:_loadError title:@"Could Not Load Profile" on:self]; return; }
    if (indexPath.section == 1 && indexPath.row == 0) {
        NSError *error = nil;
        if (![_profiles activateProfileForContainer:_containerID error:&error] ||
            ![_containers selectContainer:_containerID error:&error]) [MiOSAlerts showError:error title:@"Could Not Activate" on:self];
        [self reloadProfile];
        if (!error) {
            UIAlertController *notice = [UIAlertController alertControllerWithTitle:@"Container Selected" message:@"Fully close the target app in the app switcher, then open it again. A running process keeps its previous container until it exits." preferredStyle:UIAlertControllerStyleAlert];
            [notice addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:notice animated:YES completion:nil];
        }
    } else if (indexPath.section == 2 && indexPath.row == 0) {
        __weak typeof(self) weakSelf = self;
        MiOSDeviceProfileViewController *vc = [[MiOSDeviceProfileViewController alloc] initWithBundleID:_bundleID settings:_settings[@"deviceProfile"] save:^BOOL(NSDictionary *settings, NSError **error) {
            typeof(self) strongSelf = weakSelf;
            return strongSelf && [strongSelf.profiles setValue:settings forSetting:@"deviceProfile" container:strongSelf.containerID error:error];
        }];
        [self.navigationController pushViewController:vc animated:YES];
    } else if (indexPath.section == 2) {
        MiOSGPSViewController *vc = [[MiOSGPSViewController alloc] initWithBundleID:_bundleID containerID:_containerID name:_containerName];
        [self.navigationController pushViewController:vc animated:YES];
    } else if (indexPath.section == 4) {
        if (!_identity || [_containerID isEqual:@"DEFAULT"]) return;
        NSString *key = indexPath.row == 0 ? @"idfv" : @"idfa";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:[@"Regenerate " stringByAppendingString:key.uppercaseString] message:@"Only this identifier in this container will change. Files, accounts and other settings are kept. Fully close and reopen the target app to apply it." preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"Regenerate" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSError *error = nil;
            if (![weakSelf.profiles regenerateIdentifier:key container:weakSelf.containerID error:&error]) [MiOSAlerts showError:error title:@"Could Not Regenerate" on:weakSelf];
            [weakSelf reloadProfile];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.section == 5 && indexPath.row == 0) {
        NSString *message = [_containerID isEqual:@"DEFAULT"] ?
            @"Fully close the target app first. On the next Default launch with global miOS enabled, original files, cookies, accessible local password records and authorized App Group data will be cleared. Extension-private data is cleared when each extension next launches. Shared data may also sign you out of related apps. Other miOS containers, iCloud-synced passwords and Device, iOS and GPS settings are kept. This cannot be undone." :
            @"Fully close the target app first. Files, caches, password records and scoped preferences for this container will be removed on its next launch with global miOS enabled. App Group data is cleared when its access is authorized. Device, iOS and GPS settings stay unchanged. This cannot be undone.";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Clear Container Data?" message:message preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"Clear Data" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            NSError *error = nil;
            NSString *active = [weakSelf.containers activeIdentifierWithError:&error];
            BOOL saved = active && [weakSelf.profiles requestDataResetForContainer:weakSelf.containerID error:&error];
            // First-time Default uses native data already. Register it explicitly
            // when scheduling its first managed reset; do not select an inactive B.
            if (saved && [active isEqual:weakSelf.containerID]) saved = [weakSelf.containers selectContainer:active error:&error];
            if (!saved) [MiOSAlerts showError:error title:@"Could Not Schedule Clear" on:weakSelf];
            [weakSelf reloadProfile];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.section == 5) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Reset This Profile?" message:@"Device, location and module settings for this container will be reset." preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            NSError *error = nil;
            if (![weakSelf.profiles resetContainer:weakSelf.containerID error:&error]) [MiOSAlerts showError:error title:@"Could Not Reset" on:weakSelf];
            [weakSelf reloadProfile];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
