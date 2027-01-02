#import "PreferencesManager.h"
#import <rootless.h>

NSString *const kLuxCarHUDPrefsChangedNotification = @"LuxCarHUDPrefsChangedLocalNotification";
NSString *const kLuxCarHUDVietMapAlertNotification = @"LuxCarHUDVietMapAlertLocalNotification";
NSString *const kLuxCarHUDTriggerVoiceAINotification = @"LuxCarHUDTriggerVoiceAILocalNotification";
NSString *const kLuxCarHUDOpenGoogleMapsNotification = @"LuxCarHUDOpenGoogleMapsLocalNotification";
NSString *const kLuxCarHUDOpenVietMapNotification = @"LuxCarHUDOpenVietMapLocalNotification";

static NSString *const kDarwinPrefsChanged = @"com.luxcar.hud/prefsChanged";
static NSString *const kDarwinVietMapAlert = @"com.luxcar.hud/vietmapAlert";
static NSString *const kDarwinTriggerVoiceAI = @"com.luxcar.hud/triggerVoiceAI";
static NSString *const kDarwinOpenGoogleMaps = @"com.luxcar.hud/openGoogleMaps";
static NSString *const kDarwinOpenVietMap = @"com.luxcar.hud/openVietMap";

static void LuxCarPrefsCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [[LuxCarPreferencesManager sharedManager] reloadPreferences];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kLuxCarHUDPrefsChangedNotification object:nil];
    });
}

static void LuxCarAlertCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [[LuxCarPreferencesManager sharedManager] reloadLatestAlert];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kLuxCarHUDVietMapAlertNotification object:nil];
    });
}

static void LuxCarVoiceTriggerCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kLuxCarHUDTriggerVoiceAINotification object:nil];
    });
}

static void LuxCarOpenGMapsCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kLuxCarHUDOpenGoogleMapsNotification object:nil];
    });
}

static void LuxCarOpenVietMapCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kLuxCarHUDOpenVietMapNotification object:nil];
    });
}

@interface LuxCarPreferencesManager ()
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL nativeCarPlayMode;
@property (nonatomic, assign) NSInteger primaryTopApp;
@property (nonatomic, assign) BOOL enableDiagnosticDump;

@property (nonatomic, assign) BOOL showSpeedBubble;
@property (nonatomic, assign) BOOL enableDashboard3Slot;
@property (nonatomic, assign) LuxCarModuleType topModule;
@property (nonatomic, assign) BOOL swapBottomSlots;
@property (nonatomic, assign) NSInteger hudStyle;
@property (nonatomic, assign) BOOL enableSteeringWheelAI;
@property (nonatomic, assign) BOOL enableVietMapAlertBridge;
@property (nonatomic, assign) BOOL enableChime;
@property (nonatomic, assign) BOOL enableOverspeedBeep;
@property (nonatomic, assign) NSInteger defaultSpeedLimit;
@property (nonatomic, assign) CGFloat bubbleOpacity;
@property (nonatomic, assign) CGFloat normalizedX;
@property (nonatomic, assign) CGFloat normalizedY;
@property (nonatomic, assign) CGFloat dockReserveHeight;
@property (nonatomic, assign) CGFloat splitVerticalOffset;
@property (nonatomic, copy) NSString *geminiAPIKey;
@property (nonatomic, copy) NSString *assistantName;
@property (nonatomic, copy) NSString *userTitle;
@property (nonatomic, assign) BOOL replaceSiriEverywhere;
@property (nonatomic, assign) NSInteger defaultNavApp;
@property (nonatomic, copy) NSString *defaultMusicApp;
@property (nonatomic, copy) NSString *homeAddress;
@property (nonatomic, copy) NSString *workAddress;
@property (nonatomic, copy) NSString *favoritePlaces;
@property (nonatomic, copy) NSString *customPersonaPrompt;
@property (nonatomic, assign) BOOL useNorthernFemaleVoice;
@property (nonatomic, copy) NSArray<NSString *> *selectedCarPlayApps;

@property (nonatomic, copy) NSString *latestAlertTitle;
@property (nonatomic, copy) NSString *latestAlertDistance;
@property (nonatomic, assign) NSInteger latestAlertSpeedLimit;
@property (nonatomic, assign) NSTimeInterval latestAlertTimestamp;
@end

@implementation LuxCarPreferencesManager

+ (instancetype)sharedManager {
    static LuxCarPreferencesManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LuxCarPreferencesManager alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _geminiAPIKey = @"";
        _assistantName = @"Vivi";
        _userTitle = @"Anh Phương đẹp trai 20 ki lô mét";
        _replaceSiriEverywhere = YES;
        _defaultNavApp = 0;
        _defaultMusicApp = @"youtube";
        _homeAddress = @"";
        _workAddress = @"";
        _favoritePlaces = @"";
        _customPersonaPrompt = @"";
        _useNorthernFemaleVoice = YES;
        _selectedCarPlayApps = @[@"com.google.Maps", @"vn.vietmap.live", @"com.google.ios.youtube", @"com.spotify.client", @"vn.com.vng.zingmp3", @"com.apple.Music", @"com.nct.nhaccuatui"];
        _nativeCarPlayMode = YES;
        _primaryTopApp = 0;
        _enableDiagnosticDump = YES;
        _latestAlertTitle = @"";
        _latestAlertDistance = @"";
        [self reloadPreferences];
        [self reloadLatestAlert];

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarPrefsCallback, (__bridge CFStringRef)kDarwinPrefsChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarAlertCallback, (__bridge CFStringRef)kDarwinVietMapAlert, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarVoiceTriggerCallback, (__bridge CFStringRef)kDarwinTriggerVoiceAI, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarOpenGMapsCallback, (__bridge CFStringRef)kDarwinOpenGoogleMaps, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxCarOpenVietMapCallback, (__bridge CFStringRef)kDarwinOpenVietMap, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

- (NSString *)prefsPath {
    return @"/var/mobile/Library/Preferences/com.luxcar.hud.plist";
}

- (NSString *)alertPath {
    return @"/var/mobile/Library/Preferences/com.luxcar.hud.alert.plist";
}

- (void)reloadPreferences {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.luxcar.hud"];
    NSDictionary *fileDict = [NSDictionary dictionaryWithContentsOfFile:[self prefsPath]];
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    if ([fileDict isKindOfClass:[NSDictionary class]]) {
        [dict addEntriesFromDictionary:fileDict];
    }
    NSArray<NSString *> *keys = @[
        @"enabled", @"nativeCarPlayMode", @"primaryTopApp", @"enableDiagnosticDump",
        @"showSpeedBubble", @"enableDashboard3Slot", @"topModule",
        @"swapBottomSlots", @"hudStyle", @"enableSteeringWheelAI", @"enableVietMapAlertBridge",
        @"enableChime", @"enableOverspeedBeep", @"defaultSpeedLimit", @"bubbleOpacity",
        @"normalizedX", @"normalizedY", @"dockReserveHeight", @"splitVerticalOffset",
        @"geminiAPIKey", @"assistantName", @"userTitle", @"replaceSiriEverywhere",
        @"defaultNavApp", @"defaultMusicApp", @"homeAddress", @"workAddress",
        @"favoritePlaces", @"customPersonaPrompt", @"useNorthernFemaleVoice", @"selectedCarPlayApps"
    ];
    for (NSString *k in keys) {
        id v = [suite objectForKey:k];
        if (v != nil) {
            dict[k] = v;
        }
    }

    self.enabled = dict[@"enabled"] ? [dict[@"enabled"] boolValue] : YES;
    self.nativeCarPlayMode = dict[@"nativeCarPlayMode"] ? [dict[@"nativeCarPlayMode"] boolValue] : YES;
    self.primaryTopApp = dict[@"primaryTopApp"] ? ([dict[@"primaryTopApp"] integerValue] == 1 ? 1 : 0) : 0;
    self.enableDiagnosticDump = dict[@"enableDiagnosticDump"] ? [dict[@"enableDiagnosticDump"] boolValue] : YES;

    self.showSpeedBubble = dict[@"showSpeedBubble"] ? [dict[@"showSpeedBubble"] boolValue] : NO;
    self.enableDashboard3Slot = dict[@"enableDashboard3Slot"] ? [dict[@"enableDashboard3Slot"] boolValue] : NO;
    self.swapBottomSlots = dict[@"swapBottomSlots"] ? [dict[@"swapBottomSlots"] boolValue] : NO;
    self.enableSteeringWheelAI = dict[@"enableSteeringWheelAI"] ? [dict[@"enableSteeringWheelAI"] boolValue] : YES;
    self.enableVietMapAlertBridge = dict[@"enableVietMapAlertBridge"] ? [dict[@"enableVietMapAlertBridge"] boolValue] : YES;
    self.enableChime = dict[@"enableChime"] ? [dict[@"enableChime"] boolValue] : NO;
    self.enableOverspeedBeep = dict[@"enableOverspeedBeep"] ? [dict[@"enableOverspeedBeep"] boolValue] : YES;
    self.useNorthernFemaleVoice = dict[@"useNorthernFemaleVoice"] ? [dict[@"useNorthernFemaleVoice"] boolValue] : YES;

    NSInteger rawTop = dict[@"topModule"] ? [dict[@"topModule"] integerValue] : 0;
    self.topModule = (rawTop >= 0 && rawTop <= 2) ? (LuxCarModuleType)rawTop : LuxCarModuleVietMap;

    NSInteger rawStyle = dict[@"hudStyle"] ? [dict[@"hudStyle"] integerValue] : 0;
    self.hudStyle = (rawStyle == 1) ? 1 : 0;

    NSInteger limit = dict[@"defaultSpeedLimit"] ? [dict[@"defaultSpeedLimit"] integerValue] : 60;
    self.defaultSpeedLimit = (limit >= 20 && limit <= 140) ? limit : 60;

    CGFloat opacity = dict[@"bubbleOpacity"] ? [dict[@"bubbleOpacity"] floatValue] : 0.92f;
    self.bubbleOpacity = MAX(0.35f, MIN(1.0f, opacity));

    CGFloat nx = dict[@"normalizedX"] ? [dict[@"normalizedX"] floatValue] : 0.84f;
    CGFloat ny = dict[@"normalizedY"] ? [dict[@"normalizedY"] floatValue] : 0.16f;
    self.normalizedX = MAX(0.05f, MIN(0.95f, nx));
    self.normalizedY = MAX(0.05f, MIN(0.95f, ny));

    CGFloat dockH = dict[@"dockReserveHeight"] ? [dict[@"dockReserveHeight"] floatValue] : 52.0f;
    self.dockReserveHeight = MAX(0.0f, MIN(110.0f, dockH));

    CGFloat offset = dict[@"splitVerticalOffset"] ? [dict[@"splitVerticalOffset"] floatValue] : 0.0f;
    self.splitVerticalOffset = MAX(-60.0f, MIN(60.0f, offset));

    NSString *nameVal = [dict[@"assistantName"] isKindOfClass:[NSString class]]
        ? [(NSString *)dict[@"assistantName"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    self.assistantName = nameVal.length > 0 ? nameVal : @"Vivi";

    NSString *titleVal = [dict[@"userTitle"] isKindOfClass:[NSString class]]
        ? [(NSString *)dict[@"userTitle"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    self.userTitle = titleVal.length > 0 ? titleVal : @"Anh Phương đẹp trai 20 ki lô mét";

    self.replaceSiriEverywhere = dict[@"replaceSiriEverywhere"] ? [dict[@"replaceSiriEverywhere"] boolValue] : YES;
    self.defaultNavApp = dict[@"defaultNavApp"] ? ([dict[@"defaultNavApp"] integerValue] == 1 ? 1 : 0) : 0;

    NSString *musicVal = [dict[@"defaultMusicApp"] isKindOfClass:[NSString class]]
        ? [(NSString *)dict[@"defaultMusicApp"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    self.defaultMusicApp = musicVal.length > 0 ? musicVal : @"youtube";

    self.homeAddress = [dict[@"homeAddress"] isKindOfClass:[NSString class]] ? dict[@"homeAddress"] : @"";
    self.workAddress = [dict[@"workAddress"] isKindOfClass:[NSString class]] ? dict[@"workAddress"] : @"";
    self.favoritePlaces = [dict[@"favoritePlaces"] isKindOfClass:[NSString class]] ? dict[@"favoritePlaces"] : @"";
    self.customPersonaPrompt = [dict[@"customPersonaPrompt"] isKindOfClass:[NSString class]] ? dict[@"customPersonaPrompt"] : @"";
    if ([dict[@"selectedCarPlayApps"] isKindOfClass:[NSArray class]]) {
        self.selectedCarPlayApps = dict[@"selectedCarPlayApps"];
    } else {
        self.selectedCarPlayApps = @[@"com.google.Maps", @"vn.vietmap.live", @"com.google.ios.youtube", @"com.spotify.client", @"vn.com.vng.zingmp3", @"com.apple.Music", @"com.nct.nhaccuatui"];
    }

    NSString *apiKeyVal = [dict[@"geminiAPIKey"] isKindOfClass:[NSString class]]
        ? [(NSString *)dict[@"geminiAPIKey"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    // Auto-fallback to /var/mobile/Media/LuxCar/gemini_key.txt if Settings key is empty!
    if (apiKeyVal.length == 0) {
        NSString *fromFile = [NSString stringWithContentsOfFile:@"/var/mobile/Media/LuxCar/gemini_key.txt"
                                                       encoding:NSUTF8StringEncoding
                                                          error:nil];
        if (fromFile.length > 0) {
            apiKeyVal = [fromFile stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    self.geminiAPIKey = apiKeyVal ?: @"";
}

- (void)reloadLatestAlert {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self alertPath]];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return;
    }
    self.latestAlertTitle = [dict[@"title"] isKindOfClass:[NSString class]] ? dict[@"title"] : @"";
    self.latestAlertDistance = [dict[@"distance"] isKindOfClass:[NSString class]] ? dict[@"distance"] : @"";
    self.latestAlertSpeedLimit = [dict[@"speedLimit"] integerValue];
    self.latestAlertTimestamp = [dict[@"timestamp"] doubleValue];
}

- (NSMutableDictionary *)loadMutablePrefs {
    NSDictionary *existing = [NSDictionary dictionaryWithContentsOfFile:[self prefsPath]];
    return [existing isKindOfClass:[NSDictionary class]] ? [existing mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)persistPrefs:(NSDictionary *)dict notify:(BOOL)notify {
    [dict writeToFile:[self prefsPath] atomically:YES];
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.luxcar.hud"];
    for (NSString *key in dict) {
        [suite setObject:dict[key] forKey:key];
    }
    [suite synchronize];
    if (notify) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kDarwinPrefsChanged,
                                             NULL, NULL, YES);
    }
}

- (void)saveSpeedLimit:(NSInteger)speedLimit {
    NSInteger clamped = MAX(20, MIN(140, speedLimit));
    self.defaultSpeedLimit = clamped;
    NSMutableDictionary *dict = [self loadMutablePrefs];
    dict[@"defaultSpeedLimit"] = @(clamped);
    [self persistPrefs:dict notify:NO];
}

- (void)savePrimaryTopApp:(NSInteger)appIndex {
    NSInteger val = (appIndex == 1) ? 1 : 0;
    self.primaryTopApp = val;
    NSMutableDictionary *dict = [self loadMutablePrefs];
    dict[@"primaryTopApp"] = @(val);
    [self persistPrefs:dict notify:NO];
}

- (void)saveNormalizedPositionX:(CGFloat)nx y:(CGFloat)ny {
    self.normalizedX = MAX(0.05f, MIN(0.95f, nx));
    self.normalizedY = MAX(0.05f, MIN(0.95f, ny));
    NSMutableDictionary *dict = [self loadMutablePrefs];
    dict[@"normalizedX"] = @(self.normalizedX);
    dict[@"normalizedY"] = @(self.normalizedY);
    [self persistPrefs:dict notify:NO];
}

- (void)saveTopModule:(LuxCarModuleType)topModule swapBottom:(BOOL)swapBottom {
    self.topModule = topModule;
    self.swapBottomSlots = swapBottom;
    NSMutableDictionary *dict = [self loadMutablePrefs];
    dict[@"topModule"] = @((NSInteger)topModule);
    dict[@"swapBottomSlots"] = @(swapBottom);
    [self persistPrefs:dict notify:NO];
}

- (void)publishVietMapAlertTitle:(NSString *)title distance:(NSString *)distance speedLimit:(NSInteger)speedLimit {
    NSDictionary *payload = @{
        @"title": title ?: @"",
        @"distance": distance ?: @"",
        @"speedLimit": @(speedLimit),
        @"timestamp": @([[NSDate date] timeIntervalSince1970])
    };
    [payload writeToFile:[self alertPath] atomically:YES];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kDarwinVietMapAlert,
                                         NULL, NULL, YES);
}

- (void)postTriggerVoiceAINotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kDarwinTriggerVoiceAI,
                                         NULL, NULL, YES);
}

- (BOOL)isCarPlayEnabledForBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) return NO;
    if ([bundleID isEqualToString:@"com.google.Maps"] || [bundleID isEqualToString:@"vn.vietmap.live"]) {
        return YES;
    }
    return [self.selectedCarPlayApps containsObject:bundleID];
}

- (void)requestOpenAppWithBundleID:(NSString *)bundleID {
    NSString *darwinName = [bundleID isEqualToString:@"vn.vietmap.live"] ? kDarwinOpenVietMap : kDarwinOpenGoogleMaps;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)darwinName,
                                         NULL, NULL, YES);
}

@end
