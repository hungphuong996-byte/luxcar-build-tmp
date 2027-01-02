#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuxCarSiriVoiceOverlayView : UIView

@property (nonatomic, copy, nullable) void (^onDismissTapped)(void);

- (void)showListeningWithStatus:(NSString *)status transcript:(NSString *)transcript;
- (void)updateAudioLevel:(CGFloat)normalizedLevel;
- (void)showReplyWithStatus:(nullable NSString *)status text:(NSString *)replyText;
- (void)showReplyText:(NSString *)replyText;
- (void)dismiss;

@end

NS_ASSUME_NONNULL_END
