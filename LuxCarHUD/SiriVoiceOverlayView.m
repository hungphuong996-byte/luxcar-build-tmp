#import "SiriVoiceOverlayView.h"
#import <QuartzCore/QuartzCore.h>

@interface LuxCarSiriVoiceOverlayView ()
@property (nonatomic, strong) UIView *viviBarContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *orbContainer;
@property (nonatomic, strong) CAGradientLayer *orbGlowLayer;
@property (nonatomic, strong) CAGradientLayer *orbCoreLayer;
@property (nonatomic, strong) CAShapeLayer *orbInnerRing;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *transcriptLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, assign) BOOL isShowing;
@end

@implementation LuxCarSiriVoiceOverlayView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _isShowing = NO;
        self.backgroundColor = [UIColor clearColor];
        self.alpha = 0.0f;
        self.hidden = YES;
        [self setupUI];
    }
    return self;
}

// Pass touches above the compact ViVi bar straight through to Google Maps & VietMap Live!
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

- (void)setupUI {
    self.viviBarContainer = [[UIView alloc] initWithFrame:CGRectZero];
    self.viviBarContainer.backgroundColor = [UIColor colorWithRed:0.04 green:0.08 blue:0.15 alpha:0.88];
    self.viviBarContainer.layer.cornerRadius = 18.0f;
    self.viviBarContainer.layer.borderWidth = 1.2f;
    self.viviBarContainer.layer.borderColor = [UIColor colorWithRed:0.00 green:0.83 blue:1.00 alpha:0.55].CGColor;
    self.viviBarContainer.clipsToBounds = YES;
    [self addSubview:self.viviBarContainer];

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.blurView.alpha = 0.78f;
    [self.viviBarContainer addSubview:self.blurView];

    self.orbContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 56, 56)];
    self.orbContainer.backgroundColor = [UIColor clearColor];
    [self setupViViOrbLayers];
    [self.viviBarContainer addSubview:self.orbContainer];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.statusLabel.text = @"ViVi AI · Đang lắng nghe...";
    self.statusLabel.textColor = [UIColor colorWithRed:0.25 green:0.88 blue:1.00 alpha:1.0];
    self.statusLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightHeavy];
    self.statusLabel.numberOfLines = 1;
    [self.viviBarContainer addSubview:self.statusLabel];

    self.transcriptLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.transcriptLabel.text = @"Nói câu lệnh hoặc hỏi bất kỳ điều gì...";
    self.transcriptLabel.textColor = [UIColor whiteColor];
    self.transcriptLabel.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightSemibold];
    self.transcriptLabel.numberOfLines = 3;
    self.transcriptLabel.adjustsFontSizeToFitWidth = YES;
    self.transcriptLabel.minimumScaleFactor = 0.80f;
    [self.viviBarContainer addSubview:self.transcriptLabel];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *closeCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.0f weight:UIImageSymbolWeightBold];
    UIImage *closeImg = [UIImage systemImageNamed:@"xmark" withConfiguration:closeCfg];
    if (closeImg) {
        [self.closeButton setImage:[closeImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
        self.closeButton.tintColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    } else {
        [self.closeButton setTitle:@"X" forState:UIControlStateNormal];
        [self.closeButton setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
        self.closeButton.titleLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightBold];
    }
    self.closeButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    self.closeButton.layer.cornerRadius = 12.0f;
    [self.closeButton addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
    [self.viviBarContainer addSubview:self.closeButton];
}

- (void)setupViViOrbLayers {
    // VinFast ViVi signature Cyan-Blue glowing aura
    self.orbGlowLayer = [CAGradientLayer layer];
    self.orbGlowLayer.type = kCAGradientLayerRadial;
    self.orbGlowLayer.colors = @[
        (id)[UIColor colorWithRed:0.00 green:0.85 blue:1.00 alpha:0.75].CGColor,
        (id)[UIColor colorWithRed:0.12 green:0.45 blue:1.00 alpha:0.40].CGColor,
        (id)[UIColor clearColor].CGColor
    ];
    self.orbGlowLayer.startPoint = CGPointMake(0.5f, 0.5f);
    self.orbGlowLayer.endPoint = CGPointMake(1.0f, 1.0f);
    [self.orbContainer.layer addSublayer:self.orbGlowLayer];

    self.orbCoreLayer = [CAGradientLayer layer];
    self.orbCoreLayer.colors = @[
        (id)[UIColor colorWithRed:0.00 green:0.90 blue:1.00 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.12 green:0.48 blue:1.00 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.35 green:0.25 blue:0.95 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.00 green:0.85 blue:0.78 alpha:1.0].CGColor
    ];
    self.orbCoreLayer.startPoint = CGPointMake(0.0f, 0.0f);
    self.orbCoreLayer.endPoint = CGPointMake(1.0f, 1.0f);
    self.orbCoreLayer.masksToBounds = YES;
    [self.orbContainer.layer addSublayer:self.orbCoreLayer];

    self.orbInnerRing = [CAShapeLayer layer];
    self.orbInnerRing.fillColor = [UIColor clearColor].CGColor;
    self.orbInnerRing.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.80].CGColor;
    self.orbInnerRing.lineWidth = 1.8f;
    [self.orbContainer.layer addSublayer:self.orbInnerRing];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat w = CGRectGetWidth(b);
    CGFloat h = CGRectGetHeight(b);
    if (w < 100.0f || h < 100.0f) return;

    // Compact bottom bar right above Apple CarPlay Dock — keeps Top Google Maps 100% visible!
    CGFloat dockReserve = MAX(52.0f, roundf(h * 0.115f));
    CGFloat barH = MIN(104.0f, MAX(84.0f, roundf(h * 0.215f)));
    CGFloat padX = 10.0f;
    self.viviBarContainer.frame = CGRectMake(padX, h - dockReserve - barH - 6.0f, w - padX * 2.0f, barH);
    self.blurView.frame = self.viviBarContainer.bounds;

    CGFloat bw = self.viviBarContainer.bounds.size.width;
    CGFloat bh = self.viviBarContainer.bounds.size.height;

    CGFloat orbSize = MIN(56.0f, bh - 24.0f);
    self.orbContainer.bounds = CGRectMake(0, 0, orbSize, orbSize);
    self.orbContainer.center = CGPointMake(14.0f + orbSize * 0.5f, bh * 0.5f);

    CGRect ob = self.orbContainer.bounds;
    self.orbGlowLayer.frame = CGRectInset(ob, -12.0f, -12.0f);
    self.orbGlowLayer.cornerRadius = CGRectGetWidth(self.orbGlowLayer.bounds) * 0.5f;

    CGRect coreFrame = CGRectInset(ob, 6.0f, 6.0f);
    self.orbCoreLayer.frame = coreFrame;
    self.orbCoreLayer.cornerRadius = CGRectGetWidth(coreFrame) * 0.5f;
    self.orbInnerRing.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(coreFrame, 3.0f, 3.0f)].CGPath;

    self.closeButton.frame = CGRectMake(bw - 32.0f, 8.0f, 24.0f, 24.0f);

    CGFloat textX = CGRectGetMaxX(self.orbContainer.frame) + 12.0f;
    CGFloat textW = bw - textX - 38.0f;
    self.statusLabel.frame = CGRectMake(textX, 10.0f, textW, 18.0f);
    self.transcriptLabel.frame = CGRectMake(textX, 30.0f, bw - textX - 14.0f, bh - 38.0f);
}

- (void)showListeningWithStatus:(NSString *)status transcript:(NSString *)transcript {
    self.statusLabel.text = status.length > 0 ? status : @"ViVi AI · Đang lắng nghe";
    self.transcriptLabel.text = transcript.length > 0 ? transcript : @"Đang nghe lệnh tiếng Việt...";

    if (!self.isShowing) {
        self.isShowing = YES;
        self.hidden = NO;
        [self startOrbAnimations];
        self.viviBarContainer.transform = CGAffineTransformMakeTranslation(0, 24.0f);
        [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.alpha = 1.0f;
            self.viviBarContainer.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)updateAudioLevel:(CGFloat)normalizedLevel {
    CGFloat clamped = MAX(0.0f, MIN(1.0f, normalizedLevel));
    CGFloat scale = 1.0f + clamped * 0.28f;
    [UIView animateWithDuration:0.08 animations:^{
        self.orbContainer.transform = CGAffineTransformMakeScale(scale, scale);
    }];
}

- (void)showReplyWithStatus:(NSString *)status text:(NSString *)replyText {
    if (status.length > 0) {
        self.statusLabel.text = status;
    } else if (self.statusLabel.text.length > 0 && [self.statusLabel.text containsString:@"·"]) {
        NSString *prefix = [[self.statusLabel.text componentsSeparatedByString:@"·"].firstObject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        self.statusLabel.text = [NSString stringWithFormat:@"%@ · Đang trả lời", prefix.length > 0 ? prefix : @"Trợ lý AI"];
    } else {
        self.statusLabel.text = @"Trợ lý AI · Đang trả lời";
    }
    self.transcriptLabel.text = replyText ?: @"";
    [UIView animateWithDuration:0.15 animations:^{
        self.orbContainer.transform = CGAffineTransformIdentity;
    }];
}

- (void)showReplyText:(NSString *)replyText {
    [self showReplyWithStatus:nil text:replyText];
}

- (void)dismiss {
    if (!self.isShowing) {
        self.hidden = YES;
        return;
    }
    self.isShowing = NO;
    [self stopOrbAnimations];
    [UIView animateWithDuration:0.20 animations:^{
        self.alpha = 0.0f;
        self.viviBarContainer.transform = CGAffineTransformMakeTranslation(0, 20.0f);
    } completion:^(BOOL finished) {
        if (!self.isShowing) {
            self.hidden = YES;
            self.viviBarContainer.transform = CGAffineTransformIdentity;
        }
    }];
}

- (void)startOrbAnimations {
    [self stopOrbAnimations];
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0;
    spin.toValue = @(M_PI * 2.0);
    spin.duration = 2.8;
    spin.repeatCount = HUGE_VALF;
    [self.orbCoreLayer addAnimation:spin forKey:@"luxcarSpin"];

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pulse.fromValue = @0.92;
    pulse.toValue = @1.14;
    pulse.duration = 1.05;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    [self.orbGlowLayer addAnimation:pulse forKey:@"luxcarPulse"];
}

- (void)stopOrbAnimations {
    [self.orbCoreLayer removeAllAnimations];
    [self.orbGlowLayer removeAllAnimations];
}

- (void)handleTap {
    if (self.onDismissTapped) {
        self.onDismissTapped();
    }
}

@end
