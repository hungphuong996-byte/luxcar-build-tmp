#import "ChimePlayer.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <rootless.h>

@interface LuxCarChimePlayer ()
@property (nonatomic, strong, nullable) AVAudioPlayer *player;
@property (nonatomic, assign) NSTimeInterval lastAlertTimestamp;
@end

@implementation LuxCarChimePlayer

+ (instancetype)sharedPlayer {
    static LuxCarChimePlayer *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LuxCarChimePlayer alloc] init];
    });
    return shared;
}

- (nullable NSURL *)findCustomAudioWithBaseName:(NSString *)baseName {
    NSArray<NSString *> *exts = @[@"m4a", @"mp3", @"wav", @"caf"];
    NSArray<NSString *> *dirs = @[
        @"/var/mobile/Documents/LuxCar",
        ROOT_PATH_NS(@"/var/mobile/Documents/LuxCar")
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in dirs) {
        for (NSString *ext in exts) {
            NSString *candidate = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@", baseName, ext]];
            if ([fm fileExistsAtPath:candidate]) {
                return [NSURL fileURLWithPath:candidate];
            }
        }
    }
    return nil;
}

- (void)playFileOrFallback:(NSString *)baseName fallbackSoundID:(SystemSoundID)fallbackID {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSURL *fileURL = [self findCustomAudioWithBaseName:baseName];
        if (fileURL) {
            NSError *sessionErr = nil;
            AVAudioSession *session = [AVAudioSession sharedInstance];
            [session setCategory:AVAudioSessionCategoryPlayback
                     withOptions:AVAudioSessionCategoryOptionMixWithOthers | AVAudioSessionCategoryOptionDuckOthers
                           error:&sessionErr];
            [session setActive:YES error:&sessionErr];

            NSError *playerErr = nil;
            AVAudioPlayer *audioPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:fileURL error:&playerErr];
            if (audioPlayer && !playerErr) {
                self.player = audioPlayer;
                [self.player prepareToPlay];
                [self.player play];
                return;
            }
        }
        AudioServicesPlaySystemSound(fallbackID);
    });
}

- (void)playWelcomeChime {
    [self playFileOrFallback:@"welcome" fallbackSoundID:1057];
}

- (void)playGoodbyeChime {
    [self playFileOrFallback:@"goodbye" fallbackSoundID:1053];
}

- (void)playOverspeedAlert {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - self.lastAlertTimestamp < 8.0) {
        return;
    }
    self.lastAlertTimestamp = now;
    [self playFileOrFallback:@"overspeed" fallbackSoundID:1052];
}

@end
