#import "HBAppSelectorController.h"
#import "HBTypes.h"
#import "HoBangPrivateHeaders.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>

@interface HBPrefsAppEntry : NSObject
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isSystemApp;
@end

@implementation HBPrefsAppEntry
@end

@interface HBAppSelectorController ()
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
    self.tableView.rowHeight = 56.0;

    _iconCache = [[NSCache alloc] init];
    _iconCache.countLimit = 40;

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
    _searchController.searchBar.placeholder = @"Tìm tên ứng dụng (YouTube, Maps, Zalo...)";
    self.navigationItem.searchController = _searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Bỏ hết"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(clearAllSelection)];

    [self loadInstalledAppsAsync];
}

- (void)loadInstalledAppsAsync {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<HBPrefsAppEntry *> *list = [NSMutableArray array];
        @try {
            Class wsCls = objc_getClass("LSApplicationWorkspace");
            if (!wsCls || ![wsCls respondsToSelector:@selector(defaultWorkspace)]) return;

            LSApplicationWorkspace *ws = [wsCls defaultWorkspace];
            NSArray *proxies = nil;
            if ([ws respondsToSelector:@selector(allInstalledApplications)]) {
                proxies = [ws allInstalledApplications];
            } else if ([ws respondsToSelector:@selector(allApplications)]) {
                proxies = [ws allApplications];
            }

            for (LSApplicationProxy *proxy in proxies) {
                NSString *bid = nil;
                if ([proxy respondsToSelector:@selector(applicationIdentifier)]) {
                    bid = [proxy applicationIdentifier];
                } else if ([proxy respondsToSelector:@selector(bundleIdentifier)]) {
                    bid = [proxy bundleIdentifier];
                }
                if (bid.length == 0) continue;

                // Bỏ các app ẩn hệ thống
                NSArray *tags = [proxy respondsToSelector:@selector(appTags)] ? [proxy appTags] : nil;
                if ([tags containsObject:@"hidden"]) continue;
                if ([bid hasPrefix:@"com.apple.springboard"] || [bid hasPrefix:@"com.apple.CarPlay"]) continue;

                NSString *name = nil;
                if ([proxy respondsToSelector:@selector(localizedName)]) {
                    name = [proxy localizedName];
                }
                if (name.length == 0) name = bid;

                NSString *appType = [proxy respondsToSelector:@selector(applicationType)] ? [proxy applicationType] : @"User";
                BOOL isSystem = [appType isEqualToString:@"System"];

                if (isSystem) {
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
                    if (![usefulSystem containsObject:bid]) continue;
                }

                HBPrefsAppEntry *entry = [[HBPrefsAppEntry alloc] init];
                entry.bundleID = bid;
                entry.displayName = name;
                entry.isSystemApp = isSystem;
                [list addObject:entry];
            }

            [list sortUsingComparator:^NSComparisonResult(HBPrefsAppEntry *a, HBPrefsAppEntry *b) {
                BOOL selA = [self.selectedBundleIDs containsObject:a.bundleID];
                BOOL selB = [self.selectedBundleIDs containsObject:b.bundleID];
                if (selA != selB) return selA ? NSOrderedAscending : NSOrderedDescending;
                return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
            }];
        } @catch (NSException *e) {
            NSLog(@"[HoBangPrefs] loadInstalledAppsAsync error: %@", e);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self.allApps = list;
            self.filteredApps = list;
            [self.tableView reloadData];
        });
    });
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
    UIImage *cached = [self.iconCache objectForKey:bundleID];
    if (cached) return cached;

    UIImage *img = nil;
    if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
        img = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:[UIScreen mainScreen].scale];
    }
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

    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = [self.selectedBundleIDs containsObject:entry.bundleID];
    sw.tag = indexPath.row;
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;

    return cell;
}

- (void)switchChanged:(UISwitch *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)self.filteredApps.count) return;
    HBPrefsAppEntry *entry = self.filteredApps[sender.tag];
    if (sender.isOn) {
        [self.selectedBundleIDs addObject:entry.bundleID];
    } else {
        [self.selectedBundleIDs removeObject:entry.bundleID];
    }
    [self saveSelection];
}

@end
