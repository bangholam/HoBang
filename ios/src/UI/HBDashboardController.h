#import <UIKit/UIKit.h>
#import "HBTypes.h"

NS_ASSUME_NONNULL_BEGIN

@interface HBDashboardController : UIViewController

+ (instancetype)sharedInstance;

- (void)attachToCarScreen:(UIScreen *)carScreen;
- (void)detachFromCarScreen;
- (void)toggleOverlayVisibility;
- (void)applyLayoutMode:(HBLayoutMode)mode resetRatio:(BOOL)resetRatio;
- (void)handleMemoryWarning;

@end

NS_ASSUME_NONNULL_END
