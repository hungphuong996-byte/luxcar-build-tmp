#import "LayoutEngine.h"

@implementation LuxCarLayoutEngine

+ (LuxCarSlotArrangement)arrangementForTopModule:(LuxCarModuleType)topModule swapBottom:(BOOL)swapBottom {
    LuxCarModuleType left;
    LuxCarModuleType right;
    switch (topModule) {
        case LuxCarModuleYouTube:
            left = LuxCarModuleGoogleMaps;
            right = LuxCarModuleVietMap;
            break;
        case LuxCarModuleGoogleMaps:
            left = LuxCarModuleYouTube;
            right = LuxCarModuleVietMap;
            break;
        case LuxCarModuleVietMap:
        default:
            topModule = LuxCarModuleVietMap;
            left = LuxCarModuleYouTube;
            right = LuxCarModuleGoogleMaps;
            break;
    }
    if (swapBottom) {
        LuxCarModuleType tmp = left;
        left = right;
        right = tmp;
    }
    LuxCarSlotArrangement arr = { topModule, left, right };
    return arr;
}

+ (LuxCarSlotArrangement)promoteModule:(LuxCarModuleType)module inArrangement:(LuxCarSlotArrangement)current {
    if (current.topModule == module) {
        return current;
    }
    LuxCarSlotArrangement next = current;
    LuxCarModuleType oldTop = current.topModule;
    if (current.bottomLeftModule == module) {
        next.topModule = module;
        next.bottomLeftModule = oldTop;
    } else if (current.bottomRightModule == module) {
        next.topModule = module;
        next.bottomRightModule = oldTop;
    }
    return next;
}

+ (LuxCarSlotArrangement)swapBottomInArrangement:(LuxCarSlotArrangement)current {
    LuxCarSlotArrangement next = current;
    next.bottomLeftModule = current.bottomRightModule;
    next.bottomRightModule = current.bottomLeftModule;
    return next;
}

+ (LuxCarSlotArrangement)rotateClockwise:(LuxCarSlotArrangement)current {
    LuxCarSlotArrangement next;
    next.topModule = current.bottomLeftModule;
    next.bottomLeftModule = current.bottomRightModule;
    next.bottomRightModule = current.topModule;
    return next;
}

+ (NSString *)displayNameForModule:(LuxCarModuleType)module {
    switch (module) {
        case LuxCarModuleVietMap: return @"VietMap";
        case LuxCarModuleYouTube: return @"YouTube";
        case LuxCarModuleGoogleMaps: return @"Google Maps";
    }
    return @"LuxCar";
}

+ (NSString *)ratioSummaryForTopModule:(LuxCarModuleType)topModule {
    switch (topModule) {
        case LuxCarModuleYouTube: return @"YouTube trên (16:9)";
        case LuxCarModuleGoogleMaps: return @"Google Maps trên (58/42)";
        case LuxCarModuleVietMap:
        default: return @"VietMap Live trên (52/48)";
    }
}

+ (CGFloat)bottomLeftRatioForLeft:(LuxCarModuleType)left right:(LuxCarModuleType)right {
    if (left == LuxCarModuleVietMap && right != LuxCarModuleVietMap) {
        return 0.42f;
    }
    if (right == LuxCarModuleVietMap && left != LuxCarModuleVietMap) {
        return 0.58f;
    }
    return 0.50f;
}

+ (LuxCarComputedLayout)computeLayoutInBounds:(CGRect)bounds
                                  arrangement:(LuxCarSlotArrangement)arrangement
                                      spacing:(CGFloat)spacing
                               verticalOffset:(CGFloat)verticalOffset {
    LuxCarComputedLayout result;
    memset(&result, 0, sizeof(result));

    CGFloat width = MAX(0.0f, CGRectGetWidth(bounds));
    CGFloat height = MAX(0.0f, CGRectGetHeight(bounds));
    BOOL isPortrait = (height >= width);
    result.isPortrait = isPortrait;

    if (isPortrait) {
        CGFloat baseRatio = 0.52f;
        if (arrangement.topModule == LuxCarModuleYouTube) {
            CGFloat ideal16x9 = (width * 9.0f / 16.0f) + 34.0f;
            CGFloat rawRatio = (height > 0.0f) ? (ideal16x9 / height) : 0.45f;
            baseRatio = MAX(0.38f, MIN(0.50f, rawRatio));
        } else if (arrangement.topModule == LuxCarModuleGoogleMaps) {
            baseRatio = 0.58f;
        } else {
            baseRatio = 0.52f;
        }

        CGFloat rawTopH = floorf((float)(height * baseRatio)) + verticalOffset;
        CGFloat minTopH = floorf((float)(height * 0.34f));
        CGFloat maxTopH = floorf((float)(height * 0.66f));
        CGFloat topH = MAX(minTopH, MIN(maxTopH, rawTopH));
        CGFloat bottomY = CGRectGetMinY(bounds) + topH + spacing;
        CGFloat bottomH = MAX(0.0f, CGRectGetMaxY(bounds) - bottomY);

        CGFloat leftRatio = [self bottomLeftRatioForLeft:arrangement.bottomLeftModule right:arrangement.bottomRightModule];
        CGFloat usableW = MAX(0.0f, width - spacing);
        CGFloat leftW = floorf((float)(usableW * leftRatio));
        CGFloat rightW = MAX(0.0f, usableW - leftW);

        result.topFrame = CGRectMake(CGRectGetMinX(bounds), CGRectGetMinY(bounds), width, topH);
        result.bottomLeftFrame = CGRectMake(CGRectGetMinX(bounds), bottomY, leftW, bottomH);
        result.bottomRightFrame = CGRectMake(CGRectGetMinX(bounds) + leftW + spacing, bottomY, rightW, bottomH);
        result.topRatio = (height > 0.0f) ? (topH / height) : baseRatio;
        result.bottomLeftWidthRatio = leftRatio;
    } else {
        CGFloat primaryRatio = 0.55f;
        if (arrangement.topModule == LuxCarModuleYouTube) {
            primaryRatio = 0.56f;
        } else if (arrangement.topModule == LuxCarModuleGoogleMaps) {
            primaryRatio = 0.60f;
        }

        CGFloat primaryW = floorf((float)(MAX(0.0f, width - spacing) * primaryRatio));
        CGFloat secondaryX = CGRectGetMinX(bounds) + primaryW + spacing;
        CGFloat secondaryW = MAX(0.0f, CGRectGetMaxX(bounds) - secondaryX);
        CGFloat halfH = floorf((float)(MAX(0.0f, height - spacing) * 0.5f));
        CGFloat lowerY = CGRectGetMinY(bounds) + halfH + spacing;
        CGFloat lowerH = MAX(0.0f, CGRectGetMaxY(bounds) - lowerY);

        result.topFrame = CGRectMake(CGRectGetMinX(bounds), CGRectGetMinY(bounds), primaryW, height);
        result.bottomLeftFrame = CGRectMake(secondaryX, CGRectGetMinY(bounds), secondaryW, halfH);
        result.bottomRightFrame = CGRectMake(secondaryX, lowerY, secondaryW, lowerH);
        result.topRatio = primaryRatio;
        result.bottomLeftWidthRatio = 0.50f;
    }

    return result;
}

@end
