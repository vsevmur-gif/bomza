#import <UIKit/UIKit.h>
@interface MiOSChoiceViewController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title items:(NSArray<NSDictionary *> *)items selected:(NSString *)selected choose:(void (^)(NSDictionary *item))choose;
@end
