#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LuxCarModuleType) {
    LuxCarModuleVietMap = 0,
    LuxCarModuleYouTube = 1,
    LuxCarModuleGoogleMaps = 2
};

typedef struct {
    LuxCarModuleType topModule;
    LuxCarModuleType bottomLeftModule;
    LuxCarModuleType bottomRightModule;
} LuxCarSlotArrangement;

typedef struct {
    CGRect topFrame;
    CGRect bottomLeftFrame;
    CGRect bottomRightFrame;
    CGFloat topRatio;
    CGFloat bottomLeftWidthRatio;
    BOOL isPortrait;
} LuxCarComputedLayout;

@interface LuxCarLayoutEngine : NSObject

+ (LuxCarSlotArrangement)arrangementForTopModule:(LuxCarModuleType)topModule swapBottom:(BOOL)swapBottom;
+ (LuxCarSlotArrangement)promoteModule:(LuxCarModuleType)module inArrangement:(LuxCarSlotArrangement)current;
+ (LuxCarSlotArrangement)swapBottomInArrangement:(LuxCarSlotArrangement)current;
+ (LuxCarSlotArrangement)rotateClockwise:(LuxCarSlotArrangement)current;
+ (NSString *)displayNameForModule:(LuxCarModuleType)module;
+ (NSString *)ratioSummaryForTopModule:(LuxCarModuleType)topModule;

+ (LuxCarComputedLayout)computeLayoutInBounds:(CGRect)bounds
                                  arrangement:(LuxCarSlotArrangement)arrangement
                                      spacing:(CGFloat)spacing
                               verticalOffset:(CGFloat)verticalOffset;

@end

NS_ASSUME_NONNULL_END
