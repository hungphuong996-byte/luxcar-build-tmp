#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuxCarSpeedFilter : NSObject

@property (nonatomic, assign, readonly) double smoothedKmh;
@property (nonatomic, assign, readonly) NSInteger displayedKmh;

- (instancetype)initWithAlpha:(double)alpha deadzoneKmh:(double)deadzoneKmh;
- (NSInteger)ingestMetersPerSecond:(double)speedMps horizontalAccuracy:(double)accuracyMeters;
- (BOOL)isOverspeedForLimit:(NSInteger)limitKmh;
- (void)reset;

@end

NS_ASSUME_NONNULL_END
