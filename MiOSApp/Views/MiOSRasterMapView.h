#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
@interface MiOSRasterMapView : UIView
@property (nonatomic, copy) void (^coordinateSelected)(CLLocationCoordinate2D);
@property (nonatomic, copy) void (^statusChanged)(NSString *message, BOOL loading);
- (void)setSelectedCoordinate:(CLLocationCoordinate2D)coordinate recenter:(BOOL)recenter;
- (void)retry;
- (void)zoomIn;
- (void)zoomOut;
@end
