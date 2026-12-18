#import "HBPaneView.h"

static const CGFloat kHBHeaderHeight = 30.0;

@interface HBPaneView ()
@property (nonatomic, assign, readwrite) NSInteger paneIndex;
@property (nonatomic, strong, readwrite) UIView *sceneContainerView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIView *activeDot;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *scaleButton;
@property (nonatomic, strong) UIButton *pickAppButton;
@property (nonatomic, strong) UIButton *expandButton;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *floatingCloseButton;
@property (nonatomic, strong) UIButton *emptyAddButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation HBPaneView

- (instancetype)initWithPaneIndex:(NSInteger)paneIndex {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _paneIndex = paneIndex;
        _headerVisible = YES;

        self.clipsToBounds = YES;
        self.layer.cornerRadius = 15.0;
        self.layer.borderWidth = 1.0;

        _headerView = [[UIView alloc] initWithFrame:CGRectZero];
        UITapGestureRecognizer *dblTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onExpandTapped)];
        dblTap.numberOfTapsRequired = 2;
        [_headerView addGestureRecognizer:dblTap];
        [self addSubview:_headerView];

        _activeDot = [[UIView alloc] initWithFrame:CGRectZero];
        _activeDot.layer.cornerRadius = 3.0;
        [_headerView addSubview:_activeDot];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        _titleLabel.text = [NSString stringWithFormat:@"Ô %ld", (long)(paneIndex + 1)];
        [_headerView addSubview:_titleLabel];

        _scaleButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_scaleButton setTitle:@"100%" forState:UIControlStateNormal];
        _scaleButton.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
        _scaleButton.layer.cornerRadius = 10.0;
        [_scaleButton addTarget:self action:@selector(onScaleTapped) forControlEvents:UIControlEventTouchUpInside];
        [_headerView addSubview:_scaleButton];

        _pickAppButton = [self makeCircleSymbolButton:@"square.grid.2x2"];
        [_pickAppButton addTarget:self action:@selector(onPickAppTapped) forControlEvents:UIControlEventTouchUpInside];
        [_headerView addSubview:_pickAppButton];

        _expandButton = [self makeCircleSymbolButton:@"arrow.up.left.and.arrow.down.right"];
        [_expandButton addTarget:self action:@selector(onExpandTapped) forControlEvents:UIControlEventTouchUpInside];
        [_headerView addSubview:_expandButton];

        _closeButton = [self makeCircleSymbolButton:@"xmark"];
        _closeButton.hidden = YES;
        [_closeButton addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
        [_headerView addSubview:_closeButton];

        _sceneContainerView = [[UIView alloc] initWithFrame:CGRectZero];
        _sceneContainerView.backgroundColor = [UIColor clearColor];
        _sceneContainerView.clipsToBounds = YES;
        [self addSubview:_sceneContainerView];

        _emptyAddButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_emptyAddButton setTitle:@"+  Thêm ứng dụng" forState:UIControlStateNormal];
        _emptyAddButton.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        _emptyAddButton.layer.cornerRadius = 14.0;
        _emptyAddButton.layer.borderWidth = 1.2;
        [_emptyAddButton addTarget:self action:@selector(onPickAppTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_emptyAddButton];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = [UIColor whiteColor];
        _spinner.hidesWhenStopped = YES;
        [self addSubview:_spinner];

        _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
        _statusLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
        _statusLabel.textAlignment = NSTextAlignmentCenter;
        _statusLabel.numberOfLines = 3;
        _statusLabel.hidden = YES;
        [self addSubview:_statusLabel];

        // Nút ✕ nổi gọn ở góc trên phải khi tắt thanh tiêu đề ô (vẫn tắt được app đang chạy trên màn hình chia!)
        _floatingCloseButton = [self makeCircleSymbolButton:@"xmark"];
        _floatingCloseButton.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.14 alpha:0.78];
        _floatingCloseButton.tintColor = [UIColor colorWithRed:0.96 green:0.32 blue:0.32 alpha:1.0];
        _floatingCloseButton.layer.cornerRadius = 12.0;
        _floatingCloseButton.layer.borderWidth = 0.8;
        _floatingCloseButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
        _floatingCloseButton.hidden = YES;
        [_floatingCloseButton addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_floatingCloseButton];
    }
    return self;
}

- (UIButton *)makeCircleSymbolButton:(NSString *)symbolName {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:10.5 weight:UIImageSymbolWeightBold];
    UIImage *img = [[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [btn setImage:img forState:UIControlStateNormal];
    btn.layer.cornerRadius = 11.0;
    btn.clipsToBounds = YES;
    return btn;
}

- (void)applyPalette:(HBThemePalette *)palette {
    BOOL hasApp = (_currentBundleID.length > 0);
    self.backgroundColor = hasApp ? palette.surface : [palette.surface colorWithAlphaComponent:0.28];
    self.layer.borderColor = (_paneIndex == 0 ? palette.accent : palette.border).CGColor;

    _headerView.backgroundColor = [palette.surfaceAlt colorWithAlphaComponent:0.88];
    _activeDot.backgroundColor = (_paneIndex == 0) ? palette.accent : palette.textSecondary;
    _titleLabel.textColor = palette.textPrimary;

    _scaleButton.backgroundColor = palette.pillBg;
    [_scaleButton setTitleColor:palette.textSecondary forState:UIControlStateNormal];

    _pickAppButton.backgroundColor = palette.pillBg;
    _pickAppButton.tintColor = palette.textPrimary;
    _expandButton.backgroundColor = palette.pillBg;
    _expandButton.tintColor = palette.textPrimary;
    _closeButton.backgroundColor = palette.pillBg;
    _closeButton.tintColor = palette.danger;

    _floatingCloseButton.backgroundColor = [palette.bg colorWithAlphaComponent:0.76];
    _floatingCloseButton.tintColor = palette.danger;
    _floatingCloseButton.layer.borderColor = [palette.border colorWithAlphaComponent:0.75].CGColor;

    _emptyAddButton.backgroundColor = palette.surfaceAlt;
    _emptyAddButton.layer.borderColor = palette.border.CGColor;
    [_emptyAddButton setTitleColor:palette.textPrimary forState:UIControlStateNormal];
}

- (void)updateFloatingCloseVisibility {
    BOOL hasApp = (_currentBundleID.length > 0);
    _floatingCloseButton.hidden = (_headerVisible || _locked || !hasApp);
    if (!_floatingCloseButton.hidden) {
        [self bringSubviewToFront:_floatingCloseButton];
    }
}

- (void)setHeaderVisible:(BOOL)headerVisible {
    _headerVisible = headerVisible;
    _headerView.hidden = !headerVisible;
    [self updateFloatingCloseVisibility];
    [self setNeedsLayout];
}

- (void)setLocked:(BOOL)locked {
    _locked = locked;
    _scaleButton.hidden = locked;
    _pickAppButton.hidden = locked;
    _closeButton.hidden = locked || (_currentBundleID.length == 0);
    [self updateFloatingCloseVisibility];
    [self setNeedsLayout];
}

- (void)setScalePercent:(NSInteger)percent {
    [_scaleButton setTitle:[NSString stringWithFormat:@"%ld%%", (long)percent] forState:UIControlStateNormal];
}

- (void)setAssignedBundleID:(nullable NSString *)bundleID displayName:(nullable NSString *)displayName {
    _currentBundleID = [bundleID copy];
    BOOL hasApp = (bundleID.length > 0);
    _emptyAddButton.hidden = hasApp;
    _closeButton.hidden = _locked || !hasApp;
    [self updateFloatingCloseVisibility];
    _statusLabel.hidden = YES;
    _sceneContainerView.backgroundColor = hasApp ? [UIColor blackColor] : [UIColor clearColor];

    if (hasApp) {
        _titleLabel.text = displayName.length > 0 ? displayName : bundleID;
    } else {
        _titleLabel.text = [NSString stringWithFormat:@"Ô %ld", (long)(_paneIndex + 1)];
        for (UIView *sub in _sceneContainerView.subviews) [sub removeFromSuperview];
    }
    [self setNeedsLayout];
}

- (void)setLoading:(BOOL)loading {
    if (loading) {
        _statusLabel.hidden = YES;
        [_spinner startAnimating];
    } else {
        [_spinner stopAnimating];
    }
}

- (void)setStatusMessage:(nullable NSString *)message {
    _statusLabel.text = message;
    _statusLabel.hidden = (message.length == 0);
    [self setNeedsLayout];
}

- (CGRect)sceneHostingFrame {
    CGFloat top = _headerVisible ? kHBHeaderHeight : 0.0;
    return CGRectMake(0, top, MAX(1.0, self.bounds.size.width), MAX(1.0, self.bounds.size.height - top));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;

    if (_headerVisible) {
        _headerView.frame = CGRectMake(0, 0, w, kHBHeaderHeight);
        CGFloat btnSize = 22.0;
        CGFloat btnY = (kHBHeaderHeight - btnSize) * 0.5;
        CGFloat rightX = w - 8.0;

        if (!_closeButton.hidden) {
            _closeButton.frame = CGRectMake(rightX - btnSize, btnY, btnSize, btnSize);
            rightX -= (btnSize + 5.0);
        }
        _expandButton.frame = CGRectMake(rightX - btnSize, btnY, btnSize, btnSize);
        rightX -= (btnSize + 5.0);

        if (!_pickAppButton.hidden) {
            _pickAppButton.frame = CGRectMake(rightX - btnSize, btnY, btnSize, btnSize);
            rightX -= (btnSize + 5.0);
        }
        if (!_scaleButton.hidden) {
            _scaleButton.frame = CGRectMake(rightX - 36.0, btnY + 1.0, 36.0, 20.0);
            rightX -= 42.0;
        }

        _activeDot.frame = CGRectMake(10.0, (kHBHeaderHeight - 6.0) * 0.5, 6.0, 6.0);
        _titleLabel.frame = CGRectMake(22.0, 0, MAX(20.0, rightX - 24.0), kHBHeaderHeight);
    }

    _sceneContainerView.frame = [self sceneHostingFrame];
    _floatingCloseButton.frame = CGRectMake(w - 30.0, 6.0, 24.0, 24.0);
    if (!_floatingCloseButton.hidden) {
        [self bringSubviewToFront:_floatingCloseButton];
    }

    CGFloat addW = MIN(180.0, MAX(110.0, _sceneContainerView.bounds.size.width - 28.0));
    _emptyAddButton.frame = CGRectMake(
        CGRectGetMidX(_sceneContainerView.frame) - addW * 0.5,
        CGRectGetMidY(_sceneContainerView.frame) - 24.0,
        addW,
        48.0
    );
    _spinner.center = CGPointMake(CGRectGetMidX(_sceneContainerView.frame), CGRectGetMidY(_sceneContainerView.frame));
    _statusLabel.frame = CGRectInset(_sceneContainerView.frame, 14.0, 14.0);
}

- (void)onPickAppTapped { if (!_locked) [self.delegate paneViewDidRequestAppPicker:self]; }
- (void)onCloseTapped { if (!_locked) [self.delegate paneViewDidRequestCloseApp:self]; }
- (void)onExpandTapped { [self.delegate paneViewDidRequestFullscreenToggle:self]; }
- (void)onScaleTapped { if (!_locked) [self.delegate paneViewDidRequestCycleScale:self]; }

@end
