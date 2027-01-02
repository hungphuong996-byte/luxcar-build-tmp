#import "SpeedFilter.h"
#import <math.h>

@interface LuxCarSpeedFilter ()
@property (nonatomic, assign) double alpha;
@property (nonatomic, assign) double deadzoneKmh;
@property (nonatomic, assign) double smoothedKmh;
@property (nonatomic, assign) BOOL hasFix;
@end

@implementation LuxCarSpeedFilter

- (instancetype)init {
    return [self initWithAlpha:0.35 deadzoneKmh:2.0];
}

- (instancetype)initWithAlpha:(double)alpha deadzoneKmh:(double)deadzoneKmh {
    self = [super init];
    if (self) {
        _alpha = MAX(0.05, MIN(1.0, alpha));
        _deadzoneKmh = MAX(0.0, deadzoneKmh);
        _smoothedKmh = 0.0;
        _hasFix = NO;
    }
    return self;
}

- (NSInteger)displayedKmh {
    return (NSInteger)llround(self.smoothedKmh);
}

- (NSInteger)ingestMetersPerSecond:(double)speedMps horizontalAccuracy:(double)accuracyMeters {
    if (accuracyMeters < 0.0 || accuracyMeters > 40.0) {
        return self.displayedKmh;
    }
    if (speedMps < 0.0) {
        return self.displayedKmh;
    }

    double rawKmh = speedMps * 3.6;
    if (rawKmh < self.deadzoneKmh) {
        rawKmh = 0.0;
    }

    if (!self.hasFix) {
        self.smoothedKmh = rawKmh;
        self.hasFix = YES;
    } else {
        self.smoothedKmh = (self.alpha * rawKmh) + ((1.0 - self.alpha) * self.smoothedKmh);
        if (self.smoothedKmh < self.deadzoneKmh && rawKmh == 0.0) {
            self.smoothedKmh = 0.0;
        }
    }
    return self.displayedKmh;
}

- (BOOL)isOverspeedForLimit:(NSInteger)limitKmh {
    if (limitKmh <= 0) {
        return NO;
    }
    return self.displayedKmh > limitKmh;
}

- (void)reset {
    self.smoothedKmh = 0.0;
    self.hasFix = NO;
}

@end
