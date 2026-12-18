#import "HBRootListController.h"
#import "HBTypes.h"
#import "HBIconData.h"
#import <Preferences/PSSpecifier.h>
#import <CoreFoundation/CoreFoundation.h>
#import <spawn.h>

extern char **environ;

@implementation HBRootListController

- (NSString *)prefsFilePath {
    // /var/mobile/Library/Preferences luôn có quyền ghi từ ứng dụng Cài đặt trên cả Rootless & Rootful
    return @"/var/mobile/Library/Preferences/com.hobang.carplay.prefs.plist";
}

- (NSMutableDictionary *)loadPrefsDictionary {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self prefsFilePath]];
    return dict ? [dict mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)savePrefsDictionary:(NSDictionary *)dict {
    NSString *path = [self prefsFilePath];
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

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"HoBang";

    // Header banner dạng card bo góc cân đối chuẩn iOS 16 InsetGrouped (không bao giờ bị cắt lề trái)
    NSUInteger ramMB = (NSUInteger)([NSProcessInfo processInfo].physicalMemory / (1024ULL * 1024ULL));
    BOOL isLowRAM = (ramMB <= 2300);

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 112)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor colorWithRed:0.05 green:0.07 blue:0.12 alpha:1.0];
    card.layer.cornerRadius = 16.0;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithRed:0.83 green:0.69 blue:0.22 alpha:0.35].CGColor;
    card.clipsToBounds = YES;
    [header addSubview:card];

    UIView *iconTile = [[UIView alloc] init];
    iconTile.translatesAutoresizingMaskIntoConstraints = NO;
    iconTile.backgroundColor = [UIColor colorWithRed:0.04 green:0.05 blue:0.09 alpha:1.0];
    iconTile.layer.cornerRadius = 14.0;
    iconTile.layer.borderWidth = 1.25;
    iconTile.layer.borderColor = [UIColor colorWithRed:0.86 green:0.72 blue:0.26 alpha:0.75].CGColor;
    iconTile.clipsToBounds = YES;
    [card addSubview:iconTile];

    NSData *iconData = [NSData dataWithBytesNoCopy:(void *)kHBIconPNGBytes length:kHBIconPNGSize freeWhenDone:NO];
    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage imageWithData:iconData]];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [iconTile addSubview:iconView];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    titleLbl.text = @"HoBang";
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont systemFontOfSize:26 weight:UIFontWeightHeavy];
    [card addSubview:titleLbl];

    UILabel *subLbl = [[UILabel alloc] init];
    subLbl.translatesAutoresizingMaskIntoConstraints = NO;
    subLbl.text = [NSString stringWithFormat:@"CarPlay Split-Screen • RAM %lu MB%@",
                   (unsigned long)ramMB,
                   isLowRAM ? @" (Tự bật LITE)" : @" (Hiệu năng tối đa)"];
    subLbl.textColor = isLowRAM ? [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:1.0]
                                : [UIColor colorWithRed:0.90 green:0.78 blue:0.42 alpha:1.0];
    subLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    subLbl.adjustsFontSizeToFitWidth = YES;
    subLbl.minimumScaleFactor = 0.75;
    [card addSubview:subLbl];

    [NSLayoutConstraint activateConstraints:@[
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [card.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-8],

        [iconTile.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [iconTile.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [iconTile.widthAnchor constraintEqualToConstant:52],
        [iconTile.heightAnchor constraintEqualToConstant:52],

        [iconView.leadingAnchor constraintEqualToAnchor:iconTile.leadingAnchor constant:6],
        [iconView.trailingAnchor constraintEqualToAnchor:iconTile.trailingAnchor constant:-6],
        [iconView.topAnchor constraintEqualToAnchor:iconTile.topAnchor constant:6],
        [iconView.bottomAnchor constraintEqualToAnchor:iconTile.bottomAnchor constant:-6],

        [titleLbl.leadingAnchor constraintEqualToAnchor:iconTile.trailingAnchor constant:14],
        [titleLbl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [titleLbl.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],

        [subLbl.leadingAnchor constraintEqualToAnchor:iconTile.trailingAnchor constant:14],
        [subLbl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [subLbl.topAnchor constraintEqualToAnchor:titleLbl.bottomAnchor constant:4]
    ]];

    self.table.tableHeaderView = header;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.table.tableHeaderView;
    if (header && self.table.bounds.size.width > 0 && fabs(header.frame.size.width - self.table.bounds.size.width) > 0.5) {
        CGRect f = header.frame;
        f.size.width = self.table.bounds.size.width;
        header.frame = f;
        self.table.tableHeaderView = header;
    }
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSDictionary *dict = [self loadPrefsDictionary];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];
    return dict[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    NSMutableDictionary *dict = [self loadPrefsDictionary];
    if (value) {
        dict[key] = value;
    } else {
        [dict removeObjectForKey:key];
    }
    [self savePrefsDictionary:dict];
}

#pragma mark - Actions

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)chooseWallpaperFromPhotos {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        [self showAlertTitle:@"Không thể mở Thư viện ảnh"
                     message:@"Thiết bị không hỗ trợ chọn ảnh từ Thư viện ảnh trong Cài đặt."];
        return;
    }
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    picker.allowsEditing = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (UIImage *)resizedWallpaperImage:(UIImage *)image maxDimension:(CGFloat)maxDim {
    if (!image) return nil;
    CGSize sz = image.size;
    if (sz.width <= 0 || sz.height <= 0) return image;
    CGFloat scale = MIN(1.0, maxDim / MAX(sz.width, sz.height));
    CGSize target = CGSizeMake(floor(sz.width * scale), floor(sz.height * scale));
    UIGraphicsBeginImageContextWithOptions(target, YES, 1.0);
    [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: image;
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    UIImage *chosen = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!chosen) return;
        UIImage *optimized = [self resizedWallpaperImage:chosen maxDimension:1280.0];
        NSData *jpg = UIImageJPEGRepresentation(optimized, 0.82);
        if (!jpg || jpg.length == 0) {
            [self showAlertTitle:@"Lỗi lưu ảnh nền" message:@"Không thể nén ảnh đã chọn."];
            return;
        }
        NSString *dir = [kHBWallpaperFilePath stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        BOOL ok = [jpg writeToFile:kHBWallpaperFilePath atomically:YES];
        if (!ok) {
            [self showAlertTitle:@"Lỗi lưu ảnh nền" message:@"Không có quyền ghi ảnh nền vào thư mục Preferences."];
            return;
        }
        NSMutableDictionary *dict = [self loadPrefsDictionary];
        dict[kHBPrefWallpaperEnabled] = @YES;
        [self savePrefsDictionary:dict];
        [self reloadSpecifiers];
        [self showAlertTitle:@"Đã đặt ảnh nền cá nhân"
                     message:@"Ảnh nền mới đã được lưu và tự động áp dụng ngay lên màn hình CarPlay!"];
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)clearCustomWallpaper {
    [[NSFileManager defaultManager] removeItemAtPath:kHBWallpaperFilePath error:nil];
    NSMutableDictionary *dict = [self loadPrefsDictionary];
    dict[kHBPrefWallpaperEnabled] = @NO;
    [self savePrefsDictionary:dict];
    [self reloadSpecifiers];
    [self showAlertTitle:@"Đã xóa ảnh nền cá nhân" message:@"Giao diện CarPlay đã quay về màu nền mặc định."];
}

- (void)toggleCarPlayOverlay {
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)kHBToggleDashboardNotification,
        NULL,
        NULL,
        YES
    );
    [self showAlertTitle:@"HoBang" message:@"Đã gửi lệnh Bật / Ẩn giao diện HoBang lên màn hình CarPlay."];
}

- (void)openSavedParking {
    NSDictionary *dict = [self loadPrefsDictionary];
    double lat = [dict[kHBPrefParkLat] doubleValue];
    double lon = [dict[kHBPrefParkLon] doubleValue];
    NSString *timeStr = dict[kHBPrefParkTime] ?: @"";

    if (fabs(lat) < 0.0001 && fabs(lon) < 0.0001) {
        [self showAlertTitle:@"Chưa có vị trí đỗ xe"
                     message:@"HoBang sẽ tự động ghim tọa độ GPS khi bạn rút cáp hoặc tắt máy xe (cần bật quyền Vị trí)."];
        return;
    }

    NSURL *mapsURL = [NSURL URLWithString:[NSString stringWithFormat:@"http://maps.apple.com/?q=Xe+cua+toi&ll=%.6f,%.6f", lat, lon]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Vị trí đỗ xe gần nhất"
                                                                message:[NSString stringWithFormat:@"Tọa độ: %.5f, %.5f\nThời gian: %@", lat, lon, timeStr]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Mở Bản đồ chỉ đường" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [[UIApplication sharedApplication] openURL:mapsURL options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)exportConfigJSON {
    NSDictionary *dict = [self loadPrefsDictionary];
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:NSJSONWritingPrettyPrinted error:&err];
    if (!data || err) {
        [self showAlertTitle:@"Lỗi sao lưu" message:@"Không thể xuất cấu hình hiện tại."];
        return;
    }
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [UIPasteboard generalPasteboard].string = json;
    [self showAlertTitle:@"Đã sao chép JSON"
                 message:@"Toàn bộ cấu hình HoBang (ứng dụng, kiểu chia, setup gần nhất) đã được copy vào bộ nhớ tạm."];
}

- (void)importConfigJSON {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Khôi phục cấu hình JSON"
                                                                message:@"Dán chuỗi JSON đã sao lưu vào ô bên dưới (hoặc để trống để lấy từ bộ nhớ tạm):"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"{ \"enabled\": true, ... }";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Khôi phục" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *input = ac.textFields.firstObject.text;
        if (input.length == 0) {
            input = [UIPasteboard generalPasteboard].string ?: @"";
        }
        NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
        id parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![parsed isKindOfClass:[NSDictionary class]]) {
            [self showAlertTitle:@"JSON không hợp lệ" message:@"Vui lòng kiểm tra lại chuỗi JSON sao lưu."];
            return;
        }
        [self savePrefsDictionary:(NSDictionary *)parsed];
        [self reloadSpecifiers];
        [self showAlertTitle:@"Khôi phục thành công" message:@"Cấu hình HoBang đã được áp dụng."];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)respringDevice {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Khởi động lại SpringBoard?"
                                                                message:@"Màn hình sẽ tải lại trong vài giây để áp dụng danh sách ứng dụng CarPlay mới."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Respring ngay" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray<NSString *> *sbreloadCandidates = @[
            @"/var/jb/usr/bin/sbreload",
            @"/var/jb/basebin/sbreload",
            @"/usr/bin/sbreload"
        ];
        for (NSString *path in sbreloadCandidates) {
            if ([fm isExecutableFileAtPath:path]) {
                pid_t pid;
                const char *args[] = { path.UTF8String, NULL };
                if (posix_spawn(&pid, args[0], NULL, NULL, (char *const *)args, environ) == 0) {
                    return;
                }
            }
        }
        NSArray<NSString *> *killallCandidates = @[
            @"/var/jb/usr/bin/killall",
            @"/usr/bin/killall"
        ];
        for (NSString *path in killallCandidates) {
            if ([fm isExecutableFileAtPath:path]) {
                pid_t pid;
                const char *args[] = { path.UTF8String, "-9", "SpringBoard", NULL };
                if (posix_spawn(&pid, args[0], NULL, NULL, (char *const *)args, environ) == 0) {
                    return;
                }
            }
        }
        [self showAlertTitle:@"Không thể tự Respring"
                     message:@"Vui lòng mở ứng dụng Dopamine hoặc Sileo và bấm Respring thủ công."];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
