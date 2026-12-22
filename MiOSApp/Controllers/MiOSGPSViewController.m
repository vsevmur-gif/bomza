#import "MiOSGPSViewController.h"
#import "../Models/MiOSPreferences.h"
#import "../Models/MiOSMapService.h"
#import "../Models/MiOSProfileStore.h"
#import "../Views/MiOSRasterMapView.h"
#import "MiOSChoiceViewController.h"
#import "../UI/MiOSAppPresentation.h"
#import "../UI/MiOSAlerts.h"
#import "../Views/MiOSSectionCardView.h"
#import "../Views/MiOSToggleCell.h"
#import "../UI/MiOSTheme.h"

#import <CoreLocation/CoreLocation.h>

@interface MiOSGPSViewController () <MiOSToggleCellDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) MiOSRasterMapView *mapView;
@property (nonatomic, strong) UILabel *coordLabel;
@property (nonatomic, strong) NSMutableDictionary *locationPrefs;
@property (nonatomic, strong) NSMutableDictionary *savedLocations;
@property (nonatomic, strong) UIStackView *savedStack;
@property (nonatomic, strong) MiOSToggleCell *enableCell;
@property (nonatomic, strong) NSError *locationLoadError;
@property (nonatomic, strong) NSError *savedLoadError;
@property (nonatomic, copy) NSDictionary *persistedLocation;
@property (nonatomic, copy) NSDictionary *persistedSaved;
@property (nonatomic, strong) UILabel *mapStatus;
@property (nonatomic, strong) UIActivityIndicatorView *mapSpinner;
@property (nonatomic) NSUInteger searchGeneration;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *containerID;
@property (nonatomic, copy) NSString *containerName;
@property (nonatomic, strong) MiOSProfileStore *profiles;
@property (nonatomic, strong) NSURLSessionDataTask *searchTask;
@property (nonatomic, strong) UILabel *searchStatus;
@end

@implementation MiOSGPSViewController
- (instancetype)initWithBundleID:(NSString *)bundleID containerID:(NSString *)identifier name:(NSString *)name {
    if ((self = [super init])) {
        _bundleID = [bundleID copy]; _containerID = [identifier copy]; _containerName = [name copy];
        _profiles = [[MiOSProfileStore alloc] initWithBundleID:bundleID preferencesDirectory:@"/var/mobile/Library/Preferences/MiOS"];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Location";
    self.navigationItem.prompt = [NSString stringWithFormat:@"%@ · %@", [MiOSAppPresentation nameForBundleID:_bundleID], _containerName];
    self.view.backgroundColor = [MiOSTheme primaryBackground];
    [self loadPreferences];
    [self setupUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadPreferences];
    _enableCell.isOn = [_locationPrefs[@"enabled"] boolValue];
    [self rebuildSavedList];
    [self updateMapPin];
    [self updateCoordLabel];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    ++_searchGeneration;
    [_searchTask cancel];
}
- (void)dealloc { [_searchTask cancel]; }

- (BOOL)isValidLocation:(id)value {
    if (![value isKindOfClass:NSDictionary.class] || ![value[@"latitude"] isKindOfClass:NSNumber.class] || ![value[@"longitude"] isKindOfClass:NSNumber.class]) return NO;
    return CLLocationCoordinate2DIsValid(CLLocationCoordinate2DMake([value[@"latitude"] doubleValue], [value[@"longitude"] doubleValue]));
}

- (void)loadPreferences {
    NSError *error = nil;
    NSDictionary *settings = [_profiles settingsForContainer:_containerID error:&error];
    _locationLoadError = error; _savedLoadError = error;
    _locationPrefs = [settings[@"location"] mutableCopy];
    if (_locationPrefs && ![self isValidLocation:_locationPrefs]) {
        _locationLoadError = [NSError errorWithDomain:@"com.mios.location" code:1 userInfo:@{NSLocalizedDescriptionKey:@"The saved coordinates are invalid. Reset this container’s profile to replace them."}];
        _locationPrefs = nil;
    }
    if (!_locationPrefs) _locationPrefs = [@{@"enabled":@NO, @"latitude":@40.7128, @"longitude":@(-74.0060), @"altitude":@0, @"accuracy":@5} mutableCopy];
    if (![settings[@"gpsEnabled"] boolValue]) _locationPrefs[@"enabled"] = @NO;
    _persistedLocation = [_locationPrefs copy];
    _savedLocations = [settings[@"savedLocations"] mutableCopy] ?: [NSMutableDictionary new];
    for (id name in [_savedLocations.allKeys copy]) if (![name isKindOfClass:NSString.class] || ![self isValidLocation:_savedLocations[name]]) {
        _savedLoadError = [NSError errorWithDomain:@"com.mios.location" code:2 userInfo:@{NSLocalizedDescriptionKey:@"A saved location is invalid. The profile was not overwritten."}];
        [_savedLocations removeObjectForKey:name];
    }
    _persistedSaved = [_savedLocations copy];
}
- (BOOL)savePreferences {
    NSError *error = _locationLoadError;
    NSMutableDictionary *settings = error ? nil : [[_profiles settingsForContainer:_containerID error:&error] mutableCopy];
    if (settings) { settings[@"location"] = [_locationPrefs copy]; settings[@"gpsEnabled"] = _locationPrefs[@"enabled"] ?: @NO; }
    if (!error && settings && [_profiles saveSettings:settings container:_containerID error:&error]) {
        _persistedLocation = [_locationPrefs copy]; return YES;
    }
    _locationPrefs = [_persistedLocation mutableCopy];
    _enableCell.isOn = [_locationPrefs[@"enabled"] boolValue];
    [self updateMapPin]; [self updateCoordLabel];
    [MiOSAlerts showError:error title:@"Location Was Not Saved" on:self]; return NO;
}
- (void)saveSavedLocations {
    NSError *error = _savedLoadError;
    if (!error && [_profiles setValue:[_savedLocations copy] forSetting:@"savedLocations" container:_containerID error:&error]) {
        _persistedSaved = [_savedLocations copy]; return;
    }
    _savedLocations = [_persistedSaved mutableCopy];
    [MiOSAlerts showError:error title:@"Location Was Not Saved" on:self];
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

    [self buildToggleSection];
    [self buildMapSection];
    [self buildCoordinateSection];
    [self buildSavedLocationsSection];
    [self buildActionsSection];
}

- (void)buildToggleSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@""];

    MiOSToggleCell *enableCell = [[MiOSToggleCell alloc]
        initWithTitle:@"Enable GPS Spoof"
             subtitle:@"Save this location for this container"
                 icon:@"location.fill"
                color:[UIColor systemBlueColor]
                  key:@"enabled"];
    _enableCell = enableCell;
    enableCell.isOn = [_locationPrefs[@"enabled"] boolValue];
    enableCell.delegate = self;
    [section addCellView:enableCell];

    [_mainStack addArrangedSubview:section];
}

- (void)buildMapSection {
    UIStackView *section = [UIStackView new]; section.axis = UILayoutConstraintAxisVertical; section.spacing = 10;
    UISearchBar *search = [UISearchBar new]; search.placeholder = @"Search a city or address";
    search.searchBarStyle = UISearchBarStyleMinimal; search.delegate = self;
    [section addArrangedSubview:search];
    _searchStatus = [UILabel new]; _searchStatus.font = [MiOSTheme captionFont]; _searchStatus.textColor = [MiOSTheme secondaryText]; _searchStatus.numberOfLines = 0;
    _searchStatus.text = @"Enter an address and tap Search · Photon / OpenStreetMap";
    [section addArrangedSubview:_searchStatus];
    _mapView = [MiOSRasterMapView new]; _mapView.layer.cornerRadius = [MiOSTheme cardCornerRadius];
    _mapView.translatesAutoresizingMaskIntoConstraints = NO;
    [_mapView.heightAnchor constraintEqualToConstant:300].active = YES;
    [section addArrangedSubview:_mapView];
    __weak typeof(self) weakSelf = self;
    _mapView.coordinateSelected = ^(CLLocationCoordinate2D coordinate) {
        typeof(self) strongSelf = weakSelf; if (!strongSelf) return;
        strongSelf.locationPrefs[@"latitude"] = @(coordinate.latitude); strongSelf.locationPrefs[@"longitude"] = @(coordinate.longitude);
        if ([strongSelf savePreferences]) {
            [strongSelf.mapView setSelectedCoordinate:coordinate recenter:NO]; [strongSelf updateCoordLabel];
            [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        }
    };
    _mapSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium]; _mapSpinner.hidesWhenStopped = YES;
    _mapStatus = [UILabel new]; _mapStatus.font = [MiOSTheme captionFont]; _mapStatus.textColor = [MiOSTheme secondaryText]; _mapStatus.numberOfLines = 0;
    _mapView.statusChanged = ^(NSString *message, BOOL loading) {
        weakSelf.mapStatus.text = message;
        if (loading) [weakSelf.mapSpinner startAnimating]; else [weakSelf.mapSpinner stopAnimating];
    };
    UIStackView *status = [[UIStackView alloc] initWithArrangedSubviews:@[_mapSpinner, _mapStatus]]; status.spacing = 8; status.alignment = UIStackViewAlignmentCenter;
    [section addArrangedSubview:status];
    UIStackView *buttons = [UIStackView new]; buttons.spacing = 10; buttons.distribution = UIStackViewDistributionFillEqually;
    NSArray *titles = @[@"−", @"+", @"Center", @"Retry"];
    NSArray *actions = @[NSStringFromSelector(@selector(zoomOut)), NSStringFromSelector(@selector(zoomIn)), NSStringFromSelector(@selector(updateMapPin)), NSStringFromSelector(@selector(retryMap))];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; [button setTitle:titles[i] forState:UIControlStateNormal];
        button.backgroundColor = [MiOSTheme cardBackground]; button.layer.cornerRadius = 12;
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [button addTarget:self action:NSSelectorFromString(actions[i]) forControlEvents:UIControlEventTouchUpInside]; [buttons addArrangedSubview:button];
    }
    [section addArrangedSubview:buttons];
    UIButton *attribution = [UIButton buttonWithType:UIButtonTypeSystem];
    [attribution setTitle:@"© OpenStreetMap contributors" forState:UIControlStateNormal]; attribution.titleLabel.font = [UIFont systemFontOfSize:12];
    [attribution addTarget:self action:@selector(openMapAttribution) forControlEvents:UIControlEventTouchUpInside]; [section addArrangedSubview:attribution];
    [_mainStack addArrangedSubview:section];
    [self updateMapPin];
}
- (void)zoomIn { [_mapView zoomIn]; }
- (void)zoomOut { [_mapView zoomOut]; }
- (void)retryMap { [_mapView retry]; }
- (void)openMapAttribution { [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://www.openstreetmap.org/copyright"] options:@{} completionHandler:nil]; }

- (void)buildCoordinateSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Coordinates"];

    _coordLabel = [[UILabel alloc] init];
    _coordLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _coordLabel.font = [MiOSTheme monoFont];
    _coordLabel.textColor = [MiOSTheme accentColor];
    _coordLabel.textAlignment = NSTextAlignmentCenter;
    _coordLabel.numberOfLines = 0;
    [self updateCoordLabel];

    UIView *coordContainer = [[UIView alloc] init];
    coordContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [coordContainer addSubview:_coordLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_coordLabel.topAnchor constraintEqualToAnchor:coordContainer.topAnchor constant:16],
        [_coordLabel.leadingAnchor constraintEqualToAnchor:coordContainer.leadingAnchor constant:16],
        [_coordLabel.trailingAnchor constraintEqualToAnchor:coordContainer.trailingAnchor constant:-16],
        [_coordLabel.bottomAnchor constraintEqualToAnchor:coordContainer.bottomAnchor constant:-16],
    ]];
    [section addCellView:coordContainer];
    MiOSNavigationCell *manual = [[MiOSNavigationCell alloc] initWithTitle:@"Enter Coordinates"
        subtitle:@"Works without map tiles or address search" icon:@"number" color:[MiOSTheme accentColor]];
    __weak typeof(self) weakSelf = self;
    manual.tapAction = ^{ [weakSelf promptCoordinates]; };
    [section addSeparator];
    [section addCellView:manual];

    [_mainStack addArrangedSubview:section];
}

- (void)buildSavedLocationsSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@"Saved Locations"];

    _savedStack = [[UIStackView alloc] init];
    _savedStack.translatesAutoresizingMaskIntoConstraints = NO;
    _savedStack.axis = UILayoutConstraintAxisVertical;
    _savedStack.spacing = 0;

    [self rebuildSavedList];
    [section addCellView:_savedStack];

    MiOSNavigationCell *addCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Save Current Location"
             subtitle:nil
                 icon:@"plus.circle.fill"
                color:[MiOSTheme success]];
    __weak typeof(self) weakSelf = self;
    addCell.tapAction = ^{ [weakSelf promptSaveLocation]; };
    [section addSeparator];
    [section addCellView:addCell];

    [_mainStack addArrangedSubview:section];
}

- (void)rebuildSavedList {
    for (UIView *v in _savedStack.arrangedSubviews) [v removeFromSuperview];

    __weak typeof(self) weakSelf = self;
    for (NSString *name in [[_savedLocations allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        NSDictionary *loc = _savedLocations[name];
        double lat = [loc[@"latitude"] doubleValue];
        double lon = [loc[@"longitude"] doubleValue];
        NSString *sub = [NSString stringWithFormat:@"%.4f, %.4f", lat, lon];

        MiOSNavigationCell *cell = [[MiOSNavigationCell alloc]
            initWithTitle:name
                 subtitle:sub
                     icon:@"mappin.circle.fill"
                    color:[UIColor systemIndigoColor]];
        cell.tapAction = ^{
            weakSelf.locationPrefs[@"latitude"] = @(lat);
            weakSelf.locationPrefs[@"longitude"] = @(lon);
            [weakSelf savePreferences];
            [weakSelf updateMapPin];
            [weakSelf updateCoordLabel];
        };
        [_savedStack addArrangedSubview:cell];

        UIView *sep = [[UIView alloc] init];
        sep.translatesAutoresizingMaskIntoConstraints = NO;
        sep.backgroundColor = [MiOSTheme separator];
        [_savedStack addArrangedSubview:sep];
        [sep.heightAnchor constraintEqualToConstant:0.5].active = YES;
    }

    if (_savedLocations.count == 0) {
        UILabel *empty = [[UILabel alloc] init];
        empty.translatesAutoresizingMaskIntoConstraints = NO;
        empty.text = @"No saved locations yet";
        empty.font = [MiOSTheme captionFont];
        empty.textColor = [MiOSTheme tertiaryText];
        empty.textAlignment = NSTextAlignmentCenter;

        UIView *emptyContainer = [[UIView alloc] init];
        emptyContainer.translatesAutoresizingMaskIntoConstraints = NO;
        [emptyContainer addSubview:empty];
        [NSLayoutConstraint activateConstraints:@[
            [empty.topAnchor constraintEqualToAnchor:emptyContainer.topAnchor constant:20],
            [empty.centerXAnchor constraintEqualToAnchor:emptyContainer.centerXAnchor],
            [empty.bottomAnchor constraintEqualToAnchor:emptyContainer.bottomAnchor constant:-20],
        ]];
        [_savedStack addArrangedSubview:emptyContainer];
    }
}

- (void)buildActionsSection {
    MiOSSectionCardView *section = [[MiOSSectionCardView alloc] initWithTitle:@""];

    __weak typeof(self) weakSelf = self;

    MiOSNavigationCell *resetCell = [[MiOSNavigationCell alloc]
        initWithTitle:@"Reset to Real Location"
             subtitle:nil
                 icon:@"arrow.counterclockwise"
                color:[MiOSTheme destructive]];
    resetCell.tapAction = ^{
        weakSelf.locationPrefs[@"enabled"] = @NO;
        if ([weakSelf savePreferences]) weakSelf.enableCell.isOn = NO;
    };
    [section addCellView:resetCell];

    [_mainStack addArrangedSubview:section];
}

- (void)updateCoordLabel {
    double lat = [_locationPrefs[@"latitude"] doubleValue];
    double lon = [_locationPrefs[@"longitude"] doubleValue];
    _coordLabel.text = [NSString stringWithFormat:@"Lat: %.6f\nLon: %.6f", lat, lon];
}

- (void)updateMapPin {
    [_mapView setSelectedCoordinate:CLLocationCoordinate2DMake([_locationPrefs[@"latitude"] doubleValue], [_locationPrefs[@"longitude"] doubleValue]) recenter:YES];
}

- (void)promptCoordinates {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Coordinates" message:@"Latitude: −90…90. Longitude: −180…180."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Latitude";
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.text = [NSString stringWithFormat:@"%.6f", [self.locationPrefs[@"latitude"] doubleValue]];
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Longitude";
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.text = [NSString stringWithFormat:@"%.6f", [self.locationPrefs[@"longitude"] doubleValue]];
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        double values[2] = {0, 0};
        BOOL valid = YES;
        for (NSUInteger i = 0; i < 2; i++) {
            NSString *text = [[weakAlert.textFields[i].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] stringByReplacingOccurrencesOfString:@"," withString:@"."];
            NSScanner *scanner = [NSScanner scannerWithString:text ?: @""];
            scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            if (![scanner scanDouble:&values[i]] || !scanner.isAtEnd) valid = NO;
        }
        if (!valid || !CLLocationCoordinate2DIsValid(CLLocationCoordinate2DMake(values[0], values[1]))) {
            NSError *error = [NSError errorWithDomain:@"com.mios.location" code:4 userInfo:@{NSLocalizedDescriptionKey:@"Enter valid numeric latitude and longitude within the indicated ranges."}];
            [MiOSAlerts showError:error title:@"Invalid Coordinates" on:strongSelf];
            return;
        }
        strongSelf.locationPrefs[@"latitude"] = @(values[0]);
        strongSelf.locationPrefs[@"longitude"] = @(values[1]);
        if ([strongSelf savePreferences]) {
            [strongSelf updateMapPin];
            [strongSelf updateCoordLabel];
        }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptSaveLocation {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Save Location"
                                                                  message:@"Enter a name for this location"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Location name...";
    }];

    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = weakAlert.textFields.firstObject.text;
        if (name.length == 0) return;
        double lat = [weakSelf.locationPrefs[@"latitude"] doubleValue];
        double lon = [weakSelf.locationPrefs[@"longitude"] doubleValue];
        weakSelf.savedLocations[name] = @{@"latitude": @(lat), @"longitude": @(lon)};
        [weakSelf saveSavedLocations];
        [weakSelf rebuildSavedList];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - MiOSToggleCellDelegate

- (void)toggleCell:(id)cell didChangeValue:(BOOL)value forKey:(NSString *)key {
    _locationPrefs[key] = @(value);
    [self savePreferences];
}

#pragma mark - UISearchBarDelegate

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *query = [searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (query.length == 0) return;

    [_searchTask cancel];
    NSUInteger generation = ++_searchGeneration;
    _searchStatus.text = @"Searching…";
    __weak typeof(self) weakSelf = self;
    _searchTask = [[MiOSMapService shared] search:query completion:^(NSArray<NSDictionary *> *places, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf.searchGeneration) return;
        strongSelf.searchTask = nil;
        if (error) {
            strongSelf.searchStatus.text = [NSString stringWithFormat:@"%@\n%@ (%ld)", error.localizedDescription, error.domain, (long)error.code];
            return;
        }
        if (!places.count) { strongSelf.searchStatus.text = @"No matches. Try a city and country, or enter coordinates."; return; }
        strongSelf.searchStatus.text = [NSString stringWithFormat:@"%lu results · Choose a location", (unsigned long)places.count];
        MiOSChoiceViewController *results = [[MiOSChoiceViewController alloc] initWithTitle:@"Search Results" items:places selected:nil choose:^(NSDictionary *item) {
            typeof(self) selectedSelf = weakSelf; if (!selectedSelf) return;
            selectedSelf.locationPrefs[@"latitude"] = item[@"latitude"];
            selectedSelf.locationPrefs[@"longitude"] = item[@"longitude"];
            if ([selectedSelf savePreferences]) { [selectedSelf updateMapPin]; [selectedSelf updateCoordLabel]; }
        }];
        [strongSelf.navigationController pushViewController:results animated:YES];
    }];
}

@end
