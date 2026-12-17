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
+ (instancetype)sharedInstance;
- (void)startMonitoring;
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
    if (!screen || screen == [UIScreen mainScreen]) return NO;
    @try {
        if ([screen respondsToSelector:@selector(_isCarScreen)] && [screen _isCarScreen]) return YES;
        if ([screen respondsToSelector:@selector(displayConfiguration)]) {
            FBSDisplayConfiguration *cfg = [screen displayConfiguration];
            if (cfg && cfg.identity && [cfg.identity respondsToSelector:@selector(isCarDisplay)] && cfg.identity.isCarDisplay) {
                return YES;
            }
        }
    } @catch (NSException *e) {
        return NO;
    }
    return NO;
}

- (void)startMonitoring {
    if (self.started) return;
    self.started = YES;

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

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkConnectedCarScreens];
        });
    } @catch (NSException *e) {
        NSLog(@"[HoBang] startMonitoring exception: %@", e);
    }
}

- (void)checkConnectedCarScreens {
    @try {
        if (![HBPreferences sharedInstance].enabled) return;
        for (UIScreen *screen in [UIScreen screens]) {
            if ([self isCarPlayScreen:screen]) {
                [[HBDashboardController sharedInstance] attachToCarScreen:screen];
                return;
            }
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
        if ([self isCarPlayScreen:ws.screen]) {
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

#pragma mark - CarPlay Policy Whitelist Hooks (Chuẩn CarBridge & CarPlayEnable cho iOS 13 - 18)

static void HBApplyCarBridgePolicy(CRCarPlayAppPolicy *policy) {
    if (!policy) return;
    if ([policy respondsToSelector:@selector(setCarPlaySupported:)]) policy.carPlaySupported = YES;
    if ([policy respondsToSelector:@selector(setCanDisplayOnCarScreen:)]) policy.canDisplayOnCarScreen = YES;
    if ([policy respondsToSelector:@selector(setShowsNotifications:)]) policy.showsNotifications = YES;
    if ([policy respondsToSelector:@selector(setBadgesAppIcon:)]) policy.badgesAppIcon = YES;
    if ([policy respondsToSelector:@selector(setLaunchUsingSiri:)]) policy.launchUsingSiri = NO;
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

// Khởi chạy an toàn 100% bằng UIApplicationDidFinishLaunchingNotification (KHÔNG %hook SpringBoard!)
// Loại bỏ hoàn toàn nguy cơ treo/đen màn hình khi Respring trên iOS 13 - 18 (cả Rootful & Rootless)
%ctor {
    @autoreleasepool {
        @try {
            NSString *bid = [NSBundle mainBundle].bundleIdentifier;
            if (!bid) return;

            if (objc_getClass("CRCarPlayAppPolicyEvaluator")) {
                %init(CarPlayPolicyHooks);
            }

            if ([bid isEqualToString:@"com.apple.springboard"]) {
                [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidFinishLaunchingNotification
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                    [[HBCarPlayMonitor sharedInstance] startMonitoring];
                                });
                            }];
            }
        } @catch (NSException *e) {
            NSLog(@"[HoBang] ctor exception: %@", e);
        }
    }
}
