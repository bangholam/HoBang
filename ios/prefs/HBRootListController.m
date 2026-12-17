#import "HBRootListController.h"
#import "HBTypes.h"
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

    // Header banner gọn nhẹ hiển thị thông số RAM máy
    NSUInteger ramMB = (NSUInteger)([NSProcessInfo processInfo].physicalMemory / (1024ULL * 1024ULL));
    BOOL isLowRAM = (ramMB <= 2300);

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 96)];
    header.backgroundColor = [UIColor colorWithRed:0.05 green:0.07 blue:0.12 alpha:1.0];

    UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(20, 18, self.view.bounds.size.width - 40, 34)];
    titleLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleLbl.text = @"HoBang";
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont systemFontOfSize:28 weight:UIFontWeightHeavy];
    [header addSubview:titleLbl];

    UILabel *subLbl = [[UILabel alloc] initWithFrame:CGRectMake(20, 54, self.view.bounds.size.width - 40, 26)];
    subLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    subLbl.text = [NSString stringWithFormat:@"CarPlay Split-Screen v1.5 • RAM %lu MB%@",
                   (unsigned long)ramMB,
                   isLowRAM ? @" (Tự bật LITE siêu nhẹ)" : @" (Hiệu năng tối đa)"];
    subLbl.textColor = isLowRAM ? [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:1.0]
                                : [UIColor colorWithRed:0.38 green:0.65 blue:0.98 alpha:1.0];
    subLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [header addSubview:subLbl];

    self.table.tableHeaderView = header;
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
        pid_t pid;
        NSString *sbreloadPath = ROOT_PATH_NS(@"/usr/bin/sbreload");
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:sbreloadPath]) {
            const char *args[] = { sbreloadPath.UTF8String, NULL };
            posix_spawn(&pid, args[0], NULL, NULL, (char *const *)args, environ);
        } else {
            NSString *killallPath = ROOT_PATH_NS(@"/usr/bin/killall");
            const char *bin = [[NSFileManager defaultManager] isExecutableFileAtPath:killallPath] ? killallPath.UTF8String : "/usr/bin/killall";
            const char *args[] = { bin, "-9", "SpringBoard", NULL };
            posix_spawn(&pid, bin, NULL, NULL, (char *const *)args, environ);
        }
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
