#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "LayoutEngine.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kLuxCarHUDPrefsChangedNotification;
extern NSString *const kLuxCarHUDVietMapAlertNotification;
extern NSString *const kLuxCarHUDTriggerVoiceAINotification;
extern NSString *const kLuxCarHUDOpenGoogleMapsNotification;
extern NSString *const kLuxCarHUDOpenVietMapNotification;

@interface LuxCarPreferencesManager : NSObject

@property (nonatomic, assign, readonly) BOOL enabled;
@property (nonatomic, assign, readonly) BOOL nativeCarPlayMode;
@property (nonatomic, assign, readonly) NSInteger primaryTopApp; // 0 = Google Maps, 1 = VietMap Live
@property (nonatomic, assign, readonly) BOOL enableDiagnosticDump;

@property (nonatomic, assign, readonly) BOOL showSpeedBubble;
@property (nonatomic, assign, readonly) BOOL enableDashboard3Slot;
@property (nonatomic, assign, readonly) LuxCarModuleType topModule;
@property (nonatomic, assign, readonly) BOOL swapBottomSlots;
@property (nonatomic, assign, readonly) NSInteger hudStyle;
@property (nonatomic, assign, readonly) BOOL enableSteeringWheelAI;
@property (nonatomic, assign, readonly) BOOL enableVietMapAlertBridge;
@property (nonatomic, assign, readonly) BOOL enableChime;
@property (nonatomic, assign, readonly) BOOL enableOverspeedBeep;
@property (nonatomic, assign, readonly) NSInteger defaultSpeedLimit;
@property (nonatomic, assign, readonly) CGFloat bubbleOpacity;
@property (nonatomic, assign, readonly) CGFloat normalizedX;
@property (nonatomic, assign, readonly) CGFloat normalizedY;
@property (nonatomic, assign, readonly) CGFloat dockReserveHeight;
@property (nonatomic, assign, readonly) CGFloat splitVerticalOffset;
@property (nonatomic, copy, readonly) NSString *geminiAPIKey;
@property (nonatomic, copy, readonly) NSString *assistantName;
@property (nonatomic, copy, readonly) NSString *userTitle;
@property (nonatomic, assign, readonly) BOOL replaceSiriEverywhere;
@property (nonatomic, assign, readonly) NSInteger defaultNavApp;
@property (nonatomic, copy, readonly) NSString *defaultMusicApp;
@property (nonatomic, copy, readonly) NSString *homeAddress;
@property (nonatomic, copy, readonly) NSString *workAddress;
@property (nonatomic, copy, readonly) NSString *favoritePlaces;
@property (nonatomic, copy, readonly) NSString *customPersonaPrompt;
@property (nonatomic, assign, readonly) BOOL useNorthernFemaleVoice;
@property (nonatomic, copy, readonly) NSArray<NSString *> *selectedCarPlayApps;
- (BOOL)isCarPlayEnabledForBundleID:(NSString *)bundleID;

// Latest parsed VietMap Live alert bridged from SpringBoard notifications
@property (nonatomic, copy, readonly) NSString *latestAlertTitle;
@property (nonatomic, copy, readonly) NSString *latestAlertDistance;
@property (nonatomic, assign, readonly) NSInteger latestAlertSpeedLimit;
@property (nonatomic, assign, readonly) NSTimeInterval latestAlertTimestamp;

+ (instancetype)sharedManager;
- (void)reloadPreferences;
- (void)reloadLatestAlert;
- (void)saveSpeedLimit:(NSInteger)speedLimit;
- (void)savePrimaryTopApp:(NSInteger)appIndex;
- (void)saveNormalizedPositionX:(CGFloat)nx y:(CGFloat)ny;
- (void)saveTopModule:(LuxCarModuleType)topModule swapBottom:(BOOL)swapBottom;
- (void)publishVietMapAlertTitle:(NSString *)title distance:(NSString *)distance speedLimit:(NSInteger)speedLimit;
- (void)postTriggerVoiceAINotification;
- (void)requestOpenAppWithBundleID:(NSString *)bundleID;

@end

NS_ASSUME_NONNULL_END
