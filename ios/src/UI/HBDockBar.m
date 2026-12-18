#import "HBDockBar.h"
#import "Core/HBPreferences.h"
#import "HoBangPrivateHeaders.h"

@interface HBDockBar ()
@property (nonatomic, strong) UIControl *clusterControl;
@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *unitLabel;
@property (nonatomic, strong) UILabel *batteryLabel;
@property (nonatomic, strong) UILabel *tripLabel;

// 3 ứng dụng bật gần nhất ở khoảng trống chính giữa Dock
@property (nonatomic, strong) NSMutableArray<UIButton *> *recentAppButtons;
@property (nonatomic, copy) NSArray<NSString *> *recentBundleIDs;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@property (nonatomic, assign) BOOL showRecentApps;

// Cụm dưới cùng: Chia màn hình, Mic, Khóa, Home
@property (nonatomic, strong) UIButton *layoutBtn;
@property (nonatomic, strong) UIButton *micBtn;
@property (nonatomic, strong) UIButton *lockBtn;
@property (nonatomic, strong) UIButton *homeBtn;
@property (nonatomic, strong) UILabel *ramBadge;
@property (nonatomic, strong) HBThemePalette *palette;
@end

@implementation HBDockBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.borderWidth = 0.5;
        _showRecentApps = YES;
        _iconCache = [[NSCache alloc] init];
        _iconCache.countLimit = 20;
        _recentBundleIDs = @[];
        _recentAppButtons = [NSMutableArray arrayWithCapacity:3];

        // 1. Cụm trên cùng: Đồng hồ + GPS tốc độ + Pin + Chuyến đi
        _clusterControl = [[UIControl alloc] initWithFrame:CGRectZero];
        [_clusterControl addTarget:self action:@selector(onCluster) forControlEvents:UIControlEventTouchUpInside];
        [self attachTactileFeedbackToControl:_clusterControl];
        [self addSubview:_clusterControl];

        _clockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _clockLabel.font = [UIFont monospacedDigitSystemFontOfSize:8.5 weight:UIFontWeightSemibold];
        _clockLabel.textAlignment = NSTextAlignmentCenter;
        _clockLabel.adjustsFontSizeToFitWidth = YES;
        _clockLabel.minimumScaleFactor = 0.72;
        [_clusterControl addSubview:_clockLabel];

        _speedLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightBold];
        _speedLabel.textAlignment = NSTextAlignmentCenter;
        _speedLabel.text = @"0";
        [_clusterControl addSubview:_speedLabel];

        _unitLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _unitLabel.font = [UIFont boldSystemFontOfSize:6.0];
        _unitLabel.textAlignment = NSTextAlignmentCenter;
        _unitLabel.text = @"KM/H";
        [_clusterControl addSubview:_unitLabel];

        _batteryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _batteryLabel.font = [UIFont monospacedDigitSystemFontOfSize:7.0 weight:UIFontWeightMedium];
        _batteryLabel.textAlignment = NSTextAlignmentCenter;
        _batteryLabel.adjustsFontSizeToFitWidth = YES;
        _batteryLabel.minimumScaleFactor = 0.72;
        [_clusterControl addSubview:_batteryLabel];

        _tripLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tripLabel.font = [UIFont monospacedDigitSystemFontOfSize:6.5 weight:UIFontWeightRegular];
        _tripLabel.textAlignment = NSTextAlignmentCenter;
        _tripLabel.text = @"00:00";
        [_clusterControl addSubview:_tripLabel];

        // 2. Khoảng giữa: 3 nút icon ứng dụng bật gần nhất (gọn 3/5)
        for (NSInteger i = 0; i < 3; i++) {
            UIButton *appBtn = [UIButton buttonWithType:UIButtonTypeCustom];
            appBtn.tag = i;
            appBtn.layer.cornerRadius = 6.5;
            appBtn.clipsToBounds = YES;
            appBtn.layer.borderWidth = 0.7;
            appBtn.imageView.contentMode = UIViewContentModeScaleAspectFill;
            [appBtn addTarget:self action:@selector(onRecentAppTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self attachTactileFeedbackToControl:appBtn];
            appBtn.hidden = YES;
            [self addSubview:appBtn];
            [_recentAppButtons addObject:appBtn];
        }

        // 3. Cụm dưới cùng: Chia màn hình, Mic, Khóa màn hình, Phím Home (tỉ lệ siêu gọn 3/5)
        _layoutBtn = [self makeSymbolButton:@"rectangle.split.2x1" pointSize:10.5];
        [_layoutBtn addTarget:self action:@selector(onLayoutMenu) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_layoutBtn];

        _micBtn = [self makeSymbolButton:@"mic.fill" pointSize:10.5];
        [_micBtn addTarget:self action:@selector(onVoice) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_micBtn];

        _lockBtn = [self makeSymbolButton:@"lock.open.fill" pointSize:10.0];
        [_lockBtn addTarget:self action:@selector(onLock) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_lockBtn];

        _homeBtn = [self makeSymbolButton:@"house.fill" pointSize:11.5];
        [_homeBtn addTarget:self action:@selector(onMinimize) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_homeBtn];

        _ramBadge = [[UILabel alloc] initWithFrame:CGRectZero];
        _ramBadge.text = @"LITE";
        _ramBadge.font = [UIFont boldSystemFontOfSize:8.0];
        _ramBadge.textAlignment = NSTextAlignmentCenter;
        _ramBadge.hidden = YES;
        [self addSubview:_ramBadge];
    }
    return self;
}

- (UIButton *)makeSymbolButton:(NSString *)symbol pointSize:(CGFloat)pt {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:symbol withConfiguration:cfg];
    if (!img) {
        img = [UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg];
    }
    [btn setImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    btn.layer.cornerRadius = 7.0;
    btn.clipsToBounds = YES;
    [self attachTactileFeedbackToControl:btn];
    return btn;
}

- (void)attachTactileFeedbackToControl:(UIControl *)ctrl {
    [ctrl addTarget:self action:@selector(onControlTouchDown:) forControlEvents:UIControlEventTouchDown];
    [ctrl addTarget:self action:@selector(onControlTouchUp:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
}

- (void)onControlTouchDown:(UIControl *)ctrl {
    if ([HBPreferences sharedInstance].effectiveReduceMotion) {
        ctrl.alpha = 0.72;
        return;
    }
    [UIView animateWithDuration:0.11 delay:0 options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut) animations:^{
        ctrl.transform = CGAffineTransformMakeScale(0.90, 0.90);
        ctrl.alpha = 0.85;
    } completion:nil];
}

- (void)onControlTouchUp:(UIControl *)ctrl {
    if ([HBPreferences sharedInstance].effectiveReduceMotion) {
        ctrl.alpha = 1.0;
        return;
    }
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0.9 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        ctrl.transform = CGAffineTransformIdentity;
        ctrl.alpha = 1.0;
    } completion:nil];
}

- (nullable UIImage *)iconForBundleID:(NSString *)bid {
    if (bid.length == 0) return nil;
    UIImage *cached = [self.iconCache objectForKey:bid];
    if (cached) return cached;
    UIImage *img = nil;
    @try {
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            img = [UIImage _applicationIconImageForBundleIdentifier:bid format:2 scale:2.0];
        }
    } @catch (NSException *e) {}
    if (!img) {
        if (@available(iOS 13.0, *)) {
            img = [[UIImage systemImageNamed:@"app.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
    }
    if (img) [self.iconCache setObject:img forKey:bid];
    return img;
}

- (void)updateRecentAppBundleIDs:(NSArray<NSString *> *)bundleIDs {
    self.recentBundleIDs = bundleIDs ?: @[];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *btn = self.recentAppButtons[i];
        if (self.showRecentApps && i < (NSInteger)self.recentBundleIDs.count && self.recentBundleIDs[i].length > 0) {
            NSString *bid = self.recentBundleIDs[i];
            btn.hidden = NO;
            [btn setImage:[self iconForBundleID:bid] forState:UIControlStateNormal];
        } else {
            btn.hidden = YES;
        }
    }
    [self setNeedsLayout];
}

- (void)applyPalette:(HBThemePalette *)palette
              locked:(BOOL)locked
          showRecent:(BOOL)showRecent
             showGPS:(BOOL)showGPS
           showClock:(BOOL)showClock
           showVoice:(BOOL)showVoice
            showLock:(BOOL)showLock
              lowRAM:(BOOL)lowRAM
         translucent:(BOOL)translucent {
    _palette = palette;
    _showRecentApps = showRecent;
    // Trong suốt tinh tế (mặc định) hoặc Đậm đặc tùy chọn trong Cài đặt → HoBang
    self.backgroundColor = translucent ? [palette.dockBg colorWithAlphaComponent:0.26] : palette.dockBg;
    self.layer.borderColor = (translucent ? [palette.border colorWithAlphaComponent:0.38] : palette.border).CGColor;

    UIColor *btnBg = translucent ? [palette.pillBg colorWithAlphaComponent:0.52] : palette.pillBg;
    UIColor *accentBg = translucent ? [palette.accent colorWithAlphaComponent:0.86] : palette.accent;
    UIColor *amberBg = translucent ? [palette.amber colorWithAlphaComponent:0.88] : palette.amber;

    _clusterControl.hidden = (!showClock && !showGPS);
    _clockLabel.hidden = !showClock;
    _batteryLabel.hidden = !showClock;
    _tripLabel.hidden = !showClock;
    _clockLabel.textColor = translucent ? palette.textPrimary : palette.textSecondary;
    _unitLabel.textColor = palette.textSecondary;
    _tripLabel.textColor = palette.textSecondary;
    _speedLabel.hidden = !showGPS;
    _unitLabel.hidden = !showGPS;

    for (UIButton *btn in self.recentAppButtons) {
        btn.backgroundColor = btnBg;
        btn.layer.borderColor = (translucent ? [palette.border colorWithAlphaComponent:0.50] : palette.border).CGColor;
        btn.tintColor = palette.textPrimary;
    }
    [self updateRecentAppBundleIDs:self.recentBundleIDs];

    _layoutBtn.backgroundColor = accentBg;
    _layoutBtn.tintColor = [UIColor whiteColor];

    _micBtn.hidden = !showVoice;
    _micBtn.backgroundColor = btnBg;
    _micBtn.tintColor = palette.accent;

    _lockBtn.hidden = !showLock;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:10.0 weight:UIImageSymbolWeightSemibold];
    [_lockBtn setImage:[[UIImage systemImageNamed:(locked ? @"lock.fill" : @"lock.open.fill") withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    _lockBtn.backgroundColor = locked ? amberBg : btnBg;
    _lockBtn.tintColor = locked ? [UIColor whiteColor] : palette.textPrimary;

    _homeBtn.backgroundColor = btnBg;
    _homeBtn.tintColor = palette.textPrimary;

    _ramBadge.textColor = palette.accentGreen;
    _ramBadge.hidden = !lowRAM;
    [self setNeedsLayout];
}

- (void)updateClock:(NSString *)clockStr speedKmh:(NSInteger)kmh batteryText:(NSString *)battStr overheating:(BOOL)hot tripText:(NSString *)tripStr {
    _clockLabel.text = clockStr;
    _speedLabel.text = [NSString stringWithFormat:@"%ld", (long)kmh];
    if (_palette) {
        _speedLabel.textColor = (kmh >= 80) ? _palette.amber : _palette.textPrimary;
        _batteryLabel.textColor = hot ? _palette.danger : _palette.textSecondary;
    }
    _batteryLabel.text = battStr;
    _tripLabel.text = tripStr;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat pad = 3.0;
    BOOL isBottom = (self.dockPosition == HBDockPositionBottom);

    NSMutableArray<UIButton *> *visibleRecents = [NSMutableArray array];
    for (UIButton *b in self.recentAppButtons) {
        if (!b.hidden) [visibleRecents addObject:b];
    }

    // Thứ tự cụm dưới cùng: Chia màn hình -> Mic -> Khóa -> Home
    NSMutableArray<UIView *> *bottomTools = [NSMutableArray arrayWithObject:_layoutBtn];
    if (!_micBtn.hidden) [bottomTools addObject:_micBtn];
    if (!_lockBtn.hidden) [bottomTools addObject:_lockBtn];
    [bottomTools addObject:_homeBtn];

    if (isBottom) {
        CGFloat clusterW = _clusterControl.hidden ? 0.0 : 48.0;
        _clusterControl.frame = CGRectMake(3.0, 1.0, clusterW, h - 2.0);
        _clockLabel.frame = CGRectMake(0, 1, clusterW, 10);
        _speedLabel.frame = CGRectMake(0, 11, clusterW, 14);
        _unitLabel.frame = CGRectMake(0, 24, clusterW, 7);
        _batteryLabel.frame = CGRectZero;
        _tripLabel.frame = CGRectZero;

        CGFloat toolW = 28.0;
        CGFloat toolH = h - 8.0;
        CGFloat rightX = w - 5.0;
        for (NSInteger i = (NSInteger)bottomTools.count - 1; i >= 0; i--) {
            rightX -= toolW;
            bottomTools[i].frame = CGRectMake(rightX, 4.0, toolW, toolH);
            rightX -= pad;
        }

        // 3 ứng dụng gần nhất nằm giữa Dock ngang
        CGFloat leftStart = _clusterControl.hidden ? 6.0 : (clusterW + 8.0);
        CGFloat midW = MAX(0.0, rightX - leftStart);
        CGFloat appSz = MIN(toolH, 24.0);
        CGFloat totalAppsW = visibleRecents.count * appSz + MAX(0, (NSInteger)visibleRecents.count - 1) * 5.0;
        CGFloat curX = leftStart + MAX(0.0, (midW - totalAppsW) * 0.5);
        for (UIButton *b in visibleRecents) {
            b.frame = CGRectMake(curX, (h - appSz) * 0.5, appSz, appSz);
            curX += appSz + 5.0;
        }
        _ramBadge.frame = CGRectZero;
    } else {
        // 1. Cụm trên cùng (Đồng hồ + GPS + Pin)
        CGFloat clusterH = 0.0;
        if (!_clusterControl.hidden) {
            clusterH = _speedLabel.hidden ? 26.0 : 44.0;
        }
        _clusterControl.frame = CGRectMake(1.0, 4.0, w - 2.0, clusterH);
        _clockLabel.frame = CGRectMake(0, 0, w - 2.0, 10.0);
        if (!_speedLabel.hidden) {
            _speedLabel.frame = CGRectMake(0, _clockLabel.hidden ? 2.0 : 10.0, w - 2.0, 14.0);
            _unitLabel.frame = CGRectMake(0, _clockLabel.hidden ? 16.0 : 24.0, w - 2.0, 7.0);
            _batteryLabel.frame = CGRectMake(0, 31.0, w - 2.0, 7.0);
            _tripLabel.frame = CGRectMake(0, 38.0, w - 2.0, 7.0);
        } else {
            _batteryLabel.frame = CGRectMake(0, 12.0, w - 2.0, 9.0);
            _tripLabel.frame = CGRectMake(0, 21.0, w - 2.0, 9.0);
        }

        // 2. Cụm dưới cùng: Chia màn hình -> Mic -> Khóa -> Phím Home
        CGFloat bottomReserve = _ramBadge.hidden ? 4.0 : 14.0;
        CGFloat toolGap = 3.5;
        CGFloat toolH = MIN(22.0, MAX(18.0, (h * 0.28) / (CGFloat)MAX(1, (NSInteger)bottomTools.count)));
        CGFloat curY = h - bottomReserve;
        for (NSInteger i = (NSInteger)bottomTools.count - 1; i >= 0; i--) {
            CGFloat itemH = (i == (NSInteger)bottomTools.count - 1) ? MIN(25.0, toolH + 2.0) : toolH;
            curY -= itemH;
            bottomTools[i].frame = CGRectMake(pad, curY, w - pad * 2.0, itemH);
            curY -= toolGap;
        }
        _ramBadge.frame = CGRectMake(1.0, h - 12.0, w - 2.0, 9.0);

        // 3. Khoảng trống chính giữa: 3 ứng dụng bật gần nhất (căn giữa đều!)
        CGFloat topLimit = _clusterControl.hidden ? 5.0 : (clusterH + 8.0);
        CGFloat bottomLimit = curY - 4.0;
        CGFloat midH = MAX(0.0, bottomLimit - topLimit);
        if (visibleRecents.count > 0 && midH > 22.0) {
            CGFloat appGap = 5.0;
            CGFloat maxByHeight = (midH - appGap * MAX(0, (NSInteger)visibleRecents.count - 1)) / (CGFloat)visibleRecents.count;
            CGFloat appSz = MIN(w - 8.0, MIN(26.0, maxByHeight));
            appSz = MAX(20.0, floor(appSz));
            CGFloat totalH = visibleRecents.count * appSz + MAX(0, (NSInteger)visibleRecents.count - 1) * appGap;
            CGFloat startY = topLimit + MAX(0.0, (midH - totalH) * 0.5);
            CGFloat x = floor((w - appSz) * 0.5);
            for (NSInteger i = 0; i < (NSInteger)visibleRecents.count; i++) {
                visibleRecents[i].frame = CGRectMake(x, startY + i * (appSz + appGap), appSz, appSz);
            }
        }
    }
}

- (void)onCluster { [self.delegate dockBarDidTapCluster:self]; }
- (void)onLayoutMenu { [self.delegate dockBarDidTapLayoutMenu:self]; }
- (void)onVoice { [self.delegate dockBarDidTapVoice:self]; }
- (void)onLock { [self.delegate dockBarDidTapToggleLock:self]; }
- (void)onMinimize { [self.delegate dockBarDidTapMinimize:self]; }
- (void)onRecentAppTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx >= 0 && idx < (NSInteger)self.recentBundleIDs.count) {
        [self.delegate dockBar:self didTapRecentAppBundleID:self.recentBundleIDs[idx]];
    }
}

@end
