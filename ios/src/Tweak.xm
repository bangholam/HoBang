#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <string.h>
#import "HBTypes.h"
#import "HoBangPrivateHeaders.h"
#import "Core/HBPreferences.h"
#import "Core/HBSceneHostManager.h"
#import "UI/HBDashboardController.h"

@interface HBCarPlayMonitor : NSObject
@property (nonatomic, assign) BOOL started;
+ (instancetype)sharedInstance;
- (void)startMonitoringInSpringBoard;
@end

static void HBToggleDashboardCallback(CFNotificationCenterRef center,
                                      void *observer,
                                      CFStringRef name,
                                      const void *object,
                                      CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [[HBDashboardController sharedInstance] toggleOverlayVisibility];
        } @catch (NSException *e) {
            NSLog(@"[HoBang] toggle error: %@", e);
        }
    });
}

@implementation HBCarPlayMonitor

+ (instancetype)sharedInstance {
    static HBCarPlayMonitor *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[HBCarPlayMonitor alloc] init];
    });
    return instance;
}

- (BOOL)isCarPlayDisplayConfig:(FBSDisplayConfiguration *)cfg {
    if (!cfg) return NO;
    @try {
        if (cfg.identity && [cfg.identity respondsToSelector:@selector(isCarDisplay)] && cfg.identity.isCarDisplay) {
            return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

- (BOOL)isCarPlayScreen:(UIScreen *)screen {
    if (!screen || screen == [UIScreen mainScreen]) return NO;
    @try {
        if ([screen respondsToSelector:@selector(_isCarScreen)] && [screen _isCarScreen]) return YES;
        if ([screen respondsToSelector:@selector(displayConfiguration)]) {
            return [self isCarPlayDisplayConfig:[screen displayConfiguration]];
        }
    } @catch (NSException *e) {}
    return NO;
}

- (nullable FBSDisplayConfiguration *)findActiveCarDisplayConfigOutScreen:(UIScreen * __autoreleasing *)outScreen {
    @try {
        // 1. FBDisplayManager.sharedInstance.connectedConfigurations (chính xác nhất trong SpringBoard)
        Class dmCls = objc_getClass("FBDisplayManager");
        if (dmCls && [dmCls respondsToSelector:@selector(sharedInstance)]) {
            FBDisplayManager *dm = [dmCls sharedInstance];
            if ([dm respondsToSelector:@selector(connectedConfigurations)]) {
                for (FBSDisplayConfiguration *cfg in [dm connectedConfigurations]) {
                    if ([self isCarPlayDisplayConfig:cfg]) {
                        for (UIScreen *sc in [UIScreen screens]) {
                            if ([self isCarPlayScreen:sc]) {
                                if (outScreen) *outScreen = sc;
                                break;
                            }
                        }
                        return cfg;
                    }
                }
            }
        }

        // 2. UIScreen screens
        for (UIScreen *sc in [UIScreen screens]) {
            if ([self isCarPlayScreen:sc]) {
                if (outScreen) *outScreen = sc;
                if ([sc respondsToSelector:@selector(displayConfiguration)]) {
                    return [sc displayConfiguration];
                }
            }
        }

        // 3. AVExternalDevice + CADisplay fallback (chuẩn CarPlayEnable)
        Class avCls = objc_getClass("AVExternalDevice");
        Class caDispCls = objc_getClass("CADisplay");
        Class fbsCfgCls = objc_getClass("FBSDisplayConfiguration");
        if (avCls && caDispCls && fbsCfgCls &&
            [avCls respondsToSelector:NSSelectorFromString(@"currentCarPlayExternalDevice")]) {
            id carDev = ((id (*)(id, SEL))objc_msgSend)(avCls, NSSelectorFromString(@"currentCarPlayExternalDevice"));
            if (carDev && [carDev respondsToSelector:NSSelectorFromString(@"screenIDs")]) {
                NSArray *ids = ((id (*)(id, SEL))objc_msgSend)(carDev, NSSelectorFromString(@"screenIDs"));
                NSString *targetID = ids.firstObject;
                if (targetID.length > 0 && [caDispCls respondsToSelector:NSSelectorFromString(@"displays")]) {
                    NSArray *displays = ((id (*)(id, SEL))objc_msgSend)(caDispCls, NSSelectorFromString(@"displays"));
                    for (id disp in displays) {
                        NSString *uid = [disp respondsToSelector:NSSelectorFromString(@"uniqueId")]
                            ? ((id (*)(id, SEL))objc_msgSend)(disp, NSSelectorFromString(@"uniqueId"))
                            : nil;
                        if ([uid isEqualToString:targetID]) {
                            SEL initSel = NSSelectorFromString(@"initWithCADisplay:isMainDisplay:");
                            if ([fbsCfgCls instancesRespondToSelector:initSel]) {
                                return ((FBSDisplayConfiguration *(*)(id, SEL, id, BOOL))objc_msgSend)([fbsCfgCls alloc], initSel, disp, NO);
                            }
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] findActiveCarDisplayConfig error: %@", e);
    }
    return nil;
}

- (void)startMonitoringInSpringBoard {
    if (self.started) return;
    self.started = YES;

    @try {
        [HBPreferences sharedInstance];

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(onScreenDidConnect:) name:UIScreenDidConnectNotification object:nil];
        [nc addObserver:self selector:@selector(onScreenDidDisconnect:) name:UIScreenDidDisconnectNotification object:nil];
        [nc addObserver:self selector:@selector(onMemoryWarning:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
        [nc addObserver:self selector:@selector(onCarPlayConnectionNotification:) name:@"CarPlayIsConnectedDidChange" object:nil];

        // Đăng ký trực tiếp FBDisplayManager observer để nhận sự kiện cắm/rút CarPlay tức thì trong SpringBoard
        Class dmCls = objc_getClass("FBDisplayManager");
        if (dmCls && [dmCls respondsToSelector:@selector(sharedInstance)]) {
            id dm = [dmCls sharedInstance];
            if ([dm respondsToSelector:NSSelectorFromString(@"addObserver:")]) {
                ((void (*)(id, SEL, id))objc_msgSend)(dm, NSSelectorFromString(@"addObserver:"), self);
            }
        }

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self,
            HBToggleDashboardCallback,
            (__bridge CFStringRef)kHBToggleDashboardNotification,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkAndAttachIfConnected];
        });
    } @catch (NSException *e) {
        NSLog(@"[HoBang] startMonitoringInSpringBoard error: %@", e);
    }
}

- (void)checkAndAttachIfConnected {
    @try {
        if (![HBPreferences sharedInstance].enabled) return;
        UIScreen *carScreen = nil;
        FBSDisplayConfiguration *cfg = [self findActiveCarDisplayConfigOutScreen:&carScreen];
        if (cfg || carScreen) {
            [[HBDashboardController sharedInstance] attachToCarDisplayConfig:cfg carScreen:carScreen];
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] checkAndAttachIfConnected error: %@", e);
    }
}

// FBDisplayManager / FBSDisplayObserving callbacks
- (void)displayMonitor:(id)monitor didConnectIdentity:(FBSDisplayIdentity *)identity withConfiguration:(FBSDisplayConfiguration *)configuration {
    if ([self isCarPlayDisplayConfig:configuration]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkAndAttachIfConnected];
        });
    }
}

- (void)displayMonitor:(id)monitor willDisconnectIdentity:(FBSDisplayIdentity *)identity {
    if (identity && [identity respondsToSelector:@selector(isCarDisplay)] && identity.isCarDisplay) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                [[HBDashboardController sharedInstance] detachFromCarScreen];
            } @catch (NSException *e) {}
        });
    }
}

- (void)onCarPlayConnectionNotification:(NSNotification *)note {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIScreen *sc = nil;
        FBSDisplayConfiguration *cfg = [self findActiveCarDisplayConfigOutScreen:&sc];
        if (cfg || sc) {
            [[HBDashboardController sharedInstance] attachToCarDisplayConfig:cfg carScreen:sc];
        } else {
            [[HBDashboardController sharedInstance] detachFromCarScreen];
        }
    });
}

- (void)onScreenDidConnect:(NSNotification *)note {
    UIScreen *screen = [note.object isKindOfClass:[UIScreen class]] ? (UIScreen *)note.object : nil;
    if ([self isCarPlayScreen:screen]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkAndAttachIfConnected];
        });
    }
}

- (void)onScreenDidDisconnect:(NSNotification *)note {
    UIScreen *screen = [note.object isKindOfClass:[UIScreen class]] ? (UIScreen *)note.object : nil;
    if ([self isCarPlayScreen:screen]) {
        @try {
            [[HBDashboardController sharedInstance] detachFromCarScreen];
        } @catch (NSException *e) {}
    }
}

- (void)onMemoryWarning:(NSNotification *)note {
    @try {
        [[HBDashboardController sharedInstance] handleMemoryWarning];
    } @catch (NSException *e) {}
}

@end

#pragma mark - SpringBoard Lock Keep-Alive Hook (giữ app YouTube/Maps chạy mượt khi khóa màn iPhone)

%group SpringBoardLockHooks

%hook SBSuspendedUnderLockManager

- (BOOL)_shouldBeBackgroundUnderLockForScene:(id)scene withSettings:(id)settings {
    BOOL shouldBackground = %orig;
    if (shouldBackground && scene) {
        @try {
            NSString *bid = nil;
            if ([scene respondsToSelector:@selector(clientProcess)]) {
                id proc = ((id (*)(id, SEL))objc_msgSend)(scene, @selector(clientProcess));
                if ([proc respondsToSelector:@selector(bundleIdentifier)]) {
                    bid = ((id (*)(id, SEL))objc_msgSend)(proc, @selector(bundleIdentifier));
                }
            }
            if (bid.length > 0 && [[HBSceneHostManager sharedInstance] isHostingBundleID:bid]) {
                return NO;
            }
        } @catch (NSException *e) {}
    }
    return shouldBackground;
}

%end

%end

#pragma mark - CarPlay Policy & App Declaration Hooks (trong com.apple.CarPlayApp)

static void HBApplyCarBridgePolicy(CRCarPlayAppPolicy *policy) {
    if (!policy) return;
    if ([policy respondsToSelector:@selector(setCarPlaySupported:)]) policy.carPlaySupported = YES;
    if ([policy respondsToSelector:@selector(setCanDisplayOnCarScreen:)]) policy.canDisplayOnCarScreen = YES;
    if ([policy respondsToSelector:@selector(setShowsNotifications:)]) policy.showsNotifications = YES;
    if ([policy respondsToSelector:@selector(setBadgesAppIcon:)]) policy.badgesAppIcon = YES;
    if ([policy respondsToSelector:@selector(setLaunchUsingSiri:)]) policy.launchUsingSiri = NO;
}

static void HBInjectCarPlayDeclarationsIntoAppLibrary(id appLibrary) {
    if (!appLibrary) return;
    @try {
        HBPreferences *prefs = [HBPreferences sharedInstance];
        if (!prefs.enabled) return;

        SEL allSel = NSSelectorFromString(@"allInstalledApplications");
        if (![appLibrary respondsToSelector:allSel]) return;
        NSArray *apps = ((id (*)(id, SEL))objc_msgSend)(appLibrary, allSel);
        Class declCls = objc_getClass("CRCarPlayAppDeclaration");
        if (!declCls) return;

        for (id appInfo in apps) {
            @try {
                Ivar declIvar = class_getInstanceVariable([appInfo class], "_carPlayDeclaration");
                if (!declIvar) continue;
                id existingDecl = object_getIvar(appInfo, declIvar);
                if (existingDecl != nil) continue;

                NSString *bid = [appInfo respondsToSelector:@selector(bundleIdentifier)]
                    ? ((id (*)(id, SEL))objc_msgSend)(appInfo, @selector(bundleIdentifier))
                    : nil;
                if (bid.length == 0 || ![prefs isAppEnabledForCarPlay:bid]) continue;

                id decl = [[declCls alloc] init];
                if ([decl respondsToSelector:NSSelectorFromString(@"setSupportsTemplates:")]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(decl, NSSelectorFromString(@"setSupportsTemplates:"), NO);
                }
                if ([decl respondsToSelector:NSSelectorFromString(@"setSupportsMaps:")]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(decl, NSSelectorFromString(@"setSupportsMaps:"), YES);
                }
                if ([decl respondsToSelector:NSSelectorFromString(@"setBundleIdentifier:")]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(decl, NSSelectorFromString(@"setBundleIdentifier:"), bid);
                }
                if ([appInfo respondsToSelector:NSSelectorFromString(@"bundleURL")] &&
                    [decl respondsToSelector:NSSelectorFromString(@"setBundlePath:")]) {
                    id url = ((id (*)(id, SEL))objc_msgSend)(appInfo, NSSelectorFromString(@"bundleURL"));
                    if (url) ((void (*)(id, SEL, id))objc_msgSend)(decl, NSSelectorFromString(@"setBundlePath:"), url);
                }
                object_setIvar(appInfo, declIvar, decl);
            } @catch (NSException *inner) {}
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] inject decl error: %@", e);
    }
}

%group CarPlayPolicyHooks

%hook CRCarPlayAppPolicyEvaluator

- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration {
    CRCarPlayAppPolicy *policy = %orig;
    @try {
        HBPreferences *prefs = [HBPreferences sharedInstance];
        if (!prefs.enabled || !declaration || !policy) return policy;

        NSString *bid = [declaration respondsToSelector:@selector(bundleIdentifier)] ? declaration.bundleIdentifier : nil;
        if (bid.length > 0 && [prefs isAppEnabledForCarPlay:bid]) {
            HBApplyCarBridgePolicy(policy);
        }
    } @catch (NSException *e) {}
    return policy;
}

- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration inVehicleWithCertificateSerial:(NSData *)serial {
    CRCarPlayAppPolicy *policy = %orig;
    @try {
        HBPreferences *prefs = [HBPreferences sharedInstance];
        if (!prefs.enabled || !declaration || !policy) return policy;

        NSString *bid = [declaration respondsToSelector:@selector(bundleIdentifier)] ? declaration.bundleIdentifier : nil;
        if (bid.length > 0 && [prefs isAppEnabledForCarPlay:bid]) {
            HBApplyCarBridgePolicy(policy);
        }
    } @catch (NSException *e) {}
    return policy;
}

%end

%end

%group CarPlayAppHooks

%hook CARApplication

+ (id)_newApplicationLibrary {
    id lib = %orig;
    HBInjectCarPlayDeclarationsIntoAppLibrary(lib);
    return lib;
}

%end

%end

#pragma mark - Navigation App CarPlay Lockout Bypass (Google Maps, Waze, Vietmap dẫn đường trực tiếp trên ô chia màn hình)

static BOOL HBNavBypassShouldActivate(void) {
    // Đọc nhẹ trạng thái bật HoBang nếu sandbox cho phép; mặc định YES để Google Maps luôn dẫn đường trực tiếp trên màn hình chia
    @try {
        NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.hobang.carplay.prefs.plist"];
        if (dict && dict[kHBPrefEnabled] != nil) {
            return [dict[kHBPrefEnabled] boolValue];
        }
    } @catch (NSException *e) {}
    return YES;
}

static void HBNoOpCarPlayDelegate2(id self, SEL _cmd, id a, id b) {
    (void)self; (void)_cmd; (void)a; (void)b;
}

static void HBNoOpCarPlayDelegate3(id self, SEL _cmd, id a, id b, id c) {
    (void)self; (void)_cmd; (void)a; (void)b; (void)c;
}

static void HBNeutralizeCarPlaySceneDelegatesInNavApp(void) {
    if (!HBNavBypassShouldActivate()) return;
    static NSMutableSet<NSString *> *patchedKeys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        patchedKeys = [NSMutableSet set];
    });

    // Vô hiệu hóa ĐÚNG các callback công khai của CarPlay SDK (KHÔNG đụng UIApplication/UIWindowScene -> KHÔNG bao giờ đen màn!)
    SEL sel2A = NSSelectorFromString(@"templateApplicationScene:didConnectInterfaceController:");
    SEL sel3A = NSSelectorFromString(@"templateApplicationScene:didConnectInterfaceController:toWindow:");
    SEL sel3B = NSSelectorFromString(@"templateApplicationDashboardScene:didConnectDashboardController:toWindow:");
    SEL sel3C = NSSelectorFromString(@"application:didConnectCarInterfaceController:toWindow:");

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;

    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        const char *cname = class_getName(cls);
        if (!cname) continue;
        // Bỏ qua các lớp hệ thống UIKit/CarPlay nội bộ để không ảnh hưởng vòng đời scene của hệ điều hành
        if (strncmp(cname, "UI", 2) == 0 || strncmp(cname, "_UI", 3) == 0 ||
            strncmp(cname, "CP", 2) == 0 || strncmp(cname, "_CP", 3) == 0 ||
            strncmp(cname, "FB", 2) == 0 || strncmp(cname, "NS", 2) == 0) {
            continue;
        }
        SEL sels2[] = { sel2A };
        for (size_t k = 0; k < sizeof(sels2) / sizeof(SEL); k++) {
            Method m = class_getInstanceMethod(cls, sels2[k]);
            if (m && method_getImplementation(m) != (IMP)HBNoOpCarPlayDelegate2) {
                NSString *key = [NSString stringWithFormat:@"%s:%@", cname, NSStringFromSelector(sels2[k])];
                if (![patchedKeys containsObject:key]) {
                    [patchedKeys addObject:key];
                    method_setImplementation(m, (IMP)HBNoOpCarPlayDelegate2);
                }
            }
        }
        SEL sels3[] = { sel3A, sel3B, sel3C };
        for (size_t k = 0; k < sizeof(sels3) / sizeof(SEL); k++) {
            Method m = class_getInstanceMethod(cls, sels3[k]);
            if (m && method_getImplementation(m) != (IMP)HBNoOpCarPlayDelegate3) {
                NSString *key = [NSString stringWithFormat:@"%s:%@", cname, NSStringFromSelector(sels3[k])];
                if (![patchedKeys containsObject:key]) {
                    [patchedKeys addObject:key];
                    method_setImplementation(m, (IMP)HBNoOpCarPlayDelegate3);
                }
            }
        }
    }
    free(classes);
}

%group NavAppCoreHooks

%hook UIScreen

+ (NSArray<UIScreen *> *)screens {
    NSArray<UIScreen *> *orig = %orig;
    if (!HBNavBypassShouldActivate() || orig.count <= 1) return orig;
    NSMutableArray<UIScreen *> *filtered = [NSMutableArray arrayWithCapacity:orig.count];
    for (UIScreen *sc in orig) {
        BOOL isCar = NO;
        @try {
            if ([sc respondsToSelector:@selector(_isCarScreen)] && [sc _isCarScreen]) isCar = YES;
        } @catch (NSException *e) {}
        if (!isCar) [filtered addObject:sc];
    }
    return filtered.count > 0 ? filtered : orig;
}

%end

%end

%group NavAppAVExternalHooks

%hook AVExternalDevice

+ (id)currentCarPlayExternalDevice {
    if (HBNavBypassShouldActivate()) return nil;
    return %orig;
}

%end

%end

%group NavAppCARSessionHooks

%hook CARSessionStatus

- (id)currentSession {
    if (HBNavBypassShouldActivate()) return nil;
    return %orig;
}

- (void)setSessionObserver:(id)observer {
    if (HBNavBypassShouldActivate()) {
        %orig(nil);
        return;
    }
    %orig;
}

- (void)addSessionObserver:(id)observer {
    if (HBNavBypassShouldActivate()) return;
    %orig;
}

%end

%end

// Kiến trúc chuẩn CarPlayEnable:
// - SpringBoard: chạy giao diện chia màn hình HoBang (UIRootSceneWindow) + FBApplicationUpdateScenesTransaction chạy ngầm hoàn toàn!
// - CarPlayApp: chỉ mở khóa danh sách app CarPlay (không tạo cửa sổ chồng chéo).
// - Google Maps / Waze / Vietmap: vô hiệu hóa riêng CarPlay delegate & CARSessionStatus -> dẫn đường 3D trực tiếp không bao giờ đen màn!
%ctor {
    @autoreleasepool {
        @try {
            NSString *bid = [NSBundle mainBundle].bundleIdentifier;
            if (!bid) return;

            BOOL isCarPlayApp = [bid isEqualToString:@"com.apple.CarPlayApp"];
            BOOL isSpringBoard = [bid isEqualToString:@"com.apple.springboard"];
            BOOL isNavApp = [bid isEqualToString:@"com.google.Maps"] ||
                            [bid isEqualToString:@"com.waze.iphone"] ||
                            [bid isEqualToString:@"vn.vietmap.live"] ||
                            [bid isEqualToString:@"com.vietmap.live"] ||
                            [bid isEqualToString:@"com.vietmap.s2"];

            if (isCarPlayApp) {
                if (objc_getClass("CRCarPlayAppPolicyEvaluator")) {
                    %init(CarPlayPolicyHooks);
                }
                if (objc_getClass("CARApplication")) {
                    %init(CarPlayAppHooks);
                }
            } else if (isNavApp) {
                dlopen("/System/Library/Frameworks/CarPlay.framework/CarPlay", RTLD_LAZY);
                dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY);
                %init(NavAppCoreHooks);
                if (objc_getClass("AVExternalDevice")) {
                    %init(NavAppAVExternalHooks);
                }
                if (objc_getClass("CARSessionStatus")) {
                    %init(NavAppCARSessionHooks);
                }
                HBNeutralizeCarPlaySceneDelegatesInNavApp();
                [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidFinishLaunchingNotification
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                HBNeutralizeCarPlaySceneDelegatesInNavApp();
                            }];
            } else if (isSpringBoard) {
                if (objc_getClass("SBSuspendedUnderLockManager")) {
                    %init(SpringBoardLockHooks);
                }
                [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidFinishLaunchingNotification
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                    [[HBCarPlayMonitor sharedInstance] startMonitoringInSpringBoard];
                                });
                            }];
            }
        } @catch (NSException *e) {
            NSLog(@"[HoBang] ctor exception: %@", e);
        }
    }
}
