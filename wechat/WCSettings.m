#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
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
// 开发者模式卡同样无边框，updateDevAppearance 只同步阴影/光晕。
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

    UIStackView *switchCard = [self addCard];
    self.pasteboardSwitch = [UISwitch new];
    self.pasteboardSwitch.onTintColor = UIColor.systemGreenColor;
    [self.pasteboardSwitch addTarget:self action:@selector(pasteboardChanged:) forControlEvents:UIControlEventValueChanged];
    WCRowControl *pasteRow = [self rowWithIcon:@"ps_clipboard" title:@"进入键盘粘贴板"
                                         subtitle:@"保存成功后复制到系统剪贴板"
                                        accessory:self.pasteboardSwitch];
    [switchCard addArrangedSubview:pasteRow];

    UIStackView *featureCard = [self addCard];

    self.triggerRow = [self rowWithIcon:@"ps_hud" title:@"触发模式"
                                 subtitle:@"weixin://scrollshot · 按键手势"
                                accessory:nil];
    [self.triggerRow addTarget:self action:@selector(openTrigger) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.triggerRow];

    self.frameRow = [self rowWithIcon:@"ps_layers" title:@"长截图套壳"
                                subtitle:@" "
                               accessory:nil];
    [self.frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.frameRow];

    WCRowControl *tasteRow = [self rowWithIcon:@"ps_widget" title:@"口味调节"
                                      subtitle:@"震动 · 按键外观 · 显示方式" accessory:nil];
    [tasteRow addTarget:self action:@selector(openTaste) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:tasteRow];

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
    if (WCConfigInteger(@"gestureVolumeUp", 0)) [gestures addObject:@"音量+双击"];
    if (WCConfigInteger(@"gestureVolumeDown", 0)) [gestures addObject:@"音量-双击"];
    if (WCConfigInteger(@"gestureThreeFinger", 0)) [gestures addObject:@"三指双击"];
    if (WCConfigInteger(@"gestureShake", 0)) [gestures addObject:@"摇一摇"];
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
    UISwitch *_volumeUpSwitch;
    UISwitch *_volumeDownSwitch;
    UISwitch *_threeFingerSwitch;
    UISwitch *_shakeSwitch;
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

    _volumeUpSwitch = [self switchForAction:@selector(volumeUpChanged:) key:@"gestureVolumeUp"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_hud" title:@"双击音量 +"
                                              subtitle:@"连按两下音量加键开始长截图"
                                             accessory:_volumeUpSwitch]];

    _volumeDownSwitch = [self switchForAction:@selector(volumeDownChanged:) key:@"gestureVolumeDown"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_hud" title:@"双击音量 −"
                                              subtitle:@"连按两下音量减键开始长截图"
                                             accessory:_volumeDownSwitch]];

    _threeFingerSwitch = [self switchForAction:@selector(threeFingerChanged:) key:@"gestureThreeFinger"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock" title:@"三指双击屏幕"
                                              subtitle:@"三根手指连续点两下屏幕开始长截图"
                                             accessory:_threeFingerSwitch]];

    _shakeSwitch = [self switchForAction:@selector(shakeChanged:) key:@"gestureShake"];
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock" title:@"摇一摇"
                                              subtitle:@"摇动手机开始长截图"
                                             accessory:_shakeSwitch]];

}

- (void)copyURL {
    UIPasteboard.generalPasteboard.string = WCWeChatTriggerURLString;
    self.urlRow.subtitleLabel.text = @"已复制到剪贴板";
}

- (void)volumeUpChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureVolumeUp", @(sender.isOn)); WCRefreshVolumeTriggerState(); }
- (void)volumeDownChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureVolumeDown", @(sender.isOn)); WCRefreshVolumeTriggerState(); }
- (void)threeFingerChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureThreeFinger", @(sender.isOn)); }
- (void)shakeChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureShake", @(sender.isOn)); }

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
    [mockCard addArrangedSubview:self.mockupRow];

    WCRowControl *importRow = [self rowWithIcon:@"ps_folder" title:@"导入套壳素材包"
                                         subtitle:@"选择素材包 zip（204 款真机套壳）"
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
        self.mockupRow.subtitleLabel.text = @"未导入套壳素材包（点按查看说明）";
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

- (void)mockupTapped {
    if (!SSMockupPackInstalled()) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未导入套壳素材包"
                                                                         message:@"请先点下方「导入套壳素材包」选择素材包 zip（204 款真机套壳）。长截图套壳素材包-1.0.zip 由插件提供。"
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
        picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeZIP ] asCopy:YES];
    }
    if (!picker) {
        picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.zip-archive" ] inMode:UIDocumentPickerModeImport];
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
    NSString *body = success ? [NSString stringWithFormat:@"已导入 %lu 款真机套壳，可在「真机套壳」里选择。", (unsigned long)SSMockupList().count] : (message ?: @"素材包无法导入");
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
    UISlider *_cornerSlider;
    WCPillLabel *_cornerPill;
    WCPillLabel *_radiusPill, *_alphaPill, *_iconSizePill, *_textSizePill;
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
    config.background.cornerRadius = WCButtonCornerRadius(kind);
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
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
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
    CGFloat cornerPt = WCMockupCornerRadiusPt();
    _cornerSlider.value = (float)cornerPt;
    _cornerPill.text = cornerPt > 0 ? [NSString stringWithFormat:@"%.0f pt", cornerPt] : @"实测";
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

    // 按键外观
    UIStackView *buttonCard = [self addCard];
    [buttonCard addArrangedSubview:[self captionView:@"监控窗按键"]];
    _targetSeg = [self segmentedWithItems:@[@"全部", @"复制", @"保存", @"删除"] action:@selector(targetChanged:)];
    _targetSeg.selectedSegmentIndex = 0;
    [buttonCard addArrangedSubview:[self insetView:_targetSeg horizontal:kWCWRowPadX vertical:4.0]];

    _bgWell = [UIColorWell new]; _bgHexPill = [self valuePillWithText:@""];
    [_bgWell addTarget:self action:@selector(bgColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *bgAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_bgHexPill, _bgWell]];
    bgAccessory.axis = UILayoutConstraintAxisHorizontal; bgAccessory.spacing = 8.0; bgAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"背景颜色" subtitle:nil accessory:bgAccessory]];

    _textWell = [UIColorWell new]; _textHexPill = [self valuePillWithText:@""];
    [_textWell addTarget:self action:@selector(textColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *textAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_textHexPill, _textWell]];
    textAccessory.axis = UILayoutConstraintAxisHorizontal; textAccessory.spacing = 8.0; textAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"文字颜色" subtitle:nil accessory:textAccessory]];

    _iconWell = [UIColorWell new]; _iconHexPill = [self valuePillWithText:@""];
    [_iconWell addTarget:self action:@selector(iconColorChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *iconAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_iconHexPill, _iconWell]];
    iconAccessory.axis = UILayoutConstraintAxisHorizontal; iconAccessory.spacing = 8.0; iconAccessory.alignment = UIStackViewAlignmentCenter;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"图标颜色" subtitle:nil accessory:iconAccessory]];

    _radiusSlider = [self sliderMin:0 max:17 action:@selector(radiusChanged:)];
    _radiusPill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景圆弧" slider:_radiusSlider pill:_radiusPill]];
    _alphaSlider = [self sliderMin:20 max:100 action:@selector(alphaChanged:)];
    _alphaPill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景不透明度" slider:_alphaSlider pill:_alphaPill]];
    _iconSizeSlider = [self sliderMin:50 max:200 action:@selector(iconSizeChanged:)];
    _iconSizePill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"图标大小" slider:_iconSizeSlider pill:_iconSizePill]];
    _textSizeSlider = [self sliderMin:50 max:200 action:@selector(textSizeChanged:)];
    _textSizePill = [self valuePillWithText:@""];
    [buttonCard addArrangedSubview:[self sliderRow:@"文字大小" slider:_textSizeSlider pill:_textSizePill]];

    // 套壳圆角（pt 自定义，默认 36，0 = 按壳图实测）
    UIStackView *cornerCard = [self addCard];
    [cornerCard addArrangedSubview:[self captionView:@"套壳"]];
    _cornerSlider = [self sliderMin:0 max:80 action:@selector(cornerRadiusChanged:)];
    _cornerPill = [self valuePillWithText:@""];
    [cornerCard addArrangedSubview:[self sliderRow:@"套壳圆角" slider:_cornerSlider pill:_cornerPill]];

    [self refreshPreview];
}

- (void)hapticChanged:(UISegmentedControl *)seg {
    WCConfigSetObject(@"hapticLevel", @(seg.selectedSegmentIndex));
    NSInteger level = seg.selectedSegmentIndex;
    if (level >= 1 && level <= 3) {
        UIImpactFeedbackStyle style = level == 1 ? UIImpactFeedbackStyleLight :
                                      level == 2 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleHeavy;
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:style] impactOccurred];
    }
}
- (void)displayChanged:(UISegmentedControl *)seg {
    WCConfigSetObject(@"btnDisplayMode", @(seg.selectedSegmentIndex));
    [self refreshPreview];
}
- (void)targetChanged:(__unused UISegmentedControl *)seg { [self refreshPreview]; }
- (void)bgColorChanged:(UIColorWell *)well {
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnBg_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)textColorChanged:(UIColorWell *)well {
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnText_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)iconColorChanged:(UIColorWell *)well {
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnIcon_" stringByAppendingString:kind], WCHexFromColor(well.selectedColor));
    [self refreshPreview];
}
- (void)radiusChanged:(UISlider *)slider {
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnRadius_" stringByAppendingString:kind], @(slider.value));
    [self refreshPreview];
}
- (void)alphaChanged:(UISlider *)slider {
    for (NSString *kind in [self targetKinds]) WCConfigSetObject([@"btnAlpha_" stringByAppendingString:kind], @(slider.value / 100.0));
    [self refreshPreview];
}
- (void)iconSizeChanged:(UISlider *)slider {
    WCConfigSetObject(@"btnIconScale", @(slider.value / 100.0));
    [self refreshPreview];
}
- (void)textSizeChanged:(UISlider *)slider {
    WCConfigSetObject(@"btnTextScale", @(slider.value / 100.0));
    [self refreshPreview];
}
- (void)cornerRadiusChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    slider.value = v;
    WCConfigSetObject(@"cornerRadiusPt", @(v));
    _cornerPill.text = v > 0 ? [NSString stringWithFormat:@"%.0f pt", v] : @"实测";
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
    if (!WCUnzipFile(zipURL.path, tmp, &error)) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = error.localizedDescription ?: @"解压失败";
        return NO;
    }
    NSString *manifestDir = nil;
    if ([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"manifest.json"]]) {
        manifestDir = tmp;
    } else {
        for (NSString *name in [fm contentsOfDirectoryAtPath:tmp error:nil]) {
            NSString *child = [tmp stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:child isDirectory:&isDir] && isDir &&
                [fm fileExistsAtPath:[child stringByAppendingPathComponent:@"manifest.json"]]) {
                manifestDir = child;
                break;
            }
        }
    }
    if (!manifestDir) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = @"压缩包里没有找到套壳素材清单（manifest.json）";
        return NO;
    }
    NSString *dest = [support stringByAppendingPathComponent:@"Mockups"];
    [fm removeItemAtPath:dest error:nil];
    NSError *moveError = nil;
    if (![fm moveItemAtPath:manifestDir toPath:dest error:&moveError]) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = moveError.localizedDescription ?: @"写入失败";
        return NO;
    }
    [fm removeItemAtPath:tmp error:nil];
    SSMockupInvalidate();
    if (outMessage) *outMessage = nil;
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

// 机壳素材（夕熙提供新图 1320x2688，原样使用不扣图，缩至 440x896 JPEG base64 内嵌）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAYEBAUEBAYFBQUGBgYHCQ4JCQgICRINDQoOFRIWFhUSFBQXGiEcFxgfGRQUHScdHyIj"
        @"JSUlFhwpLCgkKyEkJST/2wBDAQYGBgkICREJCREkGBQYJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQk"
        @"JCQkJCQkJCT/wAARCAOAAbgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUF"
        @"BAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVW"
        @"V1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi"
        @"4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAEC"
        @"AxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVm"
        @"Z2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq"
        @"8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD6pooooAKKKKACiiqGsa7pug232jUryK2jPC7j8zn0UDlj7CgC/RXCy+O9Y1hvL8O6KwiP"
        @"/L1fZUfURjn8yPpXOa5raWQP/CVePEtj3trWQRn6bU5/M0AesXF5bWozcTxQj1kcL/Osybxh4egJD61YZHYTKf5V4LffFP4XaW5I"
        @"jvtTkH8bqBn8WOayZv2kPCVoStl4XRgOhknA/kKAPohvH/hlf+YvAf8AdVm/kKafiF4ZH/MSz9IJD/7LXzc/7U1gh/deGLAD3lc/"
        @"0qM/tWRDp4c0z/vp6APpT/hYfhr/AKCD/wDgPL/8TR/wsLw3/wA/7/8AgPL/APE181f8NXL/ANC7pn5vR/w1cv8A0Lmmf99PQB9L"
        @"f8LB8N/8/wC//gPL/wDE0f8ACwfDn/P9J/4Dy/8AxNfNX/DV6/8AQuaZ/wB9PR/w1ev/AELumf8AfT0AfSv/AAsHw5/z/v8A+A8v"
        @"/wATS/8ACf8Ahz/n+f8A8B5f/ia+af8AhrBf+hc0z/vp6X/hrBf+hc0z/vp6APpX/hYHhz/n+f8A8B5f/iaP+E/8Of8AP8//AIDy"
        @"/wDxNfNL/tU3rjNr4U0S4/2TdOjfkRj9aj/4an13t4A03/wLNAH01/wn/h3/AJ/n/wDAeX/4mj/hP/Dn/P8AP/4Dy/8AxNfM3/DU"
        @"+u/9E/03/wACzR/w1Prv/Qgab/4FmgD6Z/4T/wAO/wDP8/8A4Dy//E0f8J/4d/5/pP8AwHl/+Jr5m/4an13/AKEDTf8AwLNH/DU+"
        @"u/8AQgad/wCBZoA+mf8AhP8Aw7/z/Sf+A8v/AMTR/wAJ/wCHf+f5/wDwHl/+Jr5m/wCGp9d/6EDTv/As0f8ADVGu/wDQgad/4Fmg"
        @"D6Z/4T7w7/z/AEn/AIDy/wDxNH/Cf+Hf+f6T/wAB5f8A4mvmb/hqjXf+hA07/wACzR/w1Prv/Qgab/4FmgD6Z/4T/wAO/wDP9J/4"
        @"Dy//ABNH/Cf+Hf8An+f/AMB5f/ia+Zv+GqNd/wChA03/AMCzR/w1Prv/AEIGm/8AgWaAPpn/AIT/AMO/8/0n/gPL/wDE0f8ACf8A"
        @"h3/n+k/8B5f/AImvmb/hqfXf+hA03/wLNH/DU+vf9CBpv/gWaAPpn/hP/Dv/AD/Sf+A8v/xNH/Cf+Hf+f6T/AMB5f/ia+Zv+Gp9d"
        @"/wChA03/AMCzR/w1Rrv/AEIGm/8AgWaAPpn/AIT/AMO/8/0n/gPL/wDE0f8ACf8Ah3/n+k/8B5f/AImvmb/hqfXv+hA03/wLNH/D"
        @"VGu/9CBpv/gWaAPpn/hP/Dv/AD/Sf+A8v/xNH/CfeHf+f6T/AMB5f/ia+aU/aq1BRm68J6Jbj0+1u7fkB/WlP7WI/wChc0z/AL6k"
        @"oA+lf+E/8O/8/wBJ/wCA8v8A8TR/wsDw5/z/AEn/AIDy/wDxNfNX/DWI/wChc0z/AL6ej/hrEf8AQu6Z/wB9PQB9Kf8ACwPDn/P9"
        @"J/4DS/8AxNH/AAsLw3/z/v8A+A0v/wATXzX/AMNYD/oXdM/76ek/4awH/Qu6Z/309AH0p/wsPw131Bx/27S//E0f8LD8M99SI+sE"
        @"g/8AZa+av+Grx/0Lumfm/wDjSj9qyM9fDmmfm9AH0svxA8MMf+QvAP8AeVl/mKsw+MfD1wQI9asCT2Myj+dfMiftT2Ln974Z08j2"
        @"kcf0q5B+0l4UuiFvPC0YB6mOfP8AMUAfUNveW10N1vcRTD1jcN/Kpq+b7H4sfC/VHBeC+02Q/wAaKCB+KnNdtoevW98B/wAIt47S"
        @"du1tdyBz9NsnP5GgD1qiuIj8baxo7BPEGjlov+fmxy34lDz+RP0rqNI13Tdet/P027iuEHDBT8yH0ZTyD9aAL9FFFABRRRQAUUUU"
        @"AFFFFABRRXn/AIs8S3eu6hL4b0GYxJGdt/eocbPWND2P949unXOAC54g8dzPevo3hmJL2+U7JbgjMNsfTj7zD06Dv6V5r4s8Z+GP"
        @"AM0l5rt82v8AiAj5ozICIz6E9FH+yorjvif8ZLDwfZSeG/CDojKCk97H1c9wh7D/AGu9eEaDoPir4o6+NN0OyuNQupDucjhIlzy7"
        @"seFHuf1NAHceN/2ivEniEvbWtz9hszwILX5Fx7kcn8TXA6bb+K/Gt20Gj6dqWqTE/MtrC0hH12jj8a+qfhr+yD4b0COK+8Yzf29q"
        @"GAxtlJS1jPpjhpPqcD/Zr3nTdKsNGtEs9Nsrayto+Fht4ljRfoFAFAHw1o37LXxV1tBJPplrpit0N9dqp/75TcR+IrrrH9ibxPKo"
        @"+3+K9IgPcQRSy4/PbX2DRQB8rW/7Dv8Az8eOj/2z03/GWrQ/YdsO/je6P/cOX/45X0/RQB8w/wDDD2n/APQ7Xf8A4L1/+OUf8MPa"
        @"f/0O13/4L1/+OV9PUUAfMP8Aww9p/wD0O13/AOC9f/jlH/DD2n/9Dtd/+C9f/jlfT1FAHzD/AMMPaf8A9Dtd/wDgvX/45R/ww9p/"
        @"/Q7Xf/gvX/45X09RQB8xL+xFYr08cXg/7h6//HKf/wAMTWn/AEPN5/4L1/8Ai6+mqKAPmX/hie0/6Hq8/wDBev8A8XR/wxPaf9D1"
        @"ef8AgvX/AOLr6aooA+Zf+GJ7T/oebz/wXr/8XR/wxPaf9D1ef+C9f/i6+mqKAPmX/hie0/6Hm8/8F6//ABdH/DE9p/0PV5/4L1/+"
        @"Lr6azRmgD5l/4YntP+h6vP8AwXr/APF0f8MT2n/Q9Xn/AIL1/wDi6+ms0ZoA+Zf+GJ7T/oerz/wXr/8AF0f8MT2n/Q9Xn/gvX/4u"
        @"vprNGaAPmX/hie0/6Hq8/wDBev8A8XR/wxPaf9Dzef8AgvX/AOLr6azRQB8y/wDDE9p/0PV5/wCC9f8A4uj/AIYntP8Aoerz/wAF"
        @"6/8AxdfTVFAHzL/wxPaf9D1ef+C9f/i6P+GJrT/oebz/AMF6/wDxdfTVFAHzG37EVi3XxxeH/uHr/wDHKb/ww9p//Q7Xf/gvX/45"
        @"X09RQB8w/wDDD2n/APQ7Xf8A4L1/+OUf8MPaf/0O13/4L1/+OV9PUUAfMP8Aww9p/wD0O13/AOC9f/jlH/DD2n/9Dtd/+C9f/jlf"
        @"T1FAHzD/AMMPaf8A9Dtd/wDgvX/45SH9h6w7eN7of9w9f/jlfT9FAHytcfsO/wDPv46P/bTTf8JayL79ibxNEp+weK9JnPYTxSxZ"
        @"/LdX2BRQB8Iaz+yz8VdFQyQabaamq9TY3asf++X2k/gK4LU7XxZ4Ku1g1nTdS0uXPyrdQtHu+m4c/hX6WVW1HS7HV7R7PUbO3vba"
        @"QYeG4jEiN9VIIoA+GPA/7RHiTw5st57r7bZjg291+8XHtnkfga9y8J+OfDHj6aK60e8bw/4gA+VBJhZD6K3Rh/stTPiV+yF4Z8Qp"
        @"LfeD5f8AhH9QwWFucvaSn0x96P6rkD+7Xy34g8PeKvhbrx03XLKewuUO5GJykyg/fRhww9x09jQB95aD45mivE0fxNElpekhIrlR"
        @"iG4Pp/ssfToe3pXZ18m/C/4z2Xiqyj8N+MHVwwEcF7IctGewc919+1e5+FfEl3oOoReHddmMsUhC2N6xzu9I2Pc/3T36emQDv6KK"
        @"KACiiigAoopssiQxtJIwREBZmJwAB1NAHK+PvEk+mW0Ok6Y+NV1HKRMOsCfxSfhnA9z7V4P8YvHtv8PtCPhPRpcXsqf6bMp+YZ/g"
        @"z6nqTXdal4qSx0/WviBfgbn/AHOnRP2UZEY/Hlj9TXx/q1zqvj7xZHa2yyXl/qNyIokzzJI7Y/mfwFAGp8N/h1rvxk8WDTbEmO3T"
        @"El5euMpbR56+7Hoq9z6AEj7x8AfDzQPhtoMejaBZiGIYaaZuZbh8ffdu5/QdAAKo/CX4aad8LPB9roloEkuSPNvboDBuJiOW+g6K"
        @"OwHrmuzoAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDnvHfjrRfh14cuNf124MVtDhVROZJpD91EHdj+gBJwAa+N/Hf"
        @"7V/j3xReSrot0PDunEkJDaANMR6tKRnP+7tFav7Y/jC51b4hW/htZCLPR7ZGMY6GaUBmY/8AAdgHpz618/0AdNP8TfHNzIZJfGXi"
        @"NmJySdSm/wDiqj/4WN40/wChv8Rf+DKb/wCKrnaKAOi/4WN40/6G/wARf+DKb/4qj/hY3jT/AKG/xF/4Mpv/AIqudooA6L/hY3jT"
        @"/ob/ABF/4Mpv/iqP+FjeNP8Aob/EX/gym/8Aiq52nIu40AdJB8TPHNu4ki8Y+I1YdxqM3/xVeieBf2rfH3he8iXWbseItOBAeG7A"
        @"EoHqsoGc/wC9uFeUWdglyrFphHtGQMZzVSeLaSMg+hHerdNpXZKlrY/SrwD490X4j+G7fXtCnMlvLlXjcYkgkHVHHZh+oII4NdFX"
        @"xR+x34wudI+Isvhwyk2es27/ALs9BNEpdWH/AAEOPfI9K+16goKKKKACiiigAooooAKKKKACiiigAooooAKKKKACuc8efD/QPiPo"
        @"UmjeILNZ4Wy0Uq8S279njbsf0PQgiujooA/Ov4mfDbXPg14r/s+9Yy2smZLK9RcJcR5/RhwGXt7ggn234M+P7fx5og8I61Lm6Rf9"
        @"BmY/Nx/yzz+q17t8VvhtpvxR8IXWhXwSOfHmWd0Rk20wHysPbsR3BPtXwNp8ureAPFstjdrJZ3+nXJilXPKOjdj35GQe4oA+/vAP"
        @"iOfUbebSNUcnVdPwsjN1mj6LJ9ex9x711leK6R4qGp6Xo3j6xA82L9zqMSfxLwJB+WGH0Fe0QypPEksTh43UMrA8MDyDQA6iiigA"
        @"rkfidfyW/hv+z4GxPqky2a4PIVuXP/fII/GuurgPFjf2l4/0ixJzFZWz3Dj0Z2wP0Q/nQB4J+0x4kXTbbTvC1qwSO1hEkqj++w4/"
        @"Jf51H+xr4AXVde1LxtexB4tN/wBEsyw/5buMuw91Qgf9tPavLvjX4gbX/GupXRbKvO+3/dBwP0FfZP7PfhdfCnwj8PW3l7J7q3F9"
        @"P6s8vz8/RSo/CgD0aiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAPhb9rnQbjS/i9dahIjCDVLWC4ibHB2oI2GfU"
        @"FP1FeKV+h/xt+EFl8XfDAsjIlrqtmTLYXbDIRiPmRsc7GwM+hAPOMH4T8Z/DzxP4A1B7LxFpFzZMGISVlzFKPVHHysPoaAOcopcU"
        @"lABRS4ooASnxEBuelMpaANKAwDJlBJ24FVpyqrgZ6YGagWRxwDXQeD/AHij4gaill4e0i6vnLAPKq4ii93c/Ko+prR1LqwrHon7J"
        @"Wgz6t8YLK+RGMOl209zKwHAyhjUZ9y/6Gvu2vOfgh8HrL4ReGWtPMS61e9KyX90owGYD5UXP8C5OO5JJ74Ho1ZjCiiigAooooAKK"
        @"KKACiiigAooooAKKKKACiiigAooooAK+Rf2y/AC6brOmeOLKILHf/wCh3pUf8tlGY2PuyAj/ALZivrqvPfj94XXxZ8JfEVn5YeaC"
        @"2N7B6h4vn49yAw/GgDwT9mTxKL5b/wAMXLho72EtGp/56KP6rn8q+kPhnfPN4fOnTNmbTJmtDzzsHKH/AL5IH4V8M/BvxA+geMtO"
        @"u1bAjnQn6Zwf0Jr7W8LuNN8f6nZhsRX9qs6D1ZGx/J/0oA72iiigAry3VrwReKPF+p5/48rQIp9NsOf5tXqVeJ+I7kx6H8Q7rPJl"
        @"njB/EJ/SgD441eKTWfEyWseS9zOsS/VmA/rX6W2VrHY2cFrCoWKCNY0A7BRgfyr86vANoNT+L3hq2bBWTWLbOe4Eqk/yr9GxQAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAVFc2lvewtBcwRTxN95JEDKfqDxUtFAHNTfDPwPcPvm8HeHZG/vNpsJ"
        @"P/oNM/4VX4C/6Erw1/4LYf8A4muoooA5b/hVXgH/AKEnw1/4LYf/AImj/hVXgH/oSfDX/gth/wDia6migDlv+FVeAf8AoSfDX/gt"
        @"h/8AiaP+FVeAf+hJ8Nf+C2H/AOJrqaKAOah+GXga3ffD4N8ORsO66bCD/wCg10FraW9lCsFrBFBEv3Y40CqPwHFS0UAFFFFABRRR"
        @"QAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFR3VvHdW0tvKu6OVCjD1BGD/OpKDQB+Zun28mh+KZrJ877W5eBvqrFf6V9v6L"
        @"eibXPBmqE/8AH3a+Wxz1LQn+or46+I9qum/GLxPAnCrrFwR9DKT/AFr6q8LXO/wv4AuyeUnhjJ/4GV/rQB7dRRRQAV4L4pYjwD42"
        @"l/563kpH0M9e9GvBPFX/ACTnxb/18yf+jzQB83fBiIXPxu8Lqe2pI/5ZP9K/QwdBX57/AAN/5Lj4Y/6/v/ZWr9CB0FABRRRQAUUU"
        @"UAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFF"
        @"FFABRRRQAUUUUAFB6Gig9DQB+enxtUQ/G/xOP+ogzfmFP9a+j/CG5/ht4TlX/ljfRk+wE4/xr5y+On/JcPE//X9/7ItfR/gr/klv"
        @"h7/r8H/o5aAPehRQKKAA14J4q/5Jz4t/6+ZP/R5r3s14J4q/5Jz4t/6+ZP8A0eaAPnL4G/8AJcfDH/X9/wCytX6EDoK/Pf4G/wDJ"
        @"cfDH/X9/7K1foQOgoAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKK"
        @"KKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE/8A1/f+yLX0f4K/5Jb4e/6/B/6OWvnD46f8lw8T"
        @"/wDX9/7ItfR/gr/klvh7/r8H/o5aAPehRQKKAA14J4q/5Jz4t/6+ZP8A0ea97NeCeKv+Sc+Lf+vmT/0eaAPnL4G/8lx8Mf8AX9/7"
        @"K1foQOgr89/gb/yXHwx/1/f+ytX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp/yXDxP/1/f+yLX0f4K/5Jb4e/6/B/"
        @"6OWvnD46f8lw8T/9f3/si19H+Cv+SW+Hv+vwf+jloA96FFAooADXgnir/knPi3/r5k/9HmvezXgnir/knPi3/r5k/wDR5oA+cvgb"
        @"/wAlx8Mf9f3/ALK1foQOgr89/gb/AMlx8Mf9f3/srV+hA6CgAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooo"
        @"oAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACg9DRQehoA/Pb46f8lw8T/wDX9/7I"
        @"tfR/gr/klvh7/r8H/o5a+cPjp/yXDxP/ANf3/si19H+Cv+SW+Hv+vwf+jloA96FFAooADXgniv8A5Jx4t/6+5B/5HNe9mvBPFf8A"
        @"yTjxb/19yf8Ao80AfOXwM/5Lj4Y/6/v/AGVq/QgdBX57/Az/AJLj4Y/6/v8A2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRR"
        @"QAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ"
        @"0Afnt8dP+S4eJ/8Ar+/9kWvo7wV/yS/w8P8Ap7U/+Rlr5x+On/JcPE//AF/f+yLX0d4K/wCSYeHv+vpf/Ry0Ae9iigUUABrwTxX/"
        @"AMk48W/9fcn/AKPNe9mvBPFf/JOPFv8A19yf+jzQB85fAz/kuPhj/r+/9lav0IHQV+e/wM/5Lj4Y/wCv7/2Vq/QgdBQAUUUUAFFF"
        @"FABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABR"
        @"RRQAUUUUAFFFFABQehooPQ0Afnt8dP8AkuHif/r+/wDZFr6O8Ff8kw8Pf9fS/wDo5a+cfjp/yXDxP/1/f+yLX0d4K/5Jh4e/6+l/"
        @"9HLQB72KKBRQAGvBPFf/ACTjxb/19yf+jzXvZrwTxX/yTjxb/wBfcn/o80AfOXwM/wCS4+GP+v7/ANlav0IHQV+e/wADP+S4+GP+"
        @"v7/2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFF"
        @"FFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/wDr+/8AZFr6O8Ff8kw8Pf8AX0v/AKOWvnH46f8AJcPE"
        @"/wD1/f8Asi19HeCv+SYeHv8Ar6X/ANHLQB72KKBRQAGvBPFf/JOPFv8A19yf+jzXvZrwTxX/AMk48W/9fcn/AKPNAHzl8DP+S4+G"
        @"P+v7/wBlav0IHQV+e/wM/wCS4+GP+v7/ANlav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRR"
        @"QAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif/AK/v/ZFr6O8F"
        @"f8kw8Pf9fS/+jlr5x+On/JcPE/8A1/f+yLX0f4K/5Jf4e/6+1/8ARy0Ae9CigUUABrwTxX/yTnxZ/wBfUn/pQa97NeCeK/8AknPi"
        @"z/r6k/8ASg0AfOXwM/5Lj4Y/6/v/AGVq/QgdBX57/Az/AJLj4Y/6/v8A2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afn"
        @"t8dP+S4eJ/8Ar+/9kWvo/wAF/wDJL/D3/X2n/o9a+cPjp/yXDxP/ANf3/si19H+C/wDkl/h7/r7T/wBHrQB70KKBRQAGvBPFf/JO"
        @"fFn/AF9Sf+lBr3s14J4r/wCSc+LP+vqT/wBKDQB85fAz/kuPhj/r+/8AZWr9CB0Ffnv8DP8AkuPhj/r+/wDZWr9CB0FABRRRQAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAF"
        @"FFFABRRRQAUUUUAFB6Gig9DQB+e3x0/5Lh4n/wCv7/2Ra+j/AAX/AMkv8Pf9faf+j1r5w+On/JcPE/8A1/f+yLX0f4L/AOSX+Hv+"
        @"vtP/AEetAHvQooFFAAa8E8V/8k58Wf8AX1J/6UGvezXgniv/AJJz4s/6+pP/AEoNAHzl8DP+S4+GP+v7/wBlav0IHQV+e/wM/wCS"
        @"4+GP+v7/ANlav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAF"
        @"FFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif/AK/v/ZFr6P8ABf8AyS/w9/19p/6PWvnD46f8"
        @"lw8T/wDX9/7ItfR/gv8A5Jf4e/6+0/8AR60Ae9CigUUABrwTxX/yTnxZ/wBfUn/pQa97NeCeK/8AknPiz/r6kH/kc0AfOXwM/wCS"
        @"4+GP+v7/ANlav0IHQV+e/wADP+S4+GP+v7/2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFF"
        @"FFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/wDr+/8AZFr6"
        @"P8F/8kv8Pf8AX2n/AKPWvnD46f8AJcPE/wD1/f8Asi19H+Cz/wAWv8Pf9fa/+jloA96FFAooADXgnir/AJJz4s/6+5P/AEea97Ne"
        @"CeKv+Sc+LP8Ar7k/9HmgD5y+Bn/JcfDH/X9/7K1foQOgr89/gZ/yXHwx/wBf3/srV+hA6CgAooooAKKKKACiiigAooooAKKKKACi"
        @"iigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACg9DRQ"
        @"ehoA/Pb46f8AJcPE/wD1/f8Asi19HeC/+SX+Hv8Ar7X/ANHLXzj8dP8AkuHif/r+/wDZFr6O8F/8kv8AD3/X2v8A6OWgD3sUUCig"
        @"ANeCeKv+Sc+LP+vuT/0ea97NeCeKv+Sc+LP+vuT/ANHmgD5y+Bn/ACXHwx/1/f8AsrV+hA6Cvz3+Bn/JcfDH/X9/7K1foQOgoAKK"
        @"KKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAC"
        @"iiigAooooAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE/8A1/f+yLX0d4L/AOSX+Hv+vtf/AEctfOPx0/5Lh4n/AOv7/wBkWvo7wX/y"
        @"S/w9/wBfa/8Ao5aAPexRQKKAA14J4q/5Jz4s/wCvuT/0ea97NeCeKv8AknPiz/r7k/8AR5oA+cvgZ/yXHwx/1/f+ytX6EDoK/Pf4"
        @"Gf8AJcfDH/X9/wCytX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAK"
        @"KKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp/yXDxP/wBf3/si19HeC/8Akl/h7/r7X/0ctfOP"
        @"x0/5Lh4n/wCv7/2Ra+jvBf8AyS/w9/19r/6OWgD3sUUCigANeCeKv+Sc+LP+vuT/ANHmvezXgviv/knHiz/r6k/9HmgD5x+Bn/Jc"
        @"fDH/AF/f+ytX6EDoK/Pf4Gf8lx8M/wDX9/7I1foQOgoAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE//X9/7ItfR3gv"
        @"/kl/h7/r7X/0ctfOPx0/5Lh4n/6/v/ZFr6N8Ff8AJMvD/wD19L/6OWgD3wUUCigANeC+K/8AknHiz/r6k/8AR5r3o14L4r/5Jx4s"
        @"/wCvqT/0eaAPnH4Gf8lx8M/9f3/sjV+hA6Cvz3+Bn/JcfDP/AF/f+yNX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigA"
        @"ooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp"
        @"/wAlw8T/APX9/wCyLX0b4K/5Jl4f/wCvpf8A0ctfOXx0/wCS4eJ/+v7/ANkWvo3wV/yTLw//ANfS/wDo5aAPfBRQKKAA14L4r/5J"
        @"x4s/6+pP/R5r3o14L4r/AOSceLP+vqT/ANHmgD5x+Bn/ACXHwz/1/f8AsjV+hA6Cvz3+Bn/JcfDP/X9/7I1foQOgoAKKKKACiiig"
        @"AooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooo"
        @"oAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE/8A1/f+yLX0b4K/5Jl4f/6+l/8ARy185fHT/kuHif8A6/v/AGRa+jfBX/JMvD//AF9L"
        @"/wCjloA98FFAooADXgviv/knHiz/AK+pP/R5r3o14L4r/wCSceLP+vqT/wBHmgD5x+Bn/JcfDP8A1/f+yNX6EDoK/Pf4Gf8AJcfD"
        @"P/X9/wCyNX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiii"
        @"gAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp/yXDxP/wBf3/si19G+Cv8AkmXh/wD6+l/9HLXzl8dP+S4e"
        @"J/8Ar+/9kWvo3wV/yTLw/wD9fS/+jloA98FFAooADXgnio5+HPi0f9PUn/o8172a8E8Vf8k68W/9fcn/AKPNAHzl8DP+S4+GP+v7"
        @"/wBkav0IHQV+e/wM/wCS4+GP+v7/ANlav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif/AK/v/ZFr6O8FD/i2"
        @"Hh8/9PS/+jhXzj8dP+S4eJ/+v7/2Ra+j/BX/ACTDw/8A9fS/+jhQB70KKBRQAGvBPFX/ACTrxb/19yf+jzXvZrwTxV/yTrxb/wBf"
        @"cn/o80AfOXwM/wCS4+GP+v7/ANlav0IHQV+e/wADP+S4+GP+v7/2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFF"
        @"FFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+"
        @"S4eJ/wDr+/8AZFr6P8Ff8kw8P/8AX0v/AKOFfOHx0/5Lh4n/AOv7/wBkWvo/wV/yTDw//wBfS/8Ao4UAe9CigUUABrwTxV/yTrxb"
        @"/wBfcn/o8172a8E8Vf8AJOvFv/X3J/6PNAHzl8DP+S4+GP8Ar+/9lav0IHQV+e/wM/5Lj4Y/6/v/AGVq/QgdBQAUUUUAFFFFABRR"
        @"RQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAU"
        @"UUUAFFFFABQehooPQ0Afnt8dP+S4eJ/+v7/2Ra+j/BX/ACTDw/8A9fS/+jhXzh8dP+S4eJ/+v7/2Ra+j/BX/ACTDw/8A9fS/+jhQ"
        @"B70KKBRQAGvBPFX/ACTrxb/19yf+jzXvZrwTxV/yTrxb/wBfcn/o80AfOXwM/wCS4+GP+v7/ANlav0IHQV+e/wADP+S4+GP+v7/2"
        @"Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAB"
        @"RRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/wDr+/8AZFr6P8Ff8kw8P/8AX0v/AKOFfOHx0/5Lh4n/AOv7"
        @"/wBkWvo/wV/yS/w//wBfS/8Ao4UAe9CigUUABrwTxV/yTjxb/wBfcn/o8172a8E8Vf8AJOPFv/X3J/6PNAHzl8Df+S4+GP8Ar+/9"
        @"lav0IHQV+e/wN/5Lj4Y/6/v/AGVq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAU"
        @"UUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/+v7/2Ra+j/BX/ACTDw/8A"
        @"9fK/+j1r5w+On/JcPE//AF/f+yLX0f4K/wCSYeH/APr5X/0etAHvQooFFAAa8E8Vf8k48W/9fcn/AKPNe9mvBPFX/JOPFv8A19yf"
        @"+jzQB85fA3/kuPhj/r+/9lav0IHQV+e/wN/5Lj4Y/wCv7/2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABR"
        @"RRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP8AkuHi"
        @"f/r+/wDZFr6P8Ff8kw8P/wDXyv8A6PWvnD46f8lw8T/9f3/si19H+Cv+SYeH/wDr5X/0etAHvQooFFAAa8E8Vf8AJOPFv/X3J/6P"
        @"Ne9mvBPFX/JOPFv/AF9yf+jzQB85fA3/AJLj4Y/6/v8A2Vq/QgdBX57/AAN/5Lj4Y/6/v/ZWr9CB0FABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUU"
        @"UAFB6Gig9DQB+e3x0/5Lh4n/AOv7/wBkWvo/wV/yTDw//wBfK/8Ao9a+cPjp/wAlw8T/APX9/wCyLX0f4K/5Jh4f/wCvlf8A0etA"
        @"HvQooFFAAa8E8Vf8k48W/wDX3J/6PNe9mvA/FX/JOfFo/wCnqT/0eaAPnP4G/wDJcfDH/X9/7K1foQOgr89/gb/yXHwx/wBf3/sr"
        @"V+hA6CgAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACi"
        @"iigAooooAKKKKACiiigAooooAKKKKACg9DRQehoA/Pb46f8AJcPE/wD1/f8Asi19H+Cv+SYeH/8Ar5X/ANHrXzh8dP8AkuHif/r+"
        @"/wDZFr6O8FH/AIth4f8Ae6X/ANHrQB72KKBRQAGvA/Ff/JOvFn/X1J/6PNe+GvA/Ff8AyTrxZ/19Sf8Ao80AfOfwN/5Lj4Y/6/v/"
        @"AGVq/QgdBX57/A3/AJLj4Y/6/v8A2Vq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRR"
        @"QAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/8Ar+/9kWvo7wV/yTHw"
        @"9/19D/0cK+cfjp/yXDxP/wBf3/si19HeCv8AkmPh7/r6H/o4UAe9iigUUABrwPxX/wAk68Wf9fUn/o8174a8D8V/8k68Wf8AX1J/"
        @"6PNAHzn8Df8AkuPhj/r+/wDZWr9CB0Ffnv8AA3/kuPhj/r+/9lav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuH"
        @"if8A6/v/AGRa+jvBX/JMfD3/AF9D/wBHCvnH46f8lw8T/wDX9/7ItfR3gr/kmPh7/r6H/o4UAe9iigUUABrwPxX/AMk68Wf9fUn/"
        @"AKPNe+GvA/Ff/JOvFn/X1J/6PNAHzn8Df+S4+GP+v7/2Vq/QgdBX57/A3/kuPhj/AK/v/ZWr9CB0FABRRRQAUUUUAFFFFABRRRQA"
        @"UUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUU"
        @"AFB6Gig9DQB+e3x0/wCS4eJ/+v7/ANkWvo7wV/yTHw9/19D/ANHCvnH46f8AJcPE/wD1/f8Asi19HeCv+SY+Hv8Ar6H/AKOFAHvY"
        @"ooFFAAa8D8V/8k68Wf8AX1J/6PNe+GvA/Ff/ACTjxd/19yf+jzQB85/A3/kuPhj/AK/v/ZWr9CB0Ffnv8Df+S4+GP+v7/wBlav0I"
        @"HQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUA"
        @"FFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif/r+/9kWvo7wV/wAkx8Pf9fQ/9HCvnH46f8lw8T/9f3/si19H+Cv+"
        @"SX+Hv+vtf/R60Ae9CigUUABrwPxX/wAk48Xf9fkn/o8174a8D8V/8k48Xf8AX5J/6PNAHzn8Df8AkuPhj/r+/wDZWr9CB0Ffnv8A"
        @"A3/kuPhj/r+/9lav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUU"
        @"UAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif8A6/v/AGRa+j/BX/JL/D3/AF9r/wCj1r5w"
        @"+On/ACXDxP8A9f3/ALItfR/gr/kl/h7/AK+1/wDR60Ae9CigUUABrwPxX/yTjxd/1+Sf+jzXvhrwPxX/AMk48Xf9fkn/AKPNAHzn"
        @"8Df+S4+GP+v7/wBlav0IHQV+e/wN/wCS4+GP+v7/ANlav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAF"
        @"FFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif/AK/v"
        @"/ZFr6P8ABX/JL/D3/X2v/o9a+cPjp/yXDxP/ANf3/si19H+Cv+SX+Hv+vtf/AEetAHvQooFFAAa8D8V/8k48Xf8AX5J/6PNe+GvA"
        @"/Ff/ACTjxd/1+Sf+jzQB85/A3/kuPhj/AK/v/ZWr9CB0Ffnv8Df+S4+GP+v7/wBlav0IHQUAFFFFABRRRQAUUUUAFFFFABRRRQAU"
        @"UUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUHoaK"
        @"D0NAH57fHT/kuHif/r+/9kWvo/wV/wAkv8Pf9fa/+j1r5w+On/JcPE//AF/f+yLX0f4K/wCSX+Hv+vtf/R60Ae9CigUUABrwPxWP"
        @"+LceLf8Ar7kP/kc174a8E8V/8k48W/8AX1J/6PNAHzl8Df8AkuPhj/r+/wDZGr9CB0Ffnv8AA3/kuPhj/r+/9kav0IHQUAFFFFAB"
        @"RRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUHoaKD0NAH57fHT/kuHif8A6/v/AGRa+j/BQ/4tf4e/6+1/9HrXzh8dP+S4eJ/+v7/2Ra+kPBX/ACS7w9/1"
        @"9r/6OWgD3kUUCigANeCeK/8AknHi3/r6k/8AR5r3s14J4r/5Jx4t/wCvqT/0eaAPnL4G/wDJcfDH/X9/7I1foQOgr89/gb/yXHwx"
        @"/wBf3/sjV+hA6CgAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoooo"
        @"AKKKKACiiigAooooAKKKKACiiigAooooAKKKKACg9DRQehoA/Pb46f8AJcPE/wD1/f8Asi19IeCv+SXeHv8Ar7X/ANHLXzf8dP8A"
        @"kuHif/r+/wDZFr6Q8Ff8ku8Pf9fa/wDo5aAPeRRQKKAA14J4r/5Jx4t/6+pP/R5r3s14J4r/AOSceLf+vqT/ANHmgD5y+Bv/ACXH"
        @"wx/1/f8AsjV+hA6Cvz3+Bv8AyXHwx/1/f+yNX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooo"
        @"oAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp/yXDxP/ANf3/si19IeC"
        @"v+SXeHv+vtf/AEctfN/x0/5Lh4n/AOv7/wBkWvpDwV/yS7w9/wBfa/8Ao5aAPeRRQKKAA14J4r/5Jx4t/wCvqT/0ea97NeCeK/8A"
        @"knHi3/r6k/8AR5oA+cvgb/yXHwx/1/f+yNX6EDoK/Pf4G/8AJcfDH/X9/wCyNX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKA"
        @"CiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6Gg"
        @"D89vjp/yXDxP/wBf3/si19IeCv8Akl3h7/r7X/0ctfN/x0/5Lh4n/wCv7/2Ra+kPBX/JLvD3/X2v/o5aAPeRRQKKAA14H4r/AOSd"
        @"eLf+vqT/ANHmvfDXgfiv/knXi3/r6k/9HmgD5z+Bv/JcfDH/AF/f+yNX6EDoK/Pf4G/8lx8Mf9f3/sjV+hA6CgAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAo"
        @"oooAKKKKACg9DRQehoA/Pb46f8lw8T/9f3/si19HeCz/AMWv8Pf9fa/+jhXzj8dP+S4eJ/8Ar+/9kWvo7wX/AMkw8Pf9faf+jhQB"
        @"72KKBRQAGvA/Ff8AyTrxb/19Sf8Ao8174a8D8V/8k68W/wDX1J/6PNAHzn8Df+S4+GP+v7/2Rq/QgdBX57/A3/kuPhj/AK/v/ZGr"
        @"9CB0FABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFF"
        @"FABRRRQAUUUUAFFFFABRRRQAUUUUAFB6Gig9DQB+e3x0/wCS4eJ/+v7/ANkWvo7wX/yTDw9/19p/6OFfOPx0/wCS4eJ/+v7/ANkW"
        @"vo7wX/yTDw9/19p/6OFAHvYooFFAAa8D8V/8k68W/wDX1J/6PNe+GvA/Ff8AyTrxb/19Sf8Ao80AfOfwN/5Lj4Y/6/v/AGRq/Qgd"
        @"BX57/A3/AJLj4Y/6/v8A2Rq/QgdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAF"
        @"FFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/8Ar+/9kWvo7wX/AMkw8Pf9faf+"
        @"jhXzj8dP+S4eJ/8Ar+/9kWvo7wX/AMkw8Pf9faf+jhQB72KKBRQAGvA/Ff8AyTrxb/19Sf8Ao8174a8D8VDPw68Wn/p6k/8AR5oA"
        @"+c/gb/yXHwx/1/f+yNX6EDoK/Pf4G/8AJcfDH/X9/wCyNX6EDoKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKA"
        @"CiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKD0NFB6GgD89vjp/yXDxP/wBf"
        @"3/si19HeC/8AkmHh7/r7T/0cK+cfjp/yXDxP/wBf3/si19HeCx/xbDw//wBfaH/yMKAPexRQKKAA14L4p/5Jx4t/6+pP/R5r3o14"
        @"L4p/5Jx4t/6+pP8A0eaAPnH4G/8AJcfDH/X9/wCytX6EDoK/Pf4G/wDJcfDH/X9/7K1foQOgoAKKKKACiiigAooooAKKKKACiiig"
        @"AooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoPQ"
        @"0UHoaAPz2+On/JcPE/8A1/f+yLX0f4K/5Jh4f/6+k/8AR4r5w+On/JcPE/8A1/f+yLX0f4K/5Jh4f/6+k/8AR4oA96FFAooADXgv"
        @"in/knHi3/r6k/wDR5r3o14L4p/5Jx4t/6+pP/R5oA+cfgb/yXHwx/wBf3/srV+hA6Cvz3+Bv/JcfDH/X9/7K1foQOgoAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAo"
        @"oooAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE//X9/7ItfR/gr/kmHh/8A6+k/9HivnD46f8lw8T/9f3/si19H+Cv+SYeH/wDr6T/0"
        @"eKAPehRQKKAA14L4p/5Jx4t/6+pP/R5r3o14L4p/5Jx4t/6+pP8A0eaAPnH4G/8AJcfDH/X9/wCytX6EDoK/Pf4G/wDJcfDH/X9/"
        @"7K1foQOgoAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiig"
        @"AooooAKKKKACiiigAooooAKKKKACiiigAoPQ0UHoaAPz2+On/JcPE/8A1/f+yLX0f4K/5Jh4f/6+k/8AR4r5w+On/JcPE/8A1/f+"
        @"yLX0f4K/5Jh4f/6+k/8AR4oA96FFAooADXgvin/knHi3/r6k/wDR5r3qvnLxhd3CeGfGliH/AHUd3JhcDj9/QB4J8Df+S4+GP+v7"
        @"/wBlav0IHQV+efwXkFv8b/DDHjOpIn55H9a/QwdBQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFA"
        @"BRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABQehooPQ0Afnt8dP+S4eJ/8Ar+/9kWvo/wAF"
        @"f8kw8P8A/X0n/o8V83/GxhN8b/E56/8AEwZfyCj+lfQfgieU+BvCtqW+SW+UEY6jzx/hQB9DiiiigAr518aQnzPHtrjndLKB/wAC"
        @"D/1r6Krwnxza7fH3iGyxgX9nlfctDj+a0AfLfgG7GmfF/wANXDYCx6zbZz2BlUH+dfo0K/MzVZpNH8SxXkeQ9vOky/VSGH8q/S2z"
        @"uo720huoTujmRZFI7hhkfzoAmooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAC"
        @"iiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACg0VHczx2tvLPK22OJS7E9gBk/wAqAPzs+I9yupfGPxPMnKtrFwB9"
        @"BKR/SvpXwTDjS/Alrjl545SP+2hb+lfJ9jcvrfime/fO+5uJJ2+rMW/rX2L4NtNvirwnppH/AB52fmMPQiE/1NAHttFFFABXj/xh"
        @"gOl+L9D1gLiOaJoHPqUbI/Rz+VewVw/xj0R9X8FXE8K7p9OdbxcDkquQ4/75JP4UAfD/AMWdGOk+JruLGFWVtuP7ucj9CK+0/wBn"
        @"zxOviv4R+HrrzN89rbixn9Q8Pyc+5UKfxr5m+Mej/wBraRY67Cu4vF5UpH99B/VcflXRfsaePl0vXNS8EXsoWPUP9Lswx/5bIMOo"
        @"92QA/wDbOgD68ooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKK"
        @"KKACiiigAooooAKKKKACiiigAooooAKKKKACvPvj54oXwn8JfEV75gSae1NnB6mSX5Bj3AYn8K9Br5H/AGzPHy6jq+meB7KUMlj/"
        @"AKbehT0lYYjU+4Qlv+BigDx34UaI2s+JrOALkPKqn6Z5/QGvsP4Yxf2p431jU9uYrSBbdD6F2z/JP1r5/wDgXoY060vdfnXaLeIp"
        @"GT/z0cY/Rcn8a+ofhDpD6d4Rju5lxPqUjXbZHO08ID/wEA/jQB21FFFABTZY0mjaORQ6OCrKRkEHqKdRQB80+IPCI07UdY8E3fEM"
        @"/wC+0+RuhByYz/ND9DXzXqMeqeBfFUN/ZPJaXthcCWJx1R1bP8xyO9feXxT8FSeJ9JjvtOT/AIm+nZkt8cGVf4o/xxke4Hqa+dPi"
        @"L4Ri8caI2u2MWL+BcXkIGG44349eMGgD6S+FHxJ074peD7XXLIpHcY8q8tQcm3mA+ZfoeoPcEe9djX52fDT4j678GfFn9oWamW1k"
        @"xHe2TthLiPP6MOSrdvcEg/eHgP4gaB8RtCj1nw/eLPC2FkjbiS3fuki9j+h6jIoA6OiiigAooooAKKKKACiiigAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiue8c+PdA+HehS6z4gvVt"
        @"rdOI0HMk79kRf4mP5DqcCgCj8U/iPpvwv8IXWvX5WSUDy7S23Ya5mI+VB7dyewBr4EtP7U8eeK59Rvne7vr+4M0rY5d2boB29AOw"
        @"rZ+J3xL1z4z+KxfXaGGzizHZWKNlbeMn17seCzd/YACvUPhj4Mh8GaOviHUYv9LlX/Q4iPmJPG/H6L+dAHa+HvCXnNo/gm06Z8/U"
        @"JF6AcFz+WFH1FfRUUSQRJFEgSNFCqoGAoHAFcZ8MvCEvh/TpNR1JMatqGHlB6wp/DH9RnJ9z7V2tABRRRQAUUUUAFeXfEHwNd6dq"
        @"Enirw3AXkb5r+yQZ84d5FHdvUd+vXr6jRQB8c+PfhhY+LrF9d8MoC2C01og+aM9yo7j27V5D4e8Q+KvhZrw1LQr2axuFO11HMcyg"
        @"/ddTww9j07YNfcni/wCGTXV4+t+GJo9P1QndLCeIbo+px91vccHuO9eQ+KfC+ieJrmSw8Rae+g67/E7R4WX3I6MP9paAN/4a/td+"
        @"GPEaRWXi6MeH9R4Uz8vaSH13dY/o3A/vV7vYalZarapd6fd295bSDKTQSCRG+jAkGvgzxb8DdZ0jdcWsP2u16ia3+dMfhyPxrkNK"
        @"vPF3gi6afRNT1LS5M/M1pMyBvqAcH8aAP0qor4U0b9qr4qaKix3N9Zaqq/8AP7aKTj/eTaa6+x/bb8QRAf2h4Q0yc9/IuJIv5hqA"
        @"PryivlqD9uKLH7/wLID/ALGpD+sdTD9uHT+/gi6H/cQX/wCN0AfT9FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT"
        @"1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfM"
        @"P/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/Dc"
        @"On/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9"
        @"CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/"
        @"+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf"
        @"/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH"
        @"/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdH/DcOn/8AQk3f/gwX/wCN0AfT1FfMP/DcOn/9CTd/+DBf/jdIf24d"
        @"P7eCLo/9xBf/AI3QB9P0V8tT/txRY/ceBZCf9vUgP5R1kX37bfiCUH+z/CGmQHt59xJL/ILQB9eVXv8AUbPS7V7u/u4LS3jGXmnk"
        @"EaKPdjgCvhzWf2q/iprKNHbXtjpSt/z5Wi5A9i+41wOrX/i7xvcrPrmqalqcmflN1Mzhf90E4H4CgD6s+JP7XXhfw2ktl4SjHiHU"
        @"RlRMMraRn1LdZPovB/vV8s+JPEvir4qa8dS169mvZz8sa9I4FJ+6ijhR9OvfJrqPCPwN1vWdlxcQfZbXqZ7j5Ex7Z5P4CvYPCnhH"
        @"QvCtxHZaFYvr2u4+VljysR9QOij/AGmoA5X4e/Cmy8L2Sa94nQKAN8No4w0h7Fh2X2717x4D8FXWqX8XifxBAY9mGsbJ1x5fpIw7"
        @"H+6vbr1xjQ8KfDdobtNZ8TSpfaiDvigBzDbH15+83ueB29a72gAooooAKKKKACiiigAooooAKz9b8PaV4jtDaatYw3kPUCReVPqp"
        @"6qfcGtCigDyvUfg9qOmO0/hTXpIl6i0viWX6CQc/mD9a4zXvCutpu/4SLwKt8AObmzQSZ98x/N+Yr6HooA+P77wp4CvHKzRX+my9"
        @"0cg4/BwDWfJ8JvCN0c22uhc9A9v/AINX2Tc2NreDFzbQzj0kQN/Ose68AeE73Jn8OaSxPcWqA/oKAPkhvgfo7/6vXrI/WNxUZ+BN"
        @"gfu67p347/8ACvqx/hL4Ic5Ph20H+6XX+Rpv/CovBH/QAg/7+Sf/ABVAHyr/AMKGs/8AoOab+b/4Uf8AChbT/oOab+b/AOFfVf8A"
        @"wqPwR/0AIP8Av5J/8VR/wqTwT/0AIP8Av5J/8VQB8qf8KFtP+g5pv5v/AIUf8KFtP+g5pn5v/hX1X/wqTwT/ANACD/v5J/8AFUf8"
        @"Kk8E/wDQAg/7+Sf/ABVAHyqfgLaD/mOaZ+b/AOFH/ChLT/oOaZ+b/wCFfVX/AAqTwT/0AIP+/kn/AMVR/wAKk8E/9ACD/v5J/wDF"
        @"UAfKv/Cg7Q/8xzTfzf8AwpR8A7Q/8xzTfzf/AAr6q/4VJ4J/6AEH/fyT/wCKo/4VL4J/6AMH/fyT/wCKoA+VR8A7T/oOaZ+b/wCF"
        @"H/Cg7T/oO6Z+b/4V9Vf8Kl8E/wDQBg/7+Sf/ABVH/CpfBP8A0AYP+/kn/wAVQB8q/wDCg7T/AKDumfm/+FH/AAoK1/6Dmmfm/wDh"
        @"X1V/wqXwT/0AYP8Av5J/8VR/wqXwT/0AYP8Av5J/8VQB8q/8KCtP+g5pn5v/AIUf8KBtf+g5pn5v/hX1V/wqXwV/0AYP+/kn/wAV"
        @"R/wqbwV/0AYP+/kn/wAVQB8rf8KBtf8AoOaZ+b/4Uf8ACgLX/oO6Z+b/AOFfVP8AwqbwV/0AYP8Av5J/8VR/wqbwV/0AYP8Av5J/"
        @"8VQB8rf8KAtf+g5pn5v/AIU3/hQdr/0HNM/N/wDCvqv/AIVN4K/6AMH/AH8k/wDiqP8AhUvgn/oAQf8AfyT/AOKoA+Vf+FBWv/Qc"
        @"0z83/wAKP+FBWv8A0HNM/N/8K+qv+FS+Cf8AoAwf9/JP/iqP+FS+Cf8AoAwf9/JP/iqAPlX/AIUFa5x/bmmfm/8AhR/woK1/6Dmm"
        @"fm/+FfVX/CpfBP8A0AYP+/kn/wAVR/wqXwT/ANAGD/v5J/8AFUAfKv8AwoK1/wCg7pn5v/hR/wAKCtf+g5pn5v8A4V9Vf8Kl8E/9"
        @"AGD/AL+Sf/FUf8Kl8E/9AGD/AL+Sf/FUAfKv/CgbXOP7c0z83/wo/wCFA2v/AEHNM/N/8K+qv+FS+Cf+gDB/38k/+Ko/4VL4K/6A"
        @"MH/fyT/4qgD5W/4UDa/9B3TPzf8Awo/4UDa/9BzTPzf/AAr6p/4VL4J/6AMH/fyT/wCKo/4VL4J/6AMH/fyT/wCKoA+Vf+FA2v8A"
        @"0HNM/N/8KP8AhQNr/wBB3S/zf/Cvqr/hUvgn/oAwf9/JP/iqP+FS+Cf+gDB/38k/+KoA+Vf+FBWg665pn5v/AIUo+AtiOuvab/4/"
        @"/hX1R/wqTwR/0AIP+/kn/wAVSf8ACovBB/5gEH/fyT/4qgD5cX4FaQh/ea/YD6I5qxF8HvCVrzc+IUIHUR2/+LV9Op8JfBEZyPDt"
        @"of8AeLt/Nqv2vgDwnZEGDw5pSkdzbIT+ooA+ZbHwb8PbKQLGb7UpeyRkDP4KCa7jQvC2pEr/AMI54FFmCOLm8j8vHvuk5/IV71bW"
        @"NrZjFtbQwD0jQL/Kp6APMLD4S6lqbrN4o1x2Xva2JIH0Mjc/kB9a7/RPD2leHLX7LpVjDaRdSEHLn1Zjyx9ya0KKACiiigAooooA"
        @"KKKKAP/Z"
        );
    });
    return image;
}

// 示意图：色带/边框全部裁剪在屏幕内沿圆角矩形内，绝不遮机框黑边。
// values: [上安全区, 下安全区, 右安全区, 左安全区, 写入区上, 写入区下] %
@interface WCDevDiagramView : UIView
@property (nonatomic, copy) NSArray<NSNumber *> *values;
@end
@implementation WCDevDiagramView {
    CADisplayLink *_flowLink;
    CGFloat _flowPhase;
}
// 流体炫光流动动画：页面可见时 30fps 重绘相位，消失即停
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        if (!_flowLink) {
            _flowLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(flowTick:)];
            _flowLink.preferredFramesPerSecond = 30;
            [_flowLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
    } else {
        [_flowLink invalidate];
        _flowLink = nil;
    }
}
- (void)flowTick:(CADisplayLink *)link {
    // 连续时间取模：相位只由时钟决定，帧率波动/暂停恢复都不跳变，2.5 秒一周期无缝循环
    _flowPhase = fmod(link.timestamp / 2.5, 1.0);
    [self setNeedsDisplay];
}
- (void)dealloc { [_flowLink invalidate]; }
- (void)setValues:(NSArray<NSNumber *> *)values { _values = [values copy]; [self setNeedsDisplay]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self setNeedsDisplay];
    }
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
// 直线炫光边框：只沿直边线条流动高光，不绕圆角
- (void)strokeStraightLineFrom:(CGPoint)from to:(CGPoint)to color:(UIColor *)color ctx:(CGContextRef)ctx {
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 12.0, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextSetLineWidth(ctx, 1.8);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGMutablePathRef line = CGPathCreateMutable();
    CGPathMoveToPoint(line, NULL, from.x, from.y);
    CGPathAddLineToPoint(line, NULL, to.x, to.y);
    CGContextAddPath(ctx, line);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    CGPathRelease(line);
    CGFloat r, g, bl, a;
    [color getRed:&r green:&g blue:&bl alpha:&a];
    (void)a;
    CGFloat br = MIN(1.0, r + 0.45), bg = MIN(1.0, g + 0.45), bb2 = MIN(1.0, bl + 0.45);
    CGFloat wr = MIN(1.0, r + 0.85), wg = MIN(1.0, g + 0.85), wb = MIN(1.0, bl + 0.85);
    CGFloat comps[68];
    CGFloat locs[17];
    for (NSInteger i = 0; i < 17; i++) {
        locs[i] = i / 16.0;
        CGFloat cr, cg, cb;
        switch (i % 4) {
            case 0: cr = r; cg = g; cb = bl; break;
            case 2: cr = wr; cg = wg; cb = wb; break;
            default: cr = br; cg = bg; cb = bb2; break;
        }
        comps[i * 4] = cr; comps[i * 4 + 1] = cg; comps[i * 4 + 2] = cb; comps[i * 4 + 3] = 1.0;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, locs, 17);
    CGFloat len = hypot(to.x - from.x, to.y - from.y);
    CGFloat cycle = MAX(len, 1.0);
    CGFloat ux = len > 0 ? (to.x - from.x) / len : 1.0;
    CGFloat uy = len > 0 ? (to.y - from.y) / len : 0.0;
    CGFloat off = -cycle - _flowPhase * cycle;
    CGPoint start = CGPointMake(from.x + ux * off, from.y + uy * off);
    CGPoint end = CGPointMake(start.x + ux * cycle * 2.0, start.y + uy * cycle * 2.0);
    CGContextDrawLinearGradient(ctx, grad, start, end,
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(ctx);
}
- (void)strokeStraight:(CGRect)r color:(UIColor *)color ctx:(CGContextRef)ctx {
    CGFloat x0 = CGRectGetMinX(r), y0 = CGRectGetMinY(r);
    CGFloat x1 = CGRectGetMaxX(r), y1 = CGRectGetMaxY(r);
    [self strokeStraightLineFrom:CGPointMake(x0, y0) to:CGPointMake(x1, y0) color:color ctx:ctx];
    [self strokeStraightLineFrom:CGPointMake(x0, y1) to:CGPointMake(x1, y1) color:color ctx:ctx];
    [self strokeStraightLineFrom:CGPointMake(x0, y0) to:CGPointMake(x0, y1) color:color ctx:ctx];
    [self strokeStraightLineFrom:CGPointMake(x1, y0) to:CGPointMake(x1, y1) color:color ctx:ctx];
}
- (void)drawRect:(CGRect)rect {
    [super drawRect:rect];
    if (self.values.count < 6) return;
    CGFloat topSafe = [self.values[0] doubleValue];
    CGFloat bottomSafe = [self.values[1] doubleValue];
    CGFloat rightSafe = [self.values[2] doubleValue];
    CGFloat leftSafe = [self.values[3] doubleValue];
    CGFloat writeTop = [self.values[4] doubleValue];
    CGFloat writeBottom = [self.values[5] doubleValue];
    // 机壳图（已裁紧）占卡片宽约 62%，左右贴近放安全区文字
    CGFloat availH = CGRectGetHeight(rect) - 8.0;
    CGFloat shellW = MIN(CGRectGetWidth(rect) * 0.62, availH * 1320.0 / 2688.0);
    CGFloat shellH = shellW * 2688.0 / 1320.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    [WCDevShellImage() drawInRect:shell];
    // 屏幕内沿（新素材 1320x2688 实测：白屏 x68-1251 y60-2627，圆角约180px）
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 68.0 / 1320.0,
                               CGRectGetMinY(shell) + shellH * 60.0 / 2688.0,
                               shellW * 1184.0 / 1320.0,
                               shellH * 2568.0 / 2688.0);
    CGFloat radius = shellW * 180.0 / 1320.0;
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
    NSArray<NSString *> *notes = @[@"不匹配", @"只匹配", @"写入长图", @"只匹配", @"不匹配"];
    CGContextSaveGState(ctx);
    // 关键：一切色带/边框裁剪在屏幕内沿圆角内，不碰黑边
    CGContextAddPath(ctx, [UIBezierPath bezierPathWithRoundedRect:screen cornerRadius:radius].CGPath);
    CGContextClip(ctx);
    for (NSInteger i = 0; i < 5; i++) {
        CGFloat y0 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i] / 100.0;
        CGFloat y1 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i + 1] / 100.0;
        if (y1 - y0 < 0.5) continue;
        CGRect band = CGRectInset(CGRectMake(CGRectGetMinX(screen), y0, CGRectGetWidth(screen), y1 - y0), 1.5, 1.0);
        CGFloat tr = (i == 0) ? radius : 0;
        CGFloat br = (i == 4) ? radius : 0;
        UIBezierPath *path = [self bandPath:band topRadius:tr bottomRadius:br];
        [[colors[i] colorWithAlphaComponent:0.38] setFill];
        [path fill];
        [self strokeStraight:band color:[strokeColors[i] colorWithAlphaComponent:1.0] ctx:ctx];
    }
    // 左右安全区红色：0% 只是一条线
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 1.0, CGRectGetMinY(screen) + 1.0,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 2.0);
        [[WCDevRed() colorWithAlphaComponent:0.45] setFill];
        UIRectFill(r);
        [self strokeStraight:r color:WCDevRed() ctx:ctx];
    } else {
        CGContextSetStrokeColorWithColor(ctx, WCDevRed().CGColor);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextMoveToPoint(ctx, CGRectGetMinX(screen) + 1.5, CGRectGetMinY(screen));
        CGContextAddLineToPoint(ctx, CGRectGetMinX(screen) + 1.5, CGRectGetMaxY(screen));
        CGContextStrokePath(ctx);
    }
    if (rightSafe > 0) {
        CGFloat w = CGRectGetWidth(screen) * rightSafe / 100.0;
        CGRect r = CGRectMake(CGRectGetMaxX(screen) - w - 1.0, CGRectGetMinY(screen) + 1.0, w, CGRectGetHeight(screen) - 2.0);
        [[WCDevRed() colorWithAlphaComponent:0.45] setFill];
        UIRectFill(r);
        [self strokeStraight:r color:WCDevRed() ctx:ctx];
    } else {
        CGContextSetStrokeColorWithColor(ctx, WCDevRed().CGColor);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextMoveToPoint(ctx, CGRectGetMaxX(screen) - 1.5, CGRectGetMinY(screen));
        CGContextAddLineToPoint(ctx, CGRectGetMaxX(screen) - 1.5, CGRectGetMaxY(screen));
        CGContextStrokePath(ctx);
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
        NSString *text = [NSString stringWithFormat:@"%@%.0f-%.0f%%（%@）", names[i], boundsPct[i], boundsPct[i + 1], notes[i]];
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
@end

@implementation WCDeveloperController {
    NSMutableArray<UISlider *> *_sliders;
    NSMutableArray<WCPillLabel *> *_pills;
    WCDevDiagramView *_diagram;
    CAGradientLayer *_glowA;
    CAGradientLayer *_glowB;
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
        @"iVBORw0KGgoAAAANSUhEUgAAAPAAAADwCAYAAAA+VemSAAAABmJLR0QA/wD/AP+gvaeTAAAZl0lEQVR4nO3de5xfdX3n8dfn/Ob6m5lcSSL3AIEQohUxkExmAINSxN2KBDJJWFepbkkR267dbdFol9hWpLarreIipVa8QJIfArZuBVQMksxMwkVELiEETAiIuZDbXH4zmZnf+ewfE7pZlstczvl9zjm/z/Px4C9mvt/3TM57vuf8zg2cc84555xzzjnnnHPOOeecc84555xzzjnnnHPOOeecc84555xzzjnnnHPOOeecsyXWAdzorFINTt/Q+w6q5GxRTlBkphCeCDJFIS9QB9Qf/q9ulMP3A31An0K/QBF0nxK8IOh2FXYwpA8/09rwxCqRMOIfzY2BFzglChu6ZodB7pMCS4FpxnF2KxSCsHRjW+uELcZZKpoXOOEKm/pO0lL4JWAxEFjneY1Q4E5ywbVt8+u3WYepRF7ghFqlGszp6P0zRK5jeHc4yfoQXdW2oOFvRUStw1QSL3AC3bb+wOSqoHotwoXWWUbpvppDA8suXTT5gHWQSuEFTphCR/FYRe8F3m6dZYyeCEPev7y14WXrIJXAC5wgtz/SdVRuIPcgMMc6y3gourVGtXVxS9Nu6yxZl7QPRSrWzY9odW4g96+kvLwAgpw6KMFdNz+i1dZZss4LnBCTBvu+CDRb54hQy8SBvi9Yh8g634VOgNUbeucFAZvI3h/UUENpWdaa32gdJKuytsGkjqpKLuAmsvlvEUigX1VVXyhiksWNJlXu6Ch+QGGedY4YnV1oL15sHSKrvMDGVORPrTPETYLs/4xWfNfG0J0P9h49VMWLQM46S8zCMOR4PzccPV+BDQ3m9P1kv7wAQZDTtF1VlgpeYEMiMt86Q/nIOdYJssgLbEmZax2hbFTTemloonmBLQkzrSOUj5xgnSCLvMBGDp8bPdo6Rxkd6+eDo+cFNnLbpn1NVMYHWK+qvuMBGqxDZI0X2Eg99ROsM5Rdbd9E6whZ4wU2MhCq9XOtyi4shUdZZ8gaL7CRnHKMdYZyC3IVdcxfFl5gIxrIadYZyi0kON06Q9Z4ga2oLrSOUHYaLrCOkDVeYAOFp7QGWGSdo9wEea8/pSNaXmAD2lW8CJhqnaPshKMmHyr+rnWMLPECW1D+2DqCGangnz0GfmVMma3tLLagusE6hymR1qXN+XbrGFngK3AZFZ7SGlRvss5hTvWWb63T0b54zb0OL3AZaVff9cA7rHMkwJx8bd9fWYfIgkzvQt++sWdGlcp8RU8nlOMQJgjkVTgA7CLULRroo8uamzbHnaXQ0XuVws1xz5MqylVLWxpuiXuawsbuMyjJuw+fe58hyiSFIkoXgb4Esrk6DDel8UH0mSvw6s6+maLh7wtcyghXO4VfgxSqS8Etl51b9+uoM63t6L0G+Acq6+aFkSiJ8EdtzQ2RH1asae8/RYLwD1R1icDJI/om4XFCfhAGwa3Lm+u3R50pDpkpcGFj9xmEwV8pXMLYixIC/6ahXB/Fs4x/+IjmiwPFLwHXjHesLFO4saEmf+3vzZPieMcqtBebEV2p8AHGfohYQviBSPg/2hY0PT3eTHFKfYG/87g21PQWbxC4mmhXuHvDMLh+eWv9+tF+o6rK2s7ifwD9siCnRpgpsxTdCvKnS5vz/zaWV5Su3tB3bhCEK4H3RxhrCOWmQ435z3zkndIb4biRSXWB16zveSc57oi5JA8p/HP1EP962XkNv32zLzx8zL1YlauAM2PMlFkCj6nwjyXRu69Y0Ljrzb529YbeY4IcH0T5GHB2XJkU3UqJJcvObXw8rjnGKrUFXtvZ8z5U7gYayzRlqMizaPg4EmwTDQ+IEKrKJAI5QVXfJXA6fpwblRKwGZFfEuoOET2gSkAQTNYwnCkSnAl6KmU7kyLdoqUPtbU0/aw8841MKgu8uqO4MEB/AuSts7iK0quhvC9J73pKXYHvau+ePijBL4BjrbO4irRTqvRdbec07rQOAim7kGOVajAkwXfx8jo7b9Oh4LZCQRNxqJSqAs/pKK5U8LtZnDG9QI8vXmudAlK0C13Y0DVbg9zjQK11FueAAQnCd1mfJ07FCqyqopL7J7y8LjlqCOUb1s+6TkWB13YWr0Jotc7h3JEUOXftxuLHLTMkfhf69o09M3KhPANMss7i3OvYX63h6VY3QiR+BQ5KcgNeXpdckwcl+KLV5IlegQsbe9+tIQ+Rgj80rqKFocjC5c35TeWeOLHFWKUaEPJ1EpzRucOCQPXrq1TLvq0mthxzOotXKlTQC7Bdyr379I7ej5Z70kTuQv/Lhj1N/UF+C5X1+k2XfrtrDg3MvnTR5APlmjCRK3Cf1K/Cy+vSZ/pAXe3nyjlh4lbgQkf/LKX0JH7RhkunQQlL72hrnbClHJMlbgVWKf0DXl6XXtUEub8r12SJWoELG3su1FB+bJ3DufES9OK2hY33xj1PYlbgdeu0KgzlK9Y5nIuCIl8ux4vcElPg3TV9nxCYa53DuYjMmTzQtyLuSRKxC11Yp41aW3wOmGGdxbkI7RkM+md9eMHUrrgmSMQKrLXFP8fL67JnWrXWfSrOCcxX4MKD3dO0Kvc8aJN1Fudi0FMKdNZbPSJ3rMxX4LBKPuvldRnWmAuJ7fE7pivw3ev2TxqorXmR8j3b2TkD0i01/ce3zZtyMOqRTVfgwbraj+HldZmnTQzUXRnHyGYFXqUaqOonrOZ3rpwU/WQctxuaFXh2e38LcIrV/M6V2azZnX0Loh7UrMCBhFG+Rc65xAtEL458zKgHHIXY3ibnXCJp9Nu8WYFVfPfZVZxZUQ9oVmDxK69c5ZkW9YCWu9D1hnM7Z6Eu6gEtCzxoOLdzFiLf5quiHnAU9uHPvYrFwJCwY5+ys0vY26PsKwrFAegfhIHS8OV31Tmor4L6WpjaoExtEGZMVI6fLNRWqfWPkE3KvqiHNCuwwA71AkfmYD888ZKwdTfsPAjhv79z6/Wvli2Fw4Xe3wcvH/i/XxsIHD1ROG0GvP0YZYIf6ERH2BH1kGYFDuFJ8ec+j4sqPLcbNm2DHfsFjWDhDBV+c2D4vweeFU6cosw/CU6ZBmJ+71rqPRH1gGYFDqBTwfTNbmm2eSds2Crs7o5vDlXYvlfYvhdmTIBzT1Vm+7mDMVPVh6Ie0/AYWO4d3kTs70lOk329cN9Twq9fKe+8u7rg+48KM6cqF80Vjmr04+RRClXlvqgHNS1PoaO3XWGhZYa0UIWHtsG6Z4VSaJulKoD3nq68+0TfrR4xZcPSloZzox7W9oZ+1W+Yzp8SxQEoPCr89Bn78gIMhXDf08Kdjwn9Q9ZpUkLkf8UxrG2BJzWsRXnRNEPCHeyD724c/rAqabbshG93QlefdZLE23Ggpv77cQxsWuC2uTKgomV9l0ya7OmBb3cKr/Qkdz/1lW7h2xuTndGaoJ9ZMU9iuXDJ/JlYzzQ3fE/Q9dY5kmZ/H9y+Sejut07y1rr64LZNw3sL7rX050uaG1bHNbp5gVeJhCXJfQSI/HlBadVzCFZvEnoOWScZuZ5DcPvDw1d8uX93MJTclSIS20f25gUGWN5cv50wvBRI0SYbj1Dhrl8I+4vWSUZvXw/c+RiRXFCSAYOq2ra8uX57nJMkosAAS1ub1qnIFUAKdhrj88Cz8OJ+6xRjt2OvsP456xTm+gVZuqylMfYX9SWmwADLmvN3hWHwu0ACP3ON3469wsZfp//DoA3PCS+l+I/QOO2SILiwbWH+7nJMlqgCAyxvrV9fNcSZID+zzlJOpRDueUozsfupCj96UggTcM66zH4qVXpm24L6DeWaMHEFBrjsvIbftjXXv09gBUiMV/smx6Zt2ToVs6cbHn7BOkXZFFH99Obm/EVt5zTuLOfEid9iVnf2zQy0dCvI+dZZ4nJoSLhx3fDtfVmSr4FrFik1Oesk8RHkgZLI78f9YdUbSeQKfKTlzfXbNzc3XCDC54BM7pQ9+kL2ygvDl4A+FvkdsIkRgq58urn+vVblhRSswEda2168DNHvEcOzhayEIXxtXbrO+Y7GhDr45CLN2k0PA6ry0WUt+TXWQRK/Ah9paUv+TkQ+CmTgo55hz+8hs+UF6OqHbXutU0RKVfRjSSgvpKzAAEub8wWUv7TOEZVf/SZbS9PreeIl6wSRum5Zc+Nt1iFelboCA0wfyP81EPnTDcptKITn9liniN+zu7JxSklgk7yUv946x5FSWeBFi2QohD8k5bvSvzkgDJWsU8RvoAQvp/9K9zAs6Yq2NknUv1gqCwywfGHDY8APrHOMx/ZXUv33Z1S27039ocJdy85tfNw6xGultsAAhOHXrCOMx86Dqd+oR2xnylfgMAy+ap3h9aS6wJtbGn8OvGydY6z29lgnKJ+9vane23hpS0tdu3WI15PqAq8SCRW53zrHWAyFcKCC7rvaV0zvB1mq/HSVSCLTp7rAAAgPW0cYi+JAZd03G4bQl9KrzUR4xDrDG0l9gQXdbp1hLAaGKuf491WHEvX57SiEbLOO8EZSX2CQyF8YVQ4DQxW0/B42kNoVWBJ7d3PqCyySsatsXeKUJLn3DKS+wGg4xTrCWNRUJXabiE1NtXWCscmpTrbO8EYyUGA5yTrCWNRU4Dt4a9N6X7AkdxtLfYFVOds6w1jkayrrvUJBAPU11inGRtHEbmOpLnChoDlEL7DOMRZVAUyqoJdnT8krQXr/YF2wSjWRXUlkqJEqHdf7HuBo6xxjNbXBOkH5TG1Ib3uB487o7I/8zYJRSHWBc8gfWWcYj6MnVc5x8NsmWicYH5Uwkdtaagu8prP3LIUPWucYj5lTUr0qjcrMo1L+x0pZXGjvOdM6xmulssDr1mmVKN8gZc/0eq1jJivVaf1kdhRqq5RjJlinGDdRkW/e/Igm6mRYKgu8u654HaTz0+cjVQUwa7p1ividOn34U+gMOGvSYHGldYgjpe7XWugsLkX5rHWOqPzOsSnftRyB3zku1TtK/y/lurXtPR+2jvGqVBV4TWfPf1LV75LyXecjnTwNGmutU8RnQh3MnJqpP1KCyDfXdhSXWweBlBS4UNDc2o7evxCV7wKJOgYZr0Dg7MRe5zN+80/K3DOhAWpAv1fo7P2s9fnhxP9qK+HVKoND8LUHhL6MvRy7vmb4oe5ZfrUK6M9DyV3pr1Z5DVWVQkfvVYHqr7JcXoDqKmjO4CrcOivr5QWQ8wMNn1rb3nNtoaBl/2kTuQKv3tB7TC6Q2xR9j3WWcgkVvtku7O6yThKN6U3w8RbNyqfPIyQ/qxrSD192XsNvyzVj4n69hY6+84OAX1ZSeWH4WPiiM7JxvCgCH3hHpZUXQC8YquKXqzf0le2yy0T9igvtxcuV8D5gmnUWCydMgeaT0/+J7bmz4NhJ1inMTA+C8MdrOouLyzFZYgq8dkP3IhW9DcjwSZW39p7T0n3a5cQpSuus9OaPSJ2orlnb0XNR3BMlosCrO/tmEgR3Aym9YzQ6IvChM2FK3jrJ6B3VqFx2VmXd5/wmqkHWru7smxnnJOYFXqUa5LT0HSDl96tEp6EWlp+jqbrAo6kOlp2d3pv2YzIx0NKtcZ4rNi/wGRt7P6JIIu+1tDQpD1fMVyak4FXmE+vginNgYgU9oGDk5Pw5Hb1XxDZ6XAOPROEprdGDxeeB4yxzJFnPIVj9cHJPLx3VCMvPViZ4ed/MDpmYP7VtrkR+qY7pCqxdvcvx8r6pxlr4z/OV02ZYJ/n/zXkbXNns5R2BE8Ku3iVxDGy7C62ywnT+lKirhsvPUi48Q6kyP+gZvg3y/W9XFp+l1GbqyvT4iMrVsYwbx6AjUegoHqvoi5YZ0mhfEX7ylPDcHpv5Z05VLporHNVY8aeKRisMQ45f3toQ6ds0q6IcbDRC0YtFvbyjNSUPS89WtuyC9VuFXWU6Nj56Ipx3qh5+AIGXdwwCEb0I+FaUg5oVWJRmq7mzYPYMOG268vwe2LQNXtgnkb/tUAROmqqccxKcUpHXxkVLROaTlQIDbzecOxNEhh/JM2s6dPUrT74sbN0FLx8YvjliLIJg+DLI2TNg7jHpOhedApFv85YFPsFw7syZUAcLT1YWngwDJXhxL+zsEvYVlVd6hL5D0D80/P8AanJQVwX52uErqKY0CG+bqBw/afj2RhcDjX6bt/ynSuwLo9KuJgenTIdTpr+6DI9kOfbj2tgJkb+Iz/KkhJ+AcJUm8m3essBFw7mdsxD5Nm9WYIXdVnM7Z2Rv1AOaFTiA56zmds7I1qgHtFuBlUes5nbOyMNRD2hWYMkF91jN7ZwFDeVHUY9pVuAl8+vaUX3Wan7nyknRrc+01D8U9bh2K7CIqgQ3Wc3vXFlJ8LVVImHUw5renFYf9n4TSOit6s5FRbqD6v7vxDGyaYEvaZ3WrWikF3c7lzzhP7XNm3IwjpHNbw8PhvQL+CrssqunWvWGuAY3L3DbeU17UL5incO5mHxpcUtTbBctmRcYQAbyfwfsss7hXMR214XFv49zgkQUuG2R9KjIF6xzOBexv7ykdVp3nBMkosAAM/rrbwKetM7hXEQ2H6jJ/2PckySmwIsWyRCin7LO4Vw09FMr5slg3LMkpsAAS5sbfyrwv61zODdOP1y6sPG+ckyUqAIDhJr7r8Ah6xzOjdGA5nL/vVyTJa7Ay1rqnkfkRusczo2NfHXZ/LqyXeOfuAID1JV6Pw/81jqHc6O0u+bQobKeTUlkgQ9/9P456xzOjYaIXnvposkHyjlnIgsMsLk5f6vAJusczo3Qo08vaIjlhoU3k9gCrxIJCbgGiPwWLOciFoYi18Rxu+BbSWyBAdoWNDyqStn/qjk3GgrfWt6cN9lbTHSBAcKcfhrYb53DuTewr0bDlVaTJ77AVyxo3CXwaesczr0egT+P826jEcyffKoqhY1996O6yDqLc68SdP2S5obzRcTsvTSJX4Fh+PlZUhq6Gr9CyyXHAIH+oWV5ISUFBmhrnbAF5a+tczgHgPD5tgVNT1vHSE2BATYvzF8PlOUicefeiCD3y4v5v7HOASk5Bj5S4cHuaVoVPAYca53FVaSXZCg8q+28pj3WQSBlKzAMP0NLVJYAvdZZXMXpDUUuT0p5IYUr8KtWd/S8NyC4G7SpTFOGwNOoPK7o9kD0oCohIhOBEwTepTAXyJUpT9aVEJ7UkMdEeBHVgyIEocpEQWaq6JkCcyjbIiTdhKVLlrY2rSvPfCOT2gIDrFnf805y3CHIqbFNImwk5J+rCf/lrc73FR7snkZVcKnCCuCs2DJl26MoN5dqS3dfMW/CK2/2hbdv7JmRK8kHRfi4wvy4Aim6NQy4/IoFjb+Ka46xSnWBAX74iOaLh4o3IFwNVEU1rsA9BMH1bQvqN4z2e1VV7ugofkDRLyNyWlSZMk31WVQ+tbS1YUwvACts7GslDFcqXBxhqiFFv95Q07Dy9+ZJIl9In/oCv2pNZ/ecQIPPKyxm7LuxocAPQa5vW5gf94uoCh1aH9L7RUH+ZLxjZZv+vdCwsm2h9I13pNWdxflBqCsR/iNj370eAr0rR3jd5QsnPDPeTHHKTIFfdWd734klCT+qwmKUd47w254D7pBccEvb/PptUWda09G7QuDr+PHxaw2hfGJpS8MtUQ985/r+kwdz4R8IugQ4ZYTf9kvgrrBKbl1+Tv7FqDPFIXMFPlLhwe5pYVUwX1Rnq3A8SL2gTSAHEV4h1C2i4cNtrRO2xJ1lTWfvfxEl8g01zVT1Y8taGmN/N9b3O7pOL2kwj0BmoxwFOlGRbtC+QIIdhLqFUvhQkj5dHqlMFzhp1nQUvyTon1nnSAJFbli2MP8Z6xxpl7rzwGl2sKb+s8AvrHOYEx4PJtZfZx0jC7zAZbRingwi8sfWOaxJKFe3zZUB6xxZ4AUus6XN+XaBH1vnsCJwT1tLvtM6R1Z4gQ2oUMHPvdavWifIEi+wgQPV+XuBvdY5DOzZX9Nwv3WILPECG1gxTwYFfmado+xE7y/HC78qiRfYiIpU3HGgaLDROkPWeIGtlDT2i0eSRgkTfVliGnmBjYjoy9YZyq0U+PuuouYFNpLLBW96q1wWyZBU3M8cNy+wkT76uqwzlNtgU/6gdYas8WuhjaiqFDqLg1TOHUqDbc35WuvHsGaNr8BGDm/IlXRM+Bsvb/S8wJaU7dYRykd3WCfIIi+wJeFJ6wjlI09YJ8giL7AhVR33Y3tSQ/Rh6whZ5AU2FFRzD1CyzlEGYViSn1iHyCIvsKG2cxp3CvKAdY64CbJueWtDxV24Ug5eYGuqX7GOELdQ9H9aZ8gqPw9s7PD54I3AOdZZ4iCwaUlzvtlPIcXDV2BjIqIS8AmyeSwclkT+xMsbHy9wArQtaHhUkS9b54icyN8ub85vso6RZV7ghDj8xMp26xxREXT99P76z1nnyDovcEKsmCeD1bnSJYD5W98j8DSUPrRokQxZB8k6L3CCLJ4/YW8YciGQ2quWBH4VhlzYtnDiPusslcALnDDLWxterjk0cJ7APdZZRk34ETWHzvNzvuXjp5ESavj0Uu9/A/k8kLfO8xaKIvIXSxbUf8U/cS4vL3DC3dned+Igpb8RkSUkb48pRLRQFeY+fVlL/QvWYSqRFzgl1mzqP02GSp9EaANmGMfZiXKHVuVuXDa/7lnjLBXNC5wyq1SDMzp75ypytsKJAjNBTxRkcgiNAjVAA1DL6He9i8AhoFdhIIAeRfeDvICyTdEXQB9+ZmHj06tEwoh/NOecc84555xzzjnnnHPOOeecc84555xzzjnnnHPOOeecc84555xzzjnnnHPOOedcCv0fJZ/I8KcJ5HsAAAAASUVORK5CYII=",
        @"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",
        @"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",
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
// CGColor 是快照、不随动态色自动变：光晕在外观切换时按当前 trait 重设；卡片无边框只同步阴影
- (void)updateDevAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    for (UIView *card in _devCards) {
        card.layer.borderWidth = 0.0;
        card.layer.borderColor = UIColor.clearColor.CGColor;
        card.layer.shadowOpacity = dark ? 0.0 : 0.10;
    }
    CGFloat glowAlpha = dark ? 0.32 : 0.16;
    _glowA.colors = @[(id)[WCDevIce() colorWithAlphaComponent:glowAlpha].CGColor,
                      (id)[WCDevIce() colorWithAlphaComponent:0.0].CGColor];
    _glowB.colors = @[(id)[WCDevJade() colorWithAlphaComponent:glowAlpha].CGColor,
                      (id)[WCDevJade() colorWithAlphaComponent:0.0].CGColor];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection]; // 基类重设背景渐变
    if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    [self updateDevAppearance]; // 光晕 + 卡片阴影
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
- (CAGradientLayer *)glowLayer:(UIColor *)color {
    CAGradientLayer *layer = [CAGradientLayer layer];
    if (@available(iOS 13.0, *)) layer.type = kCAGradientLayerRadial;
    layer.colors = @[(id)[color colorWithAlphaComponent:0.32].CGColor, (id)[color colorWithAlphaComponent:0.0].CGColor];
    layer.locations = @[@0.0, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.5);
    layer.endPoint = CGPointMake(1.0, 1.0);
    return layer;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"开发者模式";
    // 跟随系统深浅模式：深色保持深蓝黑底 + 环境光晕，浅色浅蓝灰底 + 淡光晕
    self.view.backgroundColor = WCDynamicColor([UIColor colorWithRed:0.940 green:0.955 blue:0.978 alpha:1.0],
                                               [UIColor colorWithRed:0.039 green:0.047 blue:0.078 alpha:1.0]);
    [self updateBackgroundGradient];
    _glowA = [self glowLayer:WCDevIce()];
    _glowB = [self glowLayer:WCDevJade()];
    [self.view.layer insertSublayer:_glowA above:self.backgroundGradient];
    [self.view.layer insertSublayer:_glowB above:self.backgroundGradient];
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
    // 开发者模式跟随系统外观：深色保持原深蓝黑，浅色浅蓝灰
    if (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.039 green:0.047 blue:0.078 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.055 green:0.070 blue:0.125 alpha:1.0].CGColor
        ];
    } else {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.973 green:0.978 blue:0.992 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.902 green:0.929 blue:0.965 alpha:1.0].CGColor
        ];
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = CGRectGetWidth(self.view.bounds), h = CGRectGetHeight(self.view.bounds);
    _glowA.frame = CGRectMake(-w * 0.4, -h * 0.25, w * 1.1, w * 1.1);
    _glowB.frame = CGRectMake(w * 0.35, h * 0.55, w * 1.1, w * 1.1);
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
