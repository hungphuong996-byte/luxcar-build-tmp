#import "SpeedBubbleView.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kBubbleSize = 96.0f;
static const CGFloat kAlertCardWidth = 176.0f;
static const CGFloat kAlertCardHeight = 46.0f;

@interface LuxCarSpeedBubbleView ()
@property (nonatomic, strong) UIView *bubbleCircle;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *unitLabel;
@property (nonatomic, strong) UIView *limitBadge;
@property (nonatomic, strong) UILabel *limitLabel;
@property (nonatomic, strong) UIView *alertCard;
@property (nonatomic, strong) UILabel *alertTitleLabel;
@property (nonatomic, strong) UILabel *alertDistanceLabel;
@property (nonatomic, assign) BOOL isOverspeed;
@property (nonatomic, assign) BOOL alertVisible;
@property (nonatomic, strong) NSArray<NSNumber *> *limitPresets;
@end

@implementation LuxCarSpeedBubbleView

- (instancetype)initWithInitialSpeedLimit:(NSInteger)limit {
    self = [super initWithFrame:CGRectMake(0, 0, kBubbleSize, kBubbleSize)];
    if (self) {
        _limitPresets = @[@50, @60, @70, @80, @90, @100, @120];
        _speedLimit = limit > 0 ? limit : 60;
        _isOverspeed = NO;
        _alertVisible = NO;
        _hudStyle = 0;
        [self setupUI];
        [self setupGestures];
        [self updateLimitUI];
    }
    return self;
}

- (void)setupUI {
    self.backgroundColor = [UIColor clearColor];
    self.clipsToBounds = NO;

    self.bubbleCircle = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kBubbleSize, kBubbleSize)];
    self.bubbleCircle.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.12 alpha:0.94];
    self.bubbleCircle.layer.cornerRadius = kBubbleSize / 2.0f;
    self.bubbleCircle.layer.borderWidth = 3.0f;
    self.bubbleCircle.layer.borderColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.95 alpha:0.95].CGColor;
    self.bubbleCircle.layer.shadowColor = [UIColor blackColor].CGColor;
    self.bubbleCircle.layer.shadowOpacity = 0.50f;
    self.bubbleCircle.layer.shadowRadius = 8.0f;
    self.bubbleCircle.layer.shadowOffset = CGSizeMake(0, 3);
    [self addSubview:self.bubbleCircle];

    self.speedLabel = [[UILabel alloc] initWithFrame:CGRectMake(6, 10, kBubbleSize - 12, 38)];
    self.speedLabel.text = @"0";
    self.speedLabel.textAlignment = NSTextAlignmentCenter;
    self.speedLabel.textColor = [UIColor whiteColor];
    self.speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:32.0f weight:UIFontWeightHeavy];
    self.speedLabel.adjustsFontSizeToFitWidth = YES;
    [self.bubbleCircle addSubview:self.speedLabel];

    self.unitLabel = [[UILabel alloc] initWithFrame:CGRectMake(6, 46, kBubbleSize - 12, 14)];
    self.unitLabel.text = @"km/h";
    self.unitLabel.textAlignment = NSTextAlignmentCenter;
    self.unitLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    self.unitLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightSemibold];
    [self.bubbleCircle addSubview:self.unitLabel];

    CGFloat badgeSize = 32.0f;
    self.limitBadge = [[UIView alloc] initWithFrame:CGRectMake((kBubbleSize - badgeSize) / 2.0f, kBubbleSize - badgeSize - 5.0f, badgeSize, badgeSize)];
    self.limitBadge.backgroundColor = [UIColor whiteColor];
    self.limitBadge.layer.cornerRadius = badgeSize / 2.0f;
    self.limitBadge.layer.borderWidth = 3.2f;
    self.limitBadge.layer.borderColor = [UIColor colorWithRed:0.86 green:0.12 blue:0.14 alpha:1.0].CGColor;
    [self.bubbleCircle addSubview:self.limitBadge];

    self.limitLabel = [[UILabel alloc] initWithFrame:self.limitBadge.bounds];
    self.limitLabel.textAlignment = NSTextAlignmentCenter;
    self.limitLabel.textColor = [UIColor blackColor];
    self.limitLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5f weight:UIFontWeightBold];
    self.limitLabel.adjustsFontSizeToFitWidth = YES;
    [self.limitBadge addSubview:self.limitLabel];

    // Attached VietMap Live alert card below the speed bubble
    self.alertCard = [[UIView alloc] initWithFrame:CGRectMake(-(kAlertCardWidth - kBubbleSize), kBubbleSize + 6.0f, kAlertCardWidth, kAlertCardHeight)];
    self.alertCard.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.13 alpha:0.95];
    self.alertCard.layer.cornerRadius = 14.0f;
    self.alertCard.layer.borderWidth = 2.0f;
    self.alertCard.layer.borderColor = [UIColor colorWithRed:0.96 green:0.62 blue:0.05 alpha:1.0].CGColor;
    self.alertCard.hidden = YES;
    [self addSubview:self.alertCard];

    self.alertTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 5, kAlertCardWidth - 20, 18)];
    self.alertTitleLabel.textColor = [UIColor whiteColor];
    self.alertTitleLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightBold];
    self.alertTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.alertCard addSubview:self.alertTitleLabel];

    self.alertDistanceLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 24, kAlertCardWidth - 20, 16)];
    self.alertDistanceLabel.textColor = [UIColor colorWithRed:0.99 green:0.75 blue:0.14 alpha:1.0];
    self.alertDistanceLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5f weight:UIFontWeightHeavy];
    [self.alertCard addSubview:self.alertDistanceLabel];
}

- (void)setupGestures {
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self addGestureRecognizer:tap];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [self addGestureRecognizer:pan];
}

- (void)applyHudStyle:(NSInteger)style {
    self.hudStyle = (style == 1) ? 1 : 0;
    if (self.hudStyle == 1) {
        // Style 2: Compact Vertical Capsule
        self.bubbleCircle.layer.cornerRadius = 20.0f;
        self.alertCard.frame = CGRectMake(0, kBubbleSize + 4.0f, kBubbleSize, 42.0f);
        self.alertTitleLabel.frame = CGRectMake(4, 4, kBubbleSize - 8, 16);
        self.alertTitleLabel.textAlignment = NSTextAlignmentCenter;
        self.alertDistanceLabel.frame = CGRectMake(4, 22, kBubbleSize - 8, 15);
        self.alertDistanceLabel.textAlignment = NSTextAlignmentCenter;
    } else {
        // Style 1: Circular Bubble + Attached Slide-out Card
        self.bubbleCircle.layer.cornerRadius = kBubbleSize / 2.0f;
        self.alertCard.frame = CGRectMake(-(kAlertCardWidth - kBubbleSize), kBubbleSize + 6.0f, kAlertCardWidth, kAlertCardHeight);
        self.alertTitleLabel.frame = CGRectMake(10, 5, kAlertCardWidth - 20, 18);
        self.alertTitleLabel.textAlignment = NSTextAlignmentLeft;
        self.alertDistanceLabel.frame = CGRectMake(10, 24, kAlertCardWidth - 20, 16);
        self.alertDistanceLabel.textAlignment = NSTextAlignmentLeft;
    }
}

- (void)setSpeedLimit:(NSInteger)speedLimit {
    _speedLimit = speedLimit;
    [self updateLimitUI];
}

- (void)updateLimitUI {
    self.limitLabel.text = [NSString stringWithFormat:@"%ld", (long)self.speedLimit];
}

- (void)applyOpacity:(CGFloat)opacity {
    self.alpha = MAX(0.35f, MIN(1.0f, opacity));
}

- (void)updateSpeedKmh:(NSInteger)kmh overspeed:(BOOL)overspeed {
    self.speedLabel.text = [NSString stringWithFormat:@"%ld", (long)MAX(0, kmh)];

    if (overspeed != self.isOverspeed) {
        self.isOverspeed = overspeed;
        [self updateOverspeedVisuals];
    }
}

- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active {
    self.alertVisible = active && (title.length > 0);
    self.alertCard.hidden = !self.alertVisible;
    if (self.alertVisible) {
        self.alertTitleLabel.text = title;
        self.alertDistanceLabel.text = (distance.length > 0) ? [NSString stringWithFormat:@"%@ · VietMap", distance] : @"VietMap Live";
    }
}

- (void)updateOverspeedVisuals {
    [self.bubbleCircle.layer removeAnimationForKey:@"luxcar.pulse"];
    if (self.isOverspeed) {
        self.bubbleCircle.layer.borderWidth = 4.2f;
        self.bubbleCircle.layer.borderColor = [UIColor colorWithRed:1.0 green:0.18 blue:0.18 alpha:1.0].CGColor;
        self.speedLabel.textColor = [UIColor colorWithRed:1.0 green:0.35 blue:0.32 alpha:1.0];

        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"borderColor"];
        pulse.fromValue = (id)[UIColor colorWithRed:1.0 green:0.18 blue:0.18 alpha:1.0].CGColor;
        pulse.toValue = (id)[UIColor colorWithRed:1.0 green:0.65 blue:0.20 alpha:1.0].CGColor;
        pulse.duration = 0.45;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [self.bubbleCircle.layer addAnimation:pulse forKey:@"luxcar.pulse"];
    } else {
        self.bubbleCircle.layer.borderWidth = 3.0f;
        self.bubbleCircle.layer.borderColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.95 alpha:0.95].CGColor;
        self.speedLabel.textColor = [UIColor whiteColor];
    }
}

- (void)handleTap:(UITapGestureRecognizer *)gesture {
    NSUInteger idx = [self.limitPresets indexOfObject:@(self.speedLimit)];
    NSUInteger nextIdx = (idx == NSNotFound) ? 0 : ((idx + 1) % self.limitPresets.count);
    self.speedLimit = [self.limitPresets[nextIdx] integerValue];
    if ([self.delegate respondsToSelector:@selector(speedBubble:didChangeSpeedLimit:)]) {
        [self.delegate speedBubble:self didChangeSpeedLimit:self.speedLimit];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    UIView *superview = self.superview;
    if (!superview) {
        return;
    }
    CGPoint translation = [gesture translationInView:superview];
    CGPoint newCenter = CGPointMake(self.center.x + translation.x, self.center.y + translation.y);
    CGFloat halfW = CGRectGetWidth(self.bounds) / 2.0f + 8.0f;
    CGFloat halfH = CGRectGetHeight(self.bounds) / 2.0f + 8.0f;
    newCenter.x = MAX(halfW, MIN(CGRectGetWidth(superview.bounds) - halfW, newCenter.x));
    newCenter.y = MAX(halfH, MIN(CGRectGetHeight(superview.bounds) - halfH, newCenter.y));
    self.center = newCenter;
    [gesture setTranslation:CGPointZero inView:superview];

    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        if ([self.delegate respondsToSelector:@selector(speedBubble:didFinishDraggingToCenter:inBounds:)]) {
            [self.delegate speedBubble:self didFinishDraggingToCenter:self.center inBounds:superview.bounds];
        }
    }
}

@end
