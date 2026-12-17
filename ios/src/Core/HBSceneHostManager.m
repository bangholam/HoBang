#import "HBSceneHostManager.h"
#import "HBPreferences.h"
#import <objc/runtime.h>

static NSString *const kHBPresenterPrefix = @"com.hobang.presenter.";

@implementation HBHostedScene
@end

@interface HBSceneHostManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, HBHostedScene *> *hostedScenes;
@property (nonatomic, strong, nullable) FBSDisplayConfiguration *carDisplayConfig;
@end

@implementation HBSceneHostManager

+ (instancetype)sharedInstance {
    static HBSceneHostManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[HBSceneHostManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _hostedScenes = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)updateCarDisplayConfiguration:(nullable FBSDisplayConfiguration *)displayConfig {
    _carDisplayConfig = displayConfig;
}

- (nullable FBSDisplayConfiguration *)resolvedCarDisplayConfig {
    if (_carDisplayConfig) return _carDisplayConfig;

    Class displayMgrClass = objc_getClass("FBDisplayManager");
    if (displayMgrClass && [displayMgrClass respondsToSelector:@selector(sharedInstance)]) {
        FBDisplayManager *mgr = [displayMgrClass sharedInstance];
        if ([mgr respondsToSelector:@selector(connectedConfigurations)]) {
            for (FBSDisplayConfiguration *cfg in [mgr connectedConfigurations]) {
                if ([cfg.identity respondsToSelector:@selector(isCarDisplay)] && cfg.identity.isCarDisplay) {
                    _carDisplayConfig = cfg;
                    return cfg;
                }
            }
        }
    }

    for (UIScreen *screen in [UIScreen screens]) {
        if ([screen respondsToSelector:@selector(_isCarScreen)] && [screen _isCarScreen]) {
            if ([screen respondsToSelector:@selector(displayConfiguration)]) {
                _carDisplayConfig = [screen displayConfiguration];
                return _carDisplayConfig;
            }
        }
    }
    return nil;
}

- (nullable FBScene *)findExistingSceneForBundleID:(NSString *)bundleID {
    Class sceneMgrClass = objc_getClass("FBSceneManager");
    if (!sceneMgrClass || ![sceneMgrClass respondsToSelector:@selector(sharedInstance)]) return nil;

    FBSceneManager *sceneManager = [sceneMgrClass sharedInstance];
    if (![sceneManager respondsToSelector:@selector(scenes)]) return nil;

    FBScene *bestMatch = nil;
    for (FBScene *scene in [sceneManager scenes]) {
        NSString *procBundle = nil;
        if ([scene respondsToSelector:@selector(clientProcess)] && [scene.clientProcess respondsToSelector:@selector(bundleIdentifier)]) {
            procBundle = scene.clientProcess.bundleIdentifier;
        }
        if ([procBundle isEqualToString:bundleID] || [scene.identifier containsString:bundleID]) {
            bestMatch = scene;
        }
    }
    return bestMatch;
}

- (void)launchAppSilentlyIfNeeded:(NSString *)bundleID completion:(void (^)(void))completion {
    if ([self findExistingSceneForBundleID:bundleID]) {
        if (completion) completion();
        return;
    }

    Class sysClass = objc_getClass("FBSSystemService");
    if (sysClass && [sysClass respondsToSelector:@selector(sharedService)]) {
        FBSSystemService *svc = [sysClass sharedService];
        if ([svc respondsToSelector:@selector(openApplication:options:withResult:)]) {
            NSDictionary *opts = @{ @"__ActivateSuspended": @YES, @"__UnlockDevice": @NO };
            [svc openApplication:bundleID options:opts withResult:^(NSError *error) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (completion) completion();
                });
            }];
            return;
        }
    }

    Class lsClass = objc_getClass("LSApplicationWorkspace");
    if (lsClass && [lsClass respondsToSelector:@selector(defaultWorkspace)]) {
        LSApplicationWorkspace *ws = [lsClass defaultWorkspace];
        if ([ws respondsToSelector:@selector(openApplicationWithBundleID:)]) {
            [ws openApplicationWithBundleID:bundleID];
        }
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (completion) completion();
    });
}

- (void)applySceneSettings:(FBScene *)scene
                     frame:(CGRect)frame
             displayConfig:(nullable FBSDisplayConfiguration *)displayConfig
                foreground:(BOOL)foreground {
    if (!scene) return;
    CGRect norm = CGRectMake(0, 0, MAX(120.0, floor(frame.size.width)), MAX(120.0, floor(frame.size.height)));
    UIInterfaceOrientation orient = (norm.size.width >= norm.size.height)
        ? UIInterfaceOrientationLandscapeRight
        : UIInterfaceOrientationPortrait;

    void (^mutate)(FBSMutableSceneSettings *) = ^(FBSMutableSceneSettings *settings) {
        if (!settings) return;
        @try {
            if ([settings respondsToSelector:@selector(setFrame:)]) settings.frame = norm;
            if ([settings respondsToSelector:@selector(setInterfaceOrientation:)]) settings.interfaceOrientation = orient;
            if ([settings respondsToSelector:@selector(setForeground:)]) settings.foreground = foreground;
            if ([settings respondsToSelector:@selector(setBackgrounded:)]) settings.backgrounded = !foreground;
            if (displayConfig && [settings respondsToSelector:@selector(setDisplayConfiguration:)]) {
                settings.displayConfiguration = displayConfig;
            }
            Class appSettingsCls = objc_getClass("UIMutableApplicationSceneSettings");
            if (appSettingsCls && [settings isKindOfClass:appSettingsCls]) {
                UIMutableApplicationSceneSettings *appS = (UIMutableApplicationSceneSettings *)settings;
                if ([appS respondsToSelector:@selector(setSafeAreaInsetsPortrait:)]) appS.safeAreaInsetsPortrait = UIEdgeInsetsZero;
                if ([appS respondsToSelector:@selector(setSafeAreaInsetsLandscapeLeft:)]) appS.safeAreaInsetsLandscapeLeft = UIEdgeInsetsZero;
                if ([appS respondsToSelector:@selector(setSafeAreaInsetsLandscapeRight:)]) appS.safeAreaInsetsLandscapeRight = UIEdgeInsetsZero;
                if ([appS respondsToSelector:@selector(setStatusBarDisabled:)]) appS.statusBarDisabled = YES;
                if ([appS respondsToSelector:@selector(setDeactivationReasons:)]) appS.deactivationReasons = 0;
                if ([appS respondsToSelector:@selector(setIdleModeEnabled:)]) appS.idleModeEnabled = NO;
            }
        } @catch (NSException *e) {
            NSLog(@"[HoBang] applySceneSettings mutate error: %@", e);
        }
    };

    @try {
        if ([scene respondsToSelector:@selector(updateSettingsWithBlock:)]) {
            [scene updateSettingsWithBlock:mutate];
        } else if ([scene respondsToSelector:@selector(performUpdate:)]) {
            [scene performUpdate:^(FBSMutableSceneSettings *settings, id ctx) { mutate(settings); }];
        } else if ([scene respondsToSelector:@selector(updateSettings:withTransitionContext:)]) {
            FBSMutableSceneSettings *copy = [scene.settings mutableCopy];
            if (copy) { mutate(copy); [scene updateSettings:copy withTransitionContext:nil]; }
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] applySceneSettings error: %@", e);
    }
}

- (void)hostAppWithBundleID:(NSString *)bundleID
                     inView:(UIView *)containerView
                      frame:(CGRect)targetFrame
                      scale:(CGFloat)scale
                 completion:(void (^_Nullable)(BOOL success))completion {
    if (bundleID.length == 0 || !containerView) {
        if (completion) completion(NO);
        return;
    }

    CGFloat clampedScale = MIN(1.0, MAX(0.75, scale));
    NSInteger maxLive = [HBPreferences sharedInstance].effectiveMaxActivePanes;
    if (!self.hostedScenes[bundleID] && (NSInteger)self.hostedScenes.count >= maxLive) {
        NSString *oldest = self.hostedScenes.allKeys.firstObject;
        if (oldest && ![oldest isEqualToString:bundleID]) {
            [self detachAppWithBundleID:oldest suspendProcess:YES];
        }
    }

    __weak typeof(self) weakSelf = self;
    [self launchAppSilentlyIfNeeded:bundleID completion:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        FBScene *scene = [strongSelf findExistingSceneForBundleID:bundleID];
        if (!scene) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                FBScene *retry = [strongSelf findExistingSceneForBundleID:bundleID];
                if (!retry) { if (completion) completion(NO); return; }
                [strongSelf attachScene:retry bundleID:bundleID inView:containerView frame:targetFrame scale:clampedScale];
                if (completion) completion(YES);
            });
            return;
        }
        [strongSelf attachScene:scene bundleID:bundleID inView:containerView frame:targetFrame scale:clampedScale];
        if (completion) completion(YES);
    }];
}

- (void)attachScene:(FBScene *)scene
           bundleID:(NSString *)bundleID
             inView:(UIView *)containerView
              frame:(CGRect)targetFrame
              scale:(CGFloat)scale {
    HBHostedScene *existing = self.hostedScenes[bundleID];
    if (existing) [self cleanupHostedRecord:existing suspend:NO];

    CGRect virtualFrame = CGRectMake(0, 0, floor(targetFrame.size.width / scale), floor(targetFrame.size.height / scale));
    [self applySceneSettings:scene frame:virtualFrame displayConfig:[self resolvedCarDisplayConfig] foreground:YES];

    UIView *presView = nil;
    id<UIScenePresenter> presenter = nil;
    NSString *reqID = [kHBPresenterPrefix stringByAppendingString:bundleID];

    if ([scene respondsToSelector:@selector(uiPresentationManager)]) {
        UIScenePresentationManager *pm = [scene uiPresentationManager];
        if ([pm respondsToSelector:@selector(createPresenterWithIdentifier:priority:)]) {
            presenter = [pm createPresenterWithIdentifier:reqID priority:100];
        } else if ([pm respondsToSelector:@selector(createPresenterWithIdentifier:)]) {
            presenter = [pm createPresenterWithIdentifier:reqID];
        }
        if (presenter) {
            if ([presenter respondsToSelector:@selector(modifyPresentationContext:)]) {
                [presenter modifyPresentationContext:^(UIMutableScenePresentationContext *ctx) {
                    if ([ctx respondsToSelector:@selector(setAppearanceStyle:)]) ctx.appearanceStyle = 2;
                    if ([ctx respondsToSelector:@selector(setClippingDisabled:)]) ctx.clippingDisabled = NO;
                    if ([ctx respondsToSelector:@selector(setBackgroundColorWhileHosting:)]) ctx.backgroundColorWhileHosting = [UIColor blackColor];
                }];
            }
            [presenter activate];
            presView = presenter.presentationView;
        }
    }

    if (!presView && [scene respondsToSelector:@selector(hostManager)]) {
        FBSceneHostManager *hm = [scene hostManager];
        if ([hm respondsToSelector:@selector(hostViewForRequester:enableAndOrderFront:)]) {
            presView = [hm hostViewForRequester:reqID enableAndOrderFront:YES];
        }
    }
    if (!presView) return;

    for (UIView *sub in containerView.subviews) [sub removeFromSuperview];
    CGFloat cw = containerView.bounds.size.width > 1.0 ? containerView.bounds.size.width : targetFrame.size.width;
    CGFloat ch = containerView.bounds.size.height > 1.0 ? containerView.bounds.size.height : targetFrame.size.height;
    presView.transform = CGAffineTransformIdentity;
    presView.bounds = virtualFrame;
    presView.center = CGPointMake(cw * 0.5, ch * 0.5);
    presView.transform = CGAffineTransformMakeScale(scale, scale);
    presView.userInteractionEnabled = YES;
    [containerView addSubview:presView];

    HBHostedScene *rec = [[HBHostedScene alloc] init];
    rec.bundleIdentifier = bundleID;
    rec.sceneIdentifier = scene.identifier;
    rec.scene = scene;
    rec.presenter = presenter;
    rec.hostedView = presView;
    rec.lastAppliedFrame = targetFrame;
    rec.lastAppliedScale = scale;
    self.hostedScenes[bundleID] = rec;
}

- (void)updateFrame:(CGRect)targetFrame scale:(CGFloat)scale forBundleID:(NSString *)bundleID {
    HBHostedScene *rec = self.hostedScenes[bundleID];
    if (!rec || !rec.scene) return;
    CGFloat clamped = MIN(1.0, MAX(0.75, scale));
    if (fabs(rec.lastAppliedFrame.size.width - targetFrame.size.width) < 2.0 &&
        fabs(rec.lastAppliedFrame.size.height - targetFrame.size.height) < 2.0 &&
        fabs(rec.lastAppliedScale - clamped) < 0.01) return;

    rec.lastAppliedFrame = targetFrame;
    rec.lastAppliedScale = clamped;
    CGRect vf = CGRectMake(0, 0, floor(targetFrame.size.width / clamped), floor(targetFrame.size.height / clamped));
    [self applySceneSettings:rec.scene frame:vf displayConfig:[self resolvedCarDisplayConfig] foreground:YES];
    if (rec.hostedView) {
        rec.hostedView.transform = CGAffineTransformIdentity;
        rec.hostedView.bounds = vf;
        rec.hostedView.center = CGPointMake(targetFrame.size.width * 0.5, targetFrame.size.height * 0.5);
        rec.hostedView.transform = CGAffineTransformMakeScale(clamped, clamped);
    }
}

- (void)cleanupHostedRecord:(HBHostedScene *)rec suspend:(BOOL)suspend {
    if (!rec) return;
    if (rec.presenter) {
        if ([rec.presenter respondsToSelector:@selector(deactivate)]) [rec.presenter deactivate];
        if ([rec.presenter respondsToSelector:@selector(invalidate)]) [rec.presenter invalidate];
        rec.presenter = nil;
    } else if (rec.scene && [rec.scene respondsToSelector:@selector(hostManager)]) {
        [[rec.scene hostManager] disableHostingForRequester:[kHBPresenterPrefix stringByAppendingString:rec.bundleIdentifier ?: @""]];
    }
    [rec.hostedView removeFromSuperview];
    rec.hostedView = nil;

    if (suspend && rec.scene) {
        FBSDisplayConfiguration *mainCfg = nil;
        Class cls = objc_getClass("FBDisplayManager");
        if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
            FBDisplayManager *mgr = [cls sharedInstance];
            if ([mgr respondsToSelector:@selector(mainConfiguration)]) mainCfg = [mgr mainConfiguration];
        }
        CGRect mainBounds = mainCfg ? mainCfg.bounds : [UIScreen mainScreen].bounds;
        [self applySceneSettings:rec.scene frame:mainBounds displayConfig:mainCfg foreground:NO];
    }
}

- (void)detachAppWithBundleID:(NSString *)bundleID suspendProcess:(BOOL)suspend {
    HBHostedScene *rec = self.hostedScenes[bundleID];
    if (!rec) return;
    [self cleanupHostedRecord:rec suspend:suspend];
    [self.hostedScenes removeObjectForKey:bundleID];
}

- (void)handleLowMemoryKeepPrimaryBundleID:(nullable NSString *)primaryBundleID {
    for (NSString *bid in [self.hostedScenes.allKeys copy]) {
        if (primaryBundleID && [bid isEqualToString:primaryBundleID]) continue;
        [self detachAppWithBundleID:bid suspendProcess:YES];
    }
}

- (void)detachAllApps {
    for (NSString *bid in [self.hostedScenes.allKeys copy]) {
        [self detachAppWithBundleID:bid suspendProcess:YES];
    }
    [self.hostedScenes removeAllObjects];
}

@end
