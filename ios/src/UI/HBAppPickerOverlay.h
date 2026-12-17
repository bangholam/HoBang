#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface HBAppEntry : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, copy) NSString *displayName;
@end

@interface HBAppPickerOverlay : UIView
@property (nonatomic, copy, nullable) void (^onSelectApp)(NSString *bundleID, NSString *displayName);
@property (nonatomic, copy, nullable) void (^onCancel)(void);
- (void)reloadAppsForPaneIndex:(NSInteger)paneIndex;
@end

NS_ASSUME_NONNULL_END
