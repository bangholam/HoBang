#import "HBSceneHostManager.h"
#import "HBPreferences.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static NSString *const kHBPresenterPrefix = @"com.hobang.presenter.";

static void HBUnblankDisplayServicesIfAvailable(void) {
    static int (*fn)(int) = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fn = (int (*)(int))dlsym(RTLD_DEFAULT, "BKSDisplayServicesSetScreenBlanked");
    });
    if (fn) {
        fn(0);
    }
}

@interface HBHostedScene ()
@property (nonatomic, assign) CGRect lastVirtualFrame;
@end

@implementation HBHostedScene
@end

@interface HBSceneHostManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, HBHostedScene *> *hostedScenes;
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *retainedTransactions;
@property (nonatomic, strong, nullable) FBSDisplayConfiguration *carDisplayConfig;
@property (nonatomic, strong, nullable) NSTimer *keepAliveTimer;
@property (nonatomic, assign) NSUInteger presenterSeq;
@property (nonatomic, assign) BOOL scenesPaused;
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
        _retainedTransactions = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)isHostingBundleID:(nullable NSString *)bundleID {
    if (bundleID.length == 0) return NO;
    return self.hostedScenes[bundleID] != nil || self.retainedTransactions[bundleID] != nil;
}

- (void)updateCarDisplayConfiguration:(nullable FBSDisplayConfiguration *)displayConfig {
    _carDisplayConfig = displayConfig;
}

- (nullable FBSDisplayConfiguration *)mainDisplayConfig {
    @try {
        Class displayMgrClass = objc_getClass("FBDisplayManager");
        if (displayMgrClass && [displayMgrClass respondsToSelector:@selector(sharedInstance)]) {
            FBDisplayManager *mgr = [displayMgrClass sharedInstance];
            if ([mgr respondsToSelector:@selector(mainConfiguration)]) {
                FBSDisplayConfiguration *cfg = [mgr mainConfiguration];
                if (cfg) return cfg;
            }
        }
        UIScreen *mainScreen = [UIScreen mainScreen];
        if ([mainScreen respondsToSelector:@selector(displayConfiguration)]) {
            return [mainScreen displayConfiguration];
        }
    } @catch (NSException *e) {}
    return nil;
}

- (nullable FBScene *)findExistingSceneForBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) return nil;
    @try {
        // 1. Ưu tiên kiểm tra qua SBSceneManagerCoordinator -> sceneHandle nếu đang ở SpringBoard
        Class coordCls = objc_getClass("SBSceneManagerCoordinator");
        Class appCtrlCls = objc_getClass("SBApplicationController");
        if (coordCls && appCtrlCls &&
            [coordCls respondsToSelector:NSSelectorFromString(@"mainDisplaySceneManager")] &&
            [appCtrlCls respondsToSelector:NSSelectorFromString(@"sharedInstance")]) {
            id appCtrl = ((id (*)(id, SEL))objc_msgSend)(appCtrlCls, NSSelectorFromString(@"sharedInstance"));
            SEL appSel = NSSelectorFromString(@"applicationWithBundleIdentifier:");
            id sbApp = [appCtrl respondsToSelector:appSel] ? ((id (*)(id, SEL, id))objc_msgSend)(appCtrl, appSel, bundleID) : nil;
            id dsm = ((id (*)(id, SEL))objc_msgSend)(coordCls, NSSelectorFromString(@"mainDisplaySceneManager"));
            SEL idSel = NSSelectorFromString(@"_sceneIdentityForApplication:createPrimaryIfRequired:");
            if (sbApp && dsm && [dsm respondsToSelector:idSel]) {
                id sceneId = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(dsm, idSel, sbApp, NO);
                SEL existSel = NSSelectorFromString(@"existingSceneHandleForSceneIdentity:");
                if (sceneId && [dsm respondsToSelector:existSel]) {
                    id handle = ((id (*)(id, SEL, id))objc_msgSend)(dsm, existSel, sceneId);
                    SEL sceneIfSel = NSSelectorFromString(@"sceneIfExists");
                    if (handle && [handle respondsToSelector:sceneIfSel]) {
                        FBScene *sc = ((FBScene *(*)(id, SEL))objc_msgSend)(handle, sceneIfSel);
                        if (sc) return sc;
                    }
                }
            }
        }

        // 2. Quét toàn bộ FBSceneManager (hỗ trợ cả iOS 15-18 scenesPassingTest:/enumerateScenesWithBlock: lẫn iOS 13-14 scenes)
        Class sceneMgrClass = objc_getClass("FBSceneManager");
        if (!sceneMgrClass || ![sceneMgrClass respondsToSelector:@selector(sharedInstance)]) return nil;

        FBSceneManager *sceneManager = [sceneMgrClass sharedInstance];
        NSMutableArray<FBScene *> *allScenes = [NSMutableArray array];

        SEL passTestSel = NSSelectorFromString(@"scenesPassingTest:");
        SEL enumSel = NSSelectorFromString(@"enumerateScenesWithBlock:");
        if ([sceneManager respondsToSelector:passTestSel]) {
            NSSet *set = ((NSSet *(*)(id, SEL, BOOL (^)(id)))objc_msgSend)(sceneManager, passTestSel, ^BOOL(id sc) {
                return YES;
            });
            if (set) [allScenes addObjectsFromArray:set.allObjects];
        } else if ([sceneManager respondsToSelector:enumSel]) {
            ((void (*)(id, SEL, void (^)(id, BOOL *)))objc_msgSend)(sceneManager, enumSel, ^(id sc, BOOL *stop) {
                if (sc) [allScenes addObject:sc];
            });
        } else if ([sceneManager respondsToSelector:@selector(scenes)]) {
            NSSet *set = [sceneManager scenes];
            if (set) [allScenes addObjectsFromArray:set.allObjects];
        }

        FBScene *bestMatch = nil;
        for (FBScene *scene in allScenes) {
            NSString *procBundle = nil;
            if ([scene respondsToSelector:@selector(clientProcess)]) {
                id proc = [scene clientProcess];
                if (proc && [proc respondsToSelector:@selector(bundleIdentifier)]) {
                    procBundle = ((id (*)(id, SEL))objc_msgSend)(proc, @selector(bundleIdentifier));
                }
            }
            if (procBundle.length == 0 && [scene respondsToSelector:NSSelectorFromString(@"clientHandle")]) {
                id ch = ((id (*)(id, SEL))objc_msgSend)(scene, NSSelectorFromString(@"clientHandle"));
                if (ch && [ch respondsToSelector:NSSelectorFromString(@"bundleIdentifier")]) {
                    procBundle = ((id (*)(id, SEL))objc_msgSend)(ch, NSSelectorFromString(@"bundleIdentifier"));
                }
            }
            NSString *sid = [scene respondsToSelector:@selector(identifier)] ? (scene.identifier ?: @"") : @"";
            if ([procBundle isEqualToString:bundleID] || [sid containsString:bundleID]) {
                // Ưu tiên scene chính của ứng dụng (bỏ qua scene phụ của CarPlay / banner / overlay)
                if ([sid containsString:@"CarPlay"] || [sid containsString:@"Banner"]) {
                    if (!bestMatch) bestMatch = scene;
                    continue;
                }
                if ([sid containsString:@"default"] || [sid containsString:@"sceneID:"]) {
                    return scene;
                }
                bestMatch = scene;
            }
        }
        return bestMatch;
    } @catch (NSException *e) {
        NSLog(@"[HoBang] findExistingSceneForBundleID error: %@", e);
    }
    return nil;
}

- (void)triggerSpringBoardBackgroundLaunch:(NSString *)bundleID {
    @try {
        // Cách 1 (Chuẩn CarPlayEnable trên SpringBoard iOS 13-16): tạo SBApplicationSceneUpdateTransaction
        Class appCtrlCls = objc_getClass("SBApplicationController");
        Class coordCls = objc_getClass("SBSceneManagerCoordinator");
        Class reqCls = objc_getClass("SBApplicationSceneHandleRequest");
        Class entCls = objc_getClass("SBDeviceApplicationSceneEntity");
        Class avcCls = objc_getClass("SBAppViewController");

        if (appCtrlCls && coordCls && reqCls && entCls && avcCls) {
            id appCtrl = ((id (*)(id, SEL))objc_msgSend)(appCtrlCls, NSSelectorFromString(@"sharedInstance"));
            id sbApp = ((id (*)(id, SEL, id))objc_msgSend)(appCtrl, NSSelectorFromString(@"applicationWithBundleIdentifier:"), bundleID);
            id dsm = ((id (*)(id, SEL))objc_msgSend)(coordCls, NSSelectorFromString(@"mainDisplaySceneManager"));

            if (sbApp && dsm) {
                id mainIdentity = [dsm respondsToSelector:NSSelectorFromString(@"displayIdentity")]
                    ? ((id (*)(id, SEL))objc_msgSend)(dsm, NSSelectorFromString(@"displayIdentity"))
                    : nil;
                id sceneIdentity = [dsm respondsToSelector:NSSelectorFromString(@"_sceneIdentityForApplication:createPrimaryIfRequired:")]
                    ? ((id (*)(id, SEL, id, BOOL))objc_msgSend)(dsm, NSSelectorFromString(@"_sceneIdentityForApplication:createPrimaryIfRequired:"), sbApp, YES)
                    : nil;

                if (mainIdentity && sceneIdentity) {
                    id req = ((id (*)(id, SEL, id, id, id))objc_msgSend)(
                        reqCls,
                        NSSelectorFromString(@"defaultRequestForApplication:sceneIdentity:displayIdentity:"),
                        sbApp, sceneIdentity, mainIdentity
                    );
                    id handle = req ? ((id (*)(id, SEL, id))objc_msgSend)(dsm, NSSelectorFromString(@"fetchOrCreateApplicationSceneHandleForRequest:"), req) : nil;
                    id entity = handle ? ((id (*)(id, SEL, id))objc_msgSend)([entCls alloc], NSSelectorFromString(@"initWithApplicationSceneHandle:"), handle) : nil;
                    id avc = entity ? ((id (*)(id, SEL, id, id))objc_msgSend)([avcCls alloc], NSSelectorFromString(@"initWithIdentifier:andApplicationSceneEntity:"), bundleID, entity) : nil;
                    SEL txSel = NSSelectorFromString(@"_createSceneUpdateTransactionForApplicationSceneEntity:deliveringActions:");
                    if (avc && [avc respondsToSelector:txSel]) {
                        id tx = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(avc, txSel, entity, YES);
                        if (tx && [tx respondsToSelector:NSSelectorFromString(@"begin")]) {
                            self.retainedTransactions[bundleID] = tx;
                            __weak typeof(self) weakSelf = self;
                            if ([tx respondsToSelector:NSSelectorFromString(@"setCompletionBlock:")]) {
                                ((void (*)(id, SEL, id))objc_msgSend)(tx, NSSelectorFromString(@"setCompletionBlock:"), ^(BOOL didComplete) {
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        [weakSelf.retainedTransactions removeObjectForKey:bundleID];
                                    });
                                });
                            }
                            ((void (*)(id, SEL))objc_msgSend)(tx, NSSelectorFromString(@"begin"));
                            return;
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] SBAppViewController launch tx error: %@", e);
    }

    // Cách 2: FBApplicationProcessLaunchTransaction (nếu tồn tại)
    @try {
        Class launchTxCls = objc_getClass("FBApplicationProcessLaunchTransaction");
        SEL initBidSel = NSSelectorFromString(@"initWithApplicationBundleID:");
        if (launchTxCls && [launchTxCls instancesRespondToSelector:initBidSel]) {
            id tx = ((id (*)(id, SEL, id))objc_msgSend)([launchTxCls alloc], initBidSel, bundleID);
            if (tx && [tx respondsToSelector:NSSelectorFromString(@"begin")]) {
                self.retainedTransactions[bundleID] = tx;
                __weak typeof(self) weakSelf = self;
                if ([tx respondsToSelector:NSSelectorFromString(@"setCompletionBlock:")]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(tx, NSSelectorFromString(@"setCompletionBlock:"), ^(BOOL didComplete) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf.retainedTransactions removeObjectForKey:bundleID];
                        });
                    });
                }
                ((void (*)(id, SEL))objc_msgSend)(tx, NSSelectorFromString(@"begin"));
                return;
            }
        }
    } @catch (NSException *e) {}

    // Cách 3 (Fallback phổ quát): mở qua FBSSystemService KHÔNG truyền __ActivateSuspended=YES (để app tạo UI scene thật!)
    @try {
        Class sysClass = objc_getClass("FBSSystemService");
        if (sysClass && [sysClass respondsToSelector:@selector(sharedService)]) {
            FBSSystemService *svc = [sysClass sharedService];
            if ([svc respondsToSelector:@selector(openApplication:options:withResult:)]) {
                [svc openApplication:bundleID options:@{ @"__UnlockDevice": @NO } withResult:^(NSError *error) {
                    if (error) {
                        NSLog(@"[HoBang] FBSSystemService open %@ err: %@", bundleID, error);
                    }
                }];
                return;
            }
        }
    } @catch (NSException *e) {}

    @try {
        Class lsClass = objc_getClass("LSApplicationWorkspace");
        if (lsClass && [lsClass respondsToSelector:@selector(defaultWorkspace)]) {
            LSApplicationWorkspace *ws = [lsClass defaultWorkspace];
            if ([ws respondsToSelector:@selector(openApplicationWithBundleID:)]) {
                [ws openApplicationWithBundleID:bundleID];
            }
        }
    } @catch (NSException *e) {}
}

- (void)pollForScene:(NSString *)bundleID
            attempts:(NSInteger)remaining
              inView:(UIView *)containerView
               frame:(CGRect)targetFrame
               scale:(CGFloat)scale
          fallbackSent:(BOOL)fallbackSent
          completion:(void (^_Nullable)(BOOL success))completion {
    FBScene *scene = [self findExistingSceneForBundleID:bundleID];
    if (scene) {
        BOOL attached = [self attachScene:scene bundleID:bundleID inView:containerView frame:targetFrame scale:scale];
        if (completion) completion(attached);
        return;
    }

    if (remaining <= 0) {
        if (completion) completion(NO);
        return;
    }

    // Nếu sau ~0.75s vẫn chưa thấy scene (cách 1 chưa tạo xong), kích thêm FBSSystemService fallback
    BOOL sentNow = fallbackSent;
    if (!fallbackSent && remaining == 10) {
        sentNow = YES;
        @try {
            Class sysClass = objc_getClass("FBSSystemService");
            if (sysClass && [sysClass respondsToSelector:@selector(sharedService)]) {
                FBSSystemService *svc = [sysClass sharedService];
                if ([svc respondsToSelector:@selector(openApplication:options:withResult:)]) {
                    [svc openApplication:bundleID options:@{} withResult:nil];
                }
            }
        } @catch (NSException *e) {}
    }

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf pollForScene:bundleID
                      attempts:remaining - 1
                        inView:containerView
                         frame:targetFrame
                         scale:scale
                  fallbackSent:sentNow
                    completion:completion];
    });
}

- (CGFloat)effectiveScaleForContainerSize:(CGSize)size userScale:(CGFloat)userScale {
    CGFloat cw = MAX(120.0, size.width);
    CGFloat ch = MAX(120.0, size.height);
    // Tự động tính tỉ lệ ảo chuẩn kích thước iPhone để giao diện app (Google Maps, YouTube...)
    // KHÔNG bị phóng quá khổ hay cắt chữ trên màn hình CarPlay 800x480
    CGFloat minVW = (cw >= ch) ? 680.0 : 390.0;
    CGFloat minVH = (cw >= ch) ? 440.0 : 620.0;
    CGFloat autoFit = MIN(1.0, MIN(cw / minVW, ch / minVH));
    CGFloat u = MIN(1.25, MAX(0.65, userScale));
    return MAX(0.35, MIN(1.0, autoFit * u));
}

- (void)startKeepAliveTimerIfNeeded {
    // Chỉ bật timer giữ foreground khi đang hiển thị từ 2 ô trở lên và không ở trạng thái nghỉ
    if (self.keepAliveTimer || self.scenesPaused || self.hostedScenes.count < 2) return;
    __weak typeof(self) weakSelf = self;
    self.keepAliveTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf enforceAllHostedScenesForegroundAndAligned];
    }];
}

- (void)stopKeepAliveTimerIfIdle {
    if ((self.scenesPaused || self.hostedScenes.count < 2) && self.keepAliveTimer) {
        [self.keepAliveTimer invalidate];
        self.keepAliveTimer = nil;
    }
}

- (void)setAllScenesPaused:(BOOL)paused {
    if (self.scenesPaused == paused) return;
    self.scenesPaused = paused;
    if (paused) {
        [self stopKeepAliveTimerIfIdle];
        FBSDisplayConfiguration *mainCfg = [self mainDisplayConfig];
        for (HBHostedScene *rec in [self.hostedScenes.allValues copy]) {
            if (!rec.scene) continue;
            CGRect vf = (rec.lastVirtualFrame.size.width >= 100.0) ? rec.lastVirtualFrame : (mainCfg ? mainCfg.bounds : [UIScreen mainScreen].bounds);
            [self applySceneSettings:rec.scene frame:vf displayConfig:mainCfg foreground:NO];
        }
    } else {
        [self enforceAllHostedScenesForegroundAndAligned];
        [self startKeepAliveTimerIfNeeded];
    }
}

- (void)enforceAllHostedScenesForegroundAndAligned {
    if (self.scenesPaused || self.hostedScenes.count == 0) {
        [self stopKeepAliveTimerIfIdle];
        return;
    }
    HBUnblankDisplayServicesIfAvailable();
    FBSDisplayConfiguration *mainCfg = [self mainDisplayConfig];
    for (HBHostedScene *rec in [self.hostedScenes.allValues copy]) {
        if (!rec.scene) continue;
        @try {
            FBSSceneSettings *cur = rec.scene.settings;
            CGRect targetVF = rec.lastVirtualFrame;
            if (targetVF.size.width < 100.0 || targetVF.size.height < 100.0) continue;
            BOOL needsUpdate = NO;
            if (!cur.isForeground || cur.isBackgrounded) needsUpdate = YES;
            if (fabs(cur.frame.size.width - targetVF.size.width) > 4.0 ||
                fabs(cur.frame.size.height - targetVF.size.height) > 4.0) {
                needsUpdate = YES;
            }
            if (needsUpdate) {
                [self applySceneSettings:rec.scene frame:targetVF displayConfig:mainCfg foreground:YES];
            }
            if (rec.hostedView && rec.hostedView.superview) {
                [self alignHostedView:rec.hostedView virtualFrame:targetVF containerSize:rec.hostedView.superview.bounds.size];
            }
        } @catch (NSException *e) {}
    }
}

- (void)alignHostedView:(UIView *)presView virtualFrame:(CGRect)vf containerSize:(CGSize)cSize {
    if (!presView || cSize.width < 10.0 || cSize.height < 10.0 || vf.size.width < 10.0 || vf.size.height < 10.0) return;
    CGFloat sx = cSize.width / vf.size.width;
    CGFloat sy = cSize.height / vf.size.height;
    presView.transform = CGAffineTransformIdentity;
    presView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    presView.bounds = CGRectMake(0, 0, vf.size.width, vf.size.height);
    presView.center = CGPointMake(cSize.width * 0.5, cSize.height * 0.5);
    presView.transform = CGAffineTransformMakeScale(sx, sy);
    presView.userInteractionEnabled = YES;
}

- (void)applySceneSettings:(FBScene *)scene
                     frame:(CGRect)frame
             displayConfig:(nullable FBSDisplayConfiguration *)displayConfig
                foreground:(BOOL)foreground {
    if (!scene) return;
    CGRect norm = CGRectMake(0, 0, MAX(120.0, floor(frame.size.width)), MAX(120.0, floor(frame.size.height)));

    void (^mutate)(FBSMutableSceneSettings *) = ^(FBSMutableSceneSettings *settings) {
        if (!settings) return;
        @try {
            // QUAN TRỌNG: Luôn giữ interfaceOrientation = Portrait (1) trên mainDisplayConfig
            // để FrontBoard KHÔNG hoán đổi trục ngang/dọc hay làm lệch tọa độ cảm ứng của app!
            if ([settings respondsToSelector:@selector(setFrame:)]) settings.frame = norm;
            if ([settings respondsToSelector:@selector(setInterfaceOrientation:)]) settings.interfaceOrientation = UIInterfaceOrientationPortrait;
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
                SEL upDownSel = NSSelectorFromString(@"setSafeAreaInsetsPortraitUpsideDown:");
                if ([appS respondsToSelector:upDownSel]) {
                    ((void (*)(id, SEL, UIEdgeInsets))objc_msgSend)(appS, upDownSel, UIEdgeInsetsZero);
                }
                SEL periphSel = NSSelectorFromString(@"setPeripheryInsets:");
                if ([appS respondsToSelector:periphSel]) {
                    ((void (*)(id, SEL, UIEdgeInsets))objc_msgSend)(appS, periphSel, UIEdgeInsetsZero);
                }
                SEL sbAvoidSel = NSSelectorFromString(@"setStatusBarAvoidanceFrame:");
                if ([appS respondsToSelector:sbAvoidSel]) {
                    ((void (*)(id, SEL, CGRect))objc_msgSend)(appS, sbAvoidSel, CGRectZero);
                }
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

    HBUnblankDisplayServicesIfAvailable();

    CGFloat clampedScale = MIN(1.0, MAX(0.75, scale));
    NSInteger maxLive = [HBPreferences sharedInstance].effectiveMaxActivePanes;
    if (!self.hostedScenes[bundleID] && (NSInteger)self.hostedScenes.count >= maxLive) {
        NSString *oldest = self.hostedScenes.allKeys.firstObject;
        if (oldest && ![oldest isEqualToString:bundleID]) {
            [self detachAppWithBundleID:oldest suspendProcess:YES];
        }
    }

    FBScene *existing = [self findExistingSceneForBundleID:bundleID];
    if (existing) {
        BOOL ok = [self attachScene:existing bundleID:bundleID inView:containerView frame:targetFrame scale:clampedScale];
        if (completion) completion(ok);
        return;
    }

    [self triggerSpringBoardBackgroundLaunch:bundleID];
    [self pollForScene:bundleID
              attempts:14
                inView:containerView
                 frame:targetFrame
                 scale:clampedScale
          fallbackSent:NO
            completion:completion];
}

- (BOOL)attachScene:(FBScene *)scene
           bundleID:(NSString *)bundleID
             inView:(UIView *)containerView
              frame:(CGRect)targetFrame
              scale:(CGFloat)scale {
    if (!scene || !containerView) return NO;

    HBUnblankDisplayServicesIfAvailable();

    HBHostedScene *existing = self.hostedScenes[bundleID];
    if (existing) [self cleanupHostedRecord:existing suspend:NO];

    CGFloat cw = containerView.bounds.size.width > 1.0 ? containerView.bounds.size.width : targetFrame.size.width;
    CGFloat ch = containerView.bounds.size.height > 1.0 ? containerView.bounds.size.height : targetFrame.size.height;
    CGFloat effScale = [self effectiveScaleForContainerSize:CGSizeMake(cw, ch) userScale:scale];
    CGRect virtualFrame = CGRectMake(0, 0, MAX(320.0, floor(cw / effScale)), MAX(320.0, floor(ch / effScale)));

    // QUAN TRỌNG: Giữ displayConfiguration ở mainConfiguration để mọi app iPhone (YouTube, Maps, Zalo, EQEverywhere...)
    // render trực tiếp 60 FPS vào UIWindowScene rồi tự căn khít vào ô trên màn hình CarPlay!
    FBSDisplayConfiguration *mainCfg = [self mainDisplayConfig];
    [self applySceneSettings:scene frame:virtualFrame displayConfig:mainCfg foreground:YES];

    UIView *presView = nil;
    id<UIScenePresenter> presenter = nil;
    self.presenterSeq += 1;
    NSString *reqID = [NSString stringWithFormat:@"%@%@.%lu", kHBPresenterPrefix, bundleID, (unsigned long)self.presenterSeq];

    @try {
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
    } @catch (NSException *e) {
        NSLog(@"[HoBang] uiPresentationManager error: %@", e);
    }

    if (!presView && [scene respondsToSelector:@selector(hostManager)]) {
        @try {
            FBSceneHostManager *hm = [scene hostManager];
            if ([hm respondsToSelector:@selector(hostViewForRequester:enableAndOrderFront:)]) {
                presView = [hm hostViewForRequester:reqID enableAndOrderFront:YES];
            }
        } @catch (NSException *e) {}
    }
    if (!presView) return NO;

    for (UIView *sub in containerView.subviews) [sub removeFromSuperview];
    containerView.clipsToBounds = YES;
    [self alignHostedView:presView virtualFrame:virtualFrame containerSize:CGSizeMake(cw, ch)];
    [containerView addSubview:presView];

    HBHostedScene *rec = [[HBHostedScene alloc] init];
    rec.bundleIdentifier = bundleID;
    rec.sceneIdentifier = scene.identifier;
    rec.scene = scene;
    rec.presenter = presenter;
    rec.hostedView = presView;
    rec.lastAppliedFrame = CGRectMake(0, 0, cw, ch);
    rec.lastAppliedScale = scale;
    rec.lastVirtualFrame = virtualFrame;
    self.hostedScenes[bundleID] = rec;

    [self startKeepAliveTimerIfNeeded];

    // Nhắc lại frame sau 0.35s và giữ các ô khác vẫn foreground
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf enforceAllHostedScenesForegroundAndAligned];
    });

    return YES;
}

- (void)updateFrame:(CGRect)targetFrame scale:(CGFloat)scale forBundleID:(NSString *)bundleID {
    HBHostedScene *rec = self.hostedScenes[bundleID];
    if (!rec || !rec.scene) return;
    CGFloat clampedUser = MIN(1.25, MAX(0.65, scale));
    if (fabs(rec.lastAppliedFrame.size.width - targetFrame.size.width) < 2.0 &&
        fabs(rec.lastAppliedFrame.size.height - targetFrame.size.height) < 2.0 &&
        fabs(rec.lastAppliedScale - clampedUser) < 0.01) return;

    rec.lastAppliedFrame = targetFrame;
    rec.lastAppliedScale = clampedUser;
    CGFloat effScale = [self effectiveScaleForContainerSize:targetFrame.size userScale:clampedUser];
    CGRect vf = CGRectMake(0, 0, MAX(320.0, floor(targetFrame.size.width / effScale)), MAX(320.0, floor(targetFrame.size.height / effScale)));
    rec.lastVirtualFrame = vf;
    [self applySceneSettings:rec.scene frame:vf displayConfig:[self mainDisplayConfig] foreground:YES];
    if (rec.hostedView) {
        [self alignHostedView:rec.hostedView virtualFrame:vf containerSize:targetFrame.size];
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
        FBSDisplayConfiguration *mainCfg = [self mainDisplayConfig];
        CGRect mainBounds = mainCfg ? mainCfg.bounds : [UIScreen mainScreen].bounds;
        [self applySceneSettings:rec.scene frame:mainBounds displayConfig:mainCfg foreground:NO];
    }
}

- (void)detachAppWithBundleID:(NSString *)bundleID suspendProcess:(BOOL)suspend {
    HBHostedScene *rec = self.hostedScenes[bundleID];
    if (!rec) return;
    [self cleanupHostedRecord:rec suspend:suspend];
    [self.hostedScenes removeObjectForKey:bundleID];
    [self stopKeepAliveTimerIfIdle];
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
    [self.retainedTransactions removeAllObjects];
    [self stopKeepAliveTimerIfIdle];
}

@end
