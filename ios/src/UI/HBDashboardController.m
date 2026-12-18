#import "HBDashboardController.h"
#import "HBPaneView.h"
#import "HBDockBar.h"
#import "HBAppPickerOverlay.h"
#import "Core/HBPreferences.h"
#import "Core/HBLayoutEngine.h"
#import "Core/HBSceneHostManager.h"
#import "Core/HBDriverAssist.h"
#import "HoBangPrivateHeaders.h"
#import "HBLogoData.h"
#import "HBIconData.h"
#import <objc/runtime.h>
#import <objc/message.h>

static const CGFloat kHBPaneSpacing = 7.0;

@interface HBDashboardWindow : UIWindow
@property (nonatomic, assign) BOOL minimizedMode;
@property (nonatomic, weak) UIButton *restorePillButton;
@end

@implementation HBDashboardWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.minimizedMode && self.restorePillButton && !self.restorePillButton.hidden) {
        CGPoint pillPt = [self convertPoint:point toView:self.restorePillButton];
        if ([self.restorePillButton pointInside:pillPt withEvent:event]) {
            return self.restorePillButton;
        }
        return nil;
    }
    return [super hitTest:point withEvent:event];
}

@end

@interface HBDashboardController () <HBPaneViewDelegate, HBDockBarDelegate>
@property (nonatomic, strong, nullable) UIWindow *overlayWindow;
@property (nonatomic, strong, nullable) FBSDisplayConfiguration *carDisplayConfig;
@property (nonatomic, weak, nullable) UIScreen *carScreen;
@property (nonatomic, assign) CGRect fullCarBounds;

@property (nonatomic, strong) UIImageView *wallpaperImageView;
@property (nonatomic, strong) UIView *wallpaperDimView;
@property (nonatomic, strong) UIView *workspaceView;
@property (nonatomic, strong) HBDockBar *dockBar;
@property (nonatomic, strong) NSMutableArray<HBPaneView *> *paneViews;
@property (nonatomic, strong) NSMutableArray<NSString *> *recentAppBundleIDs;
@property (nonatomic, strong) UIView *dividerHandle;
@property (nonatomic, strong) UIView *edgeLeftZone;
@property (nonatomic, strong) UIView *edgeRightZone;
@property (nonatomic, strong) UIButton *nowPlayingPill;
@property (nonatomic, strong) UILabel *hudPill;
@property (nonatomic, strong) UIButton *restorePillButton;
@property (nonatomic, strong, nullable) UIView *splashOverlay;

@property (nonatomic, strong, nullable) HBAppPickerOverlay *appPickerOverlay;
@property (nonatomic, strong, nullable) UIView *modalOverlay;

@property (nonatomic, strong, nullable) NSTimer *periodicTimer;
@property (nonatomic, strong) NSDateFormatter *clockFormatter;
@property (nonatomic, assign) CFTimeInterval tripStartTime;
@property (nonatomic, assign) NSInteger currentSpeedKmh;
@property (nonatomic, assign) NSInteger pickingForPaneIndex;
@property (nonatomic, assign) BOOL isMinimized;
@property (nonatomic, assign) BOOL isPrimaryDividerVertical;
@property (nonatomic, assign) CFTimeInterval lastDividerUpdateTime;
@property (nonatomic, assign) HBLayoutMode previousLayoutBeforeExpand;
@property (nonatomic, assign) NSInteger expandedPaneIndex;
@property (nonatomic, assign) CGFloat edgeStartVal;
@end

@implementation HBDashboardController

+ (instancetype)sharedInstance {
    static HBDashboardController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[HBDashboardController alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _paneViews = [NSMutableArray arrayWithCapacity:4];
        _recentAppBundleIDs = [NSMutableArray array];
        _pickingForPaneIndex = -1;
        _expandedPaneIndex = -1;
        _previousLayoutBeforeExpand = HBLayoutModeSplitHorizontal;
        _tripStartTime = CACurrentMediaTime();

        _clockFormatter = [[NSDateFormatter alloc] init];
        _clockFormatter.dateFormat = @"HH:mm";

        [UIDevice currentDevice].batteryMonitoringEnabled = YES;

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onPreferencesChanged)
                                                     name:HBPreferencesDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_periodicTimer invalidate];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    // Lớp ảnh nền cá nhân (từ Thư viện ảnh iPhone trong Cài đặt → HoBang)
    _wallpaperImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _wallpaperImageView.contentMode = UIViewContentModeScaleAspectFill;
    _wallpaperImageView.clipsToBounds = YES;
    _wallpaperImageView.hidden = YES;
    [self.view addSubview:_wallpaperImageView];

    _wallpaperDimView = [[UIView alloc] initWithFrame:CGRectZero];
    _wallpaperDimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _wallpaperDimView.userInteractionEnabled = NO;
    _wallpaperDimView.hidden = YES;
    [self.view addSubview:_wallpaperDimView];

    _workspaceView = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_workspaceView];

    for (NSInteger i = 0; i < 4; i++) {
        HBPaneView *pane = [[HBPaneView alloc] initWithPaneIndex:i];
        pane.delegate = self;
        pane.hidden = YES;
        [_workspaceView addSubview:pane];
        [_paneViews addObject:pane];
    }

    // Thanh kéo chỉnh tỷ lệ
    _dividerHandle = [[UIView alloc] initWithFrame:CGRectZero];
    _dividerHandle.backgroundColor = [UIColor clearColor];
    _dividerHandle.hidden = YES;
    [_dividerHandle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onDividerPan:)]];
    UIView *grip = [[UIView alloc] initWithFrame:CGRectZero];
    grip.tag = 901;
    grip.backgroundColor = [UIColor colorWithRed:0.39 green:0.45 blue:0.55 alpha:0.9];
    grip.layer.cornerRadius = 2.0;
    [_dividerHandle addSubview:grip];
    [_workspaceView addSubview:_dividerHandle];

    // Vùng cử chỉ không cần nhìn: mép trái (Độ sáng) & mép phải (Âm lượng)
    _edgeLeftZone = [[UIView alloc] initWithFrame:CGRectZero];
    _edgeLeftZone.backgroundColor = [UIColor clearColor];
    [_edgeLeftZone addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onEdgeLeftPan:)]];
    [_workspaceView addSubview:_edgeLeftZone];

    _edgeRightZone = [[UIView alloc] initWithFrame:CGRectZero];
    _edgeRightZone.backgroundColor = [UIColor clearColor];
    [_edgeRightZone addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onEdgeRightPan:)]];
    [_workspaceView addSubview:_edgeRightZone];

    // Thanh Now Playing Mini gọn ở mép dưới
    _nowPlayingPill = [UIButton buttonWithType:UIButtonTypeCustom];
    _nowPlayingPill.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.13 alpha:0.92];
    [_nowPlayingPill setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _nowPlayingPill.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    _nowPlayingPill.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _nowPlayingPill.contentEdgeInsets = UIEdgeInsetsMake(4, 12, 4, 12);
    _nowPlayingPill.layer.cornerRadius = 13.0;
    _nowPlayingPill.layer.borderWidth = 1.0;
    _nowPlayingPill.layer.borderColor = [UIColor colorWithRed:0.18 green:0.24 blue:0.36 alpha:1.0].CGColor;
    _nowPlayingPill.hidden = YES;
    [_nowPlayingPill addTarget:self action:@selector(onNowPlayingTapped) forControlEvents:UIControlEventTouchUpInside];
    [_workspaceView addSubview:_nowPlayingPill];

    // HUD Pill nổi giữa màn hình (tỷ lệ chia %, độ sáng, âm lượng)
    _hudPill = [[UILabel alloc] initWithFrame:CGRectZero];
    _hudPill.backgroundColor = [UIColor colorWithRed:0.06 green:0.09 blue:0.16 alpha:0.94];
    _hudPill.textColor = [UIColor whiteColor];
    _hudPill.font = [UIFont boldSystemFontOfSize:13.0];
    _hudPill.textAlignment = NSTextAlignmentCenter;
    _hudPill.layer.cornerRadius = 16.0;
    _hudPill.layer.borderWidth = 1.2;
    _hudPill.layer.borderColor = [UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0].CGColor;
    _hudPill.clipsToBounds = YES;
    _hudPill.hidden = YES;
    [_workspaceView addSubview:_hudPill];

    // Thanh Dock (vuốt sang phải trên Dock hoặc mép trái để hiện tất cả ứng dụng!)
    _dockBar = [[HBDockBar alloc] initWithFrame:CGRectZero];
    _dockBar.delegate = self;
    UISwipeGestureRecognizer *dockSwipeRight = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeRightForAllApps:)];
    dockSwipeRight.direction = UISwipeGestureRecognizerDirectionRight;
    [_dockBar addGestureRecognizer:dockSwipeRight];
    [self.view addSubview:_dockBar];

    UISwipeGestureRecognizer *viewSwipeRight = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeRightForAllApps:)];
    viewSwipeRight.direction = UISwipeGestureRecognizerDirectionRight;
    [self.view addGestureRecognizer:viewSwipeRight];

    // Nút tròn nổi mang logo ứng dụng (Hình 1) khi thu nhỏ về CarPlay gốc
    _restorePillButton = [UIButton buttonWithType:UIButtonTypeCustom];
    NSData *pillIconData = [NSData dataWithBytesNoCopy:(void *)kHBIconPNGBytes length:kHBIconPNGSize freeWhenDone:NO];
    UIImage *pillImg = [[UIImage imageWithData:pillIconData] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (pillImg) {
        [_restorePillButton setImage:pillImg forState:UIControlStateNormal];
        _restorePillButton.imageView.contentMode = UIViewContentModeScaleAspectFit;
        _restorePillButton.contentEdgeInsets = UIEdgeInsetsMake(7.0, 7.0, 7.0, 7.0);
    } else {
        [_restorePillButton setTitle:@"HB" forState:UIControlStateNormal];
        [_restorePillButton setTitleColor:[UIColor colorWithRed:0.95 green:0.84 blue:0.48 alpha:1.0] forState:UIControlStateNormal];
        _restorePillButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    }
    _restorePillButton.backgroundColor = [UIColor colorWithRed:0.05 green:0.07 blue:0.12 alpha:0.96];
    _restorePillButton.layer.cornerRadius = 22.0;
    _restorePillButton.layer.borderWidth = 1.5;
    _restorePillButton.layer.borderColor = [UIColor colorWithRed:0.83 green:0.69 blue:0.22 alpha:0.85].CGColor;
    _restorePillButton.clipsToBounds = YES;
    _restorePillButton.hidden = YES;
    [_restorePillButton addTarget:self action:@selector(onRestorePillTapped) forControlEvents:UIControlEventTouchUpInside];
    [_restorePillButton addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onRestorePillPan:)]];
    [self.view addSubview:_restorePillButton];
}

#pragma mark - CarPlay Splash Screen (Logo cá nhân + HoBang)

- (void)showSplashOverlay {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.showSplashScreen) return;
    if (self.splashOverlay) [self.splashOverlay removeFromSuperview];

    UIView *splash = [[UIView alloc] initWithFrame:self.view.bounds];
    splash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    splash.backgroundColor = [UIColor colorWithRed:0.03 green:0.04 blue:0.06 alpha:1.0];
    [splash addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSplash)]];

    CGFloat w = splash.bounds.size.width;
    CGFloat h = splash.bounds.size.height;
    CGFloat cx = w * 0.5;
    CGFloat cy = h * 0.5;

    NSData *logoData = [NSData dataWithBytesNoCopy:(void *)kHBLogoPNGBytes length:kHBLogoPNGSize freeWhenDone:NO];
    UIImage *logoImg = [UIImage imageWithData:logoData];
    CGFloat logoH = MIN(h * 0.52, 230.0);
    CGFloat logoW = MIN(w * 0.68, logoH * 1.6);

    if (logoImg) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:logoImg];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.frame = CGRectMake(cx - logoW * 0.5, cy - logoH * 0.5 - 24.0, logoW, logoH);
        [splash addSubview:iv];
    }

    // Dải sáng vàng kim sang trọng đồng bộ với logo
    CGFloat lineY = cy + logoH * 0.5 - 14.0;
    UIView *glow = [[UIView alloc] initWithFrame:CGRectMake(cx - 88.0, lineY, 176.0, 2.0)];
    glow.backgroundColor = [UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.95];
    glow.layer.cornerRadius = 1.0;
    [splash addSubview:glow];

    // Dòng chữ bên dưới: HoBang
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20.0, lineY + 12.0, w - 40.0, 30.0)];
    sub.textAlignment = NSTextAlignmentCenter;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:@"HoBang"];
    [attr addAttribute:NSKernAttributeName value:@(6.0) range:NSMakeRange(0, attr.length)];
    [attr addAttribute:NSFontAttributeName value:[UIFont systemFontOfSize:22.0 weight:UIFontWeightSemibold] range:NSMakeRange(0, attr.length)];
    [attr addAttribute:NSForegroundColorAttributeName value:[UIColor colorWithRed:0.95 green:0.87 blue:0.62 alpha:1.0] range:NSMakeRange(0, attr.length)];
    sub.attributedText = attr;
    [splash addSubview:sub];

    self.splashOverlay = splash;
    [self.view addSubview:splash];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf dismissSplash];
    });
}

- (void)dismissSplash {
    if (!self.splashOverlay) return;
    UIView *sp = self.splashOverlay;
    self.splashOverlay = nil;
    if ([HBPreferences sharedInstance].isLowRAMOptimizationActive) {
        [sp removeFromSuperview];
    } else {
        [UIView animateWithDuration:0.35 animations:^{
            sp.alpha = 0.0;
        } completion:^(BOOL finished) {
            [sp removeFromSuperview];
        }];
    }
}

#pragma mark - Attach / Detach CarPlay Screen

- (void)attachToCarScreen:(UIScreen *)carScreen {
    if (!carScreen || carScreen == [UIScreen mainScreen]) return;
    FBSDisplayConfiguration *cfg = [carScreen respondsToSelector:@selector(displayConfiguration)] ? [carScreen displayConfiguration] : nil;
    [self attachToCarDisplayConfig:cfg carScreen:carScreen];
}

- (void)attachToCarDisplayConfig:(nullable FBSDisplayConfiguration *)displayConfig carScreen:(nullable UIScreen *)carScreen {
    if (!displayConfig && (!carScreen || carScreen == [UIScreen mainScreen])) return;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.enabled) return;

    @try {
        self.carDisplayConfig = displayConfig;
        self.carScreen = carScreen;
        self.tripStartTime = CACurrentMediaTime();
        [[HBDriverAssist sharedInstance] exitDeepSleep];

        if (displayConfig) {
            [[HBSceneHostManager sharedInstance] updateCarDisplayConfiguration:displayConfig];
        } else if (carScreen && [carScreen respondsToSelector:@selector(displayConfiguration)]) {
            [[HBSceneHostManager sharedInstance] updateCarDisplayConfiguration:[carScreen displayConfiguration]];
        }

        CGRect targetBounds = CGRectZero;
        if (displayConfig && displayConfig.bounds.size.width > 100.0 && displayConfig.bounds.size.height > 100.0) {
            targetBounds = displayConfig.bounds;
        } else if (carScreen && carScreen.bounds.size.width > 100.0 && carScreen.bounds.size.height > 100.0) {
            targetBounds = carScreen.bounds;
        } else {
            targetBounds = CGRectMake(0, 0, 800.0, 480.0);
        }
        self.fullCarBounds = CGRectMake(0, 0, targetBounds.size.width, targetBounds.size.height);

        if (!self.overlayWindow) {
            UIWindow *win = nil;

            // 1. Ưu tiên UIRootSceneWindow trên SpringBoard (chuẩn CarPlayEnable — nổi trên CarPlayApp + nhận cảm ứng đầy đủ)
            Class rootSceneWinCls = objc_getClass("UIRootSceneWindow");
            SEL initDispSel = NSSelectorFromString(@"initWithDisplayConfiguration:");
            if (rootSceneWinCls && displayConfig && [rootSceneWinCls instancesRespondToSelector:initDispSel]) {
                @try {
                    win = ((UIWindow *(*)(id, SEL, id))objc_msgSend)([rootSceneWinCls alloc], initDispSel, displayConfig);
                } @catch (NSException *e) {
                    win = nil;
                }
            }

            // 2. Fallback qua UIWindowScene nếu có
            if (!win && carScreen) {
                for (UIScene *cs in [UIApplication sharedApplication].connectedScenes) {
                    if ([cs isKindOfClass:[UIWindowScene class]] && ((UIWindowScene *)cs).screen == carScreen) {
                        win = [[HBDashboardWindow alloc] initWithWindowScene:(UIWindowScene *)cs];
                        break;
                    }
                }
            }

            // 3. Fallback qua HBDashboardWindow gắn trực tiếp screen
            if (!win && carScreen) {
                HBDashboardWindow *hbWin = [[HBDashboardWindow alloc] initWithFrame:self.fullCarBounds];
                hbWin.screen = carScreen;
                win = hbWin;
            }

            if (!win) return;

            win.frame = self.fullCarBounds;
            win.windowLevel = 2000.0;
            win.backgroundColor = [UIColor clearColor];
            win.rootViewController = self;
            if ([win isKindOfClass:[HBDashboardWindow class]]) {
                ((HBDashboardWindow *)win).restorePillButton = self.restorePillButton;
            }
            self.overlayWindow = win;
        } else {
            self.overlayWindow.frame = self.fullCarBounds;
        }

        self.overlayWindow.hidden = NO;
        if ([self.overlayWindow isKindOfClass:[HBDashboardWindow class]]) {
            ((HBDashboardWindow *)self.overlayWindow).restorePillButton = self.restorePillButton;
        }
        self.restorePillButton.frame = CGRectMake(self.fullCarBounds.size.width - 56.0, 12.0, 44.0, 44.0);

        // Bắt đầu theo dõi GPS tốc độ + Đồng hồ + Now Playing + Watchdog RAM
        [self startLiveTelemetry];

        if (prefs.autoLaunchOnCarPlay) {
            [self setMinimized:NO];
            [self showSplashOverlay];
        } else {
            [self setMinimized:YES];
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] attachToCarDisplayConfig exception: %@", e);
    }
}

- (void)detachFromCarScreen {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    HBDriverAssist *assist = [HBDriverAssist sharedInstance];

    // Tự lưu vị trí đỗ xe (Auto Parking Pin) khi ngắt CarPlay / tắt máy xe
    if (prefs.autoParkingPinEnabled && assist.hasLocationFix) {
        [prefs saveParkingLatitude:assist.lastLatitude longitude:assist.lastLongitude];
    }

    [self.periodicTimer invalidate];
    self.periodicTimer = nil;
    [assist stopSpeedMonitoring];

    [[HBSceneHostManager sharedInstance] detachAllApps];
    [[HBSceneHostManager sharedInstance] updateCarDisplayConfiguration:nil];

    if (prefs.deepSleepEnabled) {
        [assist enterDeepSleep];
    }

    [self dismissOverlays];
    [self dismissSplash];
    if (self.overlayWindow) {
        self.overlayWindow.hidden = YES;
        self.overlayWindow.rootViewController = nil;
        self.overlayWindow = nil;
    }
    self.carScreen = nil;
    self.carDisplayConfig = nil;
}

- (void)startLiveTelemetry {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    __weak typeof(self) weakSelf = self;
    if (prefs.showGPSSpeed || prefs.autoParkingPinEnabled) {
        [[HBDriverAssist sharedInstance] startSpeedMonitoringWithUpdate:^(NSInteger kmh) {
            weakSelf.currentSpeedKmh = kmh;
            [weakSelf refreshClusterDisplay];
        }];
    }

    [self.periodicTimer invalidate];
    self.periodicTimer = [NSTimer scheduledTimerWithTimeInterval:15.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf refreshClusterDisplay];
        [weakSelf refreshNowPlaying];
        [weakSelf checkWatchdogRAM];
    }];
    [self refreshClusterDisplay];
    [self refreshNowPlaying];
}

- (void)refreshClusterDisplay {
    NSString *clock = [self.clockFormatter stringFromDate:[NSDate date]];
    float battLevel = [UIDevice currentDevice].batteryLevel;
    NSInteger battPct = (battLevel >= 0) ? (NSInteger)llround(battLevel * 100.0) : 100;
    BOOL hot = [[HBDriverAssist sharedInstance] isDeviceOverheating];
    NSString *battStr = hot ? [NSString stringWithFormat:@"%ld%% • NÓNG", (long)battPct] : [NSString stringWithFormat:@"%ld%%", (long)battPct];

    NSInteger elapsedMin = (NSInteger)((CACurrentMediaTime() - self.tripStartTime) / 60.0);
    NSString *tripStr = [NSString stringWithFormat:@"%02ld:%02ld", (long)(elapsedMin / 60), (long)(elapsedMin % 60)];

    [self.dockBar updateClock:clock speedKmh:self.currentSpeedKmh batteryText:battStr overheating:hot tripText:tripStr];
}

- (void)refreshNowPlaying {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.showNowPlayingBar) {
        self.nowPlayingPill.hidden = YES;
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[HBDriverAssist sharedInstance] fetchNowPlayingTitle:^(NSString * _Nullable text) {
        if (text.length > 0 && !weakSelf.isMinimized) {
            BOOL wasHidden = weakSelf.nowPlayingPill.hidden;
            [weakSelf.nowPlayingPill setTitle:text forState:UIControlStateNormal];
            [weakSelf.nowPlayingPill sizeToFit];
            CGFloat pw = MIN(weakSelf.workspaceView.bounds.size.width - 24.0, weakSelf.nowPlayingPill.bounds.size.width + 12.0);
            weakSelf.nowPlayingPill.frame = CGRectMake(
                (weakSelf.workspaceView.bounds.size.width - pw) * 0.5,
                weakSelf.workspaceView.bounds.size.height - 28.0,
                pw, 24.0
            );
            weakSelf.nowPlayingPill.hidden = NO;
            [weakSelf.workspaceView bringSubviewToFront:weakSelf.nowPlayingPill];
            if (wasHidden) [weakSelf layoutWorkspaceOnly];
        } else {
            BOOL wasVisible = !weakSelf.nowPlayingPill.hidden;
            weakSelf.nowPlayingPill.hidden = YES;
            if (wasVisible) [weakSelf layoutWorkspaceOnly];
        }
    }];
}

- (void)checkWatchdogRAM {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (!prefs.antiFreezeWatchdog) return;
    NSUInteger freeMB = [[HBDriverAssist sharedInstance] availableMemoryMB];
    if (freeMB > 0 && freeMB < 140) {
        [self handleMemoryWarning];
    }
}

- (void)showHudMessage:(NSString *)text {
    self.hudPill.text = text;
    [self.hudPill sizeToFit];
    CGFloat w = MAX(120.0, self.hudPill.bounds.size.width + 28.0);
    self.hudPill.frame = CGRectMake(
        (self.workspaceView.bounds.size.width - w) * 0.5,
        (self.workspaceView.bounds.size.height - 32.0) * 0.5,
        w, 32.0
    );
    self.hudPill.hidden = NO;
    [self.workspaceView bringSubviewToFront:self.hudPill];

    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideHudMessage) object:nil];
    [self performSelector:@selector(hideHudMessage) withObject:nil afterDelay:1.4];
}

- (void)hideHudMessage {
    self.hudPill.hidden = YES;
}

- (void)toggleOverlayVisibility {
    if (!self.overlayWindow) return;
    [self setMinimized:!self.isMinimized];
}

- (void)setMinimized:(BOOL)minimized {
    self.isMinimized = minimized;
    if ([self.overlayWindow isKindOfClass:[HBDashboardWindow class]]) {
        ((HBDashboardWindow *)self.overlayWindow).minimizedMode = minimized;
    }
    if (minimized) {
        [self dismissOverlays];
        self.view.backgroundColor = [UIColor clearColor];
        self.wallpaperImageView.hidden = YES;
        self.wallpaperDimView.hidden = YES;
        self.workspaceView.hidden = YES;
        self.dockBar.hidden = YES;
        self.restorePillButton.hidden = NO;
        // Thu nhỏ cửa sổ UIRootSceneWindow đúng bằng nút HB để chạm xuyên xuống CarPlay gốc mượt 100%
        if (![self.overlayWindow isKindOfClass:[HBDashboardWindow class]] && self.fullCarBounds.size.width > 100.0) {
            self.overlayWindow.frame = CGRectMake(self.fullCarBounds.size.width - 56.0, 12.0, 48.0, 48.0);
            self.restorePillButton.frame = CGRectMake(2.0, 2.0, 44.0, 44.0);
        } else {
            self.restorePillButton.frame = CGRectMake(self.fullCarBounds.size.width - 56.0, 12.0, 44.0, 44.0);
        }
        if ([HBPreferences sharedInstance].isLowRAMOptimizationActive) {
            [[HBSceneHostManager sharedInstance] detachAllApps];
        }
    } else {
        if (self.fullCarBounds.size.width > 100.0) {
            self.overlayWindow.frame = self.fullCarBounds;
        }
        self.workspaceView.hidden = NO;
        self.dockBar.hidden = NO;
        self.restorePillButton.hidden = YES;
        [self refreshDashboardLayoutAndScenes];
    }
}

- (void)onPreferencesChanged {
    if (!self.overlayWindow) return;
    if (![HBPreferences sharedInstance].enabled) { [self detachFromCarScreen]; return; }
    if (!self.isMinimized) [self refreshDashboardLayoutAndScenes];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.isMinimized) [self layoutWorkspaceOnly];
}

- (void)layoutWorkspaceOnly {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    HBThemePalette *pal = [prefs currentPalette];
    CGRect bounds = self.view.bounds;
    if (bounds.size.width < 10 || bounds.size.height < 10) return;

    UIImage *wallpaperImg = [prefs loadCustomWallpaperImage];
    BOOL hasWallpaper = (wallpaperImg != nil);
    self.wallpaperImageView.frame = bounds;
    self.wallpaperDimView.frame = bounds;
    if (hasWallpaper) {
        self.wallpaperImageView.image = wallpaperImg;
        self.wallpaperImageView.hidden = NO;
        self.wallpaperDimView.hidden = NO;
        self.wallpaperDimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:((CGFloat)prefs.wallpaperDimLevel / 100.0)];
        self.view.backgroundColor = pal.bg;
        self.workspaceView.backgroundColor = [UIColor clearColor];
    } else {
        self.wallpaperImageView.image = nil;
        self.wallpaperImageView.hidden = YES;
        self.wallpaperDimView.hidden = YES;
        self.view.backgroundColor = pal.bg;
        self.workspaceView.backgroundColor = pal.bg;
    }

    CGFloat mult = prefs.uiScaleMultiplier;
    CGFloat dockW = floor(68.0 * mult);
    CGFloat dockH = floor(54.0 * mult);

    self.dockBar.hidden = !prefs.showDockBar;
    self.dockBar.dockPosition = prefs.dockPosition;
    CGRect dockFrame = CGRectZero;
    CGRect contentFrame = bounds;

    if (prefs.showDockBar) {
        switch (prefs.dockPosition) {
            case HBDockPositionLeft:
                dockFrame = CGRectMake(0, 0, dockW, bounds.size.height);
                contentFrame = CGRectMake(dockW, 0, bounds.size.width - dockW, bounds.size.height);
                break;
            case HBDockPositionRight:
                dockFrame = CGRectMake(bounds.size.width - dockW, 0, dockW, bounds.size.height);
                contentFrame = CGRectMake(0, 0, bounds.size.width - dockW, bounds.size.height);
                break;
            case HBDockPositionBottom:
                dockFrame = CGRectMake(0, bounds.size.height - dockH, bounds.size.width, dockH);
                contentFrame = CGRectMake(0, 0, bounds.size.width, bounds.size.height - dockH);
                break;
        }
    }

    self.dockBar.frame = dockFrame;
    self.workspaceView.frame = contentFrame;
    [self ensureInitialRecentApps];
    [self.dockBar updateRecentAppBundleIDs:self.recentAppBundleIDs];
    [self.dockBar applyPalette:pal
                        locked:prefs.layoutLocked
                    showRecent:prefs.showMediaControls
                       showGPS:prefs.showGPSSpeed
                     showClock:prefs.showClockAndBattery
                     showVoice:prefs.showVoiceButton
                      showLock:prefs.showLockButton
                        lowRAM:prefs.isLowRAMOptimizationActive
                   translucent:hasWallpaper];

    // Vùng cử chỉ vuốt mép trái / phải
    self.edgeLeftZone.hidden = (!prefs.drivingGesturesEnabled && !prefs.swipeRightAllAppsEnabled);
    self.edgeRightZone.hidden = !prefs.drivingGesturesEnabled;
    self.edgeLeftZone.frame = CGRectMake(0, 34, 22, MAX(40, contentFrame.size.height - 68));
    self.edgeRightZone.frame = CGRectMake(contentFrame.size.width - 22, 34, 22, MAX(40, contentFrame.size.height - 68));

    HBLayoutMode activeMode = prefs.layoutMode;
    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    if ([HBLayoutEngine paneCountForLayout:activeMode] > maxPanes) {
        activeMode = (maxPanes <= 1) ? HBLayoutModeSingleFull : HBLayoutModeSplitHorizontal;
    }

    CGFloat bottomReserve = (!self.nowPlayingPill.hidden && prefs.showNowPlayingBar) ? 30.0 : 0.0;
    CGRect inner = CGRectMake(6.0, 6.0, MAX(10.0, self.workspaceView.bounds.size.width - 12.0), MAX(10.0, self.workspaceView.bounds.size.height - 12.0 - bottomReserve));
    HBLayoutResult *layout = [HBLayoutEngine computeLayout:activeMode
                                             contentBounds:inner
                                              primaryRatio:prefs.primarySplitRatio
                                            secondaryRatio:prefs.secondarySplitRatio
                                                   spacing:kHBPaneSpacing];

    NSInteger visibleCount = (NSInteger)layout.paneFrames.count;
    for (NSInteger i = 0; i < 4; i++) {
        HBPaneView *pane = self.paneViews[i];
        [pane applyPalette:pal];
        pane.headerVisible = prefs.showPaneHeaders;
        pane.locked = prefs.layoutLocked;
        CGFloat sc = [prefs scaleForPaneIndex:i];
        [pane setScalePercent:(NSInteger)llround(sc * 100.0)];

        if (i < visibleCount) {
            pane.hidden = NO;
            pane.frame = [layout.paneFrames[i] CGRectValue];
            [pane layoutIfNeeded];
            if (pane.currentBundleID.length > 0) {
                [[HBSceneHostManager sharedInstance] updateFrame:[pane sceneHostingFrame] scale:sc forBundleID:pane.currentBundleID];
            }
        } else {
            pane.hidden = YES;
            if (pane.currentBundleID.length > 0) {
                [[HBSceneHostManager sharedInstance] detachAppWithBundleID:pane.currentBundleID suspendProcess:YES];
            }
        }
    }

    self.isPrimaryDividerVertical = layout.primaryDividerIsVertical;
    self.dividerHandle.hidden = (!layout.hasPrimaryDivider || prefs.layoutLocked);
    if (!self.dividerHandle.hidden) {
        self.dividerHandle.frame = layout.primaryDividerFrame;
        [self.workspaceView bringSubviewToFront:self.dividerHandle];
        UIView *grip = [self.dividerHandle viewWithTag:901];
        grip.frame = layout.primaryDividerIsVertical
            ? CGRectMake((self.dividerHandle.bounds.size.width - 4.0) * 0.5, (self.dividerHandle.bounds.size.height - 42.0) * 0.5, 4.0, 42.0)
            : CGRectMake((self.dividerHandle.bounds.size.width - 42.0) * 0.5, (self.dividerHandle.bounds.size.height - 4.0) * 0.5, 42.0, 4.0);
    }

    [self.workspaceView bringSubviewToFront:self.edgeLeftZone];
    [self.workspaceView bringSubviewToFront:self.edgeRightZone];
    [self.workspaceView bringSubviewToFront:self.nowPlayingPill];
    [self.workspaceView bringSubviewToFront:self.hudPill];
}

- (void)refreshDashboardLayoutAndScenes {
    [self layoutWorkspaceOnly];
    HBPreferences *prefs = [HBPreferences sharedInstance];
    HBLayoutMode activeMode = prefs.layoutMode;
    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    if ([HBLayoutEngine paneCountForLayout:activeMode] > maxPanes) {
        activeMode = (maxPanes <= 1) ? HBLayoutModeSingleFull : HBLayoutModeSplitHorizontal;
    }

    NSInteger visibleCount = [HBLayoutEngine paneCountForLayout:activeMode];
    for (NSInteger i = 0; i < visibleCount; i++) {
        NSString *bid = [prefs bundleIDForPaneIndex:i];
        HBPaneView *pane = self.paneViews[i];
        if (bid.length > 0) [self loadBundleID:bid intoPane:pane];
        else [pane setAssignedBundleID:nil displayName:nil];
    }
}

- (NSString *)displayNameForBundleID:(NSString *)bid {
    Class cls = objc_getClass("LSApplicationProxy");
    if (cls && [cls respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
        LSApplicationProxy *p = [cls applicationProxyForIdentifier:bid];
        if (p && [p respondsToSelector:@selector(localizedName)] && p.localizedName.length > 0) return p.localizedName;
    }
    return bid;
}

- (void)ensureInitialRecentApps {
    if (self.recentAppBundleIDs.count >= 3) return;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    for (NSString *bid in prefs.paneApps) {
        if (bid.length > 0 && ![self.recentAppBundleIDs containsObject:bid]) {
            [self.recentAppBundleIDs addObject:bid];
        }
        if (self.recentAppBundleIDs.count >= 3) return;
    }
    for (NSString *bid in prefs.enabledApps) {
        if (bid.length > 0 && ![self.recentAppBundleIDs containsObject:bid]) {
            [self.recentAppBundleIDs addObject:bid];
        }
        if (self.recentAppBundleIDs.count >= 3) return;
    }
}

- (void)recordRecentAppBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) return;
    [self.recentAppBundleIDs removeObject:bundleID];
    [self.recentAppBundleIDs insertObject:bundleID atIndex:0];
    while (self.recentAppBundleIDs.count > 3) {
        [self.recentAppBundleIDs removeLastObject];
    }
    [self.dockBar updateRecentAppBundleIDs:self.recentAppBundleIDs];
}

- (void)loadBundleID:(NSString *)bundleID intoPane:(HBPaneView *)pane {
    if (bundleID.length == 0 || !pane) return;
    [self recordRecentAppBundleID:bundleID];
    for (HBPaneView *other in self.paneViews) {
        if (other != pane && [other.currentBundleID isEqualToString:bundleID]) {
            [other setAssignedBundleID:nil displayName:nil];
            [[HBPreferences sharedInstance] setBundleID:nil forPaneIndex:other.paneIndex];
        }
    }
    [pane setAssignedBundleID:bundleID displayName:[self displayNameForBundleID:bundleID]];
    [pane setStatusMessage:nil];
    [pane setLoading:YES];
    CGFloat sc = [[HBPreferences sharedInstance] scaleForPaneIndex:pane.paneIndex];
    [[HBSceneHostManager sharedInstance] hostAppWithBundleID:bundleID
                                                      inView:pane.sceneContainerView
                                                       frame:[pane sceneHostingFrame]
                                                       scale:sc
                                                  completion:^(BOOL success) {
        [pane setLoading:NO];
        if (!success) {
            [pane setStatusMessage:@"Không mở được ứng dụng.\nHãy mở khóa iPhone rồi chạm nút đổi app để thử lại."];
        }
    }];
}

- (void)applyLayoutMode:(HBLayoutMode)mode resetRatio:(BOOL)resetRatio {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    if ([HBLayoutEngine paneCountForLayout:mode] > maxPanes) {
        mode = (maxPanes <= 1) ? HBLayoutModeSingleFull : HBLayoutModeSplitHorizontal;
    }
    prefs.layoutMode = mode;
    if (resetRatio) prefs.primarySplitRatio = [HBLayoutEngine defaultPrimaryRatioForLayout:mode];
    [prefs recordCurrentAsRecentSetup];
    [self refreshDashboardLayoutAndScenes];
}

- (void)handleMemoryWarning {
    if (self.isMinimized) { [[HBSceneHostManager sharedInstance] detachAllApps]; return; }
    NSString *primary = self.paneViews.firstObject.currentBundleID;
    [[HBSceneHostManager sharedInstance] handleLowMemoryKeepPrimaryBundleID:primary];
    for (NSInteger i = 1; i < 4; i++) {
        HBPaneView *pane = self.paneViews[i];
        if (pane.currentBundleID.length > 0 && ![pane.currentBundleID isEqualToString:primary]) {
            [pane setAssignedBundleID:nil displayName:nil];
        }
    }
    [self showHudMessage:@"Watchdog: Đã giải phóng RAM, ưu tiên giữ Ô 1"];
}

#pragma mark - Gestures (Divider + Blind Edge Swipes + Restore Pill)

- (void)onDividerPan:(UIPanGestureRecognizer *)g {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (prefs.layoutLocked) return;

    CGPoint pt = [g locationInView:self.workspaceView];
    CGRect b = self.workspaceView.bounds;
    if (b.size.width < 10 || b.size.height < 10) return;

    UIView *grip = [self.dividerHandle viewWithTag:901];
    if (g.state == UIGestureRecognizerStateBegan) {
        grip.backgroundColor = [prefs currentPalette].accent;
    }

    CGFloat ratio = self.isPrimaryDividerVertical ? (pt.x / b.size.width) : (pt.y / b.size.height);
    ratio = MIN(0.78, MAX(0.22, ratio));
    prefs.primarySplitRatio = ratio;

    NSInteger a = (NSInteger)llround(ratio * 100.0);
    [self showHudMessage:self.isPrimaryDividerVertical
        ? [NSString stringWithFormat:@"%ld%%  |  %ld%%", (long)a, (long)(100 - a)]
        : [NSString stringWithFormat:@"%ld%%  /  %ld%%", (long)a, (long)(100 - a)]];

    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval minInt = prefs.isLowRAMOptimizationActive ? 0.066 : 0.033;
    if (g.state == UIGestureRecognizerStateEnded || (now - self.lastDividerUpdateTime) >= minInt) {
        self.lastDividerUpdateTime = now;
        [self layoutWorkspaceOnly];
    }
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        grip.backgroundColor = [UIColor colorWithRed:0.39 green:0.45 blue:0.55 alpha:0.9];
        [prefs recordCurrentAsRecentSetup];
    }
}

- (void)onEdgeLeftPan:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        self.edgeStartVal = [[HBDriverAssist sharedInstance] currentScreenBrightness];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGPoint tr = [g translationInView:self.workspaceView];
        // Vuốt ngang sang phải từ mép trái -> mở ngăn kéo Tất cả ứng dụng
        if ([HBPreferences sharedInstance].swipeRightAllAppsEnabled && tr.x > 46.0 && fabs(tr.x) > fabs(tr.y) * 1.4) {
            g.enabled = NO;
            g.enabled = YES;
            [self openAllAppsDrawerAnimated:YES];
            return;
        }
        if ([HBPreferences sharedInstance].drivingGesturesEnabled && fabs(tr.y) > fabs(tr.x)) {
            CGFloat dy = -tr.y;
            CGFloat target = MIN(1.0, MAX(0.08, self.edgeStartVal + dy / 240.0));
            [[HBDriverAssist sharedInstance] setScreenBrightness:target];
            [self showHudMessage:[NSString stringWithFormat:@"Độ sáng: %ld%%", (long)llround(target * 100.0)]];
        }
    }
}

- (void)onSwipeRightForAllApps:(UISwipeGestureRecognizer *)g {
    if (self.isMinimized || self.appPickerOverlay != nil) return;
    if (![HBPreferences sharedInstance].swipeRightAllAppsEnabled) return;
    [self openAllAppsDrawerAnimated:YES];
}

- (void)openAllAppsDrawerAnimated:(BOOL)animated {
    [self dismissOverlays];
    HBPreferences *prefs = [HBPreferences sharedInstance];
    HBLayoutMode activeMode = prefs.layoutMode;
    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    if ([HBLayoutEngine paneCountForLayout:activeMode] > maxPanes) {
        activeMode = (maxPanes <= 1) ? HBLayoutModeSingleFull : HBLayoutModeSplitHorizontal;
    }
    NSInteger visibleCount = [HBLayoutEngine paneCountForLayout:activeMode];
    NSInteger defaultPane = 0;
    for (NSInteger i = 0; i < visibleCount; i++) {
        if (self.paneViews[i].currentBundleID.length == 0) {
            defaultPane = i;
            break;
        }
    }

    HBAppPickerOverlay *drawer = [[HBAppPickerOverlay alloc] initWithFrame:self.view.bounds];
    drawer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [drawer reloadAllInstalledAppsForPaneIndex:defaultPane visiblePaneCount:visibleCount];

    __weak typeof(self) weakSelf = self;
    drawer.onSelectAppForPane = ^(NSString *bid, NSString *name, NSInteger paneIdx) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        [s dismissOverlays];
        if (paneIdx >= 0 && paneIdx < 4) {
            HBPreferences *p = [HBPreferences sharedInstance];
            [p setBundleID:bid forPaneIndex:paneIdx];
            [p recordCurrentAsRecentSetup];
            [s loadBundleID:bid intoPane:s.paneViews[paneIdx]];
        }
    };
    drawer.onCancel = ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        HBAppPickerOverlay *cur = s.appPickerOverlay;
        if (cur) {
            [cur dismissAnimatedWithCompletion:^{
                [s dismissOverlays];
            }];
        } else {
            [s dismissOverlays];
        }
    };

    self.appPickerOverlay = drawer;
    [self.view addSubview:drawer];
    [drawer presentAnimatedFromLeft:animated];
}

- (void)onEdgeRightPan:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        self.edgeStartVal = [[HBDriverAssist sharedInstance] currentSystemVolume];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = -[g translationInView:self.workspaceView].y;
        float target = (float)MIN(1.0, MAX(0.0, self.edgeStartVal + dy / 240.0));
        [[HBDriverAssist sharedInstance] setSystemVolume:target];
        [self showHudMessage:[NSString stringWithFormat:@"Âm lượng: %ld%%", (long)llround(target * 100.0)]];
    }
}

- (void)onNowPlayingTapped {
    [[HBDriverAssist sharedInstance] sendMediaCommand:HBMediaCommandTogglePlayPause];
    [self showHudMessage:@"⏯ Phát / Tạm dừng nhạc"];
}

- (void)onRestorePillTapped { [self setMinimized:NO]; }

- (void)onRestorePillPan:(UIPanGestureRecognizer *)g {
    CGPoint pt = [g locationInView:self.view];
    CGFloat hw = self.restorePillButton.bounds.size.width * 0.5;
    CGFloat hh = self.restorePillButton.bounds.size.height * 0.5;
    self.restorePillButton.center = CGPointMake(
        MIN(self.view.bounds.size.width - hw - 6.0, MAX(hw + 6.0, pt.x)),
        MIN(self.view.bounds.size.height - hh - 6.0, MAX(hh + 6.0, pt.y))
    );
}

#pragma mark - HBPaneViewDelegate

- (void)paneViewDidRequestAppPicker:(HBPaneView *)paneView {
    [self dismissOverlays];
    self.pickingForPaneIndex = paneView.paneIndex;

    HBAppPickerOverlay *picker = [[HBAppPickerOverlay alloc] initWithFrame:self.view.bounds];
    picker.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [picker reloadAppsForPaneIndex:paneView.paneIndex];

    __weak typeof(self) weakSelf = self;
    picker.onSelectApp = ^(NSString *bid, NSString *name) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        NSInteger idx = s.pickingForPaneIndex;
        [s dismissOverlays];
        if (idx >= 0 && idx < 4) {
            HBPreferences *prefs = [HBPreferences sharedInstance];
            [prefs setBundleID:bid forPaneIndex:idx];
            [prefs recordCurrentAsRecentSetup];
            [s loadBundleID:bid intoPane:s.paneViews[idx]];
        }
    };
    picker.onCancel = ^{ [weakSelf dismissOverlays]; };

    self.appPickerOverlay = picker;
    [self.view addSubview:picker];
}

- (void)paneViewDidRequestCloseApp:(HBPaneView *)paneView {
    if (paneView.currentBundleID.length > 0) {
        [[HBSceneHostManager sharedInstance] detachAppWithBundleID:paneView.currentBundleID suspendProcess:YES];
    }
    [[HBPreferences sharedInstance] setBundleID:nil forPaneIndex:paneView.paneIndex];
    [paneView setAssignedBundleID:nil displayName:nil];
}

- (void)paneViewDidRequestFullscreenToggle:(HBPaneView *)paneView {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (prefs.layoutMode == HBLayoutModeSingleFull && self.expandedPaneIndex >= 0) {
        if (self.expandedPaneIndex != 0) [prefs swapPane:0 withPane:self.expandedPaneIndex];
        self.expandedPaneIndex = -1;
        [self applyLayoutMode:self.previousLayoutBeforeExpand resetRatio:NO];
    } else {
        self.previousLayoutBeforeExpand = prefs.layoutMode;
        self.expandedPaneIndex = paneView.paneIndex;
        if (paneView.paneIndex != 0) [prefs swapPane:0 withPane:paneView.paneIndex];
        [self applyLayoutMode:HBLayoutModeSingleFull resetRatio:NO];
    }
}

- (void)paneViewDidRequestCycleScale:(HBPaneView *)paneView {
    CGFloat sc = [[HBPreferences sharedInstance] cycleScaleForPaneIndex:paneView.paneIndex];
    NSInteger pct = (NSInteger)llround(sc * 100.0);
    [paneView setScalePercent:pct];
    if (paneView.currentBundleID.length > 0) {
        [[HBSceneHostManager sharedInstance] updateFrame:[paneView sceneHostingFrame] scale:sc forBundleID:paneView.currentBundleID];
    }
    [self showHudMessage:[NSString stringWithFormat:@"Ô %ld: Tỉ lệ %ld%%", (long)(paneView.paneIndex + 1), (long)pct]];
}

#pragma mark - HBDockBarDelegate

- (void)dockBarDidTapCluster:(HBDockBar *)dockBar {
    [self dismissOverlays];
    HBPreferences *prefs = [HBPreferences sharedInstance];
    NSDictionary *park = [prefs savedParkingLocation];

    UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.75];

    CGFloat pw = MIN(360.0, self.view.bounds.size.width - 40.0);
    CGFloat ph = 210.0;
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((self.view.bounds.size.width - pw) * 0.5, (self.view.bounds.size.height - ph) * 0.5, pw, ph)];
    panel.backgroundColor = [UIColor colorWithRed:0.07 green:0.09 blue:0.13 alpha:1.0];
    panel.layer.cornerRadius = 16.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.18 green:0.22 blue:0.32 alpha:1.0].CGColor;
    [overlay addSubview:panel];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 12, pw - 52, 24)];
    title.text = @"Chuyến đi & Vị trí đỗ xe";
    title.font = [UIFont boldSystemFontOfSize:14.0];
    title.textColor = [UIColor whiteColor];
    [panel addSubview:title];

    UIButton *closeB = [self makeModalCloseButtonAtX:pw - 38 y:10];
    [panel addSubview:closeB];

    UIButton *saveBtn = [self makeModalActionButton:@"Lưu vị trí đỗ xe hiện tại (GPS)" bg:[UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0] frame:CGRectMake(14, 48, pw - 28, 40)];
    [saveBtn addTarget:self action:@selector(onSaveParkingNow) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:saveBtn];

    UIButton *findBtn = [self makeModalActionButton:(park ? @"Mở bản đồ tìm xe đã đỗ" : @"Chưa có vị trí đỗ xe đã lưu") bg:[UIColor colorWithRed:0.09 green:0.64 blue:0.29 alpha:1.0] frame:CGRectMake(14, 96, pw - 28, 40)];
    findBtn.enabled = (park != nil);
    findBtn.alpha = park ? 1.0 : 0.45;
    [findBtn addTarget:self action:@selector(onFindParkingNow) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:findBtn];

    UIButton *resetBtn = [self makeModalActionButton:@"Đặt lại đồng hồ chuyến đi (00:00)" bg:[UIColor colorWithRed:0.14 green:0.17 blue:0.25 alpha:1.0] frame:CGRectMake(14, 144, pw - 28, 38)];
    [resetBtn addTarget:self action:@selector(onResetTripNow) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:resetBtn];

    self.modalOverlay = overlay;
    [self.view addSubview:overlay];
}

- (void)onSaveParkingNow {
    HBDriverAssist *a = [HBDriverAssist sharedInstance];
    [self dismissOverlays];
    if (a.hasLocationFix) {
        [[HBPreferences sharedInstance] saveParkingLatitude:a.lastLatitude longitude:a.lastLongitude];
        [self showHudMessage:@"Đã lưu vị trí đỗ xe hiện tại"];
    } else {
        [self showHudMessage:@"Chưa có tín hiệu GPS"];
    }
}

- (void)onFindParkingNow {
    NSDictionary *p = [[HBPreferences sharedInstance] savedParkingLocation];
    [self dismissOverlays];
    if (p) {
        [[HBDriverAssist sharedInstance] openParkingDirectionsForLat:[p[@"lat"] doubleValue] lon:[p[@"lon"] doubleValue]];
    }
}

- (void)onResetTripNow {
    self.tripStartTime = CACurrentMediaTime();
    [self dismissOverlays];
    [self refreshClusterDisplay];
    [self showHudMessage:@"Đã đặt lại đồng hồ chuyến đi"];
}

- (void)dockBarDidTapLayoutMenu:(HBDockBar *)dockBar {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (prefs.layoutLocked) { [self showHudMessage:@"🔒 Đang khóa bố cục"]; return; }
    [self dismissOverlays];

    UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.76];

    CGFloat pw = MIN(490.0, self.view.bounds.size.width - 36.0);
    CGFloat ph = MIN(340.0, self.view.bounds.size.height - 24.0);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((self.view.bounds.size.width - pw) * 0.5, (self.view.bounds.size.height - ph) * 0.5, pw, ph)];
    panel.backgroundColor = [UIColor colorWithRed:0.07 green:0.09 blue:0.13 alpha:1.0];
    panel.layer.cornerRadius = 16.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.18 green:0.22 blue:0.32 alpha:1.0].CGColor;
    [overlay addSubview:panel];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, pw - 52, 24)];
    title.text = @"Chia màn hình & Setup gần nhất";
    title.font = [UIFont boldSystemFontOfSize:14.0];
    title.textColor = [UIColor whiteColor];
    [panel addSubview:title];

    [panel addSubview:[self makeModalCloseButtonAtX:pw - 38 y:8]];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(10, 42, pw - 20, ph - 50)];
    [panel addSubview:scroll];

    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    CGFloat y = 0;

    // 1. Setup chia màn hình gần nhất
    NSArray<NSDictionary *> *recents = prefs.recentSetups;
    if (recents.count > 0) {
        UILabel *rHdr = [[UILabel alloc] initWithFrame:CGRectMake(4, y, scroll.bounds.size.width - 8, 16)];
        rHdr.text = @"SETUP CHIA MÀN HÌNH GẦN NHẤT";
        rHdr.font = [UIFont boldSystemFontOfSize:10.0];
        rHdr.textColor = [UIColor colorWithRed:0.38 green:0.65 blue:0.98 alpha:1.0];
        [scroll addSubview:rHdr];
        y += 20;

        CGFloat colW = (scroll.bounds.size.width - 8) * 0.5;
        NSInteger shown = 0;
        for (NSInteger i = 0; i < (NSInteger)recents.count; i++) {
            NSDictionary *item = recents[i];
            HBLayoutMode lay = (HBLayoutMode)[item[@"layout"] integerValue];
            if ([HBLayoutEngine paneCountForLayout:lay] > maxPanes) continue;

            NSInteger pct = (NSInteger)llround([item[@"ratio"] doubleValue] * 100.0);
            NSString *ratioStr = ([HBLayoutEngine paneCountForLayout:lay] > 1) ? [NSString stringWithFormat:@" (%ld/%ld%%)", (long)pct, (long)(100 - pct)] : @"";

            NSMutableArray *names = [NSMutableArray array];
            NSArray *apps = item[@"apps"];
            for (NSInteger k = 0; k < [HBLayoutEngine paneCountForLayout:lay] && k < (NSInteger)apps.count; k++) {
                NSString *bid = apps[k];
                if (bid.length > 0) [names addObject:[self displayNameForBundleID:bid]];
            }
            NSString *label = [NSString stringWithFormat:@"%@%@\n%@", [HBLayoutEngine displayNameForLayout:lay], ratioStr, names.count ? [names componentsJoinedByString:@" + "] : @"Ô trống"];

            NSInteger col = shown % 2;
            NSInteger row = shown / 2;
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.frame = CGRectMake(col * (colW + 8), y + row * 48, colW, 42);
            b.tag = 500 + i;
            b.backgroundColor = [UIColor colorWithRed:0.09 green:0.13 blue:0.20 alpha:1.0];
            b.layer.cornerRadius = 10.0;
            b.layer.borderWidth = 1.0;
            b.layer.borderColor = [UIColor colorWithRed:0.16 green:0.25 blue:0.40 alpha:1.0].CGColor;
            b.titleLabel.numberOfLines = 2;
            b.titleLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            b.contentEdgeInsets = UIEdgeInsetsMake(2, 8, 2, 8);
            [b setTitle:label forState:UIControlStateNormal];
            [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            [b addTarget:self action:@selector(onRecentSetupTapped:) forControlEvents:UIControlEventTouchUpInside];
            [scroll addSubview:b];
            shown++;
        }
        y += ((shown + 1) / 2) * 48 + 6;
    }

    // 2. 6 kiểu chia màn hình chuẩn (không trùng lặp)
    UILabel *lHdr = [[UILabel alloc] initWithFrame:CGRectMake(4, y, scroll.bounds.size.width - 8, 16)];
    lHdr.text = @"CHỌN KIỂU CHIA MÀN HÌNH (6 KIỂU)";
    lHdr.font = [UIFont boldSystemFontOfSize:10.0];
    lHdr.textColor = [UIColor colorWithRed:0.58 green:0.64 blue:0.72 alpha:1.0];
    [scroll addSubview:lHdr];
    y += 20;

    CGFloat colW = (scroll.bounds.size.width - 8) * 0.5;
    for (NSInteger m = 0; m < 6; m++) {
        HBLayoutMode mode = (HBLayoutMode)m;
        BOOL allowed = ([HBLayoutEngine paneCountForLayout:mode] <= maxPanes);
        BOOL sel = (prefs.layoutMode == mode);
        NSInteger col = m % 2;
        NSInteger row = m / 2;

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(col * (colW + 8), y + row * 44, colW, 38);
        btn.tag = m;
        btn.layer.cornerRadius = 10.0;
        btn.backgroundColor = sel ? [UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0] : [UIColor colorWithRed:0.11 green:0.13 blue:0.20 alpha:1.0];
        btn.alpha = allowed ? 1.0 : 0.35;
        btn.enabled = allowed;
        btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
        btn.titleLabel.adjustsFontSizeToFitWidth = YES;
        btn.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
        [btn setTitle:[NSString stringWithFormat:@"%@  %@", [HBLayoutEngine shortIconLabelForLayout:mode], [HBLayoutEngine displayNameForLayout:mode]] forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(onLayoutChoiceTapped:) forControlEvents:UIControlEventTouchUpInside];
        [scroll addSubview:btn];
    }
    scroll.contentSize = CGSizeMake(scroll.bounds.size.width, y + 3 * 44 + 8);

    self.modalOverlay = overlay;
    [self.view addSubview:overlay];
}

- (void)onRecentSetupTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 500;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (idx >= 0 && idx < (NSInteger)prefs.recentSetups.count) {
        NSDictionary *setup = prefs.recentSetups[idx];
        [self dismissOverlays];
        self.expandedPaneIndex = -1;
        [prefs applyRecentSetup:setup];
        [self refreshDashboardLayoutAndScenes];
        [self showHudMessage:@"Đã khôi phục setup gần nhất"];
    }
}

- (void)onLayoutChoiceTapped:(UIButton *)sender {
    HBLayoutMode chosen = (HBLayoutMode)sender.tag;
    [self dismissOverlays];
    self.expandedPaneIndex = -1;
    [self applyLayoutMode:chosen resetRatio:YES];
}

- (void)dockBar:(HBDockBar *)dockBar didTapRecentAppBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) return;
    [self dismissOverlays];
    HBPreferences *prefs = [HBPreferences sharedInstance];
    HBLayoutMode activeMode = prefs.layoutMode;
    NSInteger maxPanes = prefs.effectiveMaxActivePanes;
    if ([HBLayoutEngine paneCountForLayout:activeMode] > maxPanes) {
        activeMode = (maxPanes <= 1) ? HBLayoutModeSingleFull : HBLayoutModeSplitHorizontal;
    }
    NSInteger visibleCount = [HBLayoutEngine paneCountForLayout:activeMode];
    // Nếu app đã đang hiển thị sẵn ở 1 ô thì giữ nguyên, không thì mở vào ô trống đầu tiên (hoặc Ô 1)
    for (NSInteger i = 0; i < visibleCount; i++) {
        if ([self.paneViews[i].currentBundleID isEqualToString:bundleID]) {
            [self showHudMessage:[NSString stringWithFormat:@"Đang mở %@", [self displayNameForBundleID:bundleID]]];
            return;
        }
    }
    NSInteger targetIdx = 0;
    for (NSInteger i = 0; i < visibleCount; i++) {
        if (self.paneViews[i].currentBundleID.length == 0) {
            targetIdx = i;
            break;
        }
    }
    [prefs setBundleID:bundleID forPaneIndex:targetIdx];
    [prefs recordCurrentAsRecentSetup];
    [self loadBundleID:bundleID intoPane:self.paneViews[targetIdx]];
}

- (void)dockBarDidTapVoice:(HBDockBar *)dockBar {
    [[HBDriverAssist sharedInstance] activateVoiceAssistant];
    [self showHudMessage:@"Đang gọi Siri / Trợ lý giọng nói"];
}

- (void)dockBarDidTapPrevTrack:(HBDockBar *)dockBar {
    [[HBDriverAssist sharedInstance] sendMediaCommand:HBMediaCommandPreviousTrack];
    [self showHudMessage:@"⏮ Bài trước"];
}

- (void)dockBarDidTapPlayPause:(HBDockBar *)dockBar {
    [[HBDriverAssist sharedInstance] sendMediaCommand:HBMediaCommandTogglePlayPause];
    [self showHudMessage:@"⏯ Phát / Tạm dừng"];
}

- (void)dockBarDidTapNextTrack:(HBDockBar *)dockBar {
    [[HBDriverAssist sharedInstance] sendMediaCommand:HBMediaCommandNextTrack];
    [self showHudMessage:@"⏭ Bài tiếp theo"];
}

- (void)dockBarDidTapToggleLock:(HBDockBar *)dockBar {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    prefs.layoutLocked = !prefs.layoutLocked;
    [prefs save];
    [self layoutWorkspaceOnly];
    [self showHudMessage:prefs.layoutLocked ? @"🔒 Đã khóa bố cục" : @"🔓 Đã mở khóa bố cục"];
}

- (void)dockBarDidTapMinimize:(HBDockBar *)dockBar {
    [self setMinimized:YES];
}

- (UIButton *)makeModalCloseButtonAtX:(CGFloat)x y:(CGFloat)y {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(x, y, 28, 28);
    [b setTitle:@"✕" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.backgroundColor = [UIColor colorWithRed:0.15 green:0.18 blue:0.25 alpha:1.0];
    b.layer.cornerRadius = 14.0;
    [b addTarget:self action:@selector(dismissOverlays) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)makeModalActionButton:(NSString *)title bg:(UIColor *)bg frame:(CGRect)frame {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    b.backgroundColor = bg;
    b.layer.cornerRadius = 10.0;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    return b;
}

- (void)dismissOverlays {
    if (self.appPickerOverlay) { [self.appPickerOverlay removeFromSuperview]; self.appPickerOverlay = nil; }
    if (self.modalOverlay) { [self.modalOverlay removeFromSuperview]; self.modalOverlay = nil; }
}

@end
