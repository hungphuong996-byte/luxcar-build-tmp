#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <dlfcn.h>
#import <math.h>
#import <signal.h>
#import <unistd.h>

static NSString *const kPrefsPath            = @"/var/mobile/Library/Preferences/com.luxcar.hud.plist";
static NSString *const kVoiceStatePath       = @"/var/mobile/Library/Preferences/com.luxcar.hud.voicestate.plist";
static NSString *const kVoiceActionPath      = @"/var/mobile/Library/Preferences/com.luxcar.hud.voiceaction.plist";
static NSString *const kMediaCommandPath     = @"/var/mobile/Library/Preferences/com.luxcar.hud.mediacmd.plist";
static NSString *const kGeminiKeyFilePath    = @"/var/mobile/Media/LuxCar/gemini_key.txt";
static NSString *const kDaemonLogPath        = @"/var/mobile/Media/LuxCar/luxcard.log";
static NSString *const kDaemonPidPath        = @"/var/mobile/Media/LuxCar/luxcard.pid";
static NSString *const kMemoryJsonPath       = @"/var/mobile/Media/LuxCar/memory.json";
static NSString *const kDraftsFilePath       = @"/var/mobile/Media/LuxCar/drafts.txt";

static NSString *const kDarwinStartDaemon    = @"com.luxcar.hud/startVoiceDaemon";
static NSString *const kDarwinStopDaemon     = @"com.luxcar.hud/stopVoiceDaemon";
static NSString *const kDarwinDaemonAck      = @"com.luxcar.hud/daemonAck";
static NSString *const kDarwinStateRelayed   = @"com.luxcar.hud/voiceStateRelayed";
static NSString *const kDarwinSessionEnded   = @"com.luxcar.hud/voiceSessionEnded";
static NSString *const kDarwinExecuteAction  = @"com.luxcar.hud/executeVoiceAction";
static NSString *const kDarwinMediaCommand   = @"com.luxcar.hud/mediaCommand";
static NSString *const kDarwinOpenOnCarPlay  = @"com.luxcar.hud/openAppOnCarPlay";
static NSString *const kDarwinGoDashboard    = @"com.luxcar.hud/goToDashboard";
static NSString *const kDarwinSwapMaps       = @"com.luxcar.hud/swapMaps";
static NSString *const kDarwinPromoteVM      = @"com.luxcar.hud/promoteVietMap";
static NSString *const kDarwinPromoteGM      = @"com.luxcar.hud/promoteGoogleMaps";

static void LuxDaemonPostDarwin(NSString *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name,
                                         NULL, NULL, YES);
}

static void LuxDaemonLog(NSString *tag, NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"AIza[0-9A-Za-z_\\-]{20,}" options:0 error:nil];
    if (rx) {
        msg = [rx stringByReplacingMatchesInString:msg options:0 range:NSMakeRange(0, msg.length) withTemplate:@"AIza***REDACTED***"];
    }

    static NSDateFormatter *df = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"HH:mm:ss.SSS";
    });
    NSString *line = [NSString stringWithFormat:@"[%@] [%@] %@\n", [df stringFromDate:[NSDate date]], tag, msg];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [kDaemonLogPath stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    if ([fm fileExistsAtPath:kDaemonLogPath]) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:kDaemonLogPath error:nil];
        if ([attrs fileSize] > 256 * 1024) {
            [data writeToFile:kDaemonLogPath atomically:YES];
            return;
        }
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kDaemonLogPath];
        if (fh) {
            [fh seekToEndOfFile];
            [fh writeData:data];
            [fh closeFile];
            return;
        }
    }
    [data writeToFile:kDaemonLogPath atomically:YES];
}

typedef Boolean (*MRMediaRemoteSendCommandFunc)(uint32_t command, CFDictionaryRef options);
typedef void (*MRMediaRemoteGetIsPlayingFunc)(dispatch_queue_t queue, void (^completion)(Boolean isPlaying));

static void LuxSendMediaRemoteCommand(uint32_t cmd) {
    static MRMediaRemoteSendCommandFunc fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            fn = (MRMediaRemoteSendCommandFunc)dlsym(handle, "MRMediaRemoteSendCommand");
        }
    });
    if (fn) {
        Boolean ok = fn(cmd, NULL);
        LuxDaemonLog(@"MEDIA", @"MRMediaRemoteSendCommand(%u) -> %d", cmd, ok);
    } else {
        LuxDaemonLog(@"MEDIA", @"MRMediaRemoteSendCommand symbol not available");
    }
}

static void LuxQueryMediaRemoteIsPlaying(void (^completion)(BOOL isPlaying)) {
    static MRMediaRemoteGetIsPlayingFunc fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            fn = (MRMediaRemoteGetIsPlayingFunc)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        }
    });
    if (fn && completion) {
        fn(dispatch_get_main_queue(), ^(Boolean isPlaying) {
            completion(isPlaying ? YES : NO);
        });
    } else if (completion) {
        completion(NO);
    }
}

// ============================================================================
// Persistent Memory & Work Drafts Store (/var/mobile/Media/LuxCar/memory.json)
// ============================================================================

static NSMutableDictionary *LuxLoadMemoryStore(void) {
    NSData *data = [NSData dataWithContentsOfFile:kMemoryJsonPath];
    NSDictionary *parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSMutableDictionary *store = [NSMutableDictionary dictionary];
    if ([parsed isKindOfClass:[NSDictionary class]]) {
        NSArray *notes = [parsed[@"notes"] isKindOfClass:[NSArray class]] ? parsed[@"notes"] : @[];
        NSArray *music = [parsed[@"recentMusic"] isKindOfClass:[NSArray class]] ? parsed[@"recentMusic"] : @[];
        store[@"notes"] = [notes mutableCopy];
        store[@"recentMusic"] = [music mutableCopy];
    } else {
        store[@"notes"] = [NSMutableArray array];
        store[@"recentMusic"] = [NSMutableArray array];
    }
    return store;
}

static void LuxSaveMemoryStore(NSDictionary *store) {
    if (!store) return;
    NSString *dir = [kMemoryJsonPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *data = [NSJSONSerialization dataWithJSONObject:store options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:kMemoryJsonPath atomically:YES];
    }
}

static void LuxRecordMusicPreference(NSString *query) {
    NSString *clean = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length < 2) return;
    NSMutableDictionary *store = LuxLoadMemoryStore();
    NSMutableArray<NSString *> *music = store[@"recentMusic"];
    NSString *lower = [clean lowercaseString];
    for (NSInteger i = (NSInteger)music.count - 1; i >= 0; i--) {
        if ([[music[i] lowercaseString] isEqualToString:lower]) {
            [music removeObjectAtIndex:(NSUInteger)i];
        }
    }
    [music insertObject:clean atIndex:0];
    while (music.count > 8) {
        [music removeLastObject];
    }
    LuxSaveMemoryStore(store);
}

static void LuxAddMemoryNote(NSString *noteText) {
    NSString *clean = [noteText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) return;
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"dd/MM HH:mm";
    df.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Ho_Chi_Minh"];
    NSString *entry = [NSString stringWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], clean];

    NSMutableDictionary *store = LuxLoadMemoryStore();
    NSMutableArray<NSString *> *notes = store[@"notes"];
    [notes addObject:entry];
    while (notes.count > 30) {
        [notes removeObjectAtIndex:0];
    }
    LuxSaveMemoryStore(store);
}

static NSInteger LuxForgetMemoryNotesMatching(NSString *keyword) {
    NSString *clean = [[keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSMutableDictionary *store = LuxLoadMemoryStore();
    NSMutableArray<NSString *> *notes = store[@"notes"];
    NSUInteger before = notes.count;
    if ([clean isEqualToString:@"all"] || [clean isEqualToString:@"tất cả"] || [clean isEqualToString:@"tat ca"]) {
        [notes removeAllObjects];
    } else if (clean.length > 0) {
        for (NSInteger i = (NSInteger)notes.count - 1; i >= 0; i--) {
            if ([[notes[i] lowercaseString] containsString:clean]) {
                [notes removeObjectAtIndex:(NSUInteger)i];
            }
        }
    }
    LuxSaveMemoryStore(store);
    return (NSInteger)(before - notes.count);
}

static void LuxAppendWorkDraft(NSString *draftText) {
    NSString *clean = [draftText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) return;
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"dd/MM/yyyy HH:mm";
    df.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Ho_Chi_Minh"];
    NSString *block = [NSString stringWithFormat:@"=== [%@] ===\n%@\n\n", [df stringFromDate:[NSDate date]], clean];
    NSData *data = [block dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [kDraftsFilePath stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    if ([fm fileExistsAtPath:kDraftsFilePath]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kDraftsFilePath];
        if (fh) {
            [fh seekToEndOfFile];
            [fh writeData:data];
            [fh closeFile];
            return;
        }
    }
    [data writeToFile:kDraftsFilePath atomically:YES];
}

static NSString *LuxBuildMemoryPromptSnippet(void) {
    NSMutableDictionary *store = LuxLoadMemoryStore();
    NSArray<NSString *> *notes = store[@"notes"];
    NSArray<NSString *> *music = store[@"recentMusic"];
    NSMutableString *s = [NSMutableString string];
    if (notes.count > 0) {
        NSUInteger start = (notes.count > 15) ? (notes.count - 15) : 0;
        NSArray *recentNotes = [notes subarrayWithRange:NSMakeRange(start, notes.count - start)];
        [s appendFormat:@" Sổ ghi nhớ dài hạn của chủ nhân: %@.", [recentNotes componentsJoinedByString:@" | "]];
    }
    if (music.count > 0) {
        [s appendFormat:@" Gu nhạc chủ nhân hay nghe: %@.", [music componentsJoinedByString:@", "]];
    }
    return s;
}

static NSString *LuxCleanXMLText(NSString *raw) {
    if (raw.length == 0) return @"";
    NSString *s = [raw stringByReplacingOccurrencesOfString:@"<![CDATA[" withString:@""];
    s = [s stringByReplacingOccurrencesOfString:@"]]>" withString:@""];
    NSRegularExpression *tagRx = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>" options:0 error:nil];
    if (tagRx) {
        s = [tagRx stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@" "];
    }
    NSDictionary<NSString *, NSString *> *entities = @{
        @"&amp;": @"&", @"&quot;": @"\"", @"&#39;": @"'", @"&apos;": @"'",
        @"&lt;": @"<", @"&gt;": @">", @"&nbsp;": @" "
    };
    for (NSString *k in entities) {
        s = [s stringByReplacingOccurrencesOfString:k withString:entities[k]];
    }
    NSRegularExpression *wsRx = [NSRegularExpression regularExpressionWithPattern:@"\\s+" options:0 error:nil];
    if (wsRx) {
        s = [wsRx stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@" "];
    }
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSArray<NSString *> *LuxExtractRSSHeadlines(NSData *xmlData, NSUInteger maxItems) {
    if (xmlData.length == 0) return @[];
    NSString *xml = [[NSString alloc] initWithData:xmlData encoding:NSUTF8StringEncoding];
    if (xml.length == 0) {
        xml = [[NSString alloc] initWithData:xmlData encoding:NSISOLatin1StringEncoding];
    }
    if (xml.length == 0) return @[];

    NSMutableArray<NSString *> *items = [NSMutableArray array];
    NSRegularExpression *itemRx = [NSRegularExpression regularExpressionWithPattern:@"<item[\\s>]([\\s\\S]*?)</item>" options:NSRegularExpressionCaseInsensitive error:nil];
    NSRegularExpression *titleRx = [NSRegularExpression regularExpressionWithPattern:@"<title[^>]*>([\\s\\S]*?)</title>" options:NSRegularExpressionCaseInsensitive error:nil];
    NSRegularExpression *descRx = [NSRegularExpression regularExpressionWithPattern:@"<description[^>]*>([\\s\\S]*?)</description>" options:NSRegularExpressionCaseInsensitive error:nil];
    NSRegularExpression *dateRx = [NSRegularExpression regularExpressionWithPattern:@"<pubDate[^>]*>([\\s\\S]*?)</pubDate>" options:NSRegularExpressionCaseInsensitive error:nil];

    NSArray<NSTextCheckingResult *> *matches = [itemRx matchesInString:xml options:0 range:NSMakeRange(0, MIN(xml.length, 300000))];
    for (NSTextCheckingResult *m in matches) {
        if (items.count >= maxItems) break;
        if (m.numberOfRanges < 2) continue;
        NSString *block = [xml substringWithRange:[m rangeAtIndex:1]];
        NSTextCheckingResult *tm = [titleRx firstMatchInString:block options:0 range:NSMakeRange(0, block.length)];
        if (!tm || tm.numberOfRanges < 2) continue;
        NSString *title = LuxCleanXMLText([block substringWithRange:[tm rangeAtIndex:1]]);
        if (title.length < 6) continue;

        NSString *desc = @"";
        NSTextCheckingResult *dm = [descRx firstMatchInString:block options:0 range:NSMakeRange(0, block.length)];
        if (dm && dm.numberOfRanges >= 2) {
            desc = LuxCleanXMLText([block substringWithRange:[dm rangeAtIndex:1]]);
            if ([desc isEqualToString:title]) desc = @"";
            if (desc.length > 140) desc = [[desc substringToIndex:140] stringByAppendingString:@"..."];
        }

        NSString *pub = @"";
        NSTextCheckingResult *pm = [dateRx firstMatchInString:block options:0 range:NSMakeRange(0, block.length)];
        if (pm && pm.numberOfRanges >= 2) {
            pub = LuxCleanXMLText([block substringWithRange:[pm rangeAtIndex:1]]);
            if (pub.length > 22) pub = [pub substringToIndex:22];
        }

        NSMutableString *entry = [NSMutableString stringWithString:title];
        if (desc.length > 10) [entry appendFormat:@" (%@)", desc];
        if (pub.length > 0) [entry appendFormat:@" [%@]", pub];
        [items addObject:entry];
    }
    return items;
}

// ============================================================================
// Daemon Preferences Snapshot
// ============================================================================

@interface LuxDaemonConfig : NSObject
@property (nonatomic, copy) NSString *assistantName;
@property (nonatomic, copy) NSString *userTitle;
@property (nonatomic, copy) NSString *geminiAPIKey;
@property (nonatomic, copy) NSString *homeAddress;
@property (nonatomic, copy) NSString *workAddress;
@property (nonatomic, copy) NSString *favoritePlaces;
@property (nonatomic, copy) NSString *customPersonaPrompt;
@property (nonatomic, assign) NSInteger defaultNavApp;   // 0 = Google Maps, 1 = VietMap Live
@property (nonatomic, copy) NSString *defaultMusicApp;   // youtube, spotify, zingmp3, music, nhaccuatui
@property (nonatomic, copy) NSString *selectedVoiceID;
@property (nonatomic, assign) float voiceRate;
@property (nonatomic, assign) float voicePitch;
@property (nonatomic, assign) BOOL useOnlineTTS;
+ (instancetype)loadCurrent;
@end

@implementation LuxDaemonConfig

static NSString *LuxTrimString(id val) {
    if (![val isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *LuxFormatAssistantDisplayName(NSString *raw) {
    NSString *s = LuxTrimString(raw);
    if (s.length == 0) return @"VinFast";
    if ([[s lowercaseString] isEqualToString:@"vinfast"]) return @"VinFast";
    if ([[s lowercaseString] isEqualToString:@"vivi"]) return @"ViVi";
    return s;
}

static NSString *LuxFormatMusicConfirm(NSString *query, NSString *fallbackApp) {
    NSString *clean = LuxTrimString(query);
    if (clean.length == 0) {
        return [NSString stringWithFormat:@"Em đã mở %@ rồi ạ.", fallbackApp.length > 0 ? fallbackApp : @"YouTube"];
    }
    NSString *lower = [clean lowercaseString];
    if ([lower hasPrefix:@"nhạc "] || [lower isEqualToString:@"nhạc"] ||
        [lower hasPrefix:@"bài hát "] || [lower hasPrefix:@"ca khúc "]) {
        return [NSString stringWithFormat:@"Em đã mở %@ rồi ạ.", clean];
    }
    return [NSString stringWithFormat:@"Em đã mở nhạc %@ rồi ạ.", clean];
}

+ (instancetype)loadCurrent {
    LuxDaemonConfig *cfg = [[LuxDaemonConfig alloc] init];
    CFPreferencesAppSynchronize(CFSTR("com.luxcar.hud"));
    NSDictionary *fileDict = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.luxcar.hud"];
    NSArray<NSString *> *keys = @[
        @"assistantName", @"userTitle", @"geminiAPIKey",
        @"homeAddress", @"workAddress", @"favoritePlaces",
        @"customPersonaPrompt", @"defaultNavApp", @"defaultMusicApp",
        @"selectedVoiceID", @"voiceRate", @"voicePitch", @"useOnlineTTS"
    ];
    for (NSString *k in keys) {
        id v = [suite objectForKey:k];
        if (v != nil) d[k] = v;
    }
    if ([fileDict isKindOfClass:[NSDictionary class]]) {
        [d addEntriesFromDictionary:fileDict];
    }

    cfg.assistantName = LuxFormatAssistantDisplayName(d[@"assistantName"]);

    NSString *title = LuxTrimString(d[@"userTitle"]);
    cfg.userTitle = title.length > 0 ? title : @"Anh Phương đẹp trai 20 ki lô mét";

    NSString *key = LuxTrimString(d[@"geminiAPIKey"]);
    if (key.length == 0) {
        NSString *fromFile = [NSString stringWithContentsOfFile:kGeminiKeyFilePath encoding:NSUTF8StringEncoding error:nil];
        key = LuxTrimString(fromFile);
    }
    cfg.geminiAPIKey = key;

    cfg.homeAddress = LuxTrimString(d[@"homeAddress"]);
    cfg.workAddress = LuxTrimString(d[@"workAddress"]);
    cfg.favoritePlaces = LuxTrimString(d[@"favoritePlaces"]);
    cfg.customPersonaPrompt = LuxTrimString(d[@"customPersonaPrompt"]);
    cfg.defaultNavApp = [d[@"defaultNavApp"] integerValue] == 1 ? 1 : 0;

    NSString *music = [LuxTrimString(d[@"defaultMusicApp"]) lowercaseString];
    cfg.defaultMusicApp = music.length > 0 ? music : @"youtube";
    cfg.selectedVoiceID = LuxTrimString(d[@"selectedVoiceID"]);
    cfg.voiceRate = d[@"voiceRate"] ? [d[@"voiceRate"] floatValue] : 0.55f;
    cfg.voicePitch = d[@"voicePitch"] ? [d[@"voicePitch"] floatValue] : 1.06f;
    cfg.useOnlineTTS = (d[@"useOnlineTTS"] != nil) ? [d[@"useOnlineTTS"] boolValue] : YES;
    return cfg;
}

@end

// ============================================================================
// Smart Bilingual Helpers
// ============================================================================

static BOOL LuxIsCJKChar(unichar c) {
    return (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x3000 && c <= 0x303F);
}

static NSArray<NSString *> *LuxSplitSpeechChunks(NSString *text, NSUInteger maxLen) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return @[];
    if (trimmed.length <= maxLen) return @[trimmed];
    NSMutableArray<NSString *> *chunks = [NSMutableArray array];
    NSUInteger pos = 0;
    while (pos < trimmed.length) {
        NSUInteger rem = trimmed.length - pos;
        if (rem <= maxLen) {
            NSString *tail = [[trimmed substringFromIndex:pos] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (tail.length > 0) [chunks addObject:tail];
            break;
        }
        NSRange window = NSMakeRange(pos, maxLen);
        NSRange split = [trimmed rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@".!?;\n"] options:NSBackwardsSearch range:window];
        if (split.location == NSNotFound || split.location < pos + maxLen / 3) {
            split = [trimmed rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@", "] options:NSBackwardsSearch range:window];
        }
        NSUInteger end = (split.location != NSNotFound && split.location > pos) ? NSMaxRange(split) : (pos + maxLen);
        NSString *piece = [[trimmed substringWithRange:NSMakeRange(pos, end - pos)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (piece.length > 0) [chunks addObject:piece];
        pos = end;
    }
    return chunks;
}

static NSArray<NSDictionary *> *LuxSegmentBilingualText(NSString *text) {
    NSMutableArray<NSDictionary *> *segments = [NSMutableArray array];
    NSMutableString *cur = [NSMutableString string];
    BOOL curIsZh = NO;
    BOOL hasSetLang = NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        BOOL isZh = LuxIsCJKChar(c);
        BOOL isAlpha = [[NSCharacterSet letterCharacterSet] characterIsMember:c];
        if (isAlpha) {
            if (!hasSetLang) {
                curIsZh = isZh;
                hasSetLang = YES;
            } else if (isZh != curIsZh && cur.length > 0) {
                [segments addObject:@{ @"text": [cur copy], @"zh": @(curIsZh) }];
                [cur setString:@""];
                curIsZh = isZh;
            }
        }
        [cur appendFormat:@"%C", c];
    }
    if (cur.length > 0) {
        [segments addObject:@{ @"text": [cur copy], @"zh": @(curIsZh) }];
    }
    return segments;
}

// ============================================================================
// Real-Time Streaming Conversational System AI Daemon (luxcard v5.5.0)
// ============================================================================

@interface LuxCarAIDaemon : NSObject <AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate, NSURLSessionDataDelegate>
@property (nonatomic, strong, nullable) AVAudioEngine *audioEngine;
@property (nonatomic, strong) NSMutableData *pcmBuffer;
@property (nonatomic, strong) NSObject *pcmLock;
@property (nonatomic, strong) AVSpeechSynthesizer *synthesizer;
@property (nonatomic, strong, nullable) AVAudioPlayer *onlinePlayer;
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *onlineTTSQueue;
@property (nonatomic, assign) NSUInteger ttsGeneration;
@property (nonatomic, strong) NSURLSession *urlSession;
@property (nonatomic, strong) NSURLSession *sseSession;
@property (nonatomic, strong, nullable) NSTimer *vadTimer;

@property (nonatomic, assign) BOOL isListening;
@property (nonatomic, assign) BOOL isProcessingAI;
@property (nonatomic, assign) BOOL isFollowUpTurn;
@property (nonatomic, assign) BOOL isInterpreterMode;
@property (nonatomic, strong, nullable) NSURLSessionDataTask *activeGeminiTask;
@property (nonatomic, assign) NSUInteger sessionGeneration;
@property (nonatomic, assign) BOOL hasDetectedSpeech;
@property (nonatomic, assign) BOOL didPlayStartChime;
@property (nonatomic, assign) BOOL didRetryCarPlayEngine;
@property (nonatomic, assign) NSInteger sessionRetryCount;
@property (nonatomic, strong, nullable) NSTimer *speechFallbackTimer;
@property (nonatomic, assign) NSTimeInterval recordStartTime;
@property (nonatomic, assign) NSTimeInterval lastSpeechTime;
@property (nonatomic, assign) float peakRms;
@property (nonatomic, assign) float noiseFloorSum;
@property (nonatomic, assign) NSInteger noiseFloorCount;
@property (nonatomic, assign) double capturedSampleRate;

@property (nonatomic, assign) BOOL shouldResumeMediaAfterSpeech;
@property (nonatomic, assign) BOOL shouldReopenMicAfterSpeech;
@property (nonatomic, assign) BOOL wasAudioPlayingBeforeVoice;
@property (nonatomic, assign) BOOL isMusicSessionExpectedPlaying;
@property (nonatomic, assign) BOOL isAudioSessionActive;
@property (nonatomic, assign) int32_t pendingMediaCommandAfterSpeech;
@property (nonatomic, assign) NSInteger pendingUtterances;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *conversationHistory;
@property (nonatomic, assign) NSTimeInterval lastConversationTime;
@property (nonatomic, assign) BOOL sawQuota429WithoutSearch;

// Real-time SSE stream state (main-queue serialized)
@property (nonatomic, strong) NSMutableData *sseRawBuffer;
@property (nonatomic, strong) NSMutableData *sseErrorBody;
@property (nonatomic, assign) NSInteger sseHTTPStatus;
@property (nonatomic, strong) NSMutableString *streamedFullText;
@property (nonatomic, copy, nullable) NSString *extractedUserTranscript;
@property (nonatomic, copy, nullable) NSString *presetUserTranscript;
@property (nonatomic, assign) NSUInteger visibleStartOffset;
@property (nonatomic, assign) NSUInteger streamSpokenOffset;
@property (nonatomic, assign) BOOL streamHeaderResolved;
@property (nonatomic, assign) BOOL streamIsActionTag;
@property (nonatomic, assign) BOOL isRealtimeSpeechPipelineActive;
@property (nonatomic, assign) NSTimeInterval lastStreamUIPublishTime;
@property (nonatomic, strong, nullable) NSArray<NSString *> *activeModelsChain;
@property (nonatomic, assign) NSInteger activeModelIndex;
@property (nonatomic, copy, nullable) NSString *activeAudioBase64;
@property (nonatomic, copy, nullable) NSString *activeTextOverridePrompt;
@property (nonatomic, copy, nullable) NSString *activeThinkingLevel;
@property (nonatomic, strong, nullable) LuxDaemonConfig *activeConfig;
@property (nonatomic, assign) NSUInteger activeStreamSessionGen;

+ (instancetype)sharedDaemon;
- (void)startVoiceSession;
- (void)cancelVoiceSession;
@end

static void LuxDaemonStartCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarAIDaemon sharedDaemon] startVoiceSession];
    });
}

static void LuxDaemonStopCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[LuxCarAIDaemon sharedDaemon] cancelVoiceSession];
    });
}

@implementation LuxCarAIDaemon

+ (instancetype)sharedDaemon {
    static LuxCarAIDaemon *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LuxCarAIDaemon alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _pcmBuffer = [NSMutableData data];
        _pcmLock = [[NSObject alloc] init];
        _synthesizer = [[AVSpeechSynthesizer alloc] init];
        _synthesizer.delegate = self;
        _onlineTTSQueue = [NSMutableArray array];
        _conversationHistory = [NSMutableArray array];
        _sseRawBuffer = [NSMutableData data];
        _sseErrorBody = [NSMutableData data];
        _streamedFullText = [NSMutableString string];
        _pendingMediaCommandAfterSpeech = -1;

        NSURLSessionConfiguration *sc = [NSURLSessionConfiguration defaultSessionConfiguration];
        sc.timeoutIntervalForRequest = 10.0;
        sc.timeoutIntervalForResource = 16.0;
        _urlSession = [NSURLSession sessionWithConfiguration:sc];

        NSURLSessionConfiguration *sseCfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        sseCfg.timeoutIntervalForRequest = 12.0;
        sseCfg.timeoutIntervalForResource = 28.0;
        _sseSession = [NSURLSession sessionWithConfiguration:sseCfg delegate:self delegateQueue:[NSOperationQueue mainQueue]];

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, NULL, LuxDaemonStartCallback, (__bridge CFStringRef)kDarwinStartDaemon, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, LuxDaemonStopCallback, (__bridge CFStringRef)kDarwinStopDaemon, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        LuxDaemonLog(@"BOOT", @"luxcard v5.5.0 ready (Real-Time SSE Streaming + Zero-Gap TTS Prefetch + Continuous Hands-Free Chat + Live Web/FX/Memory)");
    }
    return self;
}

- (void)publishStateMode:(NSString *)mode status:(NSString *)status detail:(NSString *)detail {
    NSDictionary *dict = @{
        @"mode": mode ?: @"listening",
        @"status": status ?: @"",
        @"detail": detail ?: @"",
        @"timestamp": @([[NSDate date] timeIntervalSince1970])
    };
    [dict writeToFile:kVoiceStatePath atomically:YES];
    LuxDaemonPostDarwin(kDarwinStateRelayed);
}

- (void)executeSpringBoardURL:(NSString *)urlStr bundleID:(NSString *)bundleID openFullscreenOnCarPlay:(BOOL)fullscreen {
    NSDictionary *dict = @{
        @"url": urlStr ?: @"",
        @"bundleID": bundleID ?: @"",
        @"fullscreen": @(fullscreen),
        @"timestamp": @([[NSDate date] timeIntervalSince1970])
    };
    [dict writeToFile:kVoiceActionPath atomically:YES];
    LuxDaemonLog(@"ACTION", @"Dispatching url='%@' bundle='%@' fullscreen=%d", urlStr, bundleID, fullscreen);
    if (urlStr.length > 0) {
        LuxDaemonPostDarwin(kDarwinExecuteAction);
    }
    if (fullscreen) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            LuxDaemonPostDarwin(kDarwinOpenOnCarPlay);
        });
    }
}

- (void)executeSpringBoardURL:(NSString *)urlStr bundleID:(NSString *)bundleID {
    [self executeSpringBoardURL:urlStr bundleID:bundleID openFullscreenOnCarPlay:NO];
}

- (void)dispatchMediaCommand:(uint32_t)cmd {
    LuxSendMediaRemoteCommand(cmd);
    NSDictionary *d = @{ @"command": @(cmd), @"timestamp": @([[NSDate date] timeIntervalSince1970]) };
    [d writeToFile:kMediaCommandPath atomically:YES];
    LuxDaemonPostDarwin(kDarwinMediaCommand);
}

#pragma mark - Voice Capture & CarPlay-Safe Half-Duplex Lifecycle

- (void)startVoiceSession {
    [self startVoiceSessionIsRetry:NO isAutoFollowUp:NO];
}

- (void)startFollowUpListeningTurn {
    [self startVoiceSessionIsRetry:NO isAutoFollowUp:YES];
}

- (void)startVoiceSessionIsRetry:(BOOL)isRetry isAutoFollowUp:(BOOL)isAutoFollowUp {
    LuxDaemonPostDarwin(kDarwinDaemonAck);
    if (!isRetry && !isAutoFollowUp) {
        BOOL isBusy = self.isListening || self.isProcessingAI || self.synthesizer.isSpeaking || self.onlinePlayer.isPlaying || self.onlineTTSQueue.count > 0;
        if (isBusy) {
            if (self.isListening && !self.isFollowUpTurn) {
                NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - self.recordStartTime;
                if (elapsed < 0.60) {
                    LuxDaemonLog(@"VOICE", @"Ignoring rapid double-trigger (elapsed=%.2fs)", elapsed);
                    return;
                }
            }
            LuxDaemonLog(@"VOICE", @"Toggle CANCEL via mic press (listening=%d processing=%d followUp=%d)", self.isListening, self.isProcessingAI, self.isFollowUpTurn);
            [self cancelVoiceSession];
            return;
        }
        self.isFollowUpTurn = NO;
        // Pause active music & navigation voice alerts immediately at 0ms so mic hears clearly!
        AVAudioSession *curSess = [AVAudioSession sharedInstance];
        BOOL otherPlaying = [curSess isOtherAudioPlaying] || [curSess secondaryAudioShouldBeSilencedHint];
        if (otherPlaying) {
            self.isMusicSessionExpectedPlaying = YES;
        }
        self.wasAudioPlayingBeforeVoice = (otherPlaying || self.isMusicSessionExpectedPlaying);
        __weak typeof(self) weakSelfQuery = self;
        LuxQueryMediaRemoteIsPlaying(^(BOOL mrPlaying) {
            if (mrPlaying && weakSelfQuery) {
                weakSelfQuery.wasAudioPlayingBeforeVoice = YES;
                weakSelfQuery.isMusicSessionExpectedPlaying = YES;
            }
        });
        if (self.wasAudioPlayingBeforeVoice) {
            LuxDaemonLog(@"MEDIA", @"Auto-pausing background music/alerts while mic is active (other=%d expected=%d)", otherPlaying, self.isMusicSessionExpectedPlaying);
            [self dispatchMediaCommand:1]; // kMRPause immediately
        }
        AudioServicesPlaySystemSound(1113);
        self.sessionGeneration++;
    } else if (!isRetry && isAutoFollowUp) {
        self.isFollowUpTurn = YES;
        AudioServicesPlaySystemSound(1113);
        self.sessionGeneration++;
    }

    LuxDaemonConfig *cfg = [LuxDaemonConfig loadCurrent];
    AVAudioSession *session = [AVAudioSession sharedInstance];
    BOOL isCarPlayRoute = NO;
    for (AVAudioSessionPortDescription *p in session.currentRoute.outputs) {
        if ([p.portType isEqualToString:AVAudioSessionPortCarAudio]) { isCarPlayRoute = YES; break; }
    }
    if (!isCarPlayRoute) {
        for (AVAudioSessionPortDescription *p in session.currentRoute.inputs) {
            if ([p.portType isEqualToString:AVAudioSessionPortCarAudio]) { isCarPlayRoute = YES; break; }
        }
    }
    LuxDaemonLog(@"VOICE", @"startVoiceSession v5.5.0 retry=%d followUp=%d interp=%d carPlay=%d otherAudio=%d",
                 isRetry, self.isFollowUpTurn, self.isInterpreterMode, isCarPlayRoute, self.wasAudioPlayingBeforeVoice);

    self.shouldResumeMediaAfterSpeech = YES;
    self.shouldReopenMicAfterSpeech = NO;
    self.isRealtimeSpeechPipelineActive = NO;
    self.pendingUtterances = 0;
    self.ttsGeneration++;
    [self.onlineTTSQueue removeAllObjects];
    if (self.onlinePlayer.isPlaying) {
        [self.onlinePlayer stop];
        self.onlinePlayer = nil;
    }
    [self.speechFallbackTimer invalidate];
    self.speechFallbackTimer = nil;
    if (!isRetry) {
        self.sessionRetryCount = 0;
        self.didRetryCarPlayEngine = NO;
    }
    if (self.synthesizer.isSpeaking) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }

    if (cfg.geminiAPIKey.length == 0) {
        self.isFollowUpTurn = NO;
        NSString *msg = @"Chưa có Gemini API Key. Hãy nhập trong Cài đặt LuxCar HUD.";
        [self publishStateMode:@"reply" status:[NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName] detail:msg];
        [self speakBilingualText:msg resumeMedia:YES reopenMic:NO];
        return;
    }

    [self stopAudioResources];
    @synchronized (self.pcmLock) {
        [self.pcmBuffer setLength:0];
    }
    self.hasDetectedSpeech = NO;
    self.didPlayStartChime = YES;
    self.peakRms = 0.0f;
    self.noiseFloorSum = 0.0f;
    self.noiseFloorCount = 0;

    AVAudioSessionMode audioMode = isCarPlayRoute ? AVAudioSessionModeMeasurement : AVAudioSessionModeDefault;
    AVAudioSessionCategoryOptions opts = isCarPlayRoute
        ? 0
        : (AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionDefaultToSpeaker);
    NSError *err = nil;
    if (![session setCategory:AVAudioSessionCategoryPlayAndRecord
                         mode:audioMode
                      options:opts
                        error:&err] || ![session setActive:YES error:&err]) {
        LuxDaemonLog(@"VOICE", @"AVAudioSession error code=%ld retry=%ld: %@", (long)err.code, (long)self.sessionRetryCount, err.localizedDescription);
        if (self.sessionRetryCount < 2) {
            self.sessionRetryCount++;
            double waitSec = (self.sessionRetryCount == 1) ? 0.35 : 0.55;
            NSUInteger retryGen = self.sessionGeneration;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(waitSec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSelf && weakSelf.sessionGeneration == retryGen) {
                    [weakSelf startVoiceSessionIsRetry:YES isAutoFollowUp:weakSelf.isFollowUpTurn];
                }
            });
            return;
        }
        if (self.isFollowUpTurn) {
            self.isFollowUpTurn = NO;
            self.isInterpreterMode = NO;
            [self restoreAudioSessionAndEnd:YES];
            return;
        }
        NSString *msg = [NSString stringWithFormat:@"Lỗi mở Micro (%ld)", (long)err.code];
        [self publishStateMode:@"reply" status:cfg.assistantName detail:msg];
        [self speakBilingualText:@"Không mở được micro hệ thống." resumeMedia:YES reopenMic:NO];
        return;
    }

    self.isAudioSessionActive = YES;
    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    self.audioEngine = engine;
    AVAudioInputNode *inputNode = nil;
    AVAudioFormat *hwFmt = nil;
    @try {
        inputNode = engine.inputNode;
        hwFmt = [inputNode outputFormatForBus:0];
    } @catch (NSException *ex) {
        LuxDaemonLog(@"VOICE", @"AVAudioEngine inputNode exception: %@", ex.reason);
    }
    LuxDaemonLog(@"VOICE", @"inputNode sr=%.0f ch=%u retry=%ld", hwFmt ? hwFmt.sampleRate : 0.0, hwFmt ? hwFmt.channelCount : 0, (long)self.sessionRetryCount);
    if (!inputNode || !hwFmt || hwFmt.channelCount == 0 || hwFmt.sampleRate <= 0) {
        [self stopAudioResources];
        if (self.sessionRetryCount < 2) {
            self.sessionRetryCount++;
            double waitSec = (self.sessionRetryCount == 1) ? 0.35 : 0.55;
            NSUInteger retryGen = self.sessionGeneration;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(waitSec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSelf && weakSelf.sessionGeneration == retryGen) {
                    [weakSelf startVoiceSessionIsRetry:YES isAutoFollowUp:weakSelf.isFollowUpTurn];
                }
            });
            return;
        }
        if (self.isFollowUpTurn) {
            self.isFollowUpTurn = NO;
            self.isInterpreterMode = NO;
            [self restoreAudioSessionAndEnd:YES];
            return;
        }
        [self publishStateMode:@"reply" status:cfg.assistantName detail:@"Micro chưa sẵn sàng (0 kênh thu)."];
        [self speakBilingualText:@"Micro chưa sẵn sàng." resumeMedia:YES reopenMic:NO];
        return;
    }

    int stride = MAX(1, (int)lround(hwFmt.sampleRate / 8000.0));
    self.capturedSampleRate = hwFmt.sampleRate / (double)stride;

    [inputNode removeTapOnBus:0];
    __weak typeof(self) weakSelf = self;
    [inputNode installTapOnBus:0 bufferSize:1024 format:nil block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isListening) return;
        const float *ch0 = buffer.floatChannelData ? buffer.floatChannelData[0] : NULL;
        AVAudioFrameCount frames = buffer.frameLength;
        if (!ch0 || frames == 0) return;

        if (!strongSelf.didPlayStartChime) {
            strongSelf.didPlayStartChime = YES;
            AudioServicesPlaySystemSound(1113);
        }

        double sumSq = 0.0;
        for (AVAudioFrameCount i = 0; i < frames; i++) {
            double s = ch0[i];
            sumSq += s * s;
        }
        float rms = (float)sqrt(sumSq / (double)frames);
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        NSTimeInterval elapsed = now - strongSelf.recordStartTime;

        if (elapsed > 0.15 && elapsed <= 0.38) {
            strongSelf.noiseFloorSum += rms;
            strongSelf.noiseFloorCount++;
        } else if (elapsed > 0.22) {
            float noiseFloor = (strongSelf.noiseFloorCount > 0) ? (strongSelf.noiseFloorSum / (float)strongSelf.noiseFloorCount) : 0.012f;
            float speechThresh = fmaxf(0.032f, fminf(0.10f, noiseFloor * 2.6f));
            if (rms > strongSelf.peakRms) strongSelf.peakRms = rms;
            if (rms > speechThresh) {
                strongSelf.hasDetectedSpeech = YES;
                strongSelf.lastSpeechTime = now;
            }
        }

        NSUInteger outCount = (frames + stride - 1) / stride;
        int16_t stackBuf[512];
        int16_t *dst = (outCount <= 512) ? stackBuf : (int16_t *)malloc(outCount * sizeof(int16_t));
        if (!dst) return;
        NSUInteger j = 0;
        for (AVAudioFrameCount i = 0; i < frames && j < outCount; i += stride) {
            float clamped = fmaxf(-1.0f, fminf(1.0f, ch0[i]));
            dst[j++] = (int16_t)(clamped * 32767.0f);
        }
        @synchronized (strongSelf.pcmLock) {
            if (strongSelf.pcmBuffer.length < 240 * 1024) {
                [strongSelf.pcmBuffer appendBytes:dst length:j * sizeof(int16_t)];
            }
        }
        if (dst != stackBuf) free(dst);
    }];

    [engine prepare];
    NSError *startErr = nil;
    if (![engine startAndReturnError:&startErr]) {
        LuxDaemonLog(@"VOICE", @"AVAudioEngine start error code=%ld retry=%ld: %@", (long)startErr.code, (long)self.sessionRetryCount, startErr.localizedDescription);
        [self stopAudioResources];
        if (self.sessionRetryCount < 2) {
            self.sessionRetryCount++;
            double waitSec = (self.sessionRetryCount == 1) ? 0.35 : 0.55;
            NSUInteger retryGen = self.sessionGeneration;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(waitSec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSelf && weakSelf.sessionGeneration == retryGen) {
                    [weakSelf startVoiceSessionIsRetry:YES isAutoFollowUp:weakSelf.isFollowUpTurn];
                }
            });
            return;
        }
        if (self.isFollowUpTurn) {
            self.isFollowUpTurn = NO;
            self.isInterpreterMode = NO;
            [self restoreAudioSessionAndEnd:YES];
            return;
        }
        [self publishStateMode:@"reply" status:cfg.assistantName detail:@"Không khởi động được Micro."];
        [self speakBilingualText:@"Không khởi động được micro." resumeMedia:YES reopenMic:NO];
        return;
    }

    self.isListening = YES;
    self.recordStartTime = [NSDate timeIntervalSinceReferenceDate];
    self.lastSpeechTime = self.recordStartTime;

    // Pre-warm TLS connection on SSE session while user speaks!
    NSURL *warmURL = [NSURL URLWithString:@"https://generativelanguage.googleapis.com/"];
    NSMutableURLRequest *warmReq = [NSMutableURLRequest requestWithURL:warmURL];
    warmReq.HTTPMethod = @"HEAD";
    warmReq.timeoutInterval = 3.0;
    [[self.sseSession dataTaskWithRequest:warmReq completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {}] resume];

    NSString *listenStatus = self.isInterpreterMode
        ? [NSString stringWithFormat:@"%@ AI · Phiên dịch Việt ↔ Trung", cfg.assistantName]
        : (self.isFollowUpTurn
            ? [NSString stringWithFormat:@"%@ AI · Đang nghe tiếp", cfg.assistantName]
            : [NSString stringWithFormat:@"%@ AI · Đang lắng nghe", cfg.assistantName]);
    NSString *listenDetail = self.isInterpreterMode
        ? @"Nói tiếng Việt hoặc tiếng Trung trực tiếp (im lặng để kết thúc)..."
        : (self.isFollowUpTurn
            ? @"Nói tiếp câu sau luôn, hoặc giữ im lặng 4 giây để kết thúc..."
            : @"Nói lệnh hoặc trò chuyện trực tiếp...");
    [self publishStateMode:@"listening" status:listenStatus detail:listenDetail];

    NSTimeInterval noSpeechTimeout = self.isFollowUpTurn ? 4.2 : 5.0;
    self.vadTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isListening) {
            [timer invalidate];
            return;
        }
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        NSTimeInterval elapsed = now - strongSelf.recordStartTime;

        NSUInteger curBytes = 0;
        @synchronized (strongSelf.pcmLock) { curBytes = strongSelf.pcmBuffer.length; }
        if (curBytes == 0 && elapsed >= 0.30 && !strongSelf.didRetryCarPlayEngine) {
            strongSelf.didRetryCarPlayEngine = YES;
            LuxDaemonLog(@"VOICE", @"0 bytes after 0.30s on CarPlay route -> rebuilding fresh AVAudioEngine");
            strongSelf.isListening = NO;
            [strongSelf stopAudioResources];
            [strongSelf startVoiceSessionIsRetry:YES isAutoFollowUp:strongSelf.isFollowUpTurn];
            return;
        }

        if (strongSelf.hasDetectedSpeech && (now - strongSelf.lastSpeechTime >= 0.38)) {
            [strongSelf finishRecordingAndSendToGemini];
        } else if (!strongSelf.hasDetectedSpeech && elapsed >= noSpeechTimeout) {
            [strongSelf finishRecordingAndSendToGemini];
        } else if (elapsed >= 11.0) {
            [strongSelf finishRecordingAndSendToGemini];
        }
    }];
}

- (void)cancelVoiceSession {
    [self stopAudioResources];
    self.isListening = NO;
    self.isProcessingAI = NO;
    self.isFollowUpTurn = NO;
    self.isInterpreterMode = NO;
    self.isRealtimeSpeechPipelineActive = NO;
    self.sessionGeneration++;
    if (self.activeGeminiTask) {
        [self.activeGeminiTask cancel];
        self.activeGeminiTask = nil;
    }
    self.shouldReopenMicAfterSpeech = NO;
    self.pendingUtterances = 0;
    self.ttsGeneration++;
    [self.onlineTTSQueue removeAllObjects];
    if (self.onlinePlayer.isPlaying) {
        [self.onlinePlayer stop];
        self.onlinePlayer = nil;
    }
    if (self.synthesizer.isSpeaking) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }
    [self restoreAudioSessionAndEnd:YES];
}

- (void)stopAudioResources {
    [self.vadTimer invalidate];
    self.vadTimer = nil;
    if (self.audioEngine) {
        if (self.audioEngine.isRunning) {
            [self.audioEngine stop];
        }
        [self.audioEngine.inputNode removeTapOnBus:0];
        self.audioEngine = nil;
    }
}

- (NSData *)buildWavFromPCM:(NSData *)pcm sampleRate:(uint32_t)sr {
    uint32_t dataSize = (uint32_t)pcm.length;
    uint32_t chunkSize = 36 + dataSize;
    uint32_t subchunk1Size = 16;
    uint16_t audioFormat = 1;
    uint16_t numChannels = 1;
    uint32_t byteRate = sr * 2;
    uint16_t blockAlign = 2;
    uint16_t bitsPerSample = 16;

    NSMutableData *wav = [NSMutableData dataWithCapacity:44 + dataSize];
    [wav appendBytes:"RIFF" length:4];
    [wav appendBytes:&chunkSize length:4];
    [wav appendBytes:"WAVEfmt " length:8];
    [wav appendBytes:&subchunk1Size length:4];
    [wav appendBytes:&audioFormat length:2];
    [wav appendBytes:&numChannels length:2];
    [wav appendBytes:&sr length:4];
    [wav appendBytes:&byteRate length:4];
    [wav appendBytes:&blockAlign length:2];
    [wav appendBytes:&bitsPerSample length:2];
    [wav appendBytes:"data" length:4];
    [wav appendBytes:&dataSize length:4];
    [wav appendData:pcm];
    return wav;
}

- (void)finishRecordingAndSendToGemini {
    if (!self.isListening) return;
    self.isListening = NO;
    [self stopAudioResources];

    NSData *pcmCopy = nil;
    @synchronized (self.pcmLock) {
        pcmCopy = [self.pcmBuffer copy];
        [self.pcmBuffer setLength:0];
    }

    LuxDaemonConfig *cfg = [LuxDaemonConfig loadCurrent];
    LuxDaemonLog(@"VOICE", @"Captured pcm=%lu bytes sr=%.0f speech=%d followUp=%d peakRms=%.4f",
                 (unsigned long)pcmCopy.length, self.capturedSampleRate, self.hasDetectedSpeech, self.isFollowUpTurn, self.peakRms);

    if (!self.hasDetectedSpeech || pcmCopy.length < 2000) {
        if (self.isFollowUpTurn) {
            // Silent graceful exit: user finished talking and stayed quiet -> close cleanly & resume music!
            LuxDaemonLog(@"VOICE", @"Follow-up turn ended in silence -> graceful exit & auto-resume music");
            self.isFollowUpTurn = NO;
            self.isInterpreterMode = NO;
            [self restoreAudioSessionAndEnd:YES];
            return;
        }
        AudioServicesPlaySystemSound(1114);
        NSString *msg = @"Em chưa nghe thấy giọng nói, hãy nói gần micro hơn nhé.";
        [self publishStateMode:@"reply" status:[NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName] detail:msg];
        [self speakBilingualText:msg resumeMedia:YES reopenMic:NO];
        return;
    }

    AudioServicesPlaySystemSound(1114);
    NSData *wav = [self buildWavFromPCM:pcmCopy sampleRate:(uint32_t)lround(self.capturedSampleRate)];
    NSString *b64 = [wav base64EncodedStringWithOptions:0];

    [self publishStateMode:@"reply"
                    status:[NSString stringWithFormat:@"%@ AI · Đang phản hồi", cfg.assistantName]
                    detail:@"..."];

    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - self.lastConversationTime > 900.0) { // Keep full multi-turn memory for 15 minutes
        [self.conversationHistory removeAllObjects];
    }

    self.isProcessingAI = YES;
    self.sawQuota429WithoutSearch = NO;
    NSArray<NSString *> *models = @[@"gemini-3.1-flash-lite-preview", @"gemini-3-flash-preview"];
    [self startGeminiSSEStreamWithModels:models
                                   index:0
                             audioBase64:b64
                              textPrompt:nil
                           presetUserMsg:nil
                           thinkingLevel:@"minimal"
                                  config:cfg
                              sessionGen:self.sessionGeneration];
}

#pragma mark - Real-Time SSE Streaming Gemini Client + Smart 2-Tier Brain

- (NSString *)buildSystemInstructionWithConfig:(LuxDaemonConfig *)cfg {
    NSDateFormatter *nowFmt = [[NSDateFormatter alloc] init];
    nowFmt.dateFormat = @"EEEE dd/MM/yyyy HH:mm";
    nowFmt.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    nowFmt.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Ho_Chi_Minh"];
    NSString *nowStr = [nowFmt stringFromDate:[NSDate date]];
    NSString *defaultNavName = (cfg.defaultNavApp == 1) ? @"VIETMAP" : @"GMAPS";

    if (self.isInterpreterMode) {
        return [NSString stringWithFormat:
            @"Bạn là %@, phiên dịch viên cabin song ngữ Việt - Trung giản thể thời gian thực trên xe của %@. KHÔNG dùng markdown (*, #). "
            @"Nếu người dùng nói tắt/dừng phiên dịch hoặc cảm ơn/xong rồi -> chỉ xuất: [ACTION:INTERPRETER:OFF]. "
            @"Nếu không có lời nói rõ -> chỉ xuất: [ACTION:SILENCE]. "
            @"Còn lại: Bắt đầu bằng [Q:<câu gốc nghe được>] rồi dịch TRỰC TIẾP luôn (không thêm lời dẫn rườm rà): "
            @"- Nghe tiếng Việt -> dịch sang chữ Hán giản thể chuẩn tự nhiên (ưu tiên thuật ngữ nhà máy điện tử, ESD S20.20, chất lượng, thu mua PR, Lean pipe 精益管). "
            @"- Nghe tiếng Trung -> dịch sang tiếng Việt tự nhiên, chuẩn xác.",
            cfg.assistantName, cfg.userTitle];
    }

    NSMutableString *sys = [NSMutableString stringWithFormat:
        @"Bạn là %@, trợ lý AI thời gian thực thông minh, sắc sảo và thân thiết trên xe VinFast Lux A tại Việt Nam (hiện tại: %@ GMT+7). Xưng 'em', gọi chủ nhân là '%@'. KHÔNG dùng ký tự markdown (*, #, `). "
        @"PHÂN LOẠI CHÍNH XÁC YÊU CẦU: "
        @"(A) LỆNH HÀNH ĐỘNG & CÔNG CỤ THỜI GIAN THỰC — CHỈ XUẤT DUY NHẤT 1 THẺ [ACTION:...], KHÔNG VIẾT THÊM CHỮ NÀO: "
        @"1) Chỉ đường Google Maps: [ACTION:GMAPS:<địa điểm>]. VietMap: [ACTION:VIETMAP:<địa điểm>]. Mặc định: %@. "
        @"2) Mở YouTube hoặc phát nhạc YouTube (nếu nói 'mở nhạc anh hay nghe' hãy lấy từ Gu nhạc bên dưới): [ACTION:YOUTUBE:<tên bài/thể loại>]. "
        @"3) App nhạc khác (spotify/zingmp3/music/nhaccuatui): [ACTION:APP:<app>:<từ khóa>]. Mặc định: %@. "
        @"4) Điều khiển nhạc: dừng->[ACTION:MEDIA:PAUSE], phát tiếp->[ACTION:MEDIA:PLAY], bài trước->[ACTION:MEDIA:PREV], qua bài->[ACTION:MEDIA:NEXT]. "
        @"5) CHỈ khi nói rõ 'full màn / toàn màn hình <app>': [ACTION:FULLSCREEN:YOUTUBE|GMAPS|VIETMAP]. Về màn hình chính: [ACTION:DASHBOARD]. Đổi chỗ 2 bản đồ: [ACTION:SWAP]. "
        @"6) Thời tiết: [ACTION:WEATHER:<tỉnh/thành, mặc định Hà Nội>]. "
        @"7) Tin tức nóng hôm nay / điểm báo: [ACTION:NEWS:<chủ đề: moi-nhat|kinh-doanh|the-gioi|oto|khoa-hoc>]. "
        @"8) Tỷ giá ngoại tệ hôm nay (Nhân dân tệ CNY, USD, JPY, EUR...): [ACTION:FX:<mã tiền, mặc định CNY,USD>]. "
        @"9) Mọi câu hỏi cần dữ liệu THỰC TẾ MỚI NHẤT trên Internet/Việt Nam (giá vàng, giá xăng, mức phạt giao thông mới, sự kiện thời sự, giá cả, tra cứu web bất kỳ): [ACTION:WEB:<truy vấn tìm kiếm ngắn gọn kèm lời hỏi của người dùng>]. "
        @"10) Câu hỏi phức tạp cần SUY LUẬN SÂU / tính toán / so sánh / tư vấn kỹ thuật chuyên sâu hoặc khi người dùng nói 'phân tích kỹ / giải thích chi tiết': [ACTION:DEEP:<toàn văn câu hỏi của người dùng>]. "
        @"11) Yêu cầu ghi nhớ / ghi chú lâu dài ('nhớ giúp anh...', 'ghi chú...'): [ACTION:REMEMBER:<nội dung cần nhớ>]. Xóa ghi chú: [ACTION:FORGET:<từ khóa hoặc ALL>]. "
        @"12) Yêu cầu soạn/lưu nháp email hoặc đơn PR tiếng Trung/công việc: [ACTION:DRAFT:<bản nháp hoàn chỉnh lịch sự>]. "
        @"13) Bật chế độ phiên dịch liên tục Việt-Trung: [ACTION:INTERPRETER:ON]. "
        @"14) Khi người dùng nói kết thúc trò chuyện ('cảm ơn em', 'thôi nhé', 'ok rồi', 'tạm biệt', 'đủ rồi'): [ACTION:END_CHAT:Dạ vâng, cần gì %@ cứ gọi em nhé!]. "
        @"15) Nếu băng thu chỉ có tiếng ồn xe không có lời nói người: [ACTION:SILENCE]. "
        @"(B) TRÒ CHUYỆN, HỎI ĐÁP, TƯ VẤN, DỊCH THUẬT TRỰC TIẾP: "
        @"- BẮT BUỘC mở đầu bằng [Q:<ghi lại ngắn gọn câu người dùng vừa nói>] rồi viết ngay câu trả lời tự nhiên phía sau! "
        @"- Phong cách khi đang lái xe: thông minh, đi thẳng trọng tâm, có chiều sâu thực tế, trả lời sắc gọn 2-3 câu (~10-15 giây đọc) tự nhiên như người đồng hành thật để đối đáp qua lại nhanh; chỉ khi chủ nhân yêu cầu phân tích kỹ/chi tiết mới trả lời 4-6 câu. "
        @"- Dịch Việt<->Trung lẻ: trả thẳng câu dịch chữ Hán giản thể hoặc tiếng Việt chuẩn xác.",
        cfg.assistantName, nowStr, cfg.userTitle, defaultNavName, cfg.defaultMusicApp, cfg.userTitle];

    if (cfg.customPersonaPrompt.length > 0) {
        [sys appendFormat:@" Hồ sơ & yêu cầu riêng: %@.", cfg.customPersonaPrompt];
    } else {
        [sys appendString:@" Hồ sơ chủ nhân: Kỹ sư cấp cao phụ trách ESD (ANSI/ESD S20.20), mua sắm thiết bị/vật tư sản xuất & cải tiến Lean pipe (精益管), thành thạo tiếng Trung giản thể làm việc với nhà cung cấp & thu mua."];
    }
    if (cfg.homeAddress.length > 0) [sys appendFormat:@" Nhà riêng: %@.", cfg.homeAddress];
    if (cfg.workAddress.length > 0) [sys appendFormat:@" Công ty: %@.", cfg.workAddress];
    if (cfg.favoritePlaces.length > 0) [sys appendFormat:@" Địa điểm quen: %@.", cfg.favoritePlaces];
    [sys appendString:LuxBuildMemoryPromptSnippet()];
    return sys;
}

- (void)startGeminiSSEStreamWithModels:(NSArray<NSString *> *)models
                                 index:(NSInteger)idx
                           audioBase64:(nullable NSString *)b64
                            textPrompt:(nullable NSString *)textPrompt
                         presetUserMsg:(nullable NSString *)presetUserMsg
                         thinkingLevel:(NSString *)thinkingLevel
                                config:(LuxDaemonConfig *)cfg
                            sessionGen:(NSUInteger)sGen {
    if (self.sessionGeneration != sGen) return;
    if (idx >= (NSInteger)models.count) {
        self.isProcessingAI = NO;
        self.activeGeminiTask = nil;
        NSString *err = self.sawQuota429WithoutSearch
            ? @"Tài khoản Gemini API Key đã hết hạn mức miễn phí hôm nay, anh kiểm tra lại Key nhé."
            : @"Em chưa kết nối được máy chủ Gemini, anh kiểm tra mạng rồi thử lại nhé.";
        [self publishStateMode:@"reply" status:[NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName] detail:err];
        [self speakBilingualText:err resumeMedia:YES reopenMic:NO];
        return;
    }

    self.activeModelsChain = models;
    self.activeModelIndex = idx;
    self.activeAudioBase64 = b64;
    self.activeTextOverridePrompt = textPrompt;
    self.presetUserTranscript = presetUserMsg;
    self.activeThinkingLevel = thinkingLevel ?: @"minimal";
    self.activeConfig = cfg;
    self.activeStreamSessionGen = sGen;

    [self.sseRawBuffer setLength:0];
    [self.sseErrorBody setLength:0];
    self.sseHTTPStatus = 0;
    [self.streamedFullText setString:@""];
    self.extractedUserTranscript = presetUserMsg;
    self.visibleStartOffset = 0;
    self.streamSpokenOffset = 0;
    self.streamHeaderResolved = (textPrompt != nil);
    self.streamIsActionTag = NO;
    self.isRealtimeSpeechPipelineActive = NO;
    self.lastStreamUIPublishTime = 0;

    NSString *model = models[(NSUInteger)idx];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://generativelanguage.googleapis.com/v1beta/models/%@:streamGenerateContent?alt=sse", model]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = (idx == 0) ? 9.0 : 14.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:cfg.geminiAPIKey forHTTPHeaderField:@"x-goog-api-key"];

    NSString *sysText = (textPrompt != nil)
        ? [NSString stringWithFormat:
            @"Bạn là %@, trợ lý AI thông minh, tư duy sâu sắc đang trò chuyện trực tiếp theo thời gian thực với %@ trên xe VinFast Lux A. Xưng 'em', gọi '%@'. KHÔNG dùng markdown (*, #, `), KHÔNG dùng thẻ [ACTION:...] hay [Q:...]. "
            @"Hãy trả lời trực tiếp, chuẩn xác, sắc sảo, dễ nghe qua giọng nói (2-4 câu súc tích trừ khi được yêu cầu phân tích chi tiết thì 4-6 câu).%@",
            cfg.assistantName, cfg.userTitle, cfg.userTitle, LuxBuildMemoryPromptSnippet()]
        : [self buildSystemInstructionWithConfig:cfg];

    NSMutableArray *contents = [NSMutableArray arrayWithArray:self.conversationHistory];
    if (textPrompt.length > 0) {
        [contents addObject:@{
            @"role": @"user",
            @"parts": @[ @{ @"text": textPrompt } ]
        }];
    } else {
        [contents addObject:@{
            @"role": @"user",
            @"parts": @[
                @{ @"inline_data": @{ @"mime_type": @"audio/wav", @"data": b64 ?: @"" } },
                @{ @"text": @"Nghe kỹ lời nói và phản hồi đúng quy tắc ngay." }
            ]
        }];
    }

    NSMutableDictionary *genCfg = [@{ @"maxOutputTokens": @800, @"temperature": @0.55 } mutableCopy];
    if ([model containsString:@"gemini-3"]) {
        genCfg[@"thinkingConfig"] = @{ @"thinkingLevel": self.activeThinkingLevel };
    }

    NSDictionary *payload = @{
        @"system_instruction": @{ @"parts": @[@{ @"text": sysText }] },
        @"contents": contents,
        @"generationConfig": genCfg
    };
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];

    LuxDaemonLog(@"AI-SSE", @"STREAM %@ think=%@ mode=%@ history=%lu",
                 model, self.activeThinkingLevel, textPrompt ? @"text" : @"audio", (unsigned long)self.conversationHistory.count);
    NSURLSessionDataTask *task = [self.sseSession dataTaskWithRequest:req];
    self.activeGeminiTask = task;
    [task resume];
}

#pragma mark - NSURLSessionDataDelegate (Real-Time Token & Sentence Streaming)

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    if (dataTask == self.activeGeminiTask && [response isKindOfClass:[NSHTTPURLResponse class]]) {
        self.sseHTTPStatus = [(NSHTTPURLResponse *)response statusCode];
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    if (dataTask != self.activeGeminiTask || self.sessionGeneration != self.activeStreamSessionGen) return;
    if (self.sseHTTPStatus >= 400) {
        if (self.sseErrorBody.length < 2048) {
            [self.sseErrorBody appendData:data];
        }
        return;
    }

    [self.sseRawBuffer appendData:data];
    const uint8_t *bytes = (const uint8_t *)self.sseRawBuffer.bytes;
    NSUInteger len = self.sseRawBuffer.length;
    NSUInteger lineStart = 0;

    for (NSUInteger i = 0; i < len; i++) {
        if (bytes[i] == '\n') {
            NSUInteger lineLen = i - lineStart;
            if (lineLen > 0 && bytes[lineStart + lineLen - 1] == '\r') {
                lineLen--;
            }
            if (lineLen > 5) {
                NSString *line = [[NSString alloc] initWithBytes:(bytes + lineStart) length:lineLen encoding:NSUTF8StringEncoding];
                if ([line hasPrefix:@"data:"]) {
                    NSString *jsonPart = [[line substringFromIndex:5] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    if (jsonPart.length > 0 && ![jsonPart isEqualToString:@"[DONE]"]) {
                        [self ingestSSEJSONPayload:jsonPart];
                    }
                }
            }
            lineStart = i + 1;
        }
    }
    if (lineStart > 0) {
        [self.sseRawBuffer replaceBytesInRange:NSMakeRange(0, lineStart) withBytes:NULL length:0];
    }
}

- (void)ingestSSEJSONPayload:(NSString *)jsonStr {
    NSData *d = [jsonStr dataUsingEncoding:NSUTF8StringEncoding];
    if (!d) return;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return;
    NSArray *cands = [json[@"candidates"] isKindOfClass:[NSArray class]] ? json[@"candidates"] : nil;
    NSArray *parts = cands.firstObject[@"content"][@"parts"];
    if (![parts isKindOfClass:[NSArray class]]) return;

    NSMutableString *delta = [NSMutableString string];
    for (NSDictionary *p in parts) {
        if ([p[@"thought"] boolValue]) continue;
        if ([p[@"text"] isKindOfClass:[NSString class]]) {
            [delta appendString:p[@"text"]];
        }
    }
    if (delta.length == 0) return;

    NSString *cleanDelta = [[delta stringByReplacingOccurrencesOfString:@"*" withString:@""] stringByReplacingOccurrencesOfString:@"#" withString:@""];
    cleanDelta = [cleanDelta stringByReplacingOccurrencesOfString:@"`" withString:@""];
    [self.streamedFullText appendString:cleanDelta];
    [self processIncrementalStreamBufferIsFinal:NO];
}

- (void)processIncrementalStreamBufferIsFinal:(BOOL)isFinal {
    NSString *full = self.streamedFullText;
    if (full.length == 0) return;

    if (!self.streamHeaderResolved) {
        NSString *lead = [full stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([lead hasPrefix:@"[ACTION:"] || [full rangeOfString:@"[ACTION:"].location != NSNotFound) {
            self.streamHeaderResolved = YES;
            self.streamIsActionTag = YES;
            return;
        }
        if ([lead hasPrefix:@"[REOPEN]"]) {
            NSRange r = [full rangeOfString:@"[REOPEN]"];
            self.visibleStartOffset = NSMaxRange(r);
            self.streamSpokenOffset = self.visibleStartOffset;
            self.streamHeaderResolved = YES;
        } else if ([lead hasPrefix:@"[Q:"]) {
            NSRange qStart = [full rangeOfString:@"[Q:"];
            NSUInteger bodyPos = NSMaxRange(qStart);
            NSRange qEnd = [full rangeOfString:@"]" options:0 range:NSMakeRange(bodyPos, full.length - bodyPos)];
            if (qEnd.location == NSNotFound) {
                if (!isFinal && full.length < 240) {
                    return; // Wait a few ms for closing ']' of user transcript
                }
                self.streamHeaderResolved = YES;
                self.visibleStartOffset = 0;
                self.streamSpokenOffset = 0;
            } else {
                self.extractedUserTranscript = [[full substringWithRange:NSMakeRange(bodyPos, qEnd.location - bodyPos)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                self.visibleStartOffset = NSMaxRange(qEnd);
                while (self.visibleStartOffset < full.length &&
                       [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[full characterAtIndex:self.visibleStartOffset]]) {
                    self.visibleStartOffset++;
                }
                self.streamSpokenOffset = self.visibleStartOffset;
                self.streamHeaderResolved = YES;
            }
        } else if ([lead hasPrefix:@"["] && !isFinal && lead.length < 12) {
            return; // Still determining whether prefix is [ACTION: or [Q:
        } else {
            self.streamHeaderResolved = YES;
            self.visibleStartOffset = 0;
            self.streamSpokenOffset = 0;
        }
    }

    if (self.streamIsActionTag) return;
    if ([full rangeOfString:@"[ACTION:"].location != NSNotFound && !self.isRealtimeSpeechPipelineActive) {
        self.streamIsActionTag = YES;
        return;
    }

    if (self.visibleStartOffset > full.length) return;
    NSString *visible = [[full substringFromIndex:self.visibleStartOffset] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (visible.length > 0) {
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        if (isFinal || (now - self.lastStreamUIPublishTime >= 0.18)) {
            self.lastStreamUIPublishTime = now;
            NSString *status = [NSString stringWithFormat:@"%@ AI · Đang trò chuyện", self.activeConfig.assistantName ?: @"VinFast"];
            [self publishStateMode:@"reply" status:status detail:visible];
        }
    }

    // Stream sentences directly into pre-fetched TTS pipeline as soon as punctuation arrives!
    while (self.streamSpokenOffset < full.length) {
        NSUInteger remLen = full.length - self.streamSpokenOffset;
        NSRange remRange = NSMakeRange(self.streamSpokenOffset, remLen);
        NSRange punct = [full rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@".!?;\n"] options:0 range:remRange];

        NSUInteger cutEnd = NSNotFound;
        if (punct.location != NSNotFound && (NSMaxRange(punct) - self.streamSpokenOffset) >= 12) {
            cutEnd = NSMaxRange(punct);
        } else if (!self.isRealtimeSpeechPipelineActive && remLen >= 58) {
            // Ultra-low TTFA: if first sentence is long, speak first clause at comma/space >= 45 chars!
            NSRange comma = [full rangeOfString:@", " options:0 range:NSMakeRange(self.streamSpokenOffset + 32, remLen - 32)];
            if (comma.location != NSNotFound) {
                cutEnd = NSMaxRange(comma);
            }
        }

        if (cutEnd == NSNotFound) {
            if (isFinal) {
                cutEnd = full.length;
            } else {
                break;
            }
        }

        NSString *piece = [[full substringWithRange:NSMakeRange(self.streamSpokenOffset, cutEnd - self.streamSpokenOffset)]
                           stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        self.streamSpokenOffset = cutEnd;
        if (piece.length > 0) {
            [self enqueueRealtimeConversationalSpeechPiece:piece config:self.activeConfig];
        }
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (task != self.activeGeminiTask || self.sessionGeneration != self.activeStreamSessionGen) return;
    if (error && error.code == NSURLErrorCancelled) return;

    // Flush any trailing line without newline in sseRawBuffer
    if (!error && self.sseHTTPStatus >= 200 && self.sseHTTPStatus < 300 && self.sseRawBuffer.length > 5) {
        NSString *tailLine = [[[NSString alloc] initWithData:self.sseRawBuffer encoding:NSUTF8StringEncoding]
                              stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        [self.sseRawBuffer setLength:0];
        if ([tailLine hasPrefix:@"data:"]) {
            NSString *jsonPart = [[tailLine substringFromIndex:5] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (jsonPart.length > 0 && ![jsonPart isEqualToString:@"[DONE]"]) {
                [self ingestSSEJSONPayload:jsonPart];
            }
        }
    }

    LuxDaemonConfig *cfg = self.activeConfig ?: [LuxDaemonConfig loadCurrent];
    NSString *model = self.activeModelsChain[(NSUInteger)self.activeModelIndex];

    if (error || self.sseHTTPStatus < 200 || self.sseHTTPStatus >= 300) {
        NSString *errBody = [[NSString alloc] initWithData:self.sseErrorBody encoding:NSUTF8StringEncoding] ?: @"";
        LuxDaemonLog(@"AI-SSE", @"%@ failed status=%ld err=%@ body=%@",
                     model, (long)self.sseHTTPStatus, error.localizedDescription ?: @"",
                     [errBody substringToIndex:MIN(errBody.length, 160)]);
        if (self.sseHTTPStatus == 401 || self.sseHTTPStatus == 403) {
            self.isProcessingAI = NO;
            self.activeGeminiTask = nil;
            NSString *m = @"Mã Gemini API Key chưa đúng, anh kiểm tra lại trong Cài đặt nhé.";
            [self publishStateMode:@"reply" status:[NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName] detail:m];
            [self speakBilingualText:m resumeMedia:YES reopenMic:NO];
            return;
        }
        if (self.sseHTTPStatus == 429) {
            self.sawQuota429WithoutSearch = YES;
        }
        [self startGeminiSSEStreamWithModels:self.activeModelsChain
                                       index:self.activeModelIndex + 1
                                 audioBase64:self.activeAudioBase64
                                  textPrompt:self.activeTextOverridePrompt
                               presetUserMsg:self.presetUserTranscript
                               thinkingLevel:self.activeThinkingLevel
                                      config:cfg
                                  sessionGen:self.activeStreamSessionGen];
        return;
    }

    [self processIncrementalStreamBufferIsFinal:YES];
    NSString *fullReply = [self.streamedFullText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.isProcessingAI = NO;
    self.activeGeminiTask = nil;

    if (fullReply.length == 0) {
        [self startGeminiSSEStreamWithModels:self.activeModelsChain
                                       index:self.activeModelIndex + 1
                                 audioBase64:self.activeAudioBase64
                                  textPrompt:self.activeTextOverridePrompt
                               presetUserMsg:self.presetUserTranscript
                               thinkingLevel:self.activeThinkingLevel
                                      config:cfg
                                  sessionGen:self.activeStreamSessionGen];
        return;
    }

    if (self.streamIsActionTag || [fullReply rangeOfString:@"[ACTION:"].location != NSNotFound) {
        LuxDaemonLog(@"AI-SSE", @"Stream Action Tag: %@", fullReply);
        [self dispatchGeminiReply:fullReply config:cfg];
        return;
    }

    NSString *visibleReply = (self.visibleStartOffset <= self.streamedFullText.length)
        ? [[self.streamedFullText substringFromIndex:self.visibleStartOffset] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : fullReply;
    NSString *userSaid = self.extractedUserTranscript.length > 0 ? self.extractedUserTranscript : @"(Lời nói trực tiếp của chủ nhân)";
    [self appendConversationTurnUser:userSaid modelReply:visibleReply];
    LuxDaemonLog(@"AI-SSE", @"Stream Conversation OK (user='%@'): %@", userSaid, visibleReply);

    if (!self.isRealtimeSpeechPipelineActive) {
        // Short reply that hadn't triggered incremental speech yet -> speak now & auto-reopen Mic!
        [self speakBilingualText:visibleReply resumeMedia:NO reopenMic:YES];
    } else {
        // Refresh safety timer & check if early chunks already finished playing right as stream ended
        [self refreshSpeechSafetyTimerForRemainingQueue];
        if (!self.onlinePlayer.isPlaying && self.onlineTTSQueue.count == 0 && !self.synthesizer.isSpeaking && self.pendingUtterances <= 0) {
            [self finishSpeechCycle];
        }
    }
}

- (void)appendConversationTurnUser:(NSString *)userText modelReply:(NSString *)modelText {
    if (modelText.length == 0) return;
    [self.conversationHistory addObject:@{ @"role": @"user", @"parts": @[@{ @"text": userText.length > 0 ? userText : @"..." }] }];
    [self.conversationHistory addObject:@{ @"role": @"model", @"parts": @[@{ @"text": modelText }] }];
    if (self.conversationHistory.count > 20) {
        [self.conversationHistory removeObjectsInRange:NSMakeRange(0, self.conversationHistory.count - 20)];
    }
    self.lastConversationTime = [[NSDate date] timeIntervalSince1970];
}

#pragma mark - Action Dispatcher & Real-Time World Tools (Weather, News, FX, Live Web, Memory, Deep Brain)

- (NSString *)urlEncode:(NSString *)s {
    return [s stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: s;
}

- (void)openNavigationTo:(NSString *)destination forceApp:(NSInteger)appChoice spoken:(NSString *)spoken config:(LuxDaemonConfig *)cfg {
    self.isFollowUpTurn = NO;
    self.isInterpreterMode = NO;
    NSInteger target = (appChoice == -1) ? cfg.defaultNavApp : appChoice;
    NSString *cleanDest = [destination stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    for (NSString *prefix in @[@"đường đến ", @"đường tới ", @"chỉ đường đến ", @"chỉ đường tới ", @"đến ", @"tới ", @"đi "]) {
        if ([[cleanDest lowercaseString] hasPrefix:prefix] && cleanDest.length > prefix.length) {
            cleanDest = [[cleanDest substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            break;
        }
    }
    NSString *enc = [self urlEncode:cleanDest];
    if (target == 1) {
        LuxDaemonPostDarwin(kDarwinPromoteVM);
        [self executeSpringBoardURL:[NSString stringWithFormat:@"vietmaplive://search?q=%@", enc] bundleID:@"vn.vietmap.live"];
    } else {
        LuxDaemonPostDarwin(kDarwinPromoteGM);
        [self executeSpringBoardURL:[NSString stringWithFormat:@"comgooglemaps://?daddr=%@&directionsmode=driving&navigate=yes", enc] bundleID:@"com.google.Maps"];
    }
    NSString *replyStatus = [NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName];
    NSString *say = cleanDest.length > 0
        ? [NSString stringWithFormat:@"Em đã chỉ đường đến %@ rồi ạ.", cleanDest]
        : @"Em đã mở chỉ đường rồi ạ.";
    [self appendConversationTurnUser:[NSString stringWithFormat:@"Chỉ đường đến %@", cleanDest] modelReply:say];
    [self publishStateMode:@"reply" status:replyStatus detail:say];
    [self speakBilingualText:say resumeMedia:YES reopenMic:NO];
}

- (void)resolveAndPlayYouTubeQuery:(NSString *)query spoken:(NSString *)spoken config:(LuxDaemonConfig *)cfg {
    self.isFollowUpTurn = NO;
    self.isInterpreterMode = NO;
    NSString *cleanQuery = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    if (cleanQuery.length > 0) {
        LuxRecordMusicPreference(cleanQuery);
    }
    NSString *q = [self urlEncode:cleanQuery];
    NSString *fallbackURL = q.length > 0 ? [NSString stringWithFormat:@"youtube://results?search_query=%@", q] : @"youtube://";
    NSString *replyStatus = [NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName];
    NSString *say = LuxFormatMusicConfirm(cleanQuery, @"YouTube");
    [self appendConversationTurnUser:[NSString stringWithFormat:@"Mở nhạc %@", cleanQuery] modelReply:say];
    [self publishStateMode:@"reply" status:replyStatus detail:say];
    [self speakBilingualText:say resumeMedia:NO reopenMic:NO];

    if (cleanQuery.length == 0) {
        [self executeSpringBoardURL:@"youtube://" bundleID:@"com.google.ios.youtube" openFullscreenOnCarPlay:NO];
        return;
    }

    NSURL *searchURL = [NSURL URLWithString:@"https://www.youtube.com/youtubei/v1/search?prettyPrint=false"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:searchURL];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 2.5;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *ytBody = @{
        @"context": @{
            @"client": @{
                @"clientName": @"WEB",
                @"clientVersion": @"2.20240416.01.00",
                @"hl": @"vi",
                @"gl": @"VN"
            }
        },
        @"params": @"EgIQAQ==",
        @"query": cleanQuery
    };
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:ytBody options:0 error:nil];

    __weak typeof(self) weakSelf = self;
    [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *videoId = nil;
        NSString *jsonStr = nil;
        if (data.length > 0 && !err) {
            jsonStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (jsonStr.length > 0) {
                NSRegularExpression *rxFull = [NSRegularExpression regularExpressionWithPattern:@"\"videoRenderer\":\\{\"videoId\":\"([A-Za-z0-9_\\-]{11})\"" options:0 error:nil];
                NSTextCheckingResult *m = [rxFull firstMatchInString:jsonStr options:0 range:NSMakeRange(0, MIN(jsonStr.length, 450000))];
                if (!m) {
                    NSRegularExpression *rxAny = [NSRegularExpression regularExpressionWithPattern:@"\"videoId\":\"([A-Za-z0-9_\\-]{11})\"" options:0 error:nil];
                    m = [rxAny firstMatchInString:jsonStr options:0 range:NSMakeRange(0, MIN(jsonStr.length, 350000))];
                }
                if (m && m.numberOfRanges > 1) {
                    videoId = [jsonStr substringWithRange:[m rangeAtIndex:1]];
                }
            }
        }
        NSString *targetURL = videoId.length == 11
            ? [NSString stringWithFormat:@"youtube://watch?v=%@", videoId]
            : fallbackURL;
        LuxDaemonLog(@"YOUTUBE", @"Innertube WEB query='%@' bytes=%lu -> videoId='%@' url='%@'", cleanQuery, (unsigned long)data.length, videoId ?: @"none", targetURL);
        dispatch_async(dispatch_get_main_queue(), ^{
            [strongSelf executeSpringBoardURL:targetURL bundleID:@"com.google.ios.youtube"];
        });
    }] resume];
}

- (void)openMusicApp:(NSString *)appName query:(NSString *)query spoken:(NSString *)spoken config:(LuxDaemonConfig *)cfg {
    self.isFollowUpTurn = NO;
    self.isInterpreterMode = NO;
    NSString *app = appName.length > 0 ? [appName lowercaseString] : cfg.defaultMusicApp;
    if ([app isEqualToString:@"youtube"]) {
        [self resolveAndPlayYouTubeQuery:query spoken:spoken config:cfg];
        return;
    }
    NSString *q = [self urlEncode:(query ?: @"")];
    NSString *urlStr = @"youtube://";
    NSString *bid = @"com.google.ios.youtube";
    if ([app isEqualToString:@"spotify"]) {
        urlStr = q.length > 0 ? [NSString stringWithFormat:@"spotify:search:%@", q] : @"spotify://";
        bid = @"com.spotify.client";
    } else if ([app isEqualToString:@"zingmp3"] || [app isEqualToString:@"zing"]) {
        urlStr = @"zingmp3://";
        bid = @"vn.com.vng.zingmp3";
    } else if ([app isEqualToString:@"music"] || [app isEqualToString:@"apple music"]) {
        urlStr = @"music://";
        bid = @"com.apple.Music";
    } else if ([app isEqualToString:@"nhaccuatui"]) {
        urlStr = @"nhaccuatui://";
        bid = @"com.nct.nhaccuatui";
    }
    [self executeSpringBoardURL:urlStr bundleID:bid];
    NSString *replyStatus = [NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName];
    NSString *say = LuxFormatMusicConfirm(query, app);
    [self publishStateMode:@"reply" status:replyStatus detail:say];
    [self speakBilingualText:say resumeMedia:NO reopenMic:NO];
}

- (NSString *)weatherCodeToVietnamese:(NSInteger)code {
    if (code == 0) return @"trời nắng quang";
    if (code == 1 || code == 2) return @"ít mây, có nắng nhẹ";
    if (code == 3) return @"nhiều mây";
    if (code == 45 || code == 48) return @"có sương mù";
    if (code >= 51 && code <= 57) return @"có mưa phùn nhẹ";
    if (code >= 61 && code <= 63) return @"có mưa nhẹ";
    if (code >= 65 && code <= 67) return @"có mưa vừa đến to";
    if (code >= 80 && code <= 82) return @"có mưa rào";
    if (code >= 95) return @"có mưa dông";
    return @"trời có mây";
}

- (void)fetchForecastForCityName:(NSString *)displayCity lat:(double)lat lon:(double)lon config:(LuxDaemonConfig *)cfg sessionGen:(NSUInteger)sGen {
    NSString *urlStr = [NSString stringWithFormat:
        @"https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=Asia%%2FBangkok&forecast_days=3",
        lat, lon];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.timeoutInterval = 3.5;
    __weak typeof(self) weakSelf = self;
    [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *reply = nil;
        if (!err && data.length > 0) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSDictionary *daily = [json[@"daily"] isKindOfClass:[NSDictionary class]] ? json[@"daily"] : nil;
            NSArray *codes = [daily[@"weather_code"] isKindOfClass:[NSArray class]] ? daily[@"weather_code"] : nil;
            NSArray *tmax = [daily[@"temperature_2m_max"] isKindOfClass:[NSArray class]] ? daily[@"temperature_2m_max"] : nil;
            NSArray *tmin = [daily[@"temperature_2m_min"] isKindOfClass:[NSArray class]] ? daily[@"temperature_2m_min"] : nil;
            if (codes.count >= 3 && tmax.count >= 3 && tmin.count >= 3) {
                reply = [NSString stringWithFormat:
                    @"Thời tiết %@ 3 ngày tới: Hôm nay %ld đến %ld độ, %@. Ngày mai %ld đến %ld độ, %@. Ngày kia %ld đến %ld độ, %@ ạ.",
                    displayCity,
                    (long)lround([tmin[0] doubleValue]), (long)lround([tmax[0] doubleValue]), [strongSelf weatherCodeToVietnamese:[codes[0] integerValue]],
                    (long)lround([tmin[1] doubleValue]), (long)lround([tmax[1] doubleValue]), [strongSelf weatherCodeToVietnamese:[codes[1] integerValue]],
                    (long)lround([tmin[2] doubleValue]), (long)lround([tmax[2] doubleValue]), [strongSelf weatherCodeToVietnamese:[codes[2] integerValue]]];
            }
        }
        if (reply.length == 0) {
            reply = [NSString stringWithFormat:@"Em chưa tải được dữ liệu thời tiết %@, anh thử lại sau nhé.", displayCity];
        }
        LuxDaemonLog(@"WEATHER", @"%@", reply);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (strongSelf.sessionGeneration != sGen) return;
            [strongSelf appendConversationTurnUser:[NSString stringWithFormat:@"Thời tiết %@", displayCity] modelReply:reply];
            NSString *replyStatus = [NSString stringWithFormat:@"%@ AI · Đang trò chuyện", cfg.assistantName];
            [strongSelf publishStateMode:@"reply" status:replyStatus detail:reply];
            [strongSelf speakBilingualText:reply resumeMedia:NO reopenMic:YES];
        });
    }] resume];
}

- (void)fetchAndSpeakWeatherForCity:(NSString *)city config:(LuxDaemonConfig *)cfg {
    NSUInteger sGen = self.sessionGeneration;
    NSString *cleanCity = [city stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    if (cleanCity.length == 0) cleanCity = @"Hà Nội";
    NSString *lower = [cleanCity lowercaseString];
    if ([lower isEqualToString:@"hà nội"] || [lower isEqualToString:@"ha noi"] || [lower isEqualToString:@"hanoi"]) {
        [self fetchForecastForCityName:@"Hà Nội" lat:21.0285 lon:105.8542 config:cfg sessionGen:sGen];
        return;
    }
    NSString *geoURL = [NSString stringWithFormat:@"https://geocoding-api.open-meteo.com/v1/search?name=%@&count=1&language=vi&format=json", [self urlEncode:cleanCity]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:geoURL]];
    req.timeoutInterval = 3.0;
    __weak typeof(self) weakSelf = self;
    [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        double lat = 21.0285, lon = 105.8542;
        NSString *resolvedName = cleanCity;
        if (!err && data.length > 0) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *results = [json[@"results"] isKindOfClass:[NSArray class]] ? json[@"results"] : nil;
            NSDictionary *first = [results.firstObject isKindOfClass:[NSDictionary class]] ? results.firstObject : nil;
            if (first[@"latitude"] && first[@"longitude"]) {
                lat = [first[@"latitude"] doubleValue];
                lon = [first[@"longitude"] doubleValue];
                if ([first[@"name"] isKindOfClass:[NSString class]]) resolvedName = first[@"name"];
            }
        }
        [strongSelf fetchForecastForCityName:resolvedName lat:lat lon:lon config:cfg sessionGen:sGen];
    }] resume];
}

- (void)fetchAndSpeakNewsForTopic:(NSString *)topic config:(LuxDaemonConfig *)cfg {
    NSUInteger sGen = self.sessionGeneration;
    NSString *lower = [[topic ?: @"" lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *feed = @"https://vnexpress.net/rss/tin-moi-nhat.rss";
    NSString *topicLabel = @"mới nhất hôm nay";
    if ([lower containsString:@"kinh"] || [lower containsString:@"tài chính"]) {
        feed = @"https://vnexpress.net/rss/kinh-doanh.rss";
        topicLabel = @"kinh doanh";
    } else if ([lower containsString:@"thế giới"] || [lower containsString:@"the gioi"] || [lower containsString:@"quốc tế"]) {
        feed = @"https://vnexpress.net/rss/the-gioi.rss";
        topicLabel = @"thế giới";
    } else if ([lower containsString:@"oto"] || [lower containsString:@"xe"]) {
        feed = @"https://vnexpress.net/rss/oto-xe-may.rss";
        topicLabel = @"ô tô xe máy";
    } else if ([lower containsString:@"khoa"] || [lower containsString:@"công nghệ"]) {
        feed = @"https://vnexpress.net/rss/khoa-hoc.rss";
        topicLabel = @"khoa học công nghệ";
    }

    [self publishStateMode:@"reply"
                    status:[NSString stringWithFormat:@"%@ AI · Điểm tin trực tiếp", cfg.assistantName]
                    detail:[NSString stringWithFormat:@"Đang tải tin %@...", topicLabel]];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:feed]];
    req.timeoutInterval = 3.5;
    __weak typeof(self) weakSelf = self;
    [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSArray<NSString *> *headlines = (!err && data.length > 0) ? LuxExtractRSSHeadlines(data, 5) : @[];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (strongSelf.sessionGeneration != sGen) return;
            if (headlines.count == 0) {
                NSString *m = @"Em chưa tải được bản tin VnExpress lúc này, anh thử lại sau nhé.";
                [strongSelf publishStateMode:@"reply" status:cfg.assistantName detail:m];
                [strongSelf speakBilingualText:m resumeMedia:YES reopenMic:NO];
                return;
            }
            NSString *joined = [headlines componentsJoinedByString:@"\n- "];
            NSString *prompt = [NSString stringWithFormat:
                @"Dưới đây là 5 tin %@ trực tiếp từ VnExpress lúc này:\n- %@\n"
                @"Hãy điểm báo ngắn gọn, tự nhiên 3-4 tin đáng chú ý nhất trong 3 câu mạch lạc để chủ nhân nghe khi lái xe, cuối câu gợi ý nhẹ nếu muốn nghe chi tiết tin nào.",
                topicLabel, joined];
            strongSelf.isProcessingAI = YES;
            [strongSelf startGeminiSSEStreamWithModels:@[@"gemini-3.1-flash-lite-preview", @"gemini-3-flash-preview"]
                                                 index:0
                                           audioBase64:nil
                                            textPrompt:prompt
                                         presetUserMsg:[NSString stringWithFormat:@"Cập nhật tin %@: %@", topicLabel, joined]
                                         thinkingLevel:@"minimal"
                                                config:cfg
                                            sessionGen:sGen];
        });
    }] resume];
}

- (void)fetchAndSpeakExchangeRate:(NSString *)currencyArg config:(LuxDaemonConfig *)cfg {
    NSUInteger sGen = self.sessionGeneration;
    [self publishStateMode:@"reply"
                    status:[NSString stringWithFormat:@"%@ AI · Tra cứu tỷ giá", cfg.assistantName]
                    detail:@"Đang cập nhật tỷ giá ngoại tệ hôm nay..."];

    NSString *clean = [[currencyArg ?: @"CNY,USD" uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *codes = [NSMutableArray array];
    for (NSString *part in [clean componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",; /"]]) {
        if (part.length == 3 && ![part isEqualToString:@"VND"] && ![codes containsObject:part]) {
            [codes addObject:part];
        }
    }
    if (codes.count == 0) {
        [codes addObjectsFromArray:@[@"CNY", @"USD"]];
    }

    dispatch_group_t grp = dispatch_group_create();
    NSMutableDictionary<NSString *, NSNumber *> *ratesToVND = [NSMutableDictionary dictionary];
    for (NSString *code in codes) {
        dispatch_group_enter(grp);
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://open.er-api.com/v6/latest/%@", code]];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
        req.timeoutInterval = 3.5;
        [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            if (!err && data.length > 0) {
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSDictionary *rates = [json[@"rates"] isKindOfClass:[NSDictionary class]] ? json[@"rates"] : nil;
                NSNumber *vnd = rates[@"VND"];
                if ([vnd isKindOfClass:[NSNumber class]] && [vnd doubleValue] > 0) {
                    @synchronized (ratesToVND) {
                        ratesToVND[code] = vnd;
                    }
                }
            }
            dispatch_group_leave(grp);
        }] resume];
    }

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.sessionGeneration != sGen) return;
        if (ratesToVND.count == 0) {
            NSString *m = @"Em chưa lấy được dữ liệu tỷ giá trực tiếp lúc này, anh thử lại sau nhé.";
            [strongSelf publishStateMode:@"reply" status:cfg.assistantName detail:m];
            [strongSelf speakBilingualText:m resumeMedia:YES reopenMic:NO];
            return;
        }
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        for (NSString *c in codes) {
            NSNumber *val = ratesToVND[c];
            if (!val) continue;
            long rounded = lround([val doubleValue]);
            NSString *name = [c isEqualToString:@"CNY"] ? @"1 Nhân dân tệ"
                           : ([c isEqualToString:@"USD"] ? @"1 Đô la Mỹ" : [NSString stringWithFormat:@"1 %@", c]);
            [parts addObject:[NSString stringWithFormat:@"%@ khoảng %ld đồng", name, rounded]];
        }
        NSString *reply = [NSString stringWithFormat:@"Tỷ giá hôm nay: %@ ạ. Anh muốn em quy đổi số tiền cụ thể nào không?", [parts componentsJoinedByString:@", "]];
        [strongSelf appendConversationTurnUser:[NSString stringWithFormat:@"Hỏi tỷ giá %@", [codes componentsJoinedByString:@", "]] modelReply:reply];
        [strongSelf publishStateMode:@"reply" status:[NSString stringWithFormat:@"%@ AI · Đang trò chuyện", cfg.assistantName] detail:reply];
        [strongSelf speakBilingualText:reply resumeMedia:NO reopenMic:YES];
    });
}

- (void)fetchLiveWebAndStreamAnswer:(NSString *)rawQuery config:(LuxDaemonConfig *)cfg {
    NSUInteger sGen = self.sessionGeneration;
    NSString *cleanQuery = [rawQuery stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleanQuery.length == 0) return;

    [self publishStateMode:@"reply"
                    status:[NSString stringWithFormat:@"%@ AI · Tra cứu thời gian thực", cfg.assistantName]
                    detail:[NSString stringWithFormat:@"Đang tìm: %@...", cleanQuery]];

    NSString *rssURL = [NSString stringWithFormat:@"https://news.google.com/rss/search?q=%@&hl=vi&gl=VN&ceid=VN:vi", [self urlEncode:cleanQuery]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:rssURL]];
    req.timeoutInterval = 3.5;
    __weak typeof(self) weakSelf = self;
    [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSArray<NSString *> *snippets = (!err && data.length > 0) ? LuxExtractRSSHeadlines(data, 6) : @[];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (strongSelf.sessionGeneration != sGen) return;
            NSString *webCtx = snippets.count > 0
                ? [NSString stringWithFormat:@"Dữ liệu tìm kiếm thời gian thực mới nhất tại Việt Nam:\n- %@\n\n", [snippets componentsJoinedByString:@"\n- "]]
                : @"Không tìm thấy bản tin RSS khớp trực tiếp; hãy trả lời trung thực dựa trên kiến thức chắc chắn của bạn và nói rõ nếu số liệu theo ngày chưa xác thực được.\n\n";
            NSString *prompt = [NSString stringWithFormat:
                @"%@Câu hỏi của chủ nhân: %@\n"
                @"Hãy tổng hợp thông tin thực tế mới nhất và trả lời thẳng trọng tâm trong 2-3 câu rõ ràng, không tự bịa số liệu.",
                webCtx, cleanQuery];
            strongSelf.isProcessingAI = YES;
            [strongSelf startGeminiSSEStreamWithModels:@[@"gemini-3-flash-preview", @"gemini-3.1-flash-lite-preview"]
                                                 index:0
                                           audioBase64:nil
                                            textPrompt:prompt
                                         presetUserMsg:cleanQuery
                                         thinkingLevel:@"low"
                                                config:cfg
                                            sessionGen:sGen];
        });
    }] resume];
}

- (void)runDeepReasoningStreamForQuestion:(NSString *)question config:(LuxDaemonConfig *)cfg {
    NSUInteger sGen = self.sessionGeneration;
    NSString *cleanQ = [question stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleanQ.length == 0) return;

    [self publishStateMode:@"reply"
                    status:[NSString stringWithFormat:@"%@ AI · Đang tư duy chuyên sâu", cfg.assistantName]
                    detail:cleanQ];
    self.isProcessingAI = YES;
    [self startGeminiSSEStreamWithModels:@[@"gemini-3-flash-preview", @"gemini-3.1-flash-lite-preview"]
                                   index:0
                             audioBase64:nil
                              textPrompt:cleanQ
                           presetUserMsg:cleanQ
                           thinkingLevel:@"medium"
                                  config:cfg
                              sessionGen:sGen];
}

- (void)dispatchGeminiReply:(NSString *)reply config:(LuxDaemonConfig *)cfg {
    BOOL reopen = YES;
    if ([reply hasPrefix:@"[REOPEN]"]) {
        reopen = YES;
        reply = [[reply substringFromIndex:8] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }

    NSString *replyStatus = [NSString stringWithFormat:@"%@ AI · Đang trả lời", cfg.assistantName];
    NSRange actStart = [reply rangeOfString:@"[ACTION:"];
    if (actStart.location != NSNotFound) {
        NSUInteger tagBodyStart = NSMaxRange(actStart);
        NSRange endR = [reply rangeOfString:@"]" options:0 range:NSMakeRange(tagBodyStart, reply.length - tagBodyStart)];
        if (endR.location != NSNotFound) {
            NSString *tag = [reply substringWithRange:NSMakeRange(tagBodyStart, endR.location - tagBodyStart)];
            NSString *spoken = [[reply stringByReplacingCharactersInRange:NSMakeRange(actStart.location, NSMaxRange(endR) - actStart.location) withString:@""] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSRange firstColon = [tag rangeOfString:@":"];
            NSString *kind = (firstColon.location != NSNotFound)
                ? [[tag substringToIndex:firstColon.location] uppercaseString]
                : [tag uppercaseString];
            NSString *restPayload = (firstColon.location != NSNotFound && NSMaxRange(firstColon) < tag.length)
                ? [tag substringFromIndex:NSMaxRange(firstColon)]
                : @"";
            NSArray<NSString *> *parts = [tag componentsSeparatedByString:@":"];

            if ([kind isEqualToString:@"SILENCE"]) {
                if (self.isFollowUpTurn) {
                    self.isFollowUpTurn = NO;
                    self.isInterpreterMode = NO;
                    [self restoreAudioSessionAndEnd:YES];
                } else {
                    NSString *m = @"Em chưa nghe rõ, anh nói lại giúp em nhé.";
                    [self publishStateMode:@"reply" status:replyStatus detail:m];
                    [self speakBilingualText:m resumeMedia:YES reopenMic:NO];
                }
                return;
            } else if ([kind isEqualToString:@"END_CHAT"]) {
                self.isFollowUpTurn = NO;
                self.isInterpreterMode = NO;
                NSString *bye = restPayload.length > 0 ? restPayload : @"Dạ vâng anh ạ!";
                [self publishStateMode:@"reply" status:replyStatus detail:bye];
                [self speakBilingualText:bye resumeMedia:YES reopenMic:NO];
                return;
            } else if ([kind isEqualToString:@"INTERPRETER"]) {
                BOOL turnOn = ![[restPayload uppercaseString] isEqualToString:@"OFF"];
                self.isInterpreterMode = turnOn;
                if (turnOn) {
                    NSString *s = @"Đã bật phiên dịch song ngữ Việt Trung liên tục. Anh nói ngay nhé.";
                    [self publishStateMode:@"reply" status:replyStatus detail:s];
                    [self speakBilingualText:s resumeMedia:NO reopenMic:YES];
                } else {
                    self.isFollowUpTurn = NO;
                    NSString *s = @"Em đã tắt chế độ phiên dịch rồi ạ.";
                    [self publishStateMode:@"reply" status:replyStatus detail:s];
                    [self speakBilingualText:s resumeMedia:YES reopenMic:NO];
                }
                return;
            } else if ([kind isEqualToString:@"REMEMBER"] && restPayload.length > 0) {
                LuxAddMemoryNote(restPayload);
                NSString *s = [NSString stringWithFormat:@"Em đã ghi nhớ: %@ rồi ạ.", restPayload];
                [self appendConversationTurnUser:[NSString stringWithFormat:@"Ghi nhớ: %@", restPayload] modelReply:s];
                [self publishStateMode:@"reply" status:replyStatus detail:s];
                [self speakBilingualText:s resumeMedia:NO reopenMic:YES];
                return;
            } else if ([kind isEqualToString:@"FORGET"]) {
                NSInteger removed = LuxForgetMemoryNotesMatching(restPayload);
                NSString *s = (removed > 0)
                    ? [NSString stringWithFormat:@"Em đã xóa %ld mục ghi chú theo yêu cầu của anh rồi ạ.", (long)removed]
                    : @"Em không tìm thấy ghi chú nào khớp từ khóa đó ạ.";
                [self publishStateMode:@"reply" status:replyStatus detail:s];
                [self speakBilingualText:s resumeMedia:NO reopenMic:YES];
                return;
            } else if ([kind isEqualToString:@"DRAFT"] && restPayload.length > 0) {
                LuxAppendWorkDraft(restPayload);
                NSString *s = @"Em đã soạn và lưu bản nháp vào máy cho anh rồi ạ. Anh có cần chỉnh sửa gì thêm không?";
                [self appendConversationTurnUser:@"Soạn bản nháp công việc" modelReply:[NSString stringWithFormat:@"Đã lưu nháp: %@", restPayload]];
                [self publishStateMode:@"reply" status:replyStatus detail:restPayload];
                [self speakBilingualText:s resumeMedia:NO reopenMic:YES];
                return;
            } else if ([kind isEqualToString:@"NEWS"]) {
                [self fetchAndSpeakNewsForTopic:restPayload config:cfg];
                return;
            } else if ([kind isEqualToString:@"FX"]) {
                [self fetchAndSpeakExchangeRate:restPayload config:cfg];
                return;
            } else if ([kind isEqualToString:@"WEB"] && restPayload.length > 0) {
                [self fetchLiveWebAndStreamAnswer:restPayload config:cfg];
                return;
            } else if ([kind isEqualToString:@"DEEP"] && restPayload.length > 0) {
                [self runDeepReasoningStreamForQuestion:restPayload config:cfg];
                return;
            } else if ([kind isEqualToString:@"GMAPS"] && restPayload.length > 0) {
                [self openNavigationTo:restPayload forceApp:0 spoken:spoken config:cfg];
                return;
            } else if ([kind isEqualToString:@"VIETMAP"] && restPayload.length > 0) {
                [self openNavigationTo:restPayload forceApp:1 spoken:spoken config:cfg];
                return;
            } else if ([kind isEqualToString:@"YOUTUBE"]) {
                self.isMusicSessionExpectedPlaying = YES;
                [self openMusicApp:@"youtube" query:restPayload spoken:spoken config:cfg];
                return;
            } else if ([kind isEqualToString:@"APP"] && parts.count >= 2) {
                self.isMusicSessionExpectedPlaying = YES;
                NSString *q = parts.count >= 3 ? [[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)] componentsJoinedByString:@":"] : @"";
                [self openMusicApp:parts[1] query:q spoken:spoken config:cfg];
                return;
            } else if ([kind isEqualToString:@"SWAP"]) {
                self.isFollowUpTurn = NO;
                LuxDaemonPostDarwin(kDarwinSwapMaps);
                NSString *s = @"Em đã đổi vị trí hai bản đồ rồi ạ.";
                [self publishStateMode:@"reply" status:replyStatus detail:s];
                [self speakBilingualText:s resumeMedia:YES reopenMic:NO];
                return;
            } else if ([kind isEqualToString:@"MEDIA"] && parts.count >= 2) {
                self.isFollowUpTurn = NO;
                NSString *sub = [parts[1] uppercaseString];
                if ([sub isEqualToString:@"PAUSE"]) {
                    self.isMusicSessionExpectedPlaying = NO;
                    self.wasAudioPlayingBeforeVoice = NO;
                    [self dispatchMediaCommand:1];
                    self.pendingMediaCommandAfterSpeech = 1;
                    [self publishStateMode:@"reply" status:replyStatus detail:@"Em đã tạm dừng nhạc rồi ạ."];
                    [self speakBilingualText:@"Em đã tạm dừng nhạc rồi ạ." resumeMedia:NO reopenMic:NO];
                    return;
                } else if ([sub isEqualToString:@"PLAY"]) {
                    self.isMusicSessionExpectedPlaying = YES;
                    self.pendingMediaCommandAfterSpeech = 0;
                    [self publishStateMode:@"reply" status:replyStatus detail:@"Em đã tiếp tục phát nhạc rồi ạ."];
                    [self speakBilingualText:@"Em đã tiếp tục phát nhạc rồi ạ." resumeMedia:YES reopenMic:NO];
                    return;
                } else if ([sub isEqualToString:@"NEXT"]) {
                    self.isMusicSessionExpectedPlaying = YES;
                    self.pendingMediaCommandAfterSpeech = 4;
                    [self publishStateMode:@"reply" status:replyStatus detail:@"Em đã chuyển bài tiếp theo rồi ạ."];
                    [self speakBilingualText:@"Em đã chuyển bài tiếp theo rồi ạ." resumeMedia:YES reopenMic:NO];
                    return;
                } else if ([sub isEqualToString:@"PREV"]) {
                    self.isMusicSessionExpectedPlaying = YES;
                    self.pendingMediaCommandAfterSpeech = 5;
                    [self publishStateMode:@"reply" status:replyStatus detail:@"Em đã phát lại bài trước rồi ạ."];
                    [self speakBilingualText:@"Em đã phát lại bài trước rồi ạ." resumeMedia:YES reopenMic:NO];
                    return;
                }
            } else if ([kind isEqualToString:@"FULLSCREEN"] && parts.count >= 2) {
                self.isFollowUpTurn = NO;
                NSString *sub = [parts[1] uppercaseString];
                NSString *bid = @"com.google.Maps";
                NSString *s = @"Em đã mở toàn màn hình Google Map rồi ạ.";
                if ([sub isEqualToString:@"YOUTUBE"]) {
                    bid = @"com.google.ios.youtube";
                    s = @"Em đã mở toàn màn hình YouTube rồi ạ.";
                } else if ([sub isEqualToString:@"VIETMAP"]) {
                    bid = @"vn.vietmap.live";
                    s = @"Em đã mở toàn màn hình VietMap rồi ạ.";
                }
                [self executeSpringBoardURL:@"" bundleID:bid openFullscreenOnCarPlay:YES];
                [self publishStateMode:@"reply" status:replyStatus detail:s];
                [self speakBilingualText:s resumeMedia:YES reopenMic:NO];
                return;
            } else if ([kind isEqualToString:@"DASHBOARD"]) {
                self.isFollowUpTurn = NO;
                LuxDaemonPostDarwin(kDarwinGoDashboard);
                NSString *s = @"Em đã về màn hình chính rồi ạ.";
                [self publishStateMode:@"reply" status:replyStatus detail:s];
                [self speakBilingualText:s resumeMedia:YES reopenMic:NO];
                return;
            } else if ([kind isEqualToString:@"WEATHER"]) {
                NSString *city = restPayload.length > 0 ? restPayload : @"Hà Nội";
                [self fetchAndSpeakWeatherForCity:city config:cfg];
                return;
            }
            if (spoken.length > 0) reply = spoken;
        }
    }

    [self publishStateMode:@"reply" status:replyStatus detail:reply];
    [self speakBilingualText:reply resumeMedia:!reopen reopenMic:reopen];
}

#pragma mark - Zero-Gap Pre-Fetched Bilingual TTS Pipeline (CarPlay Unidirectional Safe!)

- (AVSpeechSynthesisVoice *)bestVoiceForLangPrefix:(NSString *)prefix fallback:(NSString *)fallback {
    AVSpeechSynthesisVoice *best = nil;
    for (AVSpeechSynthesisVoice *v in [AVSpeechSynthesisVoice speechVoices]) {
        if ([[v.language lowercaseString] hasPrefix:prefix]) {
            if (!best || v.quality > best.quality) {
                best = v;
            }
        }
    }
    return best ?: [AVSpeechSynthesisVoice voiceWithLanguage:fallback];
}

- (void)ensurePlaybackAudioSessionActive {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    // Strictly unidirectional Playback during TTS so VinFast Lux A CarPlay stack never experiences full-duplex collision!
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeSpokenAudio options:0 error:nil];
    [session setActive:YES error:nil];
    self.isAudioSessionActive = YES;
}

- (void)refreshSpeechSafetyTimerForRemainingQueue {
    [self.speechFallbackTimer invalidate];
    NSUInteger queuedChars = 0;
    for (NSDictionary *item in self.onlineTTSQueue) {
        queuedChars += [item[@"text"] length];
    }
    NSTimeInterval estSec = fmax(5.5, fmin(34.0, (double)queuedChars * 0.09 + (self.onlinePlayer.isPlaying ? 6.0 : 3.5)));
    NSUInteger myGen = self.ttsGeneration;
    __weak typeof(self) weakSelf = self;
    self.speechFallbackTimer = [NSTimer scheduledTimerWithTimeInterval:estSec repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.ttsGeneration != myGen || strongSelf.isProcessingAI) return;
        strongSelf.pendingUtterances = 0;
        [strongSelf.onlineTTSQueue removeAllObjects];
        if (strongSelf.onlinePlayer.isPlaying) {
            [strongSelf.onlinePlayer stop];
            strongSelf.onlinePlayer = nil;
        }
        [strongSelf finishSpeechCycle];
    }];
}

- (void)enqueueRealtimeConversationalSpeechPiece:(NSString *)piece config:(LuxDaemonConfig *)cfg {
    NSArray<NSDictionary *> *segments = LuxSegmentBilingualText(piece);
    if (segments.count == 0) return;

    if (!self.isRealtimeSpeechPipelineActive) {
        self.isRealtimeSpeechPipelineActive = YES;
        self.shouldResumeMediaAfterSpeech = NO;
        self.shouldReopenMicAfterSpeech = YES;
        [self ensurePlaybackAudioSessionActive];
        self.ttsGeneration++;
        [self.onlineTTSQueue removeAllObjects];
        if (self.onlinePlayer.isPlaying) {
            [self.onlinePlayer stop];
            self.onlinePlayer = nil;
        }
    }

    NSUInteger myGen = self.ttsGeneration;
    if (cfg.useOnlineTTS) {
        for (NSDictionary *seg in segments) {
            NSString *segText = [seg[@"text"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (segText.length > 0) {
                for (NSString *chunk in LuxSplitSpeechChunks(segText, 160)) {
                    NSMutableDictionary *item = [@{
                        @"text": chunk,
                        @"zh": seg[@"zh"],
                        @"fetching": @NO,
                        @"failed": @NO
                    } mutableCopy];
                    [self.onlineTTSQueue addObject:item];
                }
            }
        }
        [self refreshSpeechSafetyTimerForRemainingQueue];
        [self prefetchOnlineTTSItemsForGen:myGen];
        if (!self.onlinePlayer && !self.synthesizer.isSpeaking) {
            [self playNextOnlineTTSSegmentForGen:myGen config:cfg];
        }
    } else {
        [self refreshSpeechSafetyTimerForRemainingQueue];
        [self appendSegmentsOffline:segments config:cfg];
    }
}

- (void)prefetchOnlineTTSItemsForGen:(NSUInteger)gen {
    if (self.ttsGeneration != gen) return;
    NSInteger activeFetches = 0;
    for (NSMutableDictionary *item in self.onlineTTSQueue) {
        if ([item[@"mp3Data"] isKindOfClass:[NSData class]] || [item[@"failed"] boolValue]) continue;
        if ([item[@"fetching"] boolValue]) {
            activeFetches++;
            if (activeFetches >= 2) break;
            continue;
        }
        item[@"fetching"] = @YES;
        activeFetches++;
        NSString *segText = item[@"text"];
        BOOL isZh = [item[@"zh"] boolValue];
        NSString *lang = isZh ? @"zh-CN" : @"vi";
        NSString *clipped = (segText.length > 180) ? [segText substringToIndex:180] : segText;
        NSString *enc = [self urlEncode:clipped];
        NSURL *ttsURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://translate.google.com/translate_tts?ie=UTF-8&tl=%@&client=tw-ob&q=%@", lang, enc]];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:ttsURL];
        req.timeoutInterval = 2.2;
        [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_7 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];

        __weak typeof(self) weakSelf = self;
        [[self.urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || strongSelf.ttsGeneration != gen) return;
                item[@"fetching"] = @NO;
                if (!err && data.length > 500 && http.statusCode == 200) {
                    item[@"mp3Data"] = data;
                } else {
                    item[@"failed"] = @YES;
                }
                [strongSelf prefetchOnlineTTSItemsForGen:gen];
                if (!strongSelf.onlinePlayer && !strongSelf.synthesizer.isSpeaking && strongSelf.onlineTTSQueue.firstObject == item) {
                    [strongSelf playNextOnlineTTSSegmentForGen:gen config:[LuxDaemonConfig loadCurrent]];
                }
            });
        }] resume];

        if (activeFetches >= 2) break;
    }
}

- (void)speakBilingualText:(NSString *)text resumeMedia:(BOOL)resumeMedia reopenMic:(BOOL)reopenMic {
    self.isRealtimeSpeechPipelineActive = NO;
    self.shouldResumeMediaAfterSpeech = resumeMedia;
    self.shouldReopenMicAfterSpeech = reopenMic;

    [self ensurePlaybackAudioSessionActive];
    NSArray<NSDictionary *> *segments = LuxSegmentBilingualText(text);
    if (segments.count == 0) {
        [self restoreAudioSessionAndEnd:resumeMedia];
        return;
    }

    LuxDaemonConfig *cfg = [LuxDaemonConfig loadCurrent];
    self.ttsGeneration++;
    NSUInteger myGen = self.ttsGeneration;
    [self.onlineTTSQueue removeAllObjects];
    if (self.onlinePlayer.isPlaying) {
        [self.onlinePlayer stop];
        self.onlinePlayer = nil;
    }

    if (cfg.useOnlineTTS) {
        for (NSDictionary *seg in segments) {
            NSString *segText = [seg[@"text"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (segText.length > 0) {
                for (NSString *chunk in LuxSplitSpeechChunks(segText, 160)) {
                    NSMutableDictionary *item = [@{
                        @"text": chunk,
                        @"zh": seg[@"zh"],
                        @"fetching": @NO,
                        @"failed": @NO
                    } mutableCopy];
                    [self.onlineTTSQueue addObject:item];
                }
            }
        }
        if (self.onlineTTSQueue.count == 0) {
            [self finishSpeechCycle];
            return;
        }
        [self refreshSpeechSafetyTimerForRemainingQueue];
        [self prefetchOnlineTTSItemsForGen:myGen];
        [self playNextOnlineTTSSegmentForGen:myGen config:cfg];
        return;
    }

    [self refreshSpeechSafetyTimerForRemainingQueue];
    self.pendingUtterances = 0;
    [self appendSegmentsOffline:segments config:cfg];
}

- (void)finishSpeechCycle {
    [self.speechFallbackTimer invalidate];
    self.speechFallbackTimer = nil;
    self.isRealtimeSpeechPipelineActive = NO;
    if (self.shouldReopenMicAfterSpeech) {
        self.shouldReopenMicAfterSpeech = NO;
        // Brief 0.18s gap so unidirectional Playback closes cleanly before PlayAndRecord opens on CarPlay!
        NSUInteger curGen = self.sessionGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakSelf && weakSelf.sessionGeneration == curGen && !weakSelf.isListening && !weakSelf.isProcessingAI) {
                [weakSelf startFollowUpListeningTurn];
            }
        });
    } else {
        [self restoreAudioSessionAndEnd:self.shouldResumeMediaAfterSpeech];
    }
}

- (void)appendSegmentsOffline:(NSArray<NSDictionary *> *)segments config:(LuxDaemonConfig *)cfg {
    AVSpeechSynthesisVoice *viVoice = cfg.selectedVoiceID.length > 0
        ? [AVSpeechSynthesisVoice voiceWithIdentifier:cfg.selectedVoiceID] : nil;
    if (!viVoice) viVoice = [self bestVoiceForLangPrefix:@"vi" fallback:@"vi-VN"];
    AVSpeechSynthesisVoice *zhVoice = [self bestVoiceForLangPrefix:@"zh-cn" fallback:@"zh-CN"];
    float viRate = (cfg.voiceRate >= 0.35f && cfg.voiceRate <= 0.65f) ? cfg.voiceRate : 0.55f;
    float viPitch = (cfg.voicePitch >= 0.70f && cfg.voicePitch <= 1.35f) ? cfg.voicePitch : 1.06f;

    for (NSDictionary *seg in segments) {
        NSString *segText = [seg[@"text"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (segText.length == 0) continue;
        AVSpeechUtterance *u = [[AVSpeechUtterance alloc] initWithString:segText];
        BOOL isZh = [seg[@"zh"] boolValue];
        u.voice = isZh ? zhVoice : viVoice;
        u.rate = isZh ? 0.48f : viRate;
        u.pitchMultiplier = isZh ? 1.04f : viPitch;
        self.pendingUtterances++;
        [self.synthesizer speakUtterance:u];
    }
    if (self.pendingUtterances <= 0 && !self.isProcessingAI) {
        [self finishSpeechCycle];
    }
}

- (void)playNextOnlineTTSSegmentForGen:(NSUInteger)gen config:(LuxDaemonConfig *)cfg {
    if (self.ttsGeneration != gen || self.onlinePlayer != nil) return;
    if (self.onlineTTSQueue.count == 0) {
        if (!self.isProcessingAI) {
            [self finishSpeechCycle];
        }
        return;
    }

    NSMutableDictionary *item = self.onlineTTSQueue.firstObject;
    if ([item[@"fetching"] boolValue]) {
        return; // Will auto-trigger in prefetch completion handler in a few ms!
    }
    NSData *mp3 = [item[@"mp3Data"] isKindOfClass:[NSData class]] ? item[@"mp3Data"] : nil;
    if (mp3.length > 500) {
        [self.onlineTTSQueue removeObjectAtIndex:0];
        [self prefetchOnlineTTSItemsForGen:gen]; // Immediately prefetch next chunk while this plays!
        NSError *pErr = nil;
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:mp3 error:&pErr];
        if (player && !pErr) {
            self.onlinePlayer = player;
            player.delegate = self;
            [player prepareToPlay];
            [player play];
            return;
        }
    }

    if ([item[@"failed"] boolValue]) {
        [self.onlineTTSQueue removeObjectAtIndex:0];
        LuxDaemonLog(@"TTS", @"Chunk online TTS failed -> seamless iOS voice fallback");
        [self appendSegmentsOffline:@[@{ @"text": item[@"text"] ?: @"", @"zh": item[@"zh"] ?: @NO }] config:cfg];
        return;
    }

    // Not yet fetched -> start prefetch right now
    [self prefetchOnlineTTSItemsForGen:gen];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (player != self.onlinePlayer) return;
        self.onlinePlayer = nil;
        if (self.onlineTTSQueue.count > 0) {
            [self playNextOnlineTTSSegmentForGen:self.ttsGeneration config:[LuxDaemonConfig loadCurrent]];
        } else if (!self.isProcessingAI) {
            [self finishSpeechCycle];
        }
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pendingUtterances--;
        if (self.pendingUtterances <= 0) {
            self.pendingUtterances = 0;
            if (self.onlineTTSQueue.count > 0) {
                [self playNextOnlineTTSSegmentForGen:self.ttsGeneration config:[LuxDaemonConfig loadCurrent]];
            } else if (!self.isProcessingAI) {
                [self finishSpeechCycle];
            }
        }
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pendingUtterances = 0;
        self.shouldReopenMicAfterSpeech = NO;
        [self restoreAudioSessionAndEnd:self.shouldResumeMediaAfterSpeech];
    });
}

- (void)restoreAudioSessionAndEnd:(BOOL)resumeMedia {
    [self.speechFallbackTimer invalidate];
    self.speechFallbackTimer = nil;
    self.isRealtimeSpeechPipelineActive = NO;
    int32_t pendingCmd = self.pendingMediaCommandAfterSpeech;
    self.pendingMediaCommandAfterSpeech = -1;
    BOOL shouldAutoResumePausedMusic = (resumeMedia && (self.wasAudioPlayingBeforeVoice || self.isMusicSessionExpectedPlaying) && pendingCmd < 0);
    self.wasAudioPlayingBeforeVoice = NO;

    if (!self.isAudioSessionActive && pendingCmd < 0) {
        LuxDaemonPostDarwin(kDarwinSessionEnded);
        return;
    }
    self.isAudioSessionActive = NO;

    AVAudioSession *session = [AVAudioSession sharedInstance];
    if (resumeMedia) {
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    } else {
        [session setActive:NO error:nil];
    }
    NSUInteger endGen = self.sessionGeneration;
    __weak typeof(self) weakSelfResume = self;
    if (pendingCmd >= 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakSelfResume && weakSelfResume.sessionGeneration == endGen) {
                [weakSelfResume dispatchMediaCommand:(uint32_t)pendingCmd];
            }
        });
    } else if (shouldAutoResumePausedMusic) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakSelfResume && weakSelfResume.sessionGeneration == endGen) {
                LuxDaemonLog(@"MEDIA", @"Auto-resuming music/alerts after voice conversation completed");
                [weakSelfResume dispatchMediaCommand:0]; // kMRPlay
            }
        });
    }
    LuxDaemonPostDarwin(kDarwinSessionEnded);
}

@end

static void LuxEnforceSingleInstance(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[kDaemonPidPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *oldStr = [NSString stringWithContentsOfFile:kDaemonPidPath encoding:NSUTF8StringEncoding error:nil];
    pid_t myPid = getpid();
    if (oldStr.length > 0) {
        pid_t oldPid = (pid_t)[oldStr intValue];
        if (oldPid > 1 && oldPid != myPid && kill(oldPid, 0) == 0) {
            LuxDaemonLog(@"BOOT", @"Terminating previous luxcard instance pid=%d (new pid=%d)", oldPid, myPid);
            kill(oldPid, SIGTERM);
            usleep(150000);
            if (kill(oldPid, 0) == 0) {
                kill(oldPid, SIGKILL);
                usleep(50000);
            }
        }
    }
    [[NSString stringWithFormat:@"%d", myPid] writeToFile:kDaemonPidPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        LuxEnforceSingleInstance();
        [LuxCarAIDaemon sharedDaemon];
        [[NSRunLoop mainRunLoop] run];
    }
    return 0;
}
