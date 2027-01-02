#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <spawn.h>
#import <dlfcn.h>
#import <rootless.h>
#import "PreferencesManager.h"

extern char **environ;
#import "SpeedFilter.h"
#import "ChimePlayer.h"
#import "SteeringVoiceController.h"
#import "SiriVoiceOverlayView.h"
#import "LuxCarLogger.h"

// ============================================================================
// Private Apple DashBoard.framework / SpringBoard Declarations (iOS 16+)
// ============================================================================

@interface BBBulletin : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *sectionID;
@property (nonatomic, copy, readonly, nullable) NSString *title;
@property (nonatomic, copy, readonly, nullable) NSString *subtitle;
@property (nonatomic, copy, readonly, nullable) NSString *message;
@end

@interface BBServer : NSObject
- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations;
@end

@interface SBAssistantController : NSObject
- (BOOL)handleSiriButtonDownEventFromSource:(NSInteger)source activationEvent:(NSInteger)event;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
@end

@interface DBWidgetSceneViewController : UIViewController
@property (nonatomic, copy, nullable) NSString *targetBundleIdentifier;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL foreground;
@property (nonatomic, strong, nullable) UIView *sceneHostView;
- (void)_performSceneUpdateForeground:(BOOL)foreground;
- (void)_setSceneActive:(BOOL)active;
- (void)_handleTapGesture:(UITapGestureRecognizer *)gr;
@end

@interface DBSiriViewController : UIViewController
- (void)_requestDismissalWithReason:(long long)reason;
@end

@interface DBMapsNavigationWidgetViewController : DBWidgetSceneViewController
@end

@interface DBMapsWidgetViewController : DBWidgetSceneViewController
- (void)setWantsLargeSize:(BOOL)wantsLarge;
@end

@interface DBWidgetContainerViewController : UIViewController
@property (nonatomic, readonly, nullable) DBMapsWidgetViewController *mapsWidgetController;
@property (nonatomic, assign) BOOL sceneWidgetsActive;
@property (nonatomic, assign) BOOL sceneWidgetsEnabled;
@property (nonatomic, assign) BOOL sceneWidgetsForeground;
- (void)_updateMapWidgetSizes;
- (void)requestSizeChange;
@end

@interface DBTodayViewController : UIViewController
@property (nonatomic, retain, nullable) DBMapsNavigationWidgetViewController *mapsNavigationWidgetController;
@property (nonatomic, retain, nullable) DBWidgetContainerViewController *widgetContainerViewController;
@property (nonatomic, retain, nullable) NSString *navigationWidgetBundleIdentifier;
@property (nonatomic, retain, nullable) NSLayoutConstraint *squareContainerHeightConstraint;
- (void)_updateNavigationWidgetsForIdentifier:(nullable NSString *)identifier;
- (void)reloadConstraints;
@end

// ============================================================================
// Passthrough Window for Compact ViVi Bottom Bar
// ============================================================================

static NSString *const kBundleGoogleMaps = @"com.google.Maps";
static NSString *const kBundleVietMapLive = @"vn.vietmap.live";

static NSString *const kDarwinStartVoiceDaemon  = @"com.luxcar.hud/startVoiceDaemon";
static NSString *const kDarwinStopVoiceDaemon   = @"com.luxcar.hud/stopVoiceDaemon";
static NSString *const kDarwinDaemonAck         = @"com.luxcar.hud/daemonAck";
static NSString *const kDarwinLaunchVoiceDaemon = @"com.luxcar.hud/launchVoiceDaemon";
static NSString *const kDarwinStartVoiceInApp   = @"com.luxcar.hud/startVoiceInApp";
static NSString *const kDarwinVoiceAck          = @"com.luxcar.hud/voiceAck";
static NSString *const kDarwinVoiceStateUpdated = @"com.luxcar.hud/voiceStateUpdated";
static NSString *const kDarwinVoiceStateRelayed = @"com.luxcar.hud/voiceStateRelayed";
static NSString *const kDarwinExecuteVoiceAction = @"com.luxcar.hud/executeVoiceAction";
static NSString *const kDarwinMediaCommand       = @"com.luxcar.hud/mediaCommand";
static NSString *const kDarwinOpenAppOnCarPlay   = @"com.luxcar.hud/openAppOnCarPlay";
static NSString *const kDarwinDeliverMapOnCarPlay = @"com.luxcar.hud/deliverMapURLOnCarPlay";
static NSString *const kDarwinGoToDashboard      = @"com.luxcar.hud/goToDashboard";
static NSString *const kDarwinNeedForegroundMic = @"com.luxcar.hud/needForegroundForMic";
static NSString *const kDarwinVoiceSessionEnded = @"com.luxcar.hud/voiceSessionEnded";
static NSString *const kDarwinSwapMaps          = @"com.luxcar.hud/swapMaps";
static NSString *const kDarwinPromoteVietMap    = @"com.luxcar.hud/promoteVietMap";
static NSString *const kDarwinPromoteGoogleMaps = @"com.luxcar.hud/promoteGoogleMaps";

static NSString *const kDaemonVoiceActionPath   = @"/var/mobile/Library/Preferences/com.luxcar.hud.voiceaction.plist";
static NSString *const kDaemonMediaCommandPath  = @"/var/mobile/Library/Preferences/com.luxcar.hud.mediacmd.plist";

static NSString *LuxCarAppDocumentsDir(void) {
    static NSString *cachedDocs = nil;
    if (cachedDocs.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:cachedDocs]) {
        return cachedDocs;
    }
    @try {
        Class proxyCls = objc_getClass("LSApplicationProxy");
        if (proxyCls && [proxyCls respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
            id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyCls, @selector(applicationProxyForIdentifier:), @"com.luxcar.app");
            if (proxy && [proxy respondsToSelector:@selector(dataContainerURL)]) {
                NSURL *containerURL = ((id (*)(id, SEL))objc_msgSend)(proxy, @selector(dataContainerURL));
                if (containerURL.path.length > 0) {
                    cachedDocs = [containerURL.path stringByAppendingPathComponent:@"Documents"];
                    return cachedDocs;
                }
            }
        }
    } @catch (NSException *ex) {}
    return @"/var/mobile/Media/LuxCar";
}

static NSString *LuxCarVoiceTriggerPath(void) {
    return [LuxCarAppDocumentsDir() stringByAppendingPathComponent:@"voice_trigger.plist"];
}

static NSString *LuxCarVoiceStatePath(void) {
    return [LuxCarAppDocumentsDir() stringByAppendingPathComponent:@"voice_state.plist"];
}

static NSString *LuxCarVoiceActionPath(void) {
    return [LuxCarAppDocumentsDir() stringByAppendingPathComponent:@"voice_action.plist"];
}

static NSString *const kRelayedVoiceStatePath = @"/var/mobile/Library/Preferences/com.luxcar.hud.voicestate.plist";

static void LuxCarPostDarwin(NSString *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name,
                                         NULL, NULL, YES);
}

@interface LuxCarViViPassthroughWindow : UIWindow
@end

@implementation LuxCarViViPassthroughWindow
- (BOOL)_canBecomeKeyWindow {
    // Never steal keyWindow/focus from fullscreen CarBridge YouTube or CarPlay apps!
    return NO;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}
@end

// ============================================================================
// Coordinator for Native Dual-Scene DashBoard Optimization + ViVi Voice AI
// ============================================================================

@interface LuxCarHUDCoordinator : NSObject <CLLocationManagerDelegate>
@property (nonatomic, weak, nullable) UIWindowScene *attachedScene;
@property (nonatomic, weak, nullable) id activeDashboard;
@property (nonatomic, weak, nullable) DBTodayViewController *todayVC;
@property (nonatomic, weak, nullable) DBMapsNavigationWidgetViewController *topMapsVC;
@property (nonatomic, weak, nullable) DBMapsWidgetViewController *bottomLeftMapsVC;

@property (nonatomic, strong, nullable) UIView *miniControlPill;
@property (nonatomic, strong, nullable) UIButton *miniSwapButton;
@property (nonatomic, strong, nullable) UIButton *miniMicButton;
@property (nonatomic, strong, nullable) UILabel *miniAlertToast;

@property (nonatomic, strong, nullable) UIWindow *voiceOverlayWindow;
@property (nonatomic, strong, nullable) LuxCarSiriVoiceOverlayView *siriOverlay;
@property (nonatomic, strong, nullable) NSTimer *voiceOverlaySafetyTimer;

@property (nonatomic, strong) CLLocationManager *locationManager;
@property (nonatomic, strong) LuxCarSpeedFilter *speedFilter;
@property (nonatomic, assign) BOOL wasOverspeed;
@property (nonatomic, assign) BOOL isUpdatingDualScenes;
@property (nonatomic, assign) BOOL isSwapping;
@property (nonatomic, assign) BOOL isVoiceSessionActive;
@property (nonatomic, copy, nullable) NSString *activeFullscreenBundleBeforeMic;
@property (nonatomic, assign) NSTimeInterval lastVoiceTriggerTime;

+ (instancetype)sharedCoordinator;
- (NSString *)desiredTopBundleID;
- (NSString *)desiredBottomLeftBundleID;
- (void)applyDualSceneTargetsToTodayVC:(DBTodayViewController *)todayVC animated:(BOOL)animated;
- (void)attachMiniControlsToBottomLeftVC:(DBMapsWidgetViewController *)vc;
- (void)layoutMiniControlsInView:(UIView *)hostView;
- (BOOL)isPointInsideMiniControls:(CGPoint)pt inView:(UIView *)view;
- (void)attachToCarPlaySceneIfNeeded:(UIWindowScene *)scene;
- (void)detachFromScene:(UIWindowScene *)scene;
- (void)dismissVoiceOverlay;
- (void)refreshVoiceStateFromSharedFile;
- (void)openPendingActionAppOnCarPlay;
- (void)deliverMapURLOnCarPlayAndKeepDashboard;
- (void)returnCarPlayToDashboard;
- (void)triggerVoiceViaLuxCarApp;
- (void)switchTopMapToAppIndex:(NSInteger)appIndex;
- (void)handleMiniSwapTapped;
@end

static void LuxCarVoiceEndedCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] dismissVoiceOverlay];
    });
}
static void LuxCarVoiceStateCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] refreshVoiceStateFromSharedFile];
    });
}
static void LuxCarSwapMapsCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] handleMiniSwapTapped];
    });
}
static void LuxCarPromoteVMCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] switchTopMapToAppIndex:1];
    });
}
static void LuxCarPromoteGMCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] switchTopMapToAppIndex:0];
    });
}
static void LuxCarOpenAppOnCarPlayCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] openPendingActionAppOnCarPlay];
    });
}
static void LuxCarDeliverMapOnCarPlayCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] deliverMapURLOnCarPlayAndKeepDashboard];
    });
}
static void LuxCarGoToDashboardCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarHUDCoordinator sharedCoordinator] returnCarPlayToDashboard];
    });
}

@implementation LuxCarHUDCoordinator

+ (instancetype)sharedCoordinator {
    static LuxCarHUDCoordinator *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LuxCarHUDCoordinator alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _speedFilter = [[LuxCarSpeedFilter alloc] initWithAlpha:0.35 deadzoneKmh:2.0];
        _locationManager = [[CLLocationManager alloc] init];
        _locationManager.delegate = self;
        _locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation;
        _locationManager.distanceFilter = kCLDistanceFilterNone;

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(handlePrefsChanged) name:kLuxCarHUDPrefsChangedNotification object:nil];
        [nc addObserver:self selector:@selector(handleVietMapAlertUpdated) name:kLuxCarHUDVietMapAlertNotification object:nil];
        [nc addObserver:self selector:@selector(handleSteeringVoiceTrigger) name:kLuxCarHUDTriggerVoiceAINotification object:nil];
        [nc addObserver:self selector:@selector(handleSceneDidActivate:) name:UISceneDidActivateNotification object:nil];
        [nc addObserver:self selector:@selector(handleSceneDidDisconnect:) name:UISceneDidDisconnectNotification object:nil];

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarVoiceEndedCallback, (__bridge CFStringRef)kDarwinVoiceSessionEnded, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarVoiceStateCallback, (__bridge CFStringRef)kDarwinVoiceStateUpdated, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarVoiceStateCallback, (__bridge CFStringRef)kDarwinVoiceStateRelayed, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarSwapMapsCallback, (__bridge CFStringRef)kDarwinSwapMaps, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarPromoteVMCallback, (__bridge CFStringRef)kDarwinPromoteVietMap, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarPromoteGMCallback, (__bridge CFStringRef)kDarwinPromoteGoogleMaps, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarOpenAppOnCarPlayCallback, (__bridge CFStringRef)kDarwinOpenAppOnCarPlay, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarDeliverMapOnCarPlayCallback, (__bridge CFStringRef)kDarwinDeliverMapOnCarPlay, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarGoToDashboardCallback, (__bridge CFStringRef)kDarwinGoToDashboard, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

- (NSString *)desiredTopBundleID {
    NSInteger primary = [LuxCarPreferencesManager sharedManager].primaryTopApp;
    return (primary == 1) ? kBundleVietMapLive : kBundleGoogleMaps;
}

- (NSString *)desiredBottomLeftBundleID {
    NSInteger primary = [LuxCarPreferencesManager sharedManager].primaryTopApp;
    return (primary == 1) ? kBundleGoogleMaps : kBundleVietMapLive;
}

- (BOOL)isCarPlayScene:(UIWindowScene *)scene {
    if (![scene isKindOfClass:[UIWindowScene class]]) return NO;
    if (scene.screen.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomCarPlay) return YES;
    if (scene.screen && scene.screen != [UIScreen mainScreen]) {
        NSString *role = scene.session.role ?: @"";
        if ([role containsString:@"CarPlay"] || [role containsString:@"Template"]) return YES;
    }
    return NO;
}

- (void)handleSceneDidActivate:(NSNotification *)note {
    UIWindowScene *scene = note.object;
    if ([self isCarPlayScene:scene]) {
        [self attachToCarPlaySceneIfNeeded:scene];
    }
}

- (void)handleSceneDidDisconnect:(NSNotification *)note {
    UIWindowScene *scene = note.object;
    if (scene && scene == self.attachedScene) {
        [self detachFromScene:scene];
    }
}

- (void)attachToCarPlaySceneIfNeeded:(UIWindowScene *)scene {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self isCarPlayScene:scene]) return;
        LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
        [prefs reloadPreferences];
        if (!prefs.enabled) return;

        if (self.attachedScene == scene && self.voiceOverlayWindow != nil) {
            return;
        }

        self.attachedScene = scene;
        [self.speedFilter reset];
        self.wasOverspeed = NO;

        LuxCarViViPassthroughWindow *voiceWin = [[LuxCarViViPassthroughWindow alloc] initWithWindowScene:scene];
        voiceWin.frame = scene.coordinateSpace.bounds;
        // Highest possible windowLevel so AI mic bar floats cleanly above EVERY CarPlay & CarBridge fullscreen window!
        voiceWin.windowLevel = 100000.0;
        voiceWin.backgroundColor = [UIColor clearColor];
        voiceWin.hidden = YES;

        UIViewController *voiceRoot = [[UIViewController alloc] init];
        voiceRoot.view.backgroundColor = [UIColor clearColor];
        voiceWin.rootViewController = voiceRoot;

        LuxCarSiriVoiceOverlayView *siri = [[LuxCarSiriVoiceOverlayView alloc] initWithFrame:voiceRoot.view.bounds];
        siri.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        __weak typeof(self) weakSelf = self;
        siri.onDismissTapped = ^{
            [weakSelf dismissVoiceOverlay];
        };
        [voiceRoot.view addSubview:siri];
        self.siriOverlay = siri;
        self.voiceOverlayWindow = voiceWin;

        LuxCarHUDLog(@"DualScene", @"Attached v5.4.2 CarPlay scene %.0fx%.0f (top=%@, left=%@)",
                     voiceWin.frame.size.width, voiceWin.frame.size.height,
                     [self desiredTopBundleID], [self desiredBottomLeftBundleID]);
    });
}

- (void)detachFromScene:(UIWindowScene *)scene {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (scene != self.attachedScene) return;
        [self.voiceOverlaySafetyTimer invalidate];
        self.voiceOverlaySafetyTimer = nil;
        [self.locationManager stopUpdatingLocation];
        [self.speedFilter reset];
        self.voiceOverlayWindow.hidden = YES;
        self.voiceOverlayWindow = nil;
        self.siriOverlay = nil;
        self.attachedScene = nil;
    });
}

#pragma mark - Native DashBoard Dual-Scene & Proportional Ratio Engine (Safe, Zero-Reparent)

- (void)applyDualSceneTargetsToTodayVC:(DBTodayViewController *)todayVC animated:(BOOL)animated {
    if (!todayVC || self.isUpdatingDualScenes || self.isSwapping) return;
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (!prefs.enabled || !prefs.nativeCarPlayMode) return;

    self.todayVC = todayVC;
    self.isUpdatingDualScenes = YES;

    NSString *topID = [self desiredTopBundleID];
    NSString *leftID = [self desiredBottomLeftBundleID];

    @try {
        DBMapsNavigationWidgetViewController *topMapVC = [todayVC respondsToSelector:@selector(mapsNavigationWidgetController)]
            ? todayVC.mapsNavigationWidgetController : nil;
        DBWidgetContainerViewController *containerVC = [todayVC respondsToSelector:@selector(widgetContainerViewController)]
            ? todayVC.widgetContainerViewController : nil;
        DBMapsWidgetViewController *leftMapVC = (containerVC && [containerVC respondsToSelector:@selector(mapsWidgetController)])
            ? containerVC.mapsWidgetController : nil;

        if (topMapVC) {
            self.topMapsVC = topMapVC;
            if ([topMapVC respondsToSelector:@selector(setTargetBundleIdentifier:)] &&
                ![topMapVC.targetBundleIdentifier isEqualToString:topID]) {
                topMapVC.targetBundleIdentifier = topID;
            }
        }
        if (leftMapVC) {
            self.bottomLeftMapsVC = leftMapVC;
            if ([leftMapVC respondsToSelector:@selector(setTargetBundleIdentifier:)] &&
                ![leftMapVC.targetBundleIdentifier isEqualToString:leftID]) {
                leftMapVC.targetBundleIdentifier = leftID;
            }
            [self attachMiniControlsToBottomLeftVC:leftMapVC];
        }

        if ([todayVC respondsToSelector:@selector(squareContainerHeightConstraint)]) {
            NSLayoutConstraint *sqConstraint = todayVC.squareContainerHeightConstraint;
            CGFloat totalH = todayVC.view.bounds.size.height;
            if (sqConstraint && totalH > 200.0f) {
                CGFloat desiredBottomRatio = (prefs.primaryTopApp == 0) ? 0.45f : 0.50f;
                CGFloat targetBottomH = roundf(totalH * desiredBottomRatio);
                if (fabs(sqConstraint.constant - targetBottomH) > 2.0f) {
                    sqConstraint.constant = targetBottomH;
                    if (animated) {
                        [UIView animateWithDuration:0.25 animations:^{
                            [todayVC.view layoutIfNeeded];
                        }];
                    } else {
                        [todayVC.view setNeedsLayout];
                    }
                    LuxCarHUDLog(@"Ratio", @"Adjusted squareContainerHeightConstraint=%.0f (%.0f%% bottom) on totalH=%.0f",
                                 targetBottomH, desiredBottomRatio * 100.0f, totalH);
                }
            }
        }
    } @catch (NSException *ex) {
        LuxCarHUDLog(@"DualScene", @"Exception applying dual scenes: %@", ex.reason);
    }

    self.isUpdatingDualScenes = NO;
}

- (void)attachMiniControlsToBottomLeftVC:(DBMapsWidgetViewController *)vc {
    if (!vc || !vc.view) return;
    self.bottomLeftMapsVC = vc;

    if (!self.miniControlPill) {
        UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 68, 24)];
        pill.backgroundColor = [UIColor colorWithRed:0.06 green:0.09 blue:0.15 alpha:0.88];
        pill.layer.cornerRadius = 12.0f;
        pill.layer.borderWidth = 1.0f;
        pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
        pill.clipsToBounds = YES;

        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.0f weight:UIImageSymbolWeightBold];

        UIButton *swapBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        UIImage *swapImg = [UIImage systemImageNamed:@"arrow.left.arrow.right" withConfiguration:symCfg];
        if (swapImg) {
            [swapBtn setImage:[swapImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
            swapBtn.tintColor = [UIColor whiteColor];
        } else {
            [swapBtn setTitle:@"SWAP" forState:UIControlStateNormal];
            [swapBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            swapBtn.titleLabel.font = [UIFont systemFontOfSize:9.0f weight:UIFontWeightHeavy];
        }
        swapBtn.frame = CGRectMake(2, 0, 32, 24);
        [swapBtn addTarget:self action:@selector(handleMiniSwapTapped) forControlEvents:UIControlEventTouchUpInside];

        UIButton *micBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        UIImage *micImg = [UIImage systemImageNamed:@"mic.fill" withConfiguration:symCfg];
        if (micImg) {
            [micBtn setImage:[micImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
            micBtn.tintColor = [UIColor colorWithRed:0.25 green:0.88 blue:1.00 alpha:1.0];
        } else {
            [micBtn setTitle:@"AI" forState:UIControlStateNormal];
            [micBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            micBtn.titleLabel.font = [UIFont systemFontOfSize:10.0f weight:UIFontWeightBold];
        }
        micBtn.frame = CGRectMake(34, 0, 32, 24);
        [micBtn addTarget:self action:@selector(handleMiniMicTapped) forControlEvents:UIControlEventTouchUpInside];

        [pill addSubview:swapBtn];
        [pill addSubview:micBtn];
        self.miniSwapButton = swapBtn;
        self.miniMicButton = micBtn;
        self.miniControlPill = pill;

        UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
        toast.backgroundColor = [UIColor colorWithRed:0.82 green:0.14 blue:0.14 alpha:0.94];
        toast.textColor = [UIColor whiteColor];
        toast.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightHeavy];
        toast.textAlignment = NSTextAlignmentCenter;
        toast.layer.cornerRadius = 8.0f;
        toast.clipsToBounds = YES;
        toast.hidden = YES;
        self.miniAlertToast = toast;
    }

    if (self.miniControlPill.superview != vc.view) {
        [self.miniControlPill removeFromSuperview];
        [vc.view addSubview:self.miniControlPill];
    }
    if (self.miniAlertToast.superview != vc.view) {
        [self.miniAlertToast removeFromSuperview];
        [vc.view addSubview:self.miniAlertToast];
    }
    [vc.view bringSubviewToFront:self.miniControlPill];
    [vc.view bringSubviewToFront:self.miniAlertToast];
    [self layoutMiniControlsInView:vc.view];
}

- (void)layoutMiniControlsInView:(UIView *)hostView {
    if (!hostView || !self.miniControlPill) return;
    CGFloat w = hostView.bounds.size.width;
    if (w < 60.0f) return;
    CGRect targetPill = CGRectMake(w - 74.0f, 6.0f, 68.0f, 24.0f);
    if (!CGRectEqualToRect(self.miniControlPill.frame, targetPill)) {
        self.miniControlPill.frame = targetPill;
    }
    CGRect targetToast = CGRectMake(6.0f, 34.0f, w - 12.0f, 24.0f);
    if (!CGRectEqualToRect(self.miniAlertToast.frame, targetToast)) {
        self.miniAlertToast.frame = targetToast;
    }
}

- (BOOL)isPointInsideMiniControls:(CGPoint)pt inView:(UIView *)view {
    if (!self.miniControlPill || self.miniControlPill.hidden || !view) return NO;
    CGRect pillRect = [self.miniControlPill convertRect:self.miniControlPill.bounds toView:view];
    return CGRectContainsPoint(CGRectInset(pillRect, -10.0f, -10.0f), pt);
}

#pragma mark - Actions & Events

- (void)handleMiniSwapTapped {
    NSInteger current = [LuxCarPreferencesManager sharedManager].primaryTopApp;
    [self switchTopMapToAppIndex:(current == 0 ? 1 : 0)];
}

- (void)triggerVoiceViaLuxCarApp {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.lastVoiceTriggerTime < 0.65) {
        return;
    }
    self.lastVoiceTriggerTime = now;

    // 1-press Toggle: if AI is currently active (listening, thinking, or speaking), cancel immediately!
    if (self.voiceOverlayWindow && !self.voiceOverlayWindow.hidden) {
        LuxCarHUDLog(@"VoiceBridge", @"Toggle CANCEL active voice session");
        [self dismissVoiceOverlay];
        LuxCarPostDarwin(kDarwinStopVoiceDaemon);
        return;
    }

    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    NSString *name = prefs.assistantName ?: @"VinFast";
    LuxCarHUDLog(@"VoiceBridge", @"Triggering ViVi Voice AI via LuxCarApp (assistant=%@)", name);

    self.isVoiceSessionActive = YES;
    self.voiceOverlayWindow.windowLevel = 100000.0;
    self.voiceOverlayWindow.hidden = NO;
    [self.siriOverlay showListeningWithStatus:[NSString stringWithFormat:@"%@ AI · Đang lắng nghe", name]
                                   transcript:@"Nói lệnh tìm đường, mở nhạc hoặc hỏi AI..."];

    [self.voiceOverlaySafetyTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.voiceOverlaySafetyTimer = [NSTimer scheduledTimerWithTimeInterval:30.0 repeats:NO block:^(NSTimer *timer) {
        [weakSelf dismissVoiceOverlay];
    }];

    // 1. Trigger system LaunchDaemon luxcard directly (0ms, works without any external app!)
    LuxCarPostDarwin(kDarwinStartVoiceDaemon);

    // 2. Keep fallback trigger for SpringBoard watchdog (only wakes LuxCarApp if luxcard didn't ACK)
    NSDictionary *trig = @{ @"timestamp": @([[NSDate date] timeIntervalSince1970]), @"assistant": name };
    [trig writeToFile:LuxCarVoiceTriggerPath() atomically:YES];
    LuxCarPostDarwin(kDarwinLaunchVoiceDaemon);
}

- (void)refreshVoiceStateFromSharedFile {
    NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:kRelayedVoiceStatePath];
    if (![state isKindOfClass:[NSDictionary class]]) {
        state = [NSDictionary dictionaryWithContentsOfFile:LuxCarVoiceStatePath()];
    }
    if (![state isKindOfClass:[NSDictionary class]]) return;
    NSString *status = [state[@"status"] isKindOfClass:[NSString class]] ? state[@"status"] : @"";
    NSString *detail = [state[@"detail"] isKindOfClass:[NSString class]] ? state[@"detail"] : @"";
    NSString *mode = [state[@"mode"] isKindOfClass:[NSString class]] ? state[@"mode"] : @"listening";

    self.voiceOverlayWindow.hidden = NO;
    if ([mode isEqualToString:@"reply"]) {
        [self.siriOverlay showReplyWithStatus:status text:(detail.length > 0 ? detail : status)];
    } else {
        [self.siriOverlay showListeningWithStatus:status transcript:detail];
    }

    [self.voiceOverlaySafetyTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.voiceOverlaySafetyTimer = [NSTimer scheduledTimerWithTimeInterval:22.0 repeats:NO block:^(NSTimer *timer) {
        [weakSelf dismissVoiceOverlay];
    }];
}

- (void)dismissVoiceOverlay {
    self.isVoiceSessionActive = NO;
    [self.voiceOverlaySafetyTimer invalidate];
    self.voiceOverlaySafetyTimer = nil;
    [self.siriOverlay dismiss];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.voiceOverlayWindow.hidden = YES;
    });
}

static NSString *LuxCarGetCurrentActiveCarPlayBundleID(id dash) {
    if (!dash) return nil;
    @try {
        id ws = [dash respondsToSelector:@selector(workspace)]
            ? ((id (*)(id, SEL))objc_msgSend)(dash, @selector(workspace)) : nil;
        SEL stateSel = NSSelectorFromString(@"state");
        id state = (ws && [ws respondsToSelector:stateSel])
            ? ((id (*)(id, SEL))objc_msgSend)(ws, stateSel) : nil;
        if (state) {
            for (NSString *selName in @[@"activeBundleIdentifier", @"baseEntity", @"activeEntity"]) {
                SEL s = NSSelectorFromString(selName);
                if ([state respondsToSelector:s]) {
                    id val = ((id (*)(id, SEL))objc_msgSend)(state, s);
                    if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) return (NSString *)val;
                    if (val) {
                        for (NSString *idSelName in @[@"bundleIdentifier", @"identifier"]) {
                            SEL is = NSSelectorFromString(idSelName);
                            if ([val respondsToSelector:is]) {
                                id bid = ((id (*)(id, SEL))objc_msgSend)(val, is);
                                if ([bid isKindOfClass:[NSString class]] && ((NSString *)bid).length > 0) return (NSString *)bid;
                            }
                        }
                    }
                }
            }
        }
    } @catch (NSException *ex) {}
    return nil;
}

static NSString *LuxCarExtractBundleIDFromIconView(UIView *v) {
    if (!v) return nil;
    @try {
        SEL iconSel = NSSelectorFromString(@"icon");
        if ([v respondsToSelector:iconSel]) {
            id icon = ((id (*)(id, SEL))objc_msgSend)(v, iconSel);
            if (icon) {
                for (NSString *selName in @[@"applicationBundleID", @"leafIdentifier", @"bundleIdentifier"]) {
                    SEL s = NSSelectorFromString(selName);
                    if ([icon respondsToSelector:s]) {
                        id val = ((id (*)(id, SEL))objc_msgSend)(icon, s);
                        if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) {
                            return (NSString *)val;
                        }
                    }
                }
            }
        }
        SEL appInfoSel = NSSelectorFromString(@"applicationInfo");
        if ([v respondsToSelector:appInfoSel]) {
            id info = ((id (*)(id, SEL))objc_msgSend)(v, appInfoSel);
            if (info && [info respondsToSelector:@selector(bundleIdentifier)]) {
                id val = ((id (*)(id, SEL))objc_msgSend)(info, @selector(bundleIdentifier));
                if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) return (NSString *)val;
            }
        }
        SEL bidSel = NSSelectorFromString(@"bundleIdentifier");
        if ([v respondsToSelector:bidSel]) {
            id val = ((id (*)(id, SEL))objc_msgSend)(v, bidSel);
            if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) return (NSString *)val;
        }
    } @catch (NSException *ex) {}
    return nil;
}

static UIView *LuxCarFindIconViewInHierarchy(UIView *root, NSString *targetBundleID, NSMutableArray<NSString *> *seenBids) {
    if (!root) return nil;
    NSString *clsName = NSStringFromClass([root class]) ?: @"";
    if ([clsName containsString:@"Icon"] || [clsName containsString:@"Dock"] || [clsName containsString:@"App"]) {
        NSString *bid = LuxCarExtractBundleIDFromIconView(root);
        if (bid.length > 0) {
            if (seenBids.count < 12 && ![seenBids containsObject:bid]) {
                [seenBids addObject:[NSString stringWithFormat:@"%@(%@)", bid, clsName]];
            }
            if ([bid isEqualToString:targetBundleID]) {
                return root;
            }
        }
    }
    for (UIView *sub in root.subviews) {
        UIView *found = LuxCarFindIconViewInHierarchy(sub, targetBundleID, seenBids);
        if (found) return found;
    }
    return nil;
}

static BOOL LuxCarTapCarPlayIconForBundleID(UIWindowScene *scene, NSString *bundleID) {
    if (!scene || bundleID.length == 0) return NO;
    NSMutableArray<NSString *> *seen = [NSMutableArray array];
    UIView *iconView = nil;
    for (UIWindow *win in scene.windows) {
        iconView = LuxCarFindIconViewInHierarchy(win, bundleID, seen);
        if (iconView) break;
    }
    if (!iconView) {
        LuxCarHUDLog(@"CarPlayLaunch", @"No live IconView for %@ (seen: %@)", bundleID, [seen componentsJoinedByString:@", "]);
        return NO;
    }
    @try {
        SEL delSel = NSSelectorFromString(@"delegate");
        id del = [iconView respondsToSelector:delSel] ? ((id (*)(id, SEL))objc_msgSend)(iconView, delSel) : nil;
        for (NSString *selName in @[@"iconTapped:", @"iconViewWasTapped:", @"didTapIconView:"]) {
            SEL tapSel = NSSelectorFromString(selName);
            if (del && [del respondsToSelector:tapSel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(del, tapSel, iconView);
                LuxCarHUDLog(@"CarPlayLaunch", @"Tapped live CarPlay IconView (%@) for %@ via delegate.%@", NSStringFromClass([iconView class]), bundleID, selName);
                return YES;
            }
        }
        if ([iconView isKindOfClass:[UIControl class]]) {
            [(UIControl *)iconView sendActionsForControlEvents:UIControlEventTouchUpInside];
            LuxCarHUDLog(@"CarPlayLaunch", @"Tapped live CarPlay IconView (%@) for %@ via UIControl TouchUpInside", NSStringFromClass([iconView class]), bundleID);
            return YES;
        }
        for (NSString *selName in @[@"tap", @"_handleTapGesture:", @"handleTap:"]) {
            SEL s = NSSelectorFromString(selName);
            if ([iconView respondsToSelector:s]) {
                if ([selName hasSuffix:@":"]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(iconView, s, nil);
                } else {
                    ((void (*)(id, SEL))objc_msgSend)(iconView, s);
                }
                LuxCarHUDLog(@"CarPlayLaunch", @"Tapped live CarPlay IconView (%@) for %@ via self.%@", NSStringFromClass([iconView class]), bundleID, selName);
                return YES;
            }
        }
        LuxCarHUDLog(@"CarPlayLaunch", @"Found IconView (%@) for %@ (delegate=%@) but no known tap selector", NSStringFromClass([iconView class]), bundleID, del ? NSStringFromClass([del class]) : @"nil");
    } @catch (NSException *ex) {
        LuxCarHUDLog(@"CarPlayLaunch", @"Exception tapping IconView for %@: %@", bundleID, ex.reason);
    }
    return NO;
}

static id LuxCarResolveDBApplication(id dash, NSString *bundleID, NSString **sourceOut) {
    if (bundleID.length == 0) return nil;
    SEL appByBidSel = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    SEL infoByBidSel = NSSelectorFromString(@"applicationInfoForBundleIdentifier:");
    Class appCtrlCls = objc_getClass("DBApplicationController");
    if (appCtrlCls && [appCtrlCls respondsToSelector:@selector(sharedInstance)]) {
        id ctrl = ((id (*)(id, SEL))objc_msgSend)(appCtrlCls, @selector(sharedInstance));
        if (ctrl && [ctrl respondsToSelector:appByBidSel]) {
            id app = ((id (*)(id, SEL, id))objc_msgSend)(ctrl, appByBidSel, bundleID);
            if (app) { if (sourceOut) *sourceOut = @"DBApplicationController.sharedInstance"; return app; }
        }
        if (ctrl && [ctrl respondsToSelector:infoByBidSel]) {
            id info = ((id (*)(id, SEL, id))objc_msgSend)(ctrl, infoByBidSel, bundleID);
            if (info) { if (sourceOut) *sourceOut = @"DBApplicationController.infoForBid"; return info; }
        }
    }
    SEL dashCtrlSel = NSSelectorFromString(@"applicationController");
    if (dash && [dash respondsToSelector:dashCtrlSel]) {
        id ctrl = ((id (*)(id, SEL))objc_msgSend)(dash, dashCtrlSel);
        if (ctrl && [ctrl respondsToSelector:appByBidSel]) {
            id app = ((id (*)(id, SEL, id))objc_msgSend)(ctrl, appByBidSel, bundleID);
            if (app) { if (sourceOut) *sourceOut = @"dash.applicationController"; return app; }
        }
    }
    if (dash && [dash respondsToSelector:@selector(identifierToAppInfoMap)]) {
        NSDictionary *appMap = ((id (*)(id, SEL))objc_msgSend)(dash, @selector(identifierToAppInfoMap));
        id appInfo = [appMap isKindOfClass:[NSDictionary class]] ? appMap[bundleID] : nil;
        if (appInfo) {
            Class dbAppCls = objc_getClass("DBApplication");
            SEL initAppInfoSel = NSSelectorFromString(@"initWithApplicationInfo:");
            if (dbAppCls && [dbAppCls instancesRespondToSelector:initAppInfoSel]) {
                id wrapped = ((id (*)(id, SEL, id))objc_msgSend)([dbAppCls alloc], initAppInfoSel, appInfo);
                if (wrapped) { if (sourceOut) *sourceOut = @"DBApplication(appMap)"; return wrapped; }
            }
            if (sourceOut) *sourceOut = @"identifierToAppInfoMap";
            return appInfo;
        }
    }
    Class proxyCls = objc_getClass("LSApplicationProxy");
    Class infoCls = objc_getClass("DBApplicationInfo");
    SEL initProxySel = NSSelectorFromString(@"initWithApplicationProxy:");
    if (proxyCls && infoCls && [proxyCls respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
        id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyCls, @selector(applicationProxyForIdentifier:), bundleID);
        if (proxy && [infoCls instancesRespondToSelector:initProxySel]) {
            id info = ((id (*)(id, SEL, id))objc_msgSend)([infoCls alloc], initProxySel, proxy);
            if (info) { if (sourceOut) *sourceOut = @"LSApplicationProxy->DBApplicationInfo"; return info; }
        }
    }
    return nil;
}

static BOOL LuxCarActivateOnDBWorkspace(id dash, NSString *bundleID, NSURL *url) {
    if (!dash || bundleID.length == 0) return NO;
    NSString *src = @"none";
    id target = LuxCarResolveDBApplication(dash, bundleID, &src);
    LuxCarHUDLog(@"CarPlayLaunch", @"Resolved %@ -> class=%@ from=%@", bundleID, target ? NSStringFromClass([target class]) : @"nil", src);

    id workspace = [dash respondsToSelector:@selector(workspace)]
        ? ((id (*)(id, SEL))objc_msgSend)(dash, @selector(workspace)) : nil;
    Class reqCls = objc_getClass("DBMutableWorkspaceStateChangeRequest");
    if (target && workspace && reqCls) {
        id req = [[reqCls alloc] init];
        SEL actUrlSel = NSSelectorFromString(@"activateApplication:withURL:");
        SEL actSel = NSSelectorFromString(@"activateApplication:");
        SEL reqSel = NSSelectorFromString(@"requestStateChange:");
        if (url && [req respondsToSelector:actUrlSel] && [workspace respondsToSelector:reqSel]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(req, actUrlSel, target, url);
            ((void (*)(id, SEL, id))objc_msgSend)(workspace, reqSel, req);
            LuxCarHUDLog(@"CarPlayLaunch", @"DBWorkspace activateApplication:withURL: %@ OK", bundleID);
            return YES;
        } else if ([req respondsToSelector:actSel] && [workspace respondsToSelector:reqSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(req, actSel, target);
            ((void (*)(id, SEL, id))objc_msgSend)(workspace, reqSel, req);
            LuxCarHUDLog(@"CarPlayLaunch", @"DBWorkspace activateApplication: %@ OK", bundleID);
            return YES;
        }
    }
    return NO;
}

- (void)openPendingActionAppOnCarPlay {
    NSDictionary *act = [NSDictionary dictionaryWithContentsOfFile:kDaemonVoiceActionPath];
    if (![act isKindOfClass:[NSDictionary class]]) return;
    NSString *bundleID = [act[@"bundleID"] isKindOfClass:[NSString class]] ? act[@"bundleID"] : @"";
    NSString *urlStr = [act[@"url"] isKindOfClass:[NSString class]] ? act[@"url"] : @"";
    BOOL wantsFullscreen = [act[@"fullscreen"] boolValue];
    if (bundleID.length == 0 || !wantsFullscreen) return;

    id dash = self.activeDashboard;
    if (!dash) {
        LuxCarHUDLog(@"CarPlayLaunch", @"No active DBDashboard reference for %@", bundleID);
        return;
    }

    @try {
        self.activeFullscreenBundleBeforeMic = bundleID;
        if ([bundleID isEqualToString:@"com.google.ios.youtube"] && LuxCarTapCarPlayIconForBundleID(self.attachedScene, bundleID)) {
            return;
        }
        NSURL *url = urlStr.length > 0 ? [NSURL URLWithString:urlStr] : nil;
        LuxCarActivateOnDBWorkspace(dash, bundleID, url);
    } @catch (NSException *ex) {
        LuxCarHUDLog(@"CarPlayLaunch", @"Exception opening fullscreen %@: %@", bundleID, ex.reason);
    }
}

- (void)deliverMapURLOnCarPlayAndKeepDashboard {
    NSDictionary *act = [NSDictionary dictionaryWithContentsOfFile:kDaemonVoiceActionPath];
    if (![act isKindOfClass:[NSDictionary class]]) return;
    NSString *urlStr = [act[@"url"] isKindOfClass:[NSString class]] ? act[@"url"] : @"";
    NSString *bundleID = [act[@"bundleID"] isKindOfClass:[NSString class]] ? act[@"bundleID"] : @"";
    BOOL wantsFullscreen = [act[@"fullscreen"] boolValue];
    NSURL *url = urlStr.length > 0 ? [NSURL URLWithString:urlStr] : nil;
    id dash = self.activeDashboard;
    if (!dash) return;
    @try {
        if ([bundleID isEqualToString:@"com.google.ios.youtube"]) {
            // Wake YouTube on CarPlay via live CarBridge IconView first (100% identical to tapping Dock icon!)
            if (!LuxCarTapCarPlayIconForBundleID(self.attachedScene, bundleID)) {
                LuxCarActivateOnDBWorkspace(dash, bundleID, url);
            }
            if (!wantsFullscreen) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self returnCarPlayToDashboard];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        NSDictionary *mc = @{ @"command": @0, @"timestamp": @([[NSDate date] timeIntervalSince1970]) };
                        [mc writeToFile:kDaemonMediaCommandPath atomically:YES];
                        LuxCarPostDarwin(kDarwinMediaCommand);
                    });
                });
            }
            return;
        }
        if (!url) return;
        SEL openURLSel = NSSelectorFromString(@"session:openURL:");
        if ([dash respondsToSelector:openURLSel]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(dash, openURLSel, nil, url);
            LuxCarHUDLog(@"CarPlayLaunch", @"Delivered locked-screen URL (%@) via DBDashboard -> auto-returning to Dashboard in 0.95s", bundleID);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.95 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self returnCarPlayToDashboard];
            });
        }
    } @catch (NSException *ex) {
        LuxCarHUDLog(@"CarPlayLaunch", @"Exception delivering URL: %@", ex.reason);
    }
}

- (void)returnCarPlayToDashboard {
    self.activeFullscreenBundleBeforeMic = nil;
    id dash = self.activeDashboard;
    if (!dash) return;
    @try {
        id workspace = [dash respondsToSelector:@selector(workspace)]
            ? ((id (*)(id, SEL))objc_msgSend)(dash, @selector(workspace)) : nil;
        Class reqCls = objc_getClass("DBMutableWorkspaceStateChangeRequest");
        if (workspace && reqCls) {
            id req = [[reqCls alloc] init];
            SEL homeSel = NSSelectorFromString(@"activateHomeScreen");
            SEL reqSel = NSSelectorFromString(@"requestStateChange:");
            if ([req respondsToSelector:homeSel] && [workspace respondsToSelector:reqSel]) {
                ((void (*)(id, SEL))objc_msgSend)(req, homeSel);
                ((void (*)(id, SEL, id))objc_msgSend)(workspace, reqSel, req);
                LuxCarHUDLog(@"CarPlayLaunch", @"Returned CarPlay to Dashboard (activateHomeScreen) OK");
            }
        }
    } @catch (NSException *ex) {
        LuxCarHUDLog(@"CarPlayLaunch", @"Exception returning to Dashboard: %@", ex.reason);
    }
}

- (void)handleMiniMicTapped {
    LuxCarHUDLog(@"MiniMicTap", @"User tapped on-screen Mic button");
    [self triggerVoiceViaLuxCarApp];
}

- (void)switchTopMapToAppIndex:(NSInteger)appIndex {
    if (self.isSwapping) return;
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    NSInteger nextApp = (appIndex == 1) ? 1 : 0;
    if (prefs.primaryTopApp == nextApp) {
        LuxCarHUDLog(@"Swap", @"Already on requested top app (%ld) -> skipping teardown", (long)nextApp);
        return;
    }
    [prefs savePrimaryTopApp:nextApp]; // notify:NO -> zero 39ms race condition!

    NSString *topID = [self desiredTopBundleID];
    NSString *leftID = [self desiredBottomLeftBundleID];
    LuxCarHUDLog(@"Swap", @"Safe 2-step swap -> TOP=%@ | BOTTOM_LEFT=%@", topID, leftID);

    self.isSwapping = YES;
    if (self.topMapsVC && [self.topMapsVC respondsToSelector:@selector(setTargetBundleIdentifier:)]) {
        self.topMapsVC.targetBundleIdentifier = nil;
    }
    if (self.bottomLeftMapsVC && [self.bottomLeftMapsVC respondsToSelector:@selector(setTargetBundleIdentifier:)]) {
        self.bottomLeftMapsVC.targetBundleIdentifier = nil;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.isSwapping = NO;
        if (strongSelf.todayVC && [strongSelf.todayVC respondsToSelector:@selector(_updateNavigationWidgetsForIdentifier:)]) {
            [strongSelf.todayVC _updateNavigationWidgetsForIdentifier:topID];
        } else {
            if (strongSelf.topMapsVC) strongSelf.topMapsVC.targetBundleIdentifier = topID;
            if (strongSelf.bottomLeftMapsVC) strongSelf.bottomLeftMapsVC.targetBundleIdentifier = leftID;
        }
        if (strongSelf.todayVC) {
            [strongSelf applyDualSceneTargetsToTodayVC:strongSelf.todayVC animated:YES];
        }
    });
}

- (void)startGPS {
    CLAuthorizationStatus status = self.locationManager.authorizationStatus;
    if (status == kCLAuthorizationStatusNotDetermined) {
        [self.locationManager requestWhenInUseAuthorization];
    }
    [self.locationManager startUpdatingLocation];
}

- (void)handlePrefsChanged {
    if (self.todayVC && !self.isSwapping) {
        [self applyDualSceneTargetsToTodayVC:self.todayVC animated:YES];
    }
}

- (void)handleVietMapAlertUpdated {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (!prefs.enableVietMapAlertBridge) {
        self.miniAlertToast.hidden = YES;
        return;
    }
    [prefs reloadLatestAlert];
    NSTimeInterval age = [[NSDate date] timeIntervalSince1970] - prefs.latestAlertTimestamp;
    BOOL isFresh = (age >= -5.0 && age < 25.0 && prefs.latestAlertTitle.length > 0);
    if (isFresh) {
        if (prefs.latestAlertSpeedLimit >= 20 && prefs.latestAlertSpeedLimit <= 140) {
            [prefs saveSpeedLimit:prefs.latestAlertSpeedLimit];
        }
        NSString *dist = prefs.latestAlertDistance.length > 0 ? [NSString stringWithFormat:@" (%@)", prefs.latestAlertDistance] : @"";
        self.miniAlertToast.text = [NSString stringWithFormat:@"%@%@", prefs.latestAlertTitle, dist];
        self.miniAlertToast.hidden = NO;
    } else {
        self.miniAlertToast.hidden = YES;
    }
}

- (void)handleSteeringVoiceTrigger {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (!prefs.enabled || !prefs.enableSteeringWheelAI) return;
    [self triggerVoiceViaLuxCarApp];
}

#pragma mark - CLLocationManagerDelegate

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *latest = locations.lastObject;
    if (!latest) return;
    [self.speedFilter ingestMetersPerSecond:latest.speed horizontalAccuracy:latest.horizontalAccuracy];
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    BOOL overspeed = [self.speedFilter isOverspeedForLimit:prefs.defaultSpeedLimit];
    if (overspeed && !self.wasOverspeed && prefs.enableOverspeedBeep && !self.isVoiceSessionActive) {
        [[LuxCarChimePlayer sharedPlayer] playOverspeedAlert];
    }
    self.wasOverspeed = overspeed;
}

@end

// ============================================================================
// Group 1: Native DashBoard.framework Hooks (com.apple.CarPlayApp ONLY)
// ============================================================================

%group CarPlayHooks

%hook UIWindowScene

- (void)_makeKeyAndVisible {
    %orig;
    [[LuxCarHUDCoordinator sharedCoordinator] attachToCarPlaySceneIfNeeded:self];
}

%end

%end

%group DashBoardNativeHooks

%hook DBTodayViewSynchronizedAnimationManager

- (void)registerAnimation:(id)identifier client:(id)client animation:(id)animationBlock {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode && identifier && client) {
        NSString *uniqueKey = [NSString stringWithFormat:@"%@_%p", identifier, client];
        %orig(uniqueKey, client, animationBlock);
        return;
    }
    %orig;
}

- (void)runAnimationIfPossible:(id)identifier client:(id)client {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode && identifier && client) {
        NSString *uniqueKey = [NSString stringWithFormat:@"%@_%p", identifier, client];
        %orig(uniqueKey, client);
        return;
    }
    %orig;
}

%end

%hook DBDashboard

- (void)handleConnect {
    %orig;
    [LuxCarHUDCoordinator sharedCoordinator].activeDashboard = self;
}

- (void)workspace:(id)workspace stateDidChangeFromState:(id)fromState toState:(id)toState {
    %orig;
    [LuxCarHUDCoordinator sharedCoordinator].activeDashboard = self;
}

%end

%hook DBTodayViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [[LuxCarHUDCoordinator sharedCoordinator] applyDualSceneTargetsToTodayVC:self animated:NO];
}

- (void)_updateNavigationWidgetsForIdentifier:(NSString *)identifier {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode && ![LuxCarHUDCoordinator sharedCoordinator].isSwapping) {
        NSString *topID = [[LuxCarHUDCoordinator sharedCoordinator] desiredTopBundleID];
        %orig(topID);
        [[LuxCarHUDCoordinator sharedCoordinator] applyDualSceneTargetsToTodayVC:self animated:NO];
        return;
    }
    %orig;
}

- (void)reloadConstraints {
    %orig;
    [[LuxCarHUDCoordinator sharedCoordinator] applyDualSceneTargetsToTodayVC:self animated:NO];
}

%end

%hook DBMapsNavigationWidgetViewController

- (void)setTargetBundleIdentifier:(NSString *)bundleIdentifier {
    LuxCarHUDCoordinator *coord = [LuxCarHUDCoordinator sharedCoordinator];
    coord.topMapsVC = self;
    if (coord.isSwapping && bundleIdentifier == nil) {
        %orig(nil);
        return;
    }
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode) {
        %orig([coord desiredTopBundleID]);
        return;
    }
    %orig;
}

%end

%hook DBMapsWidgetViewController

- (unsigned long long)widgetStyle {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode) {
        return 3;
    }
    return %orig;
}

- (NSString *)sceneID {
    NSString *orig = %orig;
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode && orig.length > 0) {
        if ([orig containsString:@":widget"]) {
            return [orig stringByReplacingOccurrencesOfString:@":widget" withString:@":dashboard"];
        }
    }
    return orig;
}

- (void)setTargetBundleIdentifier:(NSString *)bundleIdentifier {
    LuxCarHUDCoordinator *coord = [LuxCarHUDCoordinator sharedCoordinator];
    coord.bottomLeftMapsVC = self;
    if (coord.isSwapping && bundleIdentifier == nil) {
        %orig(nil);
        return;
    }
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.nativeCarPlayMode) {
        %orig([coord desiredBottomLeftBundleID]);
        return;
    }
    %orig;
}

- (void)_handleTapGesture:(UITapGestureRecognizer *)gr {
    if (gr && [[LuxCarHUDCoordinator sharedCoordinator] isPointInsideMiniControls:[gr locationInView:self.view] inView:self.view]) {
        return;
    }
    %orig;
}

- (void)viewDidLoad {
    %orig;
    [[LuxCarHUDCoordinator sharedCoordinator] attachMiniControlsToBottomLeftVC:self];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [[LuxCarHUDCoordinator sharedCoordinator] layoutMiniControlsInView:self.view];
}

%end

%end

%group DashBoardSiriInterceptHooks

%hook DBSiriViewController

- (void)siriPresentation:(id)presentation requestsPresentationWithOptions:(id)options withHandler:(void (^)(BOOL, NSError *))handler {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.enableSteeringWheelAI) {
        LuxCarHUDCoordinator *coord = [LuxCarHUDCoordinator sharedCoordinator];
        NSString *liveBid = LuxCarGetCurrentActiveCarPlayBundleID(coord.activeDashboard);
        NSString *restoreBid = nil;
        NSString *liveLower = [liveBid lowercaseString];
        if (liveBid.length > 0 && ![liveLower containsString:@"homescreen"] && ![liveLower containsString:@"dashboard"] && ![liveBid isEqualToString:@"com.apple.CarPlayApp"]) {
            restoreBid = liveBid;
        } else if (coord.activeFullscreenBundleBeforeMic.length > 0) {
            restoreBid = coord.activeFullscreenBundleBeforeMic;
        }
        BOOL isCancellingExisting = (coord.voiceOverlayWindow && !coord.voiceOverlayWindow.hidden);
        LuxCarHUDLog(@"DBSiriIntercept", @"Blocked siriPresentation -> ViVi AI (liveBid=%@ restoreBid=%@ cancel=%d)", liveBid ?: @"nil", restoreBid ?: @"nil", isCancellingExisting);
        if (handler) handler(NO, nil);
        // 0.06s minimal handoff so steering wheel mic triggers almost instantaneously
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [coord triggerVoiceViaLuxCarApp];
            // Only restore fullscreen when STARTING a voice session (not on Toggle CANCEL!)
            if (!isCancellingExisting && restoreBid.length > 0) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    NSString *afterBid = LuxCarGetCurrentActiveCarPlayBundleID(coord.activeDashboard);
                    if (![afterBid isEqualToString:restoreBid]) {
                        LuxCarHUDLog(@"FullscreenGuard", @"Restoring %@ after Siri press (was dropped to %@)", restoreBid, afterBid ?: @"Dashboard");
                        if ([restoreBid isEqualToString:@"com.google.ios.youtube"]) {
                            LuxCarTapCarPlayIconForBundleID(coord.attachedScene, restoreBid);
                        } else {
                            LuxCarActivateOnDBWorkspace(coord.activeDashboard, restoreBid, nil);
                        }
                        if (coord.voiceOverlayWindow) {
                            coord.voiceOverlayWindow.windowLevel = 100000.0;
                        }
                    }
                });
            }
        });
        return;
    }
    %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.enabled && prefs.enableSteeringWheelAI) {
        LuxCarHUDLog(@"DBSiriIntercept", @"Blocked DBSiriViewController viewDidAppear -> ViVi AI");
        if ([self respondsToSelector:@selector(_requestDismissalWithReason:)]) {
            [self _requestDismissalWithReason:0];
        }
        [[LuxCarHUDCoordinator sharedCoordinator] triggerVoiceViaLuxCarApp];
    }
}

%end

%end

// ============================================================================
// Group 2: SpringBoard VietMap Bridge + Steering Wheel Mic (SpringBoard ONLY)
// ============================================================================

static void LuxCarInspectBulletinText(NSString *sectionID, NSString *text) {
    if (sectionID.length == 0 || text.length == 0) return;
    if (![[sectionID lowercaseString] containsString:@"vietmap"]) return;

    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (!prefs.enabled || !prefs.enableVietMapAlertBridge) return;

    NSString *lower = [text lowercaseString];
    if ([lower containsString:@"tự động tắt"] || [lower containsString:@"tu dong tat"] || [lower containsString:@"hết hạn"]) {
        return;
    }

    NSString *alertTitle = text;
    if ([lower containsString:@"phạt nguội"] || [lower containsString:@"phat nguoi"]) {
        alertTitle = @"📷 Camera phạt nguội";
    } else if ([lower containsString:@"tốc độ"] || [lower containsString:@"camera"]) {
        alertTitle = @"🚨 Camera tốc độ";
    } else if ([lower containsString:@"khu dân cư"] || [lower containsString:@"khu dan cu"]) {
        alertTitle = ([lower containsString:@"ra khỏi"] || [lower containsString:@"hết"])
            ? @"🛣 Ra khu dân cư"
            : @"🏘 Vào khu dân cư";
    } else if ([lower containsString:@"thu phí"] || [lower containsString:@"thu phi"]) {
        alertTitle = @"🚧 Trạm thu phí";
    } else if (alertTitle.length > 26) {
        alertTitle = [[alertTitle substringToIndex:25] stringByAppendingString:@"…"];
    }

    NSString *distance = @"";
    NSRegularExpression *distRegex = [NSRegularExpression regularExpressionWithPattern:@"(\\d{2,4})\\s*(m|km)\\b" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *distMatch = [distRegex firstMatchInString:lower options:0 range:NSMakeRange(0, lower.length)];
    if (distMatch) {
        distance = [lower substringWithRange:distMatch.range];
    }

    NSInteger speedLimit = 0;
    NSRegularExpression *limRegex = [NSRegularExpression regularExpressionWithPattern:@"(?:giới hạn|tối đa|tốc độ)\\D{0,10}(\\d{2,3})" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *limMatch = [limRegex firstMatchInString:lower options:0 range:NSMakeRange(0, lower.length)];
    if (limMatch && limMatch.numberOfRanges > 1) {
        NSInteger parsed = [[lower substringWithRange:[limMatch rangeAtIndex:1]] integerValue];
        if (parsed >= 20 && parsed <= 140) {
            speedLimit = parsed;
        }
    }

    LuxCarHUDLog(@"VietMapBridge", @"sec=%@ alert='%@' dist='%@' limit=%ld", sectionID, alertTitle, distance, (long)speedLimit);
    [prefs publishVietMapAlertTitle:alertTitle distance:distance speedLimit:speedLimit];
}

%group SpringBoardHooks

%hook BBServer

- (void)publishBulletin:(BBBulletin *)bulletin destinations:(NSUInteger)destinations {
    %orig;
    @try {
        if (bulletin) {
            NSString *sec = [bulletin sectionID] ?: @"";
            if ([[sec lowercaseString] containsString:@"vietmap"]) {
                NSMutableArray<NSString *> *parts = [NSMutableArray array];
                if ([bulletin title].length > 0) [parts addObject:[bulletin title]];
                if ([bulletin subtitle].length > 0) [parts addObject:[bulletin subtitle]];
                if ([bulletin message].length > 0) [parts addObject:[bulletin message]];
                NSString *combined = [parts componentsJoinedByString:@" - "];
                LuxCarInspectBulletinText(sec, combined);
            }
        }
    } @catch (NSException *exception) {
    }
}

%end

%end

static NSTimeInterval gLastVoiceAckTime = 0;
static NSTimeInterval gLastDaemonAckTime = 0;

static void LuxCarVoiceAckCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    gLastVoiceAckTime = [[NSDate date] timeIntervalSince1970];
}

static void LuxCarDaemonAckCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    gLastDaemonAckTime = [[NSDate date] timeIntervalSince1970];
}

// ============================================================================
// SpringBoard iPhone-Screen ViVi Overlay (for Replace Siri Outside Car)
// ============================================================================

@interface LuxCarPhoneViViManager : NSObject
@property (nonatomic, strong, nullable) LuxCarViViPassthroughWindow *phoneWindow;
@property (nonatomic, strong, nullable) LuxCarSiriVoiceOverlayView *phoneOverlay;
@property (nonatomic, strong, nullable) NSTimer *safetyTimer;
+ (instancetype)shared;
- (void)showAndTriggerPhoneAI;
- (void)refreshState;
- (void)dismiss;
@end

@implementation LuxCarPhoneViViManager

+ (instancetype)shared {
    static LuxCarPhoneViViManager *s = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ s = [[LuxCarPhoneViViManager alloc] init]; });
    return s;
}

- (void)ensureWindow {
    if (self.phoneWindow) return;
    UIWindowScene *mainScene = nil;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)sc;
            if (ws.screen == [UIScreen mainScreen]) {
                mainScene = ws;
                break;
            }
        }
    }
    LuxCarViViPassthroughWindow *win = mainScene
        ? [[LuxCarViViPassthroughWindow alloc] initWithWindowScene:mainScene]
        : [[LuxCarViViPassthroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    win.frame = [UIScreen mainScreen].bounds;
    win.windowLevel = UIWindowLevelStatusBar + 900.0;
    win.backgroundColor = [UIColor clearColor];
    win.hidden = YES;

    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = root;

    LuxCarSiriVoiceOverlayView *ov = [[LuxCarSiriVoiceOverlayView alloc] initWithFrame:root.view.bounds];
    ov.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    __weak typeof(self) weakSelf = self;
    ov.onDismissTapped = ^{
        LuxCarPostDarwin(kDarwinStopVoiceDaemon);
        [weakSelf dismiss];
    };
    [root.view addSubview:ov];
    self.phoneOverlay = ov;
    self.phoneWindow = win;
}

- (void)showAndTriggerPhoneAI {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureWindow];
        LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
        [prefs reloadPreferences];
        NSString *name = prefs.assistantName ?: @"Vivi";
        self.phoneWindow.hidden = NO;
        [self.phoneOverlay showListeningWithStatus:[NSString stringWithFormat:@"%@ AI · Đang lắng nghe", name]
                                        transcript:@"Nói lệnh chỉ đường, mở nhạc, dịch tiếng Trung hoặc hỏi AI..."];
        [self.safetyTimer invalidate];
        __weak typeof(self) weakSelf = self;
        self.safetyTimer = [NSTimer scheduledTimerWithTimeInterval:25.0 repeats:NO block:^(NSTimer *t) {
            [weakSelf dismiss];
        }];
        LuxCarPostDarwin(kDarwinStartVoiceDaemon);
        LuxCarPostDarwin(kDarwinLaunchVoiceDaemon);
    });
}

- (void)refreshState {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.phoneWindow || self.phoneWindow.hidden) return;
        NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:kRelayedVoiceStatePath];
        if (![state isKindOfClass:[NSDictionary class]]) return;
        NSString *status = [state[@"status"] isKindOfClass:[NSString class]] ? state[@"status"] : @"";
        NSString *detail = [state[@"detail"] isKindOfClass:[NSString class]] ? state[@"detail"] : @"";
        NSString *mode = [state[@"mode"] isKindOfClass:[NSString class]] ? state[@"mode"] : @"listening";
        if ([mode isEqualToString:@"reply"]) {
            [self.phoneOverlay showReplyWithStatus:status text:(detail.length > 0 ? detail : status)];
        } else {
            [self.phoneOverlay showListeningWithStatus:status transcript:detail];
        }
    });
}

- (void)dismiss {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.safetyTimer invalidate];
        self.safetyTimer = nil;
        [self.phoneOverlay dismiss];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self.phoneWindow.hidden = YES;
        });
    });
}

@end

static void LuxCarPhoneStateCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    [[LuxCarPhoneViViManager shared] refreshState];
}

static void LuxCarPhoneSessionEndedCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    [[LuxCarPhoneViViManager shared] dismiss];
}

static void LuxCarOpenLuxCarAppAsync(NSString *reason) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class fbsClass = objc_getClass("FBSSystemService");
            if (fbsClass && [fbsClass respondsToSelector:@selector(sharedService)]) {
                id svc = ((id (*)(id, SEL))objc_msgSend)(fbsClass, @selector(sharedService));
                SEL openSel = NSSelectorFromString(@"openApplication:options:withResult:");
                if (svc && [svc respondsToSelector:openSel]) {
                    NSDictionary *opts = @{ @"__UnlockDevice": @YES };
                    void (^resBlock)(NSError *) = ^(NSError *err) {
                        LuxCarHUDLog(@"SpringBoard", @"FBSSystemService open(com.luxcar.app) [%@] err=%@", reason, err.localizedDescription ?: @"OK");
                    };
                    ((void (*)(id, SEL, id, id, id))objc_msgSend)(svc, openSel, @"com.luxcar.app", opts, resBlock);
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        LuxCarPostDarwin(kDarwinStartVoiceInApp);
                    });
                    return;
                }
            }
            Class wsClass = objc_getClass("LSApplicationWorkspace");
            if (wsClass) {
                id ws = [wsClass defaultWorkspace];
                if ([ws respondsToSelector:@selector(openApplicationWithBundleID:)]) {
                    BOOL ok = [ws openApplicationWithBundleID:@"com.luxcar.app"];
                    LuxCarHUDLog(@"SpringBoard", @"openApplicationWithBundleID(com.luxcar.app) [%@] -> %d", reason, ok);
                }
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                LuxCarPostDarwin(kDarwinStartVoiceInApp);
            });
        } @catch (NSException *ex) {
            LuxCarHUDLog(@"SpringBoard", @"Voice launch exception: %@", ex.reason);
        }
    });
}

static pid_t gLuxcardPid = 0;

static NSString *LuxCarResolveDaemonPath(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *candidates = @[
        ROOT_PATH_NS(@"/usr/libexec/luxcard"),
        @"/var/jb/usr/libexec/luxcard",
        @"/usr/libexec/luxcard"
    ];
    for (NSString *p in candidates) {
        if (p.length > 0 && [fm isExecutableFileAtPath:p]) {
            return p;
        }
    }
    return ROOT_PATH_NS(@"/usr/libexec/luxcard");
}

static BOOL LuxCarSpawnDaemonIfNeeded(NSString *reason) {
    if (gLuxcardPid > 0 && kill(gLuxcardPid, 0) == 0) {
        return YES;
    }
    // Kill any lingering luxcard from before Respring so strictly ONE instance ever runs!
    NSString *pidStr = [NSString stringWithContentsOfFile:@"/var/mobile/Media/LuxCar/luxcard.pid" encoding:NSUTF8StringEncoding error:nil];
    if (pidStr.length > 0) {
        pid_t oldPid = (pid_t)[pidStr intValue];
        if (oldPid > 1 && kill(oldPid, 0) == 0) {
            LuxCarHUDLog(@"SpringBoard", @"Killing old pre-Respring luxcard pid=%d before spawning new [%@]", oldPid, reason);
            kill(oldPid, SIGTERM);
            usleep(100000);
        }
    }
    NSString *path = LuxCarResolveDaemonPath();
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
        LuxCarHUDLog(@"SpringBoard", @"luxcard binary NOT found/executable at %@ [%@]", path, reason);
        return NO;
    }
    pid_t pid = 0;
    const char *cpath = path.UTF8String;
    char *const argv[] = { (char *)cpath, NULL };
    int rc = posix_spawn(&pid, cpath, NULL, NULL, argv, environ);
    if (rc == 0 && pid > 0) {
        gLuxcardPid = pid;
        LuxCarHUDLog(@"SpringBoard", @"Spawned luxcard OK pid=%d path=%@ [%@]", pid, path, reason);
        return YES;
    }
    LuxCarHUDLog(@"SpringBoard", @"posix_spawn luxcard FAILED rc=%d path=%@ [%@]", rc, path, reason);
    return NO;
}

static void LuxCarLaunchVoiceInAppFromSpringBoard(void) {
    NSTimeInterval requestTime = [[NSDate date] timeIntervalSince1970];
    // Give system LaunchDaemon luxcard 0.45s to ACK directly (zero external app needed!)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gLastDaemonAckTime >= requestTime - 0.5) {
            LuxCarHUDLog(@"SpringBoard", @"System daemon luxcard ACKed voice trigger (0ms, no external app needed)");
            return;
        }
        LuxCarHUDLog(@"SpringBoard", @"luxcard did not ACK -> spawning luxcard now");
        gLuxcardPid = 0;
        if (LuxCarSpawnDaemonIfNeeded(@"on_demand")) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                LuxCarPostDarwin(kDarwinStartVoiceDaemon);
            });
            return;
        }
        if (gLastVoiceAckTime >= requestTime - 0.5) {
            LuxCarHUDLog(@"SpringBoard", @"Fallback LuxCarApp ACKed voice trigger in background");
            return;
        }
        LuxCarPostDarwin(kDarwinStartVoiceInApp);
        LuxCarOpenLuxCarAppAsync(@"daemon_fallback");
    });
}

static void LuxCarLaunchVoiceDaemonCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    LuxCarLaunchVoiceInAppFromSpringBoard();
}

static void LuxCarNeedForegroundMicCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    LuxCarOpenLuxCarAppAsync(@"need_fg_mic");
}

static void LuxCarSpringBoardRelayVoiceStateCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:LuxCarVoiceStatePath()];
        if ([state isKindOfClass:[NSDictionary class]]) {
            [state writeToFile:kRelayedVoiceStatePath atomically:YES];
            LuxCarHUDLog(@"VoiceState", @"mode=%@ status='%@' detail='%@'",
                         state[@"mode"] ?: @"", state[@"status"] ?: @"", state[@"detail"] ?: @"");
            LuxCarPostDarwin(kDarwinVoiceStateRelayed);
        }
    });
}

static void LuxCarSpringBoardExecuteVoiceActionCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *act = [NSDictionary dictionaryWithContentsOfFile:kDaemonVoiceActionPath];
        if (![act isKindOfClass:[NSDictionary class]]) {
            act = [NSDictionary dictionaryWithContentsOfFile:LuxCarVoiceActionPath()];
        }
        if (![act isKindOfClass:[NSDictionary class]]) return;
        NSString *urlStr = [act[@"url"] isKindOfClass:[NSString class]] ? act[@"url"] : @"";
        NSString *bundleID = [act[@"bundleID"] isKindOfClass:[NSString class]] ? act[@"bundleID"] : @"";
        LuxCarHUDLog(@"VoiceAction", @"Executing url='%@' bundle='%@'", urlStr, bundleID);
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                NSURL *url = urlStr.length > 0 ? [NSURL URLWithString:urlStr] : nil;
                if (url && [UIApplication sharedApplication]) {
                    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL ok) {
                        LuxCarHUDLog(@"VoiceAction", @"SpringBoard openURL -> %d", ok);
                        if (!ok && bundleID.length > 0) {
                            if ([bundleID isEqualToString:@"com.google.ios.youtube"]) {
                                // Silent Dashboard-only music switch: NEVER jump fullscreen via DBAppDockButton!
                                // Deliver youtube://watch?v=<id> directly to YouTube process + send kMRPlay after 0.85s.
                                Class fbsClass = objc_getClass("FBSSystemService");
                                if (fbsClass && [fbsClass respondsToSelector:@selector(sharedService)]) {
                                    id svc = ((id (*)(id, SEL))objc_msgSend)(fbsClass, @selector(sharedService));
                                    SEL openSel = NSSelectorFromString(@"openApplication:options:withResult:");
                                    if (svc && [svc respondsToSelector:openSel]) {
                                        NSDictionary *opts = @{ @"__ActivateSuspended": @YES, @"__PayloadURL": url };
                                        void (^rb)(NSError *) = ^(NSError *e) {
                                            LuxCarHUDLog(@"VoiceAction", @"FBSSystemService Silent Dashboard PayloadURL(youtube) err=%@", e.localizedDescription ?: @"OK");
                                        };
                                        ((void (*)(id, SEL, id, id, id))objc_msgSend)(svc, openSel, bundleID, opts, rb);
                                    }
                                }
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                    NSDictionary *mc = @{ @"command": @0, @"timestamp": @([[NSDate date] timeIntervalSince1970]) };
                                    [mc writeToFile:kDaemonMediaCommandPath atomically:YES];
                                    LuxCarPostDarwin(kDarwinMediaCommand);
                                });
                                return;
                            }
                            // Device is locked: deliver URL in background (__ActivateSuspended) without requiring unlock!
                            Class fbsClass = objc_getClass("FBSSystemService");
                            if (fbsClass && [fbsClass respondsToSelector:@selector(sharedService)]) {
                                id svc = ((id (*)(id, SEL))objc_msgSend)(fbsClass, @selector(sharedService));
                                SEL openSel = NSSelectorFromString(@"openApplication:options:withResult:");
                                if (svc && [svc respondsToSelector:openSel]) {
                                    NSDictionary *opts = @{ @"__ActivateSuspended": @YES, @"__PayloadURL": url };
                                    void (^rb)(NSError *) = ^(NSError *e) {
                                        LuxCarHUDLog(@"VoiceAction", @"FBSSystemService Suspended PayloadURL(%@) err=%@", bundleID, e.localizedDescription ?: @"OK");
                                    };
                                    ((void (*)(id, SEL, id, id, id))objc_msgSend)(svc, openSel, bundleID, opts, rb);
                                }
                            }
                            if ([bundleID isEqualToString:kBundleGoogleMaps]) {
                                LuxCarPostDarwin(kDarwinDeliverMapOnCarPlay);
                            }
                        }
                    }];
                }
            } @catch (NSException *ex) {
                LuxCarHUDLog(@"VoiceAction", @"Exception: %@", ex.reason);
            }
        });
    });
}

typedef Boolean (*SBMRMediaRemoteSendCommandFunc)(uint32_t command, CFDictionaryRef options);

static void LuxCarSpringBoardMediaCommandCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kDaemonMediaCommandPath];
        if (![d isKindOfClass:[NSDictionary class]]) return;
        uint32_t cmd = [d[@"command"] unsignedIntValue];
        static SBMRMediaRemoteSendCommandFunc mrFn = NULL;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
            if (h) mrFn = (SBMRMediaRemoteSendCommandFunc)dlsym(h, "MRMediaRemoteSendCommand");
        });
        if (mrFn) {
            Boolean ok = mrFn(cmd, NULL);
            LuxCarHUDLog(@"MediaRemote", @"SpringBoard MRMediaRemoteSendCommand(%u) -> %d", cmd, ok);
        }
    });
}

static BOOL LuxCarInterceptSpringBoardSiri(NSString *sourceTag) {
    BOOL hasCarPlayScreen = ([UIScreen screens].count > 1);
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    [prefs reloadPreferences];
    if (hasCarPlayScreen && prefs.enabled && prefs.enableSteeringWheelAI) {
        LuxCarHUDLog(@"SiriIntercept", @"[%@] Intercepted CarPlay Siri -> AI", sourceTag);
        [prefs postTriggerVoiceAINotification];
        return YES;
    }
    if (!hasCarPlayScreen && prefs.enabled && prefs.replaceSiriEverywhere) {
        LuxCarHUDLog(@"SiriIntercept", @"[%@] Intercepted iPhone Siri (outside car) -> Phone ViVi AI", sourceTag);
        [[LuxCarPhoneViViManager shared] showAndTriggerPhoneAI];
        return YES;
    }
    return NO;
}

%group SpringBoardSteeringHooks

%hook SBAssistantController

- (BOOL)handleSiriButtonDownEventFromSource:(NSInteger)source activationEvent:(NSInteger)event {
    if (LuxCarInterceptSpringBoardSiri(@"SBAssistantButton")) {
        return YES;
    }
    return %orig;
}

- (void)siriPresentation:(id)presentation requestsPresentationWithOptions:(id)options withHandler:(void (^)(BOOL, NSError *))handler {
    if (LuxCarInterceptSpringBoardSiri(@"SBAssistantPresent")) {
        if (handler) handler(NO, nil);
        return;
    }
    %orig;
}

%end

%end

%group SpringBoardHomeButtonHooks

%hook SBHomeHardwareButtonActions

- (void)performLongPressActions {
    if (LuxCarInterceptSpringBoardSiri(@"HomeLongPress")) {
        return;
    }
    %orig;
}

%end

%end

%ctor {
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
        [LuxCarPreferencesManager sharedManager];

        if ([bundleID isEqualToString:@"com.apple.CarPlayApp"]) {
            BOOL hasDBToday = (objc_getClass("DBTodayViewController") != nil);
            BOOL hasDBTopMap = (objc_getClass("DBMapsNavigationWidgetViewController") != nil);
            BOOL hasDBLeftMap = (objc_getClass("DBMapsWidgetViewController") != nil);
            BOOL hasDBSiri = (objc_getClass("DBSiriViewController") != nil);
            LuxCarHUDLog(@"Tweak", @"Loaded Dual-Scene CarPlay v5.4.2 in com.apple.CarPlayApp (DBToday=%d DBTop=%d DBLeft=%d DBSiri=%d)",
                         hasDBToday, hasDBTopMap, hasDBLeftMap, hasDBSiri);
            [LuxCarHUDCoordinator sharedCoordinator];
            %init(CarPlayHooks);
            if (hasDBToday && hasDBTopMap && hasDBLeftMap) {
                %init(DashBoardNativeHooks);
            }
            if (hasDBSiri) {
                %init(DashBoardSiriInterceptHooks);
            }
        } else if ([bundleID isEqualToString:@"com.apple.springboard"]) {
            LuxCarHUDLog(@"Tweak", @"Loaded Dual-Scene CarPlay v5.4.2 in com.apple.springboard (Voice Picker + Fast YouTube Dashboard)");
            CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarDaemonAckCallback, (__bridge CFStringRef)kDarwinDaemonAck, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarVoiceAckCallback, (__bridge CFStringRef)kDarwinVoiceAck, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarLaunchVoiceDaemonCallback, (__bridge CFStringRef)kDarwinLaunchVoiceDaemon, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarNeedForegroundMicCallback, (__bridge CFStringRef)kDarwinNeedForegroundMic, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarSpringBoardRelayVoiceStateCallback, (__bridge CFStringRef)kDarwinVoiceStateUpdated, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarSpringBoardExecuteVoiceActionCallback, (__bridge CFStringRef)kDarwinExecuteVoiceAction, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarSpringBoardMediaCommandCallback, (__bridge CFStringRef)kDarwinMediaCommand, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarPhoneStateCallback, (__bridge CFStringRef)kDarwinVoiceStateRelayed, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, LuxCarPhoneSessionEndedCallback, (__bridge CFStringRef)kDarwinVoiceSessionEnded, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                LuxCarSpawnDaemonIfNeeded(@"boot");
            });
            if (objc_getClass("BBServer") != nil) {
                %init(SpringBoardHooks);
            }
            if (objc_getClass("SBAssistantController") != nil) {
                %init(SpringBoardSteeringHooks);
            }
            if (objc_getClass("SBHomeHardwareButtonActions") != nil) {
                %init(SpringBoardHomeButtonHooks);
            }
        }
    }
}
