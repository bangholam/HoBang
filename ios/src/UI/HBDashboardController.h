#import <UIKit/UIKit.h>
#import "HBTypes.h"

NS_ASSUME_NONNULL_BEGIN

@class FBSDisplayConfiguration;

@interface HBDashboardController : UIViewController

+ (instancetype)sharedInstance;

- (void)attachToCarScreen:(UIScreen *)carScreen;
- (void)attachToCarDisplayConfig:(nullable FBSDisplayConfiguration *)displayConfig carScreen:(nullable UIScreen *)carScreen;
- (void)detachFromCarScreen;
- (void)toggleOverlayVisibility;
- (void)applyLayoutMode:(HBLayoutMode)mode resetRatio:(BOOL)resetRatio;
- (void)handleMemoryWarning;

@end

NS_ASSUME_NONNULL_END
