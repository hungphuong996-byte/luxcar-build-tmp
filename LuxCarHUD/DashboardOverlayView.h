#import <UIKit/UIKit.h>
#import "LayoutEngine.h"

NS_ASSUME_NONNULL_BEGIN

@class LuxCarDashboardOverlayView;

@protocol LuxCarDashboardOverlayDelegate <NSObject>
- (void)dashboardOverlay:(LuxCarDashboardOverlayView *)overlay didChangeArrangement:(LuxCarSlotArrangement)arrangement;
- (void)dashboardOverlay:(LuxCarDashboardOverlayView *)overlay didChangeCollapsed:(BOOL)collapsed;
- (void)dashboardOverlay:(LuxCarDashboardOverlayView *)overlay didChangeSpeedLimit:(NSInteger)newLimit;
@end

@interface LuxCarDashboardOverlayView : UIView

@property (nonatomic, weak, nullable) id<LuxCarDashboardOverlayDelegate> delegate;
@property (nonatomic, assign, readonly) BOOL isCollapsed;
@property (nonatomic, assign, readonly) LuxCarSlotArrangement arrangement;

- (instancetype)initWithFrame:(CGRect)frame arrangement:(LuxCarSlotArrangement)arrangement;
- (void)applyArrangement:(LuxCarSlotArrangement)arrangement
       dockReserveHeight:(CGFloat)dockHeight
          verticalOffset:(CGFloat)verticalOffset
                animated:(BOOL)animated;
- (void)setCollapsed:(BOOL)collapsed animated:(BOOL)animated;
- (void)updateSpeedKmh:(NSInteger)kmh speedLimit:(NSInteger)limit overspeed:(BOOL)overspeed;
- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active;
- (void)triggerVoiceAssistantFromSteeringWheel;
- (void)handleMemoryWarning;
- (void)pauseAllMedia;

@end

NS_ASSUME_NONNULL_END
