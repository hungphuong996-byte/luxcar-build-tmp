#import "DashboardOverlayView.h"
#import "SteeringVoiceController.h"
#import "SiriVoiceOverlayView.h"
#import "PreferencesManager.h"
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat kControlStripHeight = 30.0f;
static const CGFloat kTileHeaderHeight = 24.0f;

@interface LuxCarDashboardOverlayView () <LuxCarSteeringVoiceDelegate>

@property (nonatomic, assign) LuxCarSlotArrangement arrangement;
@property (nonatomic, assign) BOOL isCollapsed;
@property (nonatomic, assign) CGFloat dockReserveHeight;
@property (nonatomic, assign) CGFloat splitVerticalOffset;
@property (nonatomic, assign) NSInteger expandedModuleRaw; // -1 means 3-slot mode

@property (nonatomic, strong) UIView *youtubeTile;
@property (nonatomic, strong) WKWebView *youtubeWebView;

@property (nonatomic, strong) UIView *googleMapsTile;
@property (nonatomic, strong) WKWebView *googleMapsWebView;

@property (nonatomic, strong) UIView *vietmapCompactTile;
@property (nonatomic, strong) UILabel *vmSpeedLabel;
@property (nonatomic, strong) UILabel *vmLimitLabel;
@property (nonatomic, strong) UIView *vmAlertContainer;
@property (nonatomic, strong) UILabel *vmAlertTitleLabel;
@property (nonatomic, strong) UILabel *vmAlertDistanceLabel;

@property (nonatomic, strong) UIView *controlStrip;
@property (nonatomic, strong) UIButton *micButton;
@property (nonatomic, strong) UIButton *restorePillButton;
@property (nonatomic, strong) UILabel *bannerLabel;
@property (nonatomic, strong) LuxCarSiriVoiceOverlayView *siriOverlay;
@property (nonatomic, assign) BOOL hasPausedYouTubeForVoice;

@property (nonatomic, strong) LuxCarSteeringVoiceController *voiceController;
@property (nonatomic, strong, nullable) NSTimer *bannerTimer;

@end

@implementation LuxCarDashboardOverlayView

- (instancetype)initWithFrame:(CGRect)frame arrangement:(LuxCarSlotArrangement)arrangement {
    self = [super initWithFrame:frame];
    if (self) {
        _arrangement = arrangement;
        _isCollapsed = NO;
        _dockReserveHeight = 52.0f;
        _splitVerticalOffset = 0.0f;
        _expandedModuleRaw = -1;
        _voiceController = [[LuxCarSteeringVoiceController alloc] init];
        _voiceController.delegate = self;

        self.backgroundColor = [UIColor clearColor];
        [self buildTiles];
        [self buildControlStrip];
        [self buildRestorePill];
        [self buildBanner];
        [self buildSiriOverlay];
        [self relayoutAnimated:NO];
    }
    return self;
}

#pragma mark - Hit-test Passthrough

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        // Any tap on transparent background (native VietMap Live top area or bottom Apple Dock) passes right through!
        return nil;
    }
    return hit;
}

#pragma mark - UI Construction

- (WKWebView *)makeLightweightWebViewWithAdFilter:(BOOL)adFilter {
    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    cfg.allowsPictureInPictureMediaPlayback = YES;
    cfg.websiteDataStore = [WKWebsiteDataStore defaultDataStore];

    WKWebView *wv = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    wv.opaque = NO;
    wv.backgroundColor = [UIColor blackColor];
    wv.scrollView.backgroundColor = [UIColor blackColor];

    if (adFilter) {
        NSString *rules = @"[{\"trigger\":{\"url-filter\":\".*(doubleclick\\\\.net|googlesyndication\\\\.com|googleadservices\\\\.com|youtube\\\\.com/pagead/|youtube\\\\.com/api/stats/ads).*\"},\"action\":{\"type\":\"block\"}}]";
        [[WKContentRuleListStore defaultStore] compileContentRuleListForIdentifier:@"LuxCarHUDLightAdFilter"
                                                            encodedContentRuleList:rules
                                                                 completionHandler:^(WKContentRuleList *ruleList, NSError *error) {
            if (ruleList && !error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [wv.configuration.userContentController addContentRuleList:ruleList];
                });
            }
        }];
    }
    return wv;
}

- (UIView *)makeTileHeaderForTitle:(NSString *)title
                        badgeColor:(UIColor *)badgeColor
                         moduleTag:(NSInteger)tag
                      includeReload:(BOOL)includeReload {
    CGFloat initW = 200.0f;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, initW, kTileHeaderHeight)];
    bar.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.12 alpha:0.95];
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(6, 2, 100, kTileHeaderHeight - 4)];
    lbl.text = [NSString stringWithFormat:@"  %@", title];
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightBold];
    lbl.backgroundColor = badgeColor;
    lbl.layer.cornerRadius = 6.0f;
    lbl.clipsToBounds = YES;
    [bar addSubview:lbl];

    UIButton *expandBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    expandBtn.tag = tag;
    [expandBtn setTitle:@"⤢" forState:UIControlStateNormal];
    [expandBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    expandBtn.titleLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightBold];
    expandBtn.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
    expandBtn.layer.cornerRadius = 6.0f;
    expandBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    expandBtn.frame = CGRectMake(initW - 28.0f, 2, 24, kTileHeaderHeight - 4);
    [expandBtn addTarget:self action:@selector(handleExpandTile:) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:expandBtn];

    UIButton *promoteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    promoteBtn.tag = tag;
    [promoteBtn setTitle:@"⬆" forState:UIControlStateNormal];
    [promoteBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    promoteBtn.titleLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightBold];
    promoteBtn.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
    promoteBtn.layer.cornerRadius = 6.0f;
    promoteBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    promoteBtn.frame = CGRectMake(initW - 56.0f, 2, 24, kTileHeaderHeight - 4);
    [promoteBtn addTarget:self action:@selector(handlePromoteTile:) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:promoteBtn];

    if (includeReload) {
        UIButton *reloadBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        reloadBtn.tag = tag;
        [reloadBtn setTitle:@"↻" forState:UIControlStateNormal];
        [reloadBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        reloadBtn.titleLabel.font = [UIFont systemFontOfSize:11.0f weight:UIFontWeightBold];
        reloadBtn.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
        reloadBtn.layer.cornerRadius = 6.0f;
        reloadBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        reloadBtn.frame = CGRectMake(initW - 84.0f, 2, 24, kTileHeaderHeight - 4);
        [reloadBtn addTarget:self action:@selector(handleReloadTile:) forControlEvents:UIControlEventTouchUpInside];
        [bar addSubview:reloadBtn];
    }

    return bar;
}

- (void)buildTiles {
    // 1. YouTube Tile
    self.youtubeTile = [[UIView alloc] initWithFrame:CGRectZero];
    self.youtubeTile.backgroundColor = [UIColor blackColor];
    self.youtubeTile.layer.cornerRadius = 14.0f;
    self.youtubeTile.layer.borderWidth = 1.5f;
    self.youtubeTile.layer.borderColor = [UIColor colorWithRed:0.86 green:0.16 blue:0.18 alpha:0.85].CGColor;
    self.youtubeTile.clipsToBounds = YES;

    UIView *ytBar = [self makeTileHeaderForTitle:@"YouTube"
                                      badgeColor:[UIColor colorWithRed:0.80 green:0.11 blue:0.13 alpha:1.0]
                                       moduleTag:LuxCarModuleYouTube
                                   includeReload:YES];
    ytBar.tag = 9001;
    [self.youtubeTile addSubview:ytBar];

    self.youtubeWebView = [self makeLightweightWebViewWithAdFilter:YES];
    [self.youtubeTile addSubview:self.youtubeWebView];
    [self.youtubeWebView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://m.youtube.com"]]];
    [self addSubview:self.youtubeTile];

    // 2. Google Maps Tile
    self.googleMapsTile = [[UIView alloc] initWithFrame:CGRectZero];
    self.googleMapsTile.backgroundColor = [UIColor colorWithRed:0.07 green:0.13 blue:0.20 alpha:1.0];
    self.googleMapsTile.layer.cornerRadius = 14.0f;
    self.googleMapsTile.layer.borderWidth = 1.5f;
    self.googleMapsTile.layer.borderColor = [UIColor colorWithRed:0.15 green:0.46 blue:0.92 alpha:0.85].CGColor;
    self.googleMapsTile.clipsToBounds = YES;

    UIView *gmBar = [self makeTileHeaderForTitle:@"Google Maps"
                                      badgeColor:[UIColor colorWithRed:0.11 green:0.32 blue:0.84 alpha:1.0]
                                       moduleTag:LuxCarModuleGoogleMaps
                                   includeReload:YES];
    gmBar.tag = 9002;
    [self.googleMapsTile addSubview:gmBar];

    self.googleMapsWebView = [self makeLightweightWebViewWithAdFilter:NO];
    [self.googleMapsTile addSubview:self.googleMapsWebView];
    [self.googleMapsWebView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://www.google.com/maps"]]];
    [self addSubview:self.googleMapsTile];

    // 3. Compact VietMap HUD Card (used whenever VietMap is moved to a bottom slot so YouTube 16:9 or Google Maps 58% takes TOP)
    self.vietmapCompactTile = [[UIView alloc] initWithFrame:CGRectZero];
    self.vietmapCompactTile.backgroundColor = [UIColor colorWithRed:0.06 green:0.09 blue:0.15 alpha:0.96];
    self.vietmapCompactTile.layer.cornerRadius = 14.0f;
    self.vietmapCompactTile.layer.borderWidth = 1.8f;
    self.vietmapCompactTile.layer.borderColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.95 alpha:0.90].CGColor;
    self.vietmapCompactTile.clipsToBounds = YES;

    UIView *vmBar = [self makeTileHeaderForTitle:@"VietMap HUD"
                                      badgeColor:[UIColor colorWithRed:0.08 green:0.50 blue:0.65 alpha:1.0]
                                       moduleTag:LuxCarModuleVietMap
                                   includeReload:NO];
    vmBar.tag = 9003;
    [self.vietmapCompactTile addSubview:vmBar];

    self.vmSpeedLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.vmSpeedLabel.text = @"0";
    self.vmSpeedLabel.textColor = [UIColor whiteColor];
    self.vmSpeedLabel.font = [UIFont monospacedDigitSystemFontOfSize:38.0f weight:UIFontWeightHeavy];
    self.vmSpeedLabel.textAlignment = NSTextAlignmentCenter;
    self.vmSpeedLabel.adjustsFontSizeToFitWidth = YES;
    [self.vietmapCompactTile addSubview:self.vmSpeedLabel];

    self.vmLimitLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.vmLimitLabel.text = @"60";
    self.vmLimitLabel.textColor = [UIColor blackColor];
    self.vmLimitLabel.backgroundColor = [UIColor whiteColor];
    self.vmLimitLabel.font = [UIFont monospacedDigitSystemFontOfSize:15.0f weight:UIFontWeightHeavy];
    self.vmLimitLabel.textAlignment = NSTextAlignmentCenter;
    self.vmLimitLabel.layer.cornerRadius = 20.0f;
    self.vmLimitLabel.layer.borderWidth = 4.0f;
    self.vmLimitLabel.layer.borderColor = [UIColor colorWithRed:0.86 green:0.12 blue:0.14 alpha:1.0].CGColor;
    self.vmLimitLabel.clipsToBounds = YES;
    self.vmLimitLabel.userInteractionEnabled = YES;
    UITapGestureRecognizer *limitTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleCycleSpeedLimit)];
    [self.vmLimitLabel addGestureRecognizer:limitTap];
    [self.vietmapCompactTile addSubview:self.vmLimitLabel];

    self.vmAlertContainer = [[UIView alloc] initWithFrame:CGRectZero];
    self.vmAlertContainer.backgroundColor = [UIColor colorWithRed:0.50 green:0.11 blue:0.11 alpha:0.65];
    self.vmAlertContainer.layer.cornerRadius = 10.0f;
    self.vmAlertContainer.layer.borderWidth = 1.5f;
    self.vmAlertContainer.layer.borderColor = [UIColor colorWithRed:0.96 green:0.62 blue:0.05 alpha:1.0].CGColor;
    [self.vietmapCompactTile addSubview:self.vmAlertContainer];

    self.vmAlertTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.vmAlertTitleLabel.text = @"VietMap Live nền";
    self.vmAlertTitleLabel.textColor = [UIColor whiteColor];
    self.vmAlertTitleLabel.font = [UIFont systemFontOfSize:11.5f weight:UIFontWeightBold];
    self.vmAlertTitleLabel.textAlignment = NSTextAlignmentCenter;
    [self.vmAlertContainer addSubview:self.vmAlertTitleLabel];

    self.vmAlertDistanceLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.vmAlertDistanceLabel.text = @"Chạm ⬆ đưa lên trên";
    self.vmAlertDistanceLabel.textColor = [UIColor colorWithRed:0.99 green:0.75 blue:0.14 alpha:1.0];
    self.vmAlertDistanceLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.0f weight:UIFontWeightBold];
    self.vmAlertDistanceLabel.textAlignment = NSTextAlignmentCenter;
    [self.vmAlertContainer addSubview:self.vmAlertDistanceLabel];

    [self addSubview:self.vietmapCompactTile];
}

- (void)buildControlStrip {
    self.controlStrip = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, kControlStripHeight)];
    self.controlStrip.backgroundColor = [UIColor colorWithRed:0.05 green:0.07 blue:0.11 alpha:0.90];
    self.controlStrip.layer.cornerRadius = 10.0f;
    self.controlStrip.layer.borderWidth = 1.0f;
    self.controlStrip.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;

    UIButton *rotateBtn = [self makeStripButton:@"⇄ Đổi 3 ô" bg:[UIColor colorWithWhite:0.22 alpha:1.0] action:@selector(handleRotateModules)];
    UIButton *swapBtn = [self makeStripButton:@"↔ Trái/Phải" bg:[UIColor colorWithRed:0.11 green:0.42 blue:0.76 alpha:1.0] action:@selector(handleSwapBottom)];
    self.micButton = [self makeStripButton:@"🎙 Mic AI" bg:[UIColor colorWithRed:0.08 green:0.56 blue:0.34 alpha:1.0] action:@selector(handleMicTapped)];
    UIButton *hideBtn = [self makeStripButton:@"— Ẩn" bg:[UIColor colorWithWhite:0.16 alpha:1.0] action:@selector(handleCollapseTapped)];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[rotateBtn, swapBtn, self.micButton, hideBtn]];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 4.0f;
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.controlStrip addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.controlStrip.topAnchor constant:3.0f],
        [stack.bottomAnchor constraintEqualToAnchor:self.controlStrip.bottomAnchor constant:-3.0f],
        [stack.leadingAnchor constraintEqualToAnchor:self.controlStrip.leadingAnchor constant:4.0f],
        [stack.trailingAnchor constraintEqualToAnchor:self.controlStrip.trailingAnchor constant:-4.0f]
    ]];

    [self addSubview:self.controlStrip];
}

- (UIButton *)makeStripButton:(NSString *)title bg:(UIColor *)bg action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:11.5f weight:UIFontWeightBold];
    btn.backgroundColor = bg;
    btn.layer.cornerRadius = 7.0f;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)buildRestorePill {
    self.restorePillButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.restorePillButton setTitle:@"◫ LuxCar" forState:UIControlStateNormal];
    [self.restorePillButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.restorePillButton.titleLabel.font = [UIFont systemFontOfSize:11.5f weight:UIFontWeightBold];
    self.restorePillButton.backgroundColor = [UIColor colorWithRed:0.06 green:0.12 blue:0.20 alpha:0.92];
    self.restorePillButton.layer.cornerRadius = 14.0f;
    self.restorePillButton.layer.borderWidth = 1.5f;
    self.restorePillButton.layer.borderColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.95 alpha:0.9].CGColor;
    self.restorePillButton.hidden = YES;
    [self.restorePillButton addTarget:self action:@selector(handleRestoreTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.restorePillButton];
}

- (void)buildBanner {
    self.bannerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.bannerLabel.backgroundColor = [UIColor colorWithRed:0.05 green:0.10 blue:0.16 alpha:0.95];
    self.bannerLabel.textColor = [UIColor whiteColor];
    self.bannerLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightSemibold];
    self.bannerLabel.textAlignment = NSTextAlignmentCenter;
    self.bannerLabel.numberOfLines = 2;
    self.bannerLabel.layer.cornerRadius = 10.0f;
    self.bannerLabel.layer.borderWidth = 1.2f;
    self.bannerLabel.layer.borderColor = [UIColor colorWithRed:0.20 green:0.83 blue:0.60 alpha:0.85].CGColor;
    self.bannerLabel.clipsToBounds = YES;
    self.bannerLabel.hidden = YES;
    [self addSubview:self.bannerLabel];
}

- (void)buildSiriOverlay {
    self.siriOverlay = [[LuxCarSiriVoiceOverlayView alloc] initWithFrame:self.bounds];
    __weak typeof(self) weakSelf = self;
    self.siriOverlay.onDismissTapped = ^{
        [weakSelf.voiceController cancelSession];
        [weakSelf.siriOverlay dismiss];
    };
    [self addSubview:self.siriOverlay];
}

#pragma mark - Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    [self relayoutAnimated:NO];
}

- (void)applyArrangement:(LuxCarSlotArrangement)arrangement
       dockReserveHeight:(CGFloat)dockHeight
          verticalOffset:(CGFloat)verticalOffset
                animated:(BOOL)animated {
    self.arrangement = arrangement;
    self.dockReserveHeight = dockHeight;
    self.splitVerticalOffset = verticalOffset;
    [self relayoutAnimated:animated];
}

- (void)setCollapsed:(BOOL)collapsed animated:(BOOL)animated {
    self.isCollapsed = collapsed;
    [self relayoutAnimated:animated];
    if ([self.delegate respondsToSelector:@selector(dashboardOverlay:didChangeCollapsed:)]) {
        [self.delegate dashboardOverlay:self didChangeCollapsed:collapsed];
    }
}

- (UIView *)tileForModule:(LuxCarModuleType)module {
    switch (module) {
        case LuxCarModuleYouTube: return self.youtubeTile;
        case LuxCarModuleGoogleMaps: return self.googleMapsTile;
        case LuxCarModuleVietMap:
        default: return self.vietmapCompactTile;
    }
}

- (void)layoutSubViewsInsideTile:(UIView *)tile webView:(nullable WKWebView *)webView headerTag:(NSInteger)headerTag {
    CGRect b = tile.bounds;
    UIView *bar = [tile viewWithTag:headerTag];
    bar.frame = CGRectMake(0, 0, CGRectGetWidth(b), kTileHeaderHeight);
    if (webView) {
        webView.frame = CGRectMake(0, kTileHeaderHeight, CGRectGetWidth(b), MAX(0, CGRectGetHeight(b) - kTileHeaderHeight));
    }
}

- (void)layoutCompactVietMapContents {
    CGRect b = self.vietmapCompactTile.bounds;
    UIView *bar = [self.vietmapCompactTile viewWithTag:9003];
    bar.frame = CGRectMake(0, 0, CGRectGetWidth(b), kTileHeaderHeight);

    CGFloat w = CGRectGetWidth(b);
    CGFloat contentTop = kTileHeaderHeight + 6.0f;
    CGFloat contentH = MAX(40.0f, CGRectGetHeight(b) - contentTop - 6.0f);

    CGFloat limitSize = 40.0f;
    self.vmSpeedLabel.frame = CGRectMake(6, contentTop, w - limitSize - 18, 44.0f);
    self.vmLimitLabel.frame = CGRectMake(w - limitSize - 8, contentTop + 2.0f, limitSize, limitSize);

    CGFloat alertY = contentTop + 48.0f;
    CGFloat alertH = MAX(38.0f, contentH - 48.0f);
    self.vmAlertContainer.frame = CGRectMake(6, alertY, MAX(20.0f, w - 12), MIN(52.0f, alertH));
    CGFloat aw = CGRectGetWidth(self.vmAlertContainer.bounds);
    self.vmAlertTitleLabel.frame = CGRectMake(4, 5, MAX(10, aw - 8), 17);
    self.vmAlertDistanceLabel.frame = CGRectMake(4, 24, MAX(10, aw - 8), 16);
}

- (void)relayoutAnimated:(BOOL)animated {
    CGRect b = self.bounds;
    if (CGRectGetWidth(b) < 20 || CGRectGetHeight(b) < 20) {
        return;
    }

    CGFloat pad = 6.0f;
    CGFloat stripY = CGRectGetHeight(b) - self.dockReserveHeight - kControlStripHeight - 4.0f;
    CGRect stageBounds = CGRectMake(pad, pad, CGRectGetWidth(b) - pad * 2.0f, MAX(80.0f, stripY - pad - 4.0f));

    void (^applyBlock)(void) = ^{
        self.siriOverlay.frame = CGRectMake(0, 0, CGRectGetWidth(b), MAX(100.0f, CGRectGetHeight(b) - self.dockReserveHeight));
        self.restorePillButton.frame = CGRectMake(CGRectGetWidth(b) - 92.0f, MAX(8.0f, stripY), 84.0f, 28.0f);
        self.controlStrip.frame = CGRectMake(pad, MAX(8.0f, stripY), CGRectGetWidth(b) - pad * 2.0f, kControlStripHeight);
        self.bannerLabel.frame = CGRectMake(12.0f, MAX(10.0f, stripY - 46.0f), CGRectGetWidth(b) - 24.0f, 40.0f);

        if (self.isCollapsed) {
            self.youtubeTile.hidden = YES;
            self.googleMapsTile.hidden = YES;
            self.vietmapCompactTile.hidden = YES;
            self.controlStrip.hidden = YES;
            self.restorePillButton.hidden = NO;
            return;
        }

        self.controlStrip.hidden = NO;
        self.restorePillButton.hidden = YES;

        if (self.expandedModuleRaw >= 0) {
            LuxCarModuleType exp = (LuxCarModuleType)self.expandedModuleRaw;
            self.youtubeTile.hidden = (exp != LuxCarModuleYouTube);
            self.googleMapsTile.hidden = (exp != LuxCarModuleGoogleMaps);
            self.vietmapCompactTile.hidden = (exp != LuxCarModuleVietMap);
            [self tileForModule:exp].frame = stageBounds;
        } else {
            LuxCarComputedLayout layout = [LuxCarLayoutEngine computeLayoutInBounds:stageBounds
                                                                        arrangement:self.arrangement
                                                                            spacing:6.0f
                                                                     verticalOffset:self.splitVerticalOffset];
            self.youtubeTile.hidden = NO;
            self.googleMapsTile.hidden = NO;

            // When VietMap Live is on TOP, keep TOP slot transparent so the real stock VietMap Live CarPlay card shines through!
            BOOL nativeVietMapOnTop = (self.arrangement.topModule == LuxCarModuleVietMap);
            self.vietmapCompactTile.hidden = nativeVietMapOnTop;

            if (!nativeVietMapOnTop) {
                [self tileForModule:self.arrangement.topModule].frame = layout.topFrame;
            }
            [self tileForModule:self.arrangement.bottomLeftModule].frame = layout.bottomLeftFrame;
            [self tileForModule:self.arrangement.bottomRightModule].frame = layout.bottomRightFrame;
        }

        [self layoutSubViewsInsideTile:self.youtubeTile webView:self.youtubeWebView headerTag:9001];
        [self layoutSubViewsInsideTile:self.googleMapsTile webView:self.googleMapsWebView headerTag:9002];
        [self layoutCompactVietMapContents];
    };

    if (animated) {
        [UIView animateWithDuration:0.25 animations:applyBlock];
    } else {
        applyBlock();
    }
}

#pragma mark - Actions & Public Updates

- (void)commitArrangement:(LuxCarSlotArrangement)next message:(NSString *)msg {
    self.expandedModuleRaw = -1;
    self.arrangement = next;
    [self relayoutAnimated:YES];
    [self showBanner:msg duration:3.0];
    if ([self.delegate respondsToSelector:@selector(dashboardOverlay:didChangeArrangement:)]) {
        [self.delegate dashboardOverlay:self didChangeArrangement:next];
    }
}

- (void)handleRotateModules {
    LuxCarSlotArrangement next = [LuxCarLayoutEngine rotateClockwise:self.arrangement];
    [self commitArrangement:next message:[LuxCarLayoutEngine ratioSummaryForTopModule:next.topModule]];
}

- (void)handleSwapBottom {
    LuxCarSlotArrangement next = [LuxCarLayoutEngine swapBottomInArrangement:self.arrangement];
    NSString *msg = [NSString stringWithFormat:@"Đảo 2 ô dưới: %@ ⇄ %@",
                     [LuxCarLayoutEngine displayNameForModule:next.bottomLeftModule],
                     [LuxCarLayoutEngine displayNameForModule:next.bottomRightModule]];
    [self commitArrangement:next message:msg];
}

- (void)handlePromoteTile:(UIButton *)sender {
    LuxCarModuleType mod = (LuxCarModuleType)sender.tag;
    LuxCarSlotArrangement next = [LuxCarLayoutEngine promoteModule:mod inArrangement:self.arrangement];
    [self commitArrangement:next message:[LuxCarLayoutEngine ratioSummaryForTopModule:next.topModule]];
}

- (void)handleExpandTile:(UIButton *)sender {
    NSInteger mod = sender.tag;
    if (self.expandedModuleRaw == mod) {
        self.expandedModuleRaw = -1;
        [self showBanner:[LuxCarLayoutEngine ratioSummaryForTopModule:self.arrangement.topModule] duration:2.5];
    } else {
        self.expandedModuleRaw = mod;
        [self showBanner:[NSString stringWithFormat:@"Phóng to: %@", [LuxCarLayoutEngine displayNameForModule:(LuxCarModuleType)mod]] duration:2.5];
    }
    [self relayoutAnimated:YES];
}

- (void)handleReloadTile:(UIButton *)sender {
    if (sender.tag == LuxCarModuleYouTube) {
        [self.youtubeWebView reload];
    } else if (sender.tag == LuxCarModuleGoogleMaps) {
        [self.googleMapsWebView reload];
    }
}

- (void)handleCollapseTapped {
    [self setCollapsed:YES animated:YES];
}

- (void)handleRestoreTapped {
    [self setCollapsed:NO animated:YES];
}

- (void)handleMicTapped {
    [self.voiceController toggleListening];
}

- (void)handleCycleSpeedLimit {
    NSArray<NSNumber *> *presets = @[@50, @60, @70, @80, @90, @100, @120];
    NSInteger current = [self.vmLimitLabel.text integerValue];
    NSUInteger idx = [presets indexOfObject:@(current)];
    NSInteger next = [presets[(idx == NSNotFound) ? 0 : ((idx + 1) % presets.count)] integerValue];
    self.vmLimitLabel.text = [NSString stringWithFormat:@"%ld", (long)next];
    if ([self.delegate respondsToSelector:@selector(dashboardOverlay:didChangeSpeedLimit:)]) {
        [self.delegate dashboardOverlay:self didChangeSpeedLimit:next];
    }
}

- (void)updateSpeedKmh:(NSInteger)kmh speedLimit:(NSInteger)limit overspeed:(BOOL)overspeed {
    self.vmSpeedLabel.text = [NSString stringWithFormat:@"%ld", (long)MAX(0, kmh)];
    self.vmLimitLabel.text = [NSString stringWithFormat:@"%ld", (long)limit];
    self.vmSpeedLabel.textColor = overspeed
        ? [UIColor colorWithRed:1.0 green:0.35 blue:0.32 alpha:1.0]
        : [UIColor whiteColor];
    self.vietmapCompactTile.layer.borderColor = overspeed
        ? [UIColor colorWithRed:1.0 green:0.20 blue:0.20 alpha:1.0].CGColor
        : [UIColor colorWithRed:0.20 green:0.78 blue:0.95 alpha:0.90].CGColor;
}

- (void)updateVietMapAlertTitle:(NSString *)title distance:(NSString *)distance active:(BOOL)active {
    if (active && title.length > 0) {
        self.vmAlertTitleLabel.text = title;
        self.vmAlertDistanceLabel.text = distance.length > 0 ? distance : @"VietMap Live";
        self.vmAlertContainer.backgroundColor = [UIColor colorWithRed:0.55 green:0.12 blue:0.12 alpha:0.85];
    } else {
        self.vmAlertTitleLabel.text = @"VietMap Live nền";
        self.vmAlertDistanceLabel.text = @"Chạm ⬆ đưa lên trên";
        self.vmAlertContainer.backgroundColor = [UIColor colorWithRed:0.10 green:0.16 blue:0.24 alpha:0.75];
    }
}

- (void)triggerVoiceAssistantFromSteeringWheel {
    [self.voiceController startListening];
}

- (void)handleMemoryWarning {
    if (self.isCollapsed) {
        [self pauseAllMedia];
    }
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
}

- (void)pauseAllMedia {
    [self.youtubeWebView evaluateJavaScript:@"document.querySelectorAll('video,audio').forEach(e=>e.pause());" completionHandler:nil];
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
}

- (void)showBanner:(NSString *)text duration:(NSTimeInterval)duration {
    self.bannerLabel.text = [NSString stringWithFormat:@"  %@  ", text];
    self.bannerLabel.hidden = NO;
    [self.bannerTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.bannerTimer = [NSTimer scheduledTimerWithTimeInterval:duration repeats:NO block:^(NSTimer *timer) {
        weakSelf.bannerLabel.hidden = YES;
    }];
}

- (void)pauseYouTubeForVoice {
    if (self.hasPausedYouTubeForVoice) {
        return;
    }
    self.hasPausedYouTubeForVoice = YES;
    NSString *js = @"(function(){if(window.__luxcarVoicePauseActive)return;window.__luxcarVoicePauseActive=true;window.__luxcarWasPlaying=false;document.querySelectorAll('video,audio').forEach(function(e){if(!e.paused&&!e.ended){window.__luxcarWasPlaying=true;e.pause();}});})();";
    [self.youtubeWebView evaluateJavaScript:js completionHandler:nil];
}

- (void)resumeYouTubeAfterVoice {
    self.hasPausedYouTubeForVoice = NO;
    NSString *js = @"(function(){window.__luxcarVoicePauseActive=false;if(window.__luxcarWasPlaying){window.__luxcarWasPlaying=false;var v=document.querySelector('video,audio');if(v){v.play().catch(function(){});}}})();";
    [self.youtubeWebView evaluateJavaScript:js completionHandler:nil];
}

#pragma mark - LuxCarSteeringVoiceDelegate

- (void)voiceController:(LuxCarSteeringVoiceController *)controller
     didUpdateListening:(BOOL)isListening
             statusText:(NSString *)statusText {
    self.micButton.backgroundColor = isListening
        ? [UIColor colorWithRed:0.90 green:0.20 blue:0.18 alpha:1.0]
        : [UIColor colorWithRed:0.08 green:0.56 blue:0.34 alpha:1.0];
    [self.micButton setTitle:(isListening ? @"⏹ Nghe..." : @"🎙 Mic AI") forState:UIControlStateNormal];

    if (isListening) {
        [self pauseYouTubeForVoice];
        [self bringSubviewToFront:self.siriOverlay];
        [self.siriOverlay showListeningWithStatus:@"🎙 Mic vô-lăng · Đã tạm dừng nhạc" transcript:statusText];
    } else {
        [self.siriOverlay showReplyText:statusText];
    }
}

- (void)voiceController:(LuxCarSteeringVoiceController *)controller didUpdateAudioLevel:(CGFloat)normalizedLevel {
    [self.siriOverlay updateAudioLevel:normalizedLevel];
}

- (void)voiceControllerDidEndSession:(LuxCarSteeringVoiceController *)controller shouldResumeMedia:(BOOL)shouldResumeMedia {
    [self.siriOverlay dismiss];
    if (shouldResumeMedia) {
        [self resumeYouTubeAfterVoice];
    } else {
        self.hasPausedYouTubeForVoice = NO;
        [self.youtubeWebView evaluateJavaScript:@"window.__luxcarVoicePauseActive=false;window.__luxcarWasPlaying=false;" completionHandler:nil];
    }
}

- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestPromoteModule:(LuxCarModuleType)module {
    if (self.isCollapsed) {
        [self setCollapsed:NO animated:YES];
    }
    LuxCarSlotArrangement next = [LuxCarLayoutEngine promoteModule:module inArrangement:self.arrangement];
    [self commitArrangement:next message:[LuxCarLayoutEngine ratioSummaryForTopModule:next.topModule]];
}

- (void)voiceControllerDidRequestSwapBottom:(LuxCarSteeringVoiceController *)controller {
    [self handleSwapBottom];
}

- (void)voiceControllerDidRequestRotateModules:(LuxCarSteeringVoiceController *)controller {
    [self handleRotateModules];
}

- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestYouTubeQuery:(NSString *)query {
    if (self.isCollapsed) {
        [self setCollapsed:NO animated:YES];
    }
    NSString *urlStr = @"https://m.youtube.com";
    if (query.length > 0) {
        NSString *encoded = [query stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: query;
        urlStr = [NSString stringWithFormat:@"https://m.youtube.com/results?search_query=%@", encoded];
    }
    NSURL *url = [NSURL URLWithString:urlStr];
    if (url) {
        [self.youtubeWebView loadRequest:[NSURLRequest requestWithURL:url]];
    }
}

- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestGoogleMapsDestination:(NSString *)destination {
    if (self.isCollapsed) {
        [self setCollapsed:NO animated:YES];
    }
    NSString *encoded = [destination stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: destination;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.google.com/maps/dir/?api=1&destination=%@&travelmode=driving", encoded]];
    if (url) {
        [self.googleMapsWebView loadRequest:[NSURLRequest requestWithURL:url]];
    }
}

- (void)voiceController:(LuxCarSteeringVoiceController *)controller didRequestSpeedLimit:(NSInteger)limit {
    self.vmLimitLabel.text = [NSString stringWithFormat:@"%ld", (long)limit];
    if ([self.delegate respondsToSelector:@selector(dashboardOverlay:didChangeSpeedLimit:)]) {
        [self.delegate dashboardOverlay:self didChangeSpeedLimit:limit];
    }
}

@end
