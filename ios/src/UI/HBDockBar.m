#import "HBDockBar.h"

@interface HBDockBar ()
@property (nonatomic, strong) UIControl *clusterControl;
@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *unitLabel;
@property (nonatomic, strong) UILabel *batteryLabel;
@property (nonatomic, strong) UILabel *tripLabel;

@property (nonatomic, strong) UIButton *layoutBtn;
@property (nonatomic, strong) UIButton *micBtn;
@property (nonatomic, strong) UIView *mediaPill;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *lockBtn;
@property (nonatomic, strong) UIButton *hideBtn;
@property (nonatomic, strong) UILabel *ramBadge;
@property (nonatomic, strong) HBThemePalette *palette;
@end

@implementation HBDockBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.borderWidth = 0.5;

        // Cụm đồng hồ Taplo số + Pin + Chuyến đi (chạm để mở Tìm xe đỗ / Reset chuyến)
        _clusterControl = [[UIControl alloc] initWithFrame:CGRectZero];
        [_clusterControl addTarget:self action:@selector(onCluster) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_clusterControl];

        _clockLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _clockLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.0 weight:UIFontWeightSemibold];
        _clockLabel.textAlignment = NSTextAlignmentCenter;
        [_clusterControl addSubview:_clockLabel];

        _speedLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:19.0 weight:UIFontWeightBold];
        _speedLabel.textAlignment = NSTextAlignmentCenter;
        _speedLabel.text = @"0";
        [_clusterControl addSubview:_speedLabel];

        _unitLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _unitLabel.font = [UIFont boldSystemFontOfSize:8.0];
        _unitLabel.textAlignment = NSTextAlignmentCenter;
        _unitLabel.text = @"KM/H";
        [_clusterControl addSubview:_unitLabel];

        _batteryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _batteryLabel.font = [UIFont monospacedDigitSystemFontOfSize:8.5 weight:UIFontWeightMedium];
        _batteryLabel.textAlignment = NSTextAlignmentCenter;
        [_clusterControl addSubview:_batteryLabel];

        _tripLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tripLabel.font = [UIFont monospacedDigitSystemFontOfSize:8.0 weight:UIFontWeightRegular];
        _tripLabel.textAlignment = NSTextAlignmentCenter;
        _tripLabel.text = @"00:00";
        [_clusterControl addSubview:_tripLabel];

        // Các nút SF Symbols đơn sắc đồng bộ (gọn, không có nút Ngôi sao hay Thanh trượt thừa)
        _layoutBtn = [self makeSymbolButton:@"rectangle.split.2x1" pointSize:15.0];
        [_layoutBtn addTarget:self action:@selector(onLayoutMenu) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_layoutBtn];

        _micBtn = [self makeSymbolButton:@"mic.fill" pointSize:14.0];
        [_micBtn addTarget:self action:@selector(onVoice) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_micBtn];

        _mediaPill = [[UIView alloc] initWithFrame:CGRectZero];
        _mediaPill.layer.cornerRadius = 11.0;
        [self addSubview:_mediaPill];

        _prevBtn = [self makeSymbolButton:@"backward.end.fill" pointSize:10.5];
        [_prevBtn addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
        [_mediaPill addSubview:_prevBtn];

        _playBtn = [self makeSymbolButton:@"playpause.fill" pointSize:11.0];
        [_playBtn addTarget:self action:@selector(onPlay) forControlEvents:UIControlEventTouchUpInside];
        [_mediaPill addSubview:_playBtn];

        _nextBtn = [self makeSymbolButton:@"forward.end.fill" pointSize:10.5];
        [_nextBtn addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
        [_mediaPill addSubview:_nextBtn];

        _lockBtn = [self makeSymbolButton:@"lock.open.fill" pointSize:13.5];
        [_lockBtn addTarget:self action:@selector(onLock) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_lockBtn];

        // Dùng SF Symbol tương thích 100% từ iOS 13 đến iOS 18
        _hideBtn = [self makeSymbolButton:@"arrow.down.right.and.arrow.up.left" pointSize:13.5];
        [_hideBtn addTarget:self action:@selector(onMinimize) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_hideBtn];

        _ramBadge = [[UILabel alloc] initWithFrame:CGRectZero];
        _ramBadge.text = @"LITE";
        _ramBadge.font = [UIFont boldSystemFontOfSize:8.5];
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
    btn.layer.cornerRadius = 11.0;
    btn.clipsToBounds = YES;
    return btn;
}

- (void)applyPalette:(HBThemePalette *)palette
              locked:(BOOL)locked
           showMedia:(BOOL)showMedia
             showGPS:(BOOL)showGPS
           showClock:(BOOL)showClock
           showVoice:(BOOL)showVoice
            showLock:(BOOL)showLock
              lowRAM:(BOOL)lowRAM
         translucent:(BOOL)translucent {
    _palette = palette;
    self.backgroundColor = translucent ? [palette.dockBg colorWithAlphaComponent:0.84] : palette.dockBg;
    self.layer.borderColor = palette.border.CGColor;

    _clusterControl.hidden = (!showClock && !showGPS);
    _clockLabel.hidden = !showClock;
    _batteryLabel.hidden = !showClock;
    _tripLabel.hidden = !showClock;
    _clockLabel.textColor = palette.textSecondary;
    _unitLabel.textColor = palette.textSecondary;
    _tripLabel.textColor = palette.textSecondary;
    _speedLabel.hidden = !showGPS;
    _unitLabel.hidden = !showGPS;

    _layoutBtn.backgroundColor = palette.accent;
    _layoutBtn.tintColor = [UIColor whiteColor];

    _micBtn.hidden = !showVoice;
    _micBtn.backgroundColor = palette.pillBg;
    _micBtn.tintColor = palette.accent;

    _mediaPill.hidden = !showMedia;
    _mediaPill.backgroundColor = palette.pillBg;
    _prevBtn.tintColor = palette.textPrimary;
    _playBtn.tintColor = palette.accent;
    _nextBtn.tintColor = palette.textPrimary;

    _lockBtn.hidden = !showLock;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13.5 weight:UIImageSymbolWeightSemibold];
    [_lockBtn setImage:[[UIImage systemImageNamed:(locked ? @"lock.fill" : @"lock.open.fill") withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    _lockBtn.backgroundColor = locked ? palette.amber : palette.pillBg;
    _lockBtn.tintColor = locked ? [UIColor whiteColor] : palette.textPrimary;

    _hideBtn.backgroundColor = palette.pillBg;
    _hideBtn.tintColor = palette.danger;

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
    CGFloat pad = 6.0;
    BOOL isBottom = (self.dockPosition == HBDockPositionBottom);

    NSMutableArray<UIView *> *items = [NSMutableArray arrayWithObject:_layoutBtn];
    if (!_micBtn.hidden) [items addObject:_micBtn];
    if (!_mediaPill.hidden) [items addObject:_mediaPill];
    if (!_lockBtn.hidden) [items addObject:_lockBtn];
    [items addObject:_hideBtn];

    if (isBottom) {
        CGFloat clusterW = _clusterControl.hidden ? 0.0 : 74.0;
        _clusterControl.frame = CGRectMake(6.0, 2.0, clusterW, h - 4.0);
        _clockLabel.frame = CGRectMake(0, 2, clusterW, 13);
        _speedLabel.frame = CGRectMake(0, 15, clusterW, 20);
        _unitLabel.frame = CGRectMake(0, 35, clusterW, 9);
        _batteryLabel.frame = CGRectZero;
        _tripLabel.frame = CGRectZero;

        CGFloat startX = _clusterControl.hidden ? 8.0 : (clusterW + 12.0);
        CGFloat availW = MAX(100.0, w - startX - 10.0);
        CGFloat itemW = MIN(62.0, (availW - pad * MAX(1, (NSInteger)items.count - 1)) / (CGFloat)MAX(1, (NSInteger)items.count));
        for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
            items[i].frame = CGRectMake(startX + i * (itemW + pad), 7.0, itemW, h - 14.0);
        }
        _ramBadge.frame = CGRectMake(w - 36.0, 0, 32.0, h);
    } else {
        CGFloat clusterH = 0.0;
        if (!_clusterControl.hidden) {
            clusterH = _speedLabel.hidden ? 38.0 : 66.0;
        }
        _clusterControl.frame = CGRectMake(2.0, 6.0, w - 4.0, clusterH);
        _clockLabel.frame = CGRectMake(0, 0, w - 4.0, 13.0);
        if (!_speedLabel.hidden) {
            _speedLabel.frame = CGRectMake(0, _clockLabel.hidden ? 4.0 : 14.0, w - 4.0, 21.0);
            _unitLabel.frame = CGRectMake(0, _clockLabel.hidden ? 24.0 : 34.0, w - 4.0, 9.0);
            _batteryLabel.frame = CGRectMake(0, 44.0, w - 4.0, 10.0);
            _tripLabel.frame = CGRectMake(0, 55.0, w - 4.0, 10.0);
        } else {
            _batteryLabel.frame = CGRectMake(0, 14.0, w - 4.0, 11.0);
            _tripLabel.frame = CGRectMake(0, 26.0, w - 4.0, 10.0);
        }

        CGFloat topY = _clusterControl.hidden ? 10.0 : (clusterH + 12.0);
        CGFloat bottomReserve = _ramBadge.hidden ? 8.0 : 20.0;
        CGFloat availH = MAX(80.0, h - topY - bottomReserve);
        CGFloat itemH = MIN(38.0, (availH - pad * MAX(1, (NSInteger)items.count - 1)) / (CGFloat)MAX(1, (NSInteger)items.count));
        for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
            items[i].frame = CGRectMake(pad, topY + i * (itemH + pad), w - pad * 2.0, itemH);
        }
        _ramBadge.frame = CGRectMake(2.0, h - 16.0, w - 4.0, 12.0);
    }

    if (!_mediaPill.hidden) {
        CGFloat mw = _mediaPill.bounds.size.width / 3.0;
        CGFloat mh = _mediaPill.bounds.size.height;
        _prevBtn.frame = CGRectMake(0, 0, mw, mh);
        _playBtn.frame = CGRectMake(mw, 0, mw, mh);
        _nextBtn.frame = CGRectMake(mw * 2.0, 0, mw, mh);
    }
}

- (void)onCluster { [self.delegate dockBarDidTapCluster:self]; }
- (void)onLayoutMenu { [self.delegate dockBarDidTapLayoutMenu:self]; }
- (void)onVoice { [self.delegate dockBarDidTapVoice:self]; }
- (void)onPrev { [self.delegate dockBarDidTapPrevTrack:self]; }
- (void)onPlay { [self.delegate dockBarDidTapPlayPause:self]; }
- (void)onNext { [self.delegate dockBarDidTapNextTrack:self]; }
- (void)onLock { [self.delegate dockBarDidTapToggleLock:self]; }
- (void)onMinimize { [self.delegate dockBarDidTapMinimize:self]; }

@end
