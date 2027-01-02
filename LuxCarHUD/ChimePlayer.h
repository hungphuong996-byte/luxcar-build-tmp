#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuxCarChimePlayer : NSObject

+ (instancetype)sharedPlayer;
- (void)playWelcomeChime;
- (void)playGoodbyeChime;
- (void)playOverspeedAlert;

@end

NS_ASSUME_NONNULL_END
