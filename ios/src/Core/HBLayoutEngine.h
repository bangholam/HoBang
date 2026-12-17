#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "HBTypes.h"

NS_ASSUME_NONNULL_BEGIN

@interface HBLayoutResult : NSObject
@property (nonatomic, copy) NSArray<NSValue *> *paneFrames;
@property (nonatomic, assign) CGRect primaryDividerFrame;
@property (nonatomic, assign) BOOL primaryDividerIsVertical;
@property (nonatomic, assign) BOOL hasPrimaryDivider;
@end

@interface HBLayoutEngine : NSObject

+ (NSInteger)paneCountForLayout:(HBLayoutMode)mode;
+ (NSString *)displayNameForLayout:(HBLayoutMode)mode;
+ (NSString *)shortIconLabelForLayout:(HBLayoutMode)mode;
+ (CGFloat)defaultPrimaryRatioForLayout:(HBLayoutMode)mode;

+ (HBLayoutResult *)computeLayout:(HBLayoutMode)mode
                    contentBounds:(CGRect)contentBounds
                     primaryRatio:(CGFloat)primaryRatio
                   secondaryRatio:(CGFloat)secondaryRatio
                          spacing:(CGFloat)spacing;

@end

NS_ASSUME_NONNULL_END
