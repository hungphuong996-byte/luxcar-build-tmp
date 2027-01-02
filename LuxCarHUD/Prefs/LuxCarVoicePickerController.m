#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Preferences/PSViewController.h>

static NSString *const kLuxCarVoicePrefsPath = @"/var/mobile/Library/Preferences/com.luxcar.hud.plist";

@interface LuxCarVoicePickerController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) AVSpeechSynthesizer *previewSynth;
@property (nonatomic, strong, nullable) AVAudioPlayer *previewPlayer;
@property (nonatomic, strong) NSArray<NSDictionary *> *stylePresets;
@property (nonatomic, strong) NSArray<AVSpeechSynthesisVoice *> *viVoices;
@property (nonatomic, copy) NSString *selectedVoiceID;
@property (nonatomic, assign) float selectedRate;
@property (nonatomic, assign) float selectedPitch;
@property (nonatomic, assign) BOOL useOnlineTTS;
@property (nonatomic, assign) NSInteger selectedPresetIndex;
@end

@implementation LuxCarVoicePickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chọn giọng đọc trợ lý";
    self.previewSynth = [[AVSpeechSynthesizer alloc] init];

    self.stylePresets = @[
        @{ @"title": @"Giọng Nữ AI Tự Nhiên (Online HD · Khuyên dùng)", @"sub": @"Giọng nữ Việt tự nhiên nhất, tự dự phòng offline khi mất mạng", @"rate": @0.55f, @"pitch": @1.06f, @"online": @YES },
        @{ @"title": @"Giọng Nữ iOS Nhanh Gọn (Offline 0ms)", @"sub": @"Phản hồi tức thì không cần mạng, tốc độ nhanh", @"rate": @0.56f, @"pitch": @1.06f, @"online": @NO },
        @{ @"title": @"Giọng Nữ iOS Trẻ Trung, Cao Sáng (Offline 0ms)", @"sub": @"Tông giọng cao tươi tắn, khác biệt rõ rệt", @"rate": @0.54f, @"pitch": @1.24f, @"online": @NO },
        @{ @"title": @"Giọng iOS Dịu Dàng, Chậm Rãi (Offline 0ms)", @"sub": @"Nhịp đọc êm ái, dễ nghe", @"rate": @0.47f, @"pitch": @1.12f, @"online": @NO },
        @{ @"title": @"Giọng iOS Trầm Ấm, Điềm Đạm (Offline 0ms)", @"sub": @"Tông trầm sâu khác biệt hẳn giọng mặc định", @"rate": @0.49f, @"pitch": @0.78f, @"online": @NO }
    ];

    NSMutableArray<AVSpeechSynthesisVoice *> *found = [NSMutableArray array];
    for (AVSpeechSynthesisVoice *v in [AVSpeechSynthesisVoice speechVoices]) {
        if ([[v.language lowercaseString] hasPrefix:@"vi"]) {
            [found addObject:v];
        }
    }
    [found sortUsingComparator:^NSComparisonResult(AVSpeechSynthesisVoice *a, AVSpeechSynthesisVoice *b) {
        if (a.quality != b.quality) return (a.quality > b.quality) ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    self.viVoices = found;

    [self loadSavedVoice];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
}

- (void)loadSavedVoice {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kLuxCarVoicePrefsPath];
    self.selectedVoiceID = [d[@"selectedVoiceID"] isKindOfClass:[NSString class]] ? d[@"selectedVoiceID"] : @"";
    self.selectedRate = d[@"voiceRate"] ? [d[@"voiceRate"] floatValue] : 0.55f;
    self.selectedPitch = d[@"voicePitch"] ? [d[@"voicePitch"] floatValue] : 1.06f;
    self.useOnlineTTS = (d[@"useOnlineTTS"] != nil) ? [d[@"useOnlineTTS"] boolValue] : YES;
    self.selectedPresetIndex = d[@"voicePresetIndex"] ? [d[@"voicePresetIndex"] integerValue] : 0;
    if (self.selectedPresetIndex < 0 || self.selectedPresetIndex >= (NSInteger)self.stylePresets.count) {
        self.selectedPresetIndex = 0;
    }
}

- (void)saveVoicePrefs {
    NSDictionary *existing = [NSDictionary dictionaryWithContentsOfFile:kLuxCarVoicePrefsPath];
    NSMutableDictionary *d = [existing isKindOfClass:[NSDictionary class]] ? [existing mutableCopy] : [NSMutableDictionary dictionary];
    d[@"selectedVoiceID"] = self.selectedVoiceID ?: @"";
    d[@"voiceRate"] = @(self.selectedRate);
    d[@"voicePitch"] = @(self.selectedPitch);
    d[@"useOnlineTTS"] = @(self.useOnlineTTS);
    d[@"voicePresetIndex"] = @(self.selectedPresetIndex);
    [d writeToFile:kLuxCarVoicePrefsPath atomically:YES];

    CFStringRef appID = CFSTR("com.luxcar.hud");
    CFPreferencesSetAppValue(CFSTR("selectedVoiceID"), (__bridge CFPropertyListRef)d[@"selectedVoiceID"], appID);
    CFPreferencesSetAppValue(CFSTR("voiceRate"), (__bridge CFPropertyListRef)d[@"voiceRate"], appID);
    CFPreferencesSetAppValue(CFSTR("voicePitch"), (__bridge CFPropertyListRef)d[@"voicePitch"], appID);
    CFPreferencesSetAppValue(CFSTR("useOnlineTTS"), (__bridge CFPropertyListRef)d[@"useOnlineTTS"], appID);
    CFPreferencesSetAppValue(CFSTR("voicePresetIndex"), (__bridge CFPropertyListRef)d[@"voicePresetIndex"], appID);
    CFPreferencesAppSynchronize(appID);

    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.luxcar.hud"];
    [suite setObject:d[@"selectedVoiceID"] forKey:@"selectedVoiceID"];
    [suite setObject:d[@"voiceRate"] forKey:@"voiceRate"];
    [suite setObject:d[@"voicePitch"] forKey:@"voicePitch"];
    [suite setBool:self.useOnlineTTS forKey:@"useOnlineTTS"];
    [suite setObject:d[@"voicePresetIndex"] forKey:@"voicePresetIndex"];
    [suite synchronize];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.luxcar.hud/prefsChanged"),
                                         NULL, NULL, YES);
}

- (void)playOfflinePreviewText:(NSString *)sample {
    AVSpeechUtterance *u = [[AVSpeechUtterance alloc] initWithString:sample];
    AVSpeechSynthesisVoice *voice = self.selectedVoiceID.length > 0
        ? [AVSpeechSynthesisVoice voiceWithIdentifier:self.selectedVoiceID] : nil;
    if (!voice) voice = self.viVoices.firstObject ?: [AVSpeechSynthesisVoice voiceWithLanguage:@"vi-VN"];
    u.voice = voice;
    u.rate = self.selectedRate;
    u.pitchMultiplier = self.selectedPitch;
    [self.previewSynth speakUtterance:u];
}

- (void)playPreview {
    if (self.previewSynth.isSpeaking) {
        [self.previewSynth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }
    if (self.previewPlayer.isPlaying) {
        [self.previewPlayer stop];
    }
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryPlayback error:nil];
    [sess setActive:YES error:nil];

    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kLuxCarVoicePrefsPath];
    NSString *userTitle = [d[@"userTitle"] isKindOfClass:[NSString class]] && ((NSString *)d[@"userTitle"]).length > 0
        ? d[@"userTitle"] : @"Anh Phương đẹp trai 20 ki lô mét";
    NSString *name = [d[@"assistantName"] isKindOfClass:[NSString class]] && ((NSString *)d[@"assistantName"]).length > 0
        ? d[@"assistantName"] : @"VinFast";
    NSString *sample = [NSString stringWithFormat:@"Xin chào %@, em là trợ lý %@ đây ạ!", userTitle, name];

    if (self.useOnlineTTS) {
        NSString *enc = [sample stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: @"";
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://translate.google.com/translate_tts?ie=UTF-8&tl=vi&client=tw-ob&q=%@", enc]];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.timeoutInterval = 2.5;
        [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_7 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
        __weak typeof(self) weakSelf = self;
        [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (!err && data.length > 500 && http.statusCode == 200) {
                    NSError *pErr = nil;
                    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:data error:&pErr];
                    if (player && !pErr) {
                        strongSelf.previewPlayer = player;
                        [player prepareToPlay];
                        [player play];
                        return;
                    }
                }
                [strongSelf playOfflinePreviewText:sample];
            });
        }] resume];
        return;
    }

    [self playOfflinePreviewText:sample];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (section == 0) ? (NSInteger)self.stylePresets.count : MAX(1, (NSInteger)self.viVoices.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"Chọn giọng đọc & phong cách (Bấm để nghe thử ngay)";
    return @"Giọng Tiếng Việt Offline cài trên iPhone";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        return @"Mẹo: Chọn 'Giọng Nữ AI Tự Nhiên' ở mục trên để đổi hẳn sang giọng tự nhiên nhất. Nếu dùng Offline, vào Cài đặt iPhone → Trợ năng → Nội dung được đọc → Giọng nói → Tiếng Việt để tải thêm giọng Linh (Nâng cao).";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const kCellID = @"LuxCarVoiceCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:kCellID];
    }
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.textLabel.numberOfLines = 2;

    if (indexPath.section == 0) {
        NSDictionary *p = self.stylePresets[indexPath.row];
        cell.textLabel.text = p[@"title"];
        cell.detailTextLabel.text = p[@"sub"];
        cell.accessoryType = (self.selectedPresetIndex == indexPath.row) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        if (self.viVoices.count == 0) {
            cell.textLabel.text = @"Mặc định hệ thống (vi-VN)";
            cell.detailTextLabel.text = @"Chưa tìm thấy giọng bổ sung";
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
        } else {
            AVSpeechSynthesisVoice *v = self.viVoices[indexPath.row];
            NSString *qual = (v.quality == AVSpeechSynthesisVoiceQualityEnhanced) ? @"Nâng cao (HD)"
                : ((v.quality == 3) ? @"Premium / Siri" : @"Tiêu chuẩn");
            cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@", v.name, qual];
            cell.detailTextLabel.text = v.identifier;
            BOOL isSel = (self.selectedVoiceID.length > 0 && [self.selectedVoiceID isEqualToString:v.identifier])
                || (self.selectedVoiceID.length == 0 && indexPath.row == 0);
            cell.accessoryType = isSel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSDictionary *p = self.stylePresets[indexPath.row];
        self.selectedPresetIndex = indexPath.row;
        self.selectedRate = [p[@"rate"] floatValue];
        self.selectedPitch = [p[@"pitch"] floatValue];
        self.useOnlineTTS = [p[@"online"] boolValue];
    } else if (self.viVoices.count > 0) {
        AVSpeechSynthesisVoice *v = self.viVoices[indexPath.row];
        self.selectedVoiceID = v.identifier;
        self.useOnlineTTS = NO;
        if (self.selectedPresetIndex == 0) self.selectedPresetIndex = 1;
    }
    [self saveVoicePrefs];
    [self.tableView reloadData];
    [self playPreview];
}

@end
