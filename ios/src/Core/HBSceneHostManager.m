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

@implementation HBHostedScene
@end

@interface HBSceneHostManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, HBHostedScene *> *hostedScenes;
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *retainedTransactions;
@property (nonatomic, strong, nullable) FBSDisplayConfiguration *carDisplayConfig;
@property (nonatomic, assign) NSUInteger presenterSeq;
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
    CGRect virtualFrame = CGRectMake(0, 0, MAX(120.0, floor(cw / scale)), MAX(120.0, floor(ch / scale)));

    // QUAN TRỌNG: Giữ displayConfiguration ở mainConfiguration để mọi app iPhone (YouTube, Maps, Zalo, EQEverywhere...)
    // render trực tiếp 60 FPS vào UIWindowScene rồi chiếu qua UIScenePresentationManager sang màn hình CarPlay!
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
    rec.lastAppliedFrame = CGRectMake(0, 0, cw, ch);
    rec.lastAppliedScale = scale;
    self.hostedScenes[bundleID] = rec;

    // Nhắc lại frame sau 0.4s để app mới khởi động (như YouTube) khớp đúng khung chia đôi
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        HBHostedScene *cur = weakSelf.hostedScenes[bundleID];
        if (cur && cur.scene == scene) {
            HBUnblankDisplayServicesIfAvailable();
            [weakSelf applySceneSettings:scene frame:virtualFrame displayConfig:[weakSelf mainDisplayConfig] foreground:YES];
        }
    });

    return YES;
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
    CGRect vf = CGRectMake(0, 0, MAX(120.0, floor(targetFrame.size.width / clamped)), MAX(120.0, floor(targetFrame.size.height / clamped)));
    [self applySceneSettings:rec.scene frame:vf displayConfig:[self mainDisplayConfig] foreground:YES];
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
}

@end
