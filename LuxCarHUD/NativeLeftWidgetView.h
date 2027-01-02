#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class LuxCarNativeLeftWidgetView;

@protocol LuxCarNativeLeftWidgetDelegate <NSObject>
- (void)nativeLeftWidgetDidRequestSwapTopApp:(LuxCarNativeLeftWidgetView *)widget;
- (void)nativeLeftWidget:(LuxCarNativeLeftWidgetView *)widget didChangeSpeedLimit:(NSInteger)newLimit;
- (void)nativeLeftWidgetDidRequestVoiceAI:(LuxCarNativeLeftWidgetView *)widget;
- (void)nativeLeftWidget:(LuxCarNativeLeftWidgetView *)widget didRequestQuickGoogleMapsQuery:(NSString *)query;
@end

/// Natively embedded inside CarPlay's bottom-left Dashboard widget container.
/// Automatically scales proportions cleanly for both VietMap Live card and Google Maps card.
@interface LuxCarNativeLeftWidgetView : UIView

@property (nonatomic, weak, nullable) id<LuxCarNativeLeftWidgetDelegate> delegate;
/// 0 = Top is Google Maps (so this bottom-left widget shows VIETMAP LIVE),
/// 1 = Top is VietMap Live (so this bottom-left widget shows GOOGLE MAPS).
@property (nonatomic, assign) NSInteger primaryTopApp;

- (void)applyPrimaryTopApp:(NSInteger)primaryTopApp animated:(BOOL)animated;
- (void)updateSpeedKmh:(NSInteger)kmh speedLimit:(NSInteger)limit overspeed:(BOOL)overspeed;
- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active;
- (void)refreshAssistantLabel:(NSString *)assistantName;

@end

NS_ASSUME_NONNULL_END
