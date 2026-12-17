#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, HBMediaCommand) {
    HBMediaCommandTogglePlayPause = 2,
    HBMediaCommandNextTrack = 4,
    HBMediaCommandPreviousTrack = 5
};

@interface HBDriverAssist : NSObject

+ (instancetype)sharedInstance;

@property (nonatomic, assign, readonly) BOOL hasLocationFix;
@property (nonatomic, assign, readonly) double lastLatitude;
@property (nonatomic, assign, readonly) double lastLongitude;

// MediaRemote (Prev / Play-Pause / Next + Now Playing title/artist)
- (void)sendMediaCommand:(HBMediaCommand)command;
- (void)fetchNowPlayingTitle:(void (^)(NSString * _Nullable displayText))completion;

// Siri / Voice Assistant 1-tap
- (void)activateVoiceAssistant;

// Brightness & System Volume (for blind edge gestures)
- (void)setScreenBrightness:(CGFloat)brightness;
- (CGFloat)currentScreenBrightness;
- (void)setSystemVolume:(float)volume;
- (float)currentSystemVolume;

// GPS Speed (km/h) & Auto Parking Pin
- (void)startSpeedMonitoringWithUpdate:(void (^)(NSInteger speedKmh))onSpeedUpdate;
- (void)stopSpeedMonitoring;
- (void)openParkingDirectionsForLat:(double)lat lon:(double)lon;

// Watchdog RAM & Deep Sleep
- (NSUInteger)availableMemoryMB;
- (BOOL)isDeviceOverheating;
- (void)enterDeepSleep;
- (void)exitDeepSleep;

@end

NS_ASSUME_NONNULL_END
