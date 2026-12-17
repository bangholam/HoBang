#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "HBTypes.h"
#import "HoBangPrivateHeaders.h"
#import "Core/HBPreferences.h"
#import "UI/HBDashboardController.h"

@interface HBCarPlayMonitor : NSObject
@property (nonatomic, assign) BOOL started;
@property (nonatomic, assign) BOOL runningInCarPlayApp;
+ (instancetype)sharedInstance;
- (void)startMonitoringInCarPlayApp:(BOOL)inCarPlayApp;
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

- (BOOL)isCarPlayScreen:(UIScreen *)screen {
    if (!screen) return NO;
    @try {
        if ([screen respondsToSelector:@selector(_isCarScreen)] && [screen _isCarScreen]) return YES;
        if ([screen respondsToSelector:@selector(displayConfiguration)]) {
            FBSDisplayConfiguration *cfg = [screen displayConfiguration];
            if (cfg && cfg.identity && [cfg.identity respondsToSelector:@selector(isCarDisplay)] && cfg.identity.isCarDisplay) {
                return YES;
            }
        }
        // Trong tiến trình com.apple.CarPlayApp, màn hình không phải mainScreen (hoặc mọi screen nếu là CarPlayApp) đều thuộc màn xe
        if (self.runningInCarPlayApp) {
            if (screen != [UIScreen mainScreen]) return YES;
        }
    } @catch (NSException *e) {
        return NO;
    }
    return NO;
}

- (nullable UIScreen *)findActiveCarPlayScreen {
    @try {
        // 1. Ưu tiên tìm qua connectedScenes (chuẩn iOS 13 - 18 UIWindowScene trên CarPlayApp & SpringBoard)
        if (@available(iOS 13.0, *)) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if ([sc isKindOfClass:[UIWindowScene class]]) {
                    UIWindowScene *ws = (UIWindowScene *)sc;
                    if ([self isCarPlayScreen:ws.screen]) {
                        return ws.screen;
                    }
                    // Trong CarPlayApp, chính UIWindowScene dashboard của CarPlayApp là màn hình ô tô
                    if (self.runningInCarPlayApp && ws.screen) {
                        NSString *role = ws.session.role ?: @"";
                        if ([role containsString:@"CarPlay"] || [role containsString:@"External"] || ws.screen != [UIScreen mainScreen]) {
                            return ws.screen;
                        }
                    }
                }
            }
        }
        // 2. Quét toàn bộ UIScreen
        for (UIScreen *screen in [UIScreen screens]) {
            if ([self isCarPlayScreen:screen]) {
                return screen;
            }
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] findActiveCarPlayScreen exception: %@", e);
    }
    return nil;
}

- (void)startMonitoringInCarPlayApp:(BOOL)inCarPlayApp {
    if (self.started) return;
    self.started = YES;
    self.runningInCarPlayApp = inCarPlayApp;

    @try {
        [HBPreferences sharedInstance];

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(onScreenDidConnect:) name:UIScreenDidConnectNotification object:nil];
        [nc addObserver:self selector:@selector(onScreenDidDisconnect:) name:UIScreenDidDisconnectNotification object:nil];
        [nc addObserver:self selector:@selector(onMemoryWarning:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];

        if (@available(iOS 13.0, *)) {
            [nc addObserver:self selector:@selector(onSceneDidActivate:) name:UISceneDidActivateNotification object:nil];
            [nc addObserver:self selector:@selector(onSceneDidDisconnect:) name:UISceneDidDisconnectNotification object:nil];
        }

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self,
            HBToggleDashboardCallback,
            (__bridge CFStringRef)kHBToggleDashboardNotification,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        // Kiểm tra lại sau 1.5s và 4.0s phòng trường hợp CarPlayApp khởi động cùng lúc cắm cáp
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkConnectedCarScreens];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkConnectedCarScreens];
        });
    } @catch (NSException *e) {
        NSLog(@"[HoBang] startMonitoring exception: %@", e);
    }
}

- (void)checkConnectedCarScreens {
    @try {
        if (![HBPreferences sharedInstance].enabled) return;
        UIScreen *carScreen = [self findActiveCarPlayScreen];
        if (carScreen) {
            [[HBDashboardController sharedInstance] attachToCarScreen:carScreen];
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] checkConnectedCarScreens exception: %@", e);
    }
}

- (void)onScreenDidConnect:(NSNotification *)note {
    UIScreen *screen = [note.object isKindOfClass:[UIScreen class]] ? (UIScreen *)note.object : nil;
    if ([self isCarPlayScreen:screen]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @try {
                [[HBDashboardController sharedInstance] attachToCarScreen:screen];
            } @catch (NSException *e) {
                NSLog(@"[HoBang] attach exception: %@", e);
            }
        });
    }
}

- (void)onScreenDidDisconnect:(NSNotification *)note {
    UIScreen *screen = [note.object isKindOfClass:[UIScreen class]] ? (UIScreen *)note.object : nil;
    if ([self isCarPlayScreen:screen]) {
        @try {
            [[HBDashboardController sharedInstance] detachFromCarScreen];
        } @catch (NSException *e) {
            NSLog(@"[HoBang] detach exception: %@", e);
        }
    }
}

- (void)onSceneDidActivate:(NSNotification *)note {
    if (@available(iOS 13.0, *)) {
        if (![note.object isKindOfClass:[UIWindowScene class]]) return;
        UIWindowScene *ws = (UIWindowScene *)note.object;
        BOOL isCar = [self isCarPlayScreen:ws.screen];
        if (!isCar && self.runningInCarPlayApp && ws.screen) {
            NSString *role = ws.session.role ?: @"";
            if ([role containsString:@"CarPlay"] || [role containsString:@"External"]) isCar = YES;
        }
        if (isCar && ws.screen) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try {
                    [[HBDashboardController sharedInstance] attachToCarScreen:ws.screen];
                } @catch (NSException *e) {
                    NSLog(@"[HoBang] scene attach exception: %@", e);
                }
            });
        }
    }
}

- (void)onSceneDidDisconnect:(NSNotification *)note {
    if (@available(iOS 13.0, *)) {
        if (![note.object isKindOfClass:[UIWindowScene class]]) return;
        UIWindowScene *ws = (UIWindowScene *)note.object;
        if ([self isCarPlayScreen:ws.screen]) {
            @try {
                [[HBDashboardController sharedInstance] detachFromCarScreen];
            } @catch (NSException *e) {
                NSLog(@"[HoBang] scene detach exception: %@", e);
            }
        }
    }
}

- (void)onMemoryWarning:(NSNotification *)note {
    @try {
        [[HBDashboardController sharedInstance] handleMemoryWarning];
    } @catch (NSException *e) {}
}

@end

#pragma mark - CarPlay Policy & App Declaration Hooks (Chuẩn CarBridge & CarPlayEnable cho iOS 13 - 18)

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

// Khởi chạy an toàn 100% trong CẢ com.apple.CarPlayApp (tiến trình màn hình xe) LẪN com.apple.springboard
// KHÔNG %hook SpringBoard boot method -> không bao giờ gây đen màn hình!
%ctor {
    @autoreleasepool {
        @try {
            NSString *bid = [NSBundle mainBundle].bundleIdentifier;
            if (!bid) return;

            if (objc_getClass("CRCarPlayAppPolicyEvaluator")) {
                %init(CarPlayPolicyHooks);
            }

            BOOL isCarPlayApp = [bid isEqualToString:@"com.apple.CarPlayApp"];
            BOOL isSpringBoard = [bid isEqualToString:@"com.apple.springboard"];

            if (isCarPlayApp && objc_getClass("CARApplication")) {
                %init(CarPlayAppHooks);
            }

            if (isCarPlayApp || isSpringBoard) {
                [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidFinishLaunchingNotification
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                double delay = isCarPlayApp ? 1.2 : 3.0;
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                    [[HBCarPlayMonitor sharedInstance] startMonitoringInCarPlayApp:isCarPlayApp];
                                });
                            }];

                // Phòng trường hợp dylib được nạp vào CarPlayApp sau khi đã launch
                if (isCarPlayApp) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [[HBCarPlayMonitor sharedInstance] startMonitoringInCarPlayApp:YES];
                    });
                }
            }
        } @catch (NSException *e) {
            NSLog(@"[HoBang] ctor exception: %@", e);
        }
    }
}
