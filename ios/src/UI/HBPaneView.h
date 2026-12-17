#import <UIKit/UIKit.h>
#import "Core/HBPreferences.h"

NS_ASSUME_NONNULL_BEGIN

@class HBPaneView;

@protocol HBPaneViewDelegate <NSObject>
- (void)paneViewDidRequestAppPicker:(HBPaneView *)paneView;
- (void)paneViewDidRequestCloseApp:(HBPaneView *)paneView;
- (void)paneViewDidRequestFullscreenToggle:(HBPaneView *)paneView;
- (void)paneViewDidRequestCycleScale:(HBPaneView *)paneView;
@end

@interface HBPaneView : UIView

@property (nonatomic, assign, readonly) NSInteger paneIndex;
@property (nonatomic, weak, nullable) id<HBPaneViewDelegate> delegate;
@property (nonatomic, copy, nullable) NSString *currentBundleID;
@property (nonatomic, strong, readonly) UIView *sceneContainerView;
@property (nonatomic, assign) BOOL headerVisible;
@property (nonatomic, assign) BOOL locked;

- (instancetype)initWithPaneIndex:(NSInteger)paneIndex;
- (void)applyPalette:(HBThemePalette *)palette;
- (void)setAssignedBundleID:(nullable NSString *)bundleID displayName:(nullable NSString *)displayName;
- (void)setScalePercent:(NSInteger)percent;
- (void)setLoading:(BOOL)loading;
- (void)setStatusMessage:(nullable NSString *)message;
- (CGRect)sceneHostingFrame;

@end

NS_ASSUME_NONNULL_END
