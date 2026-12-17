#import "HBLayoutEngine.h"

@implementation HBLayoutResult
@end

@implementation HBLayoutEngine

+ (NSInteger)paneCountForLayout:(HBLayoutMode)mode {
    switch (mode) {
        case HBLayoutModeSingleFull:      return 1;
        case HBLayoutModeSplitHorizontal: return 2;
        case HBLayoutModeSplitTopBottom:  return 2;
        case HBLayoutModeTripleLeftMain:  return 3;
        case HBLayoutModeTripleTopMain:   return 3;
        case HBLayoutModeQuadGrid:        return 4;
    }
    return 2;
}

+ (NSString *)displayNameForLayout:(HBLayoutMode)mode {
    switch (mode) {
        case HBLayoutModeSingleFull:      return @"Toàn màn hình (1 App)";
        case HBLayoutModeSplitHorizontal: return @"Chia đôi (Ngang)";
        case HBLayoutModeSplitTopBottom:  return @"Chia trên/dưới (Dọc)";
        case HBLayoutModeTripleLeftMain:  return @"3 App (1 Trái + 2 Phải)";
        case HBLayoutModeTripleTopMain:   return @"3 App (1 Trên + 2 Dưới)";
        case HBLayoutModeQuadGrid:        return @"Chia 4 ô (2x2)";
    }
    return @"Chia đôi (Ngang)";
}

+ (NSString *)shortIconLabelForLayout:(HBLayoutMode)mode {
    switch (mode) {
        case HBLayoutModeSingleFull:      return @"[1]";
        case HBLayoutModeSplitHorizontal: return @"[1|2]";
        case HBLayoutModeSplitTopBottom:  return @"[1/2]";
        case HBLayoutModeTripleLeftMain:  return @"[1|2:3]";
        case HBLayoutModeTripleTopMain:   return @"[1/2|3]";
        case HBLayoutModeQuadGrid:        return @"[2x2]";
    }
    return @"[1|2]";
}

+ (CGFloat)defaultPrimaryRatioForLayout:(HBLayoutMode)mode {
    switch (mode) {
        case HBLayoutModeTripleLeftMain: return 0.60;
        case HBLayoutModeTripleTopMain:  return 0.55;
        default:                         return 0.50;
    }
}

+ (HBLayoutResult *)computeLayout:(HBLayoutMode)mode
                    contentBounds:(CGRect)bounds
                     primaryRatio:(CGFloat)primaryRatio
                   secondaryRatio:(CGFloat)secondaryRatio
                          spacing:(CGFloat)gap {
    HBLayoutResult *result = [[HBLayoutResult alloc] init];
    CGFloat x = bounds.origin.x;
    CGFloat y = bounds.origin.y;
    CGFloat w = MAX(1.0, bounds.size.width);
    CGFloat h = MAX(1.0, bounds.size.height);

    CGFloat pRatio = MIN(0.78, MAX(0.22, primaryRatio));
    CGFloat sRatio = MIN(0.75, MAX(0.25, secondaryRatio));

    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    result.hasPrimaryDivider = NO;
    result.primaryDividerFrame = CGRectZero;
    result.primaryDividerIsVertical = YES;

    switch (mode) {
        case HBLayoutModeSingleFull:
            [frames addObject:[NSValue valueWithCGRect:bounds]];
            break;

        case HBLayoutModeSplitHorizontal: {
            CGFloat usableW = MAX(1.0, w - gap);
            CGFloat leftW = floor(usableW * pRatio);
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, leftW, h)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y, usableW - leftW, h)]];
            result.hasPrimaryDivider = YES;
            result.primaryDividerIsVertical = YES;
            result.primaryDividerFrame = CGRectMake(x + leftW - 6.0, y, gap + 12.0, h);
            break;
        }

        case HBLayoutModeSplitTopBottom: {
            CGFloat usableH = MAX(1.0, h - gap);
            CGFloat topH = floor(usableH * pRatio);
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, w, topH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y + topH + gap, w, usableH - topH)]];
            result.hasPrimaryDivider = YES;
            result.primaryDividerIsVertical = NO;
            result.primaryDividerFrame = CGRectMake(x, y + topH - 6.0, w, gap + 12.0);
            break;
        }

        case HBLayoutModeTripleLeftMain: {
            CGFloat usableW = MAX(1.0, w - gap);
            CGFloat leftW = floor(usableW * pRatio);
            CGFloat rightW = usableW - leftW;
            CGFloat usableH = MAX(1.0, h - gap);
            CGFloat rightTopH = floor(usableH * sRatio);
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, leftW, h)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y, rightW, rightTopH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y + rightTopH + gap, rightW, usableH - rightTopH)]];
            result.hasPrimaryDivider = YES;
            result.primaryDividerIsVertical = YES;
            result.primaryDividerFrame = CGRectMake(x + leftW - 6.0, y, gap + 12.0, h);
            break;
        }

        case HBLayoutModeTripleTopMain: {
            CGFloat usableH = MAX(1.0, h - gap);
            CGFloat topH = floor(usableH * pRatio);
            CGFloat botH = usableH - topH;
            CGFloat usableW = MAX(1.0, w - gap);
            CGFloat leftW = floor(usableW * sRatio);
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, w, topH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y + topH + gap, leftW, botH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y + topH + gap, usableW - leftW, botH)]];
            result.hasPrimaryDivider = YES;
            result.primaryDividerIsVertical = NO;
            result.primaryDividerFrame = CGRectMake(x, y + topH - 6.0, w, gap + 12.0);
            break;
        }

        case HBLayoutModeQuadGrid: {
            CGFloat usableW = MAX(1.0, w - gap);
            CGFloat leftW = floor(usableW * pRatio);
            CGFloat rightW = usableW - leftW;
            CGFloat usableH = MAX(1.0, h - gap);
            CGFloat topH = floor(usableH * sRatio);
            CGFloat botH = usableH - topH;
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, leftW, topH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y, rightW, topH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y + topH + gap, leftW, botH)]];
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(x + leftW + gap, y + topH + gap, rightW, botH)]];
            result.hasPrimaryDivider = YES;
            result.primaryDividerIsVertical = YES;
            result.primaryDividerFrame = CGRectMake(x + leftW - 6.0, y, gap + 12.0, h);
            break;
        }
    }

    result.paneFrames = [frames copy];
    return result;
}

@end
