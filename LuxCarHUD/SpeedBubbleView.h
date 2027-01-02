#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class LuxCarSpeedBubbleView;

@protocol LuxCarSpeedBubbleDelegate <NSObject>
- (void)speedBubble:(LuxCarSpeedBubbleView *)bubble didChangeSpeedLimit:(NSInteger)newLimit;
- (void)speedBubble:(LuxCarSpeedBubbleView *)bubble didFinishDraggingToCenter:(CGPoint)center inBounds:(CGRect)bounds;
@end

@interface LuxCarSpeedBubbleView : UIView

@property (nonatomic, weak, nullable) id<LuxCarSpeedBubbleDelegate> delegate;
@property (nonatomic, assign) NSInteger speedLimit;
@property (nonatomic, assign) NSInteger hudStyle;

- (instancetype)initWithInitialSpeedLimit:(NSInteger)limit;
- (void)updateSpeedKmh:(NSInteger)kmh overspeed:(BOOL)overspeed;
- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active;
- (void)applyOpacity:(CGFloat)opacity;
- (void)applyHudStyle:(NSInteger)style;

@end

NS_ASSUME_NONNULL_END
