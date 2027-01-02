#import "NativeLeftWidgetView.h"
#import <QuartzCore/QuartzCore.h>

@interface LuxCarNativeLeftWidgetView ()

@property (nonatomic, strong) UIVisualEffectView *glassBackdrop;
@property (nonatomic, strong) UIView *topHeaderBar;
@property (nonatomic, strong) UILabel *appBadgeLabel;
@property (nonatomic, strong) UIButton *micMiniButton;

// Mode A: Bottom-left shows VIETMAP LIVE (when Top is Google Maps)
@property (nonatomic, strong) UIView *vietmapContentView;
@property (nonatomic, strong) UILabel *speedValueLabel;
@property (nonatomic, strong) UILabel *speedUnitLabel;
@property (nonatomic, strong) UIButton *speedLimitBadge;
@property (nonatomic, strong) UIView *alertBannerView;
@property (nonatomic, strong) UILabel *alertTitleLabel;
@property (nonatomic, strong) UILabel *alertDistanceLabel;

// Mode B: Bottom-left shows GOOGLE MAPS (when Top is VietMap Live)
@property (nonatomic, strong) UIView *gmapsContentView;
@property (nonatomic, strong) UILabel *gmapsSubtitleLabel;
@property (nonatomic, strong) UIButton *quickGasButton;
@property (nonatomic, strong) UIButton *quickParkingButton;

// Bottom proportional swap button
@property (nonatomic, strong) UIButton *swapTopButton;

@property (nonatomic, assign) NSInteger currentSpeedLimit;
@property (nonatomic, assign) BOOL alertActive;

@end

@implementation LuxCarNativeLeftWidgetView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentSpeedLimit = 60;
        _primaryTopApp = 0; // Default: Google Maps on top, VietMap Live in bottom-left
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 16.0f;
        self.backgroundColor = [UIColor colorWithRed:0.08 green:0.12 blue:0.19 alpha:0.94];
        [self buildUI];
        [self applyPrimaryTopApp:0 animated:NO];
    }
    return self;
}

- (void)buildUI {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.glassBackdrop = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.glassBackdrop.alpha = 0.85f;
    [self addSubview:self.glassBackdrop];

    // Header
    self.topHeaderBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.topHeaderBar.backgroundColor = [UIColor clearColor];
    [self addSubview:self.topHeaderBar];

    self.appBadgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.appBadgeLabel.textColor = [UIColor whiteColor];
    self.appBadgeLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightHeavy];
    self.appBadgeLabel.layer.cornerRadius = 7.0f;
    self.appBadgeLabel.clipsToBounds = YES;
    self.appBadgeLabel.textAlignment = NSTextAlignmentCenter;
    [self.topHeaderBar addSubview:self.appBadgeLabel];

    self.micMiniButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.micMiniButton setTitle:@"🎙 AI" forState:UIControlStateNormal];
    [self.micMiniButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.micMiniButton.titleLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightBold];
    self.micMiniButton.backgroundColor = [UIColor colorWithRed:0.08 green:0.42 blue:0.26 alpha:1.0];
    self.micMiniButton.layer.cornerRadius = 7.0f;
    self.micMiniButton.layer.borderWidth = 1.0f;
    self.micMiniButton.layer.borderColor = [UIColor colorWithRed:0.20 green:0.75 blue:0.48 alpha:0.85].CGColor;
    [self.micMiniButton addTarget:self action:@selector(handleMicTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topHeaderBar addSubview:self.micMiniButton];

    // Mode A: VietMap Live content
    self.vietmapContentView = [[UIView alloc] initWithFrame:CGRectZero];
    self.vietmapContentView.backgroundColor = [UIColor clearColor];
    [self addSubview:self.vietmapContentView];

    self.speedValueLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.speedValueLabel.text = @"0";
    self.speedValueLabel.textColor = [UIColor whiteColor];
    self.speedValueLabel.textAlignment = NSTextAlignmentCenter;
    [self.vietmapContentView addSubview:self.speedValueLabel];

    self.speedUnitLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.speedUnitLabel.text = @"km/h";
    self.speedUnitLabel.textColor = [UIColor colorWithWhite:0.74 alpha:1.0];
    self.speedUnitLabel.textAlignment = NSTextAlignmentCenter;
    [self.vietmapContentView addSubview:self.speedUnitLabel];

    self.speedLimitBadge = [UIButton buttonWithType:UIButtonTypeCustom];
    self.speedLimitBadge.backgroundColor = [UIColor whiteColor];
    [self.speedLimitBadge setTitle:@"60" forState:UIControlStateNormal];
    [self.speedLimitBadge setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    self.speedLimitBadge.layer.borderColor = [UIColor colorWithRed:0.86 green:0.12 blue:0.14 alpha:1.0].CGColor;
    self.speedLimitBadge.layer.borderWidth = 3.5f;
    [self.speedLimitBadge addTarget:self action:@selector(handleCycleSpeedLimit) forControlEvents:UIControlEventTouchUpInside];
    [self.vietmapContentView addSubview:self.speedLimitBadge];

    self.alertBannerView = [[UIView alloc] initWithFrame:CGRectZero];
    self.alertBannerView.backgroundColor = [UIColor colorWithRed:0.10 green:0.20 blue:0.32 alpha:0.90];
    self.alertBannerView.layer.cornerRadius = 8.0f;
    self.alertBannerView.clipsToBounds = YES;
    [self.vietmapContentView addSubview:self.alertBannerView];

    self.alertTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.alertTitleLabel.text = @"🛡 VietMap Live · Sẵn sàng cảnh báo";
    self.alertTitleLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.alertTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.alertTitleLabel.numberOfLines = 1;
    self.alertTitleLabel.adjustsFontSizeToFitWidth = YES;
    self.alertTitleLabel.minimumScaleFactor = 0.72f;
    [self.alertBannerView addSubview:self.alertTitleLabel];

    self.alertDistanceLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.alertDistanceLabel.text = @"";
    self.alertDistanceLabel.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.32 alpha:1.0];
    self.alertDistanceLabel.textAlignment = NSTextAlignmentCenter;
    self.alertDistanceLabel.hidden = YES;
    [self.alertBannerView addSubview:self.alertDistanceLabel];

    // Mode B: Google Maps content
    self.gmapsContentView = [[UIView alloc] initWithFrame:CGRectZero];
    self.gmapsContentView.backgroundColor = [UIColor clearColor];
    [self addSubview:self.gmapsContentView];

    self.gmapsSubtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.gmapsSubtitleLabel.text = @"Google Maps gốc\nChạm đổi lên nửa trên hoặc tìm nhanh";
    self.gmapsSubtitleLabel.textColor = [UIColor colorWithWhite:0.86 alpha:1.0];
    self.gmapsSubtitleLabel.textAlignment = NSTextAlignmentCenter;
    self.gmapsSubtitleLabel.numberOfLines = 2;
    self.gmapsSubtitleLabel.adjustsFontSizeToFitWidth = YES;
    self.gmapsSubtitleLabel.minimumScaleFactor = 0.75f;
    [self.gmapsContentView addSubview:self.gmapsSubtitleLabel];

    self.quickGasButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.quickGasButton setTitle:@"⛽ Trạm xăng" forState:UIControlStateNormal];
    [self.quickGasButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.quickGasButton.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.92];
    self.quickGasButton.layer.cornerRadius = 8.0f;
    [self.quickGasButton addTarget:self action:@selector(handleQuickGas) forControlEvents:UIControlEventTouchUpInside];
    [self.gmapsContentView addSubview:self.quickGasButton];

    self.quickParkingButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.quickParkingButton setTitle:@"🅿 Bãi đỗ xe" forState:UIControlStateNormal];
    [self.quickParkingButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.quickParkingButton.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.92];
    self.quickParkingButton.layer.cornerRadius = 8.0f;
    [self.quickParkingButton addTarget:self action:@selector(handleQuickParking) forControlEvents:UIControlEventTouchUpInside];
    [self.gmapsContentView addSubview:self.quickParkingButton];

    // Swap button at bottom (UIButtonTypeCustom avoids CarPlay focus white washout!)
    self.swapTopButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.swapTopButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.swapTopButton.layer.cornerRadius = 9.0f;
    self.swapTopButton.layer.borderWidth = 1.0f;
    self.swapTopButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
    self.swapTopButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.swapTopButton.titleLabel.minimumScaleFactor = 0.78f;
    [self.swapTopButton addTarget:self action:@selector(handleSwapTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.swapTopButton];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat w = b.size.width;
    CGFloat h = b.size.height;
    if (w < 40.0f || h < 40.0f) {
        return;
    }

    self.glassBackdrop.frame = b;

    // Proportional padding and bar heights based on actual CarPlay widget tile dimensions
    CGFloat pad = MAX(6.0f, MIN(12.0f, w * 0.045f));
    CGFloat headerH = MAX(22.0f, MIN(30.0f, h * 0.14f));
    CGFloat swapBtnH = MAX(28.0f, MIN(38.0f, h * 0.19f));

    self.topHeaderBar.frame = CGRectMake(pad, pad, w - pad * 2.0f, headerH);
    CGFloat micW = MAX(48.0f, MIN(74.0f, (w - pad * 2.0f) * 0.34f));
    self.micMiniButton.frame = CGRectMake(self.topHeaderBar.bounds.size.width - micW, 0, micW, headerH);
    self.appBadgeLabel.frame = CGRectMake(0, 0, self.topHeaderBar.bounds.size.width - micW - 6.0f, headerH);
    self.appBadgeLabel.font = [UIFont systemFontOfSize:MAX(9.5f, MIN(12.0f, headerH * 0.44f)) weight:UIFontWeightHeavy];
    self.micMiniButton.titleLabel.font = [UIFont systemFontOfSize:MAX(9.5f, MIN(11.5f, headerH * 0.42f)) weight:UIFontWeightBold];

    self.swapTopButton.frame = CGRectMake(pad, h - pad - swapBtnH, w - pad * 2.0f, swapBtnH);
    self.swapTopButton.titleLabel.font = [UIFont systemFontOfSize:MAX(10.5f, MIN(13.5f, swapBtnH * 0.38f)) weight:UIFontWeightBold];

    CGFloat contentY = CGRectGetMaxY(self.topHeaderBar.frame) + 6.0f;
    CGFloat contentH = MAX(20.0f, CGRectGetMinY(self.swapTopButton.frame) - contentY - 6.0f);
    CGRect contentFrame = CGRectMake(pad, contentY, w - pad * 2.0f, contentH);
    self.vietmapContentView.frame = contentFrame;
    self.gmapsContentView.frame = contentFrame;

    // Proportional layout for Mode A (VietMap Live)
    CGFloat cw = contentFrame.size.width;
    CGFloat ch = contentFrame.size.height;
    CGFloat alertH = MAX(22.0f, MIN(34.0f, ch * 0.32f));
    CGFloat speedRowH = MAX(26.0f, ch - alertH - 6.0f);
    CGFloat badgeSize = MAX(32.0f, MIN(52.0f, MIN(speedRowH * 0.88f, cw * 0.30f)));

    CGFloat speedBlockW = cw - badgeSize - 10.0f;
    CGFloat unitH = MAX(12.0f, speedRowH * 0.24f);
    self.speedValueLabel.frame = CGRectMake(0, 0, speedBlockW, speedRowH - unitH);
    self.speedValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:MAX(22.0f, MIN(44.0f, (speedRowH - unitH) * 0.88f)) weight:UIFontWeightHeavy];
    self.speedUnitLabel.frame = CGRectMake(0, speedRowH - unitH - 2.0f, speedBlockW, unitH);
    self.speedUnitLabel.font = [UIFont systemFontOfSize:MAX(9.5f, MIN(12.0f, unitH * 0.78f)) weight:UIFontWeightSemibold];

    self.speedLimitBadge.frame = CGRectMake(cw - badgeSize, (speedRowH - badgeSize) * 0.5f, badgeSize, badgeSize);
    self.speedLimitBadge.layer.cornerRadius = badgeSize * 0.5f;
    self.speedLimitBadge.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:MAX(12.0f, MIN(19.0f, badgeSize * 0.38f)) weight:UIFontWeightHeavy];

    self.alertBannerView.frame = CGRectMake(0, speedRowH + 6.0f, cw, alertH);
    if (self.alertActive && self.alertDistanceLabel.text.length > 0) {
        self.alertDistanceLabel.hidden = NO;
        CGFloat distW = MAX(42.0f, cw * 0.26f);
        self.alertTitleLabel.frame = CGRectMake(6.0f, 0, cw - distW - 10.0f, alertH);
        self.alertDistanceLabel.frame = CGRectMake(cw - distW - 4.0f, 0, distW, alertH);
        self.alertDistanceLabel.font = [UIFont monospacedDigitSystemFontOfSize:MAX(10.0f, MIN(12.5f, alertH * 0.42f)) weight:UIFontWeightHeavy];
    } else {
        self.alertDistanceLabel.hidden = YES;
        self.alertTitleLabel.frame = CGRectMake(6.0f, 0, cw - 12.0f, alertH);
    }
    self.alertTitleLabel.font = [UIFont systemFontOfSize:MAX(10.0f, MIN(12.5f, alertH * 0.42f)) weight:UIFontWeightBold];

    // Proportional layout for Mode B (Google Maps)
    CGFloat quickH = MAX(24.0f, MIN(34.0f, ch * 0.36f));
    CGFloat subH = MAX(20.0f, ch - quickH - 6.0f);
    self.gmapsSubtitleLabel.frame = CGRectMake(2.0f, 0, cw - 4.0f, subH);
    self.gmapsSubtitleLabel.font = [UIFont systemFontOfSize:MAX(10.5f, MIN(13.0f, subH * 0.30f)) weight:UIFontWeightMedium];

    CGFloat halfW = (cw - 6.0f) * 0.5f;
    self.quickGasButton.frame = CGRectMake(0, subH + 6.0f, halfW, quickH);
    self.quickParkingButton.frame = CGRectMake(halfW + 6.0f, subH + 6.0f, halfW, quickH);
    UIFont *quickFont = [UIFont systemFontOfSize:MAX(10.0f, MIN(12.5f, quickH * 0.40f)) weight:UIFontWeightBold];
    self.quickGasButton.titleLabel.font = quickFont;
    self.quickParkingButton.titleLabel.font = quickFont;
}

- (void)applyPrimaryTopApp:(NSInteger)primaryTopApp animated:(BOOL)animated {
    self.primaryTopApp = (primaryTopApp == 1) ? 1 : 0;
    BOOL showVietMapInLeft = (self.primaryTopApp == 0);

    dispatch_block_t updates = ^{
        self.vietmapContentView.hidden = !showVietMapInLeft;
        self.gmapsContentView.hidden = showVietMapInLeft;

        if (showVietMapInLeft) {
            self.appBadgeLabel.text = @"VIETMAP LIVE";
            self.appBadgeLabel.backgroundColor = [UIColor colorWithRed:0.06 green:0.36 blue:0.52 alpha:1.0];
            [self.swapTopButton setTitle:@"⇄ Đưa VietMap lên trên" forState:UIControlStateNormal];
            self.swapTopButton.backgroundColor = [UIColor colorWithRed:0.08 green:0.32 blue:0.48 alpha:1.0];
        } else {
            self.appBadgeLabel.text = @"GOOGLE MAPS";
            self.appBadgeLabel.backgroundColor = [UIColor colorWithRed:0.10 green:0.30 blue:0.68 alpha:1.0];
            [self.swapTopButton setTitle:@"⇄ Đưa Google Maps lên trên" forState:UIControlStateNormal];
            self.swapTopButton.backgroundColor = [UIColor colorWithRed:0.10 green:0.30 blue:0.68 alpha:1.0];
        }
        [self setNeedsLayout];
    };

    if (animated) {
        [UIView transitionWithView:self
                          duration:0.22
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:updates
                        completion:nil];
    } else {
        updates();
    }
}

- (void)updateSpeedKmh:(NSInteger)kmh speedLimit:(NSInteger)limit overspeed:(BOOL)overspeed {
    self.currentSpeedLimit = limit;
    self.speedValueLabel.text = [NSString stringWithFormat:@"%ld", (long)kmh];
    [self.speedLimitBadge setTitle:[NSString stringWithFormat:@"%ld", (long)limit] forState:UIControlStateNormal];

    if (overspeed) {
        self.speedValueLabel.textColor = [UIColor colorWithRed:1.0 green:0.32 blue:0.28 alpha:1.0];
        self.layer.borderWidth = 2.0f;
        self.layer.borderColor = [UIColor colorWithRed:0.95 green:0.22 blue:0.20 alpha:0.95].CGColor;
    } else {
        self.speedValueLabel.textColor = [UIColor whiteColor];
        self.layer.borderWidth = 0.0f;
        self.layer.borderColor = [UIColor clearColor].CGColor;
    }
}

- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active {
    self.alertActive = (active && title.length > 0);
    if (self.alertActive) {
        self.alertTitleLabel.text = title;
        self.alertDistanceLabel.text = distance ?: @"";
        self.alertBannerView.backgroundColor = [UIColor colorWithRed:0.78 green:0.16 blue:0.14 alpha:0.95];
    } else {
        self.alertTitleLabel.text = @"🛡 VietMap Live · Đang theo dõi";
        self.alertDistanceLabel.text = @"";
        self.alertBannerView.backgroundColor = [UIColor colorWithRed:0.10 green:0.20 blue:0.32 alpha:0.88];
    }
    [self setNeedsLayout];
}

- (void)refreshAssistantLabel:(NSString *)assistantName {
    NSString *name = (assistantName.length > 0 && assistantName.length <= 8) ? assistantName : @"AI";
    [self.micMiniButton setTitle:[NSString stringWithFormat:@"🎙 %@", name] forState:UIControlStateNormal];
}

#pragma mark - Actions

- (void)handleSwapTapped {
    if ([self.delegate respondsToSelector:@selector(nativeLeftWidgetDidRequestSwapTopApp:)]) {
        [self.delegate nativeLeftWidgetDidRequestSwapTopApp:self];
    }
}

- (void)handleCycleSpeedLimit {
    NSArray<NSNumber *> *presets = @[@50, @60, @70, @80, @90, @100, @120];
    NSUInteger idx = [presets indexOfObject:@(self.currentSpeedLimit)];
    NSInteger nextLimit = (idx == NSNotFound) ? 60 : [presets[(idx + 1) % presets.count] integerValue];
    self.currentSpeedLimit = nextLimit;
    [self.speedLimitBadge setTitle:[NSString stringWithFormat:@"%ld", (long)nextLimit] forState:UIControlStateNormal];
    if ([self.delegate respondsToSelector:@selector(nativeLeftWidget:didChangeSpeedLimit:)]) {
        [self.delegate nativeLeftWidget:self didChangeSpeedLimit:nextLimit];
    }
}

- (void)handleMicTapped {
    if ([self.delegate respondsToSelector:@selector(nativeLeftWidgetDidRequestVoiceAI:)]) {
        [self.delegate nativeLeftWidgetDidRequestVoiceAI:self];
    }
}

- (void)handleQuickGas {
    if ([self.delegate respondsToSelector:@selector(nativeLeftWidget:didRequestQuickGoogleMapsQuery:)]) {
        [self.delegate nativeLeftWidget:self didRequestQuickGoogleMapsQuery:@"tram xang"];
    }
}

- (void)handleQuickParking {
    if ([self.delegate respondsToSelector:@selector(nativeLeftWidget:didRequestQuickGoogleMapsQuery:)]) {
        [self.delegate nativeLeftWidget:self didRequestQuickGoogleMapsQuery:@"bai do xe"];
    }
}

@end
