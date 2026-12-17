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
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) NSArray<HBAppEntry *> *apps;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@end

@implementation HBAppPickerOverlay

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.75];

        _iconCache = [[NSCache alloc] init];
        _iconCache.countLimit = 40;

        _panelView = [[UIView alloc] initWithFrame:CGRectZero];
        _panelView.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.13 alpha:1.0];
        _panelView.layer.cornerRadius = 16.0;
        _panelView.layer.borderWidth = 1.0;
        _panelView.layer.borderColor = [UIColor colorWithRed:0.18 green:0.22 blue:0.32 alpha:1.0].CGColor;
        [self addSubview:_panelView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = @"Chọn ứng dụng chạy trên CarPlay";
        _titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _titleLabel.textColor = [UIColor whiteColor];
        [_panelView addSubview:_titleLabel];

        _closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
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
    CGFloat mx = MAX(18.0, self.bounds.size.width * 0.06);
    CGFloat my = MAX(14.0, self.bounds.size.height * 0.06);
    _panelView.frame = CGRectMake(mx, my, self.bounds.size.width - mx * 2.0, self.bounds.size.height - my * 2.0);
    CGFloat pw = _panelView.bounds.size.width;
    CGFloat ph = _panelView.bounds.size.height;
    _titleLabel.frame = CGRectMake(14.0, 10.0, pw - 54.0, 28.0);
    _closeButton.frame = CGRectMake(pw - 38.0, 10.0, 28.0, 28.0);
    _collectionView.frame = CGRectMake(4.0, 44.0, pw - 8.0, ph - 48.0);
}

- (void)reloadAppsForPaneIndex:(NSInteger)paneIndex {
    _titleLabel.text = [NSString stringWithFormat:@"Chọn ứng dụng cho Ô %ld", (long)(paneIndex + 1)];
    HBPreferences *prefs = [HBPreferences sharedInstance];
    NSMutableArray<HBAppEntry *> *list = [NSMutableArray array];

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
            if (![prefs isAppEnabledForCarPlay:bid]) continue;

            HBAppEntry *e = [[HBAppEntry alloc] init];
            e.bundleIdentifier = bid;
            e.displayName = ([p respondsToSelector:@selector(localizedName)] && p.localizedName.length > 0) ? p.localizedName : bid;
            [list addObject:e];
        }
    } @catch (NSException *e) {
        NSLog(@"[HoBang] reloadAppsForPaneIndex error: %@", e);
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

- (UIImage *)iconForBundleID:(NSString *)bid {
    UIImage *cached = [self.iconCache objectForKey:bid];
    if (cached) return cached;
    UIImage *img = nil;
    if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
        img = [UIImage _applicationIconImageForBundleIdentifier:bid format:2 scale:2.0];
    }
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
    if (self.onSelectApp) self.onSelectApp(e.bundleIdentifier, e.displayName);
}

- (void)onCloseTapped { if (self.onCancel) self.onCancel(); }

@end
