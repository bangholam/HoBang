#import "HBAppSelectorController.h"
#import "HBTypes.h"
#import "HoBangPrivateHeaders.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface HBPrefsAppEntry : NSObject
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isSystemApp;
@end

@implementation HBPrefsAppEntry
@end

@interface HBAppSelectorController ()
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) NSArray<HBPrefsAppEntry *> *allApps;
@property (nonatomic, strong) NSArray<HBPrefsAppEntry *> *filteredApps;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedBundleIDs;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@property (nonatomic, strong) UISearchController *searchController;
@end

@implementation HBAppSelectorController

- (NSString *)prefsFilePath {
    return @"/var/mobile/Library/Preferences/com.hobang.carplay.prefs.plist";
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chọn ứng dụng CarPlay";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UITableViewStyle style = UITableViewStyleGrouped;
    if (@available(iOS 13.0, *)) {
        style = UITableViewStyleInsetGrouped;
    }
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:style];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 56.0;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];

    if (@available(iOS 13.0, *)) {
        self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    } else {
        self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    }
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];
    [NSLayoutConstraint activateConstraints:@[
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
    ]];
    [self.spinner startAnimating];

    _iconCache = [[NSCache alloc] init];
    _iconCache.countLimit = 60;

    // Nạp danh sách app đã chọn
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self prefsFilePath]] ?: @{};
    NSArray *saved = dict[kHBPrefEnabledApps];
    if ([saved isKindOfClass:[NSArray class]]) {
        _selectedBundleIDs = [NSMutableSet setWithArray:saved];
    } else {
        _selectedBundleIDs = [NSMutableSet setWithArray:@[
            @"com.apple.Maps",
            @"com.google.Maps",
            @"com.google.ios.youtube",
            @"com.spotify.client",
            @"com.apple.Music"
        ]];
    }

    // Thanh tìm kiếm gọn nhẹ
    _searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    _searchController.searchResultsUpdater = self;
    _searchController.obscuresBackgroundDuringPresentation = NO;
    _searchController.searchBar.placeholder = @"Tìm ứng dụng (YouTube, Maps, Zalo...)";
    self.navigationItem.searchController = _searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Chọn hết"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(toggleSelectAllApps)];

    [self loadInstalledAppsAsync];
}

- (void)loadInstalledAppsAsync {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableDictionary<NSString *, HBPrefsAppEntry *> *byBid = [NSMutableDictionary dictionary];
        @try {
            Class wsCls = objc_getClass("LSApplicationWorkspace");
            if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
                LSApplicationWorkspace *ws = [wsCls defaultWorkspace];
                NSMutableArray *allProxies = [NSMutableArray array];
                if ([ws respondsToSelector:@selector(allApplications)]) {
                    NSArray *a = [ws allApplications];
                    if (a.count > 0) [allProxies addObjectsFromArray:a];
                }
                if ([ws respondsToSelector:@selector(allInstalledApplications)]) {
                    NSArray *b = [ws allInstalledApplications];
                    if (b.count > 0) [allProxies addObjectsFromArray:b];
                }
                SEL byTypeSel = NSSelectorFromString(@"applicationsOfType:");
                if ([ws respondsToSelector:byTypeSel]) {
                    for (NSUInteger t = 0; t <= 1; t++) {
                        NSArray *arr = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(ws, byTypeSel, t);
                        if ([arr isKindOfClass:[NSArray class]] && arr.count > 0) {
                            [allProxies addObjectsFromArray:arr];
                        }
                    }
                }

                for (LSApplicationProxy *proxy in allProxies) {
                    @try {
                        NSString *bid = nil;
                        if ([proxy respondsToSelector:@selector(applicationIdentifier)]) {
                            bid = [proxy applicationIdentifier];
                        } else if ([proxy respondsToSelector:@selector(bundleIdentifier)]) {
                            bid = [proxy bundleIdentifier];
                        }
                        if (![bid isKindOfClass:[NSString class]] || bid.length == 0) continue;
                        if (byBid[bid] != nil) continue;

                        NSArray *tags = [proxy respondsToSelector:@selector(appTags)] ? [proxy appTags] : nil;
                        if ([tags isKindOfClass:[NSArray class]] && ([tags containsObject:@"hidden"] || [tags containsObject:@"SBInternalAppTag"])) continue;

                        if ([proxy respondsToSelector:NSSelectorFromString(@"isLaunchProhibited")]) {
                            BOOL prohibited = ((BOOL (*)(id, SEL))objc_msgSend)(proxy, NSSelectorFromString(@"isLaunchProhibited"));
                            if (prohibited) continue;
                        }
                        if ([proxy respondsToSelector:NSSelectorFromString(@"isPlaceholder")]) {
                            BOOL placeholder = ((BOOL (*)(id, SEL))objc_msgSend)(proxy, NSSelectorFromString(@"isPlaceholder"));
                            if (placeholder) continue;
                        }

                        if ([bid hasPrefix:@"com.apple.springboard"] ||
                            [bid hasPrefix:@"com.apple.CarPlay"] ||
                            [bid hasPrefix:@"com.apple.internal"] ||
                            [bid hasPrefix:@"com.apple.Diagnostics"] ||
                            [bid hasPrefix:@"com.apple.Setup"] ||
                            [bid hasPrefix:@"com.apple.PurpleBuddy"] ||
                            [bid hasPrefix:@"com.apple.InCallService"] ||
                            [bid hasPrefix:@"com.apple.Siri"] ||
                            [bid hasPrefix:@"com.apple.Spotlight"] ||
                            [bid hasPrefix:@"com.apple.WebSheet"] ||
                            [bid hasPrefix:@"com.apple.CoreAuthUI"] ||
                            [bid hasPrefix:@"com.apple.PosterBoard"] ||
                            [bid hasPrefix:@"com.apple.chronod"] ||
                            [bid hasPrefix:@"com.apple.CheckerBoard"] ||
                            [bid hasPrefix:@"com.apple.HeadBoard"] ||
                            [bid hasPrefix:@"com.apple.DemoApp"] ||
                            [bid hasPrefix:@"com.apple.fieldtest"] ||
                            ([bid hasPrefix:@"com.apple."] && ([bid hasSuffix:@"ViewService"] || [bid hasSuffix:@"UIService"] || [bid hasSuffix:@"Service"]))) {
                            continue;
                        }

                        NSString *name = nil;
                        if ([proxy respondsToSelector:@selector(localizedName)]) {
                            name = [proxy localizedName];
                        }
                        if ((![name isKindOfClass:[NSString class]] || name.length == 0) &&
                            [proxy respondsToSelector:NSSelectorFromString(@"itemName")]) {
                            name = ((id (*)(id, SEL))objc_msgSend)(proxy, NSSelectorFromString(@"itemName"));
                        }
                        if (![name isKindOfClass:[NSString class]] || name.length == 0) name = bid;

                        NSString *appType = [proxy respondsToSelector:@selector(applicationType)] ? [proxy applicationType] : @"User";
                        BOOL isSystem = [appType isKindOfClass:[NSString class]] && [appType isEqualToString:@"System"];

                        HBPrefsAppEntry *entry = [[HBPrefsAppEntry alloc] init];
                        entry.bundleID = bid;
                        entry.displayName = name;
                        entry.isSystemApp = isSystem;
                        byBid[bid] = entry;
                    } @catch (NSException *inner) {}
                }
            }
        } @catch (NSException *e) {
            NSLog(@"[HoBangPrefs] loadInstalledAppsAsync error: %@", e);
        }

        NSMutableArray<HBPrefsAppEntry *> *list = [[byBid allValues] mutableCopy];
        NSSet<NSString *> *selectedSnapshot = [weakSelf.selectedBundleIDs copy];
        [list sortUsingComparator:^NSComparisonResult(HBPrefsAppEntry *a, HBPrefsAppEntry *b) {
            BOOL selA = [selectedSnapshot containsObject:a.bundleID];
            BOOL selB = [selectedSnapshot containsObject:b.bundleID];
            if (selA != selB) return selA ? NSOrderedAscending : NSOrderedDescending;
            return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf.spinner stopAnimating];
            strongSelf.allApps = list;
            strongSelf.filteredApps = list;
            strongSelf.title = [NSString stringWithFormat:@"Ứng dụng (%lu)", (unsigned long)list.count];
            [strongSelf updateRightBarButtonTitle];
            [strongSelf.tableView reloadData];
        });
    });
}

- (void)updateRightBarButtonTitle {
    BOOL allSelected = (self.allApps.count > 0 && self.selectedBundleIDs.count >= self.allApps.count);
    self.navigationItem.rightBarButtonItem.title = allSelected ? @"Bỏ hết" : @"Chọn hết";
}

- (void)toggleSelectAllApps {
    BOOL allSelected = (self.allApps.count > 0 && self.selectedBundleIDs.count >= self.allApps.count);
    if (allSelected) {
        [self.selectedBundleIDs removeAllObjects];
    } else {
        for (HBPrefsAppEntry *e in self.allApps) {
            if (e.bundleID.length > 0) [self.selectedBundleIDs addObject:e.bundleID];
        }
    }
    [self saveSelection];
    [self updateRightBarButtonTitle];
    [self.tableView reloadData];
}

- (void)saveSelection {
    NSString *path = [self prefsFilePath];
    NSMutableDictionary *dict = [[NSDictionary dictionaryWithContentsOfFile:path] mutableCopy] ?: [NSMutableDictionary dictionary];
    dict[kHBPrefEnabledApps] = [[self.selectedBundleIDs allObjects] sortedArrayUsingSelector:@selector(compare:)];

    NSString *dir = [path stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [dict writeToFile:path atomically:YES];

    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)kHBPreferencesChangedNotification,
        NULL,
        NULL,
        YES
    );
}

- (void)clearAllSelection {
    [self.selectedBundleIDs removeAllObjects];
    [self saveSelection];
    [self.tableView reloadData];
}

#pragma mark - Search

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = [searchController.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (query.length == 0) {
        self.filteredApps = self.allApps;
    } else {
        NSMutableArray *res = [NSMutableArray array];
        for (HBPrefsAppEntry *e in self.allApps) {
            if ([e.displayName rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [e.bundleID rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [res addObject:e];
            }
        }
        self.filteredApps = res;
    }
    [self.tableView reloadData];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredApps.count;
}

- (UIImage *)iconForBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) return nil;
    UIImage *cached = [self.iconCache objectForKey:bundleID];
    if (cached) return cached;

    UIImage *img = nil;
    @try {
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            img = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:[UIScreen mainScreen].scale];
        }
    } @catch (NSException *e) {}

    if (!img) {
        if (@available(iOS 13.0, *)) {
            img = [UIImage systemImageNamed:@"app.fill"];
        }
    }
    if (img) [self.iconCache setObject:img forKey:bundleID];
    return img;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const kCellID = @"HBAppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:kCellID];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *sw = [[UISwitch alloc] init];
        [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    }

    HBPrefsAppEntry *entry = self.filteredApps[indexPath.row];
    cell.textLabel.text = entry.displayName;
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.detailTextLabel.text = entry.bundleID;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
    cell.imageView.image = [self iconForBundleID:entry.bundleID];
    cell.imageView.layer.cornerRadius = 8.0;
    cell.imageView.clipsToBounds = YES;

    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = [self.selectedBundleIDs containsObject:entry.bundleID];
    sw.accessibilityIdentifier = entry.bundleID;

    return cell;
}

- (void)switchChanged:(UISwitch *)sender {
    NSString *bundleID = sender.accessibilityIdentifier;
    if (bundleID.length == 0) return;
    if (sender.isOn) {
        [self.selectedBundleIDs addObject:bundleID];
    } else {
        [self.selectedBundleIDs removeObject:bundleID];
    }
    [self saveSelection];
}

@end
