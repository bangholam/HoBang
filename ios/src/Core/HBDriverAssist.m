#import "HBDriverAssist.h"
#import "HoBangPrivateHeaders.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <objc/message.h>

typedef Boolean (*MRMediaRemoteSendCommandFn)(uint32_t command, CFDictionaryRef options);
typedef void (*MRMediaRemoteGetNowPlayingInfoFn)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef info));

@interface HBDriverAssist ()
@property (nonatomic, strong, nullable) id locationManager;
@property (nonatomic, copy, nullable) void (^speedCallback)(NSInteger speedKmh);
@property (nonatomic, assign, readwrite) BOOL hasLocationFix;
@property (nonatomic, assign, readwrite) double lastLatitude;
@property (nonatomic, assign, readwrite) double lastLongitude;
@property (nonatomic, strong, nullable) UIView *hiddenVolumeView;
@property (nonatomic, assign) CGFloat savedBrightness;
@property (nonatomic, assign) BOOL inDeepSleep;
@property (nonatomic, assign) CFTimeInterval stoppedSinceTime;
@property (nonatomic, assign) BOOL gpsThrottled;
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

- (void)ensureCoreLocationLoaded {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/Frameworks/CoreLocation.framework/CoreLocation", RTLD_LAZY);
    });
}

- (void)ensureMediaPlayerLoaded {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY);
    });
}

- (void)ensureAVFoundationLoaded {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY);
    });
}

- (void)sendMediaCommand:(HBMediaCommand)command {
    @try {
        void *h = [self mediaRemoteHandle];
        if (!h) return;
        MRMediaRemoteSendCommandFn fn = (MRMediaRemoteSendCommandFn)dlsym(h, "MRMediaRemoteSendCommand");
        if (fn) fn((uint32_t)command, NULL);
    } @catch (NSException *e) {}
}

- (void)fetchNowPlayingTitle:(void (^)(NSString * _Nullable displayText))completion {
    if (!completion) return;
    @try {
        void *h = [self mediaRemoteHandle];
        if (!h) { completion(nil); return; }
        MRMediaRemoteGetNowPlayingInfoFn fn = (MRMediaRemoteGetNowPlayingInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
        if (!fn) { completion(nil); return; }

        fn(dispatch_get_main_queue(), ^(CFDictionaryRef infoRef) {
            NSDictionary *info = (__bridge NSDictionary *)infoRef;
            NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
            NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
            if (title.length > 0) {
                NSString *text = (artist.length > 0)
                    ? [NSString stringWithFormat:@"♪ %@ • %@", title, artist]
                    : [NSString stringWithFormat:@"♪ %@", title];
                completion(text);
            } else {
                completion(nil);
            }
        });
    } @catch (NSException *e) {
        completion(nil);
    }
}

- (void)activateVoiceAssistant {
    @try {
        Class siriClass = objc_getClass("SBAssistantController");
        if (siriClass && [siriClass respondsToSelector:@selector(sharedInstanceIfExists)]) {
            SBAssistantController *ctrl = [siriClass sharedInstanceIfExists];
            if (ctrl && [ctrl respondsToSelector:@selector(activateIgnoringTouches)]) {
                [ctrl activateIgnoringTouches];
            }
        }
    } @catch (NSException *e) {}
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
    @try {
        [self ensureAVFoundationLoaded];
        Class avCls = objc_getClass("AVAudioSession");
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        SEL volSel = NSSelectorFromString(@"outputVolume");
        if (avCls && [avCls respondsToSelector:sharedSel]) {
            id session = ((id (*)(id, SEL))objc_msgSend)(avCls, sharedSel);
            if (session && [session respondsToSelector:volSel]) {
                return ((float (*)(id, SEL))objc_msgSend)(session, volSel);
            }
        }
    } @catch (NSException *e) {}
    return 0.5f;
}

- (void)setSystemVolume:(float)volume {
    float clamped = MIN(1.0f, MAX(0.0f, volume));
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self ensureMediaPlayerLoaded];
            if (!self.hiddenVolumeView) {
                Class mpCls = objc_getClass("MPVolumeView");
                if (mpCls) {
                    self.hiddenVolumeView = [[mpCls alloc] initWithFrame:CGRectMake(-1000, -1000, 1, 1)];
                }
            }
            for (UIView *sub in self.hiddenVolumeView.subviews) {
                if ([sub isKindOfClass:[UISlider class]]) {
                    ((UISlider *)sub).value = clamped;
                    break;
                }
            }
        } @catch (NSException *e) {}
    });
}

- (void)startSpeedMonitoringWithUpdate:(void (^)(NSInteger speedKmh))onSpeedUpdate {
    self.speedCallback = onSpeedUpdate;
    @try {
        [self ensureCoreLocationLoaded];
        Class clCls = objc_getClass("CLLocationManager");
        if (!clCls) return;
        SEL enabledSel = NSSelectorFromString(@"locationServicesEnabled");
        if ([clCls respondsToSelector:enabledSel]) {
            BOOL enabled = ((BOOL (*)(id, SEL))objc_msgSend)(clCls, enabledSel);
            if (!enabled) return;
        }
        if (!self.locationManager) {
            id mgr = [[clCls alloc] init];
            if ([mgr respondsToSelector:NSSelectorFromString(@"setDelegate:")]) {
                ((void (*)(id, SEL, id))objc_msgSend)(mgr, NSSelectorFromString(@"setDelegate:"), self);
            }
            if ([mgr respondsToSelector:NSSelectorFromString(@"setDistanceFilter:")]) {
                ((void (*)(id, SEL, double))objc_msgSend)(mgr, NSSelectorFromString(@"setDistanceFilter:"), 5.0);
            }
            self.locationManager = mgr;
        }
        if ([self.locationManager respondsToSelector:NSSelectorFromString(@"startUpdatingLocation")]) {
            ((void (*)(id, SEL))objc_msgSend)(self.locationManager, NSSelectorFromString(@"startUpdatingLocation"));
        }
    } @catch (NSException *e) {}
}

- (void)stopSpeedMonitoring {
    @try {
        if (self.locationManager && [self.locationManager respondsToSelector:NSSelectorFromString(@"stopUpdatingLocation")]) {
            ((void (*)(id, SEL))objc_msgSend)(self.locationManager, NSSelectorFromString(@"stopUpdatingLocation"));
        }
    } @catch (NSException *e) {}
    self.speedCallback = nil;
}

- (void)locationManager:(id)manager didUpdateLocations:(NSArray *)locations {
    @try {
        id loc = locations.lastObject;
        if (!loc) return;
        typedef struct { double latitude; double longitude; } HBCoord2D;
        SEL coordSel = NSSelectorFromString(@"coordinate");
        SEL speedSel = NSSelectorFromString(@"speed");
        if ([loc respondsToSelector:coordSel]) {
            HBCoord2D c = ((HBCoord2D (*)(id, SEL))objc_msgSend)(loc, coordSel);
            self.hasLocationFix = YES;
            self.lastLatitude = c.latitude;
            self.lastLongitude = c.longitude;
        }
        if ([loc respondsToSelector:speedSel]) {
            double spd = ((double (*)(id, SEL))objc_msgSend)(loc, speedSel);
            if (spd >= 0) {
                NSInteger kmh = (NSInteger)llround(spd * 3.6);
                // Hạ nhịp GPS khi xe dừng đèn đỏ > 15 giây để tiết kiệm CPU & pin
                CFTimeInterval now = CACurrentMediaTime();
                if (kmh < 2) {
                    if (self.stoppedSinceTime <= 0) self.stoppedSinceTime = now;
                    if (!self.gpsThrottled && (now - self.stoppedSinceTime) >= 15.0) {
                        self.gpsThrottled = YES;
                        if ([self.locationManager respondsToSelector:NSSelectorFromString(@"setDistanceFilter:")]) {
                            ((void (*)(id, SEL, double))objc_msgSend)(self.locationManager, NSSelectorFromString(@"setDistanceFilter:"), 18.0);
                        }
                    }
                } else {
                    self.stoppedSinceTime = 0;
                    if (self.gpsThrottled) {
                        self.gpsThrottled = NO;
                        if ([self.locationManager respondsToSelector:NSSelectorFromString(@"setDistanceFilter:")]) {
                            ((void (*)(id, SEL, double))objc_msgSend)(self.locationManager, NSSelectorFromString(@"setDistanceFilter:"), 5.0);
                        }
                    }
                }
                if (self.speedCallback) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (self.speedCallback) self.speedCallback(MAX(0, kmh));
                    });
                }
            }
        }
    } @catch (NSException *e) {}
}

- (void)openParkingDirectionsForLat:(double)lat lon:(double)lon {
    NSURL *googleURL = [NSURL URLWithString:[NSString stringWithFormat:@"comgooglemaps://?daddr=%f,%f&directionsmode=walking", lat, lon]];
    NSURL *appleURL = [NSURL URLWithString:[NSString stringWithFormat:@"http://maps.apple.com/?daddr=%f,%f&dirflg=w", lat, lon]];
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIApplication *app = [UIApplication sharedApplication];
            if ([app canOpenURL:googleURL]) {
                [app openURL:googleURL options:@{} completionHandler:nil];
            } else {
                [app openURL:appleURL options:@{} completionHandler:nil];
            }
        } @catch (NSException *e) {}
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
