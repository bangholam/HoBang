#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface HBAppEntry : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, copy) NSString *displayName;
@end

@interface HBAppPickerOverlay : UIView
@property (nonatomic, assign) NSInteger targetPaneIndex;
@property (nonatomic, copy, nullable) void (^onSelectApp)(NSString *bundleID, NSString *displayName);
@property (nonatomic, copy, nullable) void (^onSelectAppForPane)(NSString *bundleID, NSString *displayName, NSInteger paneIndex);
@property (nonatomic, copy, nullable) void (^onCancel)(void);

- (void)reloadAppsForPaneIndex:(NSInteger)paneIndex;
- (void)reloadAllInstalledAppsForPaneIndex:(NSInteger)paneIndex visiblePaneCount:(NSInteger)paneCount;
- (void)presentAnimatedFromLeft:(BOOL)fromLeft;
- (void)dismissAnimatedWithCompletion:(void (^_Nullable)(void))completion;
@end

NS_ASSUME_NONNULL_END
