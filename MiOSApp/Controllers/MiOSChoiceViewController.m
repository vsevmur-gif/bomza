#import "MiOSChoiceViewController.h"
#import "../UI/MiOSTheme.h"
@interface MiOSChoiceViewController () <UISearchResultsUpdating>
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, copy) NSArray *visibleItems;
@property (nonatomic, copy) NSString *selected;
@property (nonatomic, copy) void (^choose)(NSDictionary *);
@property (nonatomic, strong) UISearchController *search;
@end
@implementation MiOSChoiceViewController
- (instancetype)initWithTitle:(NSString *)title items:(NSArray<NSDictionary *> *)items selected:(NSString *)selected choose:(void (^)(NSDictionary *))choose {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title; _items = [items copy]; _visibleItems = _items; _selected = [selected copy]; _choose = [choose copy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = [MiOSTheme primaryBackground];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.definesPresentationContext = YES;
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *q = searchController.searchBar.text ?: @"";
    NSMutableArray *result = [NSMutableArray new];
    for (NSDictionary *item in _items) {
        NSString *text = [NSString stringWithFormat:@"%@ %@", item[@"title"], item[@"subtitle"] ?: @""];
        if (!q.length || [text rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) [result addObject:item];
    }
    _visibleItems = result;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _visibleItems.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSDictionary *item = _visibleItems[indexPath.row];
    cell.textLabel.text = item[@"title"]; cell.detailTextLabel.text = item[@"subtitle"];
    cell.textLabel.font = [MiOSTheme headlineFont]; cell.detailTextLabel.font = [MiOSTheme captionFont];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.backgroundColor = [MiOSTheme cardBackground];
    cell.tintColor = [MiOSTheme accentColor];
    cell.accessoryType = [item[@"id"] isEqual:_selected] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = _visibleItems[indexPath.row];
    if (_choose) _choose(item);
    _search.active = NO;
    [self.navigationController popViewControllerAnimated:YES];
}
@end
