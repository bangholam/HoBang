#import "HBDriverAssist.h"
#import "HoBangPrivateHeaders.h"
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <objc/runtime.h>

typedef Boolean (*MRMediaRemoteSendCommandFn)(uint32_t command, CFDictionaryRef options);
typedef void (*MRMediaRemoteGetNowPlayingInfoFn)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef info));

@interface HBDriverAssist () <CLLocationManagerDelegate>
@property (nonatomic, strong, nullable) CLLocationManager *locationManager;
@property (nonatomic, copy, nullable) void (^speedCallback)(NSInteger speedKmh);
@property (nonatomic, assign, readwrite) BOOL hasLocationFix;
@property (nonatomic, assign, readwrite) double lastLatitude;
@property (nonatomic, assign, readwrite) double lastLongitude;
@property (nonatomic, strong, nullable) MPVolumeView *hiddenVolumeView;
@property (nonatomic, assign) CGFloat savedBrightness;
@property (nonatomic, assign) BOOL inDeepSleep;
@end

@implementation HBDriverAssist

+ (instancetype)sharedInstance {
    static HBDriverAssist *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[HBDriverAssist alloc] init];
    });
    return instance;
}

- (void *)mediaRemoteHandle {
    static void *handle = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    });
    return handle;
}

- (void)sendMediaCommand:(HBMediaCommand)command {
    void *h = [self mediaRemoteHandle];
    if (!h) return;
    MRMediaRemoteSendCommandFn fn = (MRMediaRemoteSendCommandFn)dlsym(h, "MRMediaRemoteSendCommand");
    if (fn) fn((uint32_t)command, NULL);
}

- (void)fetchNowPlayingTitle:(void (^)(NSString * _Nullable displayText))completion {
    if (!completion) return;
    void *h = [self mediaRemoteHandle];
    if (!h) { completion(nil); return; }
    MRMediaRemoteGetNowPlayingInfoFn fn = (MRMediaRemoteGetNowPlayingInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    if (!fn) { completion(nil); return; }

    fn(dispatch_get_main_queue(), ^(CFDictionaryRef infoRef) {
        NSDictionary *info = (__bridge NSDictionary *)infoRef;
        NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
        NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
        if (title.length > 0) {
            NSString *text = (artist.length > 0) ? [NSString stringWithFormat:@"♪ %@ • %@", title, artist] : [NSString stringWithFormat:@"♪ %@", title];
            completion(text);
        } else {
            completion(nil);
        }
    });
}

- (void)activateVoiceAssistant {
    Class siriClass = objc_getClass("SBAssistantController");
    if (siriClass && [siriClass respondsToSelector:@selector(sharedInstanceIfExists)]) {
        SBAssistantController *ctrl = [siriClass sharedInstanceIfExists];
        if (ctrl && [ctrl respondsToSelector:@selector(activateIgnoringTouches)]) {
            [ctrl activateIgnoringTouches];
        }
    }
}

- (CGFloat)currentScreenBrightness {
    return [UIScreen mainScreen].brightness;
}

- (void)setScreenBrightness:(CGFloat)brightness {
    CGFloat clamped = MIN(1.0, MAX(0.05, brightness));
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIScreen mainScreen].brightness = clamped;
    });
}

- (float)currentSystemVolume {
    return [AVAudioSession sharedInstance].outputVolume;
}

- (void)setSystemVolume:(float)volume {
    float clamped = MIN(1.0f, MAX(0.0f, volume));
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.hiddenVolumeView) {
            self.hiddenVolumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(-1000, -1000, 1, 1)];
        }
        for (UIView *sub in self.hiddenVolumeView.subviews) {
            if ([sub isKindOfClass:[UISlider class]]) {
                ((UISlider *)sub).value = clamped;
                break;
            }
        }
    });
}

- (void)startSpeedMonitoringWithUpdate:(void (^)(NSInteger speedKmh))onSpeedUpdate {
    self.speedCallback = onSpeedUpdate;
    if (![CLLocationManager locationServicesEnabled]) return;

    if (!self.locationManager) {
        CLLocationManager *mgr = [[CLLocationManager alloc] init];
        mgr.delegate = self;
        mgr.desiredAccuracy = kCLLocationAccuracyBestForNavigation;
        mgr.distanceFilter = 5.0;
        mgr.pausesLocationUpdatesAutomatically = YES;
        self.locationManager = mgr;
    }
    [self.locationManager startUpdatingLocation];
}

- (void)stopSpeedMonitoring {
    if (self.locationManager) [self.locationManager stopUpdatingLocation];
    self.speedCallback = nil;
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *loc = locations.lastObject;
    if (!loc) return;
    self.hasLocationFix = YES;
    self.lastLatitude = loc.coordinate.latitude;
    self.lastLongitude = loc.coordinate.longitude;

    if (loc.speed >= 0 && self.speedCallback) {
        NSInteger kmh = (NSInteger)llround(loc.speed * 3.6);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.speedCallback) self.speedCallback(MAX(0, kmh));
        });
    }
}

- (void)openParkingDirectionsForLat:(double)lat lon:(double)lon {
    NSURL *googleURL = [NSURL URLWithString:[NSString stringWithFormat:@"comgooglemaps://?daddr=%f,%f&directionsmode=walking", lat, lon]];
    NSURL *appleURL = [NSURL URLWithString:[NSString stringWithFormat:@"http://maps.apple.com/?daddr=%f,%f&dirflg=w", lat, lon]];
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        if ([app canOpenURL:googleURL]) {
            [app openURL:googleURL options:@{} completionHandler:nil];
        } else {
            [app openURL:appleURL options:@{} completionHandler:nil];
        }
    });
}

- (NSUInteger)availableMemoryMB {
    mach_port_t hostPort = mach_host_self();
    vm_size_t pageSize = 0;
    host_page_size(hostPort, &pageSize);
    vm_statistics64_data_t vmStats;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(hostPort, HOST_VM_INFO64, (host_info64_t)&vmStats, &count) == KERN_SUCCESS) {
        uint64_t freeBytes = (uint64_t)(vmStats.free_count + vmStats.inactive_count) * (uint64_t)pageSize;
        return (NSUInteger)(freeBytes / (1024ULL * 1024ULL));
    }
    return 512;
}

- (BOOL)isDeviceOverheating {
    NSProcessInfoThermalState st = [NSProcessInfo processInfo].thermalState;
    return (st == NSProcessInfoThermalStateSerious || st == NSProcessInfoThermalStateCritical);
}

- (void)enterDeepSleep {
    if (self.inDeepSleep) return;
    self.inDeepSleep = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.savedBrightness = [UIScreen mainScreen].brightness;
        [UIScreen mainScreen].brightness = 0.01;
    });
}

- (void)exitDeepSleep {
    if (!self.inDeepSleep) return;
    self.inDeepSleep = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.savedBrightness > 0.05) {
            [UIScreen mainScreen].brightness = self.savedBrightness;
        }
    });
}

@end
