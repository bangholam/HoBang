#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "HoBangPrivateHeaders.h"

NS_ASSUME_NONNULL_BEGIN

@interface HBHostedScene : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, copy) NSString *sceneIdentifier;
@property (nonatomic, strong, nullable) FBScene *scene;
@property (nonatomic, strong, nullable) id<UIScenePresenter> presenter;
@property (nonatomic, strong, nullable) UIView *hostedView;
@property (nonatomic, assign) CGRect lastAppliedFrame;
@property (nonatomic, assign) CGFloat lastAppliedScale;
@end

@interface HBSceneHostManager : NSObject

+ (instancetype)sharedInstance;

@property (nonatomic, copy, nullable) void (^onAppRequestedLandscapeFullscreen)(NSString *bundleID, BOOL wantsFullscreen);

- (void)updateCarDisplayConfiguration:(nullable FBSDisplayConfiguration *)displayConfig;

- (void)hostAppWithBundleID:(NSString *)bundleID
                     inView:(UIView *)containerView
                      frame:(CGRect)targetFrame
                      scale:(CGFloat)scale
                 completion:(void (^_Nullable)(BOOL success))completion;

- (void)updateFrame:(CGRect)targetFrame scale:(CGFloat)scale forBundleID:(NSString *)bundleID;
- (void)setAllScenesPaused:(BOOL)paused;
- (void)detachAppWithBundleID:(NSString *)bundleID suspendProcess:(BOOL)suspend;
- (void)handleLowMemoryKeepPrimaryBundleID:(nullable NSString *)primaryBundleID;
- (void)detachAllApps;
- (BOOL)isHostingBundleID:(nullable NSString *)bundleID;

@end

NS_ASSUME_NONNULL_END
