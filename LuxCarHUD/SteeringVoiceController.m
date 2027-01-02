#import "SteeringVoiceController.h"
#import "PreferencesManager.h"
#import "LuxCarLogger.h"
#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>
#import <math.h>

@interface LuxCarSteeringVoiceController () <AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate>
@property (nonatomic, strong, nullable) AVAudioEngine *audioEngine;
@property (nonatomic, strong) AVSpeechSynthesizer *synthesizer;
@property (nonatomic, strong, nullable) AVAudioPlayer *ttsPlayer;
@property (nonatomic, strong, nullable) SFSpeechRecognizer *recognizer;
@property (nonatomic, strong, nullable) SFSpeechAudioBufferRecognitionRequest *recognitionRequest;
@property (nonatomic, strong, nullable) SFSpeechRecognitionTask *recognitionTask;
@property (nonatomic, copy) NSString *latestTranscript;
@property (nonatomic, assign) BOOL isListening;
@property (nonatomic, assign) BOOL handledCurrentSession;
@property (nonatomic, assign) BOOL shouldResumeMediaAfterSpeech;
@property (nonatomic, assign) BOOL shouldReopenMicAfterSpeech;
@property (nonatomic, assign) NSTimeInterval lastLevelEmitTime;
@property (nonatomic, strong, nullable) NSTimer *silenceTimer;
@property (nonatomic, strong, nullable) NSTimer *maxDurationTimer;
@end

@implementation LuxCarSteeringVoiceController

- (instancetype)init {
    self = [super init];
    if (self) {
        _audioEngine = nil;
        _synthesizer = [[AVSpeechSynthesizer alloc] init];
        _synthesizer.delegate = self;
        _recognizer = [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:@"vi-VN"]];
        _latestTranscript = @"";
        _shouldResumeMediaAfterSpeech = YES;
    }
    return self;
}

- (void)toggleListening {
    if (self.isListening) {
        [self stopListeningAndProcess];
    } else {
        [self startListening];
    }
}

- (void)cancelSession {
    [self.silenceTimer invalidate];
    self.silenceTimer = nil;
    [self.maxDurationTimer invalidate];
    self.maxDurationTimer = nil;
    self.handledCurrentSession = YES;
    self.isListening = NO;
    self.shouldReopenMicAfterSpeech = NO;
    [self teardownAudio];
    if (self.ttsPlayer.isPlaying) {
        [self.ttsPlayer stop];
    }
    self.ttsPlayer = nil;
    if (self.synthesizer.isSpeaking) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }
    [self restorePlaybackAudioAndResumeMedia:YES];
}

- (void)startListening {
    if (self.isListening) {
        return;
    }
    self.shouldResumeMediaAfterSpeech = YES;
    self.shouldReopenMicAfterSpeech = NO;
    if (self.ttsPlayer.isPlaying) {
        [self.ttsPlayer stop];
    }
    self.ttsPlayer = nil;
    if (self.synthesizer.isSpeaking) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }

    __weak typeof(self) weakSelf = self;
    [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            if (status != SFSpeechRecognizerAuthorizationStatusAuthorized) {
                [strongSelf notifyStatus:@"Chưa cấp quyền Nhận dạng giọng nói cho CarPlay" listening:NO];
                [strongSelf restorePlaybackAudioAndResumeMedia:YES];
                return;
            }
            [strongSelf beginCaptureSession];
        });
    }];
}

- (void)beginCaptureSession {
    [self teardownAudio];
    self.latestTranscript = @"";
    self.handledCurrentSession = NO;

    // Non-mixable playAndRecord session cleanly PAUSES Apple Music / Spotify / CarPlay music while listening!
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *sessionErr = nil;
    [session setCategory:AVAudioSessionCategoryPlayAndRecord
                    mode:AVAudioSessionModeMeasurement
                 options:(AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionDefaultToSpeaker)
                   error:&sessionErr];
    [session setActive:YES error:nil];

    // Create fresh AVAudioEngine AFTER .playAndRecord is active to avoid 0Hz/0-channel NSException
    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    self.audioEngine = engine;

    SFSpeechAudioBufferRecognitionRequest *request = [[SFSpeechAudioBufferRecognitionRequest alloc] init];
    request.shouldReportPartialResults = YES;
    self.recognitionRequest = request;

    AVAudioInputNode *inputNode = engine.inputNode;
    AVAudioFormat *format = [inputNode outputFormatForBus:0];
    if (format.channelCount == 0 || format.sampleRate <= 0) {
        [self teardownAudio];
        [self notifyStatus:@"Không truy cập được micro vô-lăng" listening:NO];
        [self restorePlaybackAudioAndResumeMedia:YES];
        return;
    }

    __weak typeof(self) weakSelf = self;
    @try {
        [inputNode removeTapOnBus:0];
        [inputNode installTapOnBus:0 bufferSize:1024 format:nil block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
            [request appendAudioPCMBuffer:buffer];
            [weakSelf emitAudioLevelFromBuffer:buffer];
        }];

        NSError *engineErr = nil;
        [engine prepare];
        [engine startAndReturnError:&engineErr];
        if (engineErr) {
            [self teardownAudio];
            [self notifyStatus:@"Không khởi động được micro thu âm" listening:NO];
            [self restorePlaybackAudioAndResumeMedia:YES];
            return;
        }
    } @catch (NSException *exception) {
        [self teardownAudio];
        [self notifyStatus:@"Lỗi khởi tạo micro thu âm" listening:NO];
        [self restorePlaybackAudioAndResumeMedia:YES];
        return;
    }

    self.isListening = YES;
    NSString *name = [LuxCarPreferencesManager sharedManager].assistantName ?: @"Javiz";
    [self notifyStatus:[NSString stringWithFormat:@"Đang nghe... (Nói \"Hey %@\" hoặc ra lệnh)", name] listening:YES];

    self.maxDurationTimer = [NSTimer scheduledTimerWithTimeInterval:9.5 repeats:NO block:^(NSTimer *timer) {
        [weakSelf stopListeningAndProcess];
    }];

    self.recognitionTask = [self.recognizer recognitionTaskWithRequest:request resultHandler:^(SFSpeechRecognitionResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            if (result) {
                strongSelf.latestTranscript = result.bestTranscription.formattedString ?: @"";
                if (strongSelf.latestTranscript.length > 0) {
                    [strongSelf notifyStatus:strongSelf.latestTranscript listening:YES];
                    [strongSelf resetSilenceTimer];
                }
                if (result.isFinal) {
                    [strongSelf stopListeningAndProcess];
                }
            } else if (error && strongSelf.isListening) {
                [strongSelf stopListeningAndProcess];
            }
        });
    }];
}

- (void)emitAudioLevelFromBuffer:(AVAudioPCMBuffer *)buffer {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.lastLevelEmitTime < 0.05) {
        return;
    }
    self.lastLevelEmitTime = now;

    if (!buffer.floatChannelData || buffer.frameLength == 0) {
        return;
    }
    const float *samples = buffer.floatChannelData[0];
    AVAudioFrameCount count = buffer.frameLength;
    float sum = 0.0f;
    for (AVAudioFrameCount i = 0; i < count; i++) {
        sum += samples[i] * samples[i];
    }
    float rms = sqrtf(sum / (float)count);
    CGFloat normalized = (CGFloat)fminf(1.0f, fmaxf(0.0f, rms * 8.0f));
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.isListening && [self.delegate respondsToSelector:@selector(voiceController:didUpdateAudioLevel:)]) {
            [self.delegate voiceController:self didUpdateAudioLevel:normalized];
        }
    });
}

- (void)resetSilenceTimer {
    [self.silenceTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.silenceTimer = [NSTimer scheduledTimerWithTimeInterval:1.6 repeats:NO block:^(NSTimer *timer) {
        [weakSelf stopListeningAndProcess];
    }];
}

- (void)stopListeningAndProcess {
    [self.silenceTimer invalidate];
    self.silenceTimer = nil;
    [self.maxDurationTimer invalidate];
    self.maxDurationTimer = nil;

    NSString *spoken = [self.latestTranscript stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL alreadyHandled = self.handledCurrentSession;
    self.handledCurrentSession = YES;
    self.isListening = NO;

    [self teardownAudio];

    if (alreadyHandled) {
        return;
    }
    if (spoken.length == 0) {
        [self notifyStatus:@"Chưa nghe rõ lệnh, hãy bấm Mic nói lại" listening:NO];
        [self restorePlaybackAudioAndResumeMedia:YES];
        return;
    }
    [self notifyStatus:spoken listening:NO];
    [self dispatchCommandForTranscript:spoken];
}

- (void)teardownAudio {
    if (self.audioEngine) {
        if (self.audioEngine.isRunning) {
            [self.audioEngine stop];
        }
        [self.audioEngine.inputNode removeTapOnBus:0];
        self.audioEngine = nil;
    }
    [self.recognitionRequest endAudio];
    [self.recognitionTask cancel];
    self.recognitionRequest = nil;
    self.recognitionTask = nil;
}

- (void)restorePlaybackAudioAndResumeMedia:(BOOL)resumeMedia {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    if (resumeMedia) {
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    }
    [session setCategory:AVAudioSessionCategoryPlayback
                    mode:AVAudioSessionModeDefault
                 options:AVAudioSessionCategoryOptionMixWithOthers
                   error:nil];
    [session setActive:YES error:nil];

    if ([self.delegate respondsToSelector:@selector(voiceControllerDidEndSession:shouldResumeMedia:)]) {
        [self.delegate voiceControllerDidEndSession:self shouldResumeMedia:resumeMedia];
    }
}

- (NSString *)stripWakePrefixFrom:(NSString *)raw matchedWake:(BOOL *)outMatched {
    NSString *name = [[[LuxCarPreferencesManager sharedManager].assistantName ?: @"Javiz" lowercaseString]
                      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length == 0) {
        if (outMatched) *outMatched = NO;
        return raw;
    }
    NSString *lower = [raw lowercaseString];
    NSArray<NSString *> *prefixes = @[
        [NSString stringWithFormat:@"hey %@", name],
        [NSString stringWithFormat:@"hây %@", name],
        [NSString stringWithFormat:@"hê %@", name],
        [NSString stringWithFormat:@"ây %@", name],
        [NSString stringWithFormat:@"ê %@", name],
        [NSString stringWithFormat:@"ơi %@", name],
        [NSString stringWithFormat:@"chào %@", name],
        [NSString stringWithFormat:@"%@ ơi", name],
        name
    ];
    NSCharacterSet *trimSet = [NSCharacterSet characterSetWithCharactersInString:@" ,.:;!?-\n\t"];
    for (NSString *prefix in prefixes) {
        if ([lower isEqualToString:prefix]) {
            if (outMatched) *outMatched = YES;
            return @"";
        }
        if ([lower hasPrefix:prefix] && raw.length > prefix.length) {
            unichar nextChar = [raw characterAtIndex:prefix.length];
            if ([trimSet characterIsMember:nextChar]) {
                if (outMatched) *outMatched = YES;
                return [[raw substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:trimSet];
            }
        }
    }
    if (outMatched) *outMatched = NO;
    return raw;
}

- (void)dispatchCommandForTranscript:(NSString *)raw {
    BOOL matchedWake = NO;
    NSString *cleaned = [self stripWakePrefixFrom:raw matchedWake:&matchedWake];
    NSString *name = [LuxCarPreferencesManager sharedManager].assistantName ?: @"Javiz";
    if (matchedWake && cleaned.length == 0) {
        NSString *greet = [NSString stringWithFormat:@"Dạ, %@ nghe đây ạ! Anh cần em giúp gì nào?", name];
        [self notifyStatus:greet listening:NO];
        [self speakVietnamese:greet resumeMediaWhenDone:NO reopenMicWhenDone:YES];
        return;
    }
    NSString *effective = cleaned.length > 0 ? cleaned : raw;
    NSString *lower = [effective lowercaseString];

    // 0. Native CarPlay Map switching commands
    if ([lower containsString:@"đổi bản đồ"] || [lower containsString:@"đảo bản đồ"] || [lower containsString:@"chuyển bản đồ"]) {
        if ([self.delegate respondsToSelector:@selector(voiceControllerDidRequestRotateModules:)]) {
            [self.delegate voiceControllerDidRequestRotateModules:self];
        }
        [self speakVietnamese:@"Đã đổi bản đồ lên nửa trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }
    if ([lower isEqualToString:@"mở vietmap"] || [lower isEqualToString:@"mở vietmap live"] || [lower containsString:@"chuyển sang vietmap"]) {
        if ([self.delegate respondsToSelector:@selector(voiceController:didRequestPromoteModule:)]) {
            [self.delegate voiceController:self didRequestPromoteModule:LuxCarModuleVietMap];
        }
        [self speakVietnamese:@"Đã mở VietMap Live lên nửa trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }
    if ([lower isEqualToString:@"mở google maps"] || [lower isEqualToString:@"mở google map"] || [lower containsString:@"chuyển sang google"]) {
        if ([self.delegate respondsToSelector:@selector(voiceController:didRequestPromoteModule:)]) {
            [self.delegate voiceController:self didRequestPromoteModule:LuxCarModuleGoogleMaps];
        }
        [self speakVietnamese:@"Đã mở Google Maps lên nửa trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }

    // 1. 3-slot reorder commands (check "vietmap" BEFORE generic "map")
    if ([lower containsString:@"lên trên"] || [lower containsString:@"len tren"] || [lower containsString:@"ô trên"]) {
        if ([lower containsString:@"youtube"] || [lower containsString:@"video"]) {
            [self.delegate voiceController:self didRequestPromoteModule:LuxCarModuleYouTube];
            [self speakVietnamese:@"Đã đưa YouTube lên ô trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
            return;
        }
        if ([lower containsString:@"vietmap"] || [lower containsString:@"tốc độ"] || [lower containsString:@"cảnh báo"]) {
            [self.delegate voiceController:self didRequestPromoteModule:LuxCarModuleVietMap];
            [self speakVietnamese:@"Đã đưa VietMap Live lên nửa trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
            return;
        }
        if ([lower containsString:@"google"] || [lower containsString:@"bản đồ"] || [lower containsString:@"map"]) {
            [self.delegate voiceController:self didRequestPromoteModule:LuxCarModuleGoogleMaps];
            [self speakVietnamese:@"Đã đưa Google Maps lên nửa trên." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
            return;
        }
    }

    if ([lower containsString:@"đảo trái phải"] || [lower containsString:@"đảo hai ô dưới"] || [lower containsString:@"đổi trái phải"]) {
        [self.delegate voiceControllerDidRequestSwapBottom:self];
        [self speakVietnamese:@"Đã đảo vị trí hai ô dưới." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }

    if ([lower containsString:@"đổi vị trí"] || [lower containsString:@"đảo vị trí"] || [lower containsString:@"xoay bố cục"]) {
        [self.delegate voiceControllerDidRequestRotateModules:self];
        [self speakVietnamese:@"Đã đổi vị trí các khung màn hình." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }

    // 2. Speed limit
    if ([lower containsString:@"giới hạn"] || [lower containsString:@"tốc độ"]) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"\\b(\\d{2,3})\\b" options:0 error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:lower options:0 range:NSMakeRange(0, lower.length)];
        if (match && match.numberOfRanges > 1) {
            NSInteger val = [[lower substringWithRange:[match rangeAtIndex:1]] integerValue];
            if (val >= 20 && val <= 140) {
                [self.delegate voiceController:self didRequestSpeedLimit:val];
                [self speakVietnamese:[NSString stringWithFormat:@"Đã đặt giới hạn tốc độ %ld ki lô mét trên giờ.", (long)val] resumeMediaWhenDone:YES reopenMicWhenDone:NO];
                return;
            }
        }
    }

    // 3. Google Maps navigation
    NSArray<NSString *> *navPrefixes = @[@"chỉ đường google maps đến ", @"chỉ đường google maps ra ", @"chỉ đường đến ", @"chỉ đường tới ", @"chỉ đường ra ", @"dẫn đường đến ", @"dẫn đường tới ", @"đi đến ", @"đi tới ", @"tìm đường "];
    for (NSString *prefix in navPrefixes) {
        NSRange range = [lower rangeOfString:prefix];
        if (range.location != NSNotFound) {
            NSString *dest = [[effective substringFromIndex:NSMaxRange(range)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (dest.length > 0) {
                [self.delegate voiceController:self didRequestGoogleMapsDestination:dest];
                [self speakVietnamese:[NSString stringWithFormat:@"Đang dẫn đường Google Maps đến %@.", dest] resumeMediaWhenDone:YES reopenMicWhenDone:NO];
                return;
            }
        }
    }

    // 4. YouTube search
    NSArray<NSString *> *ytPrefixes = @[@"mở youtube ", @"tìm youtube ", @"xem youtube ", @"mở nhạc ", @"phát bài ", @"nghe bài "];
    for (NSString *prefix in ytPrefixes) {
        NSRange range = [lower rangeOfString:prefix];
        if (range.location != NSNotFound) {
            NSString *query = [[effective substringFromIndex:NSMaxRange(range)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            [self.delegate voiceController:self didRequestYouTubeQuery:(query.length > 0 ? query : nil)];
            [self speakVietnamese:(query.length > 0 ? [NSString stringWithFormat:@"Đang tìm %@ trên YouTube.", query] : @"Đã mở YouTube.") resumeMediaWhenDone:NO reopenMicWhenDone:NO];
            return;
        }
    }
    if ([lower isEqualToString:@"mở youtube"] || [lower isEqualToString:@"youtube"]) {
        [self.delegate voiceController:self didRequestYouTubeQuery:nil];
        [self speakVietnamese:@"Đã mở YouTube." resumeMediaWhenDone:NO reopenMicWhenDone:NO];
        return;
    }

    // 5. Gemini AI Q&A (3-model fallback)
    [self askGeminiAI:effective modelIndex:0];
}

- (void)askGeminiAI:(NSString *)question modelIndex:(NSUInteger)modelIndex {
    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    NSString *apiKey = prefs.geminiAPIKey;
    NSString *name = prefs.assistantName ?: @"Javiz";
    if (apiKey.length == 0) {
        [self notifyStatus:@"Hãy nhập Gemini API Key trong Cài đặt → LuxCar HUD" listening:NO];
        [self speakVietnamese:@"Chưa có mã Gemini API Key trong phần Cài đặt LuxCar HUD." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }

    NSArray<NSString *> *models = @[@"gemini-2.5-flash", @"gemini-2.5-flash-lite", @"gemini-3-flash-preview"];
    if (modelIndex >= models.count) {
        [self notifyStatus:@"Hệ thống AI đang bận, thử lại sau vài giây" listening:NO];
        [self speakVietnamese:@"Hệ thống AI đang hơi bận, anh thử hỏi lại sau vài giây nhé." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
        return;
    }

    NSString *model = models[modelIndex];
    if (modelIndex == 0) {
        [self notifyStatus:[NSString stringWithFormat:@"%@ đang suy nghĩ...", name] listening:NO];
    }

    NSString *urlString = [NSString stringWithFormat:@"https://generativelanguage.googleapis.com/v1beta/models/%@:generateContent", model];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [self askGeminiAI:question modelIndex:modelIndex + 1];
        return;
    }

    NSMutableDictionary *genConfig = [@{
        @"maxOutputTokens": @320,
        @"temperature": @0.5
    } mutableCopy];
    if ([model containsString:@"2.5"]) {
        genConfig[@"thinkingConfig"] = @{ @"thinkingBudget": @0 };
    }

    NSString *sysPrompt = [NSString stringWithFormat:@"Bạn tên là %@, trợ lý nữ miền Bắc (Hà Nội) thân thiện trên xe ô tô VinFast Lux A. Trả lời bằng tiếng Việt tự nhiên, ngắn gọn tối đa 2-3 câu để đọc qua loa xe. Không dùng ký tự markdown.", name];

    NSDictionary *body = @{
        @"system_instruction": @{
            @"parts": @[ @{ @"text": sysPrompt } ]
        },
        @"contents": @[
            @{ @"parts": @[ @{ @"text": question } ] }
        ],
        @"generationConfig": genConfig
    };

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 20.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:apiKey forHTTPHeaderField:@"x-goog-api-key"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    LuxCarHUDLog(@"AI", @"POST %@ [%lu/%lu] q='%@'", model, (unsigned long)(modelIndex + 1), (unsigned long)models.count, question);

    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            if (error || !data) {
                LuxCarHUDLog(@"AI", @"%@ network err: %@", model, error.localizedDescription);
                [strongSelf askGeminiAI:question modelIndex:modelIndex + 1];
                return;
            }
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            if (http && (http.statusCode < 200 || http.statusCode > 299)) {
                NSString *rawErr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
                LuxCarHUDLog(@"AI", @"%@ HTTP %ld: %@", model, (long)http.statusCode, [rawErr substringToIndex:MIN(rawErr.length, 200)]);
                if (http.statusCode == 401 || http.statusCode == 403) {
                    [strongSelf notifyStatus:@"Mã Gemini API Key chưa đúng" listening:NO];
                    [strongSelf speakVietnamese:@"Mã Gemini API Key chưa đúng, anh kiểm tra lại nhé." resumeMediaWhenDone:YES reopenMicWhenDone:NO];
                } else {
                    [strongSelf askGeminiAI:question modelIndex:modelIndex + 1];
                }
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *candidates = [json[@"candidates"] isKindOfClass:[NSArray class]] ? json[@"candidates"] : nil;
            NSDictionary *first = candidates.firstObject;
            NSArray *parts = first[@"content"][@"parts"];
            NSMutableString *combined = [NSMutableString string];
            if ([parts isKindOfClass:[NSArray class]]) {
                for (NSDictionary *p in parts) {
                    if ([p[@"text"] isKindOfClass:[NSString class]]) {
                        if (combined.length > 0) [combined appendString:@" "];
                        [combined appendString:p[@"text"]];
                    }
                }
            }
            NSString *clean = [[combined stringByReplacingOccurrencesOfString:@"*" withString:@""]
                               stringByReplacingOccurrencesOfString:@"#" withString:@""];
            clean = [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (clean.length > 0) {
                LuxCarHUDLog(@"AI", @"%@ Reply OK: %@", model, clean);
                [strongSelf notifyStatus:clean listening:NO];
                [strongSelf speakVietnamese:clean resumeMediaWhenDone:YES reopenMicWhenDone:NO];
            } else {
                LuxCarHUDLog(@"AI", @"%@ empty reply, trying fallback", model);
                [strongSelf askGeminiAI:question modelIndex:modelIndex + 1];
            }
        });
    }] resume];
}

- (void)speakVietnamese:(NSString *)text resumeMediaWhenDone:(BOOL)resumeMedia {
    [self speakVietnamese:text resumeMediaWhenDone:resumeMedia reopenMicWhenDone:NO];
}

- (void)speakVietnamese:(NSString *)text resumeMediaWhenDone:(BOOL)resumeMedia reopenMicWhenDone:(BOOL)reopenMic {
    if (text.length == 0) {
        [self restorePlaybackAudioAndResumeMedia:resumeMedia];
        return;
    }
    self.shouldResumeMediaAfterSpeech = resumeMedia;
    self.shouldReopenMicAfterSpeech = reopenMic;

    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeSpokenAudio options:0 error:nil];
    [session setActive:YES error:nil];

    LuxCarPreferencesManager *prefs = [LuxCarPreferencesManager sharedManager];
    if (prefs.useNorthernFemaleVoice && prefs.geminiAPIKey.length > 0) {
        [self requestNorthernFemaleTTS:text apiKey:prefs.geminiAPIKey modelIndex:0];
    } else {
        [self speakWithSystemVoice:text];
    }
}

- (void)requestNorthernFemaleTTS:(NSString *)text apiKey:(NSString *)apiKey modelIndex:(NSUInteger)idx {
    NSArray<NSString *> *ttsModels = @[@"gemini-3.8-flash-lite-tts", @"gemini-3.8-flash-tts"];
    if (idx >= ttsModels.count) {
        LuxCarHUDLog(@"TTS", @"Gemini TTS failed, fallback to iOS voice");
        [self speakWithSystemVoice:text];
        return;
    }

    NSString *model = ttsModels[idx];
    NSURL *url = [NSURL URLWithString:@"https://generativelanguage.googleapis.com/v1beta/interactions"];
    NSDictionary *payload = @{
        @"model": model,
        @"input": @[
            @{
                @"type": @"user_input",
                @"content": @[
                    @{
                        @"type": @"text",
                        @"text": text,
                        @"annotations": @[
                            @{
                                @"type": @"speech_metadata",
                                @"style": @"Warm, bright, natural Northern Vietnamese (Hanoi) young female voice, clear and friendly"
                            }
                        ]
                    }
                ]
            }
        ],
        @"response_format": @{ @"type": @"audio" },
        @"generation_config": @{
            @"speech_config": @[ @{ @"voice": @"Aoede" } ]
        }
    };

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 14.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:apiKey forHTTPHeaderField:@"x-goog-api-key"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];

    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            if (error || !data || (http && (http.statusCode < 200 || http.statusCode > 299))) {
                LuxCarHUDLog(@"TTS", @"%@ err/HTTP %ld", model, (long)http.statusCode);
                [strongSelf requestNorthernFemaleTTS:text apiKey:apiKey modelIndex:idx + 1];
                return;
            }
            NSData *wavData = [strongSelf extractAudioDataFromInteractionsJSON:data];
            if (!wavData) {
                [strongSelf requestNorthernFemaleTTS:text apiKey:apiKey modelIndex:idx + 1];
                return;
            }
            NSError *playErr = nil;
            AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:wavData error:&playErr];
            if (!player || playErr) {
                LuxCarHUDLog(@"TTS", @"AVAudioPlayer err: %@", playErr.localizedDescription);
                [strongSelf speakWithSystemVoice:text];
                return;
            }
            player.delegate = strongSelf;
            player.volume = 1.0f;
            strongSelf.ttsPlayer = player;
            if ([player prepareToPlay] && [player play]) {
                LuxCarHUDLog(@"TTS", @"Playing Northern Female AI audio (%lu bytes)", (unsigned long)wavData.length);
            } else {
                strongSelf.ttsPlayer = nil;
                [strongSelf speakWithSystemVoice:text];
            }
        });
    }] resume];
}

- (nullable NSData *)extractAudioDataFromInteractionsJSON:(NSData *)jsonData {
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
    if (![root isKindOfClass:[NSDictionary class]]) return nil;
    NSArray *steps = [root[@"steps"] isKindOfClass:[NSArray class]] ? root[@"steps"] : nil;
    for (NSDictionary *step in [steps reverseObjectEnumerator]) {
        NSArray *content = [step[@"content"] isKindOfClass:[NSArray class]] ? step[@"content"] : nil;
        for (NSDictionary *block in [content reverseObjectEnumerator]) {
            if ([block[@"type"] isEqualToString:@"audio"] && [block[@"data"] isKindOfClass:[NSString class]]) {
                NSData *decoded = [[NSData alloc] initWithBase64EncodedString:block[@"data"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
                if (decoded.length > 0) return decoded;
            }
        }
    }
    NSArray *outputs = [root[@"outputs"] isKindOfClass:[NSArray class]] ? root[@"outputs"] : nil;
    for (NSDictionary *block in [outputs reverseObjectEnumerator]) {
        if ([block[@"type"] isEqualToString:@"audio"] && [block[@"data"] isKindOfClass:[NSString class]]) {
            NSData *decoded = [[NSData alloc] initWithBase64EncodedString:block[@"data"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if (decoded.length > 0) return decoded;
        }
    }
    return nil;
}

- (void)speakWithSystemVoice:(NSString *)text {
    AVSpeechUtterance *utterance = [AVSpeechUtterance speechUtteranceWithString:text];
    AVSpeechSynthesisVoice *best = nil;
    for (AVSpeechSynthesisVoice *v in [AVSpeechSynthesisVoice speechVoices]) {
        if ([[v.language lowercaseString] hasPrefix:@"vi"]) {
            if (!best || v.quality > best.quality) {
                best = v;
            }
        }
    }
    utterance.voice = best ?: [AVSpeechSynthesisVoice voiceWithLanguage:@"vi-VN"];
    utterance.rate = 0.51f;
    utterance.pitchMultiplier = 1.04f;
    [self.synthesizer speakUtterance:utterance];
}

- (void)handleSpeechCompleted {
    if (self.shouldReopenMicAfterSpeech) {
        self.shouldReopenMicAfterSpeech = NO;
        [self startListening];
    } else {
        [self restorePlaybackAudioAndResumeMedia:self.shouldResumeMediaAfterSpeech];
    }
}

#pragma mark - AVAudioPlayerDelegate

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    self.ttsPlayer = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self handleSpeechCompleted];
    });
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    self.ttsPlayer = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self handleSpeechCompleted];
    });
}

#pragma mark - AVSpeechSynthesizerDelegate

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self handleSpeechCompleted];
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance {
    self.shouldReopenMicAfterSpeech = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self restorePlaybackAudioAndResumeMedia:self.shouldResumeMediaAfterSpeech];
    });
}

- (void)notifyStatus:(NSString *)text listening:(BOOL)listening {
    if ([self.delegate respondsToSelector:@selector(voiceController:didUpdateListening:statusText:)]) {
        [self.delegate voiceController:self didUpdateListening:listening statusText:text];
    }
}

@end
