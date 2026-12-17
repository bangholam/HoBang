#ifndef HOBANG_PRIVATE_HEADERS_H
#define HOBANG_PRIVATE_HEADERS_H

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

#pragma mark - LaunchServices (App Enumeration)

@interface LSApplicationProxy : NSObject
@property (nonatomic, readonly) NSString *applicationIdentifier;
@property (nonatomic, readonly) NSString *bundleIdentifier;
@property (nonatomic, readonly) NSString *localizedName;
@property (nonatomic, readonly) NSString *applicationType;
@property (nonatomic, readonly) NSArray<NSString *> *appTags;
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray<LSApplicationProxy *> *)allInstalledApplications;
- (NSArray<LSApplicationProxy *> *)allApplications;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
@end

@interface UIImage (HBPrivateIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleIdentifier
                                               format:(int)format
                                                scale:(CGFloat)scale;
@end

#pragma mark - FrontBoard / FrontBoardServices (Zero-Copy CarPlay Scene Hosting)

@interface FBSDisplayIdentity : NSObject
@property (nonatomic, readonly) BOOL isCarDisplay;
@property (nonatomic, readonly) BOOL isMainDisplay;
@end

@interface FBSDisplayConfiguration : NSObject
@property (nonatomic, readonly) FBSDisplayIdentity *identity;
@property (nonatomic, readonly) CGRect bounds;
@property (nonatomic, readonly) CGFloat scale;
@end

@interface FBDisplayManager : NSObject
+ (instancetype)sharedInstance;
- (NSSet<FBSDisplayConfiguration *> *)connectedConfigurations;
- (FBSDisplayConfiguration *)mainConfiguration;
@end

@interface FBSSceneSettings : NSObject <NSCopying, NSMutableCopying>
@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly) UIInterfaceOrientation interfaceOrientation;
@property (nonatomic, readonly, getter=isForeground) BOOL foreground;
@property (nonatomic, readonly, getter=isBackgrounded) BOOL backgrounded;
@property (nonatomic, readonly) FBSDisplayConfiguration *displayConfiguration;
@end

@interface FBSMutableSceneSettings : FBSSceneSettings
@property (nonatomic, assign) CGRect frame;
@property (nonatomic, assign) UIInterfaceOrientation interfaceOrientation;
@property (nonatomic, assign, getter=isForeground) BOOL foreground;
@property (nonatomic, assign, getter=isBackgrounded) BOOL backgrounded;
@property (nonatomic, strong) FBSDisplayConfiguration *displayConfiguration;
@end

@interface UIMutableApplicationSceneSettings : FBSMutableSceneSettings
@property (nonatomic, assign) UIEdgeInsets safeAreaInsetsPortrait;
@property (nonatomic, assign) UIEdgeInsets safeAreaInsetsLandscapeLeft;
@property (nonatomic, assign) UIEdgeInsets safeAreaInsetsLandscapeRight;
@property (nonatomic, assign) BOOL statusBarDisabled;
@property (nonatomic, assign) BOOL idleModeEnabled;
@property (nonatomic, assign) NSUInteger deactivationReasons;
@end

@interface UIScenePresentationContext : NSObject <NSCopying, NSMutableCopying>
@end

@interface UIMutableScenePresentationContext : UIScenePresentationContext
@property (nonatomic, assign) NSUInteger appearanceStyle;
@property (nonatomic, assign) BOOL clippingDisabled;
@property (nonatomic, copy) UIColor *backgroundColorWhileHosting;
@end

@protocol UIScenePresenter <NSObject>
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly) UIView *presentationView;
- (void)activate;
- (void)deactivate;
- (void)invalidate;
- (void)modifyPresentationContext:(void (^)(UIMutableScenePresentationContext *context))block;
@end

@interface UIScenePresentationManager : NSObject
- (id<UIScenePresenter>)createPresenterWithIdentifier:(NSString *)identifier;
- (id<UIScenePresenter>)createPresenterWithIdentifier:(NSString *)identifier priority:(NSInteger)priority;
@end

@interface FBSceneHostManager : NSObject
- (UIView *)hostViewForRequester:(NSString *)requester enableAndOrderFront:(BOOL)enable;
- (void)disableHostingForRequester:(NSString *)requester;
@end

@interface FBSceneClientProcess : NSObject
@property (nonatomic, readonly) NSString *bundleIdentifier;
@property (nonatomic, readonly) pid_t pid;
@end

@interface FBScene : NSObject
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly) FBSSceneSettings *settings;
@property (nonatomic, readonly) FBSceneClientProcess *clientProcess;
- (UIScenePresentationManager *)uiPresentationManager;
- (FBSceneHostManager *)hostManager;
- (void)updateSettingsWithBlock:(void (^)(FBSMutableSceneSettings *settings))block;
- (void)updateSettings:(FBSSceneSettings *)settings withTransitionContext:(id)transitionContext;
- (void)performUpdate:(void (^)(FBSMutableSceneSettings *settings, id transitionContext))block;
@end

@interface FBSceneManager : NSObject
+ (instancetype)sharedInstance;
- (NSSet<FBScene *> *)scenes;
@end

@interface FBSSystemService : NSObject
+ (instancetype)sharedService;
- (void)openApplication:(NSString *)bundleID
                options:(NSDictionary *)options
             withResult:(void (^)(NSError *error))result;
@end

#pragma mark - CarKit / CarPlayServices / SpringBoard

@interface CARSession : NSObject
@end

@interface CARSessionStatus : NSObject
@property (nonatomic, readonly) CARSession *currentSession;
- (void)addSessionObserver:(id)observer;
- (void)removeSessionObserver:(id)observer;
@end

@interface CRCarPlayAppPolicy : NSObject
@property (nonatomic, assign, getter=isCarPlaySupported) BOOL carPlaySupported;
@property (nonatomic, assign) BOOL canDisplayOnCarScreen;
@property (nonatomic, assign) BOOL showsNotifications;
@property (nonatomic, assign) BOOL badgesAppIcon;
@property (nonatomic, assign) BOOL launchUsingSiri;
@property (nonatomic, assign) NSUInteger applicationCategory;
@end

@interface CRCarPlayAppDeclaration : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@end

@interface CRCarPlayAppPolicyEvaluator : NSObject
- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration;
- (CRCarPlayAppPolicy *)effectivePolicyForAppDeclaration:(CRCarPlayAppDeclaration *)declaration inVehicleWithCertificateSerial:(NSData *)serial;
@end

@interface SBAssistantController : NSObject
+ (instancetype)sharedInstanceIfExists;
- (void)activateIgnoringTouches;
@end

@interface UIScreen (HBPrivateCarPlay)
- (FBSDisplayConfiguration *)displayConfiguration;
- (BOOL)_isCarScreen;
@end

#endif /* HOBANG_PRIVATE_HEADERS_H */
