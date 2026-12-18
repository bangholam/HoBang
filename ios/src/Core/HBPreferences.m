#import "HBPreferences.h"
#import "HBLayoutEngine.h"
#import "HBDefaultWallpaperData.h"
#import <CoreFoundation/CoreFoundation.h>
#import <ImageIO/ImageIO.h>

NSNotificationName const HBPreferencesDidChangeNotification = @"HBPreferencesDidChangeNotification";

@implementation HBThemePalette

+ (instancetype)paletteForLight:(BOOL)isLight {
    HBThemePalette *p = [[HBThemePalette alloc] init];
    p.isLight = isLight;
    if (isLight) {
        p.bg = [UIColor colorWithRed:0.91 green:0.93 blue:0.96 alpha:1.0];
        p.dockBg = [UIColor colorWithRed:0.97 green:0.98 blue:0.99 alpha:1.0];
        p.surface = [UIColor whiteColor];
        p.surfaceAlt = [UIColor colorWithRed:0.94 green:0.96 blue:0.98 alpha:1.0];
        p.border = [UIColor colorWithRed:0.80 green:0.84 blue:0.88 alpha:1.0];
        p.textPrimary = [UIColor colorWithRed:0.06 green:0.09 blue:0.16 alpha:1.0];
        p.textSecondary = [UIColor colorWithRed:0.39 green:0.45 blue:0.55 alpha:1.0];
        p.pillBg = [UIColor colorWithRed:0.88 green:0.91 blue:0.94 alpha:1.0];
        p.accent = [UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0];
        p.accentGreen = [UIColor colorWithRed:0.09 green:0.64 blue:0.29 alpha:1.0];
        p.danger = [UIColor colorWithRed:0.86 green:0.15 blue:0.15 alpha:1.0];
        p.amber = [UIColor colorWithRed:0.85 green:0.47 blue:0.02 alpha:1.0];
    } else {
        p.bg = [UIColor colorWithRed:0.03 green:0.04 blue:0.06 alpha:1.0];
        p.dockBg = [UIColor colorWithRed:0.05 green:0.06 blue:0.09 alpha:1.0];
        p.surface = [UIColor colorWithRed:0.07 green:0.09 blue:0.13 alpha:1.0];
        p.surfaceAlt = [UIColor colorWithRed:0.09 green:0.11 blue:0.16 alpha:1.0];
        p.border = [UIColor colorWithRed:0.14 green:0.17 blue:0.24 alpha:1.0];
        p.textPrimary = [UIColor colorWithRed:0.97 green:0.98 blue:0.99 alpha:1.0];
        p.textSecondary = [UIColor colorWithRed:0.55 green:0.59 blue:0.68 alpha:1.0];
        p.pillBg = [UIColor colorWithRed:0.11 green:0.13 blue:0.20 alpha:1.0];
        p.accent = [UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0];
        p.accentGreen = [UIColor colorWithRed:0.13 green:0.77 blue:0.37 alpha:1.0];
        p.danger = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:1.0];
        p.amber = [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:1.0];
    }
    return p;
}

@end

static void HBPreferencesDarwinCallback(CFNotificationCenterRef center,
                                        void *observer,
                                        CFStringRef name,
                                        const void *object,
                                        CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[HBPreferences sharedInstance] reload];
        [[NSNotificationCenter defaultCenter] postNotificationName:HBPreferencesDidChangeNotification object:nil];
    });
}

@interface HBPreferences ()
@property (nonatomic, assign, readwrite) NSUInteger deviceRAMMB;
@property (nonatomic, strong, nullable) UIImage *cachedWallpaperImage;
@property (nonatomic, strong, nullable) UIImage *cachedDefaultWallpaperImage;
@property (nonatomic, strong, nullable) NSDate *cachedWallpaperModDate;
@property (nonatomic, assign) NSInteger cachedWallpaperMaxPx;
@end

@implementation HBPreferences

+ (instancetype)sharedInstance {
    static HBPreferences *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[HBPreferences alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _deviceRAMMB = (NSUInteger)([NSProcessInfo processInfo].physicalMemory / (1024ULL * 1024ULL));
        [self reload];

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self,
            HBPreferencesDarwinCallback,
            (__bridge CFStringRef)kHBPreferencesChangedNotification,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
    }
    return self;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self);
}

- (NSString *)prefsFilePath {
    // /var/mobile/Library/Preferences luôn thuộc quyền ghi của user mobile trên CẢ Rootful (iOS 13-14) và Rootless (iOS 15-18)
    return @"/var/mobile/Library/Preferences/com.hobang.carplay.prefs.plist";
}

- (id)val:(NSString *)key inDict:(NSDictionary *)dict def:(id)defVal {
    id v = dict[key];
    if (!v || [v isKindOfClass:[NSNull class]]) return defVal;
    return v;
}

- (void)reload {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kHBPreferencesDomain);
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self prefsFilePath]] ?: @{};

    _enabled = [[self val:kHBPrefEnabled inDict:dict def:@YES] boolValue];
    _autoLaunchOnCarPlay = [[self val:kHBPrefAutoLaunch inDict:dict def:@YES] boolValue];

    NSInteger rawLayout = [[self val:kHBPrefLayoutMode inDict:dict def:@(HBLayoutModeSplitHorizontal)] integerValue];
    if (rawLayout < 0 || rawLayout > HBLayoutModeQuadGrid) rawLayout = HBLayoutModeSplitHorizontal;
    _layoutMode = (HBLayoutMode)rawLayout;

    _primarySplitRatio = MIN(0.78, MAX(0.22, [[self val:kHBPrefPrimaryRatio inDict:dict def:@(0.62)] doubleValue]));
    _secondarySplitRatio = MIN(0.75, MAX(0.25, [[self val:kHBPrefSecondaryRatio inDict:dict def:@(0.50)] doubleValue]));
    _lowRAMSetting = (HBLowRAMSetting)[[self val:kHBPrefLowRAMMode inDict:dict def:@(HBLowRAMAuto)] integerValue];

    NSInteger defMax = (_deviceRAMMB <= 2300) ? 2 : 4;
    _maxActivePanes = MIN(4, MAX(1, [[self val:kHBPrefMaxActivePanes inDict:dict def:@(defMax)] integerValue]));
    _showPaneHeaders = [[self val:kHBPrefShowPaneHeaders inDict:dict def:@YES] boolValue];
    _dockPosition = (HBDockPosition)[[self val:kHBPrefDockPosition inDict:dict def:@(HBDockPositionLeft)] integerValue];
    _allowAllAppsOnCarPlay = [[self val:kHBPrefAllowAllCarPlay inDict:dict def:@YES] boolValue];
    _themeMode = (HBThemeMode)[[self val:kHBPrefThemeMode inDict:dict def:@(HBThemeModeAuto)] integerValue];
    _uiScaleSize = (HBUiScaleSize)[[self val:kHBPrefUiScale inDict:dict def:@(HBUiScaleStandard)] integerValue];
    _layoutLocked = [[self val:kHBPrefLayoutLocked inDict:dict def:@NO] boolValue];
    _showGPSSpeed = [[self val:kHBPrefShowGPSSpeed inDict:dict def:@YES] boolValue];
    _showMediaControls = [[self val:kHBPrefShowMediaControls inDict:dict def:@YES] boolValue];
    _showNowPlayingBar = [[self val:kHBPrefShowNowPlaying inDict:dict def:@YES] boolValue];
    _drivingGesturesEnabled = [[self val:kHBPrefDrivingGestures inDict:dict def:@YES] boolValue];
    _deepSleepEnabled = [[self val:kHBPrefDeepSleep inDict:dict def:@YES] boolValue];
    _autoParkingPinEnabled = [[self val:kHBPrefAutoParkingPin inDict:dict def:@YES] boolValue];
    _antiFreezeWatchdog = [[self val:kHBPrefAntiFreeze inDict:dict def:@YES] boolValue];
    _showSplashScreen = [[self val:kHBPrefShowSplash inDict:dict def:@YES] boolValue];
    _splashDurationSeconds = MIN(8.0, MAX(1.5, [[self val:kHBPrefSplashDuration inDict:dict def:@(3.5)] doubleValue]));
    _swipeRightAllAppsEnabled = [[self val:kHBPrefSwipeRightApps inDict:dict def:@YES] boolValue];
    _showDockBar = [[self val:kHBPrefShowDockBar inDict:dict def:@YES] boolValue];
    _dockTransparent = [[self val:kHBPrefDockTransparent inDict:dict def:@YES] boolValue];
    _showClockAndBattery = [[self val:kHBPrefShowClockBattery inDict:dict def:@YES] boolValue];
    _showVoiceButton = [[self val:kHBPrefShowVoiceBtn inDict:dict def:@YES] boolValue];
    _showLockButton = [[self val:kHBPrefShowLockBtn inDict:dict def:@YES] boolValue];
    _wallpaperEnabled = [[self val:kHBPrefWallpaperEnabled inDict:dict def:@NO] boolValue];
    _wallpaperDimLevel = MIN(85, MAX(0, [[self val:kHBPrefWallpaperDim inDict:dict def:@(45)] integerValue]));
    _reduceMotion = [[self val:kHBPrefReduceMotion inDict:dict def:@NO] boolValue];

    NSArray *apps = dict[kHBPrefEnabledApps];
    _enabledApps = [apps isKindOfClass:[NSArray class]] ? [apps copy] : @[
        @"com.google.Maps",
        @"vn.vietmap.live",
        @"com.google.ios.youtube",
        @"com.apple.Music",
        @"com.spotify.client",
        @"com.zing.mp3",
        @"com.apple.mobilesafari"
    ];

    NSArray *panes = dict[kHBPrefPaneApps];
    NSMutableArray<NSString *> *normPanes = [NSMutableArray arrayWithCapacity:4];
    for (NSInteger i = 0; i < 4; i++) {
        NSString *bid = ([panes isKindOfClass:[NSArray class]] && i < (NSInteger)panes.count && [panes[i] isKindOfClass:[NSString class]]) ? panes[i] : @"";
        [normPanes addObject:bid];
    }
    _paneApps = [normPanes copy];

    NSArray *scales = dict[kHBPrefPaneScales];
    NSMutableArray<NSNumber *> *normScales = [NSMutableArray arrayWithCapacity:4];
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat sc = ([scales isKindOfClass:[NSArray class]] && i < (NSInteger)scales.count && [scales[i] isKindOfClass:[NSNumber class]]) ? [scales[i] doubleValue] : 1.0;
        [normScales addObject:@(MIN(1.0, MAX(0.75, sc)))];
    }
    _paneScales = [normScales copy];

    NSArray *recents = dict[kHBPrefRecentSetups];
    _recentSetups = [recents isKindOfClass:[NSArray class]] ? [recents copy] : @[];
}

- (void)save {
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithContentsOfFile:[self prefsFilePath]] ?: [NSMutableDictionary dictionary];
    dict[kHBPrefEnabled] = @(_enabled);
    dict[kHBPrefAutoLaunch] = @(_autoLaunchOnCarPlay);
    dict[kHBPrefLayoutMode] = @(_layoutMode);
    dict[kHBPrefPrimaryRatio] = @(_primarySplitRatio);
    dict[kHBPrefSecondaryRatio] = @(_secondarySplitRatio);
    dict[kHBPrefLowRAMMode] = @(_lowRAMSetting);
    dict[kHBPrefMaxActivePanes] = @(_maxActivePanes);
    dict[kHBPrefShowPaneHeaders] = @(_showPaneHeaders);
    dict[kHBPrefDockPosition] = @(_dockPosition);
    dict[kHBPrefAllowAllCarPlay] = @(_allowAllAppsOnCarPlay);
    dict[kHBPrefThemeMode] = @(_themeMode);
    dict[kHBPrefUiScale] = @(_uiScaleSize);
    dict[kHBPrefLayoutLocked] = @(_layoutLocked);
    dict[kHBPrefShowGPSSpeed] = @(_showGPSSpeed);
    dict[kHBPrefShowMediaControls] = @(_showMediaControls);
    dict[kHBPrefShowNowPlaying] = @(_showNowPlayingBar);
    dict[kHBPrefDrivingGestures] = @(_drivingGesturesEnabled);
    dict[kHBPrefDeepSleep] = @(_deepSleepEnabled);
    dict[kHBPrefAutoParkingPin] = @(_autoParkingPinEnabled);
    dict[kHBPrefAntiFreeze] = @(_antiFreezeWatchdog);
    dict[kHBPrefShowSplash] = @(_showSplashScreen);
    dict[kHBPrefSplashDuration] = @(_splashDurationSeconds);
    dict[kHBPrefSwipeRightApps] = @(_swipeRightAllAppsEnabled);
    dict[kHBPrefShowDockBar] = @(_showDockBar);
    dict[kHBPrefDockTransparent] = @(_dockTransparent);
    dict[kHBPrefShowClockBattery] = @(_showClockAndBattery);
    dict[kHBPrefShowVoiceBtn] = @(_showVoiceButton);
    dict[kHBPrefShowLockBtn] = @(_showLockButton);
    dict[kHBPrefWallpaperEnabled] = @(_wallpaperEnabled);
    dict[kHBPrefWallpaperDim] = @(_wallpaperDimLevel);
    dict[kHBPrefReduceMotion] = @(_reduceMotion);
    dict[kHBPrefEnabledApps] = _enabledApps ?: @[];
    dict[kHBPrefPaneApps] = _paneApps ?: @[@"", @"", @"", @""];
    dict[kHBPrefPaneScales] = _paneScales ?: @[@1.0, @1.0, @1.0, @1.0];
    dict[kHBPrefRecentSetups] = _recentSetups ?: @[];

    [dict writeToFile:[self prefsFilePath] atomically:YES];
    CFPreferencesAppSynchronize((__bridge CFStringRef)kHBPreferencesDomain);

    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)kHBPreferencesChangedNotification,
        NULL,
        NULL,
        YES
    );
}

- (void)clearWallpaperCache {
    self.cachedWallpaperImage = nil;
    self.cachedDefaultWallpaperImage = nil;
    self.cachedWallpaperModDate = nil;
    self.cachedWallpaperMaxPx = 0;
}

- (BOOL)hasActiveCustomWallpaper {
    return (self.wallpaperEnabled && [[NSFileManager defaultManager] fileExistsAtPath:kHBWallpaperFilePath]);
}

- (nullable UIImage *)loadBuiltInDefaultWallpaper {
    if (self.cachedDefaultWallpaperImage) return self.cachedDefaultWallpaperImage;
    NSData *data = [NSData dataWithBytesNoCopy:(void *)kHBDefaultWallpaperJPGBytes length:kHBDefaultWallpaperJPGSize freeWhenDone:NO];
    UIImage *img = [UIImage imageWithData:data];
    self.cachedDefaultWallpaperImage = img;
    return img;
}

- (nullable UIImage *)loadCustomWallpaperImage {
    return [self loadCustomWallpaperImageForTargetSize:CGSizeMake(1024.0, 600.0)];
}

- (nullable UIImage *)loadCustomWallpaperImageForTargetSize:(CGSize)targetSize {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (!self.wallpaperEnabled || ![fm fileExistsAtPath:kHBWallpaperFilePath]) {
        self.cachedWallpaperImage = nil;
        self.cachedWallpaperModDate = nil;
        self.cachedWallpaperMaxPx = 0;
        // Nếu người dùng chưa cài ảnh nền cá nhân -> tự động dùng ảnh nền mặc định tích hợp sẵn!
        return [self loadBuiltInDefaultWallpaper];
    }

    // Giới hạn kích thước giải mã đúng màn hình xe (ImageIO Downsampling -> tiết kiệm 30-50MB RAM)
    CGFloat longest = MAX(targetSize.width, targetSize.height);
    if (longest < 200.0) longest = 960.0;
    CGFloat scaleCap = self.isLowRAMOptimizationActive ? 1.0 : 1.5;
    NSInteger maxPx = (NSInteger)MIN(1600.0, MAX(640.0, floor(longest * scaleCap)));

    NSDictionary *attrs = [fm attributesOfItemAtPath:kHBWallpaperFilePath error:nil];
    NSDate *modDate = attrs[NSFileModificationDate];
    if (self.cachedWallpaperImage &&
        self.cachedWallpaperMaxPx == maxPx &&
        ((!modDate && !self.cachedWallpaperModDate) || [modDate isEqualToDate:self.cachedWallpaperModDate])) {
        return self.cachedWallpaperImage;
    }

    NSURL *fileURL = [NSURL fileURLWithPath:kHBWallpaperFilePath];
    NSDictionary *srcOpts = @{ (__bridge NSString *)kCGImageSourceShouldCache: @NO };
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)fileURL, (__bridge CFDictionaryRef)srcOpts);
    UIImage *result = nil;
    if (src) {
        NSDictionary *thumbOpts = @{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
            (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(maxPx)
        };
        CGImageRef cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)thumbOpts);
        if (cgImg) {
            result = [UIImage imageWithCGImage:cgImg];
            CGImageRelease(cgImg);
        }
        CFRelease(src);
    }
    if (!result) {
        NSData *data = [NSData dataWithContentsOfFile:kHBWallpaperFilePath];
        if (data.length > 0) result = [UIImage imageWithData:data];
    }

    self.cachedWallpaperImage = result;
    self.cachedWallpaperModDate = modDate;
    self.cachedWallpaperMaxPx = maxPx;
    return result;
}

- (BOOL)isLowRAMOptimizationActive {
    if (_lowRAMSetting == HBLowRAMForceOn) return YES;
    if (_lowRAMSetting == HBLowRAMOff) return NO;
    return (_deviceRAMMB <= 2300);
}

- (BOOL)effectiveReduceMotion {
    return (_reduceMotion || self.isLowRAMOptimizationActive);
}

- (NSInteger)effectiveMaxActivePanes {
    return self.isLowRAMOptimizationActive ? MIN(_maxActivePanes, 2) : _maxActivePanes;
}

- (BOOL)isLightThemeActiveNow {
    if (_themeMode == HBThemeModeAlwaysLight) return YES;
    if (_themeMode == HBThemeModeAlwaysDark) return NO;
    NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
    return (hour >= 6 && hour < 18);
}

- (CGFloat)uiScaleMultiplier {
    switch (_uiScaleSize) {
        case HBUiScaleCompact:  return 0.88;
        case HBUiScaleLargeCar: return 1.16;
        default:                return 1.0;
    }
}

- (HBThemePalette *)currentPalette {
    return [HBThemePalette paletteForLight:self.isLightThemeActiveNow];
}

- (BOOL)isAppEnabledForCarPlay:(NSString *)bundleID {
    if (bundleID.length == 0) return NO;
    if (_allowAllAppsOnCarPlay) return YES;
    return [_enabledApps containsObject:bundleID];
}

- (void)setApp:(NSString *)bundleID enabled:(BOOL)enabled {
    if (bundleID.length == 0) return;
    NSMutableArray *m = [_enabledApps mutableCopy] ?: [NSMutableArray array];
    if (enabled) {
        if (![m containsObject:bundleID]) [m addObject:bundleID];
    } else {
        [m removeObject:bundleID];
    }
    _enabledApps = [m copy];
    [self save];
}

- (nullable NSString *)bundleIDForPaneIndex:(NSInteger)paneIndex {
    if (paneIndex < 0 || paneIndex >= (NSInteger)_paneApps.count) return nil;
    NSString *bid = _paneApps[paneIndex];
    return bid.length > 0 ? bid : nil;
}

- (void)setBundleID:(nullable NSString *)bundleID forPaneIndex:(NSInteger)paneIndex {
    if (paneIndex < 0 || paneIndex >= 4) return;
    NSMutableArray *m = [_paneApps mutableCopy];
    while (m.count < 4) [m addObject:@""];
    m[paneIndex] = bundleID ?: @"";
    _paneApps = [m copy];
    [self save];
}

- (void)swapPane:(NSInteger)indexA withPane:(NSInteger)indexB {
    if (indexA < 0 || indexA >= 4 || indexB < 0 || indexB >= 4 || indexA == indexB) return;
    NSMutableArray *m = [_paneApps mutableCopy];
    while (m.count < 4) [m addObject:@""];
    [m exchangeObjectAtIndex:indexA withObjectAtIndex:indexB];
    _paneApps = [m copy];
    [self save];
}

- (CGFloat)scaleForPaneIndex:(NSInteger)paneIndex {
    if (paneIndex < 0 || paneIndex >= (NSInteger)_paneScales.count) return 1.0;
    return [_paneScales[paneIndex] doubleValue];
}

- (CGFloat)cycleScaleForPaneIndex:(NSInteger)paneIndex {
    if (paneIndex < 0 || paneIndex >= 4) return 1.0;
    CGFloat cur = [self scaleForPaneIndex:paneIndex];
    CGFloat next = (cur > 0.95) ? 0.90 : ((cur > 0.80) ? 0.75 : 1.0);
    NSMutableArray *m = [_paneScales mutableCopy];
    while (m.count < 4) [m addObject:@(1.0)];
    m[paneIndex] = @(next);
    _paneScales = [m copy];
    [self save];
    return next;
}

- (void)recordCurrentAsRecentSetup {
    NSInteger panes = [HBLayoutEngine paneCountForLayout:_layoutMode];
    BOOL anyApp = NO;
    for (NSInteger i = 0; i < panes; i++) {
        if ([self bundleIDForPaneIndex:i].length > 0) { anyApp = YES; break; }
    }
    if (!anyApp) return;

    CGFloat roundedRatio = floor(_primarySplitRatio * 20.0 + 0.5) / 20.0;
    NSArray<NSString *> *activeSlice = [_paneApps subarrayWithRange:NSMakeRange(0, MIN(panes, (NSInteger)_paneApps.count))];

    NSMutableArray<NSDictionary *> *list = [_recentSetups mutableCopy] ?: [NSMutableArray array];
    NSMutableIndexSet *toRemove = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < list.count; i++) {
        NSDictionary *item = list[i];
        NSInteger itemLayout = [item[@"layout"] integerValue];
        CGFloat itemRatio = [item[@"ratio"] doubleValue];
        NSArray *itemApps = item[@"apps"];
        NSArray *itemSlice = ([itemApps isKindOfClass:[NSArray class]] && (NSInteger)itemApps.count >= panes)
            ? [itemApps subarrayWithRange:NSMakeRange(0, panes)] : @[];
        if (itemLayout == _layoutMode && [itemSlice isEqualToArray:activeSlice] && fabs(itemRatio - roundedRatio) < 0.04) {
            [toRemove addIndex:i];
        }
    }
    [list removeObjectsAtIndexes:toRemove];

    NSDictionary *entry = @{
        @"layout": @(_layoutMode),
        @"ratio": @(roundedRatio),
        @"apps": _paneApps ?: @[@"", @"", @"", @""],
        @"ts": @([[NSDate date] timeIntervalSince1970])
    };
    [list insertObject:entry atIndex:0];
    if (list.count > 4) {
        [list removeObjectsInRange:NSMakeRange(4, list.count - 4)];
    }
    _recentSetups = [list copy];
    [self save];
}

- (void)applyRecentSetup:(NSDictionary *)setup {
    if (![setup isKindOfClass:[NSDictionary class]]) return;
    NSInteger lay = [setup[@"layout"] integerValue];
    if (lay >= 0 && lay <= HBLayoutModeQuadGrid) _layoutMode = (HBLayoutMode)lay;
    if (setup[@"ratio"]) _primarySplitRatio = MIN(0.78, MAX(0.22, [setup[@"ratio"] doubleValue]));
    NSArray *apps = setup[@"apps"];
    if ([apps isKindOfClass:[NSArray class]]) {
        NSMutableArray *norm = [NSMutableArray arrayWithCapacity:4];
        for (NSInteger i = 0; i < 4; i++) {
            [norm addObject:(i < (NSInteger)apps.count && [apps[i] isKindOfClass:[NSString class]]) ? apps[i] : @""];
        }
        _paneApps = [norm copy];
    }
    [self recordCurrentAsRecentSetup];
}

- (void)saveParkingLatitude:(double)lat longitude:(double)lon {
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithContentsOfFile:[self prefsFilePath]] ?: [NSMutableDictionary dictionary];
    dict[kHBPrefParkLat] = @(lat);
    dict[kHBPrefParkLon] = @(lon);
    dict[kHBPrefParkTime] = @([[NSDate date] timeIntervalSince1970]);
    [dict writeToFile:[self prefsFilePath] atomically:YES];
}

- (nullable NSDictionary *)savedParkingLocation {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self prefsFilePath]];
    if (!dict[kHBPrefParkLat] || !dict[kHBPrefParkLon]) return nil;
    return @{
        @"lat": dict[kHBPrefParkLat],
        @"lon": dict[kHBPrefParkLon],
        @"time": dict[kHBPrefParkTime] ?: @(0)
    };
}

- (NSString *)exportToJSONString {
    NSDictionary *payload = @{
        @"version": @(15),
        @"layoutMode": @(_layoutMode),
        @"primaryRatio": @(_primarySplitRatio),
        @"dockPosition": @(_dockPosition),
        @"themeMode": @(_themeMode),
        @"uiScaleSize": @(_uiScaleSize),
        @"lowRAMSetting": @(_lowRAMSetting),
        @"maxActivePanes": @(_maxActivePanes),
        @"showPaneHeaders": @(_showPaneHeaders),
        @"showGPSSpeed": @(_showGPSSpeed),
        @"showMediaControls": @(_showMediaControls),
        @"showNowPlayingBar": @(_showNowPlayingBar),
        @"drivingGesturesEnabled": @(_drivingGesturesEnabled),
        @"deepSleepEnabled": @(_deepSleepEnabled),
        @"autoParkingPinEnabled": @(_autoParkingPinEnabled),
        @"enabledApps": _enabledApps ?: @[],
        @"paneApps": _paneApps ?: @[@"", @"", @"", @""],
        @"recentSetups": _recentSetups ?: @[]
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:NSJSONWritingPrettyPrinted error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
}

- (BOOL)importFromJSONString:(NSString *)jsonString {
    NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return NO;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = (NSDictionary *)obj;
    if (d[@"layoutMode"]) _layoutMode = (HBLayoutMode)[d[@"layoutMode"] integerValue];
    if (d[@"primaryRatio"]) _primarySplitRatio = MIN(0.78, MAX(0.22, [d[@"primaryRatio"] doubleValue]));
    if (d[@"dockPosition"]) _dockPosition = (HBDockPosition)[d[@"dockPosition"] integerValue];
    if (d[@"themeMode"]) _themeMode = (HBThemeMode)[d[@"themeMode"] integerValue];
    if (d[@"uiScaleSize"]) _uiScaleSize = (HBUiScaleSize)[d[@"uiScaleSize"] integerValue];
    if (d[@"lowRAMSetting"]) _lowRAMSetting = (HBLowRAMSetting)[d[@"lowRAMSetting"] integerValue];
    if (d[@"maxActivePanes"]) _maxActivePanes = MIN(4, MAX(1, [d[@"maxActivePanes"] integerValue]));
    if ([d[@"enabledApps"] isKindOfClass:[NSArray class]]) _enabledApps = [d[@"enabledApps"] copy];
    if ([d[@"paneApps"] isKindOfClass:[NSArray class]]) _paneApps = [d[@"paneApps"] copy];
    if ([d[@"recentSetups"] isKindOfClass:[NSArray class]]) _recentSetups = [d[@"recentSetups"] copy];
    [self save];
    return YES;
}

@end
