#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "HBTypes.h"
#import "HoBangPrivateHeaders.h"
#import "Core/HBPreferences.h"
#import "UI/HBDashboardController.h"

@interface HBCarPlayMonitor : NSObject
@property (nonatomic, strong, nullable) CARSessionStatus *sessionStatus;
+ (instancetype)sharedInstance;
- (void)startMonitoring;
@end

static void HBToggleDashboardCallback(CFNotificationCenterRef center,
                                      void *observer,
                                      CFStringRef name,
                                      const void *object,
                                      CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[HBDashboardController sharedInstance] toggleOverlayVisibility];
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
    if ([screen respondsToSelector:@selector(_isCarScreen)] && [screen _isCarScreen]) return YES;
    if ([screen respondsToSelector:@selector(displayConfiguration)]) {
        FBSDisplayConfiguration *cfg = [screen displayConfiguration];
        if (cfg && [cfg.identity respondsToSelector:@selector(isCarDisplay)] && cfg.identity.isCarDisplay) return YES;
    }
    return NO;
}

- (void)startMonitoring {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onScreenDidConnect:) name:UIScreenDidConnectNotification object:nil];
    [nc addObserver:self selector:@selector(onScreenDidDisconnect:) name:UIScreenDidDisconnectNotification object:nil];
    [nc addObserver:self selector:@selector(onMemoryWarning:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];

    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge const void *)self,
        HBToggleDashboardCallback,
        (__bridge CFStringRef)kHBToggleDashboardNotification,
        NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately
    );

    Class carStatusClass = objc_getClass("CARSessionStatus");
    if (carStatusClass) {
        self.sessionStatus = [[carStatusClass alloc] init];
        if ([self.sessionStatus respondsToSelector:@selector(addSessionObserver:)]) {
            [self.sessionStatus addSessionObserver:self];
        }
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self checkConnectedCarScreens];
    });
}

- (void)checkConnectedCarScreens {
    if (![HBPreferences sharedInstance].enabled) return;
    for (UIScreen *screen in [UIScreen screens]) {
        if ([self isCarPlayScreen:screen]) {
            [[HBDashboardController sharedInstance] attachToCarScreen:screen];
            return;
        }
    }
}

- (void)onScreenDidConnect:(NSNotification *)note {
    UIScreen *screen = note.object;
    if ([self isCarPlayScreen:screen]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[HBDashboardController sharedInstance] attachToCarScreen:screen];
        });
    }
}

- (void)onScreenDidDisconnect:(NSNotification *)note {
    UIScreen *screen = note.object;
    if ([self isCarPlayScreen:screen]) {
        [[HBDashboardController sharedInstance] detachFromCarScreen];
    }
}

- (void)onMemoryWarning:(NSNotification *)note {
    [[HBDashboardController sharedInstance] handleMemoryWarning];
}

- (void)sessionDidConnect:(CARSession *)session {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self checkConnectedCarScreens];
    });
}

- (void)sessionDidDisconnect:(CARSession *)session {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[HBDashboardController sharedInstance] detachFromCarScreen];
    });
}

@end

#pragma mark - CarPlay Policy Whitelist Hooks (iOS 13 - 18)

%group CarPlayPolicyHooks

%hook CRCarPlayAppPolicyEvaluator

- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration {
    CRCarPlayAppPolicy *policy = %orig;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.enabled || !declaration) return policy;

    NSString *bid = [declaration respondsToSelector:@selector(bundleIdentifier)] ? declaration.bundleIdentifier : nil;
    if (bid.length > 0 && [prefs isAppEnabledForCarPlay:bid] && policy) {
        if ([policy respondsToSelector:@selector(setCarPlaySupported:)]) policy.carPlaySupported = YES;
        if ([policy respondsToSelector:@selector(setCanDisplayOnCarScreen:)]) policy.canDisplayOnCarScreen = YES;
        if ([policy respondsToSelector:@selector(setShowsNotifications:)]) policy.showsNotifications = YES;
    }
    return policy;
}

- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration inVehicleWithCertificateSerial:(NSData *)serial {
    CRCarPlayAppPolicy *policy = %orig;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.enabled || !declaration) return policy;

    NSString *bid = [declaration respondsToSelector:@selector(bundleIdentifier)] ? declaration.bundleIdentifier : nil;
    if (bid.length > 0 && [prefs isAppEnabledForCarPlay:bid] && policy) {
        if ([policy respondsToSelector:@selector(setCarPlaySupported:)]) policy.carPlaySupported = YES;
        if ([policy respondsToSelector:@selector(setCanDisplayOnCarScreen:)]) policy.canDisplayOnCarScreen = YES;
    }
    return policy;
}

%end

%end

#pragma mark - SpringBoard Lifecycle Hook

%group SpringBoardHooks

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    [[HBCarPlayMonitor sharedInstance] startMonitoring];
}

%end

%end

%ctor {
    @autoreleasepool {
        NSString *bid = [NSBundle mainBundle].bundleIdentifier;
        if (!bid) return;

        [HBPreferences sharedInstance];

        if (objc_getClass("CRCarPlayAppPolicyEvaluator")) {
            %init(CarPlayPolicyHooks);
        }
        if ([bid isEqualToString:@"com.apple.springboard"]) {
            %init(SpringBoardHooks);
        }
    }
}
