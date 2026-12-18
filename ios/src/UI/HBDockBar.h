#import <UIKit/UIKit.h>
#import "HBTypes.h"
#import "Core/HBPreferences.h"

NS_ASSUME_NONNULL_BEGIN

@class HBDockBar;

@protocol HBDockBarDelegate <NSObject>
- (void)dockBarDidTapCluster:(HBDockBar *)dockBar;
- (void)dockBarDidTapLayoutMenu:(HBDockBar *)dockBar;
- (void)dockBarDidTapVoice:(HBDockBar *)dockBar;
- (void)dockBarDidTapPrevTrack:(HBDockBar *)dockBar;
- (void)dockBarDidTapPlayPause:(HBDockBar *)dockBar;
- (void)dockBarDidTapNextTrack:(HBDockBar *)dockBar;
- (void)dockBarDidTapToggleLock:(HBDockBar *)dockBar;
- (void)dockBarDidTapMinimize:(HBDockBar *)dockBar;
@end

@interface HBDockBar : UIView

@property (nonatomic, weak, nullable) id<HBDockBarDelegate> delegate;
@property (nonatomic, assign) HBDockPosition dockPosition;

- (void)applyPalette:(HBThemePalette *)palette
              locked:(BOOL)locked
           showMedia:(BOOL)showMedia
             showGPS:(BOOL)showGPS
           showClock:(BOOL)showClock
           showVoice:(BOOL)showVoice
            showLock:(BOOL)showLock
              lowRAM:(BOOL)lowRAM
         translucent:(BOOL)translucent;
- (void)updateClock:(NSString *)clockStr speedKmh:(NSInteger)kmh batteryText:(NSString *)battStr overheating:(BOOL)hot tripText:(NSString *)tripStr;

@end

NS_ASSUME_NONNULL_END
