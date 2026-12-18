#ifndef HBTYPES_H
#define HBTYPES_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <UIKit/UIKit.h>

#if __has_include(<rootless.h>)
    #import <rootless.h>
#else
    #ifndef ROOT_PATH_NS
        #define ROOT_PATH_NS(path) (path)
    #endif
#endif

static NSString *const kHBPreferencesDomain = @"com.hobang.carplay.prefs";
static NSString *const kHBPreferencesChangedNotification = @"com.hobang.carplay.prefs/ReloadPrefs";
static NSString *const kHBToggleDashboardNotification = @"com.hobang.carplay/ToggleDashboard";

// Preference keys
static NSString *const kHBPrefEnabled = @"enabled";
static NSString *const kHBPrefAutoLaunch = @"autoLaunchOnCarPlay";
static NSString *const kHBPrefLayoutMode = @"layoutMode";
static NSString *const kHBPrefPrimaryRatio = @"primarySplitRatio";
static NSString *const kHBPrefSecondaryRatio = @"secondarySplitRatio";
static NSString *const kHBPrefEnabledApps = @"enabledApps";
static NSString *const kHBPrefPaneApps = @"paneApps";
static NSString *const kHBPrefPaneScales = @"paneScales";
static NSString *const kHBPrefRecentSetups = @"recentSplitSetups";
static NSString *const kHBPrefLowRAMMode = @"lowRAMMode";
static NSString *const kHBPrefMaxActivePanes = @"maxActivePanes";
static NSString *const kHBPrefShowPaneHeaders = @"showPaneHeaders";
static NSString *const kHBPrefDockPosition = @"dockPosition";
static NSString *const kHBPrefAllowAllCarPlay = @"allowAllAppsOnCarPlay";
static NSString *const kHBPrefThemeMode = @"themeMode";
static NSString *const kHBPrefUiScale = @"uiScaleSize";
static NSString *const kHBPrefLayoutLocked = @"layoutLocked";
static NSString *const kHBPrefShowGPSSpeed = @"showGPSSpeed";
static NSString *const kHBPrefShowMediaControls = @"showMediaControls";
static NSString *const kHBPrefShowNowPlaying = @"showNowPlayingBar";
static NSString *const kHBPrefDrivingGestures = @"drivingGesturesEnabled";
static NSString *const kHBPrefDeepSleep = @"deepSleepEnabled";
static NSString *const kHBPrefAutoParkingPin = @"autoParkingPinEnabled";
static NSString *const kHBPrefAntiFreeze = @"antiFreezeWatchdog";
static NSString *const kHBPrefParkLat = @"parkingLat";
static NSString *const kHBPrefParkLon = @"parkingLon";
static NSString *const kHBPrefParkTime = @"parkingTime";
static NSString *const kHBPrefShowSplash = @"showSplashScreen";
static NSString *const kHBPrefSplashDuration = @"splashDurationSeconds";
static NSString *const kHBPrefSwipeRightApps = @"swipeRightAllAppsEnabled";
static NSString *const kHBPrefShowDockBar = @"showDockBar";
static NSString *const kHBPrefDockTransparent = @"dockTransparent";
static NSString *const kHBPrefShowClockBattery = @"showClockAndBattery";
static NSString *const kHBPrefShowVoiceBtn = @"showVoiceButton";
static NSString *const kHBPrefShowLockBtn = @"showLockButton";
static NSString *const kHBPrefWallpaperEnabled = @"wallpaperEnabled";
static NSString *const kHBPrefWallpaperDim = @"wallpaperDimLevel";
static NSString *const kHBPrefReduceMotion = @"reduceMotion";
static NSString *const kHBWallpaperFilePath = @"/var/mobile/Library/Preferences/com.hobang.carplay.wallpaper.jpg";

// 6 kiểu chia màn hình chuẩn gọn gàng (đã bỏ 2 lựa chọn 65/35 và 35/65 thừa)
typedef NS_ENUM(NSInteger, HBLayoutMode) {
    HBLayoutModeSingleFull = 0,         // 1 ô: Toàn màn hình
    HBLayoutModeSplitHorizontal = 1,    // 2 ô: Chia đôi (Ngang) - kéo tự do tỷ lệ
    HBLayoutModeSplitTopBottom = 2,     // 2 ô: Chia trên/dưới (Dọc)
    HBLayoutModeTripleLeftMain = 3,     // 3 ô: 1 Chính trái + 2 Phụ phải
    HBLayoutModeTripleTopMain = 4,      // 3 ô: 1 Chính trên + 2 Phụ dưới
    HBLayoutModeQuadGrid = 5            // 4 ô: Chia 4 ô (2x2)
};

typedef NS_ENUM(NSInteger, HBDockPosition) {
    HBDockPositionLeft = 0,
    HBDockPositionBottom = 1,
    HBDockPositionRight = 2
};

typedef NS_ENUM(NSInteger, HBLowRAMSetting) {
    HBLowRAMAuto = 0,
    HBLowRAMForceOn = 1,
    HBLowRAMOff = 2
};

typedef NS_ENUM(NSInteger, HBThemeMode) {
    HBThemeModeAuto = 0,       // 06:00-18:00 Sáng, 18:00-06:00 Tối
    HBThemeModeAlwaysDark = 1,
    HBThemeModeAlwaysLight = 2
};

typedef NS_ENUM(NSInteger, HBUiScaleSize) {
    HBUiScaleCompact = 0,      // Gọn (màn xe nhỏ 7")
    HBUiScaleStandard = 1,     // Tiêu chuẩn (8-9")
    HBUiScaleLargeCar = 2      // Nút siêu to (10-12")
};

#endif /* HBTYPES_H */
