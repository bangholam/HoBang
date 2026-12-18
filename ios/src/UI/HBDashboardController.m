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
#import <QuartzCore/QuartzCore.h>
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
@property (nonatomic, strong) UIView *dividerPreviewLine;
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
@property (nonatomic, assign) CGFloat pendingDividerRatio;
@property (nonatomic, assign) HBLayoutMode previousLayoutBeforeExpand;
@property (nonatomic, assign) NSInteger expandedPaneIndex;
@property (nonatomic, assign) CGFloat edgeStartVal;
@property (nonatomic, assign) BOOL rightEdgeModeDecided;
@property (nonatomic, assign) BOOL rightEdgeInteractiveDrawer;
@property (nonatomic, assign) CGPoint restorePanStartOrigin;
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
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onSystemMemoryWarning)
                                                     name:UIApplicationDidReceiveMemoryWarningNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshClusterDisplay)
                                                     name:UIDeviceBatteryLevelDidChangeNotification
                                                   object:nil];

        // Tự động mở Full màn hình ngay lập tức khi YouTube / app video bấm nút phóng to ngang (Landscape),
        // và tự khôi phục bố cục chia màn hình cũ khi thu nhỏ lại!
        __weak typeof(self) weakSelf = self;
        [HBSceneHostManager sharedInstance].onAppRequestedLandscapeFullscreen = ^(NSString *bundleID, BOOL wantsFullscreen) {
            [weakSelf handleAppBundleID:bundleID requestedLandscapeFullscreen:wantsFullscreen];
        };
    }
    return self;
}

- (void)handleAppBundleID:(NSString *)bundleID requestedLandscapeFullscreen:(BOOL)wantsFullscreen {
    if (self.isMinimized || bundleID.length == 0) return;
    HBPreferences *prefs = [HBPreferences sharedInstance];
    BOOL isIOS16 = ([NSProcessInfo processInfo].operatingSystemVersion.majorVersion == 16);
    if (wantsFullscreen) {
        if (prefs.layoutMode != HBLayoutModeSingleFull) {
            NSInteger targetIdx = -1;
            for (NSInteger i = 0; i < 4; i++) {
                if ([self.paneViews[i].currentBundleID isEqualToString:bundleID]) {
                    targetIdx = i;
                    break;
                }
            }
            if (targetIdx >= 0) {
                self.previousLayoutBeforeExpand = prefs.layoutMode;
                self.expandedPaneIndex = targetIdx;
                if (targetIdx != 0) [prefs swapPane:0 withPane:targetIdx];
                if (!isIOS16 && targetIdx == 0) {
                    // Mở rộng Ô 0 trực tiếp không hủy/tạo lại UIScenePresenter -> chuyển full ngang YouTube tức thì, không chớp đen (kể cả chế độ LITE)
                    prefs.layoutMode = HBLayoutModeSingleFull;
                    [self layoutWorkspaceOnly];
                } else {
                    [self applyLayoutMode:HBLayoutModeSingleFull resetRatio:NO];
                }
            }
        } else {
            // Đã ở chế độ 1 ô -> cập nhật lại frame ngay để full ngang 100%
            [self layoutWorkspaceOnly];
        }
    } else {
        if (prefs.layoutMode == HBLayoutModeSingleFull && self.expandedPaneIndex >= 0) {
            if (self.expandedPaneIndex != 0) [prefs swapPane:0 withPane:self.expandedPaneIndex];
            self.expandedPaneIndex = -1;
            [self applyLayoutMode:self.previousLayoutBeforeExpand resetRatio:NO];
        } else {
            [self layoutWorkspaceOnly];
        }
    }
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

    // Thanh preview nhẹ 60fps khi kéo vách ngăn 2 pha (không làm giật app bên trong)
    _dividerPreviewLine = [[UIView alloc] initWithFrame:CGRectZero];
    _dividerPreviewLine.backgroundColor = [UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.95];
    _dividerPreviewLine.layer.cornerRadius = 2.0;
    _dividerPreviewLine.userInteractionEnabled = NO;
    _dividerPreviewLine.hidden = YES;
    [_workspaceView addSubview:_dividerPreviewLine];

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

    // Thanh Dock + Cử chỉ vuốt từ PHẢI sang TRÁI (←) để hiện tất cả ứng dụng!
    _dockBar = [[HBDockBar alloc] initWithFrame:CGRectZero];
    _dockBar.delegate = self;
    UISwipeGestureRecognizer *dockSwipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeLeftForAllApps:)];
    dockSwipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    [_dockBar addGestureRecognizer:dockSwipeLeft];
    [self.view addSubview:_dockBar];

    UISwipeGestureRecognizer *viewSwipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeLeftForAllApps:)];
    viewSwipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    [self.view addGestureRecognizer:viewSwipeLeft];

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
    [_restorePillButton addTarget:self action:@selector(onRestorePillTouchDown) forControlEvents:UIControlEventTouchDown];
    [_restorePillButton addTarget:self action:@selector(onRestorePillTouchUp) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
    [_restorePillButton addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onRestorePillPan:)]];
    [self.view addSubview:_restorePillButton];
}

#pragma mark - CarPlay Splash Screen (Bắt buộc 6 giây • Logo thương hiệu + hiệu ứng tải vào ứng dụng)

- (void)showSplashOverlay {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (self.splashOverlay) [self.splashOverlay removeFromSuperview];

    UIView *splash = [[UIView alloc] initWithFrame:self.view.bounds];
    splash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    splash.backgroundColor = [UIColor colorWithRed:0.03 green:0.04 blue:0.06 alpha:1.0];
    splash.userInteractionEnabled = YES; // Chặn chạm xuyên xuống trong 6 giây khởi động bắt buộc

    CGFloat w = splash.bounds.size.width;
    CGFloat h = splash.bounds.size.height;
    CGFloat cx = w * 0.5;
    CGFloat cy = h * 0.5;

    NSData *logoData = [NSData dataWithBytesNoCopy:(void *)kHBLogoPNGBytes length:kHBLogoPNGSize freeWhenDone:NO];
    UIImage *logoImg = [UIImage imageWithData:logoData];
    CGFloat logoH = MIN(h * 0.46, 200.0);
    CGFloat logoW = MIN(w * 0.66, logoH * 1.6);

    UIImageView *logoIV = nil;
    if (logoImg) {
        logoIV = [[UIImageView alloc] initWithImage:logoImg];
        logoIV.contentMode = UIViewContentModeScaleAspectFit;
        logoIV.frame = CGRectMake(cx - logoW * 0.5, cy - logoH * 0.5 - 38.0, logoW, logoH);
        [splash addSubview:logoIV];
    }

    // Dòng chữ thương hiệu ứng dụng: HoBang
    CGFloat titleY = cy + logoH * 0.5 - 26.0;
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20.0, titleY, w - 40.0, 28.0)];
    sub.textAlignment = NSTextAlignmentCenter;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:@"HoBang"];
    [attr addAttribute:NSKernAttributeName value:@(6.5) range:NSMakeRange(0, attr.length)];
    [attr addAttribute:NSFontAttributeName value:[UIFont systemFontOfSize:21.0 weight:UIFontWeightSemibold] range:NSMakeRange(0, attr.length)];
    [attr addAttribute:NSForegroundColorAttributeName value:[UIColor colorWithRed:0.95 green:0.87 blue:0.62 alpha:1.0] range:NSMakeRange(0, attr.length)];
    sub.attributedText = attr;
    [splash addSubview:sub];

    // Thanh tiến trình tải vào ứng dụng (0% -> 100% trong đúng 5 giây)
    CGFloat barW = MIN(260.0, w * 0.42);
    CGFloat barH = 5.0;
    CGFloat barY = titleY + 38.0;
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(cx - barW * 0.5, barY, barW, barH)];
    track.backgroundColor = [UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.20];
    track.layer.cornerRadius = barH * 0.5;
    track.layer.borderWidth = 0.5;
    track.layer.borderColor = [UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.45].CGColor;
    track.clipsToBounds = YES;
    [splash addSubview:track];

    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 8.0, barH)];
    fill.backgroundColor = [UIColor colorWithRed:0.88 green:0.73 blue:0.28 alpha:1.0];
    fill.layer.cornerRadius = barH * 0.5;
    fill.clipsToBounds = YES;
    [track addSubview:fill];

    // Dòng trạng thái tải vào ứng dụng bên dưới thanh progress
    UILabel *loadLabel = [[UILabel alloc] initWithFrame:CGRectMake(20.0, barY + 11.0, w - 40.0, 18.0)];
    loadLabel.textAlignment = NSTextAlignmentCenter;
    loadLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightMedium];
    loadLabel.textColor = [UIColor colorWithRed:0.82 green:0.78 blue:0.66 alpha:0.90];
    loadLabel.text = @"Đang khởi động HoBang • 15%";
    [splash addSubview:loadLabel];

    if (!prefs.effectiveReduceMotion) {
        if (logoIV) {
            logoIV.alpha = 0.0;
            logoIV.transform = CGAffineTransformMakeScale(0.94, 0.94);
        }
        sub.alpha = 0.0;
        [UIView animateWithDuration:0.55 delay:0.05 usingSpringWithDamping:0.88 initialSpringVelocity:0.4 options:UIViewAnimationOptionCurveEaseOut animations:^{
            if (logoIV) {
                logoIV.alpha = 1.0;
                logoIV.transform = CGAffineTransformIdentity;
            }
            sub.alpha = 1.0;
        } completion:nil];

        // Vệt sáng vàng kim chạy dọc thanh tải (chạy 100% trên GPU)
        CAGradientLayer *shimmer = [CAGradientLayer layer];
        shimmer.frame = CGRectMake(0, 0, barW, barH);
        shimmer.startPoint = CGPointMake(0.0, 0.5);
        shimmer.endPoint = CGPointMake(1.0, 0.5);
        shimmer.colors = @[
            (id)[UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.15].CGColor,
            (id)[UIColor colorWithRed:1.00 green:0.96 blue:0.80 alpha:1.00].CGColor,
            (id)[UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:0.15].CGColor
        ];
        shimmer.locations = @[@(-0.4), @(-0.2), @(0.0)];
        [fill.layer addSublayer:shimmer];

        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"locations"];
        anim.fromValue = @[@(-0.4), @(-0.2), @(0.0)];
        anim.toValue = @[@(1.0), @(1.2), @(1.4)];
        anim.duration = 1.35;
        anim.repeatCount = HUGE_VALF;
        anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [shimmer addAnimation:anim forKey:@"hbGoldShimmer"];
    }

    self.splashOverlay = splash;
    [self.view addSubview:splash];

    // Giai đoạn tải mượt 0% -> 32% -> 58% -> 82% -> 96% -> 100% trong đúng 6.0 giây bắt buộc
    __weak typeof(self) weakSelf = self;
    __weak UIView *weakSplash = splash;
    __weak UIView *weakFill = fill;
    __weak UILabel *weakLoadLabel = loadLabel;

    void (^animateProgressTo)(CGFloat pct, NSTimeInterval dur, NSString *status) = ^(CGFloat pct, NSTimeInterval dur, NSString *status) {
        if (!weakSelf || !weakSplash || weakSelf.splashOverlay != weakSplash) return;
        weakLoadLabel.text = status;
        CGRect f = weakFill.frame;
        f.size.width = MAX(8.0, floor(barW * pct));
        if (prefs.effectiveReduceMotion) {
            weakFill.frame = f;
        } else {
            [UIView animateWithDuration:dur delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
                weakFill.frame = f;
            } completion:nil];
        }
    };

    animateProgressTo(0.32, 1.2, @"Đang khởi động HoBang • 32%");

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        animateProgressTo(0.58, 1.4, @"Đang kết nối hệ thống CarPlay • 58%");
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        animateProgressTo(0.82, 1.4, @"Đang tối ưu giao diện chia màn hình • 82%");
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        animateProgressTo(0.96, 0.9, @"Đang tải ứng dụng của bạn • 96%");
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        animateProgressTo(1.00, 0.55, @"Sẵn sàng • 100%");
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weakSelf && weakSplash && weakSelf.splashOverlay == weakSplash) {
            [weakSelf dismissSplash];
        }
    });
}

- (void)dismissSplash {
    if (!self.splashOverlay) return;
    UIView *sp = self.splashOverlay;
    self.splashOverlay = nil;
    if ([HBPreferences sharedInstance].effectiveReduceMotion) {
        [sp removeFromSuperview];
    } else {
        [UIView animateWithDuration:0.55 animations:^{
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
        } else {
            // Đóng băng scene nền khi ẩn về CarPlay gốc -> giảm 35-50% GPU & nhiệt độ máy
            [[HBSceneHostManager sharedInstance] setAllScenesPaused:YES];
        }
        self.restorePillButton.alpha = 1.0;
        [self scheduleRestorePillAutoDim];
    } else {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dimRestorePillIfMinimized) object:nil];
        self.restorePillButton.alpha = 1.0;
        if (self.fullCarBounds.size.width > 100.0) {
            self.overlayWindow.frame = self.fullCarBounds;
        }
        self.workspaceView.hidden = NO;
        self.dockBar.hidden = NO;
        self.restorePillButton.hidden = YES;
        [[HBSceneHostManager sharedInstance] setAllScenesPaused:NO];
        [self refreshDashboardLayoutAndScenes];
    }
}

- (void)scheduleRestorePillAutoDim {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dimRestorePillIfMinimized) object:nil];
    [self performSelector:@selector(dimRestorePillIfMinimized) withObject:nil afterDelay:4.0];
}

- (void)dimRestorePillIfMinimized {
    if (!self.isMinimized || self.restorePillButton.hidden) return;
    if ([HBPreferences sharedInstance].effectiveReduceMotion) {
        self.restorePillButton.alpha = 0.62;
        return;
    }
    [UIView animateWithDuration:0.35 animations:^{
        self.restorePillButton.alpha = 0.62;
    }];
}

- (void)onRestorePillTouchDown {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dimRestorePillIfMinimized) object:nil];
    self.restorePillButton.alpha = 1.0;
    if ([HBPreferences sharedInstance].effectiveReduceMotion) return;
    [UIView animateWithDuration:0.10 animations:^{
        self.restorePillButton.transform = CGAffineTransformMakeScale(0.90, 0.90);
    }];
}

- (void)onRestorePillTouchUp {
    if ([HBPreferences sharedInstance].effectiveReduceMotion) return;
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.8 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.restorePillButton.transform = CGAffineTransformIdentity;
    } completion:nil];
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

    UIImage *wallpaperImg = [prefs loadCustomWallpaperImageForTargetSize:bounds.size];
    BOOL hasWallpaper = (wallpaperImg != nil);
    self.wallpaperImageView.frame = bounds;
    self.wallpaperDimView.frame = bounds;
    if (hasWallpaper) {
        self.wallpaperImageView.image = wallpaperImg;
        self.wallpaperImageView.hidden = NO;
        self.wallpaperDimView.hidden = NO;
        CGFloat dimAlpha = prefs.hasActiveCustomWallpaper ? ((CGFloat)prefs.wallpaperDimLevel / 100.0) : 0.16;
        self.wallpaperDimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:dimAlpha];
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
    // Thu gọn thanh Dock điều khiển còn 3/5 (38pt dọc / 34pt ngang) siêu gọn để mở rộng tối đa màn hình ứng dụng!
    CGFloat dockW = floor(38.0 * mult);
    CGFloat dockH = floor(34.0 * mult);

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
                   translucent:prefs.dockTransparent];

    // Vùng cử chỉ mép trái (Độ sáng) & mép phải (Âm lượng dọc + Vuốt từ phải sang trái mở tất cả app)
    self.edgeLeftZone.hidden = !prefs.drivingGesturesEnabled;
    self.edgeRightZone.hidden = (!prefs.drivingGesturesEnabled && !prefs.swipeRightAllAppsEnabled);
    self.edgeLeftZone.frame = CGRectMake(0, 34, 22, MAX(40, contentFrame.size.height - 68));
    self.edgeRightZone.frame = CGRectMake(contentFrame.size.width - 28, 26, 28, MAX(40, contentFrame.size.height - 52));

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

    [self.workspaceView bringSubviewToFront:self.dividerPreviewLine];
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
    if (prefs.effectiveReduceMotion) {
        [self refreshDashboardLayoutAndScenes];
    } else {
        [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            [self layoutWorkspaceOnly];
        } completion:^(BOOL finished) {
            [self refreshDashboardLayoutAndScenes];
        }];
    }
}

- (void)onSystemMemoryWarning {
    [[HBPreferences sharedInstance] clearWallpaperCache];
    if ([HBPreferences sharedInstance].antiFreezeWatchdog) {
        [self handleMemoryWarning];
    }
}

- (void)handleMemoryWarning {
    [[HBPreferences sharedInstance] clearWallpaperCache];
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

#pragma mark - Gestures (2-Phase Lightweight Divider + Right-to-Left Interactive Drawer + Magnetic Pill)

- (void)onDividerPan:(UIPanGestureRecognizer *)g {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    if (prefs.layoutLocked) return;

    CGPoint pt = [g locationInView:self.workspaceView];
    CGRect b = self.workspaceView.bounds;
    if (b.size.width < 10 || b.size.height < 10) return;

    UIView *grip = [self.dividerHandle viewWithTag:901];
    CGFloat ratio = self.isPrimaryDividerVertical ? (pt.x / b.size.width) : (pt.y / b.size.height);
    ratio = MIN(0.78, MAX(0.22, ratio));
    self.pendingDividerRatio = ratio;

    if (g.state == UIGestureRecognizerStateBegan) {
        grip.backgroundColor = [UIColor colorWithRed:0.84 green:0.69 blue:0.25 alpha:1.0];
        self.dividerPreviewLine.hidden = NO;
        [self.workspaceView bringSubviewToFront:self.dividerPreviewLine];
    }

    // Pha 1 (60fps siêu nhẹ): chỉ kéo đường kẻ preview bằng GPU, KHÔNG ép app bên trong relayout liên tục!
    if (self.isPrimaryDividerVertical) {
        CGFloat x = floor(b.size.width * ratio);
        self.dividerPreviewLine.frame = CGRectMake(x - 2.0, 6.0, 4.0, MAX(20.0, b.size.height - 12.0));
        self.dividerHandle.center = CGPointMake(x, self.dividerHandle.center.y);
    } else {
        CGFloat y = floor(b.size.height * ratio);
        self.dividerPreviewLine.frame = CGRectMake(6.0, y - 2.0, MAX(20.0, b.size.width - 12.0), 4.0);
        self.dividerHandle.center = CGPointMake(self.dividerHandle.center.x, y);
    }

    NSInteger a = (NSInteger)llround(ratio * 100.0);
    [self showHudMessage:self.isPrimaryDividerVertical
        ? [NSString stringWithFormat:@"%ld%%  |  %ld%%", (long)a, (long)(100 - a)]
        : [NSString stringWithFormat:@"%ld%%  /  %ld%%", (long)a, (long)(100 - a)]];

    // Pha 2: Nhả tay mới áp kích thước thật 1 lần duy nhất cho FBScene -> không bao giờ giật máy yếu!
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        self.dividerPreviewLine.hidden = YES;
        grip.backgroundColor = [UIColor colorWithRed:0.39 green:0.45 blue:0.55 alpha:0.9];
        prefs.primarySplitRatio = self.pendingDividerRatio;
        if (prefs.effectiveReduceMotion) {
            [self layoutWorkspaceOnly];
        } else {
            [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                [self layoutWorkspaceOnly];
            } completion:nil];
        }
        [prefs recordCurrentAsRecentSetup];
    }
}

- (void)onEdgeLeftPan:(UIPanGestureRecognizer *)g {
    if (![HBPreferences sharedInstance].drivingGesturesEnabled) return;
    if (g.state == UIGestureRecognizerStateBegan) {
        self.edgeStartVal = [[HBDriverAssist sharedInstance] currentScreenBrightness];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = -[g translationInView:self.workspaceView].y;
        CGFloat target = MIN(1.0, MAX(0.08, self.edgeStartVal + dy / 240.0));
        [[HBDriverAssist sharedInstance] setScreenBrightness:target];
        [self showHudMessage:[NSString stringWithFormat:@"Độ sáng: %ld%%", (long)llround(target * 100.0)]];
    }
}

- (void)onSwipeLeftForAllApps:(UISwipeGestureRecognizer *)g {
    if (self.isMinimized || self.appPickerOverlay != nil) return;
    if (![HBPreferences sharedInstance].swipeRightAllAppsEnabled) return;
    [self openAllAppsDrawerAnimated:YES];
}

- (HBAppPickerOverlay *)createAllAppsDrawerInstance {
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
    return drawer;
}

- (void)openAllAppsDrawerAnimated:(BOOL)animated {
    HBAppPickerOverlay *drawer = [self createAllAppsDrawerInstance];
    [drawer presentAnimatedFromRight:animated];
}

- (void)onEdgeRightPan:(UIPanGestureRecognizer *)g {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    CGPoint tr = [g translationInView:self.workspaceView];
    CGPoint vel = [g velocityInView:self.workspaceView];

    if (g.state == UIGestureRecognizerStateBegan) {
        self.edgeStartVal = [[HBDriverAssist sharedInstance] currentSystemVolume];
        self.rightEdgeModeDecided = NO;
        self.rightEdgeInteractiveDrawer = NO;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        if (!self.rightEdgeModeDecided) {
            if (fabs(tr.x) < 8.0 && fabs(tr.y) < 8.0) return;
            self.rightEdgeModeDecided = YES;
            // Vuốt từ PHẢI sang TRÁI (tr.x < 0) -> Mở ngăn kéo Tất cả ứng dụng theo tay thực!
            if (prefs.swipeRightAllAppsEnabled && tr.x < 0 && fabs(tr.x) > fabs(tr.y) * 1.15) {
                self.rightEdgeInteractiveDrawer = YES;
                HBAppPickerOverlay *drawer = [self createAllAppsDrawerInstance];
                [drawer beginInteractiveRevealFromRight];
            }
        }
        if (self.rightEdgeInteractiveDrawer && self.appPickerOverlay) {
            CGFloat dragSpan = MAX(180.0, self.view.bounds.size.width * 0.68);
            CGFloat progress = MIN(1.0, MAX(0.0, -tr.x / dragSpan));
            [self.appPickerOverlay updateInteractiveRevealProgress:progress];
        } else if (prefs.drivingGesturesEnabled && !self.rightEdgeInteractiveDrawer) {
            CGFloat dy = -tr.y;
            float target = (float)MIN(1.0, MAX(0.0, self.edgeStartVal + dy / 240.0));
            [[HBDriverAssist sharedInstance] setSystemVolume:target];
            [self showHudMessage:[NSString stringWithFormat:@"Âm lượng: %ld%%", (long)llround(target * 100.0)]];
        }
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        if (self.rightEdgeInteractiveDrawer && self.appPickerOverlay) {
            CGFloat dragSpan = MAX(180.0, self.view.bounds.size.width * 0.68);
            CGFloat progress = MIN(1.0, MAX(0.0, -tr.x / dragSpan));
            BOOL shouldOpen = (progress > 0.24) || (vel.x < -380.0);
            __weak typeof(self) weakSelf = self;
            [self.appPickerOverlay finishInteractiveRevealOpen:shouldOpen velocity:vel.x completion:^(BOOL opened) {
                if (!opened) [weakSelf dismissOverlays];
            }];
        }
        self.rightEdgeModeDecided = NO;
        self.rightEdgeInteractiveDrawer = NO;
    }
}

- (void)onNowPlayingTapped {
    [[HBDriverAssist sharedInstance] sendMediaCommand:HBMediaCommandTogglePlayPause];
    [self showHudMessage:@"⏯ Phát / Tạm dừng nhạc"];
}

- (void)onRestorePillTapped { [self setMinimized:NO]; }

- (void)onRestorePillPan:(UIPanGestureRecognizer *)g {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dimRestorePillIfMinimized) object:nil];
    self.restorePillButton.alpha = 1.0;

    BOOL isResizedRootWindow = (![self.overlayWindow isKindOfClass:[HBDashboardWindow class]] && self.fullCarBounds.size.width > 100.0);
    if (isResizedRootWindow) {
        CGPoint tr = [g translationInView:self.overlayWindow];
        if (g.state == UIGestureRecognizerStateBegan) {
            self.restorePanStartOrigin = self.overlayWindow.frame.origin;
        } else if (g.state == UIGestureRecognizerStateChanged) {
            CGRect f = self.overlayWindow.frame;
            f.origin.x = MIN(self.fullCarBounds.size.width - f.size.width - 8.0, MAX(8.0, self.restorePanStartOrigin.x + tr.x));
            f.origin.y = MIN(self.fullCarBounds.size.height - f.size.height - 8.0, MAX(8.0, self.restorePanStartOrigin.y + tr.y));
            self.overlayWindow.frame = f;
        } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
            // Hút nam châm mượt sát cạnh trái / phải gần nhất
            CGRect f = self.overlayWindow.frame;
            CGFloat midX = CGRectGetMidX(f);
            f.origin.x = (midX < self.fullCarBounds.size.width * 0.5) ? 10.0 : (self.fullCarBounds.size.width - f.size.width - 10.0);
            if ([HBPreferences sharedInstance].effectiveReduceMotion) {
                self.overlayWindow.frame = f;
            } else {
                [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                    self.overlayWindow.frame = f;
                } completion:nil];
            }
            [self scheduleRestorePillAutoDim];
        }
        return;
    }

    CGPoint pt = [g locationInView:self.view];
    CGFloat hw = self.restorePillButton.bounds.size.width * 0.5;
    CGFloat hh = self.restorePillButton.bounds.size.height * 0.5;
    if (g.state == UIGestureRecognizerStateChanged) {
        self.restorePillButton.center = CGPointMake(
            MIN(self.view.bounds.size.width - hw - 6.0, MAX(hw + 6.0, pt.x)),
            MIN(self.view.bounds.size.height - hh - 6.0, MAX(hh + 6.0, pt.y))
        );
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        CGFloat snapX = (self.restorePillButton.center.x < self.view.bounds.size.width * 0.5)
            ? (hw + 10.0)
            : (self.view.bounds.size.width - hw - 10.0);
        CGPoint snapCenter = CGPointMake(snapX, self.restorePillButton.center.y);
        if ([HBPreferences sharedInstance].effectiveReduceMotion) {
            self.restorePillButton.center = snapCenter;
        } else {
            [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                self.restorePillButton.center = snapCenter;
            } completion:nil];
        }
        [self scheduleRestorePillAutoDim];
    }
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
    [picker presentAnimatedFromRight:YES];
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
    [self animateModalPopInOverlay:overlay panel:panel];
}

- (void)animateModalPopInOverlay:(UIView *)overlay panel:(UIView *)panel {
    if ([HBPreferences sharedInstance].effectiveReduceMotion) return;
    overlay.alpha = 0.0;
    panel.transform = CGAffineTransformMakeScale(0.94, 0.94);
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.84 initialSpringVelocity:0.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        overlay.alpha = 1.0;
        panel.transform = CGAffineTransformIdentity;
    } completion:nil];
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
    [self animateModalPopInOverlay:overlay panel:panel];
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
