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
static UIColor *WCDevSilver(void) { return [UIColor colorWithRed:0.88 green:0.91 blue:0.94 alpha:1.0]; }
static UIColor *WCDevIce(void) { return [UIColor colorWithRed:0.43 green:0.78 blue:1.00 alpha:1.0]; }
static UIColor *WCDevJade(void) { return [UIColor colorWithRed:0.35 green:0.86 blue:0.70 alpha:1.0]; }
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

// 机壳素材（夕熙提供，裁紧机壳 410x806 PNG base64 内嵌（白底已转透明，阴影保留半透明）（原图裁 x250-1070 y250-1862），屏幕内沿换算见 drawRect）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"iVBORw0KGgoAAAANSUhEUgAAAZoAAAMmCAYAAADMkUdEAACUmElEQVR42u2deZhcVZn/v3erras7ne6EJIQkJCSyh21cAEXFBZeRRWXUFmVVB3"
        @"8KA0MICCirQKKOKy7IuEHcRgdxwQHUUZyBQVkMSwhLJAvZe++u6qq6y++Pe86tU7dvbV1VSXf6+3meemq/VXXr3vM973veBSCEEEIIIYSQqYrG"
        @"XcD/kJBpjMddwEGK+7A6Ov8CQiaMS6HiIEUIIWSKY9IamfJizckCIZPXIqLFM82FRuNATQhp8USPQjSNhUbbgwfaVPothFAommvRkGk2SGk1HF"
        @"x6xOudKs9PdiEihLQON8IyUcXHqPK8Ox2sm+lg0Wg1Dvx6He+hFcEZba0zWk409g0hqWWc8UL/uVvhebfKNmjRTNHfpddw8kdZPU4dYsWBZvqd"
        @"A94kP8caXUPY1ycSja6huBW25SkWTTnLpdr7adFMgYFDr9FiqUeM9Aa+z95gsg+EtGgm9+/j/1v79qMsFb3KNvUKn6vtK6KzrwwyldZf9BpeU0"
        @"mMvBo/Z7Ke6HTtTG+hme7/f6O/363x+XIWi1aHFeNFbHufsHKmqtDUY5FodVgrUULi1vF+DuTT7xyY7BbjdLdoG/39E3WduWXGkXpFZ58IHNCm"
        @"+KCg1zCwG1UsllqFYaJCw8ABWjRk37WIal1vKfd4NUFxanw/haZF37cWkdGUx5qxRjMVo8+m+2LwdBcaBgM09vtr2T9eDe+px12m3t4nLJupJD"
        @"RRoqHVcWAZ4jkZAGGL2UKqzEHhiNd0AsgBKIj3W4qV5JTZn/UMLlPdx2+2ePutHij39kBsVHnemeRCuCcG8lq/R9R3KZQZQ+T5bdW4//XQ+8Nj"
        @"hRv6HnJ9RVcEw8Z4l1o1i8Wpss9U15w7WcVnKgiNVuZgqiUAAAASYsfnxUHniOdj4hJecDNDYjKmfJ6pPC63lZjkM+7pPhBO9nPIafHvrzaQ2n"
        @"tZaBqdqBSq/A9psY+d0G+tdb+mxHsLoTFE/q5O8XhebN9UxhYNwHDo+3khcarmbivUaL24EVYQhabO7xVlydQaulwAEAeQFCedG7JwnIg/Sv6p"
        @"mnKySpHxQrOSar5YvcUDyVSHQtPa39/qc3xvW4R6DRaBXsYSMGr4fhnlvXrIq6EDGAxNRDVFmAoAZinWjBQ7r4IFEv4+uTLPecrnepPdqtEm+Y"
        @"kbFhMtQni0CoKkHlCGIgwF8Qc6ADrEc1bI5PVCgiRnfwVFfGJlZoR6EwfSvT3Q2i3+fnt7/0z3xfzJHhVXq8XtVrB4pJdCU6wbeZ5Xs6hSoTHB"
        @"Dr1/dmg8QWjQHwtZMHKskZPXTJlJriQfeswt83ujxGbSCI42CQ/2KDdYJYHRqzyXEn+2FIiEsHBU11jYrIXymp3idjw0e5AHTDL0O/TQd8lPca"
        @"Gp9vmNul4oNK2l1jWIvYXRpP/Pi/AiaOL3exjvNtNrtLaGQtt0UFyzLQAYEWNDQow18vOyYmyZpbyvmlUT5f5yy1grbsR+iHoPhaYGCwYh0aj0"
        @"mB4x0GshN5ipWC7yT9dCB54uDpoO+P7dEwB0AZhz3XXX9QwODmJ0dBS5XA6O4yCTyRSnDp437lrXGxun5LYm7XRY27uHUKP7p9r3r7b9Rn9/tf"
        @"e7rjupj59G918zv4OmafA8r+TS3d2NeDyOWCwG13WRyWQwOjqKsbEx2LYNy6qsw4ZhwDAMWJaFZDKJtrY2pNNptLW14VOf+tQaAAMANgNYB+BF"
        @"ALvEeBMTAjSseFRMRQCk4JgRwlDOKnEjPC7VotQmhdhMBqExqswgjQjhUV9jRlgT6mss5XZOMWXj4mDoBLAAwBEAjr7qqqt6tm/fjl27dmFkZA"
        @"QzZ86EYRiIxWKIx+PBwZZKpRCPx3HFFVesASFk0rF69eqeFStW3Ax/HWUUQBuAecLdVfM2bNtGoVDA2NhYcMnn87BtG6Ojo7BtG7ZtwzAMdHZ2"
        @"4oADDsCNN974HQAvAPiD8GqMCCvHEWNaXIxNI2VEppxgRIkNKlhDk2LNZrIJTbk8mHosmXLvkQt0HQCOBPDmG2644RPPPfcccrkc8vk8LMtCd3"
        @"c39t9/f3z605++U7jNRsWspFccFAWU+lzzyp9qK2a6PCiquS4mu+ummmuj0QN4qoc3N/r5rXZtTfb/rxnBFK7itZBrsjFxXQgJTZdwcWXEeR2r"
        @"sn0ztC/jwtMh3WQd4nY3gO6rrrqqp7e3F0NDQ8jlcrBtG3PmzMG3vvWtNQCeAPCosICyYpvxMgLihn5flNCgBgvGbuJ/PSWFptwaS/jxtBjkdQ"
        @"D7ietesUO7lVmBJayTgnjeErOXnQBmAnglgLedf/75Pb29vYjH42hvb8crXvEKXH755XeK2cfLiqCMCOvHFmIyKg7OMeXP08V9dYYi/2zpw7VA"
        @"CGkVLiqv3b5ScVFZ4hzeCqBPnNdemW2q6z2O8jkx5VzXhdAk4K/VxsT1TABzhagtuvLKKz+8adMmDA/7kc5z5szB7bfffjuAOwFsCv0G6dLXxe"
        @"dkURohW0DpWo+O8Ws35VxrUROEPSI+e0toquXGqAdOFsXIsIx4bIb4o8eUwVxaGXJ9BUIsrrv44ovPf+655xCLxbBo0SJ8+ctfXgPfn7oBwA7x"
        @"GYNCZAbFffkHpMRBs0Rc5ov78ZtuuqnnpZdeguM4KBQKyOfzcBynxK++t9cwCNmXkeeXXJMJ3+7r64NhGPA8D67rBmst8XgcmqZFroFpmhZsd/"
        @"bs2YjFYkin0+js7MSKFSu+BeA5AC/BX4/ZAT9goB/FnLsZQmykpdMu3HUHAnjFZZdd1rNlyxYMDAzgiCOOwOc+97kbAPxUbKMTpdFq/WKybYux"
        @"yRDbhLgfFbFWa+j0Hlu/2ZtCU8mSUR/rQGmClKUIUEbs9BniD+gXz73xU5/61HcfeughzJgxA4sWLcKXvvSl2wE8KCycrLBeNig7eiaAA4Rb7Q"
        @"2XXnrpRzZv3owXX3wRQ0ND6O/vD/yxjuMEB3I8Hg8OYnkhhExucdJ1Ha7rVgxW0DQNpmnCdV04jjPuOcuysHDhQnR3d2PhwoVYvHgxVq1adReA"
        @"hwA8LAQpIyyT+cLDIi2r5QCO/tjHPtazYcMG6LqOk08+GStXrnwjgL8JkWoXr+0TH9suJs/bxDYXCqFDBddbOReb6nrcJ4UmKtkyLDLqawpip8"
        @"eFymfF7f2EyPQD2C4smZ6PfexjX3juueewePFi/Pu///ud8P2im8Rr+gFshO+bnQ/gNQBOv/zyy8964oknsG7dOuzYsQP5fOWIZNM0A3GJOlDl"
        @"jKjcjIkQ0jzRUM/B8PmoWidhyr1PjWJTz19d1wORMgwDuq6XRJ3KsaGzsxNz5sxBd3c3jjnmGHzpS1/6HIDvwXfPG8JC6RaekVliknvS6aef3t"
        @"PX14djjz0WX/ziFz8C4GdiEi3z96SrzhJWVC+K6RXhMjfl8m7CodH7pNDUYsmoi/k6/LWRtBAXF8WFuEEhILMAXHjeeeddv2nTJixduhTf+MY3"
        @"vgTgEfH6jeK2I2YA7/vMZz6z6uGHH8ZTTz2FXbt2wbbtcQeUevCpB2t4ZkMImRyusyh0XS9xpVUTqnIYhhF5/stJZ7VxobOzE4cddhhOPvlk3H"
        @"jjjecD+JXwrhwI3yUvPTNvPO+883oGBwcxc+ZMfPvb334fgOfFRFl6c+SadLdw3wHjg5DsCEsmSmz2OaGpR2RM5bkOod5ykW1E7NwFAF598cUX"
        @"f3fTpk3o6urCHXfccSuA+8Sf0Avgr2IbZ69YseK7Dz74INavX4/+/v5xB2qlg1XOYqQVIw9g0zRh23bw3sme80LIvio05awV9RyNEg95PlcSKj"
        @"nRVL0YYY+FpmlBzo2az+O6bnBffo90Oo1jjjkGy5cvx9e+9rU3AXhceFsWAjgUwDIAx3/iE5/o2bhxI0466SSsWLHiHQCehB9wIAOgMigWBVZz"
        @"c8pFp0UFCuyRdZo9ITT1LPwboWvpOkvAD03MilnAMgDXnHzyyT3z5s3DXXfd9Q0A94qdvAnAUwAOA/D/TjrppI+/8MIL2Lp167gvFo/HUSgUIk"
        @"VC13Xoul72IJWvqeQaq3W2RAhpjfDouh5YG2HrR04eKwlNJaQLLWoNJ4xlWTBNMwgYAoBEIgHLsvDqV78aDzzwwBoAX4Dv6p8F4GgAS2+++eav"
        @"/vWvf4XruvjP//zPbwGQeUFzFOvGDVk0tYrNpK74PBGh0VDMjpU1wuRFlm5og7/YNRN+WOAs+OswXfAX6PcTr1/5vve9z3v3u9/tAbgLwNkATh"
        @"WzAQA4bPXq1d7y5cs9sfM8AJ6u656maSUX9Xn5GtM0PcMwxj0HwDMMw7MsyzNNc9x2AV08xuv6rnlpzoXHU9S1rpvBfcMwPMOwSp7XNKPqdjRN"
        @"83TdFOe6EXn8+q/Rx40rsVjM0/Xxrw3/f6ZpekceeaR38803e2K8s8SE+mQA/+/KK6/0TjnlFO+Tn/ykB+AMMVYeIVxvC+EHMs1TxsyZwhXXLi"
        @"5tYpxNKFaRoYzP2r4kMFZIYBLiNQvFjoHwVx6CYhbvQvHYQgB3nXzyyd6FF17oAbhF7PBDxPuW3Xjjjd4rXvGKEhEod2JqmlYiKFJEog6KcsJU"
        @"PABNT4MlDkJTHITlrzXN8HQtJk6C6q/ft68buVBgivvC5HULrjVYkedv8XFECo5hGJ5pmiXjRnjMsSxLiIyuCI7uHXbYId6NN17vCfGYKca/0w"
        @"Dc9eEPn+WdeeZ75CTbECJyjBCYOQAOFo8dKMZbVXBUoYkpghMWnSnlOqtWo0xep1HMkpVrM5YQGksumJ199tmP7dq1C7/5zW++D7+sw0PwF/rj"
        @"AL72D//wDx/829/+FsTK53K5ihFh0uUVj8fhOE6ki0y6vmQoo/SzFoMEDHhecRcaugHTNGGaZuB6U2udqdFo1daFpo+vo9GovHBZqD1NMwo3uA"
        @"18tg547BY9UWSOjRwDZPqCTGFwXKfk/FbXal2v6JmSbjQAJWOEmsNT3q1mwHEc6LqOWCyGbHYMlmVi/vz5+PvfN94GYLUYC+cCOPTSS//lmxs3"
        @"bsScOXNw223fOBZ+aa0NQlxkbuEuAEvhBxGEo9HqqSwwqYVG3a5Zg/DMETtqvlDdl8VO7QVw6vvf//7v67qONWvWfAl+LsxfxELYa0455ZRf/u"
        @"1vf8P27duDP1b6QNvb2zE8PBws5gMoCUn2hUQLFg3lgSIPPM/zEIvF0N3djfnz52PevHmYNWsWuru70d3djXQ6jcUHHhQcZJZlIRaLlYhNIpEo"
        @"8Q9XCrek0OzJQXoyCI3bnM+n0JSl2kSuUCgEayyyppkUG9d10d/fj1wuh5GREfT392PXrl3YsWMHdu/ejeHhYWx5eVOQZ6d+lhwHMplMICDy+0"
        @"jhse08NA3QdQ2OM/57xuP+5PbUU0/Ff/zHz4+Hn5dzHPzAqPedccZpPbNm7Yfbb799sZiwDyhC0iEm6QaiWxwgQlhatmbTaqFRo8nC9+XZkYQf"
        @"cbEMfiLSTPH8BgA3vOtd77pqwYIFuO222z4CPxt3M4D1AO6cP3/+B19++eWShTk1M79cSGLpoqAePNbZ2YlFixZh+fLlOOaYY3DggQdi+fLlSC"
        @"QSQRFNGYXiR5hoGB3JjbNWVDFRo1KiFispNM0YbNWOuXvyWh3RdP+31Hvd0PcHRaZBoVFfF1VZIBaLifMZEMMJHAfI531BGhoeQF9fHzZv3owX"
        @"XngB69evx1NPPYVnnnkGu3fvrhIwJMcG/yJfpmmAafqFfEdHfWdPR0caQ0MjdwE4T7jHDgVw9Ac+8IErc7kcfv7zn79aCIstvDy6uJ+IEBl1QK"
        @"wUBt00wdFaLDJAafXlqDwZTYhNVohMv9hRN7373e8+d9myZbj11luvEVbMfwE45P3vf/+6e+65B5lMBqlUCo7jIJcrNqIzTbMke1+Kjhp2KMXg"
        @"Na85AUceeSTe8IY34FWvehXmz58PyzJQKDglJrC6LTkDcl0Xban2EktJVgeIimSLEhm6zppkkUx0oG/ketxh703gGk36fBJ5eNUwsQtPEOVkEg"
        @"Cy2WzwGukKV0OdXc+GaZpIJBIwTR2O46G3txebNm3Crl27cM899+Dxxx/H2rVrkc1mEYvFlEg4VwhXIZgs+9v1IIeFZDKObLY4tn3oQx/ED35w"
        @"11LhIjsKwGvOPPPMa2KxGO666673isn4OiFG/SgtAhxu2lZLD5xJLTTqWWCgcp5MDn5OzA6hvjqAFW9961svPvroo7Fq1arzAfxe7MDzTjrppD"
        @"v+9Kc/BbMNmcVvWRZ0XUc+ny8pD5PL5RCPx/0PEmK0dOlS9PT04O1vfzsOPvjQIPTQtu3g/clkEolEIigHLtdwZEawFBRdM0sEIywc1fpdUGjc"
        @"xgVm7/6AZqgkFWEvCU1UWLJ6TlqWFUwqS13u/kQykYyhUCjAcRxomha4zOTkMx63sHt3H9auXYvf/e53uOeee/DUU08JEUkimx0tOkH1olWTSM"
        @"RE5YExIWAuTNOfAJ9wwmvwv//78IfhVw6YBeCdH/jAB24bGhrCr3/963cDeAbF3MN8yKJRhSZs3USJjTNZzpJK1owesmii8mTSQkTeAmAtgPPf"
        @"+ta33vSmN70JK1eu/CCA/xOv+/CSJUs+vWHDBnR1daGvr0+shZT+0eGBWwpIMpnEKaecgvPOOw8nn3wyEokE+vv7kUgkAvGQi/3ywJIuMtU6UW"
        @"c7AOC5WuTMSN4vFAoUmJYLzd50R+7tNRoeR40IjQzyUV1m4caFclKpWjzyedPSg+AB9TPldkZHR5FIJJBOpxGPWxgYGMKDDz6I73znO/jlL3+J"
        @"WMwMytikUqlxJW3CvyWVSmF0dBQHHnggXnrppWvhV4CeD2DpRz/60Tv6+/vx05/+9J3wlyFeRrEVdSHCqlGFpJxlM6WEJsqaUbtaLoFfJuaSd7"
        @"zjHV9Yvnw5brnllrPgF5d7AcC1BxxwwMotW7aU/Bn+QYCShX5pycjFvXQ6jVNPPRXnnXceTjjhBMRiMYyMjPizkUQiOEikUMlF/HAVAPUx6XrT"
        @"dR12wa3rQK/FnUahqWecNfbyD2h1J2kKTSsJ1zgLr6Wq4hOuYeh5HjTdq7r+KqNgM5mM6NCZQm9vP55//nncfPNNePjhh7Fz585grJEWkfTWqJ"
        @"6bovWjo729HYODg6sArARwEoATLrzwwps3b96MX/3qV68UrjMn5DoroDTyzKniLitMVqEJu8lmCnXdT/yIEXE7I37kLPgL/xe8+93v/sYBBxyA"
        @"L3/5yx8UfsbHAXxl5syZnxgYGAj+eMPww4h9V5geWC7S+sjn80ilUnjDG96A6667Lqiwms/nUSgUAndWNpuFZcZ5trVyGBbuTHFSwLZtzJw5E2"
        @"NjY3BdF7G4iUKhUFKmIx6PwzRNjI2NBZOIcmHhnqs3NKOdKkJTboLiOH47Yk3Tglm1PA+ku1dOvMbGxoLoSLkN1u7bu5OsVCqBP/zhD1i1ahXu"
        @"v//+4P9zHCdYV5b/oyo4clmgra0No6Oj/wbgUviJ60s+9rGP/dvw8DDWrFlzKPwCwjPEgfaiGI8NMSYvEWLkhiydap0796rQhEUmbNnIJj5zxY"
        @"+zhMjsBHDcRz7ykftc18Udd9xxOfw1mbUAbpw7d+7l27dvD9ZLwhEcluX3lVAV/+CDD8bll1+OM844A47joL29HYZhIJvNBkKjaRpyuRxiVoIH"
        @"fAtJJpPo6+sL+n9YlgXDMDA4OOiHfGp+YEUikRA5BFnYth3M6mKx2DiXhoww1DQNju3t064z1R2srhHIa8PQMDw8Atd1kUz6hXxHR32/f1tbGz"
        @"zPw/DwMFKpFNrbk7BtYGRkJAhokeH3ZO+QL4yhoyONQqGAn/3sZ1i9ejWefvppxGIxjI357W06OzshJ9ozZszA0NAQPM8L0jfS6TRGRkZuBvAp"
        @"AO8BcNiZZ555/cKFC/H5z39+f/ihzrsALIYftSsTOZ8S11HdgaOEZsImdCuFRld8gCmhomNCXIbhZ6qOAUhccsklG7du3Yof//jH1wD4LfximK"
        @"sPPfTQy9atWwfTNGFZVhABIi0YvxaZC9cF4rE42tra8M53vhMrV67EsmXLSkxcGR+v63rJDLDxpRK6Lioh6zupszT5f3R1dWBoeKSkQKnjOEgm"
        @"k3AcB729vYHw5HK5YC1Oio2maVWDAVq/FtbaYICoelyq0MTjcXR3d6OzszN4rdw3cm0hm80GgjI0NIREIoEZM9qRyxUq1vIjrf7/fdeb4ziwLA"
        @"upVALPPPMsrrnmGvz85z8vsWJkXxx1ecD36PhrR3PnzsW2bdsuh5/ceQ6AE972trd95Le//e0aABejWJBYF2KShr+Gkwy50cp16GxIaMwm7uEo"
        @"kdFRLOm/H4rJmIvEj+0H8PVnnnkG//Vf/7UGfpe57QBOO+KIIy576qmnggV5KTJyBxdPEBNz9puDTCaDCy+8EDfeeC0AYPv23UilUsGCvOd5sC"
        @"wrcBvIE9Jx2C+mlWSzWaRSqcClqbrARkdz0DQNIyMjSKfTSKVSWL9+Pe6//348/PDD2LJlCzZs2BBEA8oIwLC/3P9Do8OAPVeb0uHNumbCgwN4"
        @"enCt6Z5/rWlBjtd+++2HQw45BK973etw4oknYsGCBYHV19bWBsdxkM/nkU6nkUgkUCj4KQEy14zsHVzHj4aV/89BBx2EH//4x7jzzjtx0UUXYX"
        @"h4uKS4rxQcGUFrmiY6Ojqwbds2LFy4cNWmTZueFuOo/qY3vekjtm33PPDAA38CcDf8CLRZ8CPSXoJfOWAXimvlqifKDd3W0cCCotYkoQn37A7n"
        @"yAyh2OznBfEDNwM4+x3veMc3TjrpJFxxxRX/BL8M9sjJJ5+8+Y9//OO40g1FFfcX2AqFAuKxNsyZMwdf/vKXcdpp78TQUCbIoeno6MDY2FjJQj"
        @"+AIITZX+Rv9ESjRVOLRVEoFBCPx8UgV8DY2BhyuRw6Z3YgkYjhySefxurVq/HjH/8YjuMgHo9XjMApdStNgoTNCW8HDX1+MtGG7Fi25Jt0d3Xj"
        @"/e9/P84991wsW7YMHR0pZDJ5ZDIZdHZ2IpfLYXh4GDNmzKBFs5ctmnQ6id6+PsRiMcTjcdi2jba2JAYGhvDII49gxYoVWLt2LQAEwUsyktW3ds"
        @"aC8dC2bZx00kn44x//uAD+UsXbPvGJT3x1YGAAd9555yIx/ubExF+SC1kz4coB1YIFasJoscgA/rrMbBQTMTvhRzJ0XHDBBQ/E43F8/vOffy/8"
        @"CLOBlStXbr3zzjuDqC5ZukEtxS1DDjVNw7HH/gO+9a1v4U1veqMYfHQUCgW0tbVhcHAwyOZXw5elyKihjaS1rjPA78ORzWaRzWbR3T0D6XQKQ8"
        @"PDuP76G/Av//IveOihh4L/KarLaVTlBU3zgsztqGtd1yo+39i1f7xN/P1e1dcBXnCtTmzk53vwE/wAIN2WhqZpGB4Zxl/+8hfcfffdME0TCxce"
        @"iFmzOuE4XjDx0nUdbW0pFAoUmr3pOt29uw9z586G5yHok5XJ+BOHI444DMuXH4W1a9di69atiMViwUR7xowZYiLmB0fZto2uri48++yzOO+88y"
        @"59/PHHLwaQfOSRR15YsGDBm84///xLHnjggc8qYjIPfq3ImGJiuyHzHGWutT0tNNVERt5W/YMdwmV3xeLFi4/70Y9+tAp+kcxdAM5/9NFH3wwg"
        @"yGVRu19K/77sAfHqV78aa+76ERYtWgRN07Fz5y5hSraht7cfyWTST6oUg5cUKrnm4/uxKTSttmhkpJOmaRgYGIBlWYjH43jmmfX413+9FPfcc0"
        @"8Q3qmGj3d0dASD4rj8Ja844FaeYE3m4su1fMdy1px/Grquh3gsgZgVQyabKUae6QZGRkfwh9//AZlMBgceuAQHHDAvCJ7x12uGqyYUk9YKTTqd"
        @"xs5dO4MSWHKNMp1uQ29vHw455BVYvvwo7NixA08//XQQcZvJZGAYBuLxWLAt6QH4+9//jrGxsTSANQCM559/3tA07cgNGzbIQsTyi+cVDQivyW"
        @"hlxGdCA2YjQhPVLVO9yMc7hAUj6++MAlhw2mmn3Xb44YfjT3/609cB/C+AA4844oj/2Lp1K1zXDco6FAqFwNfsC44OXddw+OFH4ic/+Snmzp2H"
        @"RCIhsnDjwi3j+6KlYKkJmWpNtEwmA9PkidZKbNsOLEf5X3Z1dWDjxi245tNX4e6778bw8HDgGlVb7+ZyuWABNFzWx7dWahG6qb3/5G9Uo7TlbU"
        @"3zXb+u5yBf8CuNaNBhWYZfxgQOTNPCI395GLt39eLY447BzJkzMTwyCEM3kUqlKlYVJq0XmkKhgK7umYE7uaOjA9lsFn19/Zg1axZ27NiJQw89"
        @"GEuXLsPTTz+NTZs2Qdd1xONxsWZZKGnulkgkMDo6iqVLl57Q19f3PfgVV4y3ve1tpx511FFnPvbYY98S43BGWDNOhNVSbm0gtLi4Z4RGC324Eb"
        @"ovkzPzwqLZDL+M9csrV658KZPJ4LbbbrsYfkXSFz72sY9t/6//+q+gHaptu9A0HfF4Avl8AbpuwDBMuC5w7LHH4vvfuxOLFy8pyeQvrrvoJffV"
        @"hCt1NizXbEijJ1rURTh43QLiiRg8zwU0D7quIZ6I4Zxzz8H99/8XxsaywUTJcWy4rlOzRTAd3J6VfqJ/XLv+vlUmo65rw1PKWMXjFtauXYvBwX"
        @"68453vRCzm1wK0nQJ0jcEAe3cioaNQsKFpOgzdDG7HYwkUCjY6OzsxMpzBwoWLcNJJr8dvf/tf2N3bCw16cK6EPT6u66Kvrw+XXnrpJx966KFL"
        @"Acz9y1/+4i1evHj5unXrdAC/ER+fEieT6olSLRc3ZDSoz9WlsMYER5awlIfrm8n7Bvy+MkPwu75tA/De7u7ud//sZz/7DvyEzN8BuHR4ePgtu3"
        @"fvVgIAtGDhq62tDXbBheO4WLJ4CT73uc/joIMOEvHn9DFP5hmdZZlBiG06nYbnebj99m/jzju/H/ikSVMkKfLa81yx4O+hv78flmXi2GOPhWHo"
        @"YjbMydZkZnh4BLFYDLGYCc8D3vCGN+Dee+/F4NAgAA+WFROCg2DsTKfTyOfzeOmllzAyMrINwH0ArNNOO+30gw8++JWPP/74L8UBki3ju3UjrB"
        @"cv9Nr6BLUFo004xFl+6XYA9hVXXHGnsCR+DL8igPPe97571XPPPVeiyrIQpnS/uK6LRDyBiy66CG9725sxe/askqqmZHIiZ1uO48A0DWzfvh1f"
        @"+9rXsGvXLu6cPUgqlcKmTZtw++23Y8uWLUGUE5ncxGIxkQPoor29Hccf/0pcffXVQZNFNWpQrrfJQJpt27bhPe95zzfF+Pu/t9xyy1e2bdsGAD"
        @"3wlzC8CCMhPKaXW4evy284UaHRy7xffVy6zsbgl0AYBHD6k08+iZ///OdrhJr+HcDVf/jDH4SJHx/XkTKRSCCX8/Mtzj77bJx33nkYHc3Btp2S"
        @"BE4yOZFrNH6l2jH85je/wbp164L8DtJaZLUA6SZet24d7r333mC9jExuEokEPM9DJpOBpmnYtasfF174EZx11lklywFSlKTQJBIJaJqGX/7ylw"
        @"DwMfj5iQ8vX74c55577sfhL2fEQ2N3paCuhqh3A1oVkVEDAeRtC35y5sjKlSt/PHPmTAD4JUSts1NOecu1vb39QT0mqcYy10WG8x133HG48sor"
        @"0d6eRKFQwNDQEGdkU2RGJkudDAwM4K677grM/HKVrUnzkOePnJR5nocf/vCHGBgY4P6fAoyOjgZjo6wgUCh4uP7663H44YeXTBZkvxvpQZB1Bs"
        @"8888ybhaisveWWW24QEZ4Xw8+h0UNjtl5hjJ+wdtTzYq3GbYStmnYAfQCWr127FnfeeecaITLrAbzzwQcfDGZc0gyUKi5PjLlz5+Liiy/GokXz"
        @"kcnkhc8yxsX8KYBlWUF289atW/HYY48FJwcHutYjIzjVff2Xv/wFW7ZsYQ7ZFDl/bNsOxsREIoGRkREsXLg/rr766kBY5H8tx1BZrsk0TfzmN7"
        @"8B/IKbWwE8f8ghh+Cf/umfzocfDayX0YGwe6xc5Zea3GeNus6ixEX9UuqX/XhXVxfghzIPAMD5559/VyYzBssySrLApYBIN9oZZ5yB008/HX19"
        @"QyXuGFaenfzImZhh6Hj00UdLqmeTPfcfqPXRXNfFY489Ro/AFEDW/ZMhzCMjI5gxox3bt+/GmWe+B+9617sQi8WCc0ptHS8jbkdHR3HOOefcAb"
        @"86y+bPf/7zt4oine+I8FZFucyqiUlVsalXaPQKHxBO0pT3BwHM/sAHPtBzyCGHAH4E2pMADv3pT38a7BzP8wKBkea+ruuYN28ezjnnHMRisSA3"
        @"BgCGh4dp0UwBCoWCqDkHPPbYYwB8t6isykxaSzweL/HlS2vyr3/9a8lsmExOhoeHkUwmgzp//m0bbW1tyGTGcNlll2HmTD8PR6Z2yP9ZVlOJx+"
        @"O4++67Ab9y/gsAnu3q6sJVV131nQo6MJFllaYIjYfxdW8AP4TZEs9bQjU9+JUA5Ie/dXh4GNdcc83N8EOc+2+66ab/GxoaEjOuYhkFaebLuj/n"
        @"nnsujjjiCOTzfq0mz/MwODiIWbO6mWw2BZADWy5XCNYJdF1HKpXizqljH050UiUDaaQLTbpWBgcHI8v8kMmF/M9kOS7XdQM3qOM4OOKII/DBD3"
        @"4QlmWVdAKVXh8ZTJXJZHDjjTf+H4DdADI/+tGP1vz1r38FgMOEDsTEmN2u3K+mEW5IH5pm0URFITgo5szILm4a/MWnGIDcTTfd9E3hNlsHvwTC"
        @"vAceeECcRKVJlHIH5XI5LFmyBKeddhpSqUSwE03TRDKZRC6XD/pukMmLnGE5joPBwcHgP65WMJMoZ3Cow6Ns8lfTCSsKj8okZmnlyN5MZOofG2"
        @"eeeSb222+/YDLieR5isVhQ9Vyef7/73e8Av3rzowBeEK7TdwJIwE+sT4ux3EGxmovqpZr4ONDAezVF1aRvT/altuCHNrsAuh999FEsW7YM8EtT"
        @"bwfw5j/96U8l9atc1w38jHKHnXbaaTjmmGOCmZl0sckoDF3XeaRNgRNBzso9zwvCbfP5PNdq6tiH8tiXdeNkP6ZaLUpZXh7wIwGlD59MbfL5PF"
        @"7zmtfgLW95S0lOTbgdved5EIFXJ8HPX9y8YMECfOQjH/k4/BYujhAatYqzUYdeNM11VvZYFhdXER0LxbbNb85ms7jmmmuuF/dx4403fl+W8rdt"
        @"t2T2JUWlvb0d7373u+E4Dvr7B4NCjPl8PjhB2B1w8iMPdMuyMH/+/JKTgcEctVkkqmCrlatrWeMKv0ZGAe6///6B6JOpfX65rovzzjsP6XQ6qO"
        @"Uou3Oqlq9t27j++uvvgt+6ZfBrX/vamueffx4ADkWxOWVWjN+W4q2qpB81aUi94c1RUQlWyLKxFPMrd/PNN98u3GbPwW8VkL733nuDGa4/w/It"
        @"GBmR5Lou3vCGN+CYY44Jesuk021BpJk82biYPDUGSjkxOPTQQwN3TbFIKql3YJGRfLUc/3Ifq24z+V+QqY+cOBx//PF47WtfG6zRSCtWNo50XR"
        @"exWAy//vWvAT9ZcyOAteLcPAHAfLHJHHyXWQp+9YCwoIRDnFUd0Vph0cj3ShcZhMho8F1oBoDZzzzzDObPnw/47Zu3Alj+yCOPjKsAoLoINE3D"
        @"KaecgmQyGSh0Pl9ALpcrKZxJH/PkR1bezuVyOPzwwwMrlBGDtbvNyglNre+Xbcvl+03TxPLly3n+7ENik8vl8E//9E+B5SL/a7nmLcdZEfl5KP"
        @"z18oGFCxfiX/7lX84C8Ar4dSmlZRNHMfirFveY3iyLphxyXcZUvlwGfnuAIwYHB7Fq1aq74PebcQB8uFAolJTAyOUKJe4U2ZJWtjjVNA2jo6NK"
        @"Zmwh8FeTyT8Dl61oDz30UJx44oklJwOp3TJUJ2N1zQiFv94/13J43etehyOOOIIlnPYB5ARibGwMr3/96zFv3rxx1qz634vJxblijN62dOlSvP"
        @"jiiwCwDMAc+CHQjmI41Os60xoRmkpKZouLXKspCPOrDcAycYI8Dr8vwszzzjuvR4a2+rPd4sxXWjkHH3wwli1bhnw+H/SZMU0z6Hc+NjbGxL8p"
        @"gox60TQN++8/FyeeeKLIodG4c+oUi7CVUo/Yy9c7joMTTzwRs2fPputyypu7fjCV36K7CwcccAAOOeQwtLe3lw7QocKb73vf+3rgt3X++9VXX/"
        @"3d3bt3A35AQLe4lsZDvFnGSbUoglqOZktRQGliLAXw5IoVKz4nFHYnfH9f/P777w+SiPx6Zv4bUqk0/ONex6mnnh5ElmkwkM/ZMAwTuVweY2M5"
        @"JBJJGIYJ2+Zi8iQ42lGpM2TMSsCxPRTyDlwH6PnAWVh84EGIWYmSw09t213vLH+f38NKd9iwVRMVfaaui8mETTmrXbBgAS666CKmBuwjmEYMgI"
        @"7BgWHEYjG8591nYnh4FIAOw/ANEsfxguPBtm385S9/kW8fA/DsnDlzcNFFF50jRCYNYCH8xPoEivk0rnLCyjQW+bi8LttCoBmuM10on4di7ZwC"
        @"gPb+/n7Mnj0b8KsDDAM4amRkRDXhArLZbJDIt2SJ39CMrrGpj0w2A4CBgSEsW3YQbrjhBuQLeSSTSSSTbcGsW1o/8Xg8EB0ZAq9ewjP76XyRLT"
        @"RkpXM1rFX67k3TDCplr169OlgkZi+afWQi4mr++eIBBx10ELpmzhoXbKO6XkX5mWPgR5j1d3R0QCTPd8APFJgpRCZqrJeeKzPCEGkoGKBaUTUI"
        @"obFRDALIAVja29uLG264YQ382mYZAG+X1QBUc1768E3TxJIlS3DYYYchn89TaPYBcrkc2triwfra2Fge73rXu3DO2ecgm80GYZi+VZsK3mPbNt"
        @"rb24P8EVVcwrP96XyZObMbiUQKnqdhbCwfeAUAHYWCg1QqDdt2kc3m8LGPXYjTTjsDum5C102Gl+8j1q6u67AsC5lMHkcccQSWLFlScq6oa3QA"
        @"0NfXB/iJmsMAdsyePRvCfTZLWDX7C9ExQ1ohW79YYpyv2VBpRtSZTNCUfhRLCM1hYhDZKkw0rFix4hPy4JZhd6raOo6DI488ErNnd5fMhMnUxZ"
        @"9V+1VkY7FYUPrkK1/5Ct75zncGJ0o8Hg+qBciEwuHh4UiX0HRxmdVCf38/xsbGkEqlSupcyfXLTCYDy7Lwpje9Cddddx1s2w6sIDL1cRwnsP5t"
        @"28a8eXNx+OGHl6zjqVUh5HGxcuWKT4rJf//cuXOlRdMprJlZKParkQLjKoZHVGhzU6LOaql3YyoqVwBwpEgI2y1+EF544YXgRFBDLqXaOo6Do4"
        @"8+OnLmSqYmbW1t2LZtG1KpFEZHR9Hd3Q1N05BMJvDVr34V//iP/4jZs2cHNblk/5pK9dBkeHuUW226XWKxGAzDr36udjOVFiQAfPKTn8TnP/95"
        @"zJ49O3gsl8uxqOY+IjTxeDyI4tU04MgjjwzOkzDyPxdjsQYgs2LFim94nofPfvazPUJcZgixaRf3DWWsl62eXWXsr9o2oBahqdbKU0exvpmlfP"
        @"gC0eRsl3CdzdmyZUswM5UuEXlbzsKOPPJIZLO5IMmITG1s20YqlSqZTMRiMezYsRMHLlqINWvW4JxzzkFXV1ewtuA4DgqFQkk9NPmcfF7enu6u"
        @"M3XClkqlgjwl13XR2dmJ66+/Hp/4xCdw5JGHY3BwEI7jIJVKMYdmH0Ku1em6jlyugMMOO6wkTy1q0r5p0yYIN9kYgJfb2trk2o0sjDwXfhRaGv"
        @"56jamIi6d4sCK/UviBRlYD5cbUUgXSmrEuu+yyHiEUg/Ajzo7Yvn17cBKo5pzstTBr1iwsXrxY9C/xqznrGhcspzJjY2OYPbsLg4MjiMfjGB4e"
        @"RiqVwowZM7BzZx9mdLbjxhs/i3/6p/fj61//On784x9jeHgY8Xg8mHVLUQkvbrI6RGnzOCnM8+fPx3ve8x68973vDfKW+voGkEgkkM1mkUqlAs"
        @"tRA9dBpzKGYSCXywXWi+d5WLJkCWbNmgU53obPRwDYunUrACyGv7TRO2PGDPT39wPFwK658NdwRsSYPiau1bFfU8RGda+hmUKDkNDII9YBkOjv"
        @"78ecOXMgvpwNYKGs3qv2nlEry3Z2dqKrqytwiTiOA50Z5FMav4KDG7hrurq6YNt2UM9OFks94ogj8NWvfhUXX3wx/ud//gcPPvggnnzySWzfvj"
        @"0ojS4tGSk0coIynTFNEx0dHZgzZw6WLVuGE044Aa973euwdOlSJJNJDA0NBVFmhUIBnZ2d2LlzJ7q7u/2+T/RQT/n/P5PJIJFIBFUfuru70dnZ"
        @"GQiNrPht23ZwvoixeC78UjQZ6doWmpAQ7rM0/EoBCcVbFRYWLWTZRApOM0ZxR/kAWYwt3tvbizvuuGMN/HjsYQBHDw0NBTNV6VNUZ6myB7YUGU"
        @"ad7RtCk8v5rlDDMEp60shIQ9d1g2Z3S5YswZIlS3DWWWfBdV3s3r07ECYZjSbfzzJEQNfMWYjH40in00ilUjBNE57nIZ/PY3hoFIZhwXNlvgWQ"
        @"GR1Duq0DuTGZiUCmMnLZwbbtIDfRMAwceuihePbZZwO3mqwnKT0BIpXgGAD3ARiYPXs21q5dq7rD4vDXaYYUi2YgZNmYKObTVBbEZvxWxZqxxd"
        @"GbFi4NT7F2ZgGlFXvDJRI6OzuDon8MBpiehLPe999//5L1mXDuzHSvmZYbK5REbUqrj+fP9DlfpNtMpozE43HMmDFj3Ouk0PgTERsAFgjRyCuB"
        @"IRqKtc4SwqKRVk1cvL5mgWmm0MjtaPCb58QAzBEi0i++mH7zzTefc+WVV5ZYMPLH+49pmDt3btC2tN4yG2SKniiuBng6IP9vT4Pnwa8Y4ekYy+"
        @"aLUWaaCU0vTdj0Z+bTl1gsXhIk4Q8mOnS9VtciBWmqWzRy6UGOrclkDHPmzBmX3Cw9AfKYuO66z5z1mc9cdx6A0VDLCE0IS1q40DLw19rH4Keu"
        @"5Oo1h5tlO0uLpiCO3Lnih/WLL6Xt3Lkz0lJRk4nmzp0Lw9CCEujMo5keM7LwffUxx3GC3A/btlEoFJDP5wNXmhrqPB0vmUwmKD4rK53LNU5GbU"
        @"4/i8afoPtjqbRgVE+Sem6JJE0AyF911VVrPM/DqlWresQYLrskd4iLXK9JorQszR61aMLsJ378qBAab9euXSUviGox6xf6K5Yt0XUdjssZ13Rw"
        @"lUU185JugEpM9zUauaYpxUXWRZOXavuPTH3UiDN1LFWFRp5X8nzzPE8GBFjCDebJoBsUq/GbQmDahdhkxHieEd6rmiNxmiE0OkqLamoAOsRCfk"
        @"6onivKHpTsHNXn7nnAzJkzS6wZ+pmnj0UTVcNMzsRUK0eKkhxYp3vSoabp49awpAAxmGb6WTYyWGbmzJkwDCNosyKHUulqAyCjzGRrl2FFaOQ6"
        @"jIHiOk07/NpoBSE0BSE2NVk1zRAaTSiirIGjA4iLRdqg4ufIyEhJ3oOabOab+yY6OzuDHWYYBgqFAuP8p5FFE05ElBOSsBipFpCMVpuuWFZs3H"
        @"5TXWiyUCnZd5ETDCksjgN0dHQgFoshk8mUnDeq1TMyMiKNAxtARqkS7iqGQxy+uyyN4hrNiLiWTS73iNAAxbIEMSEshjKb0gHo0p+u+grVwcQw"
        @"DCSTyeBEka81OSub1gKkHifqiRKu3TSdB5lwZWvP84LmgFznnD5eATm5cF0PyWQyEJqoQAAAauM7D0BOESE1V0YaELK9sxqB1vAaTbhwWoloYH"
        @"wpmpj4cnEAfQBmC5fGCPyAgK7BwcFAceWgIc37QqGArq5ZaG9vD4oAymuP65n7NOpCZthaUa1f9Vp933R3r/q7yot83N+PdD/vyxiGAc/zAlGx"
        @"LAv5fB7d3d0lk4wgAV54CHQdEOvmCSEY2UQiIcdntciggaLrLCesmw4UI88y8F1vhZBOqMmdeyRjywCgh0uISPVU1ZbhzIQQMtFJh1Zyu9IaXT"
        @"i6s9JcUBgkMWFIqBdp6cgeNeH3adUsmqZOWgEYavkQVWik6pqmGUTQMAiAEEJqIyrnUPaoKbqdx3sGagx/l2VmYoplk4EfUeyIa2nBOCh1pwWB"
        @"YnsqrVqPUlB1YcqyLEbJEEJIEywawzCC0HbfHR0Wp7qERpYXSwJoUy4FcQ34rjQ1Cq3EW7YnhMZWd0SU2AB+nwRZ/I8QQkjtFo0qNDICrVoOVY"
        @"1C44TEJiEEJ4ViqLMLPyJNRrDJ0mN7VGhklinKCY4086TrLKzOhBBC6rdoiiI04c3KRX0pNGoNtIIQHUc8lhO3pdjsUaEZp7xhdF0P1mgIIYQ0"
        @"hq7rQTKzv2yBiU7gdcWiMVB0oSWF0CSEsCRR6jorEZs9FWSvV4pyUDO9ackQQkj9E/hw1FmTcqiiUloMFKPQLOXaEo8bYW3RJ/BB6gfqQskGld"
        @"fnV69e3SN+tGwhoJerxiwbMrW1tZVEQ1B0CCGkOmqNO5mka1lWZHmmsBih2MZFNQbkuov0eKkdNi34AQBJITBpxcJJoJjM2fRgAFtsWFYFiNm2"
        @"rS40uRM02QghhDRJjFTrR8GCKJCpRAHHxLhdUIwNdQA3FAtGWjFW6GIo72+K0BQUoXEAuDLqQfwAD4Ab1RuBEELInhGZMGIcjgtjwVaMA2kK5S"
        @"I0Ql2rkUEBHop10BzF8gkqBjSrlXNSKGAWQEHWLkNp982adwAhhJDmiIxaiijchkMIgQ5Aly43FCOFkyGrRhWbuDL2O4ro2OI9qug0JRhAiokM"
        @"g4sr3f5miS9kUlgIIWTvEOVFEuNxVlgwKWUdfUwZ26OQVo1cj5EVnsPlaaTlYzSrH40MgYsBiClfuEN8mTxbMxNCyN4RmKihVxmj5wKwDMPA2N"
        @"gYhGjY6kuVMV5eTBQLKcvlk4S4LfNrZOKm2wyLRq1zowPQr7rqqjWzZs0CgO3wIxRiUYrKtRpCCGm92ITrnOl6UAF9P/gur+cXLFgA0UcMKI06"
        @"Ux/zFEtHQ2lAgIw8UyPQLABWM4RGQ9EX58APjetdvXr1GgDPh60cWjWEELJ3LBtpyShjcRLAMICHv/Wtb63p6uqSLwuX/VfFRr02UBp5pubUSP"
        @"eZWavQaCFFK/kNYoPyQ9VeBikAuwHMmTNnDmzbVhUzMsGIiZuEENIaZD8ax/Gbowky8NfTXdGx1obviRoVY7+L0lI0ai8y2YVTbYimCk+6mRYN"
        @"lC9UUNRwSHywKXtZq8pK1xkhhOwdRDhzHsUIMT3CgqmGiWI/mqh8mqa5zqSlE+64CcWUCnqXU1wIIWTSCE0bis3LkEgkpIUDlHqnyiFFRloxMi"
        @"hArtXEAcSbJTQOSuvgdF1xxRU9ABYIMywrWzhH1eUhhBDSOqLGWzEmu0Jsll522WU9o6OjUjyA2vqAyw6cpmJYhMOcm2LRmCiNt/ZWrVrV09fX"
        @"B/hhcxkAg7J+mdobnhBCyJ5D9SgJodks7h787LPPYteuXUAxNDlXi2GkWDZSbMKCE2uG0BihD825rotCoSDvZwAMOY5T0gaAQkMIIXvdohmCH3"
        @"WWcxxHBgjkxUuSdXyEWpomHHkWa1ZlAAfFpB5HiRobhqj8KV1nwbfSdf77hBCyF0RGEZoY/OoAvYlEAul0Giiu0dQjMjKnJlxwMw4g1qyimtJP"
        @"ZwDQXNeVJlpOCJErS1jToiGEkL2PGI+l66ttYGAAg4ODANApHs8j1B25jMiolQIslEaiWQDsWs0KL6Rc4Q+yhCrqAPQrr7xyjVBL2QDHNU2zJB"
        @"BARqERQghpnTWjlv+Sa+SGETRGs+W4nkgkZNSZ2lHTQbEagHpRDY0CiiVrTPgRZ2lxiQOIm/wrCCGENIA0WFyM78RpAbApNIQQQhoRGVcRG1MR"
        @"GEdYNC6FhhBCyETRQmIj12uk0MTQpOrNhBBCiLRw1JwaE03qR0MIIWR6olYPcENiI0OcuUZDCCGkIcKRaFJsZESyQ6EhhBDSqMiUa/tsADDCaz"
        @"Qaios7UpWiHtOV59zQ42GzSgOgR3V5I4QQslcJxm0liV5tbqaHXqu+Ru1PY4aeN+Dn03hoYvVmQgghJMqi0eg6I4QQ0ipMMI+GEEIILRpCCCFT"
        @"FR0Aa/UTQghprUVDoSGEENJys4YQQgiZ0kLjAXCVrptsekYIIXuAcmOtmtdYBZmM6ZW5Hb6En3MAeLRoCCGETHmLhhBCCIWGEEIIodAQQgih0B"
        @"BCCCEUGkIIIRQaQgghFJrSbYzbDnNlCCFk0hM0LCuTVyN70hjyZRjfg0xHaQ4NLRpCCCFTz6IhhBBCKDSEEEIoNIQQQig0hBBCCIWGEEIIhYYQ"
        @"Qsh0weQuIISQaY0LwFN6hrkRzzuhx9W+M5HbU27ToiGEENJaKDSEEEIoNIQQQig0hBBCCIWGEEIIhYYQQgiFhhBCCNmzQqMD0ELX5XobEEIImf"
        @"y64KGYC0OLhhBCyL5v0RBCCCEUGkIIIRQaQgghFBpCCCGEQkMIIYRCQwghZLpQSz8aXbmWeTLyNgDkAKTEZRCAAcATeTQz5Hs8zwtya5hjQwgh"
        @"kwpNue2KcVz2obER3aPGVu6r/Wk85fVN60czC8AIgJ0A0gCMG2+88YOFQgEAnuf/Rwgh05tmCM12AHMBJACMAijE43GkUikAWMZdTAghFJpGMQ"
        @"EMCBPLA5BesWLFGsMwAGAbdzEhhFBoGmUpgDyADgAWgDEA9uDgIOC71QghhExjzCZs41EAcwBsBLAIwNkrV6788NjYGISVQwghhBZNQ+wHYDGA"
        @"BQA+/eEPf/jae+65B8KiGeUuJoQQCk2jpAE8DMC65ZZbem677TZ88pOfhFijSXMXE0IIhaZRBgAsBNA/NjaGLVu2YPv27Uin00BzXHOEEEJapw"
        @"F6lefk82qujHzeQ3QOjfq6pgiBCSAOIL179278/e9/x8svvwxN0wCgwP+REEKoZo1iw68O4BQKBezYsQN9fX0QCZsD3MWEEDK9aYZFowvLpdDe"
        @"3h6Ul9F1HWDUGSGETGe8Zlk0cXHR4/E4AMAwDCk4Ke5nQgiZ3jRDaApiO3HDMGDbNgzDkBYNq0MTQsg0pxmuswJEdc9YLAbP86DruhQaQggh05"
        @"emVW+2xHYKsVgseNBxHMB3qRFCCJnGNENoNGHRmIVCAZZlqdZMHiKuWtM0GfIcXBNCCNnrFodb5bnwxavyvrDG0L9FCCFk8ls0hBBCCIWGEEII"
        @"hYYQQgiFhhBCCKHQEEIIodAQQgiZLjSrMkAnANd1XbiuC03TYJpsRUMIIVMEDwhyHD34BZFrKYrsKtfh/BqvmUJjARgCULAsC5ZlqUU1CSGETH"
        @"OaVb3ZAaDbtu1Lm+sin883a/uEEEKmMM2waMaEVZOybRu6rkPTNGnRsMMmIYRMX5pWVHMIgAHAkCKj6zpEgc0x7mdCCJneNENoksIycoaHh7Fh"
        @"wwbs3r1bLirFuIsJIWR60wzX2QwAOQDWc889h97eXmzduhWzZ88GfJcaIYSQ6UnTXGcA0A8gt2HDBvz5z3/Ghg0bpEWT4X4mhBBaNI3yMoBlAJ"
        @"zDDz8ciUQCGzduREdHBwB0wO9Xo3ueF4Q8M/SZEEKmjEXioZgjI68BJU+mAnqzhGY5gEcBHD937lycffbZuO+++7Bt2zagtsY4hBBCaNFU5FEA"
        @"rwLw0he/+MXvbtiw4ZwnnngC73jHOwDfpUYIIWQa04w1mgMAvAA/afOb99xzzyH//M//jL6+PgBYxF1MCCEUmkZpA5CGH8q8FcD2T33qU2vi8T"
        @"gAbOQuJoQQCk2jrIcf3pyEH+qcXr16dY/ruhD3CSGEUGga4kAA3fDXYzIACq7rIpFIALVV/ySEEEKhqUgBwHaxrQUARgEgk8kATNgkhJBpTzOi"
        @"zjQhKEkA2wC0KRYNIYSQvUS5nEVN02RSfaOoOTWyF40Xeo5l/AkhhLQWCg0hhBAKDSGEkKmLyV1ACCGkRTS1ejMhhBASCYWGEEJIS6HrjBBCSK"
        @"uYsOvMDVlEMmbagJ9To8ZoB/0L1LjtJsVvE0IIqUC5sVbtD9YEonrUuGAeDSGEkD0FhYYQQgiFhhBCCIWGEEIIodAQQgih0BBCCKHQEEIIIXtW"
        @"aOLwY6d1AGMAUrZtwzAMoBhTTQghZHLiAuPyH9U8mHCfGYSeL9mOch3oSzMqA/QCSAjB2Q2gX9d1jI6OAn57Z0IIIbRoGt5GG4CtAN4C4MtPPf"
        @"UUOjo6AOAw7mJCCKHQNMoBAEYBmBdddNGPjzrqqE/ed999srzBeu5iQgih0DTKiwBGACyfP38+/va3vx29e/fuNUJoDuQuJoSQ6U0z1mhmiOuB"
        @"lStXrgGwDgBc15UiRAghhBZNQxgAUgBeXr16dQ+AE2644YaeWCwGAAdxFxNCCC2aRnEA7ARw4DPPPAMAyzdt2oT+/n4A2MBdTAghFJpGrCBX3L"
        @"cAFEzTBIDDR0dH0dbWBvjRaIQQQiYvYc+WHNfdiIt83gtdI2IbZT9gIsgvBV0vbk4k/rDDGSGEUMmaJjSOsGjgeR67aBJCCGma0HjwXWeOZVlh"
        @"oWEtNUIIodA0jA0/8syl0BBCCGmVRWMCsKXrzHVduV5D/xkhhFBoGsYVFk2wRgOAazSEEEKaKjQlUWei/Eyztk8IIWQfFxo1htrD+N4EcfhFNS"
        @"0hNJZlWSgUCgBQ4C4mhJBJixzHNWVtXT5mKrd1lObW1KofHgCvWW0C/G9abJpDCCGE1KxIdcP1GUIIIa0QGjfCouEaDSGEUGiahif9e7RoCCGE"
        @"tMTikBaNpml0nxFCCGmq0HjKbQYDEEIIaYlF49KKIYQQ0gyhCVssGoAcAEu6zmzbhmEYgF9sUwOge54XJHIqCZ2EEEL2HobUAU3T5NgsLQZbXH"
        @"vwG1y6IR2Qj0XlWar5NowKI4QQMvksGkIIIYRCQwghhEJDCCGEQkMIIYRQaAghhFBoCCGEUGh8PBRjoYHoLP96xclDqCwNEzsJIWRSkJTjtOd5"
        @"snnlGPwcmmQN73fVcR6lOTXBY7RoCCFk+jIKYERcY2xsDADahUj0tsqiIYQQMr0smm4A3bZtIxaLAUAGflWX/Zr1ISb3MyGETFtG4JehGYvH41"
        @"JoCkJomlYgmRYNIYRMbxwABcdxMDw8DACzAcQBDFFoCCGENEoSwEwAMzVNQ0dHBwDsgB8QEKfQEEIIaZQsfPfZkGmasG0bANIQ7rRmfQjXaAgh"
        @"ZPoyQwrN1q1bsXPnTpx66qkfWbp0Kb7whS+sgr9Ws0csmqjcGjVWekxux3EcACiYpinD5Eb4PxJCyKQlD999Zmqahv322w+HH344nnnmGTl+ux"
        @"EXNWemaUJTDQNKczOgpLGZwf+REEImLVkAMQAzOzs78ZrXvAavec1r0N7eDgCvaNaH6C3Yhq5k/nMNiBBCJi9xYdW4uq6jo6MD6XQalmUBQP9k"
        @"EhoIU8qWloxaboYQQsikFppRALlcLofR0VEMDw+jUCgAwK7JJjQ2ELjMDCk2hBBCJjVZ+EFhaQBIpVJoa2uTY3nTKgM0Q2jkgpAuggFiitC4/B"
        @"8JIWTS4gBIALBc18XY2Bgcx4FpmoDvqZo0QiO3YQpzK+E4jlRErtEQQsjkRRMWzZjnedi1axd6e3uloTAw2YTGBGCIZB/TdV0KDSGETH48+Lky"
        @"hVgsBk3T4HmeTFWZM5mEZkR8oZG+vj5ce+21PevXr5dRCxn+j4QQsndwXX/1QgZqGYYhHg9ua/CXOGzbtjE0NITh4WH5vlprncm8Ghu+K051uT"
        @"WtH40B4CUAeOqpp/D9738fW7ZskQ10FvKvJoSQ6U2zStDMBpBKpVLYtm0bCoWC9PGt5y4mhJDpTTMsmiSAvwPo3b17N7LZLEzTlHHYh3MXE0II"
        @"haZRZonr/o6ODixZsgSWZUkf3zruYkIImd40w3X2DIAjAeinnHIKjjrqKPz+97+XrrMDATzK3UwIIRSaRpgJv1FO+3PPPYc//OEP2LRpE44//n"
        @"gAeJm7mBBCpjfNcJ3Z8HsavHjnnXd+5C1veQsOOeQQmVk6g7uYEEIoNFGU6zcQ7kVgo9hbehaABz71qU91/PrXv14j4rZdKC0EItoIEEIIadUA"
        @"76eZBLUnRSImdD24bcLPd9Tl2GzbtsyDNEIaoI7/nqIVqp5oymvdZlo0hBBC9hGjoxUFkSk0hBBCApFpRZuXZlZvltvTFVWkj4wQQiYvcvzWWt"
        @"RPzAPg0aIhhJDpTYnbTNf1SWnReOIiF4L0MtYOIYSQyWnR6BHWTNM8Uib3MyGEEFVommjRuM2yaMZ9V/5dhBAypdD3xsalC0xHMR7aK/N+F377"
        @"Zls81gEA8Xgc8BM2PQCuqpKtCJ8jhBBSSrmcRWU8jknLQ+1ZI/JvDJTmTaq3y13Cr2mJim0DMLR69eqe0dFRABjmX00IIVMLIUJNW2NvhtBkAR"
        @"QA7AegHYC3YsWKNSLrNM6/jBBCppzINJVmCM0CAIPwC2vqAOYBkLXOevm3EULI1BKZZudBNkNodsNfl2mD3y96I4ChRCIBAN386wghZGqJzWR0"
        @"nQ3CbxWgA0gIwekQzyX4txFCyNQRGMV11jShaUYezRIAowC2ALgQwGtf+9rX9uTzeQB4nn8fIYRMPdFpJs2waLYCyANYeMEFF9z2+te/vufll1"
        @"+GcJ0t4V9GCCFTkpZXBvAUs0m+JkriXACWuDa//e1vrwFwLoDvAOgRlg4hhJC9ZJlE5dIo/cGCnmGAn0NjGIZ8WawGIXIVLQj3MfOaadHExYbz"
        @"4n63/CFgeDMhhEx7miE0BvxoM/Paa6/tAbD8mmuu6XFd1tMkhBDSHKEpCIsmsWPHDgA4YdeuXdKiyXEXE0LIpCUoL6bm0EzGPJrgy+ZyOQBYOD"
        @"IyUrbGDiGEkEkpOC2rQ2k2aRsOgNFkMgkAjuI2YxsCQgiZ5jTDorHFdgqiYrPjeV7TM0sJIYS03pqZrJUBxuCHx5nCXWY5jiO/KNdoCCFkkouM"
        @"ZG+6zqTFoqO07acrrmUfGqOtrQ0AYqZpQrjPLP6PhBAyNZDWjDAaZD8aKUiVes6E+9aUiFgz+9G4zY5UIIQQ0nJ07KUOmxPZhsfOmYQQsm9YNp"
        @"NNaGS9Alu0/2QAACGETB1rppzItLzWWb1f1APgUWgIIWTqGTAASnIfm2jRuM2yaPSQReOFvzQhhJBJbdGUK5rcGrOpgW14zJ0hhBDSCqHRWmBu"
        @"EUIImfr4yyoNipELv6hmHkBCuM4Ktm3DNE35IYQQQiYnQR6M2sp5MlYGIIQQQloqNHoZhSSEEDL5Ged5EsFcTTNEmmrRRKzRcNGGEEKmiuIUWz"
        @"xPOqHRQ5aMW65PNSGEkMkrMiGxaZqhoDdzOxEWDdeACCFkCopNM2lqeLP8rvy7CCFkaosNJusaDSGEkH1KbJpCpVpntX5SAUAcgOM4DgAYlmVB"
        @"3Hb4lxFCyKQlWGNXO2zKnEhFC2S/mfA1Im4Dxd40WjWhIYQQQhoyjig0hBBCWolLoSGEENJKdAoNIYSQVsI1GkIIIbRoCCGETF24RkMIIaSl1B"
        @"x15obMIFc1icImkkQpR6MB0NVibayDRgghU8YiCefLqBc1b8YLvT5aHAghhJBmQ6EhhBBCoSGEEDJ1YTAAIYSQVuHSoiGEENJyKDSEEEIoNIQQ"
        @"QvZNodFQe8/oHICC6/pJoJqmqXk0HkSvA7XfASGEkL2ODZH74nkeHMeB67qyH01WaISuaIIeukC8Xw8933SLJic+KJXP5+WXgW3bAGDxfySEkE"
        @"mLCSABIO15HhKJBJLJpDQG0nvCoqlnGzoAQ4iLR4uFEEKmBC78Tpo5wzAA+JVbxBjuKK+Jet8eFZqU/GBh0aSz2aw0vTL8HwkhZNKiC6HJeJ6H"
        @"bDaLkZER6ZHKVhCnusSmGUIja93oO3bswLnnntuzceNGOI4DFHtOE0IImXxY4hKXNSg1TYNYb4+HRMWr15KRNCNhMwvAAGBu3rwZW7duxY4dO7"
        @"Bs2TKIxwkhhExOcvDXYizDMNDe3o6Ojg7EYjEpQgU0wXXWrMoAJoDc6OgoXnzxRdi2jXg8LhWREELI5MQRYlNwHAejo6MYHR2VHqmxMsaCF7re"
        @"I0ITF19myLIs2LYNXdeRSqVo0RBCyOQmJcSmMDIygk2bNqGrqwuDg4PS2kk140MqrdF4NSpWXApWMpnEcccdh/32208KzUz+j4QQMmkpAGgHYO"
        @"2///645557sHr1arlGk6tjO+oajqNcXABus1xnOwEc8OpXvxpvfOMbcffdd6Ovrw8AtvN/JISQSYsOPzo4l8lkkM/n4XkeCoWCNCKa9iFNERkA"
        @"heHhYVxyySX44Q9/CMuyAKCN/yMhhExapAWiO46Djo4OLFy4EDNnzgSamLDZDIumC0ASwJYvf/nLRwN4z/vf//5rstksUD4OmxBCyN5Hus7SyW"
        @"QSJ5xwApYuXYqFCxdKi6YpY3gzhGZQKOJBALYB+PSPfvSj9LnnnnsJ/0NCCJn0Fo0JIB6Px7Fs2TKsWrXqNgAjADomk9BY8GvlvAggBuBVAOZ0"
        @"dHQAwHz+j4QQMmmRlQFyruvKtJQciuVnmvYhzRCaOIADxe1HVq9e3bN9+3YAeIT/IyGETFoM+BWcC7Zty/yZTmE82JNJaFIANgHYBT8owFixYs"
        @"WdpmkCwBL+j4QQMqkxAWie58mKAAXUnt6yx4RmBMAs8WUHhELqQmhyED0KPM+DrKUjrwkhhOxVXIhSM7quy7E5JyyaWmpVyn42MofGjdi+yw6b"
        @"hBBCWgqFhhBCCIWGEEIIhYYQQgih0BBCCKHQEEIIodAQQgghtdOMEjQ6in0HTLlNTdMoZIQQMkVQch1d+PmP4fyYqAstGkIIIXsfCg0hhBAKDS"
        @"GEEAoNIYQQQqEhhBBCoSGEEEKhIYQQQmrH5C4ghBBSBplL4ym3gdKmaGquTTjvxqNFQwghpOVQaAghhFBoCCGEUGgIIYQQCg0hhBAKDSGEEAoN"
        @"IYQQ0lyh0ZXXqXHUgN+zQN1GuEeBFno/IYSQPYTr+sOx6DMDwzDE48XbcszWNE32EVPzYarhoHwODS0aQgghk8eiIYQQQig0hBBCKDSEEEIoNI"
        @"QQQgiFhhBCCIWGEEIIqV1o1JhoHX5ujMQDYAMwxHPBa0XctoOImGpCCCF7YIDX/SFe5MfAcRzxeHDbE2O37nmefJ2aQxPuLeOiTK5MJf2gRUMI"
        @"IWSvWzSEEEIIhYYQQgiFhhBCCIWGEEIIodAQQgih0BBCCCHNExoTxXyZoPeMiMc2IGKvlV4HwTUhhJC9iiYuaj8aVR/cMhegtDcZMD7nJsijpE"
        @"VDCCFk0ls0hBBCCIWGEEIIhYYQQgiFhhBCCKHQEEIIodAQQgih0NROtX40GkSvA/FYcE0IIWSvE/SfcV0XKPYcc0Kvk+O7Iy526L6aQ1OiL7Ro"
        @"CCGETHqLhhBCCKHQEEII2TuY3AWEEEJahEeLhhBCSMuh0BBCCKHQEEIImbq0eo2GQkYIIZOXkpwXXdcBoCC0Qc2J8ULjuuw/5kRsT+1ZQyEghB"
        @"DSeig0hBBCKDSEEEIoNIQQQgiFhhBCCIWGEEIIhYYQQgjZs0IjY6ld+LHXJgBomsa9SwghUxuZS+OGbgc9bGjREEII2ScsGkIIIYRCQwghhEJD"
        @"CCGEQkMIIYRQaAghhFBoCCGETBfMPfAZHgBX0zRomgbP84JrQgghUxoX43NsZF4lLRpCCCF7BgoNIYQQCg0hhBAKDSGEEEKhIYQQQqEhhBBCoS"
        @"GEEEJqp5Y8Gl251sS1vE0IIWTqopUZy8v1mpE5Mzb8fJlquLRoCCGEtBwKDSGEEAoNIYQQCg0hhBBCoSGEEEKhIYQQQqEhhBBCaqcZ/WhcAAaK"
        @"sdU2ANlvxuUuJoSQSYuHUM8wFPvKqBf5uGqkeGK8d6u9hxYNIYSQWgyKCUOhIYQQ0jKRodAQQgipF9VNRqEhhBDSsKiols2ErBsKDSGEkFosmA"
        @"lDoSGEENKIpUOhIYQQ0lTc0PUeERodfl8CF35ejglAxmNTyAghZOqiwc+T1FHam0wVHTU4wIuyeigEhBBCWgqFhhBCSEsxuQsIIYS0CLZyJoQQ"
        @"0nooNIQQQloKXWeEEEJaBV1nhBBC9p5Fo9UhQrryek0+KPrRaNzFhBAyadEqjPdRfWaA6ERN+Vob4/vW0KIhhBDSWig0hBBCKDSEEEIoNIQQQg"
        @"iFhhBCCIWGEEIIhYYQQgih0BBCCKmOJy6upmmyj5irPg6/35iH0n4zrvJ+VUvUfEpX3NdZgoYQQkircAHWOiOEEEKhIYQQMpWFhms0hBBCWgqF"
        @"hhBCSEuh64wQQkhLjRlaNIQQQlqvNmVQ+w9U28a47Yh4bA+i14HnebJHTXBNCCFkr2IBKADQHceBYRhy7DfE4ypqXo28VnNm5HU4t4YWDSGEkL"
        @"1n0RBCCCGV8FC+86ZLoSGEENIqSkSHUWeEEEKaYdmELZxAcGjREEIIacRyoeuMEELIXhGgALrOCCGEtAqvWRaNLbZjoBhfLXNlZEy12usguCaE"
        @"ELJXsQHEAEDXdTiOIx8viDG9HstFL/ccXWeEEEJaCoWGEEIIhYYQQgiFhhBCCKHQEEIIodAQQgih0BBCCCG1U0vCphQjDcXeM5ryuIlivLQlLh"
        @"KDu5gQQiYtHsbnOqolZapdvAqvpUVDCCFkz0ChIYQQQqEhhBBCoSGEEEIoNIQQQig0hBBCKDSEEEJIc4RGb5IQaQB0z/Nkj5rgmhBCyF7FgN97"
        @"RnccB4ZhAH5ujCke9zA+b0a9hvKcE3pdMNCzwyYhhJBW4VazaAghhJCGodAQQgih0BBCCJm6cI2GEEJIq+AaDSGEkNZDoSGEEDLphcaGH4utox"
        @"hLLXNlHO5iQgjZO5TLWVR6z5TTAE0Z09WcGDV3puaESFo0hBBCJr1FQwghhFBoCCGEUGgIIYRQaAghhBAKDSGEEAoNIYQQCk3tmCj2IdDh59TI"
        @"GG2Du5gQQvYOYhweh9IfzJZaoOTc1JMj40a83gs97tGiIYQQMuktGkIIIYRCQwghhEJDCCGEQkMIIYRQaAghhFBoCCGETBfYypkQQqa3saGJi4"
        @"rMg1HvO8q1+riaN+NGvJcWDSGEkNarGSGEEEKhIYQQQqEhhBBCKDSEEEIoNIQQQig0hBBCyJ4TGhd+35mSnBzR28CBiLHWNC3ojVCuRwIhhJA9"
        @"StAzRhmjZQ6MB79fjZoXI68d8Vw4hyayLw0tGkIIIZPeoiGEEEIoNIQQQig0hBBCKDSEEEIIhYYQQgiFhhBCyHShln40miJKsneBrjxmoBhvLV"
        @"8j47EN7mJCCNlnUfvOqDk16m1aNIQQQloLhYYQQgiFhhBCCIWGEEIIodAQQgih0BBCCKHQEEIIIbVjNmEbniJaUcKlAdA9z5M9aoJrQgghkxqZ"
        @"DyOvgdLcGfWxqBwajxYNIYSQlkOhIYQQQqEhhBBCoSGEEEIoNIQQQig0hBBCKDSEEELIxIVGw/h+M9WQ7yl90O9H44mLq2mafCy4JoQQslcxIX"
        @"JeXNeVOY6yv5ghLrpyXUlD5O2SHBpaNIQQQva4RUMIIYRQaAghhFBoCCGEEAoNIYQQCg0hhBAKDSGEEEKhIYSQaUe53l9KXqMtdEDXdV0+psHP"
        @"r3Hq+SgUc2dkbzKDQkMIIWSPYHIXEEIIaREuLRpCCCEth0JDCCGEQkMIIWTqwjUaQgghLTVmaNEQQghpvdooBP1jxH034jH1veFL0MtGxG8H/W"
        @"08zwtiusvFdhNCCGke5Xp/KeNxTI71ruvCdV0o471Ro4aoY78WetwF4NKiIYQQskctGkIIIYRCQwghhEJDCCGEUGgIIYRQaAghhFBoCCGEkNqF"
        @"Jsh7CT0vY6NlXg0hhJBJjsiLCXIXDcMQjwe3g/xIpR+NJS5SA8rlTNKiIYQQMjktGkIIIYRCQwghhEJDCCGEUGgIIYRQaAghhFBoCCGEEAoNIY"
        @"RMvwFe94d42ZfGcRzxeHA76Bmj9KNxATgT1BJ57QKwxX2dQkMIIYQWDSGEEAoNIYQQQqEhhBBCoSGEEEKhIYQQQig0hBBCppjQeMrrtYht5ADE"
        @"4Mdeu6tXr+4RvQ508V5X07QgllteE0II2avkAcQBwDRN2bfGQDEHphqyf5mqDfIxkxYNIYSQSWXREEIIIRQaQgghFBpCCCEUGkIIIYRCQwghhE"
        @"JDCCGE1C40Mj7aRTGnRmIDsODHYxsAjBUrVqwRvQ4c8V7d8zwZox1cE0II2esaUACgu64Lkf/owc+LlLk04fwYrQ79cAG4JvczIYSQVhozdJ0R"
        @"QghpvdoQQgghrYKuM0IIIa1Co0VDCCGk5VBoCCGEUGgIIYTsO0LjiYsr7rsojZnW4efKhPsPEEIImWSUy1lU+oNZ8jHXdSHyHyVNW8OnRUMIIW"
        @"SPWjSEEEIIhYYQQgiFhhBCCKHQEEIIodAQQgih0BBCCCG1C42GYs8B+XxUbo281NJYxgPgKnHbwTUhhJDWUW6sVfqD5eDn0riWZcnXa/B70TSq"
        @"KVIjPFo0hBBC9qhFQwghhFBoCCGEUGgIIYQQCg0hhBAKDSGEEAoNIYQQ0pjQROXWsB8NIYTsG+QA6I7jqHk3Foq5k7VoiFvmMQ2ARouGEELIXr"
        @"doCCGEEAoNIYQQCg0hhBAKDSGEEEKhIYQQQqEhhBBCmic0ak6NvC17HWgADACm0v8guCaEELLXNSDQAZFHE+5BVgk3pCWu8pgJ9qMhhBAyVSwa"
        @"QgghhEJDCCGEQkMIIYRCQwghhFBoCCGEUGgIIYRQaGpHxk17ym01HluNqyaEEDJ5cCF6z+i6DsdxAD//MQ8/D0aO7WHd0EP6oWrAuHGfFg0hhJ"
        @"BJb9EQQgghFBpCCCEUGkIIIRQaQgghhEJDCCGEQkMIIYRCUx43YhuV+tHoFDRCCJmUxADkAMC2bZn/6KCYQ6Mi82MccW0rmqD2pdHEbYcWDSGE"
        @"kElr0RBCCCEUGkIIIRQaQgghFBpCCCGEQkMIIYRCQwghhELT2DbUS7gfjQPA1jRNPhZcE0II2avkxbhtapoGXdfD2uCWucgeNTKnBsrr1cdcAC"
        @"4tGkIIIZPeoiGEEEIoNIQQQig0hBBCKDSEEEIIhYYQQgiFhhBCCIWm9vdo8PsZWPD7E3irVq3qMQwDAAzxvO55nuxRE1wTQgiZHCi5jjJXxqnh"
        @"bTJfRvaqUa9p0RBCCJm8Fg0hhBBCoSGEEDI5MLkLCCGEtAiXFg0hhJCWQ6EhhBBCoSGEEDK9hcaBn0OTE9szLr/88jW2bQO+f06noBFCyKTEFO"
        @"O067quzHH04OdEGgj1lUExT2ZcrkwFjdEZDEAIIaQR3AqPMxiAEEJIywWHQkMIIaS1YkOhIYQQ0oiweCGBUddxADBhkxBCSHPwylk4tGgIIYQ0"
        @"08IZB4WGEEJIM62YcYLTDKHR4efQxMXG3VWrVvWYpimfcwDYSq+D4JoQQsheJSrPMWrdpREh8mjREEIIqUTDgkOhIYQQUotlEhafmgWIQkMIIa"
        @"Sllg2FhhBCSCVLxguJjVfvRig0hBBC6rVm6goWoNAQQgip1bqZEBQaQgghLaVZQpNCsS+NqfSjcQBoAHTP82Svg+CaEELIXscF/PxGkeMoI8oc"
        @"5Xa5C5TX2hjvUnMBuLRoCCGENF24VMGh0BBCCGmZyACs3kwIIaTFwkOLhhBCSCNCIi9elDVDi4YQQkjTLRiEQqEpNIQQQlqFB9B1RgghpDELpm"
        @"q+SjOERgMwBj+HxgFgr1q1qseyLPmcB8BlPxpCCJl02AAMALoyRsseNVE5Mx5K12R0Mc7La1O5LTVAo0VDCCGkVutlQq+h0BBCCCmHV0VI3DKP"
        @"exQaQgghExWbavfHiQ+jzgghhEzEsqmldQCjzgghhFTErUVIUN6lBgoNIYSQesSmlvvjxIeuM0IIIa0QoOAxvQkb9wAkABTgx2Obl19++ZpCoS"
        @"CfYz8aQgiZvGIRznVUF/N1RSe00H01hyZKH/RxNwghhJAK1kkUXi2vpdAQQgipVVQmJDgUGkIImb7oNYjHuNbMNQoOgwEIIYQAUNZZlDqUtUSW"
        @"VRKcErGhRUMIIbRowiJSi9ioFk5FS4dCQwghFJtqlkk9lsy45mcUGkIIIahDbGqh7qKaunLRIm6HVU5bvXp1j/IF2Y+GEEImrzVTAGAruY42/N"
        @"5i6tgfJT5ehWv1NR4tGkIIIS21ghh1RgghZCIiUnMjNFo0hBBCKglFVGRZVGvnslBoCCGENEuUmLBJCCGkYcrl2YRFJ7imRUMIIaSaqIQFRBUb"
        @"FtUkhBDSEEGYchVBamplgHDvAQN+Tk0HgDyAMdu2YRgG4MdnZwGYuq7DdV3oug7P85BIJPj3EUJIKxXCdUvyFnVdF4/7z4mx2wDQlsvlcPnll6"
        @"8BMCbG+XizvkczLJqCEJgCgBiA9nw+j7GxMQCYD2A2gHbP86AmbbL5GSGE7BmixlthDOgAkgDy8Xgct9xySw+AtDAQ+huwgIAml6CRqpeXG//M"
        @"Zz6zpru7GwB6AcwC0KnreomyCjUlhBDSIspVYdF1IBaLAcASYRD0L1y4EFdcccUa+B2TUwBmNENkgOZEnVkoliyAuD0wf/58ANggxEyzLCtwm1"
        @"FoCCFkzwiNP9Z6JcKj6zosywKAnLg8+fWvf30NgAEAg+LthQpi4qLymk2J8DTDosmhuBBkCjPMufLKK9cI8ckAcGKxmPKjAcdxAn8hIYSQPYtw"
        @"nfUDGIbvKsvDX2tPiPF8FKW5MVERZm6E8IwToGaM9I6wanQUgwPU7WelgrquW+IrZHFNQghpHXK8Da/RyDVzISyWMBDUApozAMycwEe6IQFqmt"
        @"Bo8P15OvxohYJ4DEIZ4wBSrusG1oxQUrrPCCFkDwhNeHLvukGlZkuxXAoAhgC8LMZypwYxqfoV0KTqzZ5ixdjw3Wed1113XQ/8RaYUgLRt24GK"
        @"SqFh5BkhhLQeNeLXH3uD8TcBP8psyXXXXXf+6tWr/1lYOXHUnvlfdSBvlkUzIm6nAWRvvfXWs9atWyfv9wNYPzAwEIhLPp8PfrjneTAMA67rwj"
        @"AMaJqGQqEAXdfhOA6PEEIIKTeAh6J5ZU8ZpbcMNE0LArHUyf3IyAgAbBOWy6F//vOf5ZhrwV/ycDC+oKaauOmiuGTiCENDFaLgfrNrnbkQTc7E"
        @"Qr8DP1ggsGKiTLrwjiGEEFKdSuNmjWvgI8J6yZqmKcdpWxgQlSyacqVpIi2fVoR9eZdffvkaITQF+L6+nPIjIndAWIEJIYTUJjThIKs6xtCsuO"
        @"QMw8CKFSvWqAZTyJIpF3VWTYDclsUXK0LjAvAq/fByO4sQQkh5ykXy1uEhCto1K6/X4Xu76tWHcFVn6WZrWjBAObNNhjsb4R0StcOqvYYQQkj9"
        @"Vk4FTDFG657nYfXq1T2qJVJuuEZ0E7QoS0cDoDV7jUZHMbRZ/SFlf7gMCFBFpk7TjxBCpi3lliLqSB/xINbWhevMEWO5o1gl4aZm5awYt5wwNG"
        @"y9iQ/TpAm2evXqHiEaOmqLtWYwACGETFBkwgWL1bzFKthyjFYEq9EER1V0HABOKzps6vLHCvFxpFpK64UQQkhzhCaqKn6dazQl74VY7kBplZd6"
        @"BGbcY3qNb46KPPCULwX4C/9hdZRVAnQl5LnERWYYBkzTxPDwMEzThOd542LDCSGERJgjtg1d11EoFGCaJhzHQSKRgOM4yOfzRTUJ+tC44cds+H"
        @"kzTi6XU8VnTNEHOebL4smOogEFRQvUKDVHeaypVS31SmZXOZ+hNPEcx4GsHiAfp/VDCCGVLRp1jPU8LxhLVaGRY2+FVi2u8pwREph6LZnwuk3L"
        @"Wzmb8kNVn6HqRpOXfD6PfD7PNgKEEFKn0KiTctd1USgUZPPJkkm+WjFfPCbDm13lOXmjUEFMyrnJWhYM4IVue0rSjyYuqlqO8ynKsjPh0jR0nx"
        @"FCSO2iIy+O46BQKIwTokpjqvKcjB62Q+IRTtqMWlZBxGMtSdh0lR8mk34c0zQr/kBVaAzDCNZqCCGEVJjph9a8Zd8vVWiiEGOyC2UdXRnD1Zpm"
        @"USHOUaKD0PNNtWjc0Lbc0PZ1ALlYLCZ/WKRbjBYNIYTUb8VIsZEBV9KiUddoxls2QCKRAIo5M5ayWbmQryFivSXivheyZMa9pmUmgxLebAAoxO"
        @"NxqFZNuKhmoVBAoVDgGg0hhNQpNHIclesx6hpNlNDouiaFpiCFRjwno8vcCOMhXBHAQ3QNtHB0steMPJpKRdWkReOoRTWjhEZGSgQbDaLOaNUQ"
        @"Qkg1oQmPpYVCoeR1ah6jruuwLEu1aExFaNTQ5HqbnEWiR7wwvKgTNouckFqpX2YUfgvQ7cIimSkU0+ru7sbo6Gjxg5X1F8uykM/nsWPHDsRiMX"
        @"ieh1gsRtcZIYRUGtlFxK5pmoEXKJFIYMuWLcFajcyvUSkUHHR0dMhxvRfAAjHeDsJv7WKhWBQ5av2l1tDnSKGZqEUj/XumMLtGlOSfBACk0+kS"
        @"cQmH47mui9HR0UCRuUZDCCHVUQMAJJlMpsSiCY+5ANDW1gYxXseV56XIOLVaKxF6EL7ftKgzU2wwLr7grkwmA/jrM3EAbldX1zh/ojTp5A7q7e"
        @"0NFrJc12XUGSGE1Cg0juMIFxnQ19cXTNbDAiNf09nZCTFep+Xj8BuhJYXgaCHxKFclJioIoOnhzR6KmaSG2PBOoaZpIULo7u4OzLewpSKFZvv2"
        @"7ZFiRAghJBoZaea6brAOvmPHjuA5dRwttnQuEZr2W2+9tUes2WRQdJuplky5qLOwwHgR72uaRSMjFOTC0k7xpWcLVXQ/+9nPrlF/bJSYvPzyy4"
        @"EQ6brOyDNCCKk0y1eKaErrxradYCwNV3FWJ/KzZs2SxkHH6Ogokskk4HfblJFnUWsy6hq+FxIYN0KEmtb4zFDMrCx8V9lgR0cHVq9efa4wwzwA"
        @"OyopMgBs3LgxyKVRF7cIIYSUFxuZ4K7rOjKZDDZu3DhOgMJceeVV3xDWS2p4eBjt7e3SwsmVsVrKuc2iAshK3GnNEBpZ6dMU13EAmZkzZ2JwcB"
        @"Dwo9BsAM9IEy/sElOFZnR0NDAB6TojhJDKyFQQaa2MjIxg8+bNkWOsHFPjcQsAnhDjdXx4eBjpdFq+XFZudiKsl4qah/EuNg2A1gyh0VBM+pER"
        @"C3ZbWxtEQECH+MIbE4lEpIDIndDb24tsNhsIDaPOCCGkwuAr1mak98fzPGSzWfT19Y17nRQlAIjFYgDwkhivrVwuJxM4oVg01URFva5YdFOvok"
        @"xhNYtq1SwFxoWfN5MD0Ddz5kwMDAwAfnjzfgDW77///rBtO/hB8sf7pRJc9PXtxlNPrYWmFTNcoYlLkOITvhBCyPREhjDLvl6apmHdunXYuXNn"
        @"iciEc23mzJkDAM+LMXvW9u3bceutt64R43cSxRyaAkr7z5QrqglEu9UKAAr1WjTlSkNb4Q+9+uqrv5vNZgE/8mwmgJG5c+ciFotBPI6ois4bNm"
        @"xAIpGA53mRfkVCCCE+pmnCNM2gqoqua3jppZciA65k8iYA7L///gAwBCAFYH/x+l6IKGFhQBSqjPtR9c4iX19rh81KzxVQzJ+RST4GgEdGRkYA"
        @"YH8hNMMHH3ywLHtQ0irA30H+V3nkkUdgmmZJbxpCCCHRGIYRBFHZtoNHH320ZM1GdZvJyfshhxwC+FUAUqtWrfqkGJc3i7HbVq7DuTJR6zBuBf"
        @"GZcNRZePQvCIvGVj4kAeAJYaYtEF8ad9xxxxqlYoDYGQh2guu6ePTRRzE6OgrbtseVTSCEEFJEVlHxPA+maWJgYACPP/54SYfiqK6a3/rWt9eI"
        @"8Tq5Y8cOGdq8S4zVTkgoUEZsvDLiM+6xWoWmXGMboJg7I/14urBwtnV2duKaa67pEY+lAfxVikcxJK+0qujmzZvx0ksvBT5HQgghZWb9Yhy1LA"
        @"uxmI4NGzZg8+bNJd4g1XtUKBSkV+lp+IFaM/v6+tDd3S2NBukycyByIMXtcKVmVXTKaUSgFc1wnclObFA+yASQO+igg2SG6n7ww5wfmj17NuLx"
        @"uKKwpQZSNpvFQw89BNM01SgIQgghIQzDgOu6SCQScBzg4YcfLileLMVIXe9esGABAPwFwCwAS4aHh3HAAQdAjNsFMZ4XULlrZjlRQZQVNBHXWV"
        @"h4TMXUssVtG4B1/fXX39zb2wsAB8N3pz19+OGHh8rMALpeTChyXRe//e1vMTY2RtcZIYRUQFa+1zQNQ0PD+P3vfx+Mm+qYKi0bADj44IMBYC2A"
        @"bgCH53I5XH311V9CMeleB5BXDIhy9cy8SuKifs+J5tGoHxD26RXExQTwqFDXJeL+8NKlS8dl/FuWVdJ985FHHsHIyEhJ4x5CCCGl6LqOQqEA27"
        @"YxODiIv/3tb/BQXJsJd+A0DENaLzsApK699toeEbH2gtikdJ85EVYNEN0ewK2gExWFRqtRjNQmOQAQCz3/xLx58/Cv//qv58APCtBuv/32a2RM"
        @"t79GA+RyhRIV3rZtG375y1+io6MdlmUhm83CcRyYpolCoYB0Oonh4WEmdBJC9nkhCUfoqiKSzWbR0dGBdDqB+++/H5u3bA4m7zJQQN7WdR2O4+"
        @"D222//NID5AGa99NJLWLRoEQBsE8LSCb+vmCQnrJs8im41D8U1eRltLN1tas5NVRGZSFxxpKotXbpUlqKZBb/I5n2LFy8OwpmleWfbNuLxeLBD"
        @"f//732NkZBRDQ0OYPXsWTNNEJpNBW1sbBgaG0dbWFoRKE0LIvki4aGYYOfkeHBzFz3/+c2jQYOgGCoVC8B6Z1GnbNpYuXQoAvwfQBeDwvr4+fO"
        @"Mb31gDP5/GBDCA0uUQt8JY75Z5bNyXrWStVBMbL8KUGldc7aqrrrpSCM1y+C60x1/zmteIagCAbRcNItnrGgDuv/9+PP7440in08hkskHpGl3X"
        @"kc/nEY/HmWdDCJnW2LaNjo4UHnroITz44INB5Xtp9aiCBACvfvWrAeBh+PmNS8XyxBNCaDQAwyhGnlUKbY6KQC7rYqu2RlOtKme10DYA+J9kMo"
        @"kbb7zxMvjRZ9oPf/jDu6R553mAafr9q6XIJJO+a+wnP/kJUqkEdu3aBc/zkEqlMDY2hlQqBcdxoObkEELIvmzVSNRETLnksGbNGj8X0XNRsAsl"
        @"695A0XN01113rRHj/txLL/2XHlGKZrt42RiK1fiB8QmbXgXLxYvQDHnfqyePptpz5QRp/ZIlS2TZ6hnwqwR8ed68eUHZBMcp3bzceb/4xS/w9N"
        @"PrMHfuXKV7XLGFAC0aQsh0Epmw2HR2zsDjjz+JBx54oOR5GSAgyeVymD9/PgB8H8BCAAe+9NJL+MEPfrBGjMtj8JuepeB32dRQPn/GQXROTbk6"
        @"aA01PnMrWD3qBxWuvfbaW4X77DgAcwE88rrXvQ6e5yGZjMPz/B1jGAaSySTy+Twsy8KWLVtw2223IZGIBQtf8XgchUIBmqZxjYYQMm0Fx48iA7"
        @"7zne+gv78f2TG/hmRbqi14j2rVnHzyyQDwZ/iBWa8Q1fWfgJ9MP6LqlBjHbUTnzwDRSZthD1fVqDNEmETlzCdUud0O4HddXV1YsWLFxQAOBBD7"
        @"yU9+cnMqlSrZgZ7nBdaMvL777rvx0EP/h1gsFqzhGIYRRFEQQsi+LDDlRAYA/vu//4xf/OIXweOmYY57DQDMnDkTP/jBD64F0AZg6Uc/ekHP4s"
        @"WLAd9tNgjfXZYStzX4UWYOqq/PhMf8sEutaa2coxRNJQ7gr4sXL5bus7kADgXwxSVLlmBsLA9dBxKJBFzXLSlnHY/HsXPnTnz1q19FLK4jFjcx"
        @"NDSEtnScCZ2EkGmJKiA/+tGPsGnzSxjLjUHXAduxMZoZDp6XY+TcuXMB4HsADgGwZPPmzfj617+5Bv6azFYxjqcA9IsxO4/K+TFR0WVll1hqFR"
        @"ovQlicMhuWCZtSBRwA1sqVK1+/e/durFq16hvwa+wMfehDH/KVKJ7E2NgYTNOEZVmwbRupVAK5XBa2ncd//MdPcO+99yIWMzGjsx07d+5Eqi0B"
        @"3UDQsVPtMictHbaCJoRMZXK5HDo6UshkMkH6h2EYsG0bDzzwAO7499thmjoAF65rB7cBt+T2unXrvg+/OsucK6644spMZgwAfi7G8iT8wsgvC5"
        @"HJoJgXkwtZNjJnxlHGe7uM6Mjal3qj/WiqKZq83w7gxSOPPBJbtmwB/MWouStXrvyHhQsXBtFjcv1lxowZsjtnUBftox/9aNAgzRckA4VCruJi"
        @"GRM6CSFTmVmzZmLbtl1IJpPIZrNBesfg4CBu+uwNsG1bTKhd0SYgX5zxiyhekZC5RojDq9auXYs//vGPa4R3Kao4ZthL5VbRg6pRWRN1nblVzK"
        @"WwHy8DwPjSl7704aeffhoA3gS//tmjZ599NlzXRUdHR1AMTl5LF1o+n8fWrVtx0UUXIZlMIhaLYWRkRLYjHW9+RZTHJoSQqUZv7wC6u7thWVbQ"
        @"KbOtLYWbbroJjzzySOC5kd01Ab+agAwC8DwP559/PgA8CuDAz3zmM5eJaLQ/w69rVghZKVFdMqMeCxsb5dbw616jqSWWWP0w6V4rwPcDxgH8fO"
        @"HChbjgggvOBTAPwGE33HDD0XPmzCnJibFtG8lkEp7noVAoIJFIIJ1O43vf+x5uu+02pNNpRckRuMukG011pRFCyFRFjnOO48C2bXR2pvHNb34L"
        @"3/3udwNRkYIix0PLsoK8mUWLFuHTn/70P8DPYXzl448/jte+9rWA7xLLKGN0WGwq9Z2pFBQQZWzUbdF4FTYeGT8tLt3woxm6v/Od73xY9LN+C4"
        @"BFANZdcsklyOVygYWSSCSC+mbSshkaGgIAXHfddbjvvvswd+5cuK4LXdcDkVF3eLloDUIImSp0d3cjm81icHAQXV0d+O///jOuu+465PK5QFSk"
        @"VaOKUy6Xg2mauPDCCwF/sX/ZZz7zmZuGhobw6U9/+pPw2zanUKxhJsXGQfk1GbfKuF/O6mnYdeZWERlPfEYv/FjtJIBfHXvssTjllFN64CdvLr"
        @"7iiiu6TzjhhKDctcSyLFiWhZGRkSBRs7e3F5dccgkee+wxtLe3l7jJVLEhhJCpTjabRWdnOw44YC7+938fwT//8z9j9+7disi4JZYNUIw0O/LI"
        @"I3HFFVccK62ZP//5z3jDG94A+C2bk/DLzcjFfPUSFo16b4dzLF1jAr9dC13r4rYWek5Xrvvg19bpA9D53//93w8efPDBZ15wwQXveeCBB/4bwO"
        @"ObN29OJJPJ13qeF9RBi8fjgUstFovBNE3Yto2dO3di/fr1OPLIIzGzs7vU5BIiIy0dQgiZtGguoHllL4VCHo7rYuvWbTjvvHPx5FNr4cGFrvsT"
        @"a9ctrdAsWbx4MdatW/ddAL8F8KpLLrnk3zKZDL7xjW98WFgncwC8JMZnWxEcN2TVOBECIisDqJaMFBb1EuiEMdHdU0Fo5AcYyo/ogB+fPUN8yZ"
        @"eff/75hOM4//DSSy89I173g4985CNXP/LII0gmk7BtG7ZtQ9d1GIYRlFSQHeU2b96MtWvX4gPv/+C4CDMZAihfSwghk1NoKntfOjs7sHnzFrzz"
        @"ne/Es88+i3g8LtZqOkVkrv9+0zSDMl2WZeG1r30t1q9ffwyAIwG83zTNI++7777bAbwoNj2G0rbNdkhcPEVwVBGJSshEhNDI5/RGXGdRrjQ1tl"
        @"o+VhA/qCBcZxn4PWuGAPx40aJFuOiii64FcBSARV//+tcPOPzww4W52AnAX6+RAiPNQikgTzzxBN7+9rfj+eefRzqdDErUWJaF4eHhQGR0XYfn"
        @"ebBtG5qmIR6PwzAMFuUkhLQUOeFVc/vkAr+u68F6ciKRgGVZyOVy0DQN7e1tME0TTz75NM4880ysX78ehUIhGOP6+/uRTCaDCbbrusF6zbJly/"
        @"CLX/zieDGuHnbiiSf2HH/88QBwP/ygLBfFYICcuBQUqyYcIFAIWTmeMuZHIY0PQwpPIxaNp7jGwpaO6kJLiS+VF6KTFl986xNPPLEjkUicsnHj"
        @"xt1iey/u2rXrhY6OjncODg4GMeMyiRMA2traoOt6YPG8vHUb7r/vfhx00DIce+xyDAwMwbZtdHV1BZEa0sLxPA9jY2PIZrOIxWLo7Ewjn7d5Nh"
        @"BCWkI+n4frusEYZJomDMMIBMIw/ECm4eFhFAoFzJw5E4ZhYPPmLXjhhRfw3ve+N7BkZLqHHAtt24bnFQ0Kx3HQ3d2NTZs2XQu/58yrP/axj/17"
        @"e3s7vv71r39FcZUNKZZHDuPXZ8KuMyA6fNnD+ArOkVViGhEauTEj9EFhdxoU5fOE8MhSB89v3Lhx3vHHH//BLVu2/Ek8/oNrr7322t/97nclC/"
        @"2e5yGdTmN0dDRokqbrOuDpGBgYwL333otEIoWTTjoJpmliZGQkCI2WTYDa29uQTieh6yZGR0cxNFQ+F4cQQholFosFHhXHcYKul8WLC89z0NaW"
        @"gue5yOXGoOsafvnLe3Dmme9Fb+9uxOMxeJ6LfD4HwIOua/A8F6lUMmgV0NHRgVwuhxUrVuCPf/zjGwG8HcC7Ojo6jvzFL36xBv5ajQ4/dyYnxu"
        @"ZRRWDUNRpbsWbKiUhU9Fk4OKyuoppReBX8cuoXcRXFjMEvgTAifsT+woy76tWvfjXOOOOMz8HvwPm6K6+8cv+Pf/zjwR8lBSeTyZQs8Nu2Dddz"
        @"4cF3i1122WU466yzsHnzZnR0dGDWrM5AZGzbxsDAEPr7h5HP55FOp7HffrN5JhBCWoa0PqQLzTAMWJaFeDyORDIG27YDq2fGjBnYsWMHzj//fF"
        @"xwwQWwbbskUTNqPJQBAIODg7jwwgtx/fXXdwL4RwCve8c73tFzwgknQIiMK8SlH365mZywbFQrplL/sXL9yKLaA4T1AI2kzmsRYqVGmklLJy7U"
        @"0hK3B8Vzc8XzWQCLTzvttD8tWLAAX/3qVy+GXy5h7plnnvnkT3/608DclLHhiUQCIyOyqnWxWmkinkA+n8eiRYtw3XXX4W1vexvS6TRiMQuO42"
        @"JkZASO4wQ1g3K5XFDihhBCmk2hUAisGunulx4axy1g9uxuOI6DwcFB/OxnP8Pq1avxwgsvoK2tTRnjfFKpVCBMsoK95IwzzsB//ud/LoUftnzW"
        @"hz70oZWapuH73//+xwE8Dz9BfhB+q+ZO+Lk1UixslNY08xCdO+OhchX/cCmbhl1nCImLasloIddZTAhNVlg0prifEI+1ARhZv379o11dXaeffv"
        @"rpb//f//3fvwF49plnnvnh6aef/tFnnnkGrusilUohl8sFO1p+/OxZs6FrOjLZTCBIP/npT7B+/Xq84hWvQDyeQHt7CpqmB+UaZMkGlqkhhLQK"
        @"aZHI9WLLstDW1oZk0g9aGhoaxv/8j5+E+cUvfhE7d+6Erusl9R9lAJQUKrldKTSnnXYa7r777iPF4P7xyy+//NJ169bhF7/4xcXwcxhVa0aOxz"
        @"vg59dkFVFRrRq1KHKtIoOIxxoKb45ypXkYH/YM4SqToiLdZ5oQmKywdLYBsF544YWnu7q6Tnn/+9//nj/+8Y9PA/jvZ5999kdvfetbL3zxxReD"
        @"rP9EIoFkMin+DB2ZTAb5Qh7t6XYkk0kMDftVBNY/tx533nknXn75ZXR1dWP//fdHOu23xpaRHxQaQkirUJPHY7EY2toS8Dxg69ZteHb9Otxyyy"
        @"34whc+j//7v/8LhEPXdaTTaTiOExTGVAOipOhYloVTTjkFv/rVr5YL8TjnU5/61L8+8cQTeOCBB+4A8Cf4wVeAn5w5Jib6oyhGAEuhiRIbuwaR"
        @"KVeA01U9X80YZbWQdaO6z3Txgw4QagrFopklRMgDcJAQmxyAG1772tf+85///Oc1YkfdDaDj9NNPf+7uu+9GOp0OTMpUKgXXBcbGxqDBgAcHgA"
        @"7D0BCzEsjls4Cnw/VstKXa8caTX4+eD5yFN735jZjVPQsFu4B8zvaTpjy9/mtCCKkwTmgwYFo6DN2C4xbQu7sf//fIQ1hz14/w69/8EmNjmRLr"
        @"RwYNqAKl6zoSiUSwRi0tpFNPPRX33HPPIfCr47/phhtuuOWXv/wlHnnkke8D+CKA1wF4RkzuHSEwMow5J+7HUAxntkPuNEcxGKo1PwsX1ywrEs"
        @"0QHD1kzWhCWLSQEOnKYykAWwAcI0RpI4A73va2t/Ucd9xxuOmmmz4M4D4AMy+44IJ13/72t321Eq4v2dbZ8zTI/CDLMuB5fslsTTOgaR78lBoX"
        @"um7i8MMPxbvedRre8IaTcNRRx2DGjPbARM1kxkRfhxgMQ4PrAoVCDo7jQddR8rht29CEUSgto/C1PGDKlcVhQikhew+1yrFaHzFcAV4t2Cvv67"
        @"ovJq5rw3UBTfNgGJZovqLD8xzEYgkMDvbjmWeexX33/Ra//vW9WLv2ieD14bFB5tz4ocvFzzJNM7Bu4vE4zjrrLNxxxx0LhFCcdM4553xn8+bN"
        @"+N3vfrcGwPfhJ8lrKJaZyWF8nowNP+0EigUTtl7CkWdhgSmEh7Rq1kizLBsdpes2VkiIooQmL9x4HeKxdgD/fOqpp55/6KGH4tZbb/0AgIeFBf"
        @"Slrq6unr6+vuBAUf2WMsIM8JM9x8bGSv5Ax3GCdZpkMokjjzwSRx11FE466SQcffTROOCAA5BMJoP2BGopGznbsG07mHWk2zoDl57ctrx4nhcE"
        @"G5Rz0bFMDiF7Dzl4y/Va9QIgyLZXC/cG57hni/HBH3vkWDQwMIBt27aht7cX//Ef/4GnnnoKjz32WND+RLawz+VygfteFRJVyBKJBHK5XDCmzZ"
        @"49G5deeimuvPLKNIDlAN74wQ9+8CbbtvHjH//4G/DL/0OMlbJ0QLhwZlQSZlhcpPrZVSyWakLjtVJo1GsjZOHoITGyAcwHsFNYP/MBPAdgAYBr"
        @"Tj/99J6uri78+7//+2UA7hU7sOeVr3zlzX/5y19KvoBlWSV/lhqtVsvMpqOjA4sXL8YxxxyD4447DosWLcKiRYvQ1taGjo4OJBKJQHhkFm42Uy"
        @"g5OP0DEsFlbKz04Alfy7BFQsieR57HYctCrZkoz1U/uRJwHL8eY74whtHRUfT27sKmTZuwYcMGPPfcc3jyySexdu1aDA4OVv182dBM3pZJ5eok"
        @"WnpvDjzwQDz//PPXALgRwNkAus4999wv9PX1QeTK/Bv8tJGZAF5AcQ2+EBIaN3RbCoSD8gUzgfFrM8D4ajAICVPTLZpK7jP1MS0kNLJXtay7E0"
        @"exTIIN4Ja3vvWtH+zq6sKPfvSjywGsFTux85JLLvnrV77ylWBWIEs6qGF/5awHmakrZyxy9hJ2cXV2dqKrqwvz5s3DnDlz0N3dja6uLnR1dSGd"
        @"TmP+/ouCjN9YLBZcTNOEruslFo0qMPK2eqATQvYso6OjwZghvRXSY+G6LgYGBpDJZDA0NITBwUH09/dj165d2LVrFwaH+vH3v/8do6PDQWa/tE"
        @"5kkqaMkJUuOrld2XZeFsRUJ5ydnZ2wbTuoWp9IJHDGGWdgzZo1rwCwHcBHARx76qmn9nR2duL73//+vwH4DfwAqyT8SLMx4U3KCjFQw5fDtc3C"
        @"QlOryKhCU1ZkWiE0lcQGGB8sIF1ng/ALbibF7RT80LsR+PHfbzzzzDOvzWaz+NWvfrUGwE/gL3L1A7j05JNPvvL3v/99YJZms1l4noeuri709f"
        @"UFf77qVis3u5EHiDwYyomWYgsVhUzTS2obaZqGZDJZUWhYb42QvUcsFitpLCZFRgpCLBYLHgMQlLJyXH9M9otZFsquwYa9LNJS8SsvFyfFlmUh"
        @"FouVuMlM08Txxx+PBx988FsAPgZ/HfvM1atXX/nYY48hFovhe9/73k3w17DTwgu0TojMXCE40nLJIzpPJhwAUC7CLCwyYddaWZFppdCoIoMyrj"
        @"P1s2eiWOCtW4zeebHzdgJ4H4D5Z5999lXr16/Hm9/8Ztx4442fBvA4gAfgt4W+fNmyZT3PP/98SWSGPFDURXeZsCmTp8IHgko8Hg8OCDkLUU1r"
        @"y4rDc7VI8xsAbMeusrMYXk3I3sZDbT2sNGhBrTIPjgg4Uh5TJqlSTHRdDwpgjo2NlUx2Y7FYYM2o680nnHAC3v72t+Oaa675B2HFvB7A8f/v//"
        @"2/T7zwwgs46aSTcNVVV50LP5CqXVgvw/Cz/XUhCBlxW67RRC30O1VcZ5VExq1gybh7WmhcRIc9y9eOAlgmBGUQwBJh0WwUO+dQ8dplADouvfTS"
        @"2x988EGceOKJ+OIXv7gGwF8BPAS/J/ZRV1999V++973vYfPmzejs7MTAwECJu0zOJqL+XJkEqi7QhUUqwiFXcWdUW+xn1BkhkwvV4yA9HOGotD"
        @"Lj6bjzXkaQhccg1bsig49yuRyWLVuGs846C5/5zGfeIsa1AwD846233vq5hx9+GJZl4Sc/+clXAPxBfLgpROZlISz7iTF1B4qBWLYiNKpAhF1n"
        @"UVZN+MdGudIqikyrhCbsPnPLuM3k89KPaAqBgbBskgC6hPjsJ8zCZfDXb44844wzevr6+vCqV70Kq1ev/gaAP8KvTvqcsJCuf8UrXtHz3HPPBa"
        @"6ssOUiZyDqwVGuBXTYkpFrQo7Dbp6ETFXkoC/P7XpawPuC5JVMFtV2AOrrZGsT+bgUHMCPfDv00EOxbt26NQBuEZPug+Ev7L/rQx/6UM/WrVtx"
        @"4okn4vrrrz8HfhmZGPylBQ2li/25kJUi7xcQXccsfN8tIzThMjRR4rPHhaaS+JSzbFQxUl1rSSFG+wE4EMAi4X+cA0B7/etf39PR0YGDDjoIX/"
        @"ziF78C4Nfwa/vkxPsuOuussy657777sHPnzkj/qVybiVovUcMa1fWa4sGDigdnOABBmtbyubBFEyVoFU3+ad62mvuH+6+Vv09m5EfluvhWSb7s"
        @"JFW606LWhZPJJNrb2/GmN70JP/zhD28G8DXFc7MEwMkXXnjhB5955hm88pWvxOc+97lrATyF8eHGGZTmxhSEq0wKwljIigmLTC7k+gpbKk4FES"
        @"lX22zSCQ1QPvRZfjcTxci0BeJPmC+EpwPA0MqVKy955plnAAAHH3wwPve5z30Bfjz5NjE72CXed9k73vGOsx577DHs3r078gCQtYnkAROObR9/"
        @"YOoVD+pKB3LUTKeSxUUIaa6QhCd29b5W00qTONV8PXViKtuRdHZ24rjjjsO9994rg5r+KibEc+E3Kjvp4osv7tmxYwey2Sx+8Ytf3A5gPYANYh"
        @"yMC/EYEqIim4upIqN2xgxbMmGLpRASrnJRZajRwpkUQoMIIdFROc+mTag2hLgsEYIzF36kmqyZNmPFihXnPP3008jlcjjssMPwla985Q4xC1gP"
        @"f80nI3bsPABnXXjhhRc/9NBD2L59O3bt2hUZYRZuEa2axrWY2TJ8Wb5WCkrYZafOktQL13AI2TNCVamKh3rul4yoyvkZ9b5Zs2ZhyZIlOOaYY/"
        @"DNb37zdgA/gp98DjGOHQzgqFWrVl2/YcMGvPzyy4jFYvjZz362BsAPhQjJ1ioJMS6OCUExxZjmYnyHTCdCOKJcZDZqz5OJEpFqz+9xoQEmlmcz"
        @"Q+xMB350xf7iDzoAxVYDcRQjLbqvvvrqs1588UXs2LEDBx54IObMmYObb775W8LKeUn4OPsB9MGPbHsVgFOuuuqqTzz//PN47rnnsHnzZgwNDQ"
        @"VRaeGDSF3soygQsm+itpCPmkQWCgUYhoF4PI62tjbMmTMHBx98MI4++mhcc801X4AfevwS/LL8cTF2HQrgEACLVqxY8eEtW7agv78f8+bNw3e+"
        @"853vArhHjE8z4S8dyHbLjphUZ4Ql0yZep4YqR2X7A+VzY5wKIgNUz5Mp5zJracJmvZYNylg3qviYil8yLoRhP+HLXCTuJ8TzMutpJoD0Lbfc0v"
        @"Pss8+ir68Pruti//33x4IFC3DNNdfcCeBp+DHnW4TwyOYPlnDJzReXt1x//fU9O3fuxI4dO7Bz50709vZicHAQmUwGhUIhqLKqRqipMyApRvLg"
        @"TCQSQbKoDFLI5/OBm07X9aCqQaXQ61pcB/s6tbpG+Pv3zv5r1PXb6s9X3V5ReW6O4wTnbFtbG2bMmIHu7m7Mnj0b7e3tOOigg/CpT33qO/CjXp"
        @"+GH4o8ogz4c5TLbADLrr766o9v2LABvb29mDdvHg4++GBceeWVVylel5wyDm0PDdo5sX05MBgozfYPR5M5FdxmUa6xSnkylRb993jCZj1iU8l1"
        @"praLlsU55eOd8Cs+LxYWT7cQFyjqLy8AsOSKK64456WXXkJfXx8sy8Ls2bPR1dWF7u5uXHXVVXcI0dkp/tid4g9Iw69EIPvqxMQMI60I3AzluT"
        @"iKGZyyskFS3JfvsVGsWp1AsSmcrIyQUXyvFprXyoHsm1QrludO8u+Hvfz9zTIDsXzsWTGBzStjyhiKLZEBf/24TRkDZqO4ljzrxhtv/MimTZuw"
        @"bds2jIyMoKOjA8uXL8cNN9xwE/ykyj7468iOEJcY/Gjb3coYUQhZIdJNpke4wVRxKNRg1ZQTmfBro/6PyNpmk0Vootxp5aLR9AhBSggX2jwAhy"
        @"tCJAtztis7uVP8mb1i4N7vlltu+cjGjRvx8ssvI5fLIZFIIJVKIZ1OY+bMmVi1atUa8ef3iR05IkzUfvhJUVmU1grSI/an3OED4vkOIUoFFDN2"
        @"5UHUJm6rs5W0eM/WFp/IUx13mu+fRoWm1ftvbwuN2+D33C+0HVOISUqcs93ivN4PwJxbbrmlp7+/H729vRgeHkYul4NhGOjq6sLSpUuxcuXKq+"
        @"CX0JJrLpvFGCXHAjVKTKZ5SHdZFqXNJV0hgOG8mHDRS6+KmKr7KixA1YIBqorMZBIaVBAb1TSUBTot8efMFLOGhcL3aaJY20e2js6J64Ty56j+"
        @"zHk33njjB3fv3o2BgQEMDg5iaMhvnJZIJNDR0YF4PI5kMolkMhk0XbvmmmvWhH5HXhEf1SWYFI9r4o/YImZJO8VjGeEGPFrMhAA/4cpDaUHSyf"
        @"wf7lXv0TTfP2aV5+29vP/MBt9f7ftXOz+cGrcfNf5o6j747Gc/25PP55HJZDA6OoqxsbFgrLBtG7lcDp7nobOzEwsWLJAT1i0AXhTXMlfQCVlD"
        @"qhdjTExOPRTXYExl7LKV98uxTbVUwhZIoYrrLCwc4Sgyp0aRmfRCY1Q4aOTgrLqQXGFayhnFfPhBAYvEzEIXf4bMmHWrHERq/R/Z+bMNgHbrrb"
        @"f2bNu2DdlsFiMjI8hmsyW1kMIhjFE+YVl91bb9kuILFizAIYccgquvvjoQqssvv7znhRdewO7du4P6SlE5No34oKXvuWTntmD9ot5tVvv+1fZB"
        @"s9oshKMLg7OsSq27ap8fzr0K3672/9S7xhHeRvj9Uf9Pud9eC2pR2qhtRHWxjYr0qnZ8lPuOtT5f7jXl8tjCj5mmCcuyEI/HkUgkEI/HYRgGDj"
        @"jgAHkuj8LPzt8NP/RYiseM0MRWjmEFjC/5oi7qe4pVo45T4efD1kdYbBrtJ1MtT6amA3SyCU25GYoUGrmjdSEySeE+my0smi4UI9C00GyqnNCY"
        @"EX+OfJ0hLI82IWyWsi0LxbWVWsx3fdWqVT2XX375GsW3qosDNBX1X9xyyy09V1xxxZppbrFU66NQbcZcrWppvIproNrn1zvjbtSVVa+Fp9Uw63"
        @"Qb+PxqA5FZ5fl6XH9RawV6ld9R7flChW1HWQQyVyWnnMdyDcVVxg21MooqDkBpdJhdRUgKyntUMYqqM1bJaqmln0xNdcumqtBoZQ46PSRGqtsL"
        @"ykC/n3ChzROWTaeweMIN2KJydFS3nVHG5E6h2CVUPTBkAMBIle+fQDGSRH6O6me1ML6VqvoHJhp0DVQbaJq52FrTwmADx0cUY3UISRTZKr8h2a"
        @"AweA0OhPoE9r1Xp9A0IjaFKr/VqGHgqlXIKwlNJSGrdFxW234uYkKsDuQmouuGSfHRMb4kfznrpZwoeaHPKGfReGXcZ4gQmbAVVMsxO+Fz3MTe"
        @"x1NOBhfRNdKidoo8QIYU4YlHuNnUA87B+PBpV9kPhnJbXo+E3i+/Y158Vi0DoSooOorVqUeUgdCAHwBgiX0yWsMgWstAHD7RtNDB0aqoJW8CA2"
        @"QUmQaFZKDK821VBqahBn+nW6MQeE3Y51EDron6/evuBD7Pq8FimYiYOXW+36vxOKskVOp2CmXE2q3gCYHiGsspwhIlNKo7TbVayi3gRxW9rDVK"
        @"rNx7aj0G3Amc35NGaKodpNI89SJcYNK1kREDQlpYIHHFhVZNiS3lwMhFvDaGytFww1VcJaNiMLOUWUlMfL4amphTtqW69gYb3Ld6Ayd5va/1Gh"
        @"xIokhXeX6kyvPVLMKhKidSrEn7H3UMxMYErcHwRE2POAbKDayq4Ol1/IfVvr9Wx6Sm2rEV9TtqFaFy+7SWxe4oYZG3x0KeFiNi/4WtFCC6H4yL"
        @"8UmUXhlrpJJgaBVcml6FCUKl/3zCIjOZhKaSheOFZh/hQT+PYruBQTGwmPBDnOPKa8uVtzYiTF9132TFawrKttSDrq3KCSXj612xrTHFjaa67s"
        @"yQ1SbdbFYTBrpGXFr1rinUexBWW+OoZlFUs2hGany/W8bNk2lw/0zUAmpU6CsJSzOtGrfOY8Btwm9z6zj+qu3PQo0z+3ID+ywUc2tyKE2clGOZ"
        @"E2FpRK21VFpnqdT50q3x95cLa67nf5mQO3wqhX6Wa5rmiYE8DX+tZjb8dZtuMcjHa5xRqQEEhvJZ+QqzNzU5qtz6kobSNRn5XrnGs1t8nnT7yU"
        @"oIapJWIwOd3uCMZG8LTaOL/UYd7486SRMNHrfVBj4dTVhsrTB46DVub6IC0Khry53Ab6tVdOpxC1WzZsq9b1gRDTk5VK2aXMhyQWhC6ZQRkqiJ"
        @"drXMftRoxdRaddlDdG5g3UxGi6bSCRtet3GVwbyguNAS4mKFXB9OBYHVlYHPDrlO1MW4sOvOqCI0Mr/GgL+wbKCYfGULcVQrGViIXjOa6EAdHn"
        @"DrPVjcJgwAjUx2qn3feIP7J17lt+QbPG6rzairWZwTdXNOdKBvxEKrZVteA8dXuSiqWiY+jVp05RbgDZQmUKoL+rLqR9SCe5TQlCsBU24Nxq0i"
        @"go0Ie1PLxk/VZLawykpBaRMus25h0sq6aHLwjopCc8psV68gRvXsv1aXCKkl4a6Wg62cYBgNzrLrHQhbUXKkkd+v1SkAboUZYbl957bw++kNCs"
        @"FE3ufW8f83c41gItuvFqxRLrIrPHl1y7y2EPG8V0Fc7IhJdTlrJDyRivoNdpX/126VuExVi6acSacmXkqLIIOib75T2YFmlZ0eXh8qN/PUKwwk"
        @"e1pIGnU9aBOc7U70dzVjltvo59YzUOkNbKOe51v1/WpqtduE/2eiFkOtrtd6yp/U6k6LEo5q+7GSRVGpflilDpXlvkclgZrIPpzIMTethUYd5H"
        @"VFaLLKLFyWrulAqZ89HLmi12iBuC2yWFpdq6rWhLpyr3GbfGC6TT7g3Sa93qvDRVOPWNQj5K36fpU+V2/w9zX6/9ZzfLl13K/3c2p9vlpjsHqE"
        @"CSgfxuzW+Pm1WpReHccHhabCIKruPJnMCfhrNurailVmtlApdDJ8UjoVLJ9mWyStsGjcMqZzte01mutRywHeLOGYyPcvt5jeyIy/mVFftczGvQ"
        @"oz4krfb6JC0qhFUu8aT63rWbUOtm6N26nmOqvmHiu3jXpyYeoR4lp/1x5p4TvVhSZqJiGz7HPi9w2juI5jIboNQZR4lMt/qDcXoNGif82svltu"
        @"pubVOBDtKYFpJKR3ImLbyoG0UddYtd/brDWIiaw/NWP/uTW+r1YRrXff1tKquB43Vvhxu4zoeDV8pup1icp78ur4fxs5fyk0ZXacrEeko7Shma"
        @"HcLvcH6hEHoNag2OwJ1xjqHByaMRh6Tfy9rQq/nsgg1khmu1dmAjTRWXq1z671+7VCSOopFe82aN2Ue9yp43iI2n61EjTV8lDKCVFUNZNacl9q"
        @"nbDUm9m/x9Zj9lWhkWs1qsLb8NdrXBTDV+OKwHiKC63e7Od6/7RGhaKZrqNKawgTOcndCf5fE53NT8QirGV/1TIoT3SgbnQgbeb3a2SgnmhU2U"
        @"SsmXqE1qnzmCyXsFnL96sl4TEq7wUoHzVWy7pTJSuq0fByCs0EkGIj3WcuilWXsyjm1mghcUIVt9lEos1qHQj3VDBAuQPRrPEgb/RAbdZicxi7"
        @"zu9Rr9DVk/BaT1RYsyyCat+vWvhzrQN1q9aYGrU47TqPz0pCW0uQQLWwabfK76onuCTq+9UStl13vxgKzcQGD7WPQxzjfZ1RUVeq4KjRH0aVP7"
        @"BRN1o9ZeYnMhC7VbZtt/hgtJu4rYlUN65VqOuxPOrJlrZbfOw7de6fiSQ9NiK0E7Fqmmn1ug2cO/WKSNiiqcXirMV11yz3615jX7NoEGFxFJSL"
        @"7Egn823C4c0TEY1WL67VGrLZjO/nteB3Nfr51aK26nVN1lumpB4hqzSDbXR/TcSn34yotHqOvYlEFdbq+nMncE7UO/svN9BXW2Op9FytFozXxH"
        @"N+UonMviw0qtjIApajKAYEqFUBpNgYZQ6MyfKn7YmorIl8TrPDs2tdX/Aa/D21Dj4T2QfNKCEz0UE6/Lp6hHqia0iNVF6oN7mykqUyEYup1olC"
        @"LRZGudc3IsSNHHsUmj0oNjL6zIIfgaZWTHaEhWNgfGRZrVZOozP/WrbfyurL1V7vNPj7mlkrrZaBphGLZiL7q9l5Cs2yaGpZI2pWHbB6JgITDb"
        @"+u9BluA/uqHovPq+F9LupznU00YXbSLPRTaIrkUKwWIAtVWspzcZQ2iAqv17RSaCY6y3UbHLiaZTW0onJBLQNlrQN5rULSjPDqWgbBiezPiVhf"
        @"Xg2/qxl5KI2IUTULoZaBeiJWTz1CVC2PJuqzyoVEN2MyMeVEZjoJjRqJlkNxzSaGYmVl6VZTDwxjDwtJIy6oZn1+q0vA1CsEzSyB04pggma6L5"
        @"pR4qXce2sRgYmWyJnI+2otelltwJ1Iwmqt1lCt/407QWurVouqFcfaHuX/A8mjVEfRwgdEAAAAAElFTkSuQmCC"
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
// 流体炫光边框：发光阴影 + 沿对角渐变描边（本色->近白->本色）
- (void)strokeFluid:(UIBezierPath *)path color:(UIColor *)color ctx:(CGContextRef)ctx {
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 20.0, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextAddPath(ctx, path.CGPath);
    CGContextSetLineWidth(ctx, 1.8);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    CGFloat r, g, bl, a;
    [color getRed:&r green:&g blue:&bl alpha:&a];
    (void)a;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    // 高光更亮更宽：本色 -> 亮色 -> 近白 -> 亮色 为一个周期，整段重复铺满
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
    CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, locs, 17);
    CGRect bb = CGPathGetBoundingBox(path.CGPath);
    // 无缝无限流动：渐变总长 2*diag、周期 diag/2，相位偏移一整周期与 0 完全重合，取模不跳变
    CGFloat diag = CGRectGetWidth(bb) + CGRectGetHeight(bb);
    CGFloat cycle = diag / 2.0;
    CGFloat inv = 1.0 / sqrt(2.0);
    CGFloat startOff = -cycle - _flowPhase * cycle;
    CGPoint start = CGPointMake(CGRectGetMinX(bb) + startOff * inv, CGRectGetMinY(bb) + startOff * inv);
    CGPoint end = CGPointMake(start.x + diag * 2.0 * inv, start.y + diag * 2.0 * inv);
    CGContextDrawLinearGradient(ctx, grad, start, end,
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(ctx);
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
    CGFloat shellW = MIN(CGRectGetWidth(rect) * 0.62, availH * 820.0 / 1612.0);
    CGFloat shellH = shellW * 1612.0 / 820.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    [WCDevShellImage() drawInRect:shell];
    // 屏幕内沿（素材坐标换算）
    // 裁剪图坐标：原图裁 x250-1070 y250-1862，屏幕内沿 x322-998 y322-1792
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 72.0 / 820.0,
                               CGRectGetMinY(shell) + shellH * 72.0 / 1612.0,
                               shellW * 676.0 / 820.0,
                               shellH * 1470.0 / 1612.0);
    CGFloat radius = shellW * 88.0 / 820.0;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat boundsPct[6] = {0, topSafe, writeTop, 100.0 - writeBottom, 100.0 - bottomSafe, 100.0};
    NSArray<UIColor *> *colors = @[WCDevSilver(), WCDevIce(), WCDevJade(), WCDevIce(), WCDevSilver()];
    {
        // 区域颜色加深：深浅模式都压深（浅色压得更多），填充才够浓
        BOOL darkMode = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        CGFloat fr = darkMode ? 0.72 : 0.42;
        CGFloat fg = darkMode ? 0.80 : 0.50;
        CGFloat fb = darkMode ? 0.88 : 0.60;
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
        [[colors[i] colorWithAlphaComponent:0.62] setFill];
        [path fill];
        [self strokeFluid:path color:colors[i] ctx:ctx];
    }
    // 左右安全区红色：0% 只是一条线
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 1.0, CGRectGetMinY(screen) + 1.0,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 2.0);
        [[WCDevRed() colorWithAlphaComponent:0.65] setFill];
        UIRectFill(r);
        [self strokeFluid:[UIBezierPath bezierPathWithRect:r] color:WCDevRed() ctx:ctx];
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
        [[WCDevRed() colorWithAlphaComponent:0.65] setFill];
        UIRectFill(r);
        [self strokeFluid:[UIBezierPath bezierPathWithRect:r] color:WCDevRed() ctx:ctx];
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
        @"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",
        @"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",
        @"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",
        @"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",
        @"iVBORw0KGgoAAAANSUhEUgAAAPAAAADwCAYAAAA+VemSAAAABmJLR0QA/wD/AP+gvaeTAAAafklEQVR4nO3de3xdZZkv8N/z7mTn0kt6S5PstKGFtmkJbS4NVEAHi4DCHGVgJJeq6GFGOqCOhzkzAxbnEB1FdLyMigcRHf2okHQzgsoZwAswHEAplFxaSlta6CXNTtL7Jdd9eZ/5o3BOh4E2l7XWs9baz/ffJu/725/uX9bae71rvYBSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSskg6gBqfFmaztKdjOQydT6AKBhYAfBaAWQAKQcgHowCgAoDzxzc6jQA8DMIwGCMAhgAcBmgPAbsZvBeWX9xWXru5hcg6/uLUuGmBAyLe01VpTebTYGoEUCyZhYD9TBw3NnJ3Q3n1dsks2U4L7HPxvq6FbO3XGLgWgJHO8xYWwC+MMbc2lFbvkg6TjbTAPtXCbCoTXX9HxHcAKJDOcwbDxGhpiNX8ExGxdJhsogX2ofv3bJqZk5tZz8Dl0lnGh3+TN0pN1yysPSqdJFtogX0m3t1ZbiP8OIDzpLNMDG/mND7QXFGXkE6SDbTAPvJAYuMcg8j/BbBMOssk7Uga8+7rS6v3SwcJO799KZK17uWNuUSRXyP45QWAxVFrH7qXN+ZKBwk7LbBPFPXmfIUYF0rncNDFRYnIl6VDhJ2eQvtAa6K9nkAbEL4/qBbGXtxUuvJ56SBhFbY3TOAwMxHoHoTz/8LAmu8wsx4oXBLGN02gtPV1XgWgXjqHi86P93VeKR0irLTAwozlv5HO4DYGhf41StFTG0E/O7CxLDcV6QYQkc7iMstpnq/Xhp2nR2BBucmcDyD85QUAY3IpYKvKgkELLInsKukIXmGLC6QzhJEWWBCDqqQzeIaCujTU37TAggywQDqDhyqkA4SRFlgIMxMDZdI5PFSu14OdpwUWcv/hDdOQHV9gvSn3wQOvTJEOETZaYCnDBdOlI3huNFUkHSFstMBCIsSiz7WSYMnOkc4QNlpgKYZj0hG8Zg1n02d+T2iBpTAtkY7gNQOzVDpD2GiBhRjwRdIZPEf8LukIYaMFFhDfsiVqgdXSOTzH9D59SoeztMACeEb6/QTMls4hYM70vsgV0iHCRAssgMn+tXQGKcTI2tfuBl0Z47H1PR0XM+FZ6RySiPHuxvLa56RzhIEegT0U37IlysT3SOeQxoT7frzrqXFuvKbejhbYQ3Zm6k6Alkvn8IFlhdEZ/ygdIgxCfQr9QP/mEkqnVhnQUjY0j5mnE1DIwFGA+w3MdkbmpabYyq1uZ2lLdN4I8L1uzxMkBNzYGKu9z+154r3t52YYKwEsAaiEgBkMDBHRcbK8DzBbRyPYEMQH0YeuwK29HQvI0n8H2WvGcbR7HaB4JmLu+0jJitddyPQpYnwb2XXzwlhkQPyZprI6xz9WtPVvPIes+SQzXQfg7DH+WhczfgmDnzSX1e52OpMbQlPgeG/7uZbxjwBdjYkXxYL430B8pxPPMn4ksbFwiCNfY8KnJjtWqBHfPYXtrR+M1Q9Ndqj4vvYLLdE6EK7CxD8iZgD6pSH7vxrK6l6ZbCY3Bb7AP+3rmhLlzF1gugkOHuEI9LgF3dkcq35mvL/LzLS+v+tPYfmbABY7lSnkdsDQ3zSWVP/bRLYobU10vceA1zH4Aw5mSoPoniTR564vrR50cFzHBLrAbfvaq2HoQbhYEgZeINC/pHLTv/5YcX3v6X72gf7NJcamrgXTjQBq3MoUch0E/kEmkvvwmpLl/af7wda97TGTgw8x6AYA57uYaQcsX9c0r67LxTkmJLAFXt/TfhkTPQxgqkdTWoBeBdkusNnFjKNk2BJjhgUqCKgFsBT6OdcpGQBbGeg0wF4mHGVLxhg7k4EFYKrByT/cXl1JOWGN+bM1pdVPejTfmASywK09HRcR4XcACqWzqKwyCGMv89NeT4Er8E/7uuZGrW0HUC6dRWUj6jM5ydqGuRf0SScBAraQo4XZRK39GbS8SgyXcirn/jjHffFRKVAFXtbbtQ6A3s2iRDHRpZnexbdK5wACdAod7+mqtGS7AORJZ1EKQNIQ10pfJw7EEZiZKUP2h9DyKv+IWsb3pZ91HYgCr+/tupGAd0vnUOo/o/es7+38C9EEkpOPxQP9m0tMJr0NwAzpLEq9jSNJY5ZK3Qjh+yOwSafvgpZX+dfMXM58RWpyXx+B44mXVlqYFxCAPzQqq1k25qLm0uoNXk/s22K0MBsL8z34OKNSbzBk+XstzJ6/V31bjmWJrk8AyJoNsFXQ8cqlia6Pez2rL0+hf3Vg27SR1PD2LNt+UwUcAfujo6i8ZmHtUa/m9OUReDg11KLlVUHDwNzRPPq8l3P67ggc735pkY2Yl6GLNlQwpQyb5Q3l1du9mMx3R2AbMd+GllcFV66F/bpXk/nqCPxAT8flhvBb6RxKTZaFvXJNbOXjbs/jmyPwU/xUjiF8SzqHUk4wMN/0YiM33xS4r7foZgBV0jmUcsiyokTOWrcn8cUpdHz/lqk2ndwJoEQ6i1IOOpDOG1300dnvOu7WBL44AnM69ffQ8qrwKc5N5t3i5gTiR+B4b3uxZXoNwDTpLEq5YMBGchad6RG5EyV+BLZMt0PLq8JraiSTdu3xO6JH4Id3dcwYzUM3vHu2s1ISTpj8zPyGWfXHnB5Y9Ag8mkc3QMurwm+aHYl8wo2BxQp88tYrvllqfqU8Rfi0G7cbihW4snfTxQDOkZpfKU8xFlUmOt/l9LBiBTawTu4ip5T/EV/p9JCSn4Hd3E1OKd8hF97zYgVmPX1WWYcWOT2i5BFYV16pbFPs9ICSBS4QnFspCflODyhZ4JTg3EpJcPw9n+P0gGNFwGF97pU7RjJp7Bw8hH0jx9A/OoD+5CAG0qMYyqQwatMgEKImgsJIFFNzoijJm4LSvGkoz5+ORYWzkR8Re1uEHB92ekSx/ykG9kIL7JjDqWG8cKQbm070o3v4KDLMp/lpRjpjMZRJ4WByELuHjvy/f4kQoaJgBlZML8MFM8oxM1c/6TiH9jo9ouCfWnoZYH3u8yQwgM0n+vDkwdexY/AQ+LSlHZsMM3YNHcGuoSP4df9WLCmcjffNOQdV00vkb10LOAZtdnpMuSMw2z8SkejObkHWcSyBR/e/ip4R1+4VBzNj++BBbB88iPn5RbiqZAmqp+tJ00QR4wWnxxQrcMSax22EGT64JzlIDiQHsb5nM14Z8HYzvO6RY7h3z4tYMrUYTbHlKM3Te1DGyXLG/sbpQUXL05boeA7ARZIZgoIBPHnwNfyqbyvSbEWz5JDBtWVVuGT2Qv3rO0YMPNscq32P0+OK3k7I4O9Lzh8UA5kUvr/nBfyid4t4eQEgzRbxxGb8YM+LGLJ6NXAsDPP/dmVcNwYdq8iRvPUAd0tm8LvDyWF847VnsPl4n3SU/6LreC++8dqzOJIalo7id3uPxuy/ujGwaIEbqqqSIHi6l0yQ9I6cwNdfewb9owPSUd7RyYzPos/HGaUx8Lm1VO/KqYr4M7G2ldb+HOBnpHP4zcHkIL69+w84mh6RjnJGR1LD+Pbrf8Ch5JB0FN9h4OmmsppWt8YXL3ALkWWi6wE4/rygoDqeGsV3d/8Rx1Oj0lHG7Fh6BN/d9TxOpJPSUfzkGAifIKLJX6B/B+IFBoDmstrdRHQNgOC8Y12SYcYPuzfiwGjwjmb7kwP4YfdGWNferoGSAqihuax2t5uT+KLAANBYVvMUQGsA8v85o4se6duKnYOHpGNM2I6Bg3j0wDbpGMJohEGNTbEa1zfq802BAaApVvMQg64gwNtVCj6xY+Agfndwp3SMSXts/w68PuT4uv2g6DfA5c2xmoe9mMxXBQaA5lj1M8ncTA0xPymdxUtptmhNbEIYzj6ZGQ/0bDrDDRWh9HuTk6ppiNU869WEviswAHysuL63IVZ7GUBrAZyQzuOFJw6+HqpLMYmR43j60OvSMbwyxEy3bSureX/D3As8vWDvywIDABFxU6zmB0xYwcDT0nncNJJJ43cHdkjHcNzj+1/FqE1Lx3DbvzOhqrm85qstRJ4vk/Ntgd/UXFa7e3tZzaUAPg9Afh2hC54+vBtDmfAtSRzIpPDc4T3SMdxiCVi3razmfW5/03w6gVqLvj7R/ucM83OAHX+2kJQMM27f/ttAXfMdjxm5BfhS5eUwgXqnnVESzB9vKq9rkw7i+yPwqRpjdb8gwseBUHzXAwDYMtAf2vICwNHUMLYNhuqiAgO4wQ/lBQJWYABoLKuJM+OL0jmcsuFI+O/lCNNrZOI7mmK190vneFPgCgwApbGjX2I4/3QDr6XY4uXjruz77CubjveH5ZLShkjpzjulQ5wqkAVeTavTYPorBPxUetfgYaR8cH+v20ZtGnuGj5z5B/3NwvLaBmrISAc5VSALDADN5TUdBPxSOsdkbB88KB3BM9sHgv1aCXioaV5dl3SOtwpsgQEARN+VjjAZ3cPZcwPW3oC/VgvzHekMbyfQBd5aWv00CAnpHBMVppVXZ9I3GtwFdQTs21624jnpHG8n0AVuIbJgekI6x0Sk2OJwalA6hmcOJgcD+0UWM34vscpqLAJdYAAA2xelI0zEYHo0q+6bzTBjKBPMm/3ZYKN0hncS+AITIrulM0zEiPXVl5meGAnoumgD7JLO8E4CX2DABvLG05EQrn0+k6C+Zsqwb6+BBb7ARBSuVbbKdzI+fo8FvsAZtrOkM0xEfiRXOoLnAvuaDWZKR3gngS8wES2UzjAR+SYiHcFz+SaY+w6T9e97LPAFBnC+dICJmJKTF7Zb7E4rQoTCSFQ6xsQQ+/Y9FugCxzkeIeBS6RwTkUsGs6OF0jE8Uxydgoh/P0qeFgGXtjD7siu+DDVWmZ5F72UgsBvWlkSnSUfwTElecF8rA/PO7etwfGdBJwS6wGToM9IZJqOisEg6gmcqCoL9Wi0bX77XAlvgtkRXHYAPSeeYjMrCOdIRPFM5tVg6wiTxtfF9HTXSKd4qkAV+ip/KAez3EbBner3VgimzEM2Cb6PzIzk4q2CGdIzJImv4R/fyRl9dCwtkgft6i+5AQL99PlUuGZw3rUQ6huuqp5UG9gus/4zqZvRF1kmnOFXgCtza09lIoNulczhl1Yx50hFcd8HM8LxGZtyxPtH5UekcbwpUgdsSHR8h4p8h4KfOpzp3Wgmm5+ZJx3DNjNwCVE6ZKx3DScTgH63vaW+WDgIEpMBxjkdae9v/AcDPAPjqM8hkRYhw6eyzpWO45rI554RxwUqUiX7elui4Xfr6sO8L3NrbsSDTu/gJYvoiQnTkPdV7Z5+NqUFdpXQaUyNRXDyrQjqGWwyAL1X2dj7Z2tuxQDKELzEztSU6byTGJgIukc7jpqiJ4LK5i6RjOO7KkiXIC+j657Ei4BJibGnt6bw1znHPLyn48ojWurc9Rjl0P4D3SmfxSoYZd+18Gj0jx6WjOKI8fzpuW3RJSL59HhtifjIZtR/9WHF9r1dz+u4IHO9tv4RyqBNZVF7g5Gfhhthy+PjW0zEzBKwpr86q8gIAE10aTUU6WxNdni279FWBW3vbP2yZfgMg6Mt2JmTxlNm4Yk7wT6WvKl6KhYW+vYXWVQzMJfBv2xKd13oxn28KvL63czUx3Q8gvNdUxuCDJctQOSW4SyyXTJ2DD8xdIh1DGOcD3LY+0fl+t2fyRYFbezsWMPPDAML3Vew4GQJuqFiJ4ugU6SjjVpI3FX9ZUR/Gy0YTkcvg9W5/Qy1e4BZmQ8w/BRDs21UcNC0nD59ZeGGgFnjMyMnHZxZcGMrLYZNQBMZP3LxWLF7gyr7O6wHy5b2WkuZEC/HZBRdhRm6BdJQzmpVbgM+efRFmRf2f1WsEXLKst2uNi+PLiW/ZEuWZydcYCM9iWYcdS4/g7l3P+/byUln+NHx6wbswMwB/aATtNUeiixuqqhx/sr3oEZhnJZu1vKdXlJOPW86+GCuml0pH+S9qi2L427Pfo+U9swo7M3mdGwOLFtgCayXnD4rCSC7WnnUBroudh1wS/9SDHDJojK3AJyvqURAJ90orB93kxqBip9Dx7s5yG+FuyQxBdCA5iAcTL+PlE/0i81dOmYOm8hUoyZsqMn+AWU7z/OaKOkd30xT782kjfCW0vONWHJ2CmxesQtfxXjza/yq6R7zZd7eioAh/OrcSy314Kh8QhiLm/QB+7OSgYgVm4guJtb8TVT29DCuml2HL8X48cfA1vDp0COzw9p2GgCVTinHZnHNw7rRQ3dMrg+wqhKXAYDpPbO6QIADnTS/BedNLcDQ1jBeO7sOm4/3YM3xkwnvxRoiwsGAWVkwvxfkzy1GUk+9s6Kzm/HterMAEqgCyaINcl83ILcAVxYtxRfFijNo0dg4exr6RY+gfHUDf6AAG0kkMZ1IYfWOLzzyTg4JILqblRFGSNxUleVMxv6AIiwpnZ8WD9mSw4zdHC36FyNm52t0DeSYHVdPmokpPe32GHN+IT/KaRKgejaPUGDj+npcs8JDg3EpJcPw9L1ng/YJzKyXhkNMDShZ4p+DcSnmOQDucHlOswARslJpbKSEvOj2gYIHpMam5lZLAJvOo02OKFfi6surnALwqNb9SHtuxraTuBacHlTsCEzGAe6TmV8pTzN9tIbJODyt6b1pBbsGPAPjzTnWlnHPCFNifujGwaIGvLl56Ag4v7lbKbwj4YcOselduGxO/O9wQfxl6FFbhNTBqzF1uDS5e4IayugPM+JZ0DqXcwMRfu7602rVFS+IFBoBIbvTrAGQeMaGUSwjYX5hT+M9uzuGLAjfMrRoA85elcyjlJEv44hvf87jGFwUGgJLYsXsAvCydQymHbD1emvmB25P4psCraXWamG+RzqGUEwh0y1qqT7k9j28KDACN5XW/B+P/SOdQalKIH2mM1fzGi6l8VWAAQE7mfwAYlY6h1AQlkTF/69VkvitwU0n9awDdLZ1DqYkgxnea5tV4tsbfdwUGgILc/C8Q0CudQ6nxIGB/NAlPr6b4ssBXFy89AabPS+dQajws4dZrFtYe9XJOXxYYALbGqn8CYIN0DqXGhl7aXlrjyg0Lp+PbArcQWQP7KQCO34KllMMsG/qUG7cLnolvCwwADbGVL4Hh+V81pcaHftxcWi1ytujrAgOAzcm5DcAR6RxKvYPDSUPrpCb3fYHXlCzvB+g26RxKvR1m/ns37zY6k0BsD8jMtL638wkAq6WzKPX/8TONZbWXvPF4KBG+PwIDJ5+fZdjcBF2hpfwjaQh/JVleICAFBoCG8urtBPqSdA6lAICBLzSU1b0inSMwBQaArWXVdwLsySJxpd4R0RORsh1flY4BBOQz8Knive3FlqkDQLl0FpV9CNhHxHUNZXUHpLMAATsCAyefoWUsXwdgUDqLyjqD1pgP+6W8QACPwG9q3df+PjL0MIBpHk1pAbwCoAvAbhCOEdiCTZEFVxChFowqALq9vTMyAF4Go4OIukH2GIMMGEUAFgCoAbAM3h2EThDR1Y1lNU95NN+YBLbAANC2r70ahh4EsNi1SZieJ+J/GTXmV2e63nfy9N5cA9i1ANW5linU6CUC35tB5uE1sfqDp/vJB/o3l0Qy6Q8x8BcAVrkYaofN2A+vmb9yk4tzTEigCwwAjyQ2Fg5Szl1gvglAjoNDP2ZAdzbEap4d7y8yM7X1dV5FjG8CWOJgpjB7lQi3NJbVTmgDsHii890WvA7AlQ5mSgP43hRk1n0wVu/LDekDX+A3tSVeWgaYLwC4FhM/jbUAHjFEdzaU1Ux6I6p49x8KbKTgKwA+O9mxQu6fTWZ4XcP8i4YnO1BrX9cqw3YdM/4bJn56nWbGQ0yZO9bE6rdNNpObQlPgN92faD8rQvg4mK4FUD2mXyLsZMaDEWPuayit3uV0prZE51qAvwf9fPxWaQJubozV3uf0wPf3bzo7krGfBPg6AOeM8dc6mfgh2NyfNJcv73Y6kxtCV+BTxXvbiy2ZVcS2kpnmAyhgYBpAxwB70MBsJ6YXG8qrt7udpS3R8ZcAHH+jBhrTDU3lNa7vjfVAYuPSCHLqLWwlYOYAXETACQDDAO1l4u0R8At++nZ5rEJdYL9p6+n4Ggh/J53DH+iupljN56RTBF3grgMH2bFY5naA26Vz+ECXOZJ7h3SIMNACe2gt1aeI6a+lc0gzlm9qqKpKSucIAy2wxxrLa58D8FvpHIIea5hX90fpEGGhBRZAbLL2udcW9jvSGcJECyzgaCz1OAOHpHMIOHCijJ+QDhEmWmABa6k+RcCT0jk8R/SEFxt+ZRMtsBAGZd/nQObnpSOEjRZYiCF2ffGI3xDI18sSg0gLLIQySEhn8Fomk9H9rhymBRaShDntrXJhRExZ95rdpgWWUjB8XDqC11LRyDHpDGGja6GFvPGs6xSy5w6lVGNZTZ70Y1jDRo/AQoiIs2wP5B4tr/O0wIIssFs6g4f2SgcIIy2wKHpZOoFXiLFZOkMYaYEFEWPSj+0JDIMXpSOEkRZYkMlNPoaTj08NO2tT/DvpEGGkBRbUMPeCPhD9u3QO1xE91VxRl3ULV7ygBRbG4G9JZ3Cf/YZ0grDS68DCmJnaejufJ+AC6Swu2dBYVnOhXkJyhx6BhRERR2BvRjg/C1s25rNaXvdogX2gIbbyJZzcxSFUiPifmkurN0jnCDMtsE+cfGIlnpPO4Rx+Zm7psc9Lpwg7LbBPrKX6VNQmr8bJHRCD7hWTyfuz1bQ6LR0k7LTAPnLtvFWHOM2XAxzcVUuETZzmyxvmVx2WjpINtMA+01xRl8gbpT8B8Jh0lgl41ORl/kSv+XpHLyP51BtblP5PYnwBQKF0njMYAugfGsuqv6XfOHtLC+xzb+y2+FUwXQf/nTFZEMUzbG/7SKxuj3SYbKQFDoi2fZ1LEMGnwdwAoEQ2DfWB8CAyuLtpXs2rslmymxY4YFqYzbn9m6s4Y89n4CwQL2DgLCLMBGMqAVEGpgDIw/hPvYcAjBIwyEAShAFmHCFgDzN2EWgPIvTitpIVr7QQWedfnVJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFIqaP4D32wYf1bBlAAAAAAASUVORK5CYII="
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
