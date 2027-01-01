#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <string.h>
#import "WCShared.h"
#import "WCConfig.h"
#import "WCZipReader.h"
#import "SSFrameRenderer.h"
#import "SSMockupPicker.h"

// ---------------------------------------------------------------------------
// Design tokens (same visual language as the jailbreak settings page)
// ---------------------------------------------------------------------------
static const CGFloat kWCWSpace4  = 4.0;
static const CGFloat kWCWSpace8  = 8.0;
static const CGFloat kWCWSpace24 = 24.0;

static const CGFloat kWCWCardGap    = 14.0;
static const CGFloat kWCWCardPad    = 8.0;
static const CGFloat kWCWRowHeight  = 48.0;
static const CGFloat kWCWRowPadX    = 16.0;
static const CGFloat kWCWRadiusCard  = 18.0;
static const CGFloat kWCWRadiusInner = 16.0;
static const CGFloat kWCWRadiusPill  = 12.0;

// 设置页外观一律跟随系统深浅模式：chrome（背景/卡片/文字/边框）用动态色，
// 写死颜色只保留给品牌 logo、开发者模式机壳/色带、用户自选按键色。
static UIColor *WCDynamicColor(UIColor *light, UIColor *dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    }];
}

#pragma mark - Row control / pill label

@interface WCRowControl : UIControl
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *accessoryView;
@property (nonatomic, strong) UIImageView *thumbnailView;
@end

@implementation WCRowControl
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
}
@end

@interface WCPillLabel : UILabel
@end

@implementation WCPillLabel
- (void)drawTextInRect:(CGRect)rect {
    UIEdgeInsets insets = UIEdgeInsetsMake(kWCWSpace4, kWCWSpace8, kWCWSpace4, kWCWSpace8);
    [super drawTextInRect:UIEdgeInsetsInsetRect(rect, insets)];
}
- (CGSize)intrinsicContentSize {
    CGSize size = [super intrinsicContentSize];
    return CGSizeMake(size.width + kWCWSpace8 * 2, size.height + kWCWSpace4 * 2);
}
@end

#pragma mark - Base settings controller

@interface WCBaseController : UIViewController
@property (nonatomic, strong) CAGradientLayer *backgroundGradient;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) NSMutableArray<UIView *> *cards;
- (void)applyCardAppearance;
@end

@implementation WCBaseController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    self.backgroundGradient = [CAGradientLayer layer];
    self.backgroundGradient.startPoint = CGPointMake(0.0, 0.0);
    self.backgroundGradient.endPoint = CGPointMake(1.0, 1.0);
    self.backgroundGradient.locations = @[ @0.0, @1.0 ];
    [self.view.layer insertSublayer:self.backgroundGradient atIndex:0];
    [self updateBackgroundGradient];

    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scrollView];

    self.stack = [UIStackView new];
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.alignment = UIStackViewAlignmentFill;
    self.stack.spacing = kWCWCardGap;
    [self.scrollView addSubview:self.stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:kWCWSpace24],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-kWCWSpace24],
        [self.scrollView.contentLayoutGuide.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor constant:20.0],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor constant:-20.0]
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.backgroundGradient.frame = self.view.bounds;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    }
    [self updateBackgroundGradient];
    [self applyCardAppearance];
}

- (void)updateBackgroundGradient {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (dark) {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.035 green:0.035 blue:0.045 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.070 green:0.070 blue:0.085 alpha:1.0].CGColor
        ];
    } else {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.945 green:0.955 blue:0.978 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.885 green:0.905 blue:0.940 alpha:1.0].CGColor
        ];
    }
}

// 深浅模式卡片都不要边框线条（边框宽 0、边框透明）；浅色保留阴影轮廓，深色阴影关。
// 开发者模式卡同样无边框，updateDevAppearance 只同步阴影。
- (void)applyCardAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    for (UIView *card in self.cards) {
        card.layer.borderWidth = 0.0;
        card.layer.borderColor = UIColor.clearColor.CGColor;
        card.layer.shadowOpacity = dark ? 0.0 : 0.10;
    }
}

- (WCPillLabel *)valuePillWithText:(NSString *)text {
    WCPillLabel *pill = [WCPillLabel new];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.text = text;
    pill.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    pill.textColor = UIColor.systemBlueColor;
    pill.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return [[UIColor.systemBlueColor resolvedColorWithTraitCollection:tc] colorWithAlphaComponent:0.14];
    }];
    pill.layer.cornerRadius = kWCWRadiusPill;
    pill.layer.masksToBounds = YES;
    [pill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [pill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return pill;
}

- (UIStackView *)addCard {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = kWCWRadiusCard;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.shadowColor = UIColor.blackColor.CGColor;
    card.layer.borderWidth = 0.0;
    card.layer.shadowOpacity = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) ? 0.0 : 0.10;
    card.layer.shadowRadius = 10.0;
    card.layer.shadowOffset = CGSizeMake(0, 3.0);
    card.backgroundColor = WCDynamicColor([UIColor colorWithWhite:1.0 alpha:1.0],
                                          [UIColor colorWithRed:0.11 green:0.11 blue:0.125 alpha:1.0]);
    UIStackView *inner = [UIStackView new];
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    inner.axis = UILayoutConstraintAxisVertical;
    inner.alignment = UIStackViewAlignmentFill;
    inner.spacing = 0.0;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:kWCWCardPad],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-kWCWCardPad],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:kWCWCardPad],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-kWCWCardPad]
    ]];
    if (!self.cards) self.cards = [NSMutableArray array];
    [self.cards addObject:card];
    [self.stack addArrangedSubview:card];
    return inner;
}

- (UIView *)insetView:(UIView *)content horizontal:(CGFloat)h vertical:(CGFloat)v {
    UIView *wrap = [UIView new];
    wrap.translatesAutoresizingMaskIntoConstraints = NO;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:v],
        [content.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-v],
        [content.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:h],
        [content.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-h]
    ]];
    return wrap;
}

- (UIView *)captionView:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    return [self insetView:label horizontal:kWCWRowPadX vertical:kWCWSpace8];
}

- (UIView *)hintView:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    return [self insetView:label horizontal:kWCWRowPadX vertical:kWCWSpace8];
}

- (WCRowControl *)rowWithTitle:(NSString *)title
                       subtitle:(NSString *)subtitle
                      accessory:(UIView *)accessory {
    return [self rowWithTitle:title subtitle:subtitle accessory:accessory thumbnail:nil];
}

- (WCRowControl *)rowWithTitle:(NSString *)title
                       subtitle:(NSString *)subtitle
                      accessory:(UIView *)accessory
                     thumbnail:(UIImage *)thumbnail {
    WCRowControl *row = [WCRowControl new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.layer.cornerRadius = kWCWRadiusInner;
    row.layer.cornerCurve = kCACornerCurveContinuous;
    row.layer.masksToBounds = YES;
    [row.heightAnchor constraintEqualToConstant:kWCWRowHeight].active = YES;

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.numberOfLines = 1;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [row addSubview:titleLabel];

    if (accessory) {
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:accessory];
        [NSLayoutConstraint activateConstraints:@[
            [accessory.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-kWCWRowPadX],
            [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
    }
    NSLayoutXAxisAnchor *rightAnchor = accessory ? accessory.leadingAnchor : row.trailingAnchor;
    CGFloat rightConstant = -kWCWRowPadX;

    CGFloat titleLeading = kWCWRowPadX;
    if (thumbnail) {
        UIImageView *thumbView = [[UIImageView alloc] initWithImage:thumbnail];
        thumbView.translatesAutoresizingMaskIntoConstraints = NO;
        thumbView.contentMode = UIViewContentModeScaleAspectFit;
        [row addSubview:thumbView];
        BOOL squareIcon = fabs(thumbnail.size.width - thumbnail.size.height) < 1.0;
        if (!squareIcon) { // mockup thumbnail keeps rounded corners; row icons have no tile
            thumbView.layer.cornerRadius = 6.0;
            thumbView.layer.masksToBounds = YES;
        }
        CGFloat thumbW = squareIcon ? 30.0 : 30.0;
        CGFloat thumbH = squareIcon ? 30.0 : 44.0;
        [NSLayoutConstraint activateConstraints:@[
            [thumbView.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:kWCWRowPadX],
            [thumbView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [thumbView.widthAnchor constraintEqualToConstant:thumbW],
            [thumbView.heightAnchor constraintEqualToConstant:thumbH]
        ]];
        titleLeading = kWCWRowPadX + thumbW + 10.0;
        row.thumbnailView = thumbView;
    }
    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:titleLeading],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightAnchor constant:rightConstant]
    ]];

    UILabel *subtitleLabel = nil;
    if (subtitle != nil) {
        [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:kWCWSpace8].active = YES;
        subtitleLabel = [UILabel new];
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        subtitleLabel.text = subtitle;
        subtitleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
        subtitleLabel.textColor = UIColor.secondaryLabelColor;
        subtitleLabel.numberOfLines = 1;
        subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [row addSubview:subtitleLabel];
        [NSLayoutConstraint activateConstraints:@[
            [subtitleLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
            [subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightAnchor constant:rightConstant],
            [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:kWCWSpace4]
        ]];
    } else {
        [titleLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor].active = YES;
    }
    row.titleLabel = titleLabel;
    row.subtitleLabel = subtitleLabel;
    row.accessoryView = accessory;
    return row;
}

- (WCRowControl *)rowWithIcon:(NSString *)icon title:(NSString *)title subtitle:(NSString *)subtitle accessory:(UIView *)accessory {
    return [self rowWithTitle:title subtitle:subtitle accessory:accessory thumbnail:WCSettingsIcon(icon)];
}

- (UIImage *)logoImage {
    CGSize size = CGSizeMake(72.0, 72.0);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect rect = CGRectMake(0, 0, size.width, size.height);
        UIBezierPath *outer = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:18.0];
        [outer addClip];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[(id)[UIColor colorWithRed:0.16 green:0.10 blue:0.72 alpha:1.0].CGColor,
                            (id)[UIColor colorWithRed:0.05 green:0.12 blue:0.95 alpha:1.0].CGColor];
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient,
                                    CGPointMake(0, 0), CGPointMake(size.width, size.height), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        CGRect inner = CGRectMake(17.0, 14.0, 38.0, 44.0);
        [[UIColor colorWithRed:0.62 green:0.62 blue:0.92 alpha:1.0] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:11.0] fill];
        CGRect dash = CGRectMake(28.0, 48.0, 16.0, 4.0);
        [UIColor.whiteColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:dash cornerRadius:2.0] fill];
    }];
}

- (UIStackView *)makeHeaderView {
    UIImageView *logoView = [[UIImageView alloc] initWithImage:WCSettingsIcon(@"HeaderIcon") ?: [self logoImage]];
    logoView.contentMode = UIViewContentModeScaleAspectFit;
    [logoView.widthAnchor constraintEqualToConstant:56.0].active = YES;
    [logoView.heightAnchor constraintEqualToConstant:56.0].active = YES;

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = WCWeChatDisplayName;
    titleLabel.font = [UIFont systemFontOfSize:22.0 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;

    UILabel *authorLabel = [UILabel new];
    authorLabel.text = @"作者：Ntonia";
    authorLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    authorLabel.textColor = UIColor.secondaryLabelColor;

    WCPillLabel *versionPill = [self valuePillWithText:[NSString stringWithFormat:@"v%@", WCWeChatVersionString]];
    UIStackView *meta = [[UIStackView alloc] initWithArrangedSubviews:@[ authorLabel, versionPill ]];
    meta.axis = UILayoutConstraintAxisHorizontal;
    meta.alignment = UIStackViewAlignmentCenter;
    meta.spacing = kWCWSpace8;

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[ logoView, titleLabel, meta ]];
    header.axis = UILayoutConstraintAxisVertical;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = kWCWSpace8;
    [header setCustomSpacing:kWCWSpace4 afterView:titleLabel];
    return header;
}

@end

#pragma mark - Main settings page

@class WCTriggerSettingsController;
@class WCFrameSettingsController;
@class WCTasteSettingsController;

@interface WCDeveloperController : WCBaseController
@end

@interface WCSettingsController : WCBaseController
@property (nonatomic, strong) UISwitch *pasteboardSwitch;
@property (nonatomic, strong) WCRowControl *triggerRow;
@property (nonatomic, strong) WCRowControl *frameRow;
@end

@interface WCTriggerSettingsController : WCBaseController
@property (nonatomic, strong) WCRowControl *urlRow;
@end

@interface WCFrameSettingsController : WCBaseController <UIDocumentPickerDelegate>
@property (nonatomic, strong) WCRowControl *mockupRow;
@property (nonatomic, copy) NSArray<WCRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UILabel *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@property (nonatomic, copy) NSArray<UIImageView *> *templateThumbViews;
@end

@implementation WCSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"滚动长截图";

    [self.stack addArrangedSubview:[self makeHeaderView]];

    // 触发模式、口味调节、套壳素材（主人定序，两边对齐）。
    UIStackView *featureCard = [self addCard];

    self.triggerRow = [self rowWithIcon:@"ps_hud" title:@"触发模式"
                                 subtitle:@"weixin://scrollshot · 按键手势"
                                accessory:nil];
    [self.triggerRow addTarget:self action:@selector(openTrigger) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.triggerRow];

    WCRowControl *tasteRow = [self rowWithIcon:@"ps_widget" title:@"口味调节"
                                      subtitle:@"震动 · 按键外观 · 显示方式" accessory:nil];
    [tasteRow addTarget:self action:@selector(openTaste) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:tasteRow];

    self.frameRow = [self rowWithIcon:@"ps_layers" title:@"长截图套壳"
                                subtitle:@" "
                               accessory:nil];
    [self.frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.frameRow];

    // 其余项保持相对顺序排在这三项后面。
    UIStackView *switchCard = [self addCard];
    self.pasteboardSwitch = [UISwitch new];
    self.pasteboardSwitch.onTintColor = UIColor.systemGreenColor;
    [self.pasteboardSwitch addTarget:self action:@selector(pasteboardChanged:) forControlEvents:UIControlEventValueChanged];
    WCRowControl *pasteRow = [self rowWithIcon:@"ps_clipboard" title:@"进入键盘粘贴板"
                                         subtitle:@"保存成功后复制到系统剪贴板"
                                        accessory:self.pasteboardSwitch];
    [switchCard addArrangedSubview:pasteRow];

    // 最底部单独一项：开发者模式
    UIStackView *devCard = [self addCard];
    WCRowControl *devRow = [self rowWithIcon:@"ps_hud" title:@"开发者模式"
                                    subtitle:@"安全区调节" accessory:nil];
    [devRow addTarget:self action:@selector(openDeveloper) forControlEvents:UIControlEventTouchUpInside];
    [devCard addArrangedSubview:devRow];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUI];
}

- (void)reloadUI {
    self.pasteboardSwitch.on = WCConfigInteger(@"copyToPasteboard", 1) != 0;

    NSString *mockup = WCConfigString(@"frameMockup", @"");
    if (mockup.length && SSMockupPackInstalled()) {
        NSString *display = nil;
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) { display = SSMockupDisplayName(item); break; }
        }
        self.frameRow.subtitleLabel.text = display.length ? [NSString stringWithFormat:@"真机套壳：%@", display] : @"真机套壳";
    } else if (mockup.length && !SSMockupPackInstalled()) {
        self.frameRow.subtitleLabel.text = @"真机套壳（未导入素材包）";
    } else {
        NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
        if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
        self.frameRow.subtitleLabel.text = [NSString stringWithFormat:@"风格模板：%@%@", SSFrameTemplateName(template), SSMockupPackInstalled() ? @"" : @" · 未导入素材包"];
    }

    NSMutableArray<NSString *> *gestures = [NSMutableArray array];
    if (WCConfigInteger(@"gestureThreeFinger", 0)) [gestures addObject:@"三指双击"];
    if (WCConfigInteger(@"gestureShake", 0)) [gestures addObject:@"摇一摇"];
    if (WCConfigInteger(@"gestureLongPress", 0)) [gestures addObject:[NSString stringWithFormat:@"单指长按%.1f秒", fmax(0.1, fmin(10.0, WCConfigDouble(@"gestureLongPressSeconds", 3.0)))]];
    NSString *gestureSummary = gestures.count ? [gestures componentsJoinedByString:@" · "] : @"按键手势默认关闭";
    self.triggerRow.subtitleLabel.text = [NSString stringWithFormat:@"weixin://scrollshot · %@", gestureSummary];

}

- (void)pasteboardChanged:(UISwitch *)sender {
    WCConfigSetObject(@"copyToPasteboard", @(sender.isOn));
}

- (void)openTrigger { [self.navigationController pushViewController:[WCTriggerSettingsController new] animated:YES]; }
- (void)openFrame { [self.navigationController pushViewController:[WCFrameSettingsController new] animated:YES]; }
- (void)openDeveloper { [self.navigationController pushViewController:[WCDeveloperController new] animated:YES]; }
- (void)openTaste { [self.navigationController pushViewController:[NSClassFromString(@"WCTasteSettingsController") new] animated:YES]; }
@end

UIViewController *WCSettingsViewControllerCreate(void) {
    WCSettingsController *controller = [WCSettingsController new];
    controller.hidesBottomBarWhenPushed = YES;
    return controller;
}

#pragma mark - Trigger settings page

@implementation WCTriggerSettingsController {
    UISwitch *_threeFingerSwitch;
    UISwitch *_shakeSwitch;
    UISwitch *_longPressSwitch;
    UISlider *_longPressSlider;
    WCPillLabel *_longPressPill;
    UIColorWell *_ringStartWell;
    WCPillLabel *_ringStartPill;
    UIColorWell *_ringEndWell;
    WCPillLabel *_ringEndPill;
    UISlider *_ringSizeSlider;
    WCPillLabel *_ringSizePill;
}

- (UISwitch *)switchForAction:(SEL)action key:(NSString *)key {
    UISwitch *sw = [UISwitch new];
    sw.onTintColor = UIColor.systemGreenColor;
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [sw setOn:WCConfigInteger(key, 0) != 0 animated:NO];
    [sw setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [sw setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return sw;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"触发模式";

    UIStackView *urlCard = [self addCard];
    [urlCard addArrangedSubview:[self captionView:@"链接触发"]];
    self.urlRow = [self rowWithIcon:@"ps_url" title:WCWeChatTriggerURLString
                             subtitle:@"点按复制；在快捷指令中用「打开 URL」调用"
                            accessory:nil];
    [self.urlRow addTarget:self action:@selector(copyURL) forControlEvents:UIControlEventTouchUpInside];
    [urlCard addArrangedSubview:self.urlRow];
    [self.stack addArrangedSubview:[self hintView:@"快捷指令：添加「打开 URL」动作并填入 weixin://scrollshot → 点右上角「完成」保存 → 在快捷指令库点该快捷指令运行。只加「URL」动作不会打开链接。"]];

    UIStackView *switchCard = [self addCard];
    [switchCard addArrangedSubview:[self captionView:@"按键手势"]];

    _threeFingerSwitch = [self switchForAction:@selector(threeFingerChanged:) key:@"gestureThreeFinger"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock" title:@"三指双击屏幕"
                                              subtitle:@"三根手指连续点两下屏幕开始长截图"
                                             accessory:_threeFingerSwitch]];

    _shakeSwitch = [self switchForAction:@selector(shakeChanged:) key:@"gestureShake"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock" title:@"摇一摇"
                                              subtitle:@"摇动手机开始长截图"
                                             accessory:_shakeSwitch]];

    _longPressSwitch = [self switchForAction:@selector(longPressChanged:) key:@"gestureLongPress"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock" title:@"单指长按"
                                              subtitle:@"按住不动显示进度条，满时长开始长截图，松开清零"
                                             accessory:_longPressSwitch]];
    // 单行滑杆：长按时长 0.1-10.0 秒，默认 3.0 秒，0.1 秒步进。
    {
        double seconds = round(fmax(0.1, fmin(10.0, WCConfigDouble(@"gestureLongPressSeconds", 3.0))) * 10.0) / 10.0;
        UILabel *title = [UILabel new];
        title.text = @"长按时长";
        title.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        title.textColor = UIColor.labelColor;
        [title setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        _longPressSlider = [UISlider new];
        _longPressSlider.minimumValue = 0.1;
        _longPressSlider.maximumValue = 10.0;
        _longPressSlider.value = (float)seconds;
        [_longPressSlider addTarget:self action:@selector(longPressSecondsChanged:)
                   forControlEvents:UIControlEventValueChanged];
        _longPressPill = [self valuePillWithText:[NSString stringWithFormat:@"%.1f 秒", seconds]];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[title, _longPressSlider, _longPressPill]];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12.0;
        [switchCard addArrangedSubview:[self insetView:row horizontal:kWCWRowPadX vertical:kWCWSpace8]];
    }
    // 进度圆环自定义：渐变起始/结束色（默认冰蓝→浅绿）+ 直径大小。
    {
        UIColor *startColor = WCColorFromHex(WCConfigString(@"gestureRingStartColor", @"#29B8FA"),
                                             [UIColor colorWithRed:0.16 green:0.72 blue:0.98 alpha:1.0]);
        _ringStartWell = [UIColorWell new];
        _ringStartWell.selectedColor = startColor;
        _ringStartPill = [self valuePillWithText:WCHexFromColor(startColor)];
        [_ringStartWell addTarget:self action:@selector(ringStartColorChanged:)
                 forControlEvents:UIControlEventValueChanged];
        UIStackView *startAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_ringStartPill, _ringStartWell]];
        startAccessory.axis = UILayoutConstraintAxisHorizontal;
        startAccessory.spacing = 8.0;
        startAccessory.alignment = UIStackViewAlignmentCenter;
        [switchCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"进度起始色"
                                                  subtitle:nil accessory:startAccessory]];

        UIColor *endColor = WCColorFromHex(WCConfigString(@"gestureRingEndColor", @"#40EB9E"),
                                           [UIColor colorWithRed:0.25 green:0.92 blue:0.62 alpha:1.0]);
        _ringEndWell = [UIColorWell new];
        _ringEndWell.selectedColor = endColor;
        _ringEndPill = [self valuePillWithText:WCHexFromColor(endColor)];
        [_ringEndWell addTarget:self action:@selector(ringEndColorChanged:)
               forControlEvents:UIControlEventValueChanged];
        UIStackView *endAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_ringEndPill, _ringEndWell]];
        endAccessory.axis = UILayoutConstraintAxisHorizontal;
        endAccessory.spacing = 8.0;
        endAccessory.alignment = UIStackViewAlignmentCenter;
        [switchCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"进度结束色"
                                                  subtitle:nil accessory:endAccessory]];

        double diameter = fmax(40.0, fmin(120.0, WCConfigDouble(@"gestureRingSize", 76.0)));
        UILabel *title = [UILabel new];
        title.text = @"圆环大小";
        title.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        title.textColor = UIColor.labelColor;
        [title setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        _ringSizeSlider = [UISlider new];
        _ringSizeSlider.minimumValue = 40.0;
        _ringSizeSlider.maximumValue = 120.0;
        _ringSizeSlider.value = (float)diameter;
        [_ringSizeSlider addTarget:self action:@selector(ringSizeChanged:)
                  forControlEvents:UIControlEventValueChanged];
        _ringSizePill = [self valuePillWithText:[NSString stringWithFormat:@"%.0f pt", diameter]];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[title, _ringSizeSlider, _ringSizePill]];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12.0;
        [switchCard addArrangedSubview:[self insetView:row horizontal:kWCWRowPadX vertical:kWCWSpace8]];
    }

}

- (void)copyURL {
    UIPasteboard.generalPasteboard.string = WCWeChatTriggerURLString;
    self.urlRow.subtitleLabel.text = @"已复制到剪贴板";
}

- (void)threeFingerChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureThreeFinger", @(sender.isOn)); }
- (void)shakeChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureShake", @(sender.isOn)); }
- (void)longPressChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureLongPress", @(sender.isOn)); }
- (void)longPressSecondsChanged:(UISlider *)slider {
    float v = fmaxf(0.1f, fminf(10.0f, roundf(slider.value * 10.0f) / 10.0f));
    slider.value = v;
    WCConfigSetObject(@"gestureLongPressSeconds", @(v));
    _longPressPill.text = [NSString stringWithFormat:@"%.1f 秒", v];
}
- (void)ringStartColorChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    WCConfigSetObject(@"gestureRingStartColor", WCHexFromColor(well.selectedColor));
    _ringStartPill.text = WCHexFromColor(well.selectedColor);
}
- (void)ringEndColorChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    WCConfigSetObject(@"gestureRingEndColor", WCHexFromColor(well.selectedColor));
    _ringEndPill.text = WCHexFromColor(well.selectedColor);
}
- (void)ringSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    slider.value = v;
    WCConfigSetObject(@"gestureRingSize", @(v));
    _ringSizePill.text = [NSString stringWithFormat:@"%.0f pt", v];
}

@end

#pragma mark - Frame settings page

@implementation WCFrameSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"长截图套壳";

    UIStackView *mockCard = [self addCard];
    self.mockupRow = [self rowWithIcon:@"ps_layers" title:@"真机套壳"
                                subtitle:@" "
                               accessory:nil];
    [self.mockupRow addTarget:self action:@selector(mockupTapped) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *mockupPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self
            action:@selector(mockupRowLongPressed:)];
    mockupPress.minimumPressDuration = 0.35;
    mockupPress.allowableMovement = 14.0;
    mockupPress.cancelsTouchesInView = YES;
    [self.mockupRow addGestureRecognizer:mockupPress];
    [mockCard addArrangedSubview:self.mockupRow];

    WCRowControl *importRow = [self rowWithIcon:@"ps_folder" title:@"导入套壳素材包"
                                         subtitle:@"选择素材包 zip/deb（204 款真机套壳）"
                                        accessory:nil];
    [importRow addTarget:self action:@selector(importTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:importRow];

    UIStackView *styleCard = [self addCard];
    [styleCard addArrangedSubview:[self captionView:@"风格模板"]];

    NSMutableArray<WCRowControl *> *rows = [NSMutableArray array];
    NSMutableArray<UIImageView *> *thumbViews = [NSMutableArray array];
    UIImage *sample = [self sampleImage];
    NSMutableArray<UILabel *> *checks = [NSMutableArray array];
    for (NSInteger index = 0; index < SSFrameTemplateCount; index++) {
        UILabel *check = [UILabel new];
        check.text = @"已选";
        check.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        check.textColor = UIColor.systemBlueColor;
        UIImage *thumb = SSApplyFrameTemplate(sample, index) ?: sample;
        WCRowControl *row = [self rowWithTitle:SSFrameTemplateName(index)
                                       subtitle:nil
                                      accessory:check
                                     thumbnail:thumb];
        row.tag = index;
        [row addTarget:self action:@selector(templateTapped:) forControlEvents:UIControlEventTouchUpInside];
        [styleCard addArrangedSubview:row];
        [rows addObject:row];
        [checks addObject:check];
        if (row.thumbnailView) [thumbViews addObject:row.thumbnailView];
    }
    self.templateRows = rows;
    self.templateChecks = checks;
    self.templateThumbViews = thumbViews;

    [self.stack addArrangedSubview:[self hintView:@"真机套壳为 204 款素材（iPhone / iPad / Apple Watch），需导入素材包后可选。长图按屏幕宽度缩放并纵向补长机身，不裁切内容。"]];
    [self reloadState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadState];
}

// 风格模板示意图随系统深浅模式重绘（样张底色/占位条，模板框本身不变）
- (UIImage *)sampleImage {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    CGSize sampleSize = CGSizeMake(120.0, 240.0);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sampleSize];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [(dark ? [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:1.0]
               : [UIColor colorWithRed:0.92 green:0.94 blue:0.98 alpha:1.0]) setFill];
        UIRectFill(CGRectMake(0, 0, sampleSize.width, sampleSize.height));
        for (NSInteger i = 0; i < 8; i++) {
            [[UIColor colorWithWhite:(dark ? 0.30 : 0.75) alpha:1.0] setFill];
            UIRectFill(CGRectMake(12.0, 16.0 + i * 28.0, 96.0, 10.0));
        }
        [[UIColor colorWithRed:0.07 green:0.58 blue:0.65 alpha:1.0] setFill];
        UIRectFill(CGRectMake(12.0, 16.0, 96.0, 18.0));
    }];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    UIImage *sample = [self sampleImage];
    for (NSInteger i = 0; i < (NSInteger)self.templateThumbViews.count; i++) {
        self.templateThumbViews[(NSUInteger)i].image = SSApplyFrameTemplate(sample, i) ?: sample;
    }
}

- (void)reloadState {
    NSString *mockup = WCConfigString(@"frameMockup", @"");
    NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    BOOL pack = SSMockupPackInstalled();
    if (!pack) mockup = @"";
    self.selectedTemplate = mockup.length ? -1 : template;

    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != self.selectedTemplate);
    }

    if (!pack) {
        self.mockupRow.subtitleLabel.text = @"未导入套壳素材（点按查看说明）";
        return;
    }
    NSString *title = @"未选择（点按选择机型）";
    if (mockup.length) {
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) {
                title = [NSString stringWithFormat:@"已选择：%@", SSMockupDisplayName(item)];
                break;
            }
        }
    }
    self.mockupRow.subtitleLabel.text = title;
}

- (void)templateTapped:(WCRowControl *)sender {
    NSInteger template = sender.tag;
    if (template < 0 || template >= SSFrameTemplateCount) return;
    self.selectedTemplate = template;
    WCConfigSetObject(@"frameTemplate", @(template));
    WCConfigSetObject(@"frameMockup", @"");
    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != template);
    }
    self.mockupRow.subtitleLabel.text = @"未选择（点按选择机型）";
}

- (void)mockupRowLongPressed:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) {
        NSString *mockup = WCConfigString(@"frameMockup", @"");
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) {
                [[UIImpactFeedbackGenerator alloc]
                    initWithStyle:UIImpactFeedbackStyleMedium].impactOccurred;
                SSMockupPreviewShowFromView(self.mockupRow, item);
                break;
            }
        }
    } else if (press.state == UIGestureRecognizerStateEnded ||
               press.state == UIGestureRecognizerStateCancelled ||
               press.state == UIGestureRecognizerStateFailed) {
        SSMockupPreviewHide();
    }
}

- (void)mockupTapped {
    if (!SSMockupPackInstalled()) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未导入套壳素材包"
                                                                         message:@"请先点下方「导入套壳素材包」选择素材包 zip/deb（204 款真机套壳）。越狱时导入存到统一目录与截图工具、越狱版共用；没越狱存到本 App 内，只在本 App 可用。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"去导入" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [self importTapped];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self.navigationController pushViewController:[SSMockupPickerController new] animated:YES];
}

- (void)importTapped {
    UIDocumentPickerViewController *picker = nil;
    if (@available(iOS 14.0, *)) {
        // zip + deb：deb 无系统 UTType，用扩展名动态类型并带 public.data
        // 兜底，否则文件 App 里 deb 会灰掉选不了。
        NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObject:UTTypeZIP];
        UTType *debType = [UTType typeWithFilenameExtension:@"deb"];
        if (debType) [types addObject:debType];
        [types addObject:UTTypeData];
        picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    }
    if (!picker) {
        picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.zip-archive", @"public.data" ] inMode:UIDocumentPickerModeImport];
    }
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *message = nil;
        BOOL ok = WCImportMockupPackAtURL(url, &message);
        if (scoped) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishImportWithSuccess:ok message:message];
        });
    });
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    NSLog(@"[ScrollshotCC-WeChat] mockup import cancelled");
}

- (void)finishImportWithSuccess:(BOOL)success message:(NSString *)message {
    NSString *title = success ? @"导入成功" : @"导入失败";
    NSString *body = success
        ? [NSString stringWithFormat:@"已导入 %lu 款真机套壳，可在「真机套壳」里选择。%@",
           (unsigned long)SSMockupList().count,
           message.length ? [@"\n" stringByAppendingString:message] : @""]
        : (message ?: @"素材包无法导入");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    [self reloadState];
}

@end


#pragma mark - 口味调节 page（同控制中心版）

@interface WCTasteSettingsController : WCBaseController
@end

@implementation WCTasteSettingsController {
    UISegmentedControl *_hapticSeg;
    UISegmentedControl *_displaySeg;
    UISegmentedControl *_targetSeg;
    UIButton *_previewCopy, *_previewSave, *_previewDelete;
    UIColorWell *_bgWell, *_textWell, *_iconWell;
    WCPillLabel *_bgHexPill, *_textHexPill, *_iconHexPill;
    UISlider *_radiusSlider, *_alphaSlider, *_iconSizeSlider, *_textSizeSlider;
    WCPillLabel *_radiusPill, *_alphaPill, *_iconSizePill, *_textSizePill;
    UISwitch *_customSwitch, *_buttonCustomSwitch;
    UISegmentedControl *_layoutSeg;
    UISlider *_previewSizeSlider, *_buttonSizeSlider;
    WCPillLabel *_previewSizePill, *_buttonSizePill;
}

- (NSArray<NSString *> *)targetKinds {
    switch (_targetSeg.selectedSegmentIndex) {
        case 1: return @[@"copy"];
        case 2: return @[@"save"];
        case 3: return @[@"delete"];
        default: return @[@"copy", @"save", @"delete"];
    }
}
- (NSString *)representativeKind { return [self targetKinds].firstObject; }

- (void)stylePreviewButton:(UIButton *)button title:(NSString *)title kind:(NSString *)kind {
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    NSInteger mode = WCConfigInteger(@"btnDisplayMode", 0);
    config.title = mode == 1 ? nil : title;
    config.image = mode == 2 ? nil : WCButtonIcon(kind, (mode == 1 ? 20.0 : 13.0) * WCButtonIconScale());
    UIColor *iconTint = WCButtonIconColor(kind);
    config.imageColorTransformer = ^UIColor *(__unused UIColor *incoming) { return iconTint; };
    config.imagePadding = 2.5;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4.0, 2.0, 4.0, 2.0);
    config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    UIBackgroundConfiguration *bg = config.background;
    bg.cornerRadius = WCButtonCornerRadius(kind);
    config.background = bg;
    config.baseBackgroundColor = [WCButtonBackgroundColor(kind) colorWithAlphaComponent:WCButtonBackgroundAlpha(kind)];
    config.baseForegroundColor = WCButtonTextColor(kind);
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey, id> *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [UIFont systemFontOfSize:10.5 * WCButtonTextScale() weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration = config;
}

- (UIButton *)previewButton:(NSString *)title kind:(NSString *)kind {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.heightAnchor constraintEqualToConstant:34.0].active = YES;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.28;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    [self stylePreviewButton:button title:title kind:kind];
    return button;
}

- (void)refreshPreview {
    [self stylePreviewButton:_previewCopy title:@"复制" kind:@"copy"];
    [self stylePreviewButton:_previewSave title:@"保存" kind:@"save"];
    [self stylePreviewButton:_previewDelete title:@"删除" kind:@"delete"];
    NSString *kind = [self representativeKind];
    _bgWell.selectedColor = WCButtonBackgroundColor(kind);
    _textWell.selectedColor = WCButtonTextColor(kind);
    _iconWell.selectedColor = WCButtonIconColor(kind);
    _bgHexPill.text = WCHexFromColor(WCButtonBackgroundColor(kind));
    _textHexPill.text = WCHexFromColor(WCButtonTextColor(kind));
    _iconHexPill.text = WCHexFromColor(WCButtonIconColor(kind));
    _radiusSlider.value = (float)WCButtonCornerRadius(kind);
    _radiusPill.text = [NSString stringWithFormat:@"%.0f pt", WCButtonCornerRadius(kind)];
    _alphaSlider.value = (float)(WCButtonBackgroundAlpha(kind) * 100.0);
    _alphaPill.text = [NSString stringWithFormat:@"%.0f%%", WCButtonBackgroundAlpha(kind) * 100.0];
    _iconSizeSlider.value = (float)(WCButtonIconScale() * 100.0);
    _iconSizePill.text = [NSString stringWithFormat:@"%.0f%%", WCButtonIconScale() * 100.0];
    _textSizeSlider.value = (float)(WCButtonTextScale() * 100.0);
    _textSizePill.text = [NSString stringWithFormat:@"%.0f%%", WCButtonTextScale() * 100.0];
}

- (UISegmentedControl *)segmentedWithItems:(NSArray<NSString *> *)items action:(SEL)action {
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:items];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    [seg.heightAnchor constraintEqualToConstant:32.0].active = YES;
    [seg addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return seg;
}

- (UIView *)sliderRow:(NSString *)title slider:(UISlider *)slider pill:(WCPillLabel *)pill {
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = title;
    label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    label.textColor = UIColor.labelColor;
    [label.widthAnchor constraintEqualToConstant:78.0].active = YES;
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, slider, pill]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    [row.heightAnchor constraintEqualToConstant:44.0].active = YES;
    return [self insetView:row horizontal:kWCWRowPadX vertical:0];
}

- (UISlider *)sliderMin:(float)min max:(float)max action:(SEL)action {
    UISlider *slider = [UISlider new];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.continuous = YES;
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return slider;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"口味调节";

    // 实时预览
    UIStackView *previewCard = [self addCard];
    [previewCard addArrangedSubview:[self captionView:@"实时预览 · 与监控窗按键一致"]];
    _previewCopy = [self previewButton:@"复制" kind:@"copy"];
    _previewSave = [self previewButton:@"保存" kind:@"save"];
    _previewDelete = [self previewButton:@"删除" kind:@"delete"];
    UIStackView *previewRow = [[UIStackView alloc] initWithArrangedSubviews:@[_previewCopy, _previewSave, _previewDelete]];
    previewRow.axis = UILayoutConstraintAxisHorizontal;
    previewRow.distribution = UIStackViewDistributionFillEqually;
    previewRow.spacing = 5.0;
    [previewCard addArrangedSubview:[self insetView:previewRow horizontal:kWCWRowPadX vertical:8.0]];

    // 震动 + 按键显示方式（震动下方，无小字）
    UIStackView *hapticCard = [self addCard];
    [hapticCard addArrangedSubview:[self captionView:@"震动强度"]];
    _hapticSeg = [self segmentedWithItems:@[@"关闭", @"轻", @"中", @"强", @"原版"] action:@selector(hapticChanged:)];
    _hapticSeg.selectedSegmentIndex = MAX(0, MIN(4, WCConfigInteger(@"hapticLevel", 1)));
    [hapticCard addArrangedSubview:[self insetView:_hapticSeg horizontal:kWCWRowPadX vertical:4.0]];
    [hapticCard addArrangedSubview:[self captionView:@"按键显示方式"]];
    _displaySeg = [self segmentedWithItems:@[@"文字+logo", @"纯logo", @"单文字"] action:@selector(displayChanged:)];
    _displaySeg.selectedSegmentIndex = MAX(0, MIN(2, WCConfigInteger(@"btnDisplayMode", 0)));
    [hapticCard addArrangedSubview:[self insetView:_displaySeg horizontal:kWCWRowPadX vertical:4.0]];

    // 监控窗位置（同越狱版）
    UIStackView *positionCard = [self addCard];
    [positionCard addArrangedSubview:[self captionView:@"监控窗位置"]];
    _customSwitch = [UISwitch new];
    _customSwitch.onTintColor = UIColor.systemGreenColor;
    _customSwitch.on = WCConfigInteger(@"monitorCustom", 0) != 0;
    [_customSwitch addTarget:self action:@selector(customPositionChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self rowWithIcon:@"ps_widget" title:@"预览自定义位置" subtitle:@"开启后长按预览窗拖动" accessory:_customSwitch]];
    _previewSizePill = [self valuePillWithText:@"100%"];
    _previewSizeSlider = [self sliderMin:60 max:120 action:@selector(previewSizeChanged:)];
    _previewSizeSlider.continuous = YES;
    CGFloat pScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"previewScale", 1.0)));
    _previewSizeSlider.value = (float)(pScale * 100.0);
    _previewSizePill.text = [NSString stringWithFormat:@"%.0f%%", pScale * 100.0];
    [positionCard addArrangedSubview:[self sliderRow:@"预览大小" slider:_previewSizeSlider pill:_previewSizePill]];
    _buttonCustomSwitch = [UISwitch new];
    _buttonCustomSwitch.onTintColor = UIColor.systemGreenColor;
    _buttonCustomSwitch.on = WCConfigInteger(@"buttonCustom", 0) != 0;
    [_buttonCustomSwitch addTarget:self action:@selector(buttonCustomChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self rowWithIcon:@"ps_widget" title:@"按键自定义位置" subtitle:@"开启后长按任意按键拖动整组" accessory:_buttonCustomSwitch]];
    _buttonSizePill = [self valuePillWithText:@"100%"];
    _buttonSizeSlider = [self sliderMin:60 max:120 action:@selector(buttonSizeChanged:)];
    _buttonSizeSlider.continuous = YES;
    CGFloat bScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"buttonScale", 1.0)));
    _buttonSizeSlider.value = (float)(bScale * 100.0);
    _buttonSizePill.text = [NSString stringWithFormat:@"%.0f%%", bScale * 100.0];
    [positionCard addArrangedSubview:[self sliderRow:@"按键大小" slider:_buttonSizeSlider pill:_buttonSizePill]];
    _layoutSeg = [self segmentedWithItems:@[@"按键横排", @"按键竖排"] action:@selector(layoutChanged:)];
    _layoutSeg.selectedSegmentIndex = MAX(0, MIN(1, WCConfigInteger(@"buttonLayout", 0)));
    [positionCard addArrangedSubview:[self insetView:_layoutSeg horizontal:kWCWRowPadX vertical:4.0]];

    // 按键外观
    UIStackView *buttonCard = [self addCard];
    [buttonCard addArrangedSubview:[self captionView:@"监控窗按键"]];
    _targetSeg = [self segmentedWithItems:@[@"全部", @"复制", @"保存", @"删除"] action:@selector(targetChanged:)];
    _targetSeg.selectedSegmentIndex = 0;
    [buttonCard addArrangedSubview:[self insetView:_targetSeg horizontal:kWCWRowPadX vertical:4.0]];
    [buttonCard addArrangedSubview:[self hintView:@"选「全部」一次改三个键，选单个键只改它自己。"]];

    _bgWell = [UIColorWell new]; _bgWell.supportsAlpha = NO; _bgHexPill = [self valuePillWithText:@""];
    [_bgWell addTarget:self action:@selector(bgColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *bgAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_bgHexPill, _bgWell]];
    bgAccessory.axis = UILayoutConstraintAxisHorizontal; bgAccessory.spacing = 8.0; bgAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"背景颜色" subtitle:nil accessory:bgAccessory]];

    _textWell = [UIColorWell new]; _textWell.supportsAlpha = NO; _textHexPill = [self valuePillWithText:@""];
    [_textWell addTarget:self action:@selector(textColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *textAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_textHexPill, _textWell]];
    textAccessory.axis = UILayoutConstraintAxisHorizontal; textAccessory.spacing = 8.0; textAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"文字颜色" subtitle:nil accessory:textAccessory]];

    _iconWell = [UIColorWell new]; _iconWell.supportsAlpha = NO; _iconHexPill = [self valuePillWithText:@""];
    [_iconWell addTarget:self action:@selector(iconColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *iconAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_iconHexPill, _iconWell]];
    iconAccessory.axis = UILayoutConstraintAxisHorizontal; iconAccessory.spacing = 8.0; iconAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"图标颜色" subtitle:nil accessory:iconAccessory]];

    _iconSizeSlider = [self sliderMin:50 max:200 action:@selector(iconSizeChanged:)];
    _iconSizePill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"图标大小" slider:_iconSizeSlider pill:_iconSizePill]];
    _textSizeSlider = [self sliderMin:50 max:200 action:@selector(textSizeChanged:)];
    _textSizePill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"文字大小" slider:_textSizeSlider pill:_textSizePill]];
    _radiusSlider = [self sliderMin:0 max:17 action:@selector(radiusChanged:)];
    _radiusPill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景圆弧" slider:_radiusSlider pill:_radiusPill]];
    _alphaSlider = [self sliderMin:0 max:100 action:@selector(alphaChanged:)];
    _alphaPill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景不透明度" slider:_alphaSlider pill:_alphaPill]];
    [buttonCard addArrangedSubview:[self hintView:@"默认背景完全不透明，看得最清楚；想透出底下画面就往左拉。圆弧拉满是胶囊形，拉到 0 是直角。"]];

    [self refreshPreview];
}

- (void)hapticChanged:(UISegmentedControl *)seg {
    WCConfigSetObject(@"hapticLevel", @(seg.selectedSegmentIndex));
    NSInteger level = seg.selectedSegmentIndex;
    if (level >= 4) { AudioServicesPlaySystemSound(4095); return; }
    if (level >= 1 && level <= 3) {
        UIImpactFeedbackStyle style = level == 1 ? UIImpactFeedbackStyleLight :
                                      level == 2 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleHeavy;
        UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
        [gen prepare];
        [gen impactOccurred];
    }
}
- (void)displayChanged:(UISegmentedControl *)seg {
    WCConfigSetObject(@"btnDisplayMode", @(seg.selectedSegmentIndex));
    [self refreshPreview];
}
- (void)targetChanged:(__unused UISegmentedControl *)seg { [self refreshPreview]; }
- (void)bgColorChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnBg_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)textColorChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnText_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)iconColorChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnIcon_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)radiusChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnRadius_" stringByAppendingString:kind], @(v));
    [self refreshPreview];
}
- (void)alphaChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnAlpha_" stringByAppendingString:kind], @(v / 100.0));
    [self refreshPreview];
}
- (void)iconSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    WCConfigSetObject(@"btnIconScale", @(v / 100.0));
    [self refreshPreview];
}
- (void)textSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    WCConfigSetObject(@"btnTextScale", @(v / 100.0));
    [self refreshPreview];
}
- (void)customPositionChanged:(UISwitch *)sender { WCConfigSetObject(@"monitorCustom", @(sender.isOn ? 1 : 0)); }
- (void)buttonCustomChanged:(UISwitch *)sender { WCConfigSetObject(@"buttonCustom", @(sender.isOn ? 1 : 0)); }
- (void)layoutChanged:(UISegmentedControl *)seg { WCConfigSetObject(@"buttonLayout", @(seg.selectedSegmentIndex)); }
- (void)previewSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    WCConfigSetObject(@"previewScale", @(v / 100.0));
    _previewSizePill.text = [NSString stringWithFormat:@"%.0f%%", v];
}
- (void)buttonSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    WCConfigSetObject(@"buttonScale", @(v / 100.0));
    _buttonSizePill.text = [NSString stringWithFormat:@"%.0f%%", v];
}
@end

#pragma mark - Mockup pack import

BOOL WCImportMockupPackAtURL(NSURL *zipURL, NSString **outMessage) {
    if (!zipURL) {
        if (outMessage) *outMessage = @"没有选择文件";
        return NO;
    }
    NSString *support = WCSupportDirectory();
    NSString *tmp = [support stringByAppendingPathComponent:@"import-tmp"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:tmp error:nil];
    NSError *error = nil;
    // deb 与 zip 都收：按扩展名或 ar 魔数判断走 deb 解包。
    BOOL isDeb = [zipURL.pathExtension.lowercaseString isEqualToString:@"deb"];
    if (!isDeb) {
        NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:zipURL.path];
        NSData *magic = [handle readDataOfLength:8];
        [handle closeFile];
        isDeb = magic.length == 8 && memcmp(magic.bytes, "!<arch>\n", 8) == 0;
    }
    BOOL extracted = isDeb ? WCExtractDebFile(zipURL.path, tmp, &error)
                           : WCUnzipFile(zipURL.path, tmp, &error);
    if (!extracted) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = error.localizedDescription ?: @"解压失败";
        return NO;
    }
    // 清单递归找：zip 是 Mockups/manifest.json，deb 是
    // var/mobile/ScreenshotTools/滚动长截图素材/manifest.json 这类深路径。
    // 优先路径含「滚动长截图素材」的，其次 Mockups，其次最浅的。
    NSString *manifestDir = nil;
    NSInteger manifestScore = -1;
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:tmp];
    for (NSString *relative in enumerator) {
        if (![relative.lastPathComponent isEqualToString:@"manifest.json"]) continue;
        NSInteger score = 0;
        if ([relative rangeOfString:@"滚动长截图素材"].location != NSNotFound) score = 3;
        else if ([relative rangeOfString:@"Mockups"].location != NSNotFound) score = 2;
        else score = 1;
        score = score * 100 - (NSInteger)[relative componentsSeparatedByString:@"/"].count;
        if (score > manifestScore) {
            manifestScore = score;
            manifestDir = [tmp stringByAppendingPathComponent:relative.stringByDeletingLastPathComponent];
        }
    }
    // cfg 布局素材包（素材名文件夹/png+cfg，无 manifest）也认：收集含
    // png+cfg 的文件夹，导入后与 manifest 布局同目录共存。
    NSMutableArray<NSString *> *cfgFolders = [NSMutableArray array];
    if (!manifestDir) {
        NSMutableArray<NSString *> *scanRoots = [NSMutableArray arrayWithObject:tmp];
        for (NSString *name in [fm contentsOfDirectoryAtPath:tmp error:nil]) {
            NSString *child = [tmp stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:child isDirectory:&isDir] && isDir)
                [scanRoots addObject:child];
        }
        for (NSString *scanRoot in scanRoots) {
            for (NSString *name in [fm contentsOfDirectoryAtPath:scanRoot error:nil]) {
                if ([name hasPrefix:@"."]) continue;
                NSString *child = [scanRoot stringByAppendingPathComponent:name];
                BOOL isDir = NO;
                if (![fm fileExistsAtPath:child isDirectory:&isDir] || !isDir) continue;
                BOOL hasPNG = NO, hasCFG = NO;
                for (NSString *file in [fm contentsOfDirectoryAtPath:child error:nil]) {
                    NSString *ext = file.pathExtension.lowercaseString;
                    if ([ext isEqualToString:@"png"]) hasPNG = YES;
                    else if ([ext isEqualToString:@"cfg"]) hasCFG = YES;
                }
                if (hasPNG && hasCFG) [cfgFolders addObject:child];
            }
            if (cfgFolders.count) break;
        }
    }
    if (!manifestDir && !cfgFolders.count) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = @"素材包里没有找到套壳素材（manifest.json 或 png+cfg 素材文件夹）";
        return NO;
    }
    // 导入优先落统一目录 /var/mobile/ScreenshotTools/滚动长截图素材（与
    // 截图工具、越狱版共用一份）；没越狱时宿主沙盒写不了统一目录，
    // 回落宿主容器 Documents/滚动长截图素材（本 App 内可用，每个 App
    // 各导入一次）。先探写再拷：探写失败直接换落点，不动已有素材、
    // 不把沙盒权限错误报给用户。合并写入不整夹删除，cfg 文件夹保留。
    NSMutableArray<NSString *> *dests =
        [NSMutableArray arrayWithObject:SSMockupSharedDirectory()];
    NSString *container = SSMockupContainerDirectory();
    if (container.length) [dests addObject:container];
    BOOL imported = NO;
    BOOL importedToContainer = NO;
    for (NSString *dest in dests) {
        [fm createDirectoryAtPath:dest withIntermediateDirectories:YES
                       attributes:nil error:nil];
        NSString *probe = [dest stringByAppendingPathComponent:@".ss-write-probe"];
        if (![[NSData data] writeToFile:probe atomically:YES]) continue;
        [fm removeItemAtPath:probe error:nil];
        BOOL ok = YES;
        if (manifestDir) {
            // 先拷素材文件、manifest 最后落（中途失败不留半截清单抢优先级）。
            NSMutableArray<NSString *> *names =
                [[fm contentsOfDirectoryAtPath:manifestDir error:nil] mutableCopy];
            [names removeObject:@"manifest.json"];
            [names addObject:@"manifest.json"];
            for (NSString *name in names) {
                if ([name hasPrefix:@"."]) continue;
                NSString *src = [manifestDir stringByAppendingPathComponent:name];
                NSString *dst = [dest stringByAppendingPathComponent:name];
                [fm removeItemAtPath:dst error:nil];
                if (![fm copyItemAtPath:src toPath:dst error:nil]) { ok = NO; break; }
            }
        } else {
            for (NSString *folder in cfgFolders) {
                NSString *dst = [dest stringByAppendingPathComponent:folder.lastPathComponent];
                [fm removeItemAtPath:dst error:nil];
                if (![fm copyItemAtPath:folder toPath:dst error:nil]) { ok = NO; break; }
            }
        }
        if (ok) {
            imported = YES;
            importedToContainer = container.length && [dest isEqualToString:container];
            break;
        }
    }
    [fm removeItemAtPath:tmp error:nil];
    if (!imported) {
        if (outMessage) *outMessage = @"素材包写入失败，请重试";
        return NO;
    }
    SSMockupInvalidate();
    // 新导入素材当场后台解码+蒙版缓存（只补缺的，已缓存不重做）。
    SSMockupPrecacheAll();
    if (outMessage) *outMessage = importedToContainer
        ? @"素材已存到本 App 内（未越狱写不了统一目录），只在本 App 可用，其他 App 需各导入一次。"
        : nil;
    return YES;
}

#pragma mark - 开发者模式（安全区）
static UIImage *WCDevImageFromBase64(NSString *b64) {
    NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    return data ? [UIImage imageWithData:data] : nil;
}
static UIColor *WCDevSilver(void) { return [UIColor colorWithRed:0.92 green:0.94 blue:0.96 alpha:1.0]; }
static UIColor *WCDevIce(void) { return [UIColor colorWithRed:0.55 green:0.85 blue:1.00 alpha:1.0]; }
static UIColor *WCDevJade(void) { return [UIColor colorWithRed:0.55 green:0.95 blue:0.70 alpha:1.0]; }
static UIColor *WCDevRed(void) { return [UIColor colorWithRed:1.00 green:0.24 blue:0.35 alpha:1.0]; }
// 滑杆/胶囊/图标砖等 UI 强调色：深色保持原色，浅色同色相加深，保证银白/玉髓绿
// 在浅色玻璃卡上可读。机壳素材与示意图色带本体不走这里，颜色不变。
static UIColor *WCDevAccentColor(UIColor *base, CGFloat alpha) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        UIColor *color = base;
        if (tc.userInterfaceStyle != UIUserInterfaceStyleDark) {
            CGFloat r, g, b, a;
            if ([base getRed:&r green:&g blue:&b alpha:&a]) {
                (void)a;
                color = [UIColor colorWithRed:r * 0.58 green:g * 0.58 blue:b * 0.58 alpha:1.0];
            }
        }
        return [color colorWithAlphaComponent:alpha];
    }];
}

// 机壳素材（夕熙提供新图 1470x2993，原样使用不扣图，缩至 490x998 PNG 透明底 base64 内嵌）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"iVBORw0KGgoAAAANSUhEUgAAAeoAAAPmCAYAAAArMNxoAACGx0lEQVR42u39eZwcd2Hn/7/r6HOme+5Dt3zbkrExPjAGLOGAYy5D"
        @"QsYcgQ3J7uZgQ7K7+fLLuZH13f0u5Jds9rchkC9JICHG+BCGcBNiggQGA7YBX8JYxvKhc+6j767j94f6U64pdY9GsiRL8uv5eMxD"
        @"o5me7urqqnp/7pIAAAAAAAAAAAAAADg5LHbBC7/PwzCUJN18882H/W7nzp2n1Wc0Njambdu2dfx/8mfm+7GxMUmKvm/3HMnHGMnn"
        @"Mt8nf99pe9q9h+TrJLer0+sv19H8TXL7l/P45Pa1+7vl7IelPqfnc1wc62OWc7y1e9/Led5Ox9fRfGZHu/2nig0bNoTtfn7zzTeH"
        @"ltX2EhRyKSeoT6v9t2XLFmvnzp3Whg0b2u7PjRs3ho8++mjYOug5wAGc1sIwtG6++WZr48aN1qOPPtr2urdz585ww4YNYSzsufYR"
        @"1Cd2P4VhqJtuusk2Ybxx48bwpptu8o/hueyxsTFrw4YNqYmJCdfzPEdSKpVKpYMgyIZhmArD0PE8z81ms65t22nXdeMniJNKpWxJ"
        @"bhAElm3bhx388cd7nifXdeV53pKPif+83fOax5i/8zxPtm1b7V673WOPJP5Y8xy2bYdBEFiSZNt2aF4v/ph27y2+HcnfH2mbltp3"
        @"yb+NP3apn7d7zFKvm3z9IAii/dDuNdt9lu3eR6ftiO/npT5Lsx3x7zv9bfK5zd9IUru/M5+veb3k8Zd8bOx7K36sJI7P6Ged9nt8"
        @"O9p9vu2Ox3bHRPI1W9scdjoWgiCw2v2+3bF6pPPwSMz+bjabXus1g2azGZjnaTabwcLCQiMMw8BxHC+VSgXpdLpuWVazVCrVU6lU"
        @"w3Vdf2hoyNu/f7//t3/7t76k4GgvfFu2bLEl2fEQ37p1a0iAE9THtE+2bNkSlRSPFMgf+MAHCrVabTiTyYxKGg7DsF9Sv+u6/a7r"
        @"FsMw7LEsKx+GYbekLsdxCpIc27a7LMvKBEGQtm3bDcPQsW3baf1rhWFoW5Zl27ZtAlqWZclxnOj/5ndBEETfW5Yly7Ki5vToTcWa"
        @"r8z35jHmb4IgWPLvzWOSz5FsGov/vfm+3eub5/R9f9HjzHuLv6/49pjHme2xbXvR33b8YGPbb/4mvm1hGCoIAjmO0/Y9JF8//n9J"
        @"chznsNePP0ennyf3pdmu5GdvPp9225Dcf50+D/Ovef+JC3o8wA57/8vZpuTnG/99p9dfapvir508DpPHRrtjrd3v250P8ddI/t68"
        @"7+TxktzX5ufmPccfH/+7+DEYP3+T25Dcd8ltTZ4Hyc8y+b7MY5L7PQxD+b4ftgpSgWVZYRiGfut7LwgCX1IjDMOapFoYho0wDBcs"
        @"y6qEYViyLKtsWdZ8EAQlz/PGHceZlTQTBMFkpVLZ393dffDP/uzPSpLaXkfvvPNOJ1YrDwhvgrpjM46pLW/durVdEdX6tV/7tRWF"
        @"QuF827bPcRznpbZtr3EcZ63jOKts2+5JpVKZTCYj13WVSqVk27Zs25ZlWbJtO7qIm/+b0DXhYB4fP+FNyT0eXrZth7ETPzQ/j180"
        @"giBQGIZRqTv+ur7vy3Gc6N/4xaBd+AVBINd1F53U8QuO7/tKp9NR2JrXMI+P/227C6ukRX/bumiYGlz081hN67CLYPy9J1/D7D/z"
        @"d2a7zT4wBYIwDKOAjhdG2l1g4+Ea//v4a8cv0PEANz/zfT8Kd7Mdyd+nUqnDAipeqIk/Pn7RN8zn265gES8Mxd+f2d74z83jksdC"
        @"Mpg6FRrj29xpm9oVVOKfh3me5LHe7phNhp3jONFx2S5wO1wTovdt3nP8/DLPG98/yQJ0/LHJ7TaPM8dBvIAUPy/iBdZWjT1632a/"
        @"JoM5flzFjgkr/hlLsuLHbrIgap4vGe7m/Zjtiz/OPJfnefI8T41GQ81ms+n7/lwQBAckPeP7/u4gCB4Mw/BJy7J+unv37v3btm3z"
        @"29S+XdNluHXr1oCgfhHXmiXZN998s5/oN7bf9773rUmlUpfbtr3BcZyNjuNscBzn7Ewm053P56Mwdl03CljXdcNUKhWkUqnQsiy5"
        @"rivHcaKLjeu6ViucLXMi2bZttbuQxE/0MAwtc3ExgW9OUHOCxH/WrsQfD4p2FyhzIYgHUXwbkhc9cwFoVwtO1n7jta14wSReg0q+"
        @"j/jFL1mbS763ZK0t/jfx54vXeM1jzP87tSzEQ22plohOYdOptSL+vbngxbevUw27XbAkL9idau/Jzyb+b7sCSryAk6y5LbVNyXBO"
        @"HnPtarXJ99mudSL+d/GCzVKtPe1qtfECTbsCXjI0Pc9b9HedWleS4ZqshbcrVJkCmQn8dgXC+PbHC9fmb+LHT/x4SBYAk+d5/LNs"
        @"fdZh/BqQ/Jw9z5PjOKF5Ld/3Q1MTN4FtCu5BEKharVpBENhBEFjmZ57nKQgC1et11Wo11ev1sud5T/m+/xPf938aBMEj9Xr9xwcP"
        @"HtwVD+9Wf7izc+fOcNu2bcGLsbb9ogpq00eSrDW/4x3vGBkaGrrKtu2fc113s+M453V3d+ez2azitWTHccJcLuenUimlUikrlUpZ"
        @"juNYqVRK6XTaMiHrOI5SqdSiC4D5efwkNt/HAyP++041mCM1OR6pabVTE267Zrj47+Ol+2SzXLsm1/j7iV9c4heedjWNIzXTJ2vS"
        @"7X7XrrkyXoNJPm+H/svDmi7b1eTjtcjkBbZTwaZT03SnfbnUNsYvqskCTPw9JC/WyTBs10zdrnDQaX8nt8mESqdjot02JZvW4+dC"
        @"sgujXYEk+fzJv022JHTq4uhU6I0Xbkw4dTrHjrSfOhVa4oWE+OvHz6Vk4CfPzWSrVLtm8eTnmWxpSbaOxWrj0Wdgfm/OZVObNgWI"
        @"RqMRtvZTWK/XQ9/3w0ajoUqlYnueZzcaDQVBYIJbpVKp6fv+Y0EQfK9Sqdwt6bsf/vCH9yRr2y+2JvIXQ1BbY2Nj9p133hnEas7W"
        @"b/7mb77UcZxfSKVSm1zXvbRQKPTkcjm1Qle5XM7P5/NhJpNRJpOxM5mMlU6nrWRt2nXdqPZswjeVSkUnVryGHA/nZK2hXW00eeE7"
        @"Ut/wcvpG29WGkhel+DYd6XWX6suNPy4ZZu0uEsvpY16qsNGuP3CpfuVkLWyp/RCvnXTqs2wXRMnw6BRanfq92xVMOtWSj2b/daoR"
        @"J4PxSP3NnfZ9u8JUu/3U6bNYqpUiGbTtQrfd8X2kc6bTPut0XLQ7xpfa/mQNPH5sxFvJjvS37bal0/MmC0rxz7LdcdquCyNec49v"
        @"nylIxJu9Tc3Z/N73/ejfMAzVbDajWnWz2QwbjUboeV5Qq9VUqVSsSqXi1Ot1NRoN1Wo1zc/Pl4Ig+JHv+99tNpuf+z//5//cp9hA"
        @"ti1btrhbt271z/TAPmODul3t+d/9u393SVdX1/WpVOpd6XT6pT09PVY2m1U2m1U+nw9aX3Y2m7VaX0qlUspkMlEt2YRyOp2OwjrZ"
        @"32q+TOnS8zw1m035vq9msxn935REzVe82SnZd5VsDmt3oehUw25XazcnWDIslurDiwdWslk9XkNuV5tpV7KPP2+8P7/dxTnZxLjU"
        @"hSv5fuIXomQfavKC366fsV2NKFkzi9dQ24VW8n21G/TTbiBf8qLabiBWp5r9kQqB8f7iTgOROm1Tu/Bs11+dbFZO1kDbNSF3Crxk"
        @"gHTqK29Xw483Mce7XzoVZM12tBtV3a5w164lJl7DPVKh5kiFq3b998kxJPFQTjbtt9t/yVCPt+bFx9aYf82XuQ6aSo3jONF10VRS"
        @"4tdGc10Mw1CmBm2ugSa0G42GGo2G6vV6WKvVwnK5HJjgrlarqtfrmp+fV6PReLDRaNzVbDa//JGPfOSH5vlbA9LO2P5s6wwNaJkP"
        @"7I1vfGPf6Ojo21Kp1K/mcrmr+/v77Vwup2w2q+7ubi+fz1vFYtHO5/NRaKfT6UVf5iA0/Tme56larapUKqlcLmt+fl5zc3Mql8sq"
        @"l8taWFhQuVyOmnNM6bDZbEYHpwnmeB9Qshk3eeK1C+NOJ3ny75P9s+0uGkv1/Safu514UHeq5Se3PwgCNRqNaN+ZATPmAtGukNJp"
        @"YFSnvs92NfgjXRiXer12+2GpGmSyG6LdNnR6/FItJEca4dxue4+0LZ1mCxyp1t6uNt0unJc6NuIFyKW6JtoVmJbbdbDUjAhzfpia"
        @"Yy6XU1dXl3K5XHQ8LjWQsVO/dbvjYzktHu0+7+U2zS9ViO80AyN5DiUHwpoWRPOzdDqtVoujUqmUuaaqq6sr+urp6VFPT0/0/+7u"
        @"bqXT6ahr0OxvE9TmGlmr1cxXuLCwEJTL5XB+ft4119Tp6emwVqs9UKvVPjUzM3P77bffftBc/3fu3Gm1G6BGUJ8CxsbGnNa8vECS"
        @"brrppot7enp+MZPJ/Pve3t613d3dyuVy6unp8QqFgl0oFKxcLmflcjmZr3Q6LVOLlhQF7MLCgmZnZzUxMaEDBw5ocnJSc3Nzmp+f"
        @"V7VaVaVSUaVSUa1Wi0qO8Rpc8kRJTpc4VssNoqUG8Byp77FTOHVq6jyabY13D0hSvV7X5OSkJiYmtLCwIOBks21bAwMDGhkZUU9P"
        @"z6K+6CMVjo/mvO3URL7cLoylCo6dnv+YAiIR6p2mpplCTPycTqVS6urqUjabVS6XU7FYVKFQ0NDQkIaGhjQ6Oqq+vr4oyNPptCzL"
        @"ilod6/W6yuWyWn3aajQamp+fD8rlcjAzM+Oaa+/s7Ox4tVr9h0qlcscnPvGJH52JgX3aB3WyBj02NvaKnp6e38nn828bHBxMdXd3"
        @"q1gs+j09Peru7rYLhYKVz+eVz+dlatbZbDYaCDE3N6fx8XHt2bNH+/fv17PPPqvJyUnNzMxEB42p/ZrmXtOMbZqy4yd2/P/xGvSi"
        @"sA7DqIOl3VSJ081y+wLjJfZ0Oi3zuWQyGfm+r+npaU1NTalUKkUtEafj/sCpG8q2bSubzaqnp0eDg4MqFApm1LJKpZLpS207jalT"
        @"a8jxCMhjKaA/n9dNtgDEAzn++/hXfAxO8iveAmHG8cSnobquq3w+r97eXg0NDWnFihVavXq11qxZo6GhIfX19SmXyykIAjWbTVWr"
        @"VbX6sU3lKVxYWAjn5ubC+fl5p1KpaGJiIqxWq1+qVCr/+xOf+MQ32+UDQf0CbPvY2JhtSkzvete7ru3q6npfPp9/++DgoLq7u9XX"
        @"1+f19vbaPT09dnd3dxQEXV1dURNO6wPWnj179OSTT2r37t06cOBA1BRbrVYX1Y5N30q83znZzxwfmZkcUdkpgKP/W5Z0DGG06Pks"
        @"K/pgj2Y08dE0GS63j+1Izebm/+bEdl1XmUxG+Xw+aiaL98EeywC65TbDP5+L37E+9lgvsMt5r0f73Es9/li2c6kBcidqm5YzsyG+"
        @"HfHulUqlooWFhUPdVI2G/FgBO/53nUZwH22teKlzbcnzexnn2FIj9pfTAtbuWtIpwJNBngzseN92vH87Pt0yl8tF1+fBwUGtX79e"
        @"5513nlavXq3h4WH19PRIUtTtWKlUosLU7OxsOD8/709PT7uVSsUU7r9UqVT+30984hNfNi2uiQHFBPXJaOY2Af3Lv/zLF2QymT/t"
        @"7u5+19DQkAqFQtjX1xf09vbavb29VqFQUHd3twqFgrLZrBzHUbVa1YEDB7Rr1y7t2rVLP/vZz7R//36Vy2XF5/yZPhPTf9JoNKLf"
        @"mybuKJAPnQXP1ZifOzOeO8ETP2s3J1Pm5FnixAyX8cF1ekz8552+P6ZSfuLvwzYHWvIxUSnesmQnTnJzcpvSeHzO+vMN1ecb4Mcr"
        @"uI61oHGki/CJev7jWVjptE2dgtYcO53GCBzN5xgveJsCtjm3F7WAhaHCNq1gYex4VptzqN25FC5xHoRtLsjLPX/V4f9L/f2RLvxL"
        @"7dfod60AX/TY1nncLsCTA9TMOW36uc3AtPh5nsvlNDw8rLPOOkvnn3++LrjgAq1YsULFYlFhGKper2thYUGlUkmlUknz8/OamZnx"
        @"Z2Zm7FKpZM3MzGhubu7LCwsLN99yyy33J7ODoD4JzdxvetObBvv7+28uFovvHR4e7ioUCuHg4GDQ19fn9PX1qVgsyvRLd3V1qdFo"
        @"aGJiQk888YQeeughPf744zp48GDUD20GiZlBDKbJy0zSb9d0vagJOwwXh3IsvJMl4uWWjpdaGCJ5Qi01QGY5g1SWU8Jf6nFHmju6"
        @"1CCe6ES2bdmxkzr6fyvMk6X4k9HMeKJql6dD18Txep4TUfs/HjV70+WUbAEzIR0EwaKgXk6ryHKm2R1pfvVya8tLXR+OZSDksj4L"
        @"cw52OI8XnaMmzG07CvV2wR2f5prJZKLuyNbaFdH3fX19Ov/883XxxRfrggsu0MqVK5XL5aImcRPYs7Ozmp6e9qempqxSqWSPj497"
        @"5XL50wsLC39866237jkdm8NPm6DetGmTu2PHDk+S3v72t7+9p6fnz4aGhtb19PRoYGDAHxgYcPr7+1UsFtXT06NCoaBUKqV6va5n"
        @"n31WDz74oB555BHt2rVLCwsL0fSparUafZkadLKfOQzDRaXreCh3OomPtn8Ih8QDO35ixy8Q7WoFnWoxy92z4TJrNMttLVjOc3R6"
        @"/LH+3ZGe6/m+5pH2UbjM2t3R1kiP9DkutyZptfv8Eq1h8a6r+NiRF7tjGRuyVP929BU71+OtafHQNoN9TW27q6tLZ599ti666CK9"
        @"7GUv09lnn62uri41m02Vy2XNzc1pYWFB09PTmpmZ8ScnJ52FhQVNTk4eLJfLf/z3f//3Hz/datenQ0JYW7ZssbZu3RrceOONFwwM"
        @"DPx/e3t7bxwaGtLg4KDX19fnDA8PW8ViUb29vVFALywsaPfu3brvvvv0wx/+UOPj46rX69F0qXK5rEqlonq9Hk3IT9acl+pvXs5B"
        @"2emA7xTwAHDKXoiThecjXN+WCvioZm26vhJrKcS/TLN4fNyK+erv79ell16qK6+8UhdccIH6+vrkeV5Us56bm9PU1JRmZma86elp"
        @"d3p6WrOzs99cWFj4g3/6p3/6gbld56leuz6lgzpe4nnXu971nkKh8L9HRkYG+vv7/eHhYau/v982w/v7+vqUzWZVKpX0s5/9TPfc"
        @"c48eeeQR7d27d9Fc3VKppGq1umggWLw/KlmTbtdkFB8EIS1eqP5oxdcDj98dy2rT1PtirIl3as5bzhzidk2PnfbdUo9bzqChY+kb"
        @"Xs5KakutRtWuOfSw5sv4uAdpybuqdewWadeKsMx9f6SukuU0jx9tM/NSzcWdmnZPpa6Jk10zTi4jG7ZpXVjO7TQ77fv4uuTxKavJ"
        @"8yrZJJ4MbTMIzczXjg82HR4e1kUXXaRrrrlGGzZsUH9/v+r1ulr91Jqbm9Pk5GQ4OTkZzM7OOuPj49X5+fk/+od/+Ie/khSc6rXr"
        @"U/bINE3dV199df8FF1zwN0NDQzcNDAxoYGDAHx0ddQYGBmRq0cViUdVqVbt27dI999yjBx54QFNTU1HTthlwYPqdfd9fFMxmdGeY"
        @"mP4TP3ikpe/9akYqj46OanR0VD09Pert7dWKFSs0PDysQqEQTQcziyiYKWJmdZ/4yj7JdcGPZuERAFhOUCdXNIsPpo0vAWpGWZvr"
        @"qRnbMzMzo6mpKR04cEDT09NaWFjQ/v37tW/fvmhK1VKVlPiMjk4VonZTv0wt2wwUzufzchxHxWJRl1xyiV796ldr48aNKhaLqlQq"
        @"mpmZ0czMjGZnZ3Xw4EF/amrKaYX31/bu3fvvv/CFL+w7lcP6VLzSW1u2bHG2bt3qvf3tb391sVj8++Hh4fP7+/v9VatW2f39/VZ/"
        @"f7/6+/vV29urMAz1zDPP6Lvf/a7uvfde7d+/PxoMZlYLM4PFks3byYUMpMXrcbe7Bd3g4KDOPfdcjYyM6Pzzz9fGjRu1YsUKnX32"
        @"2err61OhUFCnm8UDwJnO930tLCxobm5Ou3fv1t69e/XYY49p586dmpyc1BNPPKHx8fHDKj7x4E7eEazTXG0zcry7u1u9vb3RCPLh"
        @"4WFdccUVetWrXqVzzz1XmUxG8/PzmpqaMn3X4f79+/2ZmRl3fHx83+zs7G/ccsstX2qF9Sl3h65TLaijVrZ3vvOd7+vt7f3LkZGR"
        @"zPDwsDc8POyaFW16e3uVz+c1Nzen++67T3fffbeeeOIJNRoNVavVaDBBsv/ZDwIFsbBOhnPywMlms7r44ot1xRVX6JprrtFLX/pS"
        @"rVu3TsVicck3sdTiCPGaMLVkAKdDzTv+syP2O7e5+U5cqVTSnj179KMf/Uj33Xefvve97+nBBx9UpVJZ9DizSEryzmm248gxgd36"
        @"3tSwC4WCenp6ohr2mjVr9JrXvEavfOUrNTIyolqtZprBNTExof379/vT09PO9PS0pqenb/7EJz6xVTo0w+hU6rc+ZVLB7JhNmza5"
        @"a9eu/eDAwMD/NTg4qBUrVvgrV650BgcH1dvbq/7+fgVBoMcff1x33323fvSjH2l6elqe50WDB8y62r7vR+EcX4xkqXC+7LLL9KpX"
        @"vUrXXHONXv7yl+uss85qe8Amb/m2nD5lAHixhHxyYFm78T3Gs88+qx/84Ae69957dc899+i+++5bFNDJ0O500xDXdZXNZlUsFtXX"
        @"1yfXdVUsFrVx40a97nWv0yWXXKJMJhM12bea7YPx8XHNzMzYk5OT//jTn/70/Tt27CidSk3hp0SimJBet25ddvPmzXeMjIzcODAw"
        @"4K1YscJZuXJl1NTd09Oj+fl53XvvvVEt2jSzzMzMRKO4jxTQZulPY8OGDfqlX/olvfnNb9bll19+2IFkwjy+ni0A4NiCPN43bpq8"
        @"4x588EF9+ctf1rZt2/TQQw8temzyHgpRYLdq12ZJ4lwuF60lbtu2Vq1apde85jW67rrrNDQ0FI0In56e1oEDB8KDBw/6s7Oz7oED"
        @"B+7Zs2fPjV/+8pdnTpWwfsETx+yIn//5n18xMjLymdWrV18zODjorV692h0eHlZrAJlyuZx2796tb3zjG/rWt76lhYUFVavVaABD"
        @"fKCY3yagkx/w2rVrddNNN2lsbEyXXXZZdCMOghkATq54bTk+xicIAj300EO66667dOedd+rxxx9fFNCmwhUPbFPLNrco7u7u1sDA"
        @"QDR498orr9TrXvc6XXzxxWo2m5qYmNDU1JTGx8e1f/9+b3p62h0fH390dnb2bbfeeutP42t4vFCcUyGkr7/++jUrV6784po1a64a"
        @"Hh72Vq9e7a5cuVIDAwMaHh6WJD388MP6zGc+o+985zuqVCrRzTPm5+ejpm4vdg/o+L1w4/devvjii/Unf/In+shHPqK3vOUtWrVq"
        @"lRzHWdQEHl9QnpAGgBNcY0zcSc8s7+o4jkZHR3Xdddfp137t13Tuuedq79692rdvXzSlLn5f9XjlLGgNSjM39TCPfeaZZ7Rv3z5l"
        @"s1mtWLEiukta67pvh2Ho2bY96vv+G84555xvfPnLXz44Njbm7Ny58wUbYPaCBbUJ6V/8xV88b3h4+N9Wr1590ejoqLdu3Tp3dHRU"
        @"w8PDGhwcVL1e1z333KM77rhDP/3pT6OlQKempqJbn5lwNgPH4h+8+eA2b96sD3/4w/rzP/9zveIVr1AulzssnAlmADh1gjt+V8Js"
        @"NqvLLrtM//E//kdde+21mpqa0uOPP75oCuuisE7cTMksdpXNZjU7O6snnnhCQRBo9erV6u/vl+u6sixLqVTK9n3ft217IAiCd5x7"
        @"7rnb77jjjj2bNm1yn3766RdkgNkLEtQmpG+44YbVQ0NDX1i5cuUFIyMj3po1a9zh4WH19/drcHBQpVJJ//qv/6rPf/7z2rdvn2q1"
        @"mg4ePHj4gLHWlylJmYEHYRjqyiuv1Ec+8hF96EMf0vnnnx/Vnk3pinAGgFM3sOOhbW6VedZZZ+ld73qXXvnKV+rZZ5/V7t27FYah"
        @"XNdtu/qj+dtms6l6va5UKqVGo6GnnnpK9XpdK1eu1ODgYHzutu15nu84TlcQBG9Yv37917/yla8ceKFq1i9EUNs7d+4MNm3aNLh2"
        @"7dpvrVy58qKRkRF/3bp17sjIiAYHBzU0NKTp6Wl96Utf0he/+MVoutXBgwcXTbtK1qLjH+aqVav0kY98RH/913+tCy+8cNFtEtsN"
        @"XgAAnPq1bOnQXG3LsnTOOefove99r1760pfqgQce0OTk5KIsiMYltVbpi9euTRfnk08+qVKppBUrVmjlypXxudq2fyhcesIwvGnV"
        @"qlWf/exnPzv1QoT1yQ5qe8uWLZLUs379+s+tWrXqZaa524T0wMCADh48qM997nP6xje+Ea0qMzExoXK5HN3RygR0vBbt+75s29b7"
        @"3/9+3XLLLXrlK18ZfajxtWQBAKev5Oydiy66SL/yK7+iVCql+++/X41GI2pZlbRo1UnT/12v1xWGoTKZjPbu3avJyUmNjo5q1apV"
        @"8UVVbM/zPNu2u8MwfE1/f/+XvvCFL8xJsnfs2HHSwvpkBrU1NjZmf/SjHw1e9apXfXb16tWvHR4e9tauXeuOjo6qv79fQ0ND2r9/"
        @"vz73uc/pm9/8pur1uiYmJjQ5OalKpXJYSMdLWb7va+PGjfrMZz6j3/iN31B3d/eigAYAnLmBncvl9JrXvEZvfvOb9eCDD+qZZ545"
        @"rNk83hTuB4GarfuQZ7NZ7du3TzMzMxodHdXatWujPu9WM7hn2/YKSde85S1v+cT27dvDrVu3nrRa30kL6k2bNrlf+cpX/LGxsT9b"
        @"vXr1e+MhPTAwoP7+fk1OTuquu+7St771rWjQ2PT0dHQTjeSI7vhov9/+7d/Wpz71KV1wwQVRHzQBjRfCovsav0i+lrrhCXAyAtsM"
        @"OluxYoXe9a53ybIs3XPPPQqCIJqem1wxMgzDqOKXz+c1Pj6u2dlZrVq1SqOjo/EMsRuNhuc4ztrzzjvv7Le85S3/PDY2Zu/cufPM"
        @"CWozD+1tb3vbf1q9evX/05qC5axcudIaGBjQ0NCQZmZm9NnPflbbt29XvV7XwYMHo5D2PE9Nz5PfbB66F7Sea+ru7e3Vxz/+cf3+"
        @"7/++stmsfN+PRu8BJyuY4/NAO91M4Ez/MgN/zAXTTJ/hXMTJEJ/pk06ndd111+mKK67QN7/5Tc3Pzy8aZBx9SdGNR5rNpvL5vA4e"
        @"PKjZ2VmtW7dOK1eujDIlCAIT1pedddZZ1m233fZvJ2sk+Ak/g8wI77e+9a2vGh0d/beVK1faa9eutdetW2eZfulqtarPfe5z+upX"
        @"v6parRZNv6rVamo0m/Jatel4f7Tnebr44ot155136qKLLpLneQwSw0kPaHMSx83NzemZZ57R008/rdnZWc3Pz0d3GzqTmHsC9/X1"
        @"qVgsas2aNVq3bp36+voWPY5zEy/kubl37169+93v1vbt26PsMMHuum70lcvl1NvXpxWjo3JdV69+9av1zne+U4ODg5qYmNDExISe"
        @"eeaZcM+ePd74+Lh78ODBX/zUpz71zydj9bITfZsne8OGDeEv/MIvDPf29t4yOjqaGh0dDVavXm319fWpv79fjUZD3/jGN/SNb3xD"
        @"9Xpdk5OTUUg3lwjpt7zlLfqHf/iH6Ebh3LEKJ5NZjMF1XTWbTX3/+9/X1772Nf3gBz/Qj3/8Y01NTR3zPcpP5xrNwMCANm7cqJe/"
        @"/OX6+Z//eV199dXK5/OL9hlwMo5F0+q6atUq/cu//Ive97736eMf//iiLlPP86LbZNWqVc1Kcmxbw8PDuvfee9Xd3a23ve1tGhwc"
        @"lOd5ajQaVr1edzzPU61W+8TY2Ngj27Zte+JE38TjhJ41mzZtcj75yU/6l19++SdXr159Tatf2hkZGdHAwIAymYy+/e1v6zOf+Yzm"
        @"5+c1PT2tycnJKKSbHUL6N3/zN/WpT31KuVyubY0GOJEldelQ8/bMzIz+6q/+Sr/xG7+hP//zP9e3v/1tPfnkk6pUKgrDcNFyhi+G"
        @"Zu8gCFSpVPT000/rO9/5jv7pn/5Jt912myYnJ/WSl7xE3d3dkhRNkwRONNMU7rqubrzxRvm+rx07dkQFxk591qbFaM+ePcpkMjrv"
        @"vPOivLEsy6rX64GkfL1ef9kPf/jDfxweHj6h/dUnLKjHxsacr3zlK/7b3/72fz8yMvIHIyMj3tq1a92hoSENDAyop6dHDz/8sO66"
        @"6y7t379fpVJJ4+PjhwaOmT7pVkib0pHnefqv//W/6q/+6q+iEhEldJzMWrQJpX/8x3/Uu9/9bm3btk2Tk5PRMRq/g9qLbTCZ6Y82"
        @"BRRJmpmZ0be+9S3dfvvtSqfTuuKKK6JZGgz2xMmqXZtxJD/3cz+ndDqtu+++e1FYy9zhy7YVtuZamybxgwcPqq+vT2effXa0oIok"
        @"u1qtemEYrj/77LO92267bceJnF99QlJuy5Yt9kc/+tHwxhtv3NDf3//PK1ascNasWWOvWbPG6u/v18DAgPbt26fbbrtNjz32mGq1"
        @"mg4cOLBonrTveQpia7l6nqc//dM/1Qc/+EGmXeEFCWnHcXTgwAG9853v1J//+Z9rZmYmas1JTv94sbc6mH1hbpQwOzurr3zlK/rW"
        @"t76lzZs3q7+/n7DGSQ1rM41r06ZNGhwc1Je//OXDatamncfMtc5kMmo2mxofH9f69eu1evXqaKCk53lWrVYLPM/7uXXr1t29bdu2"
        @"p09UWJ+QoG41AwQve9nL/mndunUXrVixIli7dq1tFjSp1Wr64he/qO9+97vRCO/4imN+s7noTiqe5+m//Jf/og996EMMTMELFtKP"
        @"PPKIbrjhBn3ve9+LAjq+6A46h7ZpcXjyySd111136RWveIXWrl1LWOOkhrVt2/I8T1dffbVyuZz+9V//9bBlR022mGbwrq4uLSws"
        @"qFar6dxzz40KmZKser0e+r5vN5vNl1x++eX/WKvVwhPRBH7cg9qMgHvb2972aytWrPi9oaEhf/369Y5ZwzuXy2nHjh360pe+pGq1"
        @"qomJCc3Ozi5aFtRPhPRv/MZv6MMf/jAhjZPOzMF8/PHH9ZrXvEbPPPNMdFwS0Ee/L13X1ezsrG6//Xa97nWvi2oohDVOFtu21Ww2"
        @"de2110qSvvnNby6aumVCPX5b5O7ubk1MTCiTyeiCCy5QJpMxv7er1aovafXk5KR/++23f/NE1KqPa1Bv2bLFHhoaUrFYHO7t7f3C"
        @"qlWrMmvXrrVXrFhh9ff3q1gs6vHHH9edd96p/fv3RzfuNnOl4yuOOY4j3/d144036tZbb41qNYQ0TmawSIf6Wa+//no99dRTi6Z3"
        @"UEOxZdm2LMtp/Wsfajq0jlzwqdfr+trXvqaxsTH19PQsqskAJyOsfd/Xddddpz179uiBBx5YMqxt21Y6ndbExIRWrlyptWvXRs/V"
        @"aDSsarUaVqvVa84555w777zzzqktW7Yc1yVGj2sxdufOndbWrVuDfD7/+yMjI32Dg4PBihUrrGKxqJ6eHs3Pz2v79u165pln1Gg0"
        @"ND09rVqtdiikfV9BIqQvvvhi3XLLLSycgBeE6WP9zd/8Tf3kJz8hpA9dvmTZjiw3LTkpyU7JclzJbn05aVlOWpbtHroRQhtmpsaz"
        @"zz6rX/3VX6VvHy9AIdOKcuZv/uZvtHnz5qjF1hyjpuJYr9c1MzMTtQDffffdOnDggAqFgrq7uzU4OGj19vaGIyMjmVwut1VSuHPn"
        @"zuMaVsetRm0GkL3lLW956cDAwN+Ojo5aa9eutUdHR62+vj7lcjndc889+spXvqJSqaSJiQnNz8+r3mjIN0uDtgI5DEMVCgX927/9"
        @"m1auXBmVwoGTxbTg3Hnnndq6datSqdSLPqQt2zkUwI67aPU1y7JkW5Zs+9CXZVkKrVZNW5YUBm1r1q7r6oknntDatWt1+eWXy/M8"
        @"msBxUsNaOtTFesMNN+i2227T/Pz8c3feSjQOBUGgrq4uzczMqKurSxdccIFSqZSZ+WCXy2Xf87xL1q1b9/0777xz1/FsAj9uZ0Wr"
        @"BBF2dXX9j+Hh4fTw8HA4ODho5XI5dXV16dlnn9X27ds1NzenUqkUrdYUtO4lHV+/OwxDfexjH9N55523qJQDnMymMc/z9KEPfSia"
        @"avViD2nZrizblhNbLrRjbcW2ZduWZDuynFTbx5lBZh/84AdVLpejcx84mee57/saHR3VrbfeqnQ6HRU+w9bIb9/31Wg0VCqVNDc3"
        @"p1qtpm9961vatWuX8vm8qVWrv79f/f396urq+r8lWRs2bDhuB/NxSUAzgOyNb3zjVSMjIx8aHR0NzzrrLGdoaEiDg4MKw1Bf+9rX"
        @"9P3vf1+1Wk0HDx6M7oZlmhhMycbzPP3O7/yOPvCBD6jZbCqVSnE04aQyhcO77rpLH/7wh6Mmshd7SB8+JfK50bGthD5Ug44FtmVZ"
        @"h2om1uE16zAM5bqupqamtGrVKl111VUMLMMLVig/++yz5TiO7r777kW3yLQsK+rGMbXqRqOhIAh04YUXqlgsql6vy/d9u1Qq+b7v"
        @"r16/fv0PP/zhDz92vGrVx+WMMCWHYrH4PwYHB+3BwcGwt7dX+XxeuVxOu3bt0g9+8APVajXNzMw8F9KtieVm4RLP87Rhwwb99//+"
        @"31lxDC/oiRsEgT760Y++6MdFWJZ1qCbdpgYdBp6sMFTKSSnjpuUoVBh4h/29bduS5UiW3bFW/bGPfSwqIFGrxslmCuMf+MAHdO21"
        @"1y46Fk2t2vM8VatVzczMqNFo6Mc//rEeeughpVIpFYtFDQ4OqjWYWrlc7v8eGxtLb9u2LdmC/sIE9djYmLN169bgbW9728/19fW9"
        @"rlgsBiMjI06hUFCxWFSlUtG9996rvXv3qlarRU3evu8fWtQktpyg4zj6xCc+oWKx+NxFAjiJzAjPffv26d577100RePFWWpx2t8y"
        @"NgzVVRjU4Nkv1eBFV6hwwcvVd/ZlKvSMtGrR4WE1a8s+vAHPzF199NFHtWvXrmiMCnCyC6SWZSmVSukf//EfF2WQWfzEazWBz8/P"
        @"q1KpaGZmRt/5znc0PT2tYrGo7u5uDQ0NOYVCwR8YGLg0m82+XVKwadOm591y/byD2tSm8/n8/9W60UZUm06n0/rJT36iH//4x/I8"
        @"T7Ozs9FULD9xW0Df9/X+979fL3/5y+mXxgsa1JL04IMPql6vv7hreJYlWXabArOlXGFY6b61qqS7VQotlQNPtXReVu96dRVHZFvO"
        @"4TVzyz6sVm2av33f1wMPPLDoMwBOapm01QR+1lln6Y//+I8X3UTGjKXyfV+1Wk1zc3PyfV+PP/64fvjDH8qyLOVyORWLRQ0PD6tQ"
        @"KIS5XO79kuzt27c/736z5xXU5o4hN9544wX5fP7nCoVCODIyYpvadKlU0ve//31NTEyoWq1qYWFBzdaqY0FrAJlpZhwZGdGf/Mmf"
        @"MMIbpwQTGi/mVh3LsiUlgzpUKt0tyVFl5oDCiQXlFlaor7pe1kRVtelnFYSWstniogLOoeewWs/Z3ne/+10OPLygzJ213v/+92vD"
        @"hg3RTIQwDKOwbjabWlhYUKlU0uzsbJRxPT09KhQK6u3tdYrFYlgsFq/85V/+5VdalhWOjY09r1B7XkFt5op1dXX954GBgdTQ0JDf"
        @"29trZbNZpdNpPfHEE3rooYeiEkirwz36MidwGIb63//7f2tgYICFD3BKeOSRR170+yCUlZgKHcqyHNlOWo1qTVbFUr4+LLeWlmq2"
        @"so0RuZW06qWKLMuV46akRU3gaju32gT67t27o5oN8MIUTg/lUS6XO2yMShAE8lvN4KYJvNls6vHHH9ejjz4qx3GUz+fV19envr6+"
        @"sK+vT5lM5v8jPdfyfNKDesuWLfa2bdv8sbGxVfl8/pe7u7vDvr4+p6urS7lcTtVqVT/84Q81MTGhZrOpUqkUDSAz6yObDvzLLrtM"
        @"73jHO6hN4wVnQmJ+fn5RiLxYL1qJ5JZtH5qFEfh1Nf2yKuWfqTz1E5Unf6JKaZfqwbwCvyE/tGRZqXhOLxo9287s7CxBjVOiVm1u"
        @"3vG6170uyiVTqw6CQM1mU+VyWbVaTQsLC7r//vs1Nzenrq4udXV1aWBgwM7lcmFXV9frb7rppou3bt0abNmy5ZgP7GP+w+3bt9ut"
        @"N/W2vr6+Qn9/v9/X12flcjnl83k9+eSTeuihh+R53qGFTVq16SA2Z9q4+eabmauKUyqc6vU6O+OwndPK2TBUGHrywpIqwT5VgmdU"
        @"8Xar4j0rL1xQEDQUBmGrBn1Y9bljjbpSqUTXAAaU4QVvUQpD/Y//8T8WDXCMatVBoHq9HvVV79q1S48++qhSqZRyuZx6enqs3t5e"
        @"f3Bw0Onq6nrn883bY/7DzZs3B5KsTCbzNrOMWrFYVFdXl4Ig0KOPPqrJycloorjX6pv2Y/eR9n1fr371q/XmN785WqkIeKFPTunQ"
        @"TePxXOHludr1odkmllKy7YxS2W453Tk5xbxS+YIcOyPLSkuhJSmQWrcOtO3O4WueO5PJLLqfN/BC1qqDINCVV16pX/qlXzqsVm3u"
        @"WV2pVKLZTA8++KAqlYq6urqUz+dNrVqZTOYXzz333MzWrVt9HeNUrWMKajOI7A1veMOluVzuVd3d3WFPT4+dyWSUy+U0MTGhhx9+"
        @"WKVSKWoe8Fo16SCxcMQf/dEfMSUDpwxTo+vr6yMwwlYomyVCLUth0JRlSY6Vkxvk5HQPSqPrpZH1cgojcoMuuVaX3JSkoHHoRh2t"
        @"L1lL15SHhoaiewYDp0rB/fd///cXXRuC2Ipl9XpdCwsLqlareuyxx7R3715ls1kzAtzu6uoKisXihVdeeeVmSeHY2NgxZe4x/ZFp"
        @"9i4Wi+/p7++3+/v7/a6uLiuXy8lxHP30pz/V008/rSAIor7poDVx3NzowPd9XXjhhbruuuuinwGniksvvZSdEAYKzWpiln1onW9Z"
        @"8v2ycoWccu6gipODWrVnhVbuH1Xv+KAyVp+6il0Kg6rC0JLVWnY0DNWqXYcda9Tnn3/+olYN4IWuVYdhqJe+9KW69tpro5bgMAyj"
        @"6cWmr9r3fR08eFCPPPKIgiCIh3VQLBbDfD7/3uezLceSjtaOHTu8TZs2ZbPZ7Nu6urrU09Njm0Fk5XJZjz76qEqlkmq1mqrV6qGA"
        @"TsyblqT3v//9SqfT8n2fpi6cEsxxeMUVVywqRb9YaxMKQ/l+bB9YtgKvIa85q1R/KLcopRue0pVQbpel3JAjL5hVo15tzcE2LRWh"
        @"wiB8LviTryPpFa94BQcgTimmyfv3fu/3Fv+81UJs5lVXKhXV63X95Cc/0czMjLLZrPL5vHp6epx8Pm+l0+kbrr/++v5t27YdU/P3"
        @"UQe1qboPDw9f1tXVtS6fz4c9PT2267pKp9Pas2ePdu/eHdWmzZqopgRiJpWvXLlS7373u6NSCnAqMIXISy65JBpv8eItRIYKQ791"
        @"G8rFYd1oVFSae1qz1iPa1/MD7e+5T7PuI5qf261adSExujtUEPiH1vpO1JZNU3cmk9GVV1656DMAXmiu6yoMQ73+9a/XS17ykmgt"
        @"+mStulQqyff9KP9yuZyy2ay6u7ut7u7uoKenp3dkZOTqeIae0KAeHx+3JCmdTl/X09Oj3t5eP5/PK5PJyLZt7d69WxMTE6rX66rV"
        @"atGdsUzftDkJ3/Wud6lYLFKbxilXozYL8Fx77bXtl898UVUpfCn05Xm+Fs+1shWEvhqlOVVmD6gyv0fV0rS8wDts9THP8xQGgcLA"
        @"b1swsixLL3vZy7R+/Xq6wXDK8X1fqVRKv/Zrv7Yow8LWwGhTq240GpqamtKuXbvkeZ4ymYwKhYJa/dRKpVJvkqQNGzac+Br1jh07"
        @"fElWKpV6U6tqb2WzWXV1dalareqJJ56IFjeJB3XYqpmYYH7nO9/J4iY4NeuRrVrff/7P/zlai/pFvT98T2HoRzfQea6ebCu03UNf"
        @"Vkpq9WHHa9K+7ykIQinwFgd9Yn+/733vYyAZTkkmmN/61rcqnU7L87zn1gBvNX/X63VVq1XVajU98cQTmp2dlanAdnd325lMRplM"
        @"5vWbNm3Kbt261dNRNn8fVVC3JmyHN9xww9npdPqyVkDb2WxWqVRK4+Pj2r17t8IwVK1WU7PZjG5qELRCOQxDXXjhhbr44osX7QTg"
        @"VGGmZrzuda/T1VdfTfeMQsn3FAa+fN+LmsGfW2gsjH2Z8A0OPTbwFQbNtn3TZj9v2LBBY2Nj7GecskEdBIHWrVsXjaOIlhVt1arN"
        @"nbXCMNSePXu0Z88epdNppdNpdXd329lsNszn8+tHRkYul46++fuoHmxGe/f09Pxcb29vplgserlczkqn03IcR3v27NHk5GQ0vyxq"
        @"9k4MIhsbG2MQGU75WrVlWdq6dSstP63gDbyGwqCpwGvK85ryTG25NTo8DAMFgX9oZTLPU+B78r3GoebzNkzB/eabb1Ymk+F6gFOW"
        @"Gavynve8Jzp2JUWDpH3fj244NT8/r927d0djL/L5vLq6uvzWOiM3SEff/H1UQT08PBxKUiqV+rl8Pq9CoaBMJqNUKqVarabdu3er"
        @"Wq2q0WhEg8hMiUNSdDeSt771rdSmccrXqn3f1/XXX69f//Vfl+d5SqVSXLC8Q+Eb+k0FgRcFtt8K5cBrHiqgt75Xh24D13XleZ7e"
        @"8Y536Jd+6Ze4/zxO+euBJL3+9a9XoVBY1PxtataNRiNagfOpp55SuVyWue+Fmb7suu4mSdbNN998VH08R5OU1rZt2/yrr746l06n"
        @"X9FaKs20vWt2dlbPPPNM1LFu7pIVxkZ7h2Goiy++WJdeeimDRnDKM01ef/3Xf62rrrpKzWbzlA3rk1kTPbQ6k6eg2VDg1RU06/Kb"
        @"dfnNZhTW7Zq6kyG9ceNG/f3f/z2FdpzyTCivXLnysOZvM/rbNH83Gg3t27dPExMTymQySqfTymazdiqVUjqdfunrXve6IcuywjAM"
        @"l33SLvvs2LJliyVJa9euPSedTq9qrelttV5c09PTOnjwoOr1elSqCMNQQatEbU7En/u5n4sWPAFO9ZOz1YKk2267TRdccIGazeYp"
        @"V/N7QVf2M4PtwsV91EcK6bVr12rbtm3q6uqiawGnBVN73rx586LrQ3z0d71eV6PR0MTEhPbv3y/btk0/tZVOp8NcLlcYHh6+QJJu"
        @"uummZefvsh8YuwnHBYVCwc5ms342m7XMRWvv3r2amZmR53nP3YCjNYgs7qqrruITx2lXqz777LO1fft2XXbZZfI8T47jnBIDn06X"
        @"5Xdt245C+qKLLtK//du/6aKLLopa24DToeBuWZZe/vKXR8F9qKwaRl/1ej1aQ2TPnj1RP3Wrr9ovFApKpVIvkY6un/qozxDXda/O"
        @"5/PK5XJhNpuNBoHs27cvWoXMjPYOwzCalmXmlZk3ycmJ0ymsfd/X6Oiotm/frve9733RWr+2bctxnJNeI4xK86d4SJsCjWkafPe7"
        @"363t27frnHPOifYfcLpcB6RDqxaOjIxEA8yimU2txU+azaY8z9PevXtVq9VM03e0rGg6nX6lJG3cuHHZJ+/R1Kj91ol3mVlxxXEc"
        @"pVIplUol7d+/P7qhtud5iwaSmTd48cUXa926dfRP47RjwqZYLOojH/mIPvOZz+jyyy+PRnyGYSjXdeU4TrSIx4kI7xP1vMdru0zB"
        @"xbS0mQLNpZdeqltuuUW33HKLhoeHufc8TssatbkGxFfRM1288eZv3/c1MTGh+fl5pVIpua6rXC5nu64r13UvkWTfdNNNy15O1F7+"
        @"Nlrhpk2buh3H2ZBOp5XP520zT2xhYUGTk5OLNjLeP20uLNdccw2LGuC0LlGb0vPb3vY23X///frc5z6n6667LloaN1rgp3XiJsPL"
        @"1DCP9NU6oRd9mRN+qceczC+zHaZWYfaN7x9aHEWSXvnKV+qf/umf9MADD+jd7373YYV34HRimruvvfbaw1q2TOXU3Mt+ampKU1NT"
        @"0fmSTqet1nlz9lve8pZV0nNjv45kWaNitmzZYm3dujXs7+8/J5PJjJpag+u6sm1bk5OTmp2djar+0ZSsRLOcafYGTudStSlsmqmG"
        @"b33rW/XQQw/pq1/9qr773e9q9+7devbZZ1Uul6NuoDOd67rK5/Nas2aN1q9fr6uvvlpveMMb9LKXvSx6jNlnwOl8/kvS5Zdfvii4"
        @"w9g0rWbz0BTFSqWigwcPauPGjXIcR7lczspms0FXV1c+l8tdKOnZnTt3Hr+gbg0kCzKZzHnd3d1WPp/3u7q6nFQqJcuyNDk5qWq1"
        @"uiiog1iNwvM8ua6ryy67LKqZAKczEzimn/WSSy7RJZdcEv1sdnZWU1NTmpyc1MzMTLScril9m1poshk7fhvYIy1fGq/Jmtp+/Dk7"
        @"fW/+v9SFKP44UziJP4dpJUin0xoYGNDg4KD6+/vV39+/KIzNxcs8HjjdW9Uk6SUveYkKhYIWFhYWnYdhGEZ91LVaTePj49EaDKlU"
        @"StlsNshms3Y6nb5Y0r8ud0DZUc0zSaVSF6dSKWUymTCVSkXNfRMTE1HftFkPOHmRGRoa0vr169teDIDTPbBNs5dlWXIcRwMDAxoY"
        @"GIjusfxiEr/vPAGNM1F/f7/Wr1+vhx9+uG3XT7PZlHSo+bvRaMhMYzaBnUqlLj6qAsJyHmTmjdm2faEZam5ua1mv1zU+Pi7LsqIq"
        @"fzyoTQnk3HPPVT6fZ84kztiStum3TZ60ps/2TPwy7y/eL2/6z2k5w5km3u21du3aw1q2gtaAMtPlNT09rWq1Gq9RW62xXeskabkr"
        @"lC2rRn3zzTf7W7duleu6o61BLdGI74WFBZVKpUUnrpmWFa89j4yMRKVtlgrEmX4y03IEnJlMS3GyhThojcuKT9Mql8taWFhQb2+v"
        @"JMmsPWLb9pAk27KsQIdGfofPt0ZtWZYVSnItyxpuvYjluq4sy4qC2mxYu2ZvSbrgggv4hAEAZ4RLL700meBR9pkpynNzc1pYWIjG"
        @"c0iyWq1vo9dcc03Xcl9r2W1TN9xwQ9513cFWTdoyfXHValXz8/OLNq7dQJULL7yQTxYAcFozNWjT9G1GfgdtpihWKhWVSqVo7Eps"
        @"amPvmjVrhqXlTdE6YlCbJ8nn8yOO4/Q6jqNsNhst6rCwsLDolpbxtnpJ0UjXVatWLXqTAACcrkF99tlnK5VKRYNIn6tYh9Ggas/z"
        @"tLCwIEmmVm21wjqdSqVGJGk5U7SOGNTmSVzXHU6lUinHcULbtq14UJsm7/iIb8WmoGQyGUZ8AwDOmKAeGhpSV1es9TqxQpkkNRqN"
        @"aI0RU6t2HMdv3fJyVJLGx8eff1CbJ3Fdd6Q1vDxwHEeZTEaWZalUKkUDyHzfV7t76HR1dam/v5+gBgCcEbq6urRy5crFuZZo/g6C"
        @"QPPz89Eg6lb/dNj6fo303Kyq5xXU0QNte0VrxHcY3YfT91Uulxet7a1WbTo+DWvFihWLSx4AAJymNeogCJRKpRZ16cYHUZuglhQt"
        @"dmSW3E2n02bp3RXLzt+jCOqR5HrF5kbZ8RsTxDfWBPXo6Khc1z2sLR8AgNONGUDW09OzuEat5257aTLRLCVsctMsBGRZ1tBxC+rY"
        @"TbKHkzcC8DxP8/PzUQkjTIz4NhtfKBSiNwAAwJnArA+SDGnTwhwEgarVqur1evx2uFZrxb4hSdq5c+cRg/FoatT9ZjlAM5DMTOg2"
        @"o73NSO8gEciDg4MENQDgjLJmzZrDgtr8a3KxVqupVqtJOjTyO5PJmGV1eyXpzjvvDI5HUJsn6WktCWi1glue56nRaCy693S7MF6x"
        @"YgWfKADgjDIwMNDxd6aPul6vq16vx295a7XGeRV1aHWyUEe4L/URg3rr1q2BJFmWVYzfEF46NPR80YhvE9KJsF7qzQAAcDoy3brJ"
        @"WrWpUZucbDQai/qnW/fBKK5bty69nNc5UlCblLfDMOxubYRlOsWbzWZ0k+zovpxtatRmnVMAAM4UmUxmUe6FYRhNTzY/M/fBiN0i"
        @"1mr1Vxcuuuii4xLUkqRNmzalbdvOW5alVCoVbYApKUSDyTr0QWezWT5RAMAZwYRud3f34qCOhbTJRM/zogqtGd/VqthmU6lUrlMF"
        @"96iDuqenJ2VZVnerum6ZKrwpKXR6IfMzU+oAAOBMYdYHWZR/sbnUplvY9FGbr1bYu/l8PidJN9988/Pro5akWq2Wsm0747ruovnS"
        @"8ZtwxEsU8UnfklQsFheVQgAAON1r1LlcLlrsxLKsKKTDRFjX6/Xoe1OrluQ2m81lNTcvGdTmxfr7+7OS3DAM43f/ULPZPHyhk1gb"
        @"vZHL5fhkAQBnlNhUq475GYahms1mNJBMiprA3XQ6vaxwXDKoTXXctu2sJNeUJOJVerMh7fqoTSkjn89TowYAnFFSqVQUvu0COj6g"
        @"zOShbduWycN6vZ6RjnwHrWU1fTebzZRlWba5+4cZXh6vUSe2NApl13UZTAYAOOOk0+lFU5Y7BbbJScuy5LquLMsKbdtWKpU6fqO+"
        @"LctKhWHoxmvJpmZt+qE7vsChu4XwiQIAziidWomTlVdzn4t4S3TrZ8vK4CUfZKrjxWJxuFgsWj09PUEqlbJMOJu5YfESQ3ID0+l0"
        @"NCmcpm8AwJkS0K37Si8K6ORNOSzLUqVSURAEymQySqfTGhgYCFr3s14lSRs2bHj+Td+u63Zns1llMpnQBHO8lLComn/43zI9CwBw"
        @"xmnbR50IbUlqNpsyg7HT6bS6u7vDQqGgdDpdfN416njNvdM63kdyrH8HAMCpbLnZFq/Qxu+uZVmWfzyDGgAAHEdBECyrP5igBgDg"
        @"FEZQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDU"
        @"AAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAg"
        @"qAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAACCoAQAAQQ0AAEENAAAIagAA"
        @"CGoAAEBQAwAAghoAAIIaAAAQ1AAAENQAAICgBgAABDUAAAQ1AAA4qUEdhuGhP7JthWEY/R8AABzOsixZliVJCoJgUZae0KBOpVJR"
        @"UMe/Wg8iwAEAaAW14zgKw1Ce50VZan5+3IMaAACcXAQ1AAAENQAAIKgBACCoAQAAQQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDU"
        @"AAAQ1AAAgKAGAICgBgAABDUAACCoAQAgqAEAAEENAABBDQAACGoAAEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAE"
        @"NQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAA"
        @"CGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAgqAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoA"
        @"AJzyQW1ZlizLUhAEsiyLvQcAwDLzMwzDKEfDMDwxQe04jizLkud50YuZLwAA8Jx4GNu2rTAM5TiObNuW7/snJqgBAMDJRVADAEBQ"
        @"AwAAghoAAIIaAAAQ1AAAgKAGAICgBgAABDUAAAQ1AAAgqAEAAEENAABBDQAACGoAAAhqAABAUAMAAIIaAACCGgAAENQAABDUAACA"
        @"oAYAAAQ1AAAENQAAIKgBACCoAQAAQQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDUAAAQ1AAAgKAGAICgBgAABDUAACCoAQAgqAEA"
        @"AEENAABBDQAACGoAAEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFAD"
        @"AACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAACOLagty5LneQqCQI7jyPd9hWEox3HYiwAAdMhOk5+p"
        @"VEq+7ysIAtm2Ld/3j3+NOgzD6IXN9wAA4Mj5eazZSdM3AACnMIIaAACCGgAAENQAABDUAACAoAYAAAQ1AAAENQAAIKgBACCoAQAA"
        @"QQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDUAAAQ1AAAgKAGAICgBgAABDUAACCoAQAgqAEAAEENAABBDQAACGoAAEBQAwBAUAMA"
        @"AIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDUAAAQ1AAAgKAG"
        @"AAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAgqAEAIKgBAABB"
        @"DQAAQQ0AAJ4Py7JOfFDbti3LshQEgRzHkWVZCsNw0WNCPgsAwItVLBNNXgZBIMuy1Gg0DsvMExrUtm23toloBgCgfW6HCoJAktRs"
        @"Nk98UAMAgGNzUpq+AQDAyUVQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAA"
        @"QFADAACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQA"
        @"AICgBgCAoAYAAAQ1AAAgqAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAACCo"
        @"AQAAQQ0AAEENAAAIagAACGoAAEBQAwAAghoAAIIaAAAQ1AAAENQAAICgBgAABDUAAAQ1AAAgqAEAIKgP8X1fYRjKsiyFYbjoe8Oy"
        @"LFmWxZ4FALz4JPLPsizZtq0wDOU4jmzbPuqMPOaglrToewAA0CZobTv691gqszR9AwBwKgc9uwAAAIIaAAAQ1AAAENQAAICgBgAA"
        @"BDUAAAQ1AAAgqAEAIKgBAABBDQAACGoAAAhqAABAUAMAQFADAACCGgAAENQAABDUAACAoAYAgKAGAAAENQAAIKgBACCoAQAAQQ0A"
        @"AEENAAAIagAAQFADAEBQAwAAghoAAIIaAAAQ1AAAgKAGAICgBgAABDUAAAQ1AAAgqAEAAEENAABBDQAACGoAAAhqAABAUAMAAIIa"
        @"AACCGgAAENQAABDUAACAoAYAAAQ1AAAENQAAIKgBACCoAQAAQQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDUAAAQ1AAAgKAGAICg"
        @"BgAABDUAACCoAQAgqAEAAEENAABBDQAATpegtiwr+j4MQ/YiAAAdhGEoy7KivIxn6HEN6jAMZduHHm7bdvTCQRAsfmGCGwCAKBt9"
        @"35dt2/J9X2EYynXdE1+jBgAAJwdBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAg"
        @"qAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAgqAEAIKgBAABBDQAAQQ0AAAhqAABAUAMA"
        @"QFADAACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAACCoAQAAQQ0AAEENAAAIagAACGoAAEBQAwAAghoAAIIaAAAQ1AAAENQA"
        @"AICgBgAABDUAAAQ1AAAgqAEAIKgBAABBDQAACGoAAAhqAABAUAMAQFADAACCGgAAENQAABDUAACAoAYAgKAGAAAENQAAOPagtixL"
        @"lmXJ87xFP0sKw5A9CwB48Wnln8nBIAhkWZbCMJRt2/J9X57nybaXH7/2sW0HQQwAwLHk59FmKE3fAACcwghqAAAIagAAQFADAEBQ"
        @"AwAAghoAABDUAAAQ1AAAgKAGAICgBgAABDUAACCoAQAgqAEAAEENAABBDQAACGoAAEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCA"
        @"oAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEA"
        @"AEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAgqAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFAD"
        @"AACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAADilg9qyLAVBoCAI5Lruov/Hha3HAgDwYmVy0LIshWEox3EkSY7jyLbtw7Lz"
        @"uNWowzBUGIbRBoRhyKcBAMBRBPcJq1EDAICTj6AGAICgBgAABDUAAAQ1AAAgqAEAAEENAABBDQAACGoAAAhqAABAUAMAAIIaAACC"
        @"GgAAENQAABDUAACAoAYAAAQ1AAAENQAAIKgBACCoAQAAQQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDUAAAQ1AAAgKAGAICgBgAA"
        @"BDUAACCoAQAgqAEAAEENAABBDQAACGoAAEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0A"
        @"AAhqAAAIagAAQFADAACCGgAAghoAABDUAAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAgFM+"
        @"qC3LkmVZCsMw+j8AAFg6O8MwlG0fW9142X9lXsS2bQVBcOiPbVthGC4KbKv1WAAA8FxWOo4T5enRVHRp+gYA4FQOenYBAAAENQAA"
        @"IKgBACCoAQAAQQ0AAAhqAAAIagAAQFADAEBQAwAAghoAABDUAAAQ1AAAgKAGAICgBgAABDUAACCoAQAgqAEAAEENAABBDQAACGoA"
        @"AEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDU"
        @"AAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAg"
        @"qAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoAABDUAACcmcIwPLFBbdu2fN9XEAQKw1C+7ysMQzmOc9hjLcviEwEA"
        @"vKhYltU2/8IwVBAE8jxPjuPI87yjCm1q1AAAnMIIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAgqAEA"
        @"IKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAACCoAQAAQQ0AAEENAAAIagAACGoA"
        @"AEBQAwAAghoAAIIaAAAQ1AAAENQAAICgBgAABDUAAAQ1AAAgqAEAIKgBAABBDQAACGoAAAhqAABAUAMAQFADAACCGgAAENQAABDU"
        @"AACAoAYAgKAGAAAENQAAIKgBACCoAQAAQQ0AAEENAAAIagAAQFADAEBQAwAAghoAAIIaAAAQ1AAAgKAGAICgBgAABDUAAAQ1AAAg"
        @"qAEAOMNZlnVigjoIAlmWJcdxFn3Ztq0wDONbwKcAAHjRWZSFMY7jKAiC6PepVKrjY6lRAwBwmiGoAQAgqAEAAEENAABBDQAACGoA"
        @"AEBQAwBAUAMAAIIaAACCGgAAENQAAICgBgCAoAYAAAQ1AAAENQAAIKgBAABBDQAAQQ0AAAhqAAAIagAAQFADAACCGgAAghoAABDU"
        @"AAAQ1AAAgKAGAAAENQAABDUAACCoAQAgqAEAAEENAAAIagAACGoAAEBQAwBAUAMAAIIaAAAQ1AAAENQAAICgBgCAoAYAAAQ1AAAg"
        @"qAEAIKgBAABBDQAAQQ0AAAhqAABAUAMAQFADAACCGgAAghoAABDUAACAoAYAgKAGAAAENQAABDUAACCoAQAAQQ0AAEENAAAIagAA"
        @"CGoAAEBQAwAAghoAAIIaAAAQ1AAAENTPCcMw+gIAAEefoyciqG3LsmTbtlzXleu6chxHtm3Lsqwj/vFyHgMAwOlkufkX/7JtW47j"
        @"yLIshWG4rAx2l/rlhg0bQkmq1+sHy+VyeODAAdvzvLBSqVhhGGpyclILCwtRYJuvuGazqYWFBfX09CgMQ0IbAHBGqNVq8jyvbTDb"
        @"ti3btlWpVDQzM6Nyuay5uTnt379f+/bts8rlsrLZ7Lgkbdy4MTzmoI5ZaDabYaVSsWdnZ8NCoaCFhQX5vq96vR5tkCQlY9jzPNXr"
        @"dT5RAMAZwVQ6G42GgiBoW8M2FdhmsynP86K8LJVKmp2dter1unK53Iwkbdu2bcnXW1a127Is37Is3zR9m2BOpVKm+t6xphwEgXzf"
        @"55MFAJxxgd0hMxcFdiaTked5CoLA1LatMAzVbDYby3mdZQV1rVZrhmEYhGEo3/ejrzAMF9emzca1wluSfN9XrVbjEwUAnFEajcZh"
        @"Td/JwLYsS6lUKspJ86tWJXZZtdglg/rmm28OJSmbzdbCMPTipQfz4iac4yUIK/aYIAhUqVSWLH0AAHC6aTabi5q+TUXV1KRNi7MJ"
        @"6SAIFARB2ArpsF6v16TnxoMdU1Cb8K3VatUwDJvmRU2NOhnUlmVFGxlXrVb5RAEAZ1yNOlkpthL5GYbhom5iIwgCv7rMcFxW03ez"
        @"2WyGYVg3IW3mUZth5p2maZlSxPz8PJ8oAOCMYAK3UqlEY7TiY7WsWK3acRy5rivf96NBZa0c9bLZ7LL6hZcV1D/4wQ883/fLrQ0M"
        @"zQum02m5rruoam/FNjJWI1/05gAAON0tVSGON313dXVFeRir7DYbjUZZkrZu3XrsTd/G008/3QjDsGKC1tSok0Hdbh51PKgBADhT"
        @"atSmtTg+UCy5wInjOHIcR57nRTXqVk42Go3GsuYuHymoTcoHlmWVJCkIgtCMckulUnIc57ANTVpYWOCTBQCcUcwaIe0GVdu2rTAM"
        @"5bqu0um0WtOxFARB2KrsLriue3ymZ23ZssU8Zi4IgmguWKPRkGVZcl13cVC3GVA2MTHBJwoAOKO0q4TGVyYLw1CZTEbpdHrR+K5W"
        @"rXx2/fr1x20etS1Jvu/PtTYi9DxPzWZTqVRK6XQ6qt7btq12y54cOHCATxQAcEaZmZlJpnT0reM4CsNQjuMok8lE05VNjToIgrmt"
        @"W7cGYRhaeq71+piDWpIUBMGkGfUtHVoaNJVKKZPJdF74pGV6eppPFABwRnn22WcX57QJ1tiMKNP0baZyNZtNk6PzknTTTTcdMYeP"
        @"+IDt27ebavpkqzQQNXtLUi6XWzzq27KijV2qwx0AgNPZYa3FibtkmYzMZDLRctq+74etLD0oSRs2bDjinaqWnZyWZR3wfT96MXPX"
        @"rEKhEFXzk3fRMkG9b98++b4ftdkDAHC6Sq4RYnLNTE823cFhGCqXy8m27ahGbb4kLbtPeNlB7fv+gdZob8u8kGVZyuVyi/qoTaki"
        @"vvEHDhxQuVzm0wUAnNZMC7Lv+9q/f/+irFOsNm2mLnd1dUXTs0xlt9WNfPyCenh4OLondatt3fF9X41GQ2EYqru7Oxr5bW6GbSf6"
        @"qBcWFqJOd2rUAIDTXalU0p49e6JcM9kXvxe1bdvK5/NRsLdapK1WjXq/9Fz38vMK6thi4Qc9z2u0SgKhuQ+nWXHFTNVK3kHLsizV"
        @"6/Wo052gBgCczjVq6dAg6XhLcbLZ2+jp6ZGk+H2pndYiYPvjleHnFdRmabNqtToeBEE0l9rzPNVqNWWzWWWz2Wj1lagjvRXYZoOf"
        @"fvppghoAcEYE9c9+9jPV6/Vo7FWYmJplatTFYjGqsDabTbMEd03S3kRl+NiD2pibm6v6vj8pHVqdzNyHM5fLKZ/PRzXqTjfo+NnP"
        @"fsYnDAA4I4LatBKbsVl2on/acRxls1l1d3fHa9Pm39mZmZnpeGV4Ke7ytiu0LMvyzjnnnPEwDC/yfT/0PE+NRkO5XE7ZbFau6y4K"
        @"6mRYP/roo3zCAIAzwiOPPLL4B7EZT+a2lvl8XtlsNlrRs9lshkEQWEEQjEta9v2fl1Wj3rx5syNJvu/va62oEjYaDVUqFeVyORUK"
        @"hWjjTFDH7xwiSQcPHoyaBAAAOB2ZSuiuXbsW1bDj86dTqZRc11Uul1NPT0+00Emj0QjN1Kxt27b5rSW6j1/TtyQFQfATM3LN9FHb"
        @"tq3e3l75vq90On0oiGM16iAIJB1q+q5Wq4fdPBsAgNOBWRI0CIKOI74dx1EqlVIYhioWi8pms6rVamo0GlFQe5739NFksH2UG7mz"
        @"1b5u+b6varUq3/fV19e36AbZdqwJwDh48KD27t27qAQCAMDpZnZ2Vk8++eRhNWqTg+l0WkEQqL+/X47jmJBWvV43C548JC1vatay"
        @"g3rz5s2BJHme91itVvODIHB83w/Niw4ODkZ91Ml+alMCaTab+tGPfrSolg0AwOnCZNejjz6q+fn5KOPiK3KagWSO42hoaCha7KS1"
        @"DondWoL7MWl5U7OWHdRmVNpTTz31pOd5+1uhHZrqfE9Pj7q7uyVJ6XT6sAFl5t/vf//7fNIAgNOSqT3/6Ec/iiqhJuNMjdp0AWcy"
        @"GY2MjETdxLVaLQyCwK7X62XLsnZK0p133rmsWqu9/O0Lre9973tV3/cfiw8oK5fLKhaL6u3tlWVZymazhwW1eXPf+c53JDGgDABw"
        @"+jGZtmPHjsU/j61ElslkJEmFQkG9vb2q1+uqVCpmxLeCIHhyYWHhYPz5jldQRyO/JX2/tQxa2Gw2tbCwoHQ6reHh4egm2ab52wS2"
        @"aS54+OGHtXfvXgaUAQBOu9q04ziqVCr6wQ9+IEnRPS/sWLN3NptVGIYaGBhQT0+PqU2r2WwGrXW+f7Rt2zZ/06ZNrpYx4vuogtq0"
        @"pQdBcF+rrd0yVfpms6nBwcGoXT6dTi8aUGbeYLlcXvQGAQA4HZgK549+9CPt2bMnWpEsvra367rRNOXh4WFJUqVSiQaTtbLzu0f7"
        @"2ssOarPMWbPZ3FWtVgPf9x3P88JKpaJ6va7BwUHl8/mobd42t72M3adaku69914+cQDAaVejDsNQ3/3uoZy1Y9lmvkz/tOu6i4K6"
        @"Xq+r0Wg41WpVlUrlkXjl97gGtRlQtrCw8LMgCHaHYRgNKFtYWNDAwIAGBgaUSqWitb8ty5KTWPjEDEennxoAcLowXblmrFX856Y2"
        @"ncvllEql1NvbqxUrVqhWq8X7p61GozFXqVR+Kknbtm1b9vSno5lHHY6NjTlf+9rX6r7v39cqXQSe52l+fl65XE4jIyPRjbKT634H"
        @"QSDLsvTggw/qscceW9R3DQDAqVybtm1b4+Pj+ta3viXpUPdtfCyW6Z+2bVtDQ0MaGhpSuVxWs9lUs9kMWoOwH/zSl740qUM32zr+"
        @"NWpJGh8ft1ob+C+teWFWs9nU/Py8fN/X2rVr5bquMplMtMHmy/RTNxoNff7zn4/CGwCAU5kZU/X1r39dMzMzchxn0fxps2xoPp9X"
        @"EARat26dMpmMqtWq6vW66vV66HmewjD8V0natGnTUTUpH1VQm4VParXa9kqlUguCwDHN37VaTaOjo+ru7pZt29GNOsybiAfz7bff"
        @"Lt/3af4GAJzyTIbdeuuti34eX40sl8tF/65evVr1ej2qUTcaDadcLoeNRuNfpaPrnz7qoN66dWsgyfr85z//VBAE90tSo9EIms2m"
        @"Zmdn1dfXp1WrVikIAuXz+cOmaZkSyEMPPaSf/OQnNH8DAE5pptl779690fxp05Vr7judSqXU1dWlIAg0PDyslStXqlqtqtFoqFar"
        @"BUEQWM1m84ldu3b9UDq6/umjDup4lT0Igi+a+dT1el2zs7MKw1Dr169XJpOJbn8Zv4F2fEHzz3zmM4tq2QAAnGpMs/eXvvQlVatV"
        @"ua4bhXd8NTKTd+vWrVMul9PCwoIJ6yAIgtCyrC8/8MADzaOZP33MQR2bT313pVKR53lOs9lUqVRSuVzW6tWrVSwWlU6no6aAdouf"
        @"3HLLLapWq1FbPwAApxrbthUEgf7hH/4hqmGbn5u1Q0zFtFAo6KyzzpLv+yqXy6ZGbVerVatWq30lnqEnNKhbVXYrl8vt9DzvcUmW"
        @"53lBo9HQzMyMBgYGtHr1agVBoEKhEK39baZrBUEgx3H05JNP6rOf/awsy2LxEwDAKVmbtm1b27dv1/e//33Ztn3YaO90Oh3d62Jo"
        @"aEhr1qxRpVJZtL53tVqdmp6efiCWoSc2qCWFmzZtcj75yU/WPM/7TOve1EG9Xtf8/Lxs29a5554bDVU3ter4oDLjL//yL+V53mE/"
        @"BwDghWamF//FX/zFov+bPDOznPL5fJR93d3dWlhYMIuc+J7nhZ7nffnrX//69NjYmKOjbPY+1qCORn/btv3pcrnstZq/w4WFBc3P"
        @"z2vt2rUaHR2Vbdvq7u4+rFZtSiQ//OEPde+990alFAAATgVmwNjOnTv19a9/PWoRjg8ic103mulULBZ1/vnnq16vR/3Tptlb0j88"
        @"n205pqDeunVrsGXLFvv2229/1PO8b4VhqGazGVSrVc3Pz6u7u1vr169XOp1WoVBYdKOO+G3BJOl//s//uej/AAC80Mwspb/8y7+M"
        @"phObQWR27L4Wpot3/fr1Gh4eVrlcNs3ege/7drVaffSxxx77jiTrWJq9jzmoJWn79u12K2C3tW7QETYaDU1OTqpareqiiy5SV1eX"
        @"MpmMuru7o4XKTbu+qVV/7Wtf0/bt26lVAwBOCSafdu7cqVtuuSXKJ8uyDoV0rDZtlg29+OKLZdu2ZmZmVKlUVK1Wg2azqSAI7miN"
        @"9j6mZu/nFdQ7duzwJaler3++XC7P+r7vNBqNsFwua35+XqtWrdJZZ52lMAzV09OjTCYTjZCzE7Xq//bf/hu1agDAKcOyLG3ZskWN"
        @"RiOaXmzbtpzYfad7enokSatXr9bZZ5+t1k03VKlUwnq97pRKpYaku6TnuoxPalCrtfb35z73uf1BEPxTa8Fxv1qtamJiQpK0cePG"
        @"trVqJ1ardhxH99xzj770pS9RqwYAvOC1acdxdP/99+uf//mfF9WmkwucmDtGXnrpperp6dHU1JQJar+ViZ+/9dZbd46NjTmtBcNO"
        @"elBHt75Mp9MfrlQqNc/znFqtFpZKJU1OTka1asdx1NvbGy0ramrW0nNz0n7nd35HCwsLi+60BQDACxHW/+k//Sd5nhdlkum6NX3T"
        @"PT09sm1bq1ev1nnnnadSqWRCWrVazS6Xy76kvzwe2/O8FtvesWNHuGXLFvvDH/7w1EUXXXR1JpO5QFJgWZadzWY1MjKibDarn/3s"
        @"Z5JkFieX7/sKWyFt5lVPT0/LdV1dd911Uf8AAAAni+d5cl1Xf/d3f6ePfexjcl03qk27rhtNx+rp6dHQ0JAymYyuvfZanX/++Zqc"
        @"nNTExIRmZmb8Wq1mz8/P33frrbfeLMnauXPn81qC83mn4c6dOy0dumXXhyqVSthsNq1araaZmRlNT09r/fr1Ov/88yVJfX19i2rV"
        @"8Zt12Latv/iLv9Bjjz0W7RwAAE6GIAjkuq7Gx8f1p3/6p9GKZJKiVmCzPkhfX58kad26dbrkkktUKpU0MzOjcrmsarWqarVqBUHw"
        @"55I0Njb2vHP2eT/Btm3b/C1btlh33nnnd+r1+leCILCbzaZvmr8dx9FLXvISFYtF5XI59fT0KJ1Oy2k1Idix24VVq1W9973vVa1W"
        @"kySawAEAJ5xp3Q2CQP/hP/wHjY+PR/OmTXO36ZsuFArR2KvLLrtM+Xw+HtK+53lOtVq977bbbvucDk3Jet61zuPavmzb9h9Wq9Vm"
        @"o9GwKpVKODs7q4mJCa1bt04bNmyQbdvq7+9XV1eXUqlUVEoxA8tc19X3v/99ffCDH5TjOPI8jyMIAHBCmfz527/9W33xi19c1ORt"
        @"csrcb7q/v1+WZen888/XBRdcoNnZWS0sLJj7XVjValWe5/2xpOB41Kal59lHbZi+6o9+9KMHL7zwwssymcyGMAwDx3Fs13XV39+v"
        @"wcFBPf3006pUKrIsS7Va7VDzdhgqCEOFQaAwDOW6rr797W/rqquu0gUXXEB/NQDghIf0j3/8Y73rXe+S7/uLmrxTqZRc11Uul9Pg"
        @"4KAKhYIKhYLe8IY3aGBgQAcPHtTs7Kymp6f9arXqzM/Pf/e22277Y0n28+2bPiE1aklWOp3+w1KpVGs0Gla5XA4nJyc1Pj6uoaEh"
        @"vfSlL41Gy5k7bDmOI7fVrGCaHzzP03vf+17t27cvui0mAADHk1kSdH5+XjfddJMWFhYkPXcParOiplmBrLe3V7Zt67LLLtPatWs1"
        @"NTWlubk5zc/Pq1qtWuVyWUEQ/L4kjY2NHbeFQY5bUG/dujUYGxuzb7311p82m83/XxiGdr1eD6rVqqamplQqlfTSl75U5513nlKp"
        @"lAYGBpTP56MmcNd1F91d6+DBg3r729+uZrOpMAzprwYAHDemYmjbtn71V39Vu3btkuM4bZu8c7mcBgYGlEqltGbNGl111VVqNBqa"
        @"n59XpVJRuVz2m82mXalUbrntttvuGRsbc45H3/QJqVG31jG1Pc/7s1KpNNFoNOxyuRzMzMxofHxcuVxOr3rVq6I51QMDA8rlctGw"
        @"92R/9T333KNf//Vfj3YeYQ0AOB7MVKw/+IM/0Gc/+9lFs41M5dGM8u7v71c+n1cul9PmzZvV39+vqakpLSwsaGFhIaxUKtbc3FzF"
        @"tu0/kmSZNUaOF+d4v/mxsTH7s5/9bPXCCy/cY9v2L0kKbNu2HcdRJpPRqlWr1Gw2tWfPHrmuK8/z1Gg0ouZtU3s2Q+V/+MMfyvd9"
        @"vfa1r5XnedFCKQAAHItms6lUKqW/+Zu/0R/90R8dHtKplFKplDKZjHp7ezU8PCzXdXXVVVfp6quv1tzcnKampjQzM6O5ubmgUqk4"
        @"5XL5jz/96U9/bWxszPnoRz96XPtrj3vq7dy5MxwbG3M+85nPPHTBBRe8LJPJXBQEge84jm3btgqFglatWiVTy85kMqrX6/I871CN"
        @"2bKigWVmcNn27duVy+V07bXXcv9qAMDzqkmnUin97d/+rX7rt34rGgdl+qXN4DHTL71ixQq5rqtzzz1XN9xwgyzL0sTEhObm5jQ9"
        @"Pe1XKhVnenr6u5/+9Kf/Q6vJ+7gPqjoh1dOxsTFr8+bN1uzs7Pfr9fq/c103Kym0LMsKgkCjo6MaGhrSvn37VC6XlclkolHgYRAc"
        @"CutWUIdhKMdx9K//+q8aHBzU1VdfHS3rxk08AABHE9Ku6+qOO+7Qe9/73mgQc3zwmJtKKZNOq7u7WytWrFA2m9XQ0JDe/OY3a3R0"
        @"VPv379f09LSmp6fD+fn5cHZ21vM875cefvjhfRs3bjxuI71PeFDv2LEjHB4etu+4447pCy+8cL/jOL8oyZdkm9LK6Oiocrmcnn32"
        @"2ahPOpqy1RIfROY4jr785S8rnU5r06ZN0Wg9whoAsJQwDKOc+bu/+zu9973vje4vbRbccl1XqVaTdz6f19DQkHp7e5XL5fTa175W"
        @"Gzdu1PT0tCYnJzUzM6PZ2Vm/Uqm4rSbvbcd7ANkJD2rpUBP4pk2b3K9+9as/Ovfcc9dlMpnLgyDwwjC0Tdv/6tWrZVmWnn322Wgg"
        @"WbPZjMI6Xqs2YX333XcrDENdd9110WMIawBAp5A2LbMf+chH9Fu/9VuLatLxdbzTqZRy+bwGBwc1MDAgy7L06le/Wq985StVLpej"
        @"9bxnZ2f9arXqzs7OfvXWW29936ZNm9yvfOUrJ2we8QkdmfX0009ry5Yt1uTk5LcajcYvpFKpoSAIAsuyLNu21d3drXXr1qnRaGjf"
        @"vn3KZDLRPOr43OlkWG/fvl179uzRG97whmgQAP3WAIA4kw2WZemP//iP9Yd/+IdtQ9rUpHO5nPr7+zU8PCzHcXTFFVfo+uuvlyQd"
        @"PHhQ09PTmpmZCRYWFuy5ublxz/Pe+vDDD8+/973v1Y4dO07YtKQTPYQ6HB4etrdt21a58MILv+n7/ntt23Zbc6Ut27ZVLBa1atUq"
        @"VSoV7d+/X/l8XkEQqNFoPDcdy7KkxACzBx54QPfcc4+uv/56FYtFNZvN6AMBALy4mf7o2dlZvec974nuhmUGjsVr0qlUKpqGtWLF"
        @"CknSS17yEr3+9a9XLpfT+Pi4afYO5+bmwrm5OWt+fv7Nd95554MnYpT3yQ7q+Cjwg2efffb+VCr11kMFHd8yNeu+vj6Njo5GTQu5"
        @"XE6+7y+uWccGmJmpW08++aTuuOMOXXLJJTrvvPOi2jdhDQAvTiaIHcfR/fffrze/+c3asWNHNB1Y0qGBY61atKlJ9/X1acWKFbJt"
        @"W+eff75e//rXa2BgQOPj45qcnNTk5GTUL10qlf7wzjvvvLXV5H3Cb/V4UiYlm/7qr3/96z8899xzbdd1XxOGoReGoZNKpWTbtoaG"
        @"hjQyMqLZ2VlNTU2pu7tbvu9HK5MdymorCmOzgtnc3Jxuv/12OY6ja665JrqZBwPNAODFV4s2453+5m/+Ru95z3u0d+/ew0PadZVq"
        @"1aTjIS1JZ511lt785jdr1apV5v7SZs50s1KppKanp//utttu+4NNmza5O3bsOCn3Yz5pq4c8/fTTZnDZv5133nkXua57ied5XhiG"
        @"tmmyHh0d1ejoaDSZPJ/PRzt/UTN463uz/FsQBPrGN76h73znO7rmmms0NDQUrXBG3zUAnPm1aOnQGKa9e/fqV37lV/S//tf/UqPR"
        @"kG3bh5YFVewmG4k+6dHRUVmWpXPPPVc33nij1q9fr4mJCU1PT2tiYkKTk5NeK6S/2Ww23z42NmZ98pOfDCSdlOUyT+oyX08//XS4"
        @"ZcsWe2Ji4vONRuOVjuOc4/u+F4ahbdZWHR0d1cqVK1UqlTQxMaF8Pi/LshY1g8dr1vG+hp/97Ge65ZZbJEmXX3650un0ov4IAMCZ"
        @"FdCmdVWSPvrRj+o973mP7r///uhn5vrvtGrQbiqldGwK1sjIiCTpvPPO01vf+latXbtWk5OTmpqaikK6VCq509PTP3Yc5w2f/vSn"
        @"azt27LBOVkif9KCWpM2bN1sf/ehHvTVr1vyzpOtd113daDS8MAxt0ywxPDys1atXy/O8aPWydDp9qGYdBApbj7MS/daO46hareob"
        @"3/iGPv/5z+ucc87ReeedF93sg8AGgDMroG3b1r333qt3vvOd+tjHPqZSqRTdH8Jkihkw5rquspmMuru7NTIyov7+fjmOo0svvVQ3"
        @"3nijVq1aFQV0q2/aX1hYcGdmZp4slUrX33777eNbtmyxd+zYcVJv6XjSg9rcu/rjH/947fzzz/9n3/evdxxnZbPZ9CTZJkhHR0e1"
        @"Zs0a+b6viYkJOY6jbDYrPwgW3aDDsm1Zeq7f2tSuDxw4oE996lO67777tH79eq1bty4KdtNkDgA4fcTD17ZtPfTQQ/rt3/5tfeAD"
        @"H9AzzzwT1aJNFjitvuj4yO5CoaCRkREVi0WlUildccUVeuMb36gVK1ZE86Rbg8f8+fl5Z2Zm5sl6vf76z3zmM7tPxgjvUyKoTViP"
        @"jY05d911V2nt2rX/HIbh9Y7jrKjVap5lWXYYhvI8T/39/VqzZk00PN7zPHV3d0cfhBEfOGZKWnYrwB/ftUuf+MQn9JOf/ERr1qzR"
        @"mjVropA2gwuoZQPAqVt7NreeNC2pP/7xj/Xf/tt/02//9m/r4YcfjpYANbkQr0U7jqN0Oq1cLqfe3l6tXLlS2WxW3d3d2rx5s177"
        @"2teqt7dX+/fv19TUlMbHxzUxMeG1atLP1Gq1n7/jjjseP5Erj52SQS09N23r85///MKaNWvukvRqx3HWxpvBwzBUb2+v1qxZo0Kh"
        @"oNnZWVUqFXV1dUULnYSxwDYBHK1oJkUlrEcffVQf//jHtWPHDhWLRV1wwQXR6ECzvByhDQAvPNPyGa89W5alr3/96/rd3/1dfeAD"
        @"H9ADDzwg3/fbLgXqtpq5XddVJpNRV1eXhoaGooVMhoaGdP311+vaa69VNpvVgQMHoiZvE9Kzs7OPNRqN199+++27XsiQfkGDOh7W"
        @"X/jCF0pr1qzZJukK27bPq1ar0QAz3/eVyWR01llnaWRkRM1mU1NTU0qlUurq6lLYpnYdb9aOjwaUpKeeekp33nmnvvCFL6hUKmlg"
        @"YECDg4PRgRDEmtaZ4gUAJy+Y43exMtfkp556Sp/61Kf0u7/7u/rQhz6kXbt2RfOkzTXeDEaOB7QZ1d3T06MVK1aou7tbtm1rw4YN"
        @"evOb36zLL79cjUYjWnFsfHxcBw8e9Mrlsjs5OXn/7Ozs6++6666nX+iQlqRTIoW2bNlib926NbjhhhsyhULh77q7u9+Tz+f9/v5+"
        @"a+XKlXZ/f3+09urs7Kzuv/9+/eAHP9Dk5KR839fCwoKmp6dVLpfVaDSiEeK+78v3/ejDN4EdL62l02ldffXVesc73qEbbrhBZ511"
        @"1qJti4e2KQAQ3gBw7KFsAjYake0srjPu379f//Iv/6LbbrtN3/72t1WtVhdVxOItoLZty3GcaGCZaerO5/Pq7+9XsViUbdvq6enR"
        @"lVdeqVe96lUaHh7W9PS0pqamNDs7q/Hx8XBqasovl8vuzMzMVw4cOPCuu+++e+5UCOlTJqhbbEmBJI2Njf1pLpfbms/n1dvb64+O"
        @"jjrDw8MaGBiI5kj/9Kc/1T333KPHH39cnuep0WiYO5qoVqtFN/fwW6W0oBXa5iAxJTbTTy1JXV1desUrXqHNmzfrqquu0lVXXaWe"
        @"np7DNnTRYLZWrduENyEOgDAOo3/j92poF8qSVCqV9MADD+i+++7Tt771Ld1zzz2amZmJfm+W/oxP0TWhbDuOnNb35oZPPT096uvr"
        @"UzablWVZOuuss7R582Zdcsklsm1bBw8e1NzcnGZmZnTw4MFgamrKrlarmp2d/fCnP/3p35UUmgrkqbA/T7VUscbGxuxt27b5b3zj"
        @"G8cKhcL/29PT09/V1eUNDw+7Q0ND6u/vV39/v3p6ejQ9Pa0f//jHuv/++zUxMaFms6larabZ2VktLCwsCmzzIfut0I76NCTZrb7q"
        @"eGhL0sjIiK644gq9+tWv1mWXXaZLL71Ug4ODbQ80I4itSX7YmztCmBPyAE61sF0qhNvWuFqVoKWukdPT03rkkUf04IMPaseOHbrv"
        @"vvu0Z8+eRY+LN23HuyKjgG69juM4h6ZdtUZ0m1tT2rat/v5+XXHFFbryyiu1YsUKzczMaGZmJmqFnZqa8mZmZty5ublqtVr9vdtu"
        @"u+1vJFlbtmyxTpWQPhWDWq0atdMK64vz+fwdPT09G7LZbDA4OKjBwUF7cHBQ/f39GhgYkHToLl3333+/du7cqbm5OYVhqHK5rLm5"
        @"OZVKJdXrdXmeFzWFhyawY30i8VKa6auO931LUnd3dzTVa926dbr00ku1Zs0anXPOORocHFSxWJTrupzhAF7UTJfk+Pi4nnzySe3Z"
        @"s0cPPfSQnnrqKT3zzDPavXu35ufnD6uoxLsmF12XLUu2adq27ej7VCqldDqt7u5u9fT0RLOCcrmcNmzYoFe84hXRWhpTU1Oanp7W"
        @"/Py8ZmZmwqmpqaBUKjnT09PPNhqNX77jjju+3cqek7bi2Gkd1JLUWkfVe+1rX9tTKBQ+2NXV9VuFQkGFQsEbGhpyBwYG1NfXp/7+"
        @"fhUKBdXrdf3sZz/Tfffdp6eeekrz8/MKw1DValXz8/MqlUpta9jJr3gp8UjBbZgbja9YsUKrV69WoVDQ6Oio1q5dq4GBAXV1dSmb"
        @"zaqrqyv63izikk6no3B3XXdR01DybmDUuAGciBpzfB0Kc300LYy+76vRaKher6vZbKpSqahSqUSVoFKppMnJSe3duzdqUt6/f7/2"
        @"7t2rUqmkZrPZPnw6BLO59smyDoWybcsyAZ2oQXd1damnp0e5XE6SlM/ntW7dOr385S/Xxo0blcvlND8/r+npaS0sLGhubi6aH10q"
        @"lTQ/P3/r/Pz8733xi188aDLnVPysTukrf7yP4E1vetPb8/n8XxSLxdW5XC7o7e3V8PCw3d/fr76+PvX19SmXy2lubk67du3Sww8/"
        @"rCeffFLlcjk60Eql0qImcc/zopp1aMI6DKPvk03Y8f7o5Lzto2WabUw4Rwdn7N9kMBPUAE5EUMf/H1/t0fw/PjD3WK918edud201"
        @"4Wy3vjcBbbcC3fRBmybu7u5updNpOY6jTCajtWvX6mUve5k2btyogYEBlUqlRQE9OzsbTE9Ph+Vy2ZmdnZ2u1Wp/cscdd/yN9Fwr"
        @"7qn6WZ0OV/6o3/oNb3jDaCqV+p9dXV2/WigU1NXV5fX19TkDAwNWoVDQwMCA+vv7lc/nNT09rd27d+uRRx7RU089penp6ShUq9Wq"
        @"SqWSKpVKVEqM17LjJbx4YLc7wOIBmgzx5EnQ6e8B4HTRrsLS6VrXrkAQ/V0rlOMtl/F/7dgAMTOKu7u7W/l8XrZtKwxD9fT06Kyz"
        @"ztKll16q8847TwMDAyqXy9HA4kqlorm5uXB6etpfWFhwS6WSSqXS5+v1+n/97Gc/+2SrMii1BjIT1M9TvMTzpje96e25XG5Ld3f3"
        @"RblcToVCwSsWi05/f7/V09Oj3t5e9fb2KpvNqlQqae/evdq5c6eefPJJjY+PR7fP9DxP9Xo9asoxU7uSTePxA8+UKONNNUEYRnf0"
        @"Wm4IUzsGcCbUxJe6vrWrxFiWdWjp51hQm2bweEtjJpNRLpdTV1eXMplMND/acRz19/frrLPO0iWXXKKzzjpL3d3dqlarmpmZ0fz8"
        @"vCqViubn5zU7O+vPzc051WpVc3NzuxuNxge3bdv2d9Jz3aunReHodCvMmdr1m970pryk/yuXy/1esVgsZjIZFQoFv6enx+7t7bUK"
        @"hYKKxaL6+/vV1dUVLZTy5JNPateuXdq7d6+mp6ejqVZBEKhWq0VfpqZt5mS3De1WQMdXQlOsJLkowFu/M99byzzg4zcS6VST73Qi"
        @"mVXX4o83z7fU8y712I7bZ95/4u+T2xl/zraPPfSDZb/vdtt2pP203JuzJN9/8u8W/dx8rkd43k7ba/ahOtRQOr3HpV5vOX/XaV8s"
        @"9Xm0+7vlHCvtjufkcZL8fql/l/qs2h0LnY7JTo872n3e6bXNPpS5BiSOa6vd/xPHwrKOwTbP025/H+15kDiZotBY9Letnyenqh5W"
        @"+06EczyY0+m0MplMFNDZbDaqOdu2rb6+Pq1cuVLnn3++LrzwQg0PD8t1XS0sLGhqaiqqcLUGEvvz8/NOpVLR7Oxso1qt/rVt2//P"
        @"tm3bprds2WJL0qk0qvtMC+rDatevf/3rz89kMr+TSqV+tVgs5rPZrHK5nFcsFp2enh6rNQBNxWJRxWIxusPW+Pi4nn76aT3zzDPa"
        @"t2+fFhYWohq2qTE3m03V6/VFfdrmq1PTeLumn/jJEw/spcIlCvPYv0rekzt+8i/zJFvO48NjODAW/U3snuGLvl/G9pnQa/t3HZ6r"
        @"7fYe6XWTF85Ojz2a7T+Wxx/tfl/O+2q3347xOAnjQXOs++j5bNORjoljef2ljqMlzq0j7ovk3zyf/dLu2Izvi+W8/+RzxQJ1uYX+"
        @"tr9rF9axoO4U0snpVKnWPaEzmYyy2axSqVTUl236nnO5nFavXq3169fr7LPP1ujoqLq6uuT7vubm5jQ3N6dKpaJqtaqFhYVwYWEh"
        @"KJfLdrVatWZmZvxms3mb53l/edddd/0omR2nVQ31NG6BiWrXkvTGN77xYsdxfj+VSr2jp6fHzWQyyufzXjabdQqFgmUGH/T19Smf"
        @"z6tQKETN3BMTE9EoxX379ml6elrValXNZjMqdQZBoEajEQW453lqNpvPLawSW1AlGeLxMA5NLfwINbijubC3C/N2z7OcGnbYujgs"
        @"p8Z/2N8lLhqHbUP8ItjhuRc9Z+IgDeN/G9/GIxUMkq/b5vFRrSMZHm0uvm23Z6n3l3iOjq+11P5LfCaH7af4NnQKi/gMgtgxtOj1"
        @"Wv9v+5kmj4vkvoh/hvHnWSoszPfJVqZOn2n8NdtczNqeQx22u23tvtNn0q4VrNPPE59lx/Og0zmS2IalWh2U3GdtjrPltrYsJ6ST"
        @"QRz/uelfTtaUTTCbGS7mZ+aGGfFVI7PZrPr7+7Vy5UqtXr1aq1ev1sqVK+W6rmzb1vz8vMrlsubn51Wr1cx4o7BarfoLCwtuvV7X"
        @"zMyMarXaF5rN5v/8whe+8P1YQJ9y065eDEEt6dDI8J07d1omsK+77rpLisXiexzH+feFQqGv1ZQS5HK5MJfL2fl83srn8+rq6lKx"
        @"WIymS6VSKQVBEB/Cr/3792tiYiJa7axarUY17vgB6scWUPF9f1Fzuenvjj8mHuDtat5HCsi2Ta6JI/BoAn+5/VJH20z2Qt//+4V6"
        @"/aWa9k/EZ/OCX0SWeD/WSbwyHst+TXa7hMfpeU/WxTt8Hvtqqd+1mxYan41iQjm+bGeyxhwP7bggCJTNZqOvnp4eDQ8Pa3R0VCtW"
        @"rIim3KbTadXrdZXLZZXLZZVKJVWrVTUaDVWr1bBarQaVSsWqVCp2axpupdFofLLZbH7iC1/4wv0moDds2BCeTs3cZ2RQxwM73u/w"
        @"mte8Zl0+n//VdDr9q/l8fm0ulzOjB718Pm9ls1k7lUpZ3d3d6urqUi6XWzRwIZVKyfd91et1zc/Pa35+Ppowb1a2KZfLUc073hze"
        @"rk8rfsDGF6Dv1FS+VLP4iQ6oZfVJa+n+zeX24z2f7TpZQRy/UC/3/R/pYniiCh0d+0mfR3/lidzPz2ebkjV46wRs77Hsl+N5jB/N"
        @"efd8ju92z5sc2R2fZmWOp+TyoCaITZCnWjfJyOVyMhWkvr6+aDloM7U2n8/LcRwFQRD1M5sm7UajoUqlomazGdbr9bBcLge1Ws2N"
        @"Tbk9GATBLbVa7eNf+tKXHmuXB6d9YVhnmGQN+4YbbiimUqnXuK77y47jvKG7u7vL9I2kUikvk8lY2WzWdhzHMlMA4qMNzeIkpskm"
        @"PvDMTO8yk//Noipm6lez2VSj0VgU5J7nRc8RX1g+OW+73fdLNWcfqZn7aC4+ZgBHfNm++PfJu5UtNShoWc3lR7hgHE1oH2lQULtt"
        @"NO+3bYtF6992j4n/7EgD3toF91KD+Nrtj+Xul6X253LCr91ztHuepWpnycLNkR7X6Zhp9/NOgxTj4RJfE/po9l/y+eL3OI6fC0sd"
        @"k50Gy7V7/fj5ezSDHtttQ/IY7XQ8taspt9t/ppacrGzEl/GMXUujwWCtqbPK5XLq7u5WsViMuhvNtdQ8r+d50YybcrkcDeSt1Wpm"
        @"Fk5Yq9WCWq0W1mo1t9lsmv7oRrPZ/EatVvtktVq9+xvf+MbUmVSDPuODOn7cbtq0yY4Pv3/jG994nuu6v2Db9o22bV/W3d2dN4MW"
        @"XNcN0ul0kE6nLdu27UwmY5lwNgdgNpuV4zjq6upSOp2OBkKYgzZ+wplQNv3cZmUf0y8e/9eUQuN93OYgNs8ZD894eCd/3imc4s1P"
        @"yb81J6u5OXvyYhQvIccvRvEV20xpOHlhivdBxbcjvo3xe4LHV2OL32s2eeExF9DkhTj+fpa6GJr3lNwW8/Pk/jHPYV7TfMVvaG++"
        @"j1/gzeMlHXZbvuQ+6PR+kp9dMoTN7+PbkizgJT/TZOia7Y//PP6eOs6FVfuFM8znZv4+eRwkQ3C5x2wycMz79TwvKkib4yh5TJuf"
        @"Jz/v+OpYyWM7+X7i2xzf7mRItgv35H40z5X8nJOvk3y/poAfXzUxeW7E349hztHkZxiG4WELL5n7OpvnMv3J5mem1TEe1rlcLnp9"
        @"83zxrj9TcTHBbP5vZti0xgGFzWYzaDabYa1Ws+r1utNoNNRoNDQ/P1/3PO9H9Xr9K81m866vfe1rO817OVMD+sUQ1NF7HBsbs5Mf"
        @"4s///M+vT6VSP29Z1htSqdSrstlsvwnk1oEWuq7rt0Yi2q7rWq7rWuaiEz9wU7F7oJpgN7+LPzZ+EpimdbN8aPxib35mTrQgCKK7"
        @"x5jHOI6zKNjMyRs/IeP3bE2GTbuLQjJ44id9Msji29lsNqPStyl4xAeWJAM0fo9w83ymUJJOp6P353neovfbbn+YbYxfiOMXX7MP"
        @"4qFv27YajYac1s1Y4uEcvzAmCwqdaoQmJOIX+nhAxN93/P37vh8dB/F9Gn//8W0Ow1Ce5ymVSh1W2Ii/XvzzjG9Pu5COf64mqJPH"
        @"WiqVkud5i2pa8fAy22S+jx8X5vt4KJn9nmxROlLLRvy9xUPf7LP4sRbfZrP/4vvTbEe8cGT2e3K/xB8Xb/3qVPg1fxcEgVKp1GHP"
        @"H38/yWO8XUEyWYBcqsBqPi9T0E8WxpOtc8n/x8/Z+Gua35nKhXldszyoOX9NICdnyZhjq1arxR8X+r4f+r4f1mq10PM82/M82wR4"
        @"tVpVpVIpNRqN7wZB8FXP877y1a9+9fE2raen7SAxgrpDs/j27dvtHTt2+PEP9oYbbhhKpVIvl/RySVc6jnNpJpMZzWazi0Yt2rYd"
        @"uq7rx+59almWZTmOY7V+b5kASq6wY0qi8WVC4zdHT9YuzQUoeaLEL0DtmrziF9JkALc70eO1T/O35rHSofXHzUkYv1DFa27JZQWT"
        @"F4b4e4tvR3z72hUk2jW7mpA2+yBeKIlf8Ns1y8Zfy2xzPGDj7yd5MYsHtrmwJgOxXStBu5aKZAEoWRBo97P4ZxMPrKW6K5I17/i/"
        @"yYJPu6Uh4/sy+bnH94u5cCcv/sngTYZG8jXj+9P8LrmPkzXVeJi0K5Qkj4lkYSO57+KvGw/V5B2c2rU4xY+xZIDGX6PdZxUvELTr"
        @"ckoWBpLHebJVxFxb4mtAJFun4udB8jiOt66Y7Yvf3tf8a2a7WJa1aGprK7zD1muHvu+HYRiGsQC3fd+3TYibYK7ValOe5z0o6QHP"
        @"8+6V9IMvf/nLe+PbvGnTJnfz5s3BmVp7ftEHdbum8XYf+A033FB0HOdS3/dfGobhNel0+iJJZ2cymUImk1lUWzal4NaFKnQcJ2j9"
        @"u+gGG47jmNq4FQtHK3mBNiX/5K3izIkZrz0mL8jJky3ZTN3uZG93ITM1u3jTbbvQbNec2i6gk9uVLN3Ha/fJgG3XJ568gJl9lnyN"
        @"+OPiF7FkN0W7sItf7OIX/nhzY/y9xF8r2eQYv3ibGmey9cJsQ7K5M14oiD+fOa6O1HURv+/6UgUC8/fJFpV2zbjtjr/kNsVrrMlg"
        @"Tt7oJh5mnfrCkwWQTgPl4q06yc+53ZiD+GPaFWjM4817iTfpd+qSiIdusrm5U8GlU6Gu3fndrksqHvCdCmidxrMkm/3jM1Pi+9zz"
        @"vDD2eYet/RDGw751jllhGNq+71umlcX8a75afdDlMAz3NJvNh2zb/n6lUnmwXC7/8Hvf+950uwrWiy2cCeoOzePj4+NWh4PB2rRp"
        @"00gqlbrAsqyzUqnU2WEYrpI06rruWZZljdi23ZVKpTLxfpxkjTn+faf1wTsNNkleeDrVoNqFQ6eBRp36LDsFf6e/WWrFs6UG8XRq"
        @"xluqH/tIA8CWGnB0pBWd2jW/JscAJIPhSPux0+Codp/hUgOkOtW+l/rbdn3znQY8mYtsp0FzSw1o6vQZL/Ve2h1vnQZKLTXwsNPg"
        @"v3Y18ORj2w2+Ws7AtyMNZlxqFHunbVlqYF7yGI23grUriCw1hqXT67ar4bdrTWh334N4sJvCXqvm3AyCoBQEwcEwDPd6nrdH0jNB"
        @"EDzl+/5T3d3djz/zzDMHH3jggWbi/VqbN292hoeHw23btoU6xdfhJqhPgeBuHSwdV7LZtGmTWyqVuorF4mAmk1nheV6/ZVlDjuOM"
        @"WpY1IKlfUtFxnIJlWV1hGHbZtp0NwzBj23bGsqzsUoHS7iLRrkbU6fFLLRdqdVjKsN2Fq9O2LWck7ZGWblzOdrR7v8udn7xUwWGp"
        @"JSc7Pc9S23+kkcFH+1kluxuW+3ydCmZLfQ5LjU4+0md6rCPYOy7ecawn7hH2/dGOhD+S5ZxPR5oVsdzfLXXOdTrHOxWQOo20jx8D"
        @"iYF+tSAI6rZt14MgqAVBUAnDsBSGYcmyrLJlWRO1Wm2y2WweTKfTM2EYjodhOF6tVieazeZCMozjxsbGnNi19ozvbyaoT/B+MuFt"
        @"fniMTTHWr//6r7s//elPHUluKpVy2L0ATmXNZtOX5JVKJf+BBx7wj7aWa5qvzf9jteWQYCaoT9o+3LJli7Vz505LkuJhbg7KM3nq"
        @"AIAXHzPqOnm9S1zzTAgTxgQ1+xwATiKCFwAAAAAAAAAAAACAM9D/H2wKrbk4iEZoAAAAAElFTkSuQmCC");
    });
    return image;
}

// 示意图：色带/边框全部裁剪在屏幕内沿圆角矩形内，绝不遮机框黑边。
// values: [上安全区, 下安全区, 右安全区, 左安全区, 写入区上, 写入区下] %
@interface WCDevDiagramView : UIView
@property (nonatomic, copy) NSArray<NSNumber *> *values;
@end
@implementation WCDevDiagramView {
    UIImage *_staticImage;
    CGSize _staticSize;
    BOOL _staticDark;
    CALayer *_marqueeContainer;
    NSMutableArray<CAShapeLayer *> *_marqueeLayers;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self rebuildMarqueeLayers];
}
- (void)invalidateStatic {
    _staticImage = nil;
    [self setNeedsDisplay];
    [self rebuildMarqueeLayers];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(_staticSize, self.bounds.size)) {
        _staticSize = self.bounds.size;
        [self invalidateStatic];
    }
}
- (void)setValues:(NSArray<NSNumber *> *)values { _values = [values copy]; [self invalidateStatic]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self invalidateStatic];
}
- (UIBezierPath *)bandPath:(CGRect)r topRadius:(CGFloat)tr bottomRadius:(CGFloat)br {
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat x = CGRectGetMinX(r), y = CGRectGetMinY(r), w = CGRectGetWidth(r), h = CGRectGetHeight(r);
    tr = MIN(tr, MIN(w, h) / 2.0); br = MIN(br, MIN(w, h) / 2.0);
    [path moveToPoint:CGPointMake(x + tr, y)];
    [path addLineToPoint:CGPointMake(x + w - tr, y)];
    if (tr > 0) [path addArcWithCenter:CGPointMake(x + w - tr, y + tr) radius:tr startAngle:-M_PI_2 endAngle:0 clockwise:YES];
    [path addLineToPoint:CGPointMake(x + w, y + h - br)];
    if (br > 0) [path addArcWithCenter:CGPointMake(x + w - br, y + h - br) radius:br startAngle:0 endAngle:M_PI_2 clockwise:YES];
    [path addLineToPoint:CGPointMake(x + br, y + h)];
    if (br > 0) [path addArcWithCenter:CGPointMake(x + br, y + h - br) radius:br startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
    [path addLineToPoint:CGPointMake(x, y + tr)];
    if (tr > 0) [path addArcWithCenter:CGPointMake(x + tr, y + tr) radius:tr startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES];
    [path closePath];
    return path;
}
// 霓虹跑马灯边框：1.2pt 实色底线常显 + 近白亮段沿矩形周长流动（无缝相位）
- (UIColor *)brightColor:(UIColor *)color alpha:(CGFloat)alpha {
    CGFloat r, g, b, a;
    [color getRed:&r green:&g blue:&b alpha:&a];
    (void)a;
    return [UIColor colorWithRed:r + (1.0 - r) * 0.85 green:g + (1.0 - g) * 0.85 blue:b + (1.0 - b) * 0.85 alpha:alpha];
}
- (void)strokeStraightLineFrom:(CGPoint)from to:(CGPoint)to color:(UIColor *)color ctx:(CGContextRef)ctx {
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 12.0, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextMoveToPoint(ctx, from.x, from.y);
    CGContextAddLineToPoint(ctx, to.x, to.y);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}
- (void)strokeStraight:(CGRect)r color:(UIColor *)color ctx:(CGContextRef)ctx {
    // 实色底线常显
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 12.0, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextStrokeRect(ctx, r);
    CGContextRestoreGState(ctx);
}
- (void)drawStaticInRect:(CGRect)rect {
    if (self.values.count < 6) return;
    CGFloat topSafe = [self.values[0] doubleValue];
    CGFloat bottomSafe = [self.values[1] doubleValue];
    CGFloat rightSafe = [self.values[2] doubleValue];
    CGFloat leftSafe = [self.values[3] doubleValue];
    CGFloat writeTop = [self.values[4] doubleValue];
    CGFloat writeBottom = [self.values[5] doubleValue];
    // 机壳图（已裁紧）占卡片宽约 62%，左右贴近放安全区文字
    CGFloat availH = CGRectGetHeight(rect) - 8.0;
    CGFloat shellW = MIN(CGRectGetWidth(rect) * 0.62, availH * 1470.0 / 2993.0);
    CGFloat shellH = shellW * 2993.0 / 1470.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    [WCDevShellImage() drawInRect:shell];
    // 屏幕内沿（新素材 1470x2993 实测：白屏 x75-1394 y66-2926，区域再内缩2.2pt不碰黑边，圆角约200px）
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 75.0 / 1470.0,
                               CGRectGetMinY(shell) + shellH * 66.0 / 2993.0,
                               shellW * 1320.0 / 1470.0,
                               shellH * 2861.0 / 2993.0);
    CGFloat radius = shellW * 200.0 / 1470.0;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat boundsPct[6] = {0, topSafe, writeTop, 100.0 - writeBottom, 100.0 - bottomSafe, 100.0};
    NSArray<UIColor *> *colors = @[WCDevSilver(), WCDevIce(), WCDevJade(), WCDevIce(), WCDevSilver()];
    NSArray<UIColor *> *strokeColors = colors; // 炫光边框正常银白/冰蓝/浅绿实色不半透，填充才压深半透
    {
        // 区域颜色加深：深浅模式都压深（浅色压得更多），填充才够浓
        BOOL darkMode = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        CGFloat fr = darkMode ? 0.88 : 0.68;
        CGFloat fg = darkMode ? 0.92 : 0.76;
        CGFloat fb = darkMode ? 0.96 : 0.84;
        NSMutableArray<UIColor *> *deep = [NSMutableArray array];
        for (UIColor *c in colors) {
            CGFloat r, g, b, a;
            [c getRed:&r green:&g blue:&b alpha:&a];
            (void)a;
            [deep addObject:[UIColor colorWithRed:r * fr green:g * fg blue:b * fb alpha:1.0]];
        }
        colors = deep;
    }
    NSArray<NSString *> *names = @[@"安全区", @"匹配带", @"写入区", @"匹配带", @"安全区"];
    CGContextSaveGState(ctx);
    // 关键：一切色带/边框裁剪在屏幕内沿圆角内，不碰黑边
    CGContextAddPath(ctx, [UIBezierPath bezierPathWithRoundedRect:screen cornerRadius:radius].CGPath);
    CGContextClip(ctx);
    for (NSInteger i = 0; i < 5; i++) {
        CGFloat y0 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i] / 100.0;
        CGFloat y1 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i + 1] / 100.0;
        if (y1 - y0 < 0.5) continue;
        CGRect band = CGRectInset(CGRectMake(CGRectGetMinX(screen), y0, CGRectGetWidth(screen), y1 - y0), 2.2, 2.2);
        CGFloat tr = (i == 0) ? radius : 0;
        CGFloat br = (i == 4) ? radius : 0;
        UIBezierPath *path = [self bandPath:band topRadius:tr bottomRadius:br];
        [[colors[i] colorWithAlphaComponent:0.38] setFill];
        [path fill];
        [self strokeStraight:band color:[strokeColors[i] colorWithAlphaComponent:1.0] ctx:ctx];
    }
    // 左右安全区红色：0% 只是一条线
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 2.2, CGRectGetMinY(screen) + 2.2,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 4.4);
        [[WCDevRed() colorWithAlphaComponent:0.45] setFill];
        UIRectFill(r);
        [self strokeStraight:r color:WCDevRed() ctx:ctx];
    } else {
        [self strokeStraightLineFrom:CGPointMake(CGRectGetMinX(screen) + 2.2, CGRectGetMinY(screen) + 2.2)
                                  to:CGPointMake(CGRectGetMinX(screen) + 2.2, CGRectGetMaxY(screen) - 2.2)
                               color:WCDevRed() ctx:ctx];
    }
    if (rightSafe > 0) {
        CGFloat w = CGRectGetWidth(screen) * rightSafe / 100.0;
        CGRect r = CGRectMake(CGRectGetMaxX(screen) - w - 2.2, CGRectGetMinY(screen) + 2.2, w, CGRectGetHeight(screen) - 4.4);
        [[WCDevRed() colorWithAlphaComponent:0.45] setFill];
        UIRectFill(r);
        [self strokeStraight:r color:WCDevRed() ctx:ctx];
    } else {
        [self strokeStraightLineFrom:CGPointMake(CGRectGetMaxX(screen) - 2.2, CGRectGetMinY(screen) + 2.2)
                                  to:CGPointMake(CGRectGetMaxX(screen) - 2.2, CGRectGetMaxY(screen) - 2.2)
                               color:WCDevRed() ctx:ctx];
    }
    CGContextRestoreGState(ctx);
    // 居中一行式文字
    CGFloat fontSize = 11.5;
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:fontSize weight:UIFontWeightBold],
                            NSForegroundColorAttributeName: UIColor.whiteColor};
    for (NSInteger i = 0; i < 5; i++) {
        CGFloat y0 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i] / 100.0;
        CGFloat y1 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i + 1] / 100.0;
        if (y1 - y0 < fontSize + 3.0) continue;
        NSString *text = [NSString stringWithFormat:@"%@%.0f-%.0f%%", names[i], boundsPct[i], boundsPct[i + 1]];
        CGSize ts = [text sizeWithAttributes:attrs];
        if (ts.width > CGRectGetWidth(screen) - 10.0) {
            NSDictionary *small = @{NSFontAttributeName: [UIFont systemFontOfSize:10.0 weight:UIFontWeightBold],
                                    NSForegroundColorAttributeName: UIColor.whiteColor};
            ts = [text sizeWithAttributes:small];
            attrs = small;
        }
        CGContextSaveGState(ctx);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 1.0), 3.0, [UIColor colorWithWhite:0 alpha:0.75].CGColor);
        [text drawAtPoint:CGPointMake(CGRectGetMidX(screen) - ts.width / 2.0, (y0 + y1) / 2.0 - ts.height / 2.0) withAttributes:attrs];
        CGContextRestoreGState(ctx);
    }
    // 左右安全区文字在机壳外侧
    NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
    center.alignment = NSTextAlignmentCenter;
    NSDictionary *sideCenter = @{NSFontAttributeName: [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold],
                                 NSForegroundColorAttributeName: [WCDevAccentColor(WCDevRed(), 1.0) resolvedColorWithTraitCollection:self.traitCollection],
                                 NSParagraphStyleAttributeName: center};
    NSString *leftText = [NSString stringWithFormat:@"左安全区\n%.0f%%", leftSafe];
    NSString *rightText = [NSString stringWithFormat:@"右安全区\n%.0f%%", rightSafe];
    [leftText drawInRect:CGRectMake(0, CGRectGetMidY(screen) - 16.0, CGRectGetMinX(shell) - 2.0, 32.0) withAttributes:sideCenter];
    [rightText drawInRect:CGRectMake(CGRectGetMaxX(shell) + 2.0, CGRectGetMidY(screen) - 16.0,
                                      CGRectGetWidth(rect) - CGRectGetMaxX(shell) - 2.0, 32.0) withAttributes:sideCenter];
}

// 跑马灯亮段：CAShapeLayer 虚线相位动画（GPU 合成），不再 30fps 全图重绘
- (void)addMarqueePath:(UIBezierPath *)path color:(UIColor *)color period:(CGFloat)per seg:(CGFloat)seg line:(BOOL)line {
    if (per <= 1 || seg <= 0) return;
    CGFloat gap = line ? per : per - seg;
    CGFloat tailSeg = seg * 1.8;
    CGFloat tailGap = line ? per : per - tailSeg;
    struct { CGFloat dash; CGFloat gap; CGFloat alpha; CGFloat phase0; } specs[2] = {
        { tailSeg, tailGap, 0.35, tailSeg - seg },
        { seg, gap, 0.95, 0 },
    };
    for (int i = 0; i < 2; i++) {
        CAShapeLayer *layer = [CAShapeLayer layer];
        layer.path = path.CGPath;
        layer.fillColor = UIColor.clearColor.CGColor;
        layer.strokeColor = [self brightColor:color alpha:specs[i].alpha].CGColor;
        layer.lineWidth = 1.6;
        layer.lineCap = kCALineCapRound;
        layer.lineJoin = kCALineJoinRound;
        layer.lineDashPattern = @[@(specs[i].dash), @(specs[i].gap)];
        layer.shadowColor = color.CGColor;
        layer.shadowOpacity = 0.8;
        layer.shadowRadius = 6.0;
        layer.shadowOffset = CGSizeZero;
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"lineDashPhase"];
        anim.fromValue = @(specs[i].phase0);
        anim.toValue = @(specs[i].phase0 - (specs[i].dash + specs[i].gap));
        anim.duration = 2.8;
        anim.repeatCount = HUGE_VALF;
        anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [layer addAnimation:anim forKey:@"marquee"];
        [_marqueeContainer addSublayer:layer];
        [_marqueeLayers addObject:layer];
    }
}
- (void)rebuildMarqueeLayers {
    if (self.values.count < 6 || CGRectIsEmpty(self.bounds)) return;
    if (!_marqueeContainer) {
        _marqueeContainer = [CALayer layer];
        [self.layer addSublayer:_marqueeContainer];
    }
    _marqueeContainer.frame = self.bounds;
    for (CAShapeLayer *layer in _marqueeLayers) [layer removeFromSuperlayer];
    _marqueeLayers = [NSMutableArray array];
    CGFloat topSafe = [self.values[0] doubleValue];
    CGFloat bottomSafe = [self.values[1] doubleValue];
    CGFloat rightSafe = [self.values[2] doubleValue];
    CGFloat leftSafe = [self.values[3] doubleValue];
    CGFloat writeTop = [self.values[4] doubleValue];
    CGFloat writeBottom = [self.values[5] doubleValue];
    CGRect rect = self.bounds;
    CGFloat availH = CGRectGetHeight(rect) - 8.0;
    CGFloat shellW = MIN(CGRectGetWidth(rect) * 0.62, availH * 1470.0 / 2993.0);
    CGFloat shellH = shellW * 2993.0 / 1470.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 75.0 / 1470.0,
                               CGRectGetMinY(shell) + shellH * 66.0 / 2993.0,
                               shellW * 1320.0 / 1470.0,
                               shellH * 2861.0 / 2993.0);
    CGFloat radius = shellW * 200.0 / 1470.0;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.path = [UIBezierPath bezierPathWithRoundedRect:screen cornerRadius:radius].CGPath;
    _marqueeContainer.mask = mask;
    CGFloat boundsPct[6] = {0, topSafe, writeTop, 100.0 - writeBottom, 100.0 - bottomSafe, 100.0};
    NSArray<UIColor *> *strokeColors = @[WCDevSilver(), WCDevIce(), WCDevJade(), WCDevIce(), WCDevSilver()];
    for (NSInteger i = 0; i < 5; i++) {
        CGFloat y0 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i] / 100.0;
        CGFloat y1 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i + 1] / 100.0;
        if (y1 - y0 < 0.5) continue;
        CGRect band = CGRectInset(CGRectMake(CGRectGetMinX(screen), y0, CGRectGetWidth(screen), y1 - y0), 2.2, 2.2);
        CGFloat per = 2.0 * (CGRectGetWidth(band) + CGRectGetHeight(band));
        [self addMarqueePath:[UIBezierPath bezierPathWithRect:band] color:strokeColors[i] period:per seg:per * 0.18 line:NO];
    }
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 2.2, CGRectGetMinY(screen) + 2.2,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 4.4);
        CGFloat per = 2.0 * (CGRectGetWidth(r) + CGRectGetHeight(r));
        [self addMarqueePath:[UIBezierPath bezierPathWithRect:r] color:WCDevRed() period:per seg:per * 0.18 line:NO];
    } else {
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:CGPointMake(CGRectGetMinX(screen) + 2.2, CGRectGetMinY(screen) + 2.2)];
        [line addLineToPoint:CGPointMake(CGRectGetMinX(screen) + 2.2, CGRectGetMaxY(screen) - 2.2)];
        CGFloat len = CGRectGetHeight(screen) - 4.4;
        [self addMarqueePath:line color:WCDevRed() period:len seg:len * 0.22 line:YES];
    }
    if (rightSafe > 0) {
        CGFloat w = CGRectGetWidth(screen) * rightSafe / 100.0;
        CGRect r = CGRectMake(CGRectGetMaxX(screen) - w - 2.2, CGRectGetMinY(screen) + 2.2, w, CGRectGetHeight(screen) - 4.4);
        CGFloat per = 2.0 * (CGRectGetWidth(r) + CGRectGetHeight(r));
        [self addMarqueePath:[UIBezierPath bezierPathWithRect:r] color:WCDevRed() period:per seg:per * 0.18 line:NO];
    } else {
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:CGPointMake(CGRectGetMaxX(screen) - 2.2, CGRectGetMinY(screen) + 2.2)];
        [line addLineToPoint:CGPointMake(CGRectGetMaxX(screen) - 2.2, CGRectGetMaxY(screen) - 2.2)];
        CGFloat len = CGRectGetHeight(screen) - 4.4;
        [self addMarqueePath:line color:WCDevRed() period:len seg:len * 0.22 line:YES];
    }
}
- (void)drawRect:(CGRect)rect {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (_staticImage && dark != _staticDark) _staticImage = nil;
    if (!_staticImage && !CGRectIsEmpty(self.bounds)) {
        _staticDark = dark;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:self.bounds.size];
        _staticImage = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
            (void)rendererContext;
            [self drawStaticInRect:self.bounds];
        }];
    }
    [_staticImage drawInRect:self.bounds];
}

@end

@implementation WCDeveloperController {
    NSMutableArray<UISlider *> *_sliders;
    NSMutableArray<WCPillLabel *> *_pills;
    WCDevDiagramView *_diagram;
    NSMutableArray<UIView *> *_devCards;
}
// UI 顺序：上安全区/下安全区/右/左/写入区上/写入区下
// 映射：上安全区=safeMatchTop，下安全区=100-safeMatchBottom，写入区上=safeTopWrite，写入区下=safeBottomWrite
- (NSArray<NSDictionary *> *)specs {
    return @[
        @{@"title": @"上安全区", @"key": @"safeMatchTop", @"def": @(14), @"min": @(0), @"max": @(40), @"invert": @NO},
        @{@"title": @"下安全区", @"key": @"safeMatchBottom", @"def": @(14), @"min": @(0), @"max": @(40), @"invert": @YES},
        @{@"title": @"右安全区", @"key": @"safeRight", @"def": @(2), @"min": @(0), @"max": @(15), @"invert": @NO},
        @{@"title": @"左安全区", @"key": @"safeLeft", @"def": @(0), @"min": @(0), @"max": @(15), @"invert": @NO},
        @{@"title": @"写入区上", @"key": @"safeTopWrite", @"def": @(25), @"min": @(0), @"max": @(45), @"invert": @NO},
        @{@"title": @"写入区下", @"key": @"safeBottomWrite", @"def": @(25), @"min": @(0), @"max": @(45), @"invert": @NO}
    ];
}
- (NSArray<UIColor *> *)specColors {
    return @[WCDevSilver(), WCDevSilver(), WCDevRed(), WCDevRed(), WCDevJade(), WCDevJade()];
}
- (NSArray<NSString *> *)specIcons {
    // Solar settings-bold-duotone 齿轮（浅色主体+饱和圆心、无底砖）蓝/蓝/红/红/绿/绿
    return @[
        @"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",
        @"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",
        @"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",
        @"iVBORw0KGgoAAAANSUhEUgAAAPAAAADwCAYAAAA+VemSAAAABmJLR0QA/wD/AP+gvaeTAAAZdUlEQVR4nO3deZQU5bkG8Oetnq27Z1hFEBVQwCVEGVxCFI3iRtBAdQ8yZjsxMTeiJrm55t7EBJNrm8UYk6uJ0avELB6jubEN091MEsWIJCpxQVlcg7iwiQzKMsx0N8zQ33v/aDghRmCWqnqrqt/fOTk5OYHvewb64avqqvoKUEoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoWSQdQvcOplJU/8cQTyLJOBdEoYh5jgNEEDAFRDMx1AKJ7/lPXy+F3AigCKIJoJ5gLDGy1gLVMtAbM69iYpfHnn3+BUinj9M+mek8LHBA7crljI8Z8CZZ1CZiHCcfZDOZ0ybJuG2Dbq4SzVDQtsM8VFyw4yhhzE4AmAJZ0nvcwAOZblnVNdObMN6XDVCItsE9xKmXlGxu/RsB1KB8O+1mRmVPxROJHRMTSYSqJFtiHtv/hD4Oru7vvB9H50ll6aWEX88cHJ5PbpYNUCi2wzxRaWw/nUukhAB+UztJHL4Doo3Hb3igdpBJogX1kR2vrIZFS6TEAx0tn6Q9mXs3MZzQ0NW2WzhJ2fvtSpGLxvHnVkVJpAQJeXgAgovGWZbXwvHnV0lnCTgvsE8URI34A4DTpHA6aUhw+/PvSIcJOD6F9IJ/LnQLmpxG+f1ANWdaU2MyZT0kHCauwfWACh5kJzHcgnH8XFpdKtzKzLhQuCeOHJlAKCxZcCOAU6RyuITq1kMtNl44RVlpgYWTMV6UzuI2A0P+MUvTQRlB+/vzDEImsBxCRzuIyA6Ij9dqw83QFFsSRyEcR/vICgMVA0O4qCwQtsCACJktn8Aoxf0g6QxhpgSURTZCO4BUO7q2hvqYFlsQ8RjqCVwgYJZ0hjLTAQvZcGz1MOoeHDtfrwc7TAgvZ+uCDDaiML7D2qsYDD8SlQ4SNFlhItFgcIJ3Ba8VodKB0hrDRAgvhqirpfa08Z7q7D5HOEDZaYDkjpQN4LhKppHN+T2iBhRDzMdIZvGYZc5x0hrDRAgth4HTpDF4zRB+WzhA2WmABnE7XAJgqncNrBJyru3Q4SwssoFBTMw3AUOkcAg4pjBhxgXSIMNECy/h36QBimCv3Z3eB3hnjsUIuN4WZn5DOIYmIzojZ9hLpHGGgK7CHOJ2u4fL2ORWNme/ixYt7++I19T60wB4q1tbeAOAE6Rw+cHyxvf270iHCINSH0J253HACJrMxxxHREWAeAKIYgO1gbmNgFTM/19DU9IrbWfKZzOUgmuf2PIFCdHnctu9ye5qObPYDxHwyAceAaDiAQWAugGgHM28goleMMU8HcSP60BW4mMmMMUSfA5BET1c7ojeIOW2VSnfVzZr1htOZ8tnsFwH8FJX18EJPlMD85Xgy6fhpxc5MZqwh+gITzQbz0T36TUQrYUzWAu6OJpNrnM7khtAUuCOb/YDF/F0Q2eh7UQyAP5Jl3eDEXsbc2horlEo3Afhif8cKNebbYlVV19CMGYX+DlVoaTmNI5G5YL4QfT9FLAHIGuC/GxKJl/ubyU2BLzAvXBgvFAo3guhKOLvCPWQBN0QTicd7nYmZCpnMRUx0MxGNdzBTaDHzamL+aiyZ/GNfXlFazGbPNMBcAB91MNZuAHfEotFv0rRpeQfHdUygC9zZ0jIRRA+4XJJnAPwKpdKC+KxZbx8wTy43nIxpAtHlABpdzBRmy0H0cwYy9bbddqBfmM/lRgKYCWMuA9GpbgVi5tVgnl3f1LTSrTn6KrAF7sxmzyMgA6DeoykNAa8aYKUFvGmA7SAyxDyImEcx0SQAx0HPc51SAvAKMa9gonVMtB3MlgUMNsAYC2hkYDw8upJCQEfJshINM2c+6sV8PRXIAhey2dMZ+DOAmHQWVVHyZFnn+eldT4ErcEdLy6GWZS0DcLh0FlWRNnF19aT6iy7aJB0ECNiNHJxKWZZl/QZaXiVnhNXVdR+n0744VQpUgQuTJs0FoE+zKFFMdE6hpuYa6RxAgA6hd+Ryx0aYVwKolc6iFIAuA0ySvk4ciBWYmSkC/AJaXuUfNQTcKb3XdSAKXMjlLgfzGdI5lNoXAWcWcrnPC2fwt85cbjgx/x3AIOksSr2PbcaY46QehPD9CkzMN0LLq/xrsEX0A6nJfb0C5zOZk0H0DALwD42qaIaA02OJxNNeT+zbYnAqZYHodvg4o1J7WAzczqmU559V35ajMGnSZ1FBL8BWgXdyvrHxUq8n9eUh9Du5XEOMeRUq6/WbKvg2dzEfOziZ3O7VhL5cgaPGpKDlVcFzaK1lfcvLCX23Au/M5caVmF+E3rShgqm7RHTCANte5cVkvluBS8w/hZZXBVd1BPixV5P5agXuzOXOJ+aHpXMo1V9MNL3eth9yex7frMC8eHEVMd8inUMpJxDzzV68yM03BS62t18FYIJ0DqUccnxxxIg5bk/ii0NoTqfrCzU1rwEYLp1FKccQvbOzunrc0Asv3OHWFL5YgQu1tV+HlleFDfOwuu7uq92cQnwF7kinh0Vqal5noEE6i1Iu6GSicQfbIrevxFdgqq6+VsurQqwezK5tvyO6Am/LZAbVEK2Hd3s7K+U5Ajp2dnUdOaS5ud3psUVX4FrLugxaXhVyDDTU1dZ+1o2xxQrMqZTFzFdJza+Ul5j5S248bihW4J2NjVMAjJWaXymPjSs2Nn7Y6UHFCmycfYucUr7HzNOdHlPuHJjZtbfJKeVLLrxBUa7AlqWHz6rSjHN6QMkVWO+8UpVmmNMDSl5GigrOrZSEOqcHlCxwt+DcSklw/DNf5fSAvbAVuu+VK2jXLvCGDaDNm8FbtoC2bQMKBWDXLqCrCyACqquB2logFgMPHQoaMgR86KGgI44A19RI/whhtdXpASULvA5aYOfs2AF66SXgtdeAtjaQMQAOcK9sqQTs3Am0t4Pefvsfv9ayQCNGAOPGgSdMABr0NnUHrXN6QLkCE70IZt33uT+YgTfeAJYuBa1fX/7f/WUMsHEjsHEj6PHHwaNGAaecAhx9dHnlVv3xgtMDyhXYmCdBJPpmt0BbtQr0t78B77zj3hzMoLVrgbVrgUMPBU+ZAowf7958IcfAM06PKVZgqqp6iEslhg+eSQ6UrVtBixYBb77p7bybN4MyGfDo0aDzzgMPHert/MFniGih04OKliefzS4BcLpkhsBgBp59FvTYY+XzV0lVVeCzzwYmTdLD6p4ieiJu22c6Pazo44TMfKfk/IFRLIJaWkCLF8uXFwB27wY98ggolyt/s60Oioz5XzfGFS1wvLv7fgDrJTP43o4dwG9/C7z+unSSf/Xqq8C99wIdHdJJ/G5ddPPm37sxsGiBqbm5iwFP3yUTKO++C7rvPtCWLdJJ9ou2bAHde6+vM0pj4Js0Z44rNy6J74kVX7HiXgYel87hO+3toPvvD8bq1tEB3H8/0O74jjGBx0R/jdv2/7k1vniBKZUyEebPANC//b06O8vlzeelk/RcZyconQaKRekkftIeMeazROTABfr3J15gAIgmk2sMURKAfiNiDGjBAmC7Z6+Ydc62bUA268wNJcHXzczN0WRyjZuT+KLAANBg24uJ6JMAdkpnEfXYY8CGDdIp+ozWrweWLJGOIW0nAZfUJ5Ouv6jPNwUGgJhtt1jABQA2S2eRQOvXg5YulY7Rb/Tkk8Bbb0nHkNJmGXN+LJHIeDGZrwoMANFE4nGUSo3E/Kh0Fk+VSuCHHw7H4SczaOHC8n3VleURrq5ujDY1PeHVhL4rMADEZ816O5pInAfmOQQE4GvY/qOlS8N1Kebdd4Fly6RTeKXAwDdiK1ZMq7/ook1eTuz7++CKmcyYkmXdTcxnSWdxC3V1AXfeWX68L0yiUfAVV5SfPQ4pAv5CzJ9z+8uq/fHlCryvaDK5Jr58+Tko3/ARzmOyZcvCV16gfElp5UrpFG4xTDQ3umLFuVLlBQKwAu+rkMnMYqJ74cLeQmKMAd15J9DZKZ3EHQ0N5VU4XA89dBHRpTHb/p10EN+vwPuKJZPziflSACH4pmePN98Mb3mB8l1aa9ZIp3ASM9FlfigvELACA0AsmUyD+TvSOZxCLzi+SYP/vPSSdALnMF9Xb9v3ScfYK3AFBoDYoEHfgwu7G3iuVCpviRNytHp1WC4pPR3r7r5BOsS+Allgmjp1N4iuQMAPpemtt4Ddu6VjuK+7G9izcV6AGTZmDjU3++CB7H8IZIEBIG7bywFkpXP0B69zfJNC36K1a6Uj9FdLfVOT775SD2yBAcAQ/Uw6Q3/QJk+v+ctqa5NO0C8WcKt0hvcT6ALXL1/+VwAbpXP0WZjuvDoI3ur4nuZe2lC3YoUvn9AIdIEplTIELJLO0SelUnm7nApB27YF+YusRyiV8mX4QBcYAMAczMd3CoVwPLjQU8YE+WH/Z6UD7E/gC8xEa6Qz9AV1dUlH8F5wf2aPN+HuucAXmIgCeXLFwf0w911At6AlY7ZJZ9if4Be4VArVTbbKhyzLt5+xwBfYRCJDpDP0BVXiKzxra6UT9AkTDZbOsD+BLzABR0ln6IuKfAdvQH9mP3/GAl9gMJ8qHaFPYrGwPWJ3YJYFRKPSKfqEffwZC3SBOZ2OMHCOdI4+iUSAgQOlU3iGBw8ulziYzuFUypfhfRmqp/LV1WcDOEw6R58NCeTpe59QsH/WI3aeeKLjbxZ0QqALTMCXpTP0B48YIR3BO8OHSyfoF2NZvvysBbbA+dbWk0A0UzpHf9Do0dIRPMNjxkhH6K+mzkymUTrEewWywLx4cRV2774TAdvT67145MhQ79i4F9fUAME/2iACfsnz5vnqLyyQBS5s334diHz7zWCPRSLA2LHSKdw3blyQv8D6B6KTCiNGzJWOsa/A/akWstlLQHStdA6n8IQJ0hFcRx/8oHQE5zBf15nJfFo6xl6BKnBnLvcpBn6DgB86/5OjjgLq66VTuKehARyuc30iol8WMplPSAcBAlJgTqcj+Uzm28T8GwC+OgfpN8sCTj5ZOoVr+NRTw3jDSg0T3ZvPZq+Vvj7s+wIXM5kx+draRSD6DsK08u6DJ00K7F1KBxSNAhMnSqdwiwXge/lJkx4tZjJjJEP4EjNTPpO5nImeD/N7kQCU7xGePFk6heP4tNNC/y07MZ9liF7qzGav4XQ64vn8Xk/YE/lcbiQx38fA2dJZPGMM6J57gM0heTXysGHgSy8Nx7fPPUTMj7Ixn47PmuXZHrq++9MttrScBWBFRZUXACwLfO654ThfJAJPm1ZR5QUAJjoHkciKYjbr2W2XvvoTLmSzFxvLWgjmYdJZRBx5JDgMh9JTpgAjR0qnkHKoAR4u5HJNXkzmmwJ35HJTGbgPQDCf+nbKmWcG+rILjxpVPvetbHXM/LvObHaa2xP5osDFTGaMxZwBEMwnvp1EBHzsY8Bg324CsV88dChg2+E4Dei/agLud/sbavECcypllYjuAVA5D8ceTDwObm4G4nHpJD3X0ADMnh3Oy2F9N7BkWXe7ea1YvMD5iRM/Q4Avn7UUNXAg+JJLysXwuwEDgObm8n+rf0LMZ+UnTvyka+O7NXBPcDpdU6ipeR3AEZI5fK2zE/T73/v38tIhh4Bnzw7GPzRy1sW6usZTc7PjewmLrsD52tpPQMt7YPX14I9/HBg/XjrJvzr2WPCnPqXlPbhR+dra2W4MLFpgYp4jOX9g1NWBEwnwOeeUH0GUVlUFPv98sG0HdqtYrxHzla6M68agPVFobT2cS6X1khkCads20KJFwBtviEzPo0eDzjuv/I2z6g0DoiPjtu3o2zSrnBysN7hUmg4tb+8NHgy++GJg9WrQkiXenRsPHw4+4wxg7FhU0CvZnGQx8zQAv3ZyULECg/k0vV7YD+PHg8eNK6/Ezz4LWrfO+bcdEpVvKjnlFODoo50duwIRMBmhKTBRiLZpEEJU3pJn7FhwRwfo5ZeB114D3n677+/itSzgsMOAY44BH398uDcb8J7jn3m5AgOjBOcOn4aG8n3UkycD3d3Ahg2gtjbw1q2gLVvK7yPetav8/wHlx/xqa8s3jQwZAhoyBDx8OHD44YF9BUoAOP6Zlyxw8O4VDIrqauCoo8BHlV/p05MDaz2v9YTju9tLXkYK95PeSv0rxz/zkgUuCM6tlATHP/NyBSby6b2BSrlmi9MDyhWY+TWxuZWSsdrpASUPoZ8VnFsp7xEtdXpIsQJbxjwoNbdSEojoT06PKVbgumRyCQOvSs2vlJeYeXV02bJnnB5XrMBExBbzHVLzK+UlC/gZpVJ9vD3ugOPKyVvWLwHskMyglNsI6NjZ3X2PG2OLFniYbXcws6M3dyvlNwb4xZDm5nY3xhbfE4u7u78PXYVVeHWyMTe6Nbh4gRuam98B8y3SOZRyBfNNDU1Nrt20JF5gAIh1d/8YQJt0DqUctrlgWT9xcwJfFJiamzuJ+fvSOZRy2HeG2XaHmxP4osAAEB006A4AL0rnUMohr8Ta2n7u9iS+KTBNnbqbgaulcyjlBAaupjlzut2exzcFBoD6ROIREP1BOodS/dRan0gs9GIiXxUYACLG/AeAXdI5lOqjrogx/+XVZL4rcF0y+ToR3SadQ6m+IODWuqYmz+7x912BASAPXA/gbekcSvXS5l0eX03xZYGH2XYHiL4lnUOp3mDmawYnk9u9nNOXBQaA2PLldwN4WjqHUj30XHzlSlceWDgQX78aIZ/JnAyiZ+Djf2iUAmAIOD2WSHi+4Pi6GPFk8jkAnv+rplSvEP1aoryAzwsMAEz0DQDbpHMotR9bTak0V2py3xe43rbbwPwN6RxKvS/mr7v5tNHB+PoceC9mpmIut4iBqdJZlNqLgcfjtn0WEYm9mcb3KzBQ3j9rN9GV0Du0lH90MXCFZHmBgBQYAAbY9ioQfU86h1J7XN+QSLwsHSIwBQaA2PLlNwDw5CZxpfaHgEWxrq4fSucAAnIOvK+OdHqYVVOzHMDh0llURdpgurpOamhufkc6CBCwFRgo76FFxswGkJfOoipOnoCL/VJeIIAr8F6dmcy5FlGGgQaPpjQAXiZgJQNrmKgdxhiyrIEwZhSIJgGYACDiUZ6wK4HoRTAvB9F6NqYdlmUR80ACxjDQCOB4eLQIEdBRIrIbbHuxF/P1VGALDACdLS0TQfQAEY13cZqnQPQrUyrlDna9ryOdHmZVVycBzAHRSS5mCrPnQDSvZFmZATNmvHugX9iZyw0nYCaYPw9gsluBmHk1LOviett+3q05+irQBQYAbm2NFUqlGwFcCaDKsYGJHrRKpRuiTU1P9DoTMxUWLLiQmW8m4BjHMoUYA68ScHU8kejTC8CKLS1nmEhkLpinOxhrNzPfHq+qmkszZvjyhfSBL/BeHS0tx1uWdT2AJvT9MNaAuZWAG2LJZL9fRMXpdDRfXf0DIvpKf8cKMyb6SXzXrrnU3Fzs71iFbHYyA3MBfAx9P7zezUQtxrKuGzBjxt/7m8lNoSnwXsX580ebSORSEDWBeWIPf9trYH7AikTuis6c+abTmfLZ7BwAt0PPj99rN4iuitv2XU4PvHP+/KNNJPIFBmYDGNvD37YCzC1EdHcskVjvdCY3hK7A++pIp4dZVVWTmehYAEeSZUUZaCDmdjC/y8AqY1lLB9j2Krez5LPZfwPg+Ac1yBi4rD6RcP3dWDtaW4+zdu8+hYBjQXQIEw0koIONKVqWtY6BVWbXrmf89O1yT4W6wH5TyGZvYuBr0jn8gIAbY4nEN6VzBF3grgMHWbSt7VowL5POIY5oZbSr6zrpGGGgK7DHCrncFGbu9TfbYULGnB5ranpSOkcY6ArssZhtLwHwsHQOMUQPanmdowWWUbH7XjNwq3SGMNECC4i1tT0EYIt0Ds8RvRPftGmRdIww0QIL2PPSq0elc3iNmRd58cKvSqIFFkJAxZ0HWkRPSWcIGy2wEAZcv3nEbwyzr29LDCItsBBm3iidwXNE+r4rh2mBhVjGHPBRuTAioOJ+ZrdpgYUUo9Ed0hm8Fqura5fOEDZaYCFDpk/vAFCSzuGhblxwgS+fqQ0yLbCQPfsJV9I54VvSeyiHkRZYEtEa6QheYWCddIYw0gJLYn5ROoJXCHhBOkMYaYEFMdDvbXuCgomWSmcIIy2wpOrqB1EZX2QZAv4sHSKMtMCC6i+6aBMBf5HO4TYCFsdtu/JuXPGAFlgYE90incFtzPw/0hnCSnfkEMbMVMjlngLwIeksLnk6Ztun6SUkd+gKLIyIGMxXIZznwoaAr2h53aMF9oF4MvkcATdL53AaAT+KJRJPS+cIMy2wT0Tb2q4FsEQ6h1MYeDw6cOC3pHOEnRbYJ2jOnO6SMTYA8be+O+DlUldXgqZO3S0dJOz0SyyfyedyI8H8EIATpLP00fMgmq6XjbyhK7DPxG17YxfzR0D0oHSWPvjTrq6uj2h5vaMrsE8xM+Vzuf8k4HoAMek8B1Egom9HZ868Rb9x9pYW2OeK8+ePLkUiP6TyW/b8dsRkGEhHSqVvRGfNWisdphJpgQNiZ0vLMSXL+hKAZgDDheNsAvBAxJjb6pqaXhXOUtG0wAHDqZSVb2ycQESngnk0gDFMNJqYB4OoHsw1AOIAatH7Q+8CgF0A8iDqAnMnE20j5rVgfpOJ1rIxS+uff/5lSqWMwz+aUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUiqA/h8HPN9t/QOkLQAAAABJRU5ErkJggg==",
        @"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",
        @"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"
    ];
}
- (void)styleDevCard:(UIStackView *)inner {
    UIView *card = inner.superview;
    // 浅色：浅色玻璃卡；深色：保持原高级深色
    card.backgroundColor = WCDynamicColor([UIColor colorWithWhite:1.0 alpha:0.97],
                                          [UIColor colorWithRed:0.086 green:0.102 blue:0.157 alpha:0.92]);
    // 深浅模式都不要边框线条，浅色靠阴影轮廓
    card.layer.borderWidth = 0.0;
    card.layer.borderColor = UIColor.clearColor.CGColor;
    if (!_devCards) _devCards = [NSMutableArray array];
    [_devCards addObject:card];
    [self updateDevAppearance];
}
// 深浅切换时手动刷新卡片阴影与示意图；其余 UIColor 已是 dynamic color，系统自动切换。
- (void)updateDevAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    for (UIView *card in _devCards) {
        card.layer.borderWidth = 0.0;
        card.layer.borderColor = UIColor.clearColor.CGColor;
        card.layer.shadowOpacity = dark ? 0.0 : 0.10;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection]; // 基类刷新外观（开发者页走下方 override）
    if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    [self updateDevAppearance]; // 卡片阴影
    [_diagram setNeedsDisplay]; // 示意图（机壳外文字色）
}
- (UIView *)devSliderRow:(NSInteger)index slider:(UISlider *)slider pill:(WCPillLabel *)pill {
    NSDictionary *s = [self specs][(NSUInteger)index];
    UIColor *color = [self specColors][(NSUInteger)index];
    UIImageView *icon = [[UIImageView alloc] initWithImage:WCDevImageFromBase64([self specIcons][(NSUInteger)index])];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [NSLayoutConstraint activateConstraints:@[
        [icon.widthAnchor constraintEqualToConstant:30.0],
        [icon.heightAnchor constraintEqualToConstant:30.0]
    ]];
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = s[@"title"];
    label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    label.textColor = UIColor.labelColor;
    [label.widthAnchor constraintEqualToConstant:72.0].active = YES;
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumTrackTintColor = WCDevAccentColor(color, 1.0);
    slider.maximumTrackTintColor = WCDynamicColor([UIColor colorWithRed:0.78 green:0.82 blue:0.89 alpha:1.0],
                                                  [UIColor colorWithRed:0.24 green:0.27 blue:0.39 alpha:1.0]);
    pill.textColor = WCDevAccentColor(color, 1.0);
    pill.backgroundColor = WCDevAccentColor(color, 0.16);
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label, slider, pill]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    [row.heightAnchor constraintEqualToConstant:48.0].active = YES;
    return [self insetView:row horizontal:kWCWRowPadX vertical:0];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"开发者模式";
    // 默认原生背景：浅色原生白、深色原生黑（systemBackgroundColor），无渐变背景
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    [self updateBackgroundGradient];
    _sliders = [NSMutableArray array];
    _pills = [NSMutableArray array];
    // 示意图卡
    UIStackView *diagramCard = [self addCard];
    [self styleDevCard:diagramCard];
    UILabel *caption = [UILabel new];
    caption.text = @"安全区 · 实时预览";
    caption.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    caption.textColor = WCDynamicColor([UIColor colorWithRed:0.30 green:0.38 blue:0.50 alpha:1.0],
                                       [UIColor colorWithRed:0.71 green:0.78 blue:0.86 alpha:1.0]);
    [diagramCard addArrangedSubview:[self insetView:caption horizontal:kWCWRowPadX vertical:8.0]];
    _diagram = [WCDevDiagramView new];
    _diagram.translatesAutoresizingMaskIntoConstraints = NO;
    _diagram.backgroundColor = UIColor.clearColor;
    [_diagram.heightAnchor constraintEqualToConstant:480.0].active = YES;
    [diagramCard addArrangedSubview:_diagram];
    // 滑杆卡
    UIStackView *card = [self addCard];
    [self styleDevCard:card];
    NSArray<NSDictionary *> *specs = [self specs];
    for (NSUInteger i = 0; i < specs.count; i++) {
        NSDictionary *s = specs[i];
        WCPillLabel *pill = [self valuePillWithText:@"0%"];
        UISlider *slider = [UISlider new];
        slider.minimumValue = [s[@"min"] floatValue];
        slider.maximumValue = [s[@"max"] floatValue];
        slider.continuous = YES;
        slider.tag = (NSInteger)i;
        [slider addTarget:self action:@selector(safeChanged:) forControlEvents:UIControlEventValueChanged];
        [_sliders addObject:slider];
        [_pills addObject:pill];
        [card addArrangedSubview:[self devSliderRow:(NSInteger)i slider:slider pill:pill]];
    }
    UILabel *hint = [UILabel new];
    hint.text = @"匹配带是安全区与写入区中间剩余段（冰蓝），无独立滑杆。拉动立即生效，下一次长截图拼接即按新安全区。";
    hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    hint.textColor = WCDynamicColor([UIColor colorWithRed:0.38 green:0.45 blue:0.56 alpha:1.0],
                                    [UIColor colorWithRed:0.60 green:0.66 blue:0.76 alpha:1.0]);
    hint.numberOfLines = 0;
    [card addArrangedSubview:[self insetView:hint horizontal:kWCWRowPadX vertical:8.0]];
    UIStackView *resetCard = [self addCard];
    [self styleDevCard:resetCard];
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"恢复安全区默认" forState:UIControlStateNormal];
    [reset setTitleColor:WCDevAccentColor(WCDevRed(), 1.0) forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    [reset addTarget:self action:@selector(resetSafe) forControlEvents:UIControlEventTouchUpInside];
    [resetCard addArrangedSubview:[self insetView:reset horizontal:kWCWRowPadX vertical:8.0]];
    [self updateDevAppearance];
    [self reloadSafe];
}
- (void)updateBackgroundGradient {
    // 开发者模式不用基类渐变：隐藏渐变层，背景用默认原生白/黑
    self.backgroundGradient.hidden = YES;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
}
- (double)uiValueForSpec:(NSDictionary *)s {
    double stored = WCConfigDouble(s[@"key"], [s[@"invert"] boolValue] ? 100.0 - [s[@"def"] doubleValue] : [s[@"def"] doubleValue]);
    return [s[@"invert"] boolValue] ? 100.0 - stored : stored;
}
- (void)storeValue:(double)v forSpec:(NSDictionary *)s {
    WCConfigSetObject(s[@"key"], @([s[@"invert"] boolValue] ? 100.0 - v : v));
}
- (void)refreshDiagram {
    NSMutableArray<NSNumber *> *values = [NSMutableArray array];
    for (UISlider *slider in _sliders) [values addObject:@(roundf(slider.value))];
    _diagram.values = values;
    for (NSUInteger i = 0; i < _pills.count; i++)
        _pills[i].text = [NSString stringWithFormat:@"%.0f%%", roundf(_sliders[i].value)];
}
- (void)reloadSafe {
    NSArray<NSDictionary *> *specs = [self specs];
    for (NSUInteger i = 0; i < specs.count; i++)
        _sliders[i].value = (float)[self uiValueForSpec:specs[i]];
    [self refreshDiagram];
}
- (void)safeChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    // 边界钳制：安全区不能越过写入区（匹配带至少为 0，不崩）
    if (slider.tag == 0) v = MIN(v, roundf(_sliders[4].value));
    if (slider.tag == 4) v = MAX(v, roundf(_sliders[0].value));
    if (slider.tag == 1) v = MIN(v, roundf(_sliders[5].value));
    if (slider.tag == 5) v = MAX(v, roundf(_sliders[1].value));
    slider.value = v;
    [self storeValue:v forSpec:[self specs][(NSUInteger)slider.tag]];
    [self refreshDiagram];
}
- (void)resetSafe {
    for (NSDictionary *s in [self specs]) [self storeValue:[s[@"def"] doubleValue] forSpec:s];
    [self reloadSafe];
}
@end
