#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "HBTypes.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const HBPreferencesDidChangeNotification;

@interface HBThemePalette : NSObject
@property (nonatomic, assign) BOOL isLight;
@property (nonatomic, strong) UIColor *bg;
@property (nonatomic, strong) UIColor *dockBg;
@property (nonatomic, strong) UIColor *surface;
@property (nonatomic, strong) UIColor *surfaceAlt;
@property (nonatomic, strong) UIColor *border;
@property (nonatomic, strong) UIColor *textPrimary;
@property (nonatomic, strong) UIColor *textSecondary;
@property (nonatomic, strong) UIColor *pillBg;
@property (nonatomic, strong) UIColor *accent;
@property (nonatomic, strong) UIColor *accentGreen;
@property (nonatomic, strong) UIColor *danger;
@property (nonatomic, strong) UIColor *amber;
+ (instancetype)paletteForLight:(BOOL)isLight;
@end

@interface HBPreferences : NSObject

+ (instancetype)sharedInstance;

@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL autoLaunchOnCarPlay;
@property (nonatomic, assign) HBLayoutMode layoutMode;
@property (nonatomic, assign) CGFloat primarySplitRatio;
@property (nonatomic, assign) CGFloat secondarySplitRatio;
@property (nonatomic, assign) HBLowRAMSetting lowRAMSetting;
@property (nonatomic, assign) NSInteger maxActivePanes;
@property (nonatomic, assign) BOOL showPaneHeaders;
@property (nonatomic, assign) HBDockPosition dockPosition;
@property (nonatomic, assign) BOOL allowAllAppsOnCarPlay;
@property (nonatomic, assign) HBThemeMode themeMode;
@property (nonatomic, assign) HBUiScaleSize uiScaleSize;
@property (nonatomic, assign) BOOL layoutLocked;
@property (nonatomic, assign) BOOL showGPSSpeed;
@property (nonatomic, assign) BOOL showMediaControls;
@property (nonatomic, assign) BOOL showNowPlayingBar;
@property (nonatomic, assign) BOOL drivingGesturesEnabled;
@property (nonatomic, assign) BOOL deepSleepEnabled;
@property (nonatomic, assign) BOOL autoParkingPinEnabled;
@property (nonatomic, assign) BOOL antiFreezeWatchdog;
@property (nonatomic, assign) BOOL showSplashScreen;
@property (nonatomic, assign) double splashDurationSeconds;
@property (nonatomic, assign) BOOL swipeRightAllAppsEnabled;
@property (nonatomic, assign) BOOL showDockBar;
@property (nonatomic, assign) BOOL dockTransparent;
@property (nonatomic, assign) BOOL showClockAndBattery;
@property (nonatomic, assign) BOOL showVoiceButton;
@property (nonatomic, assign) BOOL showLockButton;
@property (nonatomic, assign) BOOL wallpaperEnabled;
@property (nonatomic, assign) NSInteger wallpaperDimLevel;
@property (nonatomic, assign) BOOL reduceMotion;

@property (nonatomic, copy) NSArray<NSString *> *enabledApps;
@property (nonatomic, copy) NSArray<NSString *> *paneApps;
@property (nonatomic, copy) NSArray<NSNumber *> *paneScales;
@property (nonatomic, copy) NSArray<NSDictionary *> *recentSetups;

@property (nonatomic, readonly) BOOL isLowRAMOptimizationActive;
@property (nonatomic, readonly) BOOL effectiveReduceMotion;
@property (nonatomic, readonly) BOOL hasActiveCustomWallpaper;
@property (nonatomic, readonly) NSInteger effectiveMaxActivePanes;
@property (nonatomic, readonly) NSUInteger deviceRAMMB;
@property (nonatomic, readonly) BOOL isLightThemeActiveNow;
@property (nonatomic, readonly) CGFloat uiScaleMultiplier;

- (HBThemePalette *)currentPalette;
- (void)reload;
- (void)save;

- (BOOL)isAppEnabledForCarPlay:(NSString *)bundleID;
- (void)setApp:(NSString *)bundleID enabled:(BOOL)enabled;

- (nullable NSString *)bundleIDForPaneIndex:(NSInteger)paneIndex;
- (void)setBundleID:(nullable NSString *)bundleID forPaneIndex:(NSInteger)paneIndex;
- (void)swapPane:(NSInteger)indexA withPane:(NSInteger)indexB;

- (CGFloat)scaleForPaneIndex:(NSInteger)paneIndex;
- (CGFloat)cycleScaleForPaneIndex:(NSInteger)paneIndex;

// Setup chia màn hình gần nhất (tối đa 4 setup gần nhất)
- (void)recordCurrentAsRecentSetup;
- (void)applyRecentSetup:(NSDictionary *)setup;

// Auto Parking Pin
- (void)saveParkingLatitude:(double)lat longitude:(double)lon;
- (nullable NSDictionary *)savedParkingLocation;

// Sao lưu & Khôi phục JSON
- (NSString *)exportToJSONString;
- (BOOL)importFromJSONString:(NSString *)jsonString;
- (nullable UIImage *)loadCustomWallpaperImage;
- (nullable UIImage *)loadCustomWallpaperImageForTargetSize:(CGSize)targetSize;
- (void)clearWallpaperCache;

@end

NS_ASSUME_NONNULL_END
