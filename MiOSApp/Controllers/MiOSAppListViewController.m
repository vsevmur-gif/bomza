#import "MiOSAppListViewController.h"
#import "MiOSContainerDetailViewController.h"
#import "../Models/MiOSContainerStore.h"
#import "../Models/MiOSProfileStore.h"
#import "../UI/MiOSTheme.h"
#import "../UI/MiOSAppPresentation.h"

@interface MiOSAppListViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic) BOOL locationMode;
@property (nonatomic, strong) NSMutableArray *allApps;
@property (nonatomic, strong) NSMutableArray *filteredApps;
@property (nonatomic, strong) UISearchController *searchController;
@end

@implementation MiOSAppListViewController
- (instancetype)initWithLocationMode:(BOOL)locationMode {
    if ((self = [super init])) _locationMode = locationMode;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _locationMode ? @"Location" : @"Apps";
    self.view.backgroundColor = [MiOSTheme primaryBackground];
    [self loadApps];
    [self setupUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadApps];
    [self updateSearchResultsForSearchController:_searchController];
}

- (void)loadApps {
    _allApps = [NSMutableArray new];
    NSString *appPath = @"/var/mobile/Containers/Data/Application";
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *uuids = [fm contentsOfDirectoryAtPath:appPath error:nil];

    for (NSString *uuid in uuids) {
        NSString *metaPath = [[appPath stringByAppendingPathComponent:uuid]
                              stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
        NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:metaPath];
        NSString *bid = meta[@"MCMMetadataIdentifier"];
        if (![bid isKindOfClass:NSString.class] || [bid hasPrefix:@"com.apple."] || [bid isEqualToString:@"com.mios.app"]) continue;

        NSString *base = @"/var/mobile/Library/Preferences/MiOS";
        MiOSContainerStore *store = [[MiOSContainerStore alloc] initWithBundleID:bid appDataPath:[appPath stringByAppendingPathComponent:uuid] preferencesPath:[base stringByAppendingPathComponent:@"com.mios.containerprefs.plist"]];
        NSString *activeID = [store activeIdentifierWithError:NULL];
        NSString *activeName = activeID ? @"Default" : @"Selection unavailable";
        for (NSDictionary *item in [store containersWithError:NULL]) if ([item[@"id"] isEqual:activeID]) activeName = item[@"name"];
        MiOSProfileStore *profiles = [[MiOSProfileStore alloc] initWithBundleID:bid preferencesDirectory:base];
        NSDictionary *settings = activeID ? [profiles settingsForContainer:activeID error:NULL] : nil;
        BOOL isEnabled = [settings[@"enabled"] boolValue];

        [_allApps addObject:@{
            @"bundleID": bid,
            @"name": [MiOSAppPresentation nameForBundleID:bid],
            @"path": [appPath stringByAppendingPathComponent:uuid],
            @"enabled": @(isEnabled),
            @"activeName": activeName,
        }];
    }

    [_allApps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        if ([a[@"enabled"] boolValue] != [b[@"enabled"] boolValue]) {
            return [b[@"enabled"] compare:a[@"enabled"]];
        }
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];

    _filteredApps = [_allApps mutableCopy];
}

- (void)setupUI {
    self.definesPresentationContext = YES;
    _searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    _searchController.searchResultsUpdater = self;
    _searchController.obscuresBackgroundDuringPresentation = NO;
    _searchController.searchBar.placeholder = @"Search apps...";
    self.navigationItem.searchController = _searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [UIColor clearColor];
    _tableView.separatorColor = [MiOSTheme separator];
    [_tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"Cell"];
    [self.view addSubview:_tableView];

    [NSLayoutConstraint activateConstraints:@[
        [_tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _filteredApps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Cell" forIndexPath:indexPath];
    NSDictionary *app = _filteredApps[indexPath.row];

    UIListContentConfiguration *content = [cell defaultContentConfiguration];
    content.text = app[@"name"];
    content.secondaryText = [NSString stringWithFormat:@"%@ · %@", app[@"activeName"], [app[@"enabled"] boolValue] ? @"Enabled" : @"Off"];
    content.textProperties.font = [MiOSTheme headlineFont];
    content.textProperties.color = [MiOSTheme primaryText];
    content.secondaryTextProperties.font = [MiOSTheme captionFont];
    content.secondaryTextProperties.color = [MiOSTheme secondaryText];
    content.secondaryTextProperties.numberOfLines = 0;
    content.image = [UIImage systemImageNamed:[app[@"enabled"] boolValue] ? @"checkmark.circle.fill" : @"app"];
    content.imageProperties.tintColor = [app[@"enabled"] boolValue] ? [MiOSTheme accentColor] : [MiOSTheme secondaryText];
    cell.contentConfiguration = content;
    cell.backgroundColor = [MiOSTheme cardBackground];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *app = _filteredApps[indexPath.row];
    MiOSContainerDetailViewController *vc = [[MiOSContainerDetailViewController alloc] initWithBundleID:app[@"bundleID"] appDataPath:app[@"path"]];
    vc.locationMode = _locationMode;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text;
    if (query.length == 0) {
        _filteredApps = [_allApps mutableCopy];
    } else {
        NSPredicate *pred = [NSPredicate predicateWithFormat:@"bundleID CONTAINS[cd] %@ OR name CONTAINS[cd] %@", query, query];
        _filteredApps = [[_allApps filteredArrayUsingPredicate:pred] mutableCopy];
    }
    UILabel *empty = [UILabel new];
    empty.text = _allApps.count ? @"No matching apps" : @"No accessible apps found";
    empty.textColor = [MiOSTheme secondaryText];
    empty.font = [MiOSTheme bodyFont];
    empty.textAlignment = NSTextAlignmentCenter;
    empty.numberOfLines = 0;
    _tableView.backgroundView = _filteredApps.count ? nil : empty;
    [_tableView reloadData];
}

- (UIImage *)dotImageWithColor:(UIColor *)color {
    CGFloat size = 10;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    [color setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, size, size)] fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@end
