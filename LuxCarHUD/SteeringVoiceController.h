#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "LayoutEngine.h"

NS_ASSUME_NONNULL_BEGIN

@class LuxCarSteeringVoiceController;

@protocol LuxCarSteeringVoiceDelegate <NSObject>
- (void)voiceController:(LuxCarSteeringVoiceController *)controller
     didUpdateListening:(BOOL)isListening
             statusText:(NSString *)statusText;
- (void)voiceController:(LuxCarSteeringVoiceController *)controller didUpdateAudioLevel:(CGFloat)normalizedLevel;
- (void)voiceControllerDidEndSession:(LuxCarSteeringVoiceController *)controller shouldResumeMedia:(BOOL)shouldResumeMedia;
- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestPromoteModule:(LuxCarModuleType)module;
- (void)voiceControllerDidRequestSwapBottom:(LuxCarSteeringVoiceController *)controller;
- (void)voiceControllerDidRequestRotateModules:(LuxCarSteeringVoiceController *)controller;
- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestYouTubeQuery:(nullable NSString *)query;
- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestGoogleMapsDestination:(NSString *)destination;
- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestSpeedLimit:(NSInteger)limit;
@end

@interface LuxCarSteeringVoiceController : NSObject

@property (nonatomic, weak, nullable) id<LuxCarSteeringVoiceDelegate> delegate;
@property (nonatomic, assign, readonly) BOOL isListening;

- (void)toggleListening;
- (void)startListening;
- (void)stopListeningAndProcess;
- (void)cancelSession;
- (void)speakVietnamese:(NSString *)text resumeMediaWhenDone:(BOOL)resumeMedia;

@end

NS_ASSUME_NONNULL_END
