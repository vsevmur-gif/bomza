#import "MiOSRasterMapView.h"
#import "../Models/MiOSMapService.h"
#import "../../Shared/MiOSMapProjection.h"
#import "../UI/MiOSTheme.h"

@interface MiOSRasterMapView () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIImageView *pin;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImageView *> *tiles;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSURLSessionDataTask *> *tasks;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSError *> *failures;
@property (nonatomic) CLLocationCoordinate2D selected;
@property (nonatomic) CLLocationCoordinate2D centerCoordinate;
@property (nonatomic) NSUInteger zoom;
@property (nonatomic) CGSize lastSize;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL positioning;
@end
@implementation MiOSRasterMapView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES; self.backgroundColor = [MiOSTheme secondaryBackground];
        _zoom = 13; _selected = CLLocationCoordinate2DMake(40.7128, -74.0060); _centerCoordinate = _selected;
        _tiles = [NSMutableDictionary new]; _tasks = [NSMutableDictionary new]; _failures = [NSMutableDictionary new];
        _scroll = [[UIScrollView alloc] initWithFrame:self.bounds]; _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _scroll.delegate = self; _scroll.showsVerticalScrollIndicator = NO; _scroll.showsHorizontalScrollIndicator = NO; _scroll.bounces = NO;
        _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [self addSubview:_scroll];
        _pin = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"mappin.circle.fill"]];
        _pin.tintColor = UIColor.systemRedColor; _pin.backgroundColor = UIColor.whiteColor; _pin.layer.cornerRadius = 16;
        _pin.bounds = CGRectMake(0, 0, 32, 32); _pin.accessibilityLabel = @"Selected location";
        [_scroll addSubview:_pin];
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(selectPoint:)];
        press.minimumPressDuration = 0.45; [_scroll addGestureRecognizer:press];
        UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(pinch:)];
        [_scroll addGestureRecognizer:pinch];
        self.accessibilityLabel = @"Location map. Drag to move, pinch or use buttons to zoom. Hold to select.";
    }
    return self;
}
- (void)dealloc { for (NSURLSessionDataTask *task in _tasks.allValues) [task cancel]; _scroll.delegate = nil; }
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(_lastSize, self.bounds.size)) { _lastSize = self.bounds.size; [self positionMap]; }
    [self updateTiles];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) [self updateTiles]; else [self cancelTasks]; }
- (void)cancelTasks {
    ++_generation;
    for (NSURLSessionDataTask *task in _tasks.allValues) [task cancel];
    for (NSString *key in _tasks.allKeys) { [_tiles[key] removeFromSuperview]; [_tiles removeObjectForKey:key]; }
    [_tasks removeAllObjects];
}
- (void)positionMap {
    if (!self.bounds.size.width || !self.bounds.size.height) return;
    _positioning = YES;
    double world = ldexp(256.0, (int)_zoom);
    _scroll.contentSize = CGSizeMake(world, world);
    double x = MiOSMapX(_centerCoordinate.longitude, (unsigned)_zoom) - self.bounds.size.width / 2;
    double y = MiOSMapY(_centerCoordinate.latitude, (unsigned)_zoom) - self.bounds.size.height / 2;
    _scroll.contentOffset = CGPointMake(fmax(0, fmin(world - self.bounds.size.width, x)), fmax(0, fmin(world - self.bounds.size.height, y)));
    _pin.center = CGPointMake(MiOSMapX(_selected.longitude, (unsigned)_zoom), MiOSMapY(_selected.latitude, (unsigned)_zoom));
    _positioning = NO;
}
- (void)setSelectedCoordinate:(CLLocationCoordinate2D)coordinate recenter:(BOOL)recenter {
    if (!CLLocationCoordinate2DIsValid(coordinate)) return;
    _selected = coordinate;
    if (recenter) { _centerCoordinate = coordinate; [self positionMap]; }
    else _pin.center = CGPointMake(MiOSMapX(coordinate.longitude, (unsigned)_zoom), MiOSMapY(coordinate.latitude, (unsigned)_zoom));
    [self updateTiles];
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (_positioning) return;
    _centerCoordinate = CLLocationCoordinate2DMake(MiOSMapLatitude(scrollView.contentOffset.y + self.bounds.size.height / 2, (unsigned)_zoom), MiOSMapLongitude(scrollView.contentOffset.x + self.bounds.size.width / 2, (unsigned)_zoom));
    [self updateTiles];
}
- (void)updateStatus {
    NSError *failure = _failures.allValues.firstObject;
    if (failure) {
        if (_statusChanged) _statusChanged([NSString stringWithFormat:@"%@\n%@ (%ld) · Retry", failure.localizedDescription, failure.domain, (long)failure.code], NO);
    } else if (_statusChanged) _statusChanged(_tasks.count ? @"Loading map…" : @"Hold to select · OpenStreetMap", _tasks.count > 0);
}
- (void)updateTiles {
    if (!_scroll.contentSize.width || !self.window || !self.bounds.size.width || !self.bounds.size.height || _positioning) return;
    NSInteger count = 1 << _zoom;
    NSInteger minX = MAX(0, (NSInteger)floor(_scroll.contentOffset.x / 256));
    NSInteger minY = MAX(0, (NSInteger)floor(_scroll.contentOffset.y / 256));
    NSInteger maxX = MIN(count - 1, (NSInteger)floor((_scroll.contentOffset.x + self.bounds.size.width - 1) / 256));
    NSInteger maxY = MIN(count - 1, (NSInteger)floor((_scroll.contentOffset.y + self.bounds.size.height - 1) / 256));
    NSMutableSet *visible = [NSMutableSet new];
    for (NSInteger x = minX; x <= maxX; x++) for (NSInteger y = minY; y <= maxY; y++) {
        NSString *key = [NSString stringWithFormat:@"%lu/%ld/%ld", (unsigned long)_zoom, (long)x, (long)y];
        [visible addObject:key];
        if (_tiles[key]) continue;
        UIImageView *tile = [[UIImageView alloc] initWithFrame:CGRectMake(x * 256, y * 256, 256, 256)];
        tile.backgroundColor = [MiOSTheme secondaryBackground];
        _tiles[key] = tile; [_scroll insertSubview:tile belowSubview:_pin];
        NSUInteger generation = _generation;
        __weak typeof(self) weakSelf = self;
        _tasks[key] = [[MiOSMapService shared] tileAtZoom:_zoom x:x y:y completion:^(UIImage *image, NSError *error) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.generation != generation || strongSelf.tiles[key] != tile) return;
            [strongSelf.tasks removeObjectForKey:key];
            if (error) strongSelf.failures[key] = error;
            else { tile.image = image; [strongSelf.failures removeObjectForKey:key]; }
            [strongSelf updateStatus];
        }];
    }
    for (NSString *key in [_tiles.allKeys copy]) if (![visible containsObject:key]) {
        [_tasks[key] cancel]; [_tasks removeObjectForKey:key]; [_failures removeObjectForKey:key];
        [_tiles[key] removeFromSuperview]; [_tiles removeObjectForKey:key];
    }
    [self updateStatus];
}
- (void)retry {
    [self cancelTasks];
    for (UIView *tile in _tiles.allValues) [tile removeFromSuperview];
    [_tiles removeAllObjects]; [_failures removeAllObjects]; [self updateTiles];
}
- (void)changeZoom:(NSInteger)delta {
    NSUInteger next = (NSUInteger)MAX(2, MIN(19, (NSInteger)_zoom + delta));
    if (next == _zoom) return;
    [self cancelTasks]; for (UIView *tile in _tiles.allValues) [tile removeFromSuperview]; [_tiles removeAllObjects]; [_failures removeAllObjects];
    _zoom = next; [self positionMap]; [self updateTiles];
}
- (void)zoomIn { [self changeZoom:1]; }
- (void)zoomOut { [self changeZoom:-1]; }
- (void)pinch:(UIPinchGestureRecognizer *)gesture { if (gesture.state == UIGestureRecognizerStateEnded) [self changeZoom:gesture.scale > 1 ? 1 : -1]; }
- (void)selectPoint:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CGPoint point = [gesture locationInView:_scroll];
    CLLocationCoordinate2D coordinate = CLLocationCoordinate2DMake(MiOSMapLatitude(point.y, (unsigned)_zoom), MiOSMapLongitude(point.x, (unsigned)_zoom));
    if (_coordinateSelected && CLLocationCoordinate2DIsValid(coordinate)) _coordinateSelected(coordinate);
}
@end
