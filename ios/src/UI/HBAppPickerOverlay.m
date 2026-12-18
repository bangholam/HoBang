#import "HBAppPickerOverlay.h"
#import "Core/HBPreferences.h"
#import "HoBangPrivateHeaders.h"
#import <objc/runtime.h>

@implementation HBAppEntry
@end

@interface HBAppCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@end

@implementation HBAppCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.18 alpha:1.0];
        self.contentView.layer.cornerRadius = 12.0;
        self.contentView.layer.borderWidth = 1.0;
        self.contentView.layer.borderColor = [UIColor colorWithRed:0.18 green:0.22 blue:0.32 alpha:1.0].CGColor;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.layer.cornerRadius = 10.0;
        _iconView.clipsToBounds = YES;
        [self.contentView addSubview:_iconView];

        _nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nameLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.textAlignment = NSTextAlignmentCenter;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_nameLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat iconSize = MIN(44.0, w - 24.0);
    _iconView.frame = CGRectMake((w - iconSize) * 0.5, 8.0, iconSize, iconSize);
    _nameLabel.frame = CGRectMake(4.0, CGRectGetMaxY(_iconView.frame) + 4.0, w - 8.0, 18.0);
}

@end

@interface HBAppPickerOverlay () <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UISegmentedControl *paneSegment;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) NSArray<HBAppEntry *> *apps;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@property (nonatomic, assign) BOOL drawerStyle;
@property (nonatomic, assign) NSInteger visiblePaneCount;
@end

@implementation HBAppPickerOverlay

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _visiblePaneCount = 1;

        _iconCache = [[NSCache alloc] init];
        _iconCache.countLimit = 60;

        _backdropView = [[UIView alloc] initWithFrame:self.bounds];
        _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
        [_backdropView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onCloseTapped)]];
        [self addSubview:_backdropView];

        _panelView = [[UIView alloc] initWithFrame:CGRectZero];
        _panelView.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.13 alpha:0.98];
        _panelView.layer.cornerRadius = 16.0;
        _panelView.layer.borderWidth = 1.0;
        _panelView.layer.borderColor = [UIColor colorWithRed:0.18 green:0.22 blue:0.32 alpha:1.0].CGColor;
        [self addSubview:_panelView];

        // Vuốt sang trái trên ngăn kéo để đóng nhanh
        UISwipeGestureRecognizer *swipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onCloseTapped)];
        swipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
        [self addGestureRecognizer:swipeLeft];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = @"Tất cả ứng dụng";
        _titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _titleLabel.textColor = [UIColor whiteColor];
        [_panelView addSubview:_titleLabel];

        _paneSegment = [[UISegmentedControl alloc] initWithItems:@[@"Ô 1", @"Ô 2"]];
        _paneSegment.selectedSegmentIndex = 0;
        _paneSegment.hidden = YES;
        if (@available(iOS 13.0, *)) {
            _paneSegment.selectedSegmentTintColor = [UIColor colorWithRed:0.15 green:0.39 blue:0.92 alpha:1.0];
        }
        [_paneSegment setTitleTextAttributes:@{ NSForegroundColorAttributeName: [UIColor colorWithWhite:0.78 alpha:1.0], NSFontAttributeName: [UIFont boldSystemFontOfSize:11.0] } forState:UIControlStateNormal];
        [_paneSegment setTitleTextAttributes:@{ NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:11.0] } forState:UIControlStateSelected];
        [_paneSegment addTarget:self action:@selector(onPaneSegmentChanged:) forControlEvents:UIControlEventValueChanged];
        [_panelView addSubview:_paneSegment];

        _closeButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_closeButton setTitle:@"✕" forState:UIControlStateNormal];
        [_closeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        _closeButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        _closeButton.backgroundColor = [UIColor colorWithRed:0.15 green:0.18 blue:0.25 alpha:1.0];
        _closeButton.layer.cornerRadius = 14.0;
        [_closeButton addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
        [_panelView addSubview:_closeButton];

        UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
        layout.itemSize = CGSizeMake(86.0, 78.0);
        layout.minimumInteritemSpacing = 10.0;
        layout.minimumLineSpacing = 10.0;
        layout.sectionInset = UIEdgeInsetsMake(10.0, 10.0, 10.0, 10.0);

        _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
        _collectionView.backgroundColor = [UIColor clearColor];
        _collectionView.dataSource = self;
        _collectionView.delegate = self;
        [_collectionView registerClass:[HBAppCell class] forCellWithReuseIdentifier:@"HBAppCell"];
        [_panelView addSubview:_collectionView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _backdropView.frame = self.bounds;

    if (self.drawerStyle) {
        CGFloat panelW = MIN(self.bounds.size.width - 28.0, MAX(340.0, self.bounds.size.width * 0.86));
        _panelView.frame = CGRectMake(10.0, 10.0, panelW, self.bounds.size.height - 20.0);
    } else {
        CGFloat mx = MAX(18.0, self.bounds.size.width * 0.06);
        CGFloat my = MAX(14.0, self.bounds.size.height * 0.06);
        _panelView.frame = CGRectMake(mx, my, self.bounds.size.width - mx * 2.0, self.bounds.size.height - my * 2.0);
    }

    CGFloat pw = _panelView.bounds.size.width;
    CGFloat ph = _panelView.bounds.size.height;
    _closeButton.frame = CGRectMake(pw - 38.0, 10.0, 28.0, 28.0);

    if (!_paneSegment.hidden) {
        CGFloat segW = MIN(200.0, MAX(110.0, self.visiblePaneCount * 48.0));
        _paneSegment.frame = CGRectMake(pw - 46.0 - segW, 11.0, segW, 26.0);
        _titleLabel.frame = CGRectMake(14.0, 10.0, MAX(60.0, _paneSegment.frame.origin.x - 20.0), 28.0);
    } else {
        _titleLabel.frame = CGRectMake(14.0, 10.0, pw - 54.0, 28.0);
    }

    _collectionView.frame = CGRectMake(4.0, 44.0, pw - 8.0, ph - 48.0);
}

- (void)loadAppsShowingAll:(BOOL)showAll {
    HBPreferences *prefs = [HBPreferences sharedInstance];
    NSMutableArray<HBAppEntry *> *list = [NSMutableArray array];

    NSSet *usefulSystem = [NSSet setWithArray:@[
        @"com.apple.Maps",
        @"com.apple.Music",
        @"com.apple.mobilephone",
        @"com.apple.MobileSMS",
        @"com.apple.podcasts",
        @"com.apple.mobilesafari",
        @"com.apple.weather",
        @"com.apple.mobilecal"
    ]];

    @try {
        Class lsClass = objc_getClass("LSApplicationWorkspace");
        NSArray<LSApplicationProxy *> *proxies = nil;
        if (lsClass && [lsClass respondsToSelector:@selector(defaultWorkspace)]) {
            LSApplicationWorkspace *ws = [lsClass defaultWorkspace];
            if ([ws respondsToSelector:@selector(allInstalledApplications)]) proxies = [ws allInstalledApplications];
            else if ([ws respondsToSelector:@selector(allApplications)]) proxies = [ws allApplications];
        }

        for (LSApplicationProxy *p in proxies) {
            NSString *bid = nil;
            if ([p respondsToSelector:@selector(applicationIdentifier)]) bid = p.applicationIdentifier;
            else if ([p respondsToSelector:@selector(bundleIdentifier)]) bid = p.bundleIdentifier;
            if (bid.length == 0) continue;
            if ([p respondsToSelector:@selector(appTags)] && [p.appTags containsObject:@"hidden"]) continue;
            if ([bid hasPrefix:@"com.apple.springboard"] || [bid hasPrefix:@"com.apple.CarPlay"]) continue;

            if (showAll) {
                NSString *appType = [p respondsToSelector:@selector(applicationType)] ? p.applicationType : @"User";
                BOOL isSystem = [appType isKindOfClass:[NSString class]] && [appType isEqualToString:@"System"];
                if (isSystem && ![usefulSystem containsObject:bid]) continue;
            } else {
                if (![prefs isAppEnabledForCarPlay:bid]) continue;
            }

            HBAppEntry *e = [[HBAppEntry alloc] init];
            e.bundleIdentifier = bid;
            e.displayName = ([p respondsToSelector:@selector(localizedName)] && p.localizedName.length > 0) ? p.localizedName : bid;
            [list addObject:e];
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] loadApps error: %@", e);
    }

    NSSet<NSString *> *prioritySet = [NSSet setWithArray:(prefs.enabledApps ?: @[])];
    [list sortUsingComparator:^NSComparisonResult(HBAppEntry *a, HBAppEntry *b) {
        BOOL pa = [prioritySet containsObject:a.bundleIdentifier];
        BOOL pb = [prioritySet containsObject:b.bundleIdentifier];
        if (pa != pb) return pa ? NSOrderedAscending : NSOrderedDescending;
        return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
    }];

    self.apps = [list copy];
    [self.collectionView reloadData];
}

- (void)reloadAppsForPaneIndex:(NSInteger)paneIndex {
    self.drawerStyle = NO;
    self.targetPaneIndex = paneIndex;
    self.visiblePaneCount = 1;
    self.paneSegment.hidden = YES;
    _titleLabel.text = [NSString stringWithFormat:@"Chọn ứng dụng cho Ô %ld", (long)(paneIndex + 1)];
    [self loadAppsShowingAll:YES];
    [self setNeedsLayout];
}

- (void)reloadAllInstalledAppsForPaneIndex:(NSInteger)paneIndex visiblePaneCount:(NSInteger)paneCount {
    self.drawerStyle = YES;
    self.visiblePaneCount = MAX(1, MIN(4, paneCount));
    self.targetPaneIndex = MAX(0, MIN(self.visiblePaneCount - 1, paneIndex));
    _titleLabel.text = @"Tất cả ứng dụng (Vuốt ← để đóng)";

    [self.paneSegment removeAllSegments];
    for (NSInteger i = 0; i < self.visiblePaneCount; i++) {
        [self.paneSegment insertSegmentWithTitle:[NSString stringWithFormat:@"Ô %ld", (long)(i + 1)] atIndex:i animated:NO];
    }
    self.paneSegment.selectedSegmentIndex = self.targetPaneIndex;
    self.paneSegment.hidden = (self.visiblePaneCount <= 1);

    [self loadAppsShowingAll:YES];
    [self setNeedsLayout];
}

- (void)presentAnimatedFromLeft:(BOOL)fromLeft {
    [self layoutIfNeeded];
    if (!fromLeft) return;

    CGRect finalFrame = self.panelView.frame;
    CGRect startFrame = finalFrame;
    startFrame.origin.x = -finalFrame.size.width - 20.0;
    self.panelView.frame = startFrame;
    self.backdropView.alpha = 0.0;

    [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.panelView.frame = finalFrame;
        self.backdropView.alpha = 1.0;
    } completion:nil];
}

- (void)dismissAnimatedWithCompletion:(void (^_Nullable)(void))completion {
    if (!self.drawerStyle) {
        if (completion) completion();
        return;
    }
    CGRect endFrame = self.panelView.frame;
    endFrame.origin.x = -endFrame.size.width - 20.0;
    [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.panelView.frame = endFrame;
        self.backdropView.alpha = 0.0;
    } completion:^(BOOL finished) {
        if (completion) completion();
    }];
}

- (void)onPaneSegmentChanged:(UISegmentedControl *)seg {
    self.targetPaneIndex = seg.selectedSegmentIndex;
}

- (UIImage *)iconForBundleID:(NSString *)bid {
    UIImage *cached = [self.iconCache objectForKey:bid];
    if (cached) return cached;
    UIImage *img = nil;
    @try {
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            img = [UIImage _applicationIconImageForBundleIdentifier:bid format:2 scale:2.0];
        }
    } @catch (NSException *e) {}
    if (img) [self.iconCache setObject:img forKey:bid];
    return img;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.apps.count; }

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    HBAppCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"HBAppCell" forIndexPath:ip];
    HBAppEntry *e = self.apps[ip.item];
    cell.nameLabel.text = e.displayName;
    cell.iconView.image = [self iconForBundleID:e.bundleIdentifier];
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    HBAppEntry *e = self.apps[ip.item];
    if (self.onSelectAppForPane) {
        self.onSelectAppForPane(e.bundleIdentifier, e.displayName, self.targetPaneIndex);
    } else if (self.onSelectApp) {
        self.onSelectApp(e.bundleIdentifier, e.displayName);
    }
}

- (void)onCloseTapped {
    if (self.onCancel) self.onCancel();
}

@end
