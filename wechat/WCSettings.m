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

// 机壳素材（夕熙提供新图 1320x2688，原样使用不扣图，缩至 440x896 PNG 透明底 base64 内嵌）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"iVBORw0KGgoAAAANSUhEUgAAAbgAAAOACAYAAABIfGZaAABz3UlEQVR42u3deXxcd33v//dZZtdotMuSt8TO6gQCWbiBEGy2lqSB"
        @"BIJzeym0FHqd0kJLID9ogWKbUpZSynpDodyWpYXGBi4NZYcQhyQkkJA0i8niJHa8ydqlkWY9y++P6Hs4Go9k2bEdx349Hw89LEuj"
        @"Wc7MOe/z+W5HAgAAAAAAAICnjcUmODrCMGRbA3jywGtZIVvhyHPZBAcXThs2bHAO9u/POuus0LIsny0JwGTc+vXrD/pYsmHDBp+Q"
        @"pII7pBDbsGGDJcluDKerrrrKPwz33yrJ3r59uyRpfHx81u8b/38wxsfH1dbWtt/3c91mIT8/2Mc9lN8f6O/MNonfR/x3c73mhW6P"
        @"xvs+0HNq9lyMAz3ewW6fue47Lr6N5nstc23PZtvyQJ/JZn/b7LEPtG2avZa5tkuzv4s/77ne72avt9nfHur718xcf9vW1ma+wiez"
        @"yRo/DIetZiEZbNiwIST8TuyAs9avXx+F2datW8PNmzfPGWIPP/xw63e/+13b93132bJlF4+NjblDQ0OqVCpWGIbh0qVLn++67pJi"
        @"sRjW63WrUqnI87zo723bdjs6Oi6W5NbrdYVhqDCc/fkLgkBhGMqyrOh3lmXN+tf8vklzx36/m+u28ds3u2/zb+N9zbyO/W4X/31D"
        @"oEe3n+/5NnvN8b+xLEtBEETPqfH25nEaX0P8b+O/N7e3bTv6XRAE852YyLKsOW8X/3mzbdN4m/keR5Icx9nvtvHX3+xvGrdHfFvN"
        @"9Z7P9bu5tudC7q/Z85vr8zXX6zfb2rzuhXyebduW7/uzPivNPg/NPnuNj9/ss9v4GY7/vfmd+Sw17kON+5NlWWE6nbZGR0fvLZfL"
        @"+yzLsoIgCJPJpDKZjBzHCdva2izP83bt3r37F5ZlWel0Ouzo6FBXV5f3xBNP/NzzvPr//J//0zr55JPnDMm1a9c6q1atMhss2Lhx"
        @"YygpJOCO4wpt8+bN9gMPPGBt3LjRa/z97bff3vrII4/0+b5/zkMPPRQsWbLkBfV6fcno6KiTz+dfVK1W3TAM7Y6OjtbGg77jONHB"
        @"ybKs6F+zo1iWpWq1KklyXXfWwbbx9vG/ix/gzP03HggbDxrNwqPxwNe403qep0Qisd+OG3/+5rU2vnYTzPEDTfx5WpYlz/Nm3c9c"
        @"wWz+b+7TbNe5ArTxQB7fdvEThvj9m+dnDobx+4tvU/P7IAj2ez2S5Pt+9N6b7+PPtdkJQ/zxzHNcSMjH77/xoG4+U+Y2zQ7ajdu3"
        @"8f2bK5jMbc370Bi2jcEb3/ZznZws5DHjr8O8J+ZzYZ53s89x/PPT+Hk172P8c2E4jjPrhNR8TuYK2sYTH9/393vN8f0n/vzNz13X"
        @"leu6+/3OfOaCIIieUzz0x8fHJ33f9wuFglUqlf47mUwOplKp3QMDA7eefvrptqT/PvXUU/deeOGFk437zKZNm5wHHnjAmgm8gIB7"
        @"hr+2TZs2mUDz42cvYRgmvvSlL60cGhp6lu/7F0paIekiz/PaWltbE0EQyHVdpVKpaKdIpVImBPxEIhEmEgk5jhMd5My/lmXJdd3o"
        @"wx07aDqNB3ezE8630zce1BrPsBt3brPjmfszB+fGA0L8NvEqp/Eg2Hhwih9wzX2av48/fuPBwBwk4wf0+OM3vkbzu/hjmu3bGHDx"
        @"oJjrbH2ug3z8tvFtET9gmZA2z6dZpdzs/WsWovGgagzpZu93fPuaQItX0o3bOf7Zin/f7GQofvBtrM6bVfLx4G28v8Zt1iy84iHT"
        @"7P1p/Gw0VkXNgjD+eTSfM7OdmlWM5nPUGIiNn9/4+xl/nLmq0vjntrGqNyeRJtBm7j+wLCs0j2neBxOWQRBE33ueJ9/35fu+5fu+"
        @"U6/X5Xle9HxrtVr0movFYt2yrIkgCG5paWmZDoLge8lk8q63vOUtj1mWVW9s3pzpggmO1+ruuAs4c5YSr9Isy9J//ud/dm3btu0l"
        @"09PTl1cqlfNc112Ry+US8SBLJpNKJpNeJpOJAs51XSUSCcd1XRNkViKRmFWxxUMufjA3O2f8YN144GhsCpmrOXK+Kq3xYDbXmfZ8"
        @"B5/5mpjilU98p40fGJo978bnN1eINQv+xgNYs2a3Zn83V7NXPGwaD0qNlUdjM1XjwW++59GsSXeu28S3XTwwGkOwsZm18fXO91ya"
        @"VVfzNXk3O7Fp1pzXGGjNmkgbH79Zpd14v/N9HhpDuVklOVezbWMFHN9P4u9vvGKKV4PNWljmC9JmTemNYR+/DxNu8b83AWcCfCbI"
        @"Qkmq1+vyfT8IwzAslUryfV/lclmVSsWtVqsKw1DValW1Wk1TU1P1MAwfsyzrzo6Oju+vXLnyzksuueSh+HZYv369e7jGGxBwR+B1"
        @"rF271t68eXN0JhKGYerTn/70haVS6VWVSuU8y7Kek06nC6YSS6VSymazXj6fVzKZVDqddpLJpBKJhOW6rpLJpBzHUSKRMCEXVWem"
        @"6oqfzTcLk2b9Pwvtd5qrMpuvD6jZgSvexNZ4UGjc6RsfYyF9enNVIfP12TQ7cC2kH2eug3mzSrLZtpjvBKJZn1/j85irAlvofTUG"
        @"2XwnLHO97gP93VxN082+b3bSMdf7ON9nYa5tNt+JVLM+4Lmqz8b3oDHM5vvcNL6OxhOKA50YNQv4+R5nrsq1Wb9ms1YT0+oS71M0"
        @"QWsqyCAITMCpVqvNquKq1Wo48zu/XC5rampKpVLJrVQqqlQqJghrYRj+wrbtX+fz+f98+ctffvtpp51Wjbd8rV27NjgeBqo8owNu"
        @"/fr1tiTbVGuWZelLX/rS6r17915eq9UuCYLgjHQ6rWQyqWw2q5aWFj+fz4e5XM5OpVJWOp22UqmUzFc82ExfWeOHqVKpqFqtRmdH"
        @"8f/X63XVajV5nhc1LZjvG9vgmw0safZvs2aoxp0gflYb70eKV3JzndE3HrRNpRYPi8aKsNlZabxfIb5jH2hgSbyqiN93/Kz6QOE6"
        @"VzA3nsHP1f/UbJs3niQ0HpSaPefGsIjfb+MJxVwH6saqP17FNT6H+Q7EjdVps76p+P/n6zOcr2+vcTs020bN+mYbt328pcAczONN"
        @"1PGDfbNtNNdnc74Ke66+YPN9Y8tBfF9rfP7xbdWsbzLe4hPvmjAtQ+aYk0gkohPwdDqtdDqtRCIRfZ9MJpVKpZRMJqOTbfNcTdB5"
        @"nqd6va5KpaJaraZqtRpWq9Vweno6mJ6etiYnJ51SqaRqtapyuSzLsh50Xff7hULhP6+++uot8arumd5fZz1Tg23r1q2WGfkYhmHy"
        @"gx/84IvK5fK7Hcd5WTqdViaTUSaTCdvb2/18Pm/lcjk7l8tZ6XRa2WxW6XQ6CjXzoaxWq5qamtLY2JjGxsY0OjqqyclJjY6Oanx8"
        @"XFNTUyqXyyqVSqrValHwxdrI92vWiA/CmO9MbyFnhM12yoU0TR3oNge63VwHBROIlUpFExMTGh0d1dTUVHQwa6xwD9QcdcQ/7AsY"
        @"XbfQ+5lvdOjBvg8HaqJb6PM61Od9qNtgoa/rQK85HmjJZFLt7e3q7OxULpeT67pzVo8LqcgX+h7N17ow130066ecbx9rdr/xsDav"
        @"1QSpCTzbtpVKpZTJZJTNZpXJZNTe3q729na1traqo6NDHR0dam9vV6FQUDqdjk40Z6q6KMwqlYpKpVI4PT0dTE1NhaOjo065XLbK"
        @"5bJmvn7S1dX1z9dcc813LcualqIRmeEzMeieaQFnmiJ9Sfr6179+2s6dO/90amrqEklntLS0KJfLBe3t7UF7e7udz+dt84HI5XLK"
        @"ZrNKJpMKw1Dlclmjo6MaHBzUvn37tHfvXg0MDGhoaEgTExOKt2Obas0MNGgc7RevYuJnqPGzvPgZ84GaPhbaVDffjj9Xv1SznXoh"
        @"t59rgIzpu0yn01HYjY+Pa2hoSFNTU4ft4IzjVyKRUEdHh3p6epTJZJRKpeR5nsx0m8a+qYWE1JFwKCdl87XKNE4liVey8dvEB9qY"
        @"VhrT6pRMJqMwNGHX19en/v5+9fT0aNGiReru7pYZV+B5nqanp03QaaYZMxgfHw9GR0edUqlkzRzvHk4kEt9ta2v7p3Xr1j1sgi7e"
        @"DUTAHd6qzTVNkd/4xjdOvfvuu18dhuH70+l0buaMJuzp6QkKhYKTzWbV2toanfEkk0nVajVNTExo9+7devTRR7V9+3bt27dPg4OD"
        @"Gh8fj9qwTWiZHctUafFRTfFqrbHpsVlTTrN5NE+3p1pBNQ6UMc0oLS0tamlpkeM4pnkkaqY9lp7/M7bJ5QB9T88EppnRNGlnMhnZ"
        @"tq1SqaRisajp6elov2u2Xz1T3p9mrQbzVXfx5td4JWe6JMwJZfx7M5rbVH+m6TORSKi1tVXd3d3q7e3V0qVLdcopp+ikk05SW1tb"
        @"dEIaCzlNT09rcnLSHxoa0vj4uDPz8+lcLvcvqVTqM29/+9sfiR2L/WdC0B3ze8f69ettM0lx9+7d2c9+9rNXh2H4wUwmk83lcurq"
        @"6vK6urrsQqFgt7a2qrW1VS0tLUqn06rX6xoaGtK2bdv04IMP6uGHH9bevXs1NTUlM9TWVGae50UHYxN28SG78Z1srp2usd9lrn6i"
        @"I7GzHu2DXWPfR+POZao6M0K1sblyoc97vu33VCYWH+ix5jo4HajaXWgT2kKf13y3O5TXeKifqbkGvRzsII1464fpp65UKiqXy7NO"
        @"Juc6aTwWw/pAn8X5mi3nO3FsDL7G/c0En/mK99/F+/NMP18ul1Nvb69WrlypM844Q2eccYYWLVqkVCqlWq2mUqmkiYkJFYtFTUxM"
        @"BKOjo8Hw8LA7PT2tYrFYymQyn+/u7n7f1VdfXZKeHLF+rI+6PKYDzlRtjuPove9979vq9frbksnkqS0tLerr6/M6Ojqcjo4Oq1Ao"
        @"KJfLqbW1VZZlaWRkRNu2bdO9996rrVu3anh4WMViUVNTU5IUDQ4xnbALGQzSLNjmqtiOtWrtSIdcfFSpCbK5mlwWspMfjxYSQkfj"
        @"JOVgm6MP1+ttDMv4PtQ4ybnx++N1H1pIADY2VTYGYeOX2QfjgZfJZKIBKpKUzWaVz+dVKBR0+umn65xzztHpp5+uRYsWyXGc6Fg5"
        @"MTGh8fHxcHR01B8cHHSLxaLK5fIj+Xz+2294wxs29vX1TR/r1dwxeZSZmcsWbty4Mfi7v/u7VWNjY59Np9MvzuVy6unp8Xt6euzO"
        @"zk7LtDnncjn5vq/du3fr7rvv1j333KOHH35Yk5OTUWVmAq1cLqtare43KCQ+OKTZ2WOz5sa5zp7nGjJ+vDedxcOuWV8CTlzzTfeI"
        @"N/Ufz6HWLOAPdDI816CluUIuvu/FmzdNX7kJu0wmE40Yb2lp0cqVK/XsZz9b559/vk466SQlk0mVy2WNjY1pYmJCIyMj4cjISDA8"
        @"POwUi0XV6/Wtvb29b/3zP//znx3L1dwxd9SZ6cj0bdvWe9/73n+cnp6+uq2tLdvd3e319vbaXV1ddnyUVa1W0+OPP65f/vKXuv32"
        @"2zUwMDAr0MzIx3gfW7Ngiwdas2HnzeaMxQeZAMCRCMVmq+c0nnw36zKIV3TxJQFN82U2m1Uul4sG9qRSKXV3d+u8887ThRdeqNNO"
        @"O03ZbFalUkkjIyMaGxvTyMhIMDQ0FAwNDbnFYlFhGH7iwgsvfN+rXvWqUnycBAG3/5mKtWHDBmvjxo3Bxz/+8Rfv2bPnb7LZ7IsL"
        @"hYL6+/v97u5uxwyHbWtrk+d5evTRR3Xbbbfpzjvv1N69e6MgKxaLUedpY19aYzNI4zyc+FlWfPTWXEwHr23b0Xy7+OCW+HBfU+E0"
        @"q2qocI5M089CplvM13x3MMPHj6UK4el4bE72NGeFasSX4YoPZDPHKzMFKQiC6N+FHIPi70Hj4t/xboP4l6nsUqlU1MVj+s67urp0"
        @"zjnn6OKLL9YZZ5yhTCajiYmJaArV0NBQsHfvXmt8fNyybfuRQqHw/re97W3/caxNKTgmjqozA0kCSbrmmmv+MJlMfjmfz6u3t9fr"
        @"7e11enp6LBNsiURCO3bs0M0336xbb71VAwMDqtfrZgTQrAEkjWu6Nc5Ri09IbbZzJhIJtbe3a8mSJerv71dfX59OOukk9fT0KJ/P"
        @"q7u7W11dXVGYmQ7emSW/ouADgLmC0HSjmMnZZkxAsVjU6OiohoaGNDk5qeHhYT322GMaGBjQ3r179cQTT2hsbEy1Wm3Oyi/e2hQ/"
        @"wTYDv+ITzhOJRBR0Zg5iZ2ennve85+klL3mJTj/9dEmKqrmhoSENDg56+/btcycmJuS67js++MEPfiIIgqgl7oQPOFPW3nDDDdkt"
        @"W7Z8znXdPywUCv6yZcvU19fndHZ2qqurS4VCQUNDQ7r11lt14403aseOHdFcjvHxcU1PT89aRSQebPE316yq0Bho3d3dWrVqlZ71"
        @"rGdp1apVWrp0qU466SQtW7ZM+Xz+KVdYBzuRGsDx0YpwKL9fiGKxqF27dmn79u3as2eP7rvvPt1///3aunWr9u7du9/jmZVk4ot2"
        @"xwPO3CaZTCqXy6mtrS1aFKOvr08XX3yxVq9eraVLl2p6elpDQ0MaHR3Vvn37gh07doSVSsUpl8v/ceaZZ/5/b3jDG3YdC02WT2vA"
        @"mQ3wsY997OSRkZH/sm17VU9PT7B8+XK7q6tLPT096urqku/7uv/++/XjH/9Yd999t1lfLVpdxAzvb1yJO16ix89iJGn58uU655xz"
        @"tGbNGp1zzjk6++yz1dPTM+dzbQzFg2lmpPkRwEJPbA80l9YE0VxGR0d1//33695779VNN92ke+65R48++uh+1V18CbjGeXbxoOvo"
        @"6FA2m1UqldKqVav0u7/7uzr//POVTqc1MjKiwcFBDQ4OateuXfXx8fHE1NTU4y0tLZe9973v3fp0h9zTduRdt25d4gtf+EL985//"
        @"/O8/+OCDH2ttbV3S19fnLVu2zO3u7lZPT48KhYKGh4f105/+VD/+8Y+1b98+VatVjY+Pa2JiIlo8NL72Y+N1zOL9aGeccYYuu+wy"
        @"XXHFFXr2s5+tfD6/3wcrvkK4OcshpAAci8EYH0cQX+4rrlQq6f7779cNN9ygG264Qffdd1/0u2brksZDzqzPWygU1N7erkwmo7a2"
        @"Nq1evVqveMUrtGzZMk1MTGjfvn0aGhrS7t27vT179riVSqVcKBTWvetd7/q3z3/+84mrr766fsIEnAm3973vfa8PguCrqVRKy5cv"
        @"9/v7+52enh719PQomUzqoYce0g033KC7775bM5MNNTo6Omulg/ggkvilakxQ9ff36/LLL9erX/1qvfCFL1Qmk4meR3w5rWYX5ASA"
        @"Z3LwmSZIw/M83Xrrrbrhhhv0rW99S9u3b4+CLb7AdGPQmfl0nZ2dam1tVTqd1qpVq/TKV75S5557rsIw1N69ezU4OKi9e/cGO3fu"
        @"tEulkjzP+8OPfOQjX129erW7ZcuWo17JHfUjugm3d7/73a+v1+tfbW9v90866SRryZIldk9Pj7q7u+V5nn7xi1/o29/+tnbs2KFq"
        @"tarh4WFNTk7Oao6MT85uDLbnPve5estb3qIrr7xSHR0ds95gAg3AiRR65mTejOaWnuzDu+GGG/S5z31Ot956634VXWPQmYnjhUJB"
        @"XV1dSqVS6u3t1WWXXaaXvvSlyuVy0dq+u3fvDnbt2hWOjo46tm3/0Yc+9KGvrFu3LvH5z3/eO5qX4TmqR3gTbuvWrXt9Lpf76qJF"
        @"i/zly5fb/f39Vm9vr7q6ujQ5Oanvfve7+vGPf6yxsbFo9FC8aouvU9dYYr/kJS/R29/+dr3iFa+I3sx4qEk0NwI4sas7SbP68X7y"
        @"k5/oU5/6lP7rv/6radDFL+tjJoybwX/5fF4XX3yxrrzySvX09GhoaMgsXh/u3LkzGBsbc/L5/L+++93vfpMkW9JRm0LgHO1wu/ba"
        @"a1+fTCa/2tnZ6Z900kn24sWLLTOgZGhoSN/85jf1wx/+UOPj49FQ1PgIyXq9HlVtrutGQXfBBRfos5/9rD784Q/r9NNPn3W9tPha"
        @"iIQbgBNR4+Tv+HUKV6xYode97nW68MILtXPnTm3fvj06xjZbDMNcOcS0nu3cuVPDw8NasmSJ+vr6TF+gZVmWValUgomJiXNf/vKX"
        @"T9144413SHK2bNlyVKq4oxJwq1evdr/1rW95H/jAB15fKpW+2tXV5a9YscJesmSJtWjRIvX09GjXrl362te+pi1btqhUKmlwcFDD"
        @"w8OqVCrRvDYTbvH24r6+Pn3mM5/RZz7zGa1atWrWyCCaIQFg7sAzlZopFE477TT98R//sc4++2zdeeedGh0djSq6+JSr+LXm6vW6"
        @"ksmk9uzZo927d2vRokVavny5EomELMuyHMexy+VyPQzDS2655Zbx97///betW7cucddddx3xSu6IB9z69evdL3/5y94HPvCB1xeL"
        @"xa+2t7fPCrfOzk5t375dX/7yl3XXXXepVCpp79690TXZzKRH8wbEq7arr75aX/va13TxxRfv10FKsAHAwjReJf2ss87S61//eknS"
        @"HXfcMeuK7PHBeWb0erVaVSqV0vj4uLZv3x6FnOu6TwaN49ilUqk+Njb2uxdeeOHjn/3sZ+9ev369u2XLliMackc04DZt2uS89a1v"
        @"9f/hH/7htOHh4R9lMhmtXLnSWrJkid3d3a3u7m498cQT+upXv6p77rlH5XJZe/bsmTWYxPS3WZalRCIhz/O0ZMkSfeUrX9G1116r"
        @"fD4v3/dnrbkGLFSzSyAdD1/xs3TgYCo6Uyzkcjm9/OUv18UXX6xf/OIXGh4ejgKr8YLOvu+rVqsplUppampKu3btUn9/v1asWGHG"
        @"SlhhGNqVSsWqVquv+r3f+73/fP/73793/fr19pFsrjxiAbd+/Xr7rW99a/i1r32td+vWrT/LZrPtK1eu1PLly+2enh719vZqx44d"
        @"+spXvqJ77rlHpVJJe/bsUbFY3O8SNqbt2Pd9rV27VjfccIPOPffc/QaPAAsJtMbVbea69Mjx8NW46AGBh4VWdCa4Vq5cqT/8wz/U"
        @"8PCw7rzzzmhwX2O/nLmWZjKZjFZZ6evri0LOcRxLUlgqlaxSqfQHf/7nf/6tt73tbSNr1651tm7dekRCzj1SJwN79+51wjAM/vIv"
        @"//KzhUJhxeLFi70lS5a4XV1d6u7u1tDQkP7jP/5D9957r8rlcnQh0sZwM4NFJOkjH/mI3v3ud0t6cmSkOZsADsSEmhkNZtTr9Whu"
        @"pVnotl6vP+OCwHT2JxIJ5fN5ZbNZtbe3K5VK7TcPqnFuFDBXRWe6hAqFgv75n/9Z559/vq655hqVy+Xo2BxvMZiamtKePXu0ePFi"
        @"bdu2Tf/2b/+mq6++WsuXLzfNmXa1WvX27NlTuOeee74o6UWbN28O9eSI/sMeckdkLzYjJq+++uprOjs7/3HRokX1U045JdHX16f+"
        @"/n5NT0/r61//un76059Gldvk5KTq9XoUcGaH9X1fbW1t+vznP6+rrrpqVj8bsNCKzYRauVzWfffdp5tvvlm33Xabtm3bpp07d0aD"
        @"mZ7pl0AyV7VIpVJavHixTj31VD3vec/TmjVr9OxnP1stLS2SFDXrU9HhYE8Qf/azn+l1r3udBgYGZo1WN6ueuK6rfD6v/v5+ZbNZ"
        @"XXDBBXrjG9+oRYsWRQNRHn/8cW/37t2u4zhf3bBhwx+vWbPGuummm/zDPUfusH+6zYXvPvaxj712z549/7Fo0aLgtNNOc5cvX271"
        @"9PTIcRx9/etf1/e+9z2VSiXt3r076nMzoyXj4bZs2TL953/+p57znOfI87zomkbAQnZKcyK0a9cu/Z//83/0jW98Q9u2bTsht8fy"
        @"5ct1+eWX65prrtFJJ5203zYCDnSy6HmeEomEtm3bpiuvvFL33nuvXNeV5z25SImZDJ5MJpXP57V48WJlMhm96EUv0pve9Cal02nt"
        @"3r1bu3bt0iOPPFIvlUqJfD7/jre//e2fOBLrVh7WPriZDkNrw4YNvY888sgNra2tLStWrLAWLVpk9/T0KJfL6aabbtJ3vvMdTU1N"
        @"ad++fZqYmIiqtsaRkqeeeqp++MMf6qyzzlK9XjfDTvmk4YDMyVC9XtdnP/tZ/dEf/ZF+8IMfRMOezZp9c10o8pn21ew1xK/7FYah"
        @"xsfHdccdd+jf//3fVa/Xdf755yuZTEZ92exbmLcamplT7Hmeurq69JrXvEY33nijdu/eLdd1Z7V+xEdY5nI5DQ0NyXEcrVq1SqlU"
        @"yvSB26Ojo/7ExMSat73tbd8YGhoaWbNmjXU4B50c7lM3+xvf+Ib/q1/96lPJZLJ38eLFfn9/v93V1aW2tjb95je/0be+9S2Nj49r"
        @"ZGRE4+Pj+03gNhvwlFNO0Q9/+EOdeuqpqtfr9LdhwXzfl+u6euyxx/Syl71Mb3/72zUwMBBdn8+yrFlXnzheRk02/ix+YU3TfOm6"
        @"roaHh/W+971Pa9as0W9+85vo4AQshKnYent79aMf/UjnnXdedEJpqjwzR25iYiJarOMHP/iBfvnLX6qlpUUdHR3q6emx+vv7rUQi"
        @"kbn77rv/aeaaoIc1kw5bBbd27Vrnuuuu8z/wgQ9cVa/XN/T29norVqxwzYjJwcFB/fu//7seeeQRjY+Pa2hoSOVyOQq3eLPkihUr"
        @"9P3vf18rV66MDlacXWKhlZvrurrrrrt0ySWX6L777ttvNYYT7sw71sRkRiUnEgnt3LlTmzdv1nnnnRfta1RyWFAlM3NdzVwup8sv"
        @"v1w33nij9uzZE50sxUe/1+v1qDVhaGhIK1as0JIlS8wJpl0ul/1isbhi9erV2//2b//27sM5qvKwBNz69evt6667Tps2bep/5JFH"
        @"/l9LS0tm5cqVdn9/v9XV1SXHcfTtb39bP//5zzU9Pa19+/ZpZqXpWauThGGo3t5e/eAHP9AZZ5zBSEkcUuW2bds2vfzlL492OFPB"
        @"nBhRZkmW9dvv52BaS6ampvT//t//0yWXXKL+/n765HBQIed5nlpbW/V7v/d7+va3v63R0VE5jjOrRcBMN0in05qenlalUtHZZ5+t"
        @"lpYWc9JpTU1NheVy+bKrr776m47jDB+upsrD9Um2JQX33HPPezOZzKLFixeHvb29dqFQUC6X0y9/+Utt2bJFlUpFQ0NDKpVK0YCS"
        @"+FljIpHQV7/61ajPbb6L+gGNB2zLsjQ2NqYrr7wyapI8UcLNshxZtiO5CclOPPmvk5BlP/kly5nzhKBYLEbbzPSdAAth9rElS5bo"
        @"+uuvV2trazTnMn45s3K5rKGhIdVqNd155526+eablUwm1dHRoe7ubqunpydIpVKJRx555G8PZ1PlU76T9evX2xs3bvQ/8pGPLKlU"
        @"Kn/Y0tLi9/f3O+3t7Wpvb9fevXv1/e9/X2NjYxofH9fk5OSsuW6m49L3fX3mM5/Ry1/+cgaU4KCZyafvfe979xvZdXwHmyXLdmQ5"
        @"jizXlWU7sh1H9sy/lutKtiPZjizL2a+yM60kjz32mK699tqoJQU42JC74IIL9K//+q9R64Dp6zYtdVNTUxodHdXU1JR+9KMfadu2"
        @"bWptbVVbW5v6+vrcQqHge553yWc/+9kXbdy40d+0adNTrnCecsBt3brVchwnHBgY+IdMJpNbsmSJ2tvbLXO17C1btuihhx7S9PS0"
        @"xsbGVKvVolQ3/W6e5+mNb3yj1q1bR7MkDql6s21bDz/8sL70pS/NWhzgeG8ikpOU5SSeDDjLlt1khKXt2HJs+8kgtB01Nl2adQY3"
        @"bdqku+66a78mJmAhIVev1/Wa17xGf/VXfzXnoJOxsTFNT09r586d+slPfqJ6va62tjZ1dnaqt7dXuVwus3379o2Haz7cUwq49evX"
        @"25s3b/b/+q//+swwDNd2dXUFfX19Tnt7uwqFgrZu3apbbrklemGlUmlW2WrC7eyzz9Z1110360oBwMFUb5Zl6aMf/ajK5XK0Pt5x"
        @"XblFgWXLcp6syuyZ6IpGVoaSJUsKLcm2JWemkrPtWSFntlW9XtcHPvABPlA45JDzfV8f/OAH9YIXvCAKOTNdwFxiZ2RkRLVaTb/6"
        @"1a+iUZWFQkG9vb1Oa2urn0wm17z//e9fc9VVVz3lKu4pBdzWrVsty7I0PT19XT6ft3p7e8O2tjYVCgWVy2XddNNNGhgYULFY1OTk"
        @"5KwrcZsQSyaT+qd/+idlMplZFzAFFlq9OY6jHTt26Prrr4/a/o/rcLMsyXIVWq4sy1EYSpZCBX4oP5RcJ6mEm5BlBZLvy7ICBdbM"
        @"qDbblizTXLl/Ffy9731P999/f7TWIHAwn0vT5fTFL35R7e3t0THdHPdNU+XExITGxsZ04403amRkRG1tbero6FB/f79yuVxYLBY3"
        @"3nnnnYmnrYJbu3ats3nzZv+DH/zgSyWtaW9vD3p6epx8Pq9MJqN7771X99xzjyqVyqymycaVSt73vvfpoosuitIeONiAk6Qbb7xR"
        @"09PTUbPI8X0gcZ5sirQtSd6T4RZacnNt6lq+Sr1nXKCu085T58lnK1XokhVacoPYZHDH/O3sKs60qPz0pz+dtW2BBQfKzMjKM888"
        @"Ux/72MdmjZA38zJrtZrGx8dVrVb10EMP6Y477lAqlVJra6s6OzudQqHgt7S0vGjLli3/+6qrrvLXr19/yH1Whxxwg4ODliSNjIy8"
        @"paWlRYsWLQrb2tqUz+c1MTGhn//85xofH1exWNT09PSsibVmRzrnnHP0rne9K2quBA7Vr371qxOjaduyn5wGMNPSYYWWwtBRKtWi"
        @"fKFTgZ1TqW6p5CVVU7tS+T6l8p0KYru6NXMfljV79zcnBr/4xS9+WykCB8kUL29605u0Zs2aqHiJd0+VSiVNTk5qenpat912m/bu"
        @"3at8Pq/W1lb19/dbyWQyHB0dfb1t23oqc+IOKeBmluTyvvjFLy6X9LJCoRDMtJ8qm83qvvvu0/33369KpRItxRUfWGKS/h/+4R+U"
        @"SqXYmfCUdqYgCPTrX/86Oks8vqs3W6FlK4z2l1Cuk5TrJjU9VlJttK5spU+F+hJpzFNlZEjJ0FY6kZvpl7NmB2WTaviee+6Jpukw"
        @"ohIH/xn97QCnT37yk0qn09HnKN5UOTExoUqlom3btunOO+9UMplUoVBQW1ub097eriAInvuP//iPZ2/evNlfv379IWXVIf3RTTfd"
        @"ZFuWpW3btr07m80Went7g3w+b2UyGU1PT+uXv/ylxsfHNTU1NWtgSfzyN1dccYVe9rKXUb3hkJnBJeZCuSfEa5YlWXascdGSnUjI"
        @"93wFlZoSlVDeWFG10XHZ1UB+NVC5WpPlPtmsGc5ckSRsMg/cHITMlB7gkCunmX63c845R29605uiY79ppjRz46amplQul/WrX/1K"
        @"IyMjyufzamtrU09Pj5/P59MDAwMbnkpW2YdwULG2bNniffOb3+wsl8uvy+VyYVdXl9PS0qJMJqMHH3xQDzzwQJTQZqUS0/EfhqES"
        @"iYTe8573cHaIw6JcLqter886SB+3Z8ey9NsB1KGkJ4f++6En3y9quvyEJou/0eTE/Zqa3qZ6MKl64CvUzPQAK1RoBU+OrpStZqud"
        @"lMtlTU5OnhDbE0e2kgvDUO985zujCeBm8JKp5CYmJlStVrVt2zbdc889SiQSamlpUXt7u5PNZgPf91/2hS984eSNGzd6h1LFHfQf"
        @"bNiwwZGkW2+9dXUymWzt6enx29rarHw+L8/zdOedd2piYkLT09PRWpPx6i0IAv3BH/yBzjvvPKo3HNZq7gR5pb9tBpIl2/Ll+pIC"
        @"R54bKnSnFCSK8hJVhbb35LTuMFAY+lFA2jMr9M010+hEaOrF0aviVqxYoT/7sz+LBpzEA65SqWhqakqVSiXKjnw+r0KhYHV2dgb5"
        @"fL6wc+fOVx9qXh30H2zdujUMw9D2ff/PWlparO7ubiuXyymXy2nnzp164IEHVKlUVCwWZ1VvZvh2JpOJqjf63XA45HI5pdPp6MB/"
        @"/J8aP3nwsGxbgRWqLl8Jy5UTZGTll8hefJKS/YuVaOtVaGWUdNJyZio127Jl2dbM5ZNDNbuIci6XU2dn54mzPXFEQy4MQ11zzTVq"
        @"b2+PLrRrFmQ20wYqlYoefvhhPf7440qn08pms+rs7LQTiYR8339LGIaJDRs2+Af7eTyogDMTuz/2sY+dbFnWi1paWsJ8Pu9kMhnZ"
        @"tq0HHnhAe/fuVaVSiRZTNiu4mxd66aWX6tRTT42GJQNPpQkkCAKl0+noAp7H+wE5DAOFYSCFT9Zitp1S6PlKJGy1ptqUm2xTz/gS"
        @"dRWXKVNsV4vbpnQ6JT+ozyyiYMvSzHJcYbDf9pSkvr4+FQoFmidxWAIuCAL19PToqquumtVMab5KpZIqlYpGR0f13//93wqCQJlM"
        @"Ri0tLXZra6svacWnPvWpNZZlhddff/1BhcbBVnC2JE1MTPx5LpdLdHd3+/l8XrlcThMTE7r33nujcKtWq1H1Fr9Mx9vf/vZZ17AC"
        @"ngrzuTr//PNPkEu9PHnC6AfBzNJcoUKrrrI3pVTWVr7FVbJUV6JYV0syoXw+qWq9KD+oyLHsmX6RQAp8hQr2OxiZbWkGg1HB4XCc"
        @"iErSX/7lXyqZTM5q0fM8T7VaTcViUZ7n6YEHHtC+ffuUzWbV0tKizs7OsKWlxZ6YmHijJD3wwAMH9YE8qICbaZ5M1Gq1/5FKpdTR"
        @"0WGlUiklEgk9+uij2rlzpzzP09TU1KyENsONn/e85+kFL3hBtDMBh8uFF154Ypw4haGs0FfoezNV2My0gcDXxPQejfqPaDDz3xrO"
        @"3q1R+0ENT+9UvV55smqbaaYMfW+megub3H2oiy66iA8UDnsVd+aZZ+oVr3jFrCrOFD+lUkm1Wk2Dg4N66KGHlMlklMlkVCgUrGw2"
        @"q+np6cVhGNoHOyfOXvh+FVqbN2/2v/Od7xQsy3p2Pp9XS0uLnU6nZVmWHnnkEU1MTKhcLqtarUYDS+LWrVsXvTDODHE4mGbul7zk"
        @"JVq0aNEJcT2zMPSl0Ffg1RUqlGOu6C2pXplUqbhPU1ODqpbHpdCTLGumty2U73kK/CBaqzJ+lu37vvL5vF72spdxEorD3tIiSX/y"
        @"J38SnUiZ68SZhZjL5bKKxaIefPBBVatVZbNZ5fN5J5VKhel0+sJPf/rTJx/snLgF33DNmjWOJN12220vdhwn29bW5mWzWSuXy6lY"
        @"LOqhhx6K5jQ0Tg3wfT+6KF68ZAUOB9/31dHRof/9v//3ibGeaSgFfqAg8OV5dQVh+NsQs92Z67+5M9eA++2+FniegsBTGPhPNlM2"
        @"nCiEYajXv/71WrJkyaz1YoHDdSL64he/WH19fbNGVJrFmEulksrlsrZt26bh4eFo8FihUPCTyWRqaGjoVQebWwd1JAjD0K7X62sz"
        @"mYxdKBSUyWSUSqW0Z88e7d69O1qCJd7vZl7YmjVr1NvbG42iAQ4Hy7KiAUxvectb1NnZeYJclSJQGHgKfU+BX1fg159svlQ407cW"
        @"mJ1WYejL9+sKg/pM06a/3zYMgkD5fF7XXnttdJJAwOFw7qee56mlpUWvfOUroxaC+BqV5XJZvu9r37592r59u1zXNQFnJRIJeZ73"
        @"2jAM3YNpplxo0lhbtmzxbrrppqzneS/OZrPKZrNOMpmUZVl6/PHHNT4+rnq9PmtwSdxVV10VlabA4d55giBQX1+f3vWud83q9z2e"
        @"y7gw9J8MN6+qoF6XV6/J9+oKAl9+8GTw+V5NQb2uoF6T59X3CzfpycucBEGgv/iLv9CKFStOiGZePH1e97rXRfusCbgwDFWtVlWr"
        @"1aLluzzPUzabVSaTsbPZrDzPe/anPvWpzs2bN/thGC7o7GtBn+K1a9fakvTDH/7wWY7jFLLZrJ/L5axUKqWpqSk9+uij0aQ9MzXA"
        @"9LN5nqfOzk79zu/8TpTawOFmJpVee+21es1rXhNdFf5YCeAjVQ1ZMmfAdQV+TZ5XlV+rKKhV5der8r0ngy0IfDUbVJJIJFSv1/U7"
        @"v/M7Wr9+PS0sOGJMa97/+B//QytXrtyvmdK0AHqep+3bt2tiYkLpdFrpdNrK5XJeNpvN7ty583zptwuOHJaAM1cOsG37RZlMJtHS"
        @"0hKmUiml02lNTk5qz549qlQqqlQqs5onzY5y8cUXq7u7mzNDHPEQsSxL//zP/6xnPetZUcg9nU1t5rGPVDUZzqroAoWBryDwZr5M"
        @"X1swb7idfvrp+tKXvhRtK5omcaT2Bd/3lU6ndfHFF0cnpiYvgiBQtVpVpVLRwMCABgcHZXIml8spmUzara2tLz2oE9+F3GjNmjWS"
        @"JM/zzkulUmppaVEqlZLrutq7d6/27ds3q3nSlJxmR3n+858vietL4chXcWEYqqOjQz/96U/1whe+UPX6kxOcn65FBY7FqQu2bct1"
        @"XdXrdZ1//vn6yU9+MqvjHziS+4MpeuL/j18rzvd9jY6Oavfu3XIcJ1rZJJ1Oq1wunxaG4eEbZGJZljZs2ODff//9Sc/zzk4kEspk"
        @"MnYqlZLjONqzZ090vbdarRYFnKRoQp+ZV8OZIY7GwTsIAnV3d+t73/ue/uIv/iIaiuw4jlzXPSqfw2Pts26utGzWg/U8T3/8x3+s"
        @"H/zgB1qyZAnhhqO2f0rSC17wAqVSqVmL8IdhqFqtFvXD7dq1K6r40um0k0wmZdv2+V/96lczGzdu9BbSD3fAT/T73/9+27Ks8L77"
        @"7luZSCRW5nK5MJ1O267rqlarac+ePdGTMs2TpnoLw1A9PT0666yzZr044GiEXD6f16c+9SndcMMNuuiii/a7orzrunJdV47jyLbt"
        @"aOTgoX6Z+3Ac5yndz+F6DvHXF59zdMEFF2jTpk36l3/5l1mjToGjdeJ30kknzVpez7T6mTlxvu9rYGBA1WpVyWRSmUzGSiaTvuu6"
        @"nVNTU+dK0lVXXXXAD+1CPtW2JO3YseOsZDKZzGQyfjqdViqVUrlc1sDAwKzS0gSc2WGe9axnqa2tjcWVcdRDzuwwr3zlK3XLLbfo"
        @"e9/7nn7/939fHR0dUdjFr3ZhdrJD/Yp3lj/V+zoczyH++gqFgl772tfqW9/6lm677TatXbs22l8JNxzNgPN9X6lUSuedd170s8bR"
        @"lEEQaN++fZqcnFQikTAhF6ZSKXdgYGCFJK1ateqAgeIu9Il5nvcCy7KUTqeVSCSUSCQ0NDSk4eHhKODiT9LsNM973vMkPdlc6bou"
        @"7zCOerOcaZ685JJLdMkll2jXrl2644479Jvf/EZbt27V4OCgRkZGoqku863BGF84PH67p7ufzbxW13XV3t6ujo4O9fT0aNWqVTr9"
        @"9NN14YUXavny5dHtuVQVni5mX3nBC16gr33ta7OaKM0VBoIg0Pj4uAYHB9XV1aVEIqFcLmea2X9H0pcX8lgLTpxisbi0UCiopaVF"
        @"iURCrutqbGxMxWJx1pMyT978e/75588qTYGjzRzIPc+TbdtasmSJlixZMus2ZgRX4/zNA+2o5nN+LHy+TRNlOp1uWpXFTz4JNzyd"
        @"n1PpydY987k0VVwYhlHLQ7lc1tDQUDQoyqx7vHfv3gU3ORww4MwCy9dee223bdtKpVKWqcQGBgbkeZ7q9XrUtxEfFZNMJrVy5UoC"
        @"DscE87mND4SSFPVbZTKZ4+a1xptI468ROFYC7qSTTlI+n1exWIz64cwAqHq9LsuyNDg4GF0SK51O25ZlqVAoPDcMw5yk0oYNGyzL"
        @"ssJDCrgwDC3LsnxJrfl8/nxJSiQStplAOzY2Fj2hxgEmQRCotbU1OlMm4HCsaHawP95WPSHMcKwHXHd3tzo6OqKAizdT1mo11et1"
        @"jY2NRc3piUTCmhlJueSHP/xh6hWveMX0gUZSLqiJ8qMf/WgwNTVVa29vz9m2rWQyqWq1qvHxcVWrVdXr9VlPzuxcixYtUmtrK+8o"
        @"njE7HYAjv6+Zi5qecsop2rFjR/Qz0/pgVsYaGRlRpVKJusXS6bSmpqaqH//4x6sL2W/thez05XI54fu+bdpAzRJco6Ojqlars0ai"
        @"xf9uxYoVcl2XCycCACImK+JTBRpHAddqNU1OTsYDzrJt2y8UCvkrr7zyPOm3y0geUsCtX7/ekaRly5ZdXCgUWl3X9RKJhOW6rsrl"
        @"siYnJ/cbXBJnRm2xwDIAoNGZZ56538/MQBNJ0SV0ZpoolUqlQtd1E3v37u2XDjxVYEEN9Q888IAbhqHlum40oqVSqahcLsu27ejJ"
        @"NC5LdNppp/EOAgCa6uvra1rZmUW/p6amNDk5GS3CkEgkFIahxsfHn/rVBG666SaToglJSiaT0eoIpVJJlUpFkvYbQWn+7enp4R0E"
        @"AMxiuqyWLl0aTf6ODzQxCxXU63UVi8WosDJfS5YsuewpB5xZZPnkk0/+PVMimidWKpWieUONTZQmhRlBCQCYK+D6+vqUTCb368aK"
        @"XyuuVCpFczzN0nPj4+OppxxwxvDwcMqskmBCbnp6etYSR6ZyMymcTCajCo6AAwA0Blwul1Mq9dusil/h2/w7PT2tMAxlusgcx9Ho"
        @"6Gj1sAXc2NiYZwLOtIVOTk7O6ntrrOLMJQ4IOABAM62trert7Y1yIt7NZaYLTE1NRdPPXNe1Pc9Td3f3eWEY5jZs2DDv1b0PGHBh"
        @"GFq2bSfN5FizDl+5XJ519e7GErO9vV0tLS28gwCApnK5nDo6OprlTrR4iLnKt23bSiQS1szVOpY88cQTyflWMZk34MIwtDZu3OhJ"
        @"au3p6bl4plpzzAM3Lq5s0tdUa+3t7crlcryDAIBZ4hO7G1v64ss9hmEYNVGa9VMdx9H09HTtxhtvPOD8swNWcPfcc49Vr9cT5ppZ"
        @"ZphmuVyelbKNi87m8/noOlQ0UQIAmjFLPzZWcCZTzFzr+BUzPM+z7rnnnlmZ08wBl+q65557VK1WQ3M1YJOs5XJ5vycSl0wmo98T"
        @"cACAZvL5/H7B1nh9uHq9PuuCxDMraR36Fb1NKM0E3KyrHptLi88VbvGAAwCgWZUmSYVCYc7fm6wxfXAm4CSF999/f+2QA87Yvn27"
        @"pCfbPU2ZaK7X0+yKwsZcTxoAAKNxMGJjpsQvn2PbtiXJz+fzLe94xzsOuB7lAQMul8tFZaBppjTDN+MpPNeTZh1KAMBcGufBGaag"
        @"MnPiYl1dYTKZTARBsESafz3KAwbc/fffXwuCIDTNk/FJeM0qN4PL5AAADiSdTktSvPlxViVnlu2KF1me52lwcPDQmyhN2feud73r"
        @"vNbW1hbf933bti0zMrLxKgKNoyjpgwMAzMVkRnwUZWOemO/j1xk1Uww8zzv0QSam7Juenl6Sy+USmUwmNOEVn/sWX6Yr/qRoogQA"
        @"HEhjMWQywyzA7Pu+6vV6NNAxk8mYC58e8L4P2ES5c+fOmm3byufz+03AMw/eLMRYxQQAcCCmiTIecKZp0gSdGcmfSqXU1tam9vb2"
        @"wxNwiUTCMqHWrMSca45bs9sDANCsYjuY2wdBEM3LfkoBZ1J0riCb68kxuRsAcCgOV37YbEoAwPGIgAMAEHAAABBwAAAQcAAAEHAA"
        @"ABBwAAACDgAAAg4AAAIOAAACDgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEAQMABAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcA"
        @"AAEHAAABBwAAAQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAAAQcAICAAwCAgAMA"
        @"gIADAICAAwCAgAMAEHAAABBwAAAQcAAAEHAAABBwAAAQcAAAAg4AAAIOAIDjMOAsy2ILAgAOqzAMm+ZM/OeHNeCahdnBPhgAAEer"
        @"qLIXeqe+78t1XTmOoyAICDcAwBEPM8dxZNu2PM9TEATR7xzHOXwVXLPKzbIsgg4AcETE8yUMwyPXRAkAwDMJAQcAIOAAACDgAAAg"
        @"4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAAAQcAICAAwCAgAMAgIADAICAAwCAgAMAgIADABBwAAAQcAAAEHAAABBwAAAQ"
        @"cAAAAg4AAAIOAAACDgAAAg4AAAIOAAACDgBAwAEAQMABAEDAAQBAwAEAQMABAEDAAQAIOAAACDgAAAg4AAAIOAAACDgAAAg4AAAB"
        @"BwAAAQcAAAEHAAABBwAAAQcAIOAAACDgAAAg4AAAIOAAACDgAAAg4AAABBwAAAQcAAAEHAAABBwAAAQcAOC4YVnW0Q04x3EUBIF8"
        @"35dtk4sAgCMfdI1fjuPI9/3DG3AmUcMwPCJJCwCAyRmTNWEYyrKs6F/z/WENuPmeCAAARyv8Foq2RgDAcYmAAwAQcAAAEHAAABBw"
        @"AAAQcAAAEHAAAAIOAAACDgAAAg4AAAIOAAACDgAAAg4AQMABAEDAAQBAwAEAQMABAEDAAQBAwAEACDgAAAg4AAAIOAAACDgAAAg4"
        @"AAABBwAAAQcAAAEHAAABBwAAAQcAAAEHACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAgIAD"
        @"AICAAwCAgAMAgIADAICAAwAQcAAAEHAAABBwAAAQcAAAEHAAABBwAAACDgAAAg4AAAIOAIBDYlkWAQcAOP6EYXjkAi4IgihFwzA8"
        @"pDQFAOBgK7d4uB1M/tgLfQDP82TbtizLku/7siyLkAMAHNFgsyxLQRBEeeN5XpRDh62CAwDgWAi+hSLgAADHJQIOAEDAAQBAwAEA"
        @"QMABAEDAAQBAwAEACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAA"
        @"IOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAgIADAICAAwCAgAMAgIADAICAAwCAgAMAEHAAABBwAAAQcAAAEHAAABBwAAAQcAAA"
        @"Ag4AAAIOAAACDgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEAQMABAAg4AAAIOAAACDgAAJ45AWdZFlsRAPDMD7gwDOf9PwAA"
        @"h9OhFlILDjjXdaMwi38PAMCRCjbf9xUEgXzfl+d5su2F12X2wTxQ4/dhGM76HgCAw8lkSxiGB50zDDIBAByXCDgAAAEHAAABBwAA"
        @"AQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAAAQcAICAAwCAgAMAgIADAICAAwCA"
        @"gAMAEHAAABBwAAAQcAAAEHAAABBwAAAQcAAAAg4AAAIOAAACDgAAAg4AAAIOAAACDgBAwAEAQMABAEDAAQBAwAEAQMABAEDAAQAI"
        @"OAAACDgAAAg4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAAAQcAIOAAACDgAAAg4AAAIOAAADgqAWdZFlsLAHB8BVwYhvI8"
        @"Lwq6IAhm/Y4ABAAckZCybdm2Lcuy5DjOQWXNggLOsiz5vh+FWRiGsiyLUAMAHFHxrLFt+6AKqgVXcAAAHG3N8mehmcQgEwDAcYmA"
        @"AwAQcAAAEHAAABBwAAAQcAAAEHAAAAIOAAACDgAAAg4AAAIOAAACDgAAAg4AQMABAEDAAQBAwAEAQMABAEDAAQBAwAEACDgAAAg4"
        @"AAAIOAAACDgAAAg4AAABBwAAAQcAAAEHAAABBwAAAQcAAAEHACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQc"
        @"AAAEHAAABBwAgIADAICAAwCAgAMAgIADAICAAwAQcAAAEHAAABBwAAAQcAAAEHAAABBwAAACDgAAAg4AAAIOAAACDgAAy7JkWdbR"
        @"CTjzQGEYsuUBAEdUGIZR3oRheFCBZy/0AWzbju7UsqzoQQ81WQEAmC934gFnWZY8z5PrukeuggMA4JmAgAMAEHAAABBwAAAQcAAA"
        @"EHAAABBwAAACDgAAAg4AAAIOAAACDgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEAQMABAAg4AAAIOAAACDgAAAg4AAAIOAAA"
        @"AQcAAAEHAAABBwAAAQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAAAQcAICAAwCA"
        @"gAMAgIADAICAAwCAgAMAEHAAABBwAAAQcAAAEHAAABBwAAAQcAAAAg4AAAIOAAACDgAAAg4AAAIOAIBDDbgwDGVZlizLYqsBAI6a"
        @"MAyPXMBZliXbthUEgXzfj34GAMCRYDImDEPZ9m+jyvO8BeePfTAPFoZh9AUAwJGu2uJ5E4ahfN8//AEHAMCxUtkRcACAExYBBwAg"
        @"4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAgIADAICAAwCAgAMAgIADAICAAwCAgAMAEHAAABBwAAAQ"
        @"cAAAEHAAABBwAAACDgAAAg4AAAIOAAACDgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEAQMABAAg4AAAIOAAACDgAAAg4AAAI"
        @"OAAACDgAAAEHAAABBwAAAQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAACDgAAAEHAAABBwAAAQcAAAEHAAARyXgfN+XZVly"
        @"HEeSFATBfrexLIstCgA47CzLkmVZsm27af4ccsBZlhXdoW3bCsNwwQ8AAMBTCTWTPSbgwjA8fAHX7M6o1gAAR1Jj9hxs7tAHBwA4"
        @"Ziu4xsBbaPVGwAEAjlsEHACAgAMAgIADAICAAwCAgAMAgIADABBwAAAQcAAAEHAAABBwAAAQcAAAEHAAAAIOAAACDgAAAg4AAAIO"
        @"AAACDgAAAg4AQMABAEDAAQBAwAEAQMABAEDAAQAIOAAACDgAAAg4AAAIOAAACDgAAAg4AAABBwAAAQcAAAEHAAABBwAAAQcAAAEH"
        @"ACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHACAgAMAgIADAICAAwCAgAMAgIADAICAAwAQcAAAEHAA"
        @"ADyDA86yrHn/DwDA0XAw+WMfyp2GYchWBgAcE0H2lAIuCAI5jiNJ8n1fjuPMenDzPcEHADhcwjCUZVnRl+M4CoJgweFHHxwA4LhE"
        @"wAEACDgAAAg4AAAIOAAACDgAAAg4AAABBwAAAQcAAAEHAAABBwAAAQcAAAEHACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAE"
        @"HAAABBwAAAQcAAAEHACAgAMAgIADAICAAwCAgAMAgIADAICAAwAQcAAAEHAAABBwAAAQcAAAEHAAABBwAAACDgAAAg4AAAIOAAAC"
        @"DgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAMDB"
        @"BpzjOLIsS5KifwEAOFrCMDyk/DlgwPm+L0kKgkBhGCoMQwVBQNgBAI5awPm+L8uyoiw6LAFnKjdzhybkCDgAwJEMtWbFlsmgwxZw"
        @"AAAcTYejiCLgAADHJQIOAEDAAQBAwAEAQMABAEDAAQBAwAEACDgAAAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcA"
        @"AAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAgIADAICAAwCAgAMAgIADAICAAwCAgAMA"
        @"EHAAABBwAAAQcAAAEHAAABBwAAAQcAAAAg4AAAIOAAACDgAAAg4AAAIOAEDAAQBAwAEAQMABAEDAAQBAwAEAQMABAAg4AAAIOAAA"
        @"CDgAAAg4AACOeMCFYSjLsvb7AgDgSLMsS2EYPhla9sLrsoMOONu25TgOAQcAOPJVmG1HAReGoVzXXXD+HHQTpXkQAACORLXWmDmN"
        @"ldxCM8h+qg/e+AQAADhU8+WJ+d0Rq+AAAHgmIOAAAAQcAAAEHAAABBwAAAQcAAAEHACAgAMAgIADAICAAwCAgAMAgIADAICAAwAQ"
        @"cAAAEHAAABBwAAAQcAAAEHAAABBwAAACDgAAAg4AAAIOAAACDgAAAg4AQMABAEDAAQBAwAEAQMABAEDAAQBAwAEACDgAAAg4AAAI"
        @"OAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAEHAAABBwAg4AAAIOAAACDgAAAg4AAAIOAAAAQcAAAEHAAABBwAAAQcAAAE"
        @"HAAABBwAgIADAICAAwDgOAg4y7LYYgCAo6Yxd8z/Hcd56gFnWVYoSWEYKggChWEo8//5HOj3AAAcKNjCMJz1ZXLI9/0D3od7oBuc"
        @"euqpyccff1yPP/64SqVSdKejo6MKw1Cu68qyrOjLmJiY4B0CAMyrXC7PrrpsW5ZlyXEcWZal8fFxjY+Pq729XXv37tWOHTtULpe1"
        @"ePHip1TBBZJUqVTuKhaL057nOfV6PazVarNSNR5q8aqtXq83LS8BADA8z5tVtZkcMd+HYSjbtlWv11Wv11WtViVJ3d3dhx5wGzdu"
        @"DCXp+uuv31WpVGqu61qmLIynqwkw8715cuZJAADQyGSHKYZMkdTYGphIJOQ4joIgmPU713UP2A92wD64U045JSnJive/xcvIeDtp"
        @"XLFY5B0EAMyrUqnMCjfzvW3bURCagDNFlm3bcl03+ZQDrlQqhfGBJZ7nyXVdua4bPYnGxJWkqakp3jkAwLxMt1e8sou3CFqWJdd1"
        @"TQaFlmU5U1NT09PT03fN/ElwyAHX1tYmy7IUBIF8348qtUQiMat5stH4+PicvwMAYK5iyAScbdtR1nieZ/rrrFKpVLv++ut3Sb/t"
        @"TjuogDNB9pznPEeJRCIqD+v1evSgjWVkPMzogwMAzMXkxeTkZPNwmskW13WVTqcVBEFUaFmWZc10n83rgBXcc57zHKVSKctMDwiC"
        @"QLZtK5VKNQ22xrKTCg4AMJd4wMWbJ03AxSs404po27Z6enrCeDF2qAEXJpPJuklO08GXSCQk/XY2eeNgk1KpFI16YdI3AKCZ+CjK"
        @"ZhVcKpWS4ziq1+tRyKVSqfA5z3nOAe/bnqd8DNevX+9KmhwcHPx5IpGQ7/t+rVYzDzBruoBhwmx4eJiBJgCA/cS7t6anp2dlR+Mg"
        @"k2w2O+v3vu8rm80mr7jiigM2Dy5oqa4gCKJhLqZENA9q23bTkZTj4+MqlUq8kwCApkqlkkZHR5vlTjRSP5lMKpFImOotsG1bU1NT"
        @"d0maWrt2rWOWkzykgJOkzs5O10wRMH1x6XQ6SuD4QBOjWq1GS7DQRAkAaFQsFjU0NBTlRGMfnG3bymaz0RQ1z/PCMAxVLBZ3WZZV"
        @"X7VqlfWUKjhJam9vr/q+L8/zVK1WVavV1NLSIsdxmk74tixL1WpVAwMDBBwAYBaTCdPT09FE73iRZMLNtm21tLTEA06+76unpye1"
        @"kMdZUMA9/vjj3zWVm+noy2azUcA1DjSxbVthGGr37t28kwCApgYHB6MpZfE+uHjxlMvl5Pu+6vW6fN9XEAQqFAoLmoe2oIDL5/N1"
        @"M4rF933VajWl02ml0+n9rigQD7rBwUEqOADALEHw5OIj27dvjzLEFEemedJxHCUSiaiJMj6S/7HHHvuvwxZwZ5xxhmfbdhgEger1"
        @"umq1mjKZTDTZu3HhZeOxxx7jnQQANGW6sRq5rivf95VIJNTS0qJarSbP81Sr1ZRIJNTX17egqmnegNu4caMvSY8//vjPJ5+cjefW"
        @"arWwWq3Ksiy1tLRE61LG++JMxbZt27ZZFR0AAMZvfvOb6Pv4ABNT0aVSKbW0tESXyfF936rX6/UlS5bskaStW7eGhxxwJqj6+/vr"
        @"ZphmEASqVqtKJBJqbW1VIpHY76Kn5u927Ngh3/flOA7NlACAJ4NnZuT9jh07oqwx+eE4TlQ4mYypVCryfT/0fd+ZnJws/uAHP7hL"
        @"kjZv3hwccsAZ69atUy6Xq5sRLJVKRbZtK5/PK5FIKJFINK3gdu3aNec6YwCAE4+Z5F2pVKJWvvgAE+nJ5bmSyWSUMWaQSaVSUT6f"
        @"T/3VX/1VKv53hxRwlmWFq1evdiVNjo2N3ZxIJFSv1/1SqaQwDNXR0aEgCOS6btMLoE5OTkYjKangAADx1a4a58DFB5c4jqO2tjal"
        @"UilVKhXV6/WwXq8rDMNdZ511VjUMw6e+kokJuvb2dsuMYDGTuNva2mTbtpLJZNQPF5/8XavV9Pjjj0v67agZAAABt2PHDk1OTu43"
        @"+t513ahq6+zsjAaXlMvlwHEcTU9P321Z1vSGDRvmXcVkQQG3Zs0aSVJra+sOM1TT8zxVKhW1t7dHK5rErw8Xf7K//vWveUcBALMC"
        @"7r777pP02wX7TYFk+t8SiYS6urpkRu+bOdhdXV0Lrpbsg3hSP7EsKzB9cOVyWfl8XoVCQZZlKZlMzlqX0ryI22+/PXryAIATmyl+"
        @"7rjjjlmBZ7q4zJiOlpYWdXV1qVqtqlKpRGM/JP3osAXchg0bfEnq7Oy8s1arlX3fdz3PC4vFopLJpLq6umRZllKp1KyBJqZJ8t57"
        @"79Xk5GS0ugkA4MSt3syiIb/61a+in8WX5kqn07IsSx0dHcrn85qenla5XFatVrOCIPAWL178mCSdddZZBwyUhZZV1qWXXlpMJpM7"
        @"Z5oow6mpKYVhqN7e3ijg4surGAMDA3rwwQdnJTUA4MQMOEnauXOnHn300f0qOMdxohWyenp6lEqlVCqVVKlUQt/3nSAIRs4999xf"
        @"S9LatWsP2FS5oMvlrF692lm8eHEplUrdZ9u2PM8LqtWqSqWSOjo6okEmyWQyGgljll8JgkC33XabJAaaAAABJ/3iF79QpVKZ1f9m"
        @"mifNV09Pj+r1ukqlkur1uj+TIXeec8455dWrV7sHGmByMBWcJMl13bvMIJNqtaqpqSl1dnaqUCjIdd39qjjzYn7+859HLwIAcGK7"
        @"+eabZ/3fcRw5jqNUKiXXdZXJZNTd3a1qtarp6WmziolyudzDlmUd3kEmPT09oSS1tLT8PAiCcGa5FE1MTKi1tVW9vb1KJBLRiErz"
        @"ZSq2X/ziFxofH5/1MwDAiVW92bater2uW2+9NfpZ/Ppv6XRayWRS3d3d6unpUbFYVK1WU7VaVRAECsPwRum3o/sPS8Bt3rzZl2Q9"
        @"+9nPvqtcLj8chqHjeV4wOTmpIAi0ZMkSSVI2m42W7TLNlI7jaO/evfrZz36mmRKTdxoATjC+78uyLP3qV7/S1q1bo4InPj0gm81K"
        @"kpYsWRINMKlWq6HneW61Wh06+eST75B+u07yYQk4SVq9erVz6aWXVvP5/C8lyfO8wIxuWbp0aXR1gXgVF1/Z5D/+4z94hwHgBHf9"
        @"9ddH1Vz82m/JZFLpdFqO4+ikk06S53manp5WvV73Z8Lxjje/+c1DM6trPfWrCTTT0dHxXUmq1WoyzZSdnZ3q6uqKLi8e74czF0r9"
        @"8Y9/rOHh4WjgCQDgxGAGHZbLZX3729+W9GRrXrx5MpvNyrIstbe3a/HixdHVvkulkoIgUGdn55aDfdwFB9xNN93kS9KFF1744zAM"
        @"h3zfd2u1Wjg2NqZkMqmTTz45ujhdfNkuk9RjY2P64Q9/GL0wAMCJwRzzb7nlFj3xxBP7NU+a7EgkElq6dKkKhYKKxaIqlYqq1apj"
        @"WVZ15cqV/0+S1qxZc/hXMjELL19yySWjvu/fIUn1et2fmprS1NSUTjrpJGWzWWUymaiZsnFe3P/9v//3yQdlNCUAnDAaMyB+aRzH"
        @"cZRMJpXL5ZROp3XKKacoDEMVi0VVq1Xf932rVqvd/kd/9EePr1271tm4cePhD7h4qWlmkpvpAmNjY+rr61NPT48cx1FLS8t+zZSW"
        @"Zenmm2/Wr3/961krnQAAju/qzbZtPf744/rOd74z62emEDLVW6FQ0IoVK1QqlaIJ3pLU0dGx27KsYHBw8KCunn1QAWdKw97e3k9L"
        @"qtdqNccEnOu6OuWUU6KAM3PizGV0bNuW7/v65Cc/yRW+AeAEYeZDf+5zn1OpVIqu1h2v3lpbWyVJp5xyitra2jQxMWGuWmN5nhf0"
        @"9fV9SZL+/M///KCWwzqogNu4cWOwdu1aZ926dY+7rntzGIZWvV73i8WipqamtHLlyugKA2awiQk406H47W9/W0888QRVHACcINXb"
        @"2NiYvvKVr8zKAlPBZTIZZTIZZbNZnX766arX65qcnFS5XPZ933d83//ln/3Zn/147dq1zlVXXeUfzOMfdBPlqlWrLMuygpaWluss"
        @"ywprtVpYLpc1Ojqq9vZ2LVu2TIlEIrrUuClBTWIXi0X9/d///ayVTgAAx2fAWZalz33uc9q3b58cx1EQBFHx47pudNXuZcuWafHi"
        @"xZqcnFSpVFK5XA49zwtbWlq+EoahDrZ58pACzlxd4Iorrthi2/ZktVp16vV6ODQ0pCAI9KxnPUupVEotLS3KZDKzqjjf92Xbtv71"
        @"X/9Vv/nNb1jZBACO43BzHEd79uzRJz7xiah6M0WP6XvL5/OybVtnn322stmsRkdHVSqVwnK57Far1cn29vavSdKWLVv8g30OBx1w"
        @"ZjTlhRdeONLV1fU113WtcrnsT01NaWRkRCeffLKWLVsm13VVKBSiS4+bKs6yLJVKJX3kIx+higOA47x6++QnP6nh4eGoeouvXNLa"
        @"2qpkMqm+vj6dffbZKhaLKhaLmp6e9j3PUyqV+tq73/3uyYOZ3P2UAk56crBJGIY644wzPmrb9kStVrPL5XJUxZ199tlKpVJqbW1V"
        @"NpuNEjtexX3ta1/T7bffLsdxosngAIDjp3p7+OGHdd1110WDDOPVWzqdVmtra1S95XI5jY2NqVwua2pqynJd17/gggu+YllWeLCD"
        @"S55SwG3cuDFYvXq1+/rXv36Hbds/sSzLrlQq/sTEhMbHx3XGGWdo+fLlSiaTamtr229EpWVZ8jxP11xzTRRuVHIA8MwXhmG0iPK1"
        @"116r6enpqLXO9LslEoloQGJfX5/OPfdclUolTUxMqFgs+vV63bFt+9evf/3rf3kog0ueUsBJv73CwGmnnfY5y7JUrVat6elpDQwM"
        @"yHEcnXfeecpkMioUCsrlcnJdN1rhxPd9OY6j22+/XZ/73Oeo4gDgOGGO79/85jf1ne98J1qe0YSb67rK5XLRZdbOP/98tbW1aWho"
        @"SGZEvu/76urq+vjBXBrnsAbc5s2b/bVr1zrveMc7fprNZm/yfd+u1Wr+2NiYRkZGdMopp+ikk06KkjqZTEYv0AwucRxH73nPe3T3"
        @"3XezRiUAPMOZ4/r27dv11re+NTrWxxdVNpmQSCTU39+vZz3rWZqcnNTExIRKpZLveZ4ThuFN7373u69fu3atM3M1m6MbcJK0atWq"
        @"MAgCLV++/M9s2w5LpVJUxUnS8573POXzebW2tkbTBkxTpSlji8Wi/vRP/1Se5ykMQ0IOAJ6BzPHbsiz96Z/+qQYGBqKmSTOoJJFI"
        @"KJ/Pq1AoKJ1O6/nPf76y2ayGh4dVLBY1OTkpz/PCZcuWbZT0lFcEcZ7KH2/ZsiVcu3at86lPfWrw4osvXlWpVJ4lybdt206lUlq+"
        @"fLmmpqa0Z8+eaCVpE2RmY7iuq507d2pqakqXXHKJPM+btX4lAODY53meEomE/v7v/17/9E//JNd1o4EliUQiaprs7e1VOp3W2Wef"
        @"rTVr1mh0dFTDw8MaGRnxp6ennUQiseVDH/rQxte+9rVPqXp7yhWcqeJ837cuvvjia1Op1PTMCJhwYGBAlUpF5513nrq7u5XL5dTR"
        @"0aFkMhm1w5pRla7r6hOf+IQ2bdqkRCJBfxwAPAPD7cYbb9Rf//VfR1MCLMuS67pyHEeJREJtbW1qaWlRoVDQRRddJN/3NTY2psnJ"
        @"yXDm2m/TS5cu/dMgCKxVq1Y95ZGHTzngNm7cGKxfv9658sordy1atOgryWTSmZ6e9icnJ7Vnzx51d3frRS96kbLZrDo6OmY1VZo1"
        @"yUzKv/nNb9Ydd9wh13XleR6fGgA4hoVhKM/z5LqufvOb3+gP/uAP9muhM02Tra2t6uzsVCKR0EUXXaTFixfHmyb9er3u5HK5r1xz"
        @"zTUPrV+//qCuGnDEAm5GIMm+6KKL/k7So5VKxZqcnAyGhoY0PDysZz/72TrzzDOVSCTU09OjXC4XlaymP86yLE1NTen3f//39cQT"
        @"TxByAHCMMyE2OTmp173udRoYGJg1iNAEXDabVXd3t1zX1amnnqoLL7xQxWJR4+PjmpycDEqlklWv1wdWrFjxd2vXrnVmMuUpOywB"
        @"N7MIs/Wyl71sd1dX15td13Wmp6f9iYkJDQwMyPM8XXzxxVq8eLGy2ay6urqUTqejF2+mCbiuq+3bt+uKK67Q4OBg1IYLADi2mOkA"
        @"k5OTetWrXqV77rmnab9bOp1WZ2enWlpa1N3drZe85CWybVsjIyMqFouamJgIPc9z2tvb//Itb3nLbpMph+M5OofrxW7dujVcv369"
        @"+6EPfejxl770pavK5fKzfd/3LMuyZ0Zaqq2tTY8++mg0sqZWq0XttEEQRBtsz549+tnPfqYrr7xSuVxO9Xo9WuoLAHBshNv09LQu"
        @"v/xy3XTTTVGrmwm3RCKhVCqlrq4udXd3K5PJ6LLLLtPpp5+u3bt3a2RkRKOjo97k5KQr6fp/+Id/2Lh69Wr3e9/73mGrag73pbUD"
        @"z/Ps3/3d3/1L13UfK5fLzvj4eDAyMqJ9+/bp1FNP1Qte8AKl02l1d3erUChEq5zEJ4EnEgnddddd+t3f/V3t27dPiUSC5koAOAZ4"
        @"nheF22WXXaaf/exn0THaDCpxXVfJZFKFQkE9PT1yXVcXXHCBzj77bI2NjWlsbEzj4+Ph2NiYlUwm62vWrLlWkm2uOXq4HNayaMuW"
        @"LeGmTZvsyy67rHjZZZfdPTk5+Uf1ej2wLMu2bdvK5XI6+eSTNTk5qX379imdTqtWq0VTByRFlZzrutq9e7d+8pOf6OUvf7m6urpU"
        @"r9eZQgAATwMzoCSRSGhwcFCXX365br755qhyM+GWSCSii5j29/fLcRydffbZuuyyy1Sv1zUwMBBNC/B93+3t7X3zunXrfr527Vr7"
        @"uuuuO3YDTpI2b94crlu3LvHxj3/88Re+8IVFSZdWKhXPsizHsix1dHRoxYoVMiuepFKpKOSiMjAIok7KvXv3atOmTTr//PO1cuVK"
        @"5skBwNMYbr/+9a912WWX6de//nU0fsKyrCjYksmk8vm8+vv7lU6nddppp+nVr361WlpatGvXLg0PD2t4eNibnp5229ravvz+979/"
        @"41NdseSoBZwk3XXXXeHq1avd66+//o4f/ehHq6rV6rN8369bluVIUldXlxYvXqyBgQFNT08rnU6rUqnMGlASH2Y6OTmpTZs2adGi"
        @"RTr//PNnXZUAAHDkxJfa+uY3v6mrrrpKu3bt2m9AiRlUks/nowGF/f39evWrX62uri7t2bMnCrdSqeS6rvvzj370o5evXr3a/e53"
        @"vxts3LjxsD/3I5UQ4Zo1awLLsoJXvepVb02n049PT08nBgcHg4GBAe3bt08dHR265JJLtHTpUmUyGfX39yufzyuZTEYby7btqGIr"
        @"l8v6kz/5E731rW/V9PS0HMeZ1bQJADj8VZs5Dv/N3/yNXvva12p0dDQ6/saX4DLLcPX19Smbzaq3t1evfOUrtXjxYg0NDWlkZETD"
        @"w8PB2NiYXalUHjv33HPfGIahPZMVR+RAfsSGJm7ZsiVcv369/eY3v3nqla985Q1DQ0Ov9DyvLQzD0LZty3EcLVmyRD09PRocHFSl"
        @"UlE6nVa9Xo8qOTPaMj4j/o477tANN9yg5z73uVq+fDnVHAAcZuaYatu27r33Xr361a/W17/+9eiSZ6YLyQSbaZZcvHixcrmcuru7"
        @"dcUVV+iMM87Qvn37NDw8rMHBwWB4eFie5wX5fP4F73jHO7YdiX63oxJwsZBz169fP3rVVVfdXa1W3zQ5ORlIssIwtBKJhJYuXapF"
        @"ixZpYGBApVIpmhbg+360SKc5mwjDUK7ramBgQF/72tfkeZ6e+9znKpPJRP12BB0AHJr4+IdKpaJPf/rTeuMb36jHHnts1mXN4uGW"
        @"SqVUKBS0ePFipVIp9fb2au3atTr99NNlRtAPDg6Gg4ODYa1Wc/r6+v7oAx/4wM/Wr1/vXnfddUd0ovMRn1y2ZcuWYP369e773//+"
        @"7a997WsfHRsbu7JSqQRBEFhhGFqu62rp0qXq6+sza5Ipm80qCIJZA0/MWYMJsXq9rptuuknf/va3ddJJJ+n000+PphnEgxEAcOCK"
        @"zQSbbdu66aab9LrXvU7/+q//qmq1OmswSbxJMp1Oq62tTf39/UqlUlq2bJle85rX6IwzztDQ0JD27t2rffv2hUNDQ0GpVHKSyeQb"
        @"/u7v/u7fVq9e7X75y18+4nO/jsrs6S1btgSrV692v/jFL97zspe97NGpqakrK5VKVMlZlqVly5Zp+fLlmpyc1NjYmLLZbNT2a5by"
        @"MiMnTYA5jqPBwUF9/etf1x133KGlS5fq5JNPlm3bs5o2GXEJAM2DzVRktm3rzjvv1Fvf+lb99V//tXbv3i3XdaPWMzNf2YyTyGQy"
        @"6urq0qJFi5RIJHTaaafpqquu0sqVKzUwMKCBgQFTuQVTU1NOGIZv+MxnPvNv69atS3zrW986KhObj9ryIDt27AjWrVuX+PSnP33P"
        @"C1/4wker1eqVpVIpmLn+m+X7vnp6erRixQr5vq+hoaFoyKnv+9EbYaYImPly5v+PPPKIvvzlL2vr1q1avHixli1bFv2usRIEgBO9"
        @"WjN9bJZl6de//rXe+9736pprrtH9998vy7KiFrHGgSTJZFItLS1atGhRtHjy8573PF1xxRXq7e3Vnj17NDg4qIGBgXBoaCiYmppy"
        @"PM97w+c///l/W7duXeILX/hC/Wi91qO6/tVdd90VrFu3LnHdddfdc+mllz5aKpWunJ6etnzfD8IwtMIwVGdnp04++WSlUikNDQ1J"
        @"krLZbPTGxKs5E3Tm7CIMQz3wwAP6l3/5F/3iF79QoVDQihUrlEgkomCLT0Ug7AAc70wF1litBUGgn/70p3rnO9+pd77znbr77ruj"
        @"JbjMhafNqiQm4FKplNrb29XX16d8Pq9cLqc1a9bo0ksvVWtrq3bv3m3CLRgcHAxLpZJjWdYbPve5zx31cJMOwxVTD4V5oZ/85Cdf"
        @"/+CDD36hXq9nenp6vKVLl7qLFi2Krjjw4IMP6qc//akef/xxeZ4XLfEyc92gqLLzPC96Q8ybY/5/1llnae3atbr00kt1wQUXNC3P"
        @"44EJAMdDoMXnr8X993//t77//e9r06ZNuvvuu6NjYHwQianaTBgmk0llMhl1dHSovb1dlmVpyZIlesUrXqHnPOc5qlQqGhwc1NDQ"
        @"kAYGBvyhoSHH931lMpk3fPjDH35awu1pCzhJWr16tbtlyxbvne9856rJycn/cl335Fwu5y1evNjt6enRokWL1NXVpaGhId166626"
        @"8847NTk5qXq9rpGREU1MTKhSqcjzvCjgTOltKjrzvfH85z9fl19+uX7v935PZ5xxRnQ9unjgmQqR4ANwrAeZpOhk3hy7GgMtDENt"
        @"27ZNP/jBD/SNb3xDt9xyS/Q38aZI83083BzHUSqVUltbW3TB6kwmo3PPPVcvfelL1d/fr5GRkWie28DAgDcyMuIGQbBrxYoV/9/b"
        @"3/72/3i6wu1pDThJWr9+vbtx40Zv06ZNJ2/ZsuX/VqvVF2cyGW/JkiVub2+venp61NPTozAMdd999+mWW27Rrl27VKvVNDU1pbGx"
        @"MRWLRVWr1aiaM1+Nb2C8Hy6RSOjMM8/UBRdcoNWrV+vss8/WmWeeqXQ63fR5xitCc5/N/t1v4xKMAA4irJr9rPFfU2HNNVLc8zw9"
        @"9NBDuvfee3XLLbfo9ttv19atW1WpVKLbmC4dc5+mUjOhZoItl8ups7NT2WxWiURCfX19uvjii3XBBRfItm2zMolGR0e1e/dur1gs"
        @"uq7rbm1vb7/sb/7mbx43x/ina7s+7UdgswaZbdt617ve9dWJiYnX+77vL1q0SIsWLXI6Ozu1aNEitbe3a3h4WL/61a901113aXBw"
        @"UEEQRBfNm5qaUq1Wi8ItHnTx5ktTqcU5jqNTTjlF55xzjlatWqWzzjpL/f39OuWUU9TR0bFfpXc4P7wAjn/NTnbNQhaHeiLseZ7G"
        @"x8e1bds27dmzR1u3btWDDz6ou+++W9u2bVOtVpt1ezMisrEvzgSb+TeZTCqXy6mtrU2tra2SpI6ODp177rl64QtfGE3pGhgYULFY"
        @"1PDwcDAwMBB6nudYlvVvb3/729ctW7as/HSH2zERcDOVnC1JH/7wh4P3vOc91+zbt+8ffd9XoVDwent7nZ6eHquzs1NdXV1yHEdP"
        @"PPGEfvnLX+o3v/lN1GxZKpU0Pj6u6enpaPHmeMCZ5kfzFV+wea6LqprO1OXLl6unp0ennXaaent71dbWpsWLF6u9vV3pdDoaWZRK"
        @"paL12J5qKAI4cZiulnq9rlqtpmq1qnq9rkqlotHRUQ0MDGhsbExDQ0N65JFHtGfPHu3YsUMDAwMaHR1tep/mhN70x5nKzzRjxsMt"
        @"HmyFQkEtLS1yHEe5XE6nn366LrroIp1yyinyfd9cx00TExMaGhryhoeH3SAI1Nra+o6PfvSjn6jX61q/fr19uC5a+owPuNhzsSQF"
        @"X/rSl1582223/Y2kF7uuq+7ubr+np8fp6upSV1eX2tvbVa/XtW3bNt199916+OGHowquUqmoWCxqamoq6qOL983Fv29sdoz3t5lA"
        @"nE8ymYzmhmSzWeVyOaVSqWh6gwk5s7yN+cAxCR04scSbGc1xyJxY+76varWqWq2mWq2m6elplUqlaCBdYyXWrBKMn7A3jj2I962Z"
        @"Y5H53nVdpVIptbS0KJ/PK51OK5lMKp1O69RTT9X555+vs846S4lEQqOjo1GwjYyM+IODg1atVrNt2966ePHit77zne/8mSQ7fHJy"
        @"8zHRRHXMdRKZstZ1XV1zzTXXDA0NfdB13WxLS0vQ09Ojjo4Ou729XT09PWpvb1e1WtWjjz6qe++9V4888ohGR0fl+77q9bqmp6ej"
        @"D0u1Wo0mjZuqznwfDzvz/8aBJvFmhniZDwBHmgmmeGDG+9Aap0/FQy8+3y1erZmT8paWFiUSCUlSW1ubTjvtND33uc/V6aefrlQq"
        @"pdHRUQ0PD2tqakoTExPh4OCgXywW3Wq1qu7u7k984AMfeJ9lWaVjoUnymA84Sdq0aZNz1VVXhZKCj3zkI2dt3779U5VK5aUza555"
        @"nZ2ddnt7u93R0aHOzk61tLTI8zzt2bNHDzzwgB555BHt27cvOiPyPE/lclmlUknlcln1en2/yq7x32YfoPi/c7Wpz3WGBQBzVXYL"
        @"+VnjcaQx0BpDrXFUpKnMstmsMplM9LNkMqnOzk6deuqpOuecc7R8+XK5rquJiYloIN/ExEQ4Njbmj4yMuGEYqlar/ezUU0/925mq"
        @"zRyzj7mz/mP6yGumEliWpXe9612vm5iYWF+v10+buRS639bWZhcKBautrU2dnZ1qb2+XJI2Pj+vRRx/Vtm3btGPHDo2Njc0KtUql"
        @"omq1qnK5rFqtFjUFmMouPuw2/v1cgdf4gZzr/6ZTGcCJrdkAk8afNWtFkjSrOdJ83xhwZjHkVCqlTCYThZvrulHgFQoFLV++XGec"
        @"cYZOP/10tbe3KwzDqClyampK09PTYbFY9EdGRtyZ4+TOzs7Oj334wx/+zExfm7thwwb/WGmSfEYFnCTTWSlJwd69e3Mf//jH3zQ0"
        @"NPQ2y7JOnbn+kN/Z2Wm1tLTY+Xxe7e3tam9vVzabled5GhkZ0RNPPKHt27dr165dmpycVLFYnNUnZyo9E3bmKz44Jd6uvdCQmyvQ"
        @"jkTgHep9PdXncLRCO948fChnyYdaRT/TTkqO1PN9Kvd7LG3Dp/O5zNfC07jebpwJLXObeKiZwSKmGjP/mrEA8X5/0xy5ZMkSnXLK"
        @"KTr55JPV3d0tx3FULpejxe5nunWCsbGxcHJy0qnX6yqXy090dHR88lWvetU3L7744ick2WvXrrWOxFW4T6iAM+KXNL/hhhuyt912"
        @"2wfHxsb+sF6vd9q2rWw268+M/rFbWlqsQqGg1tZW5fN5pVIpBUGgiYkJ7du3T7t27dLAwICGh4c1MTGhWq0WXb0gPtrSVHbm5/Fm"
        @"zfhcu8ZmzfmquGZNnI23ne93z7SDcPy5LfR5LjTMGu/vcG2HxoPMfPfZ+F7FD0RH44RjvsczPzOjhhs/e3M9zuEOs7nu73C8X0fz"
        @"BOtAr6HZfrvQbovGqi0eYo2jHc1XfMR2PPDM/xOJhFpaWtTd3a3+/n4tW7ZM/f39am9vj0JtcnLSVGoqlUphuVwOZkajO9VqVZKG"
        @"C4XC188666y/f8Mb3rBrpug45vranvEBZ57v+vXrHbNxt27d2vnFL37xdZVK5W21Wu1UcymHbDbr5XI5O5vN2uaspbW1VblcTtls"
        @"NrpIarFY1MjISLTEzMzoIE1PT6tarUYfUrNSSnzyeDzQGps0m/38QM2YR8JTqVyeac8hfgZ8sNv2SD3HxsA7nrf/022u19nsBOto"
        @"bZO5wj7e7Bj/f2P/WWOzY/xkJT7MX1LUBNnZ2amOjg51d3dr0aJF6u7uVkdHRzSxu1QqRaPMS6WSKpWKKpVKUCqVgsnJSbdcLpvj"
        @"1iNhGH7mkksu+fqrXvWqYRNsx3Jz5PEQcNHzXrt2rW0qujAMs3/7t3972WOPPXZlEASXpVKpbBiGSiaTYTqd9jOZjJXL5exUKmWl"
        @"02nlcrko7LLZbDQB0oy8nBktpImJCU1NTWlqakrFYjHquzNzVBr76xqDzVR3cwWbWdF7vj67uQ6UB3vwbHa7xvubr4qar1I50gep"
        @"Zs+h2cFjrtdozogbD24Lef5zvdZm/5/vjH2u93WubTtfk/bBVrgHai2YbzvM95mb67kc6PbNXs+BKvG5Pn8LqWbneq7xn8cvrXUw"
        @"gTjf+93Y9Njs+canDMX/3xhu8UEi6XQ6GtZfKBRkWqva2tpmncQHQRANrJueno5WffI8LyyXy0G5XA5LpZJTLpetmfl39VQqtaW1"
        @"tfWfP/ShD/2XZVkl03q2atWq8FiY13aiBJz5oFpr1qxxtmzZEpXLX/jCF0574IEHLqtWq/+7Xq+fEf+gpNNpP5VKhel02nIcx06n"
        @"01YqlYo6Yk1nbC6XizpjzZmP6asz/XO1Wi0apFKtVmeti2mmKZgQaxytab4ad7j5+vHm2znnOrjED+rNdshm99n4vBoPLOY+G+8n"
        @"Xt3OdWCc74A518HiQLdp7JQ3Jw2mSo//zlz6w7wvpkmn8f2In3Qc6GRjvuCLH9ziE22bDe2eb/s1O0k6UH9Os36c+BSYxm0afw7z"
        @"NRk3e+/Nl9m+c92ucd7pXJ/r+U4iGj/f8dex0OCMn/SY932uQGy8pqT5fDUL9fiFluOPET8GmZ9JitZ7NAFmmhfN4BAzwjGTySib"
        @"zcpxHGWz2ahvLT6R24wUN/PpTCvUzPEp9H0/rFarQalUskqlkhPvfpH0YHt7+/f7+/u/cM011zxopkCtXr3avemmm55RFdtxFXDx"
        @"oNu8ebO9efNmxaq61Be+8IULBwYGLh8cHDy3Vqs9PwiCpPkw2batVCrlu64bzrRlO4lEQrZtW2YdNrNCibnAX/xif/FVtuPiH7r4"
        @"DmiulhsfrNIYQGbR03ioNu7E8TO8+XbW+EUK4zt7s4rRdV3V6/VZB6r4zhlvfnVdd9bB2jyXWq0WzaWJh0v8sRsPAM2CyKxoHn89"
        @"5jl7nqdEIjHr942hMd8ZdrOz9Pi/5r2L/z5+QJureoi/Jt/3oxaB+OPH76fZdmkMPCN+7a7G+4q/3/Gzfc/zovfdfO7MczMH1MbP"
        @"U+P71eygH99+jYFlno9t26rX60omk9Hjxx8jfrv4No2HV/y9bbz/uapEs++Yz2izUDTPLb6fNTtxa3aS1/j/+Pvc+PmNb89mn7tm"
        @"7435ved50esxJ8lmf/Q8L5r2ZE6yTUiVSqXoZLpWq4VBEPgzLU1WrVZzKpVK/MorNdu2f9HR0fHrxYsX/+ef/dmf3W5ZVjXeOrZp"
        @"06bgmRxsx1XAxa1fv96+6aab7HhV57qufvjDH56+ZcuW88fHxy8ZGRlZ6jjOcxzHaTVVmmnHtm3bM2dRsTkkTmwFACu+Mok56zI/"
        @"Mz9v1pZuDhhmxzA7gOu6s85+m521NpvkGa9Y4oummp0rfsBqVqnEDwbxg0fjmf2BKo3GKiB+UdrGs9vG4G1cPq3x9cafrzmoxA96"
        @"8X7P+OM0VnXNDtjxgIkHa2Pz8XwDCeKv1fzbuJDtXIMRmlXw5n0y99V4oI9v38Zl58zv4idGc1Vljds63tRunn/j9m98D+N/2xhO"
        @"zaqpZs1/8fCLP3789s1O9Jq1OsRDf74Wifj7ZJ5r4+pC81WDZhvHmxXNyiSNJ3CNi0jEP8vxoG8cuNa42kmtVjP3FcZu65u/MQtZ"
        @"1Go1x/d9y3S5zEyPmkylUnsdx7mzUCh8/9xzz73zf/2v//VQfLGK1atXu2vWrAmeic2QJ1TANfbTDQ4OWlu2bPElhfGDzRe/+MXu"
        @"e++99yLP815ULBZPlnRRvV5vy2QyifhVbB3HUb1ej65mO7MMjR+v4uJL3zS2o8fPks1O1XiAjO8IjWf5zfqS5mvCm6sZMh568ftr"
        @"DJpmwdZsFGSzg0OzA3hjIDYGTLzaaLaCTLxKawzn+Jlw42uJH3ziAdisiTB+0hA/gJsTj8YqrVmoNx7A4/fTOIKxcds3XoS3cZub"
        @"FXgaQ7nZ82o8wDaGdTxEGyu4xveu8fM3XytAY7g3HrwbP1PNnvtcTX6NYdGsoo6/xmZNzHM1/8Yv8DlfBdlYjcerscbL1cSvxRZ/"
        @"fo3bpzFw4xVufLS2qd48z7Mcx3FMcJmTMvP5MK+nXq8PSbq1paXl8Wq1evPKlStvfc973jNuWVb8kjXW6tWrnZ6ennDz5s1B/PhI"
        @"wD1DKztJ9k033aTGwJOk22+/vXXLli19pVLpnIceeihob29f1tHRceH27dudtra2F1UqlUSxWAzT6XRbOp2OphbEh/E2G/3U7MAV"
        @"39HiZ8sH6mtq3LHnul2zPpm5+s8a+xjm6us4lAENczVvNZ7NNgvs+fraDhTuc/WbHWiE5VwDeRq361wDgxYyz2khg0cam8LmahY9"
        @"mCkkB+rfPNCAlPn6gOd6/Y0nOAsZ4TrfZ+hAA6MW0m8338nggfpFG0Orcf9pbAVpfKzGarLZ9dziA9Xi17Y0J8/j4+OTLS0tQSaT"
        @"8cbHx29eunSpb9v2ru3bt992yimn2EuXLh3o7++/59JLL51s3DYzVZokHXeV2gkfcHMNUJGkmbMYf57btt5yyy3OF7/4xfD5z3/+"
        @"s+v1eu/WrVu1e/du9fX1LTnppJOeP3N5dssMvTVNCs120rn6GOYbJNDYRHWwB7YDHZgWOlpwrrPbA4mfzc93m8bKIv43zfpv5uqr"
        @"aaxeGrdhs2r4YLb14Z4XNVcoL3TN08Zt17im6ly3n2tbHur7vJDn2PiYh7L4+Fz9f433O9dn4XC9tmafgfhjz3VC0fj844NJUqlU"
        @"2NPTY+3cufMXu3bt2rVkyRJr6dKl4ZIlS7zbbrvt55dccol3xRVXBJZlTc71vNauXesMDg5akjQzUETHa5VGwC0w8DZs2GCZKs84"
        @"UPgBwNMhHmKStGbNGp111lnh2rVrj4sBIgTcUQw/c3a9adMm+4EHHrDiIQgAR9JM06I2bNjgx1oLCDEAAAAAAAAAAAAAR9X/D+l0"
        @"0OSbHweGAAAAAElFTkSuQmCC"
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
    CADisplayLink *_marqueeLink;
    CGFloat _marqueePhase;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && !_marqueeLink) {
        _marqueeLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(marqueeTick:)];
        _marqueeLink.preferredFramesPerSecond = 30;
        [_marqueeLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!self.window && _marqueeLink) {
        [_marqueeLink invalidate];
        _marqueeLink = nil;
    }
}
- (void)marqueeTick:(CADisplayLink *)link {
    _marqueePhase = fmod(link.timestamp / 2.8, 1.0);
    [self setNeedsDisplay];
}
- (void)dealloc { [_marqueeLink invalidate]; }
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
// 霓虹跑马灯边框：1.2pt 实色底线常显 + 近白亮段沿矩形周长流动（无缝相位）
- (UIColor *)brightColor:(UIColor *)color alpha:(CGFloat)alpha {
    CGFloat r, g, b, a;
    [color getRed:&r green:&g blue:&b alpha:&a];
    (void)a;
    return [UIColor colorWithRed:r + (1.0 - r) * 0.85 green:g + (1.0 - g) * 0.85 blue:b + (1.0 - b) * 0.85 alpha:alpha];
}
- (CGPoint)pointOnRect:(CGRect)r distance:(CGFloat)d perimeter:(CGFloat)per {
    CGFloat w = CGRectGetWidth(r), h = CGRectGetHeight(r);
    d = fmod(fmod(d, per) + per, per);
    if (d < w) return CGPointMake(CGRectGetMinX(r) + d, CGRectGetMinY(r));
    d -= w;
    if (d < h) return CGPointMake(CGRectGetMaxX(r), CGRectGetMinY(r) + d);
    d -= h;
    if (d < w) return CGPointMake(CGRectGetMaxX(r) - d, CGRectGetMaxY(r));
    d -= w;
    return CGPointMake(CGRectGetMinX(r), CGRectGetMaxY(r) - d);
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
    // 亮段沿线流动
    CGFloat len = hypot(to.x - from.x, to.y - from.y);
    if (len > 1) {
        CGFloat seg = len * 0.22;
        CGFloat head = _marqueePhase * (len + seg);
        NSInteger steps = 20;
        for (NSInteger i = 0; i < steps; i++) {
            CGFloat t0 = head - seg * (CGFloat)i / steps;
            CGFloat t1 = head - seg * (CGFloat)(i + 1) / steps;
            CGFloat a0 = MAX(0, MIN(len, t1)), a1 = MAX(0, MIN(len, t0));
            if (a1 <= a0) continue;
            CGFloat alpha = 1.0 - (CGFloat)i / steps;
            CGContextSetStrokeColorWithColor(ctx, [self brightColor:color alpha:alpha].CGColor);
            CGContextSetLineWidth(ctx, 1.6);
            CGContextMoveToPoint(ctx, from.x + (to.x - from.x) * a0 / len, from.y + (to.y - from.y) * a0 / len);
            CGContextAddLineToPoint(ctx, from.x + (to.x - from.x) * a1 / len, from.y + (to.y - from.y) * a1 / len);
            CGContextStrokePath(ctx);
        }
    }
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
    // 亮段沿周长流动，尾部渐隐
    CGFloat per = 2.0 * (CGRectGetWidth(r) + CGRectGetHeight(r));
    if (per > 1) {
        CGFloat seg = per * 0.18;
        CGFloat head = _marqueePhase * per;
        NSInteger steps = 28;
        CGContextSetLineCap(ctx, kCGLineCapRound);
        for (NSInteger i = 0; i < steps; i++) {
            CGFloat d0 = head - seg * (CGFloat)(i + 1) / steps;
            CGFloat d1 = head - seg * (CGFloat)i / steps;
            CGFloat alpha = 1.0 - (CGFloat)i / steps;
            CGContextSetStrokeColorWithColor(ctx, [self brightColor:color alpha:alpha].CGColor);
            CGContextSetLineWidth(ctx, 1.6);
            CGPoint p0 = [self pointOnRect:r distance:d0 perimeter:per];
            CGPoint p1 = [self pointOnRect:r distance:d1 perimeter:per];
            CGContextMoveToPoint(ctx, p0.x, p0.y);
            CGContextAddLineToPoint(ctx, p1.x, p1.y);
            CGContextStrokePath(ctx);
        }
    }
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
    CGFloat shellW = MIN(CGRectGetWidth(rect) * 0.62, availH * 1320.0 / 2688.0);
    CGFloat shellH = shellW * 2688.0 / 1320.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    [WCDevShellImage() drawInRect:shell];
    // 屏幕内沿（新素材 1320x2688 实测：白屏 x67-1252 y59-2628，区域再内缩2.2pt不碰黑边，圆角约180px）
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
        @"iVBORw0KGgoAAAANSUhEUgAAAPAAAADwCAYAAAA+VemSAAAABmJLR0QA/wD/AP+gvaeTAAAZdUlEQVR4nO3deZQU5bkG8Oetnq27Z1hFEBVQwCVEGVxCFI3iRtBAdQ8yZjsxMTeiJrm55t7EBJNrm8UYk6uJ0avELB6jubEN091MEsWIJCpxQVlcg7iwiQzKMsx0N8zQ33v/aDghRmCWqnqrqt/fOTk5OYHvewb64avqqvoKUEoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoWSQdQvcOplJU/8cQTyLJOBdEoYh5jgNEEDAFRDMx1AKJ7/lPXy+F3AigCKIJoJ5gLDGy1gLVMtAbM69iYpfHnn3+BUinj9M+mek8LHBA7crljI8Z8CZZ1CZiHCcfZDOZ0ybJuG2Dbq4SzVDQtsM8VFyw4yhhzE4AmAJZ0nvcwAOZblnVNdObMN6XDVCItsE9xKmXlGxu/RsB1KB8O+1mRmVPxROJHRMTSYSqJFtiHtv/hD4Oru7vvB9H50ll6aWEX88cHJ5PbpYNUCi2wzxRaWw/nUukhAB+UztJHL4Doo3Hb3igdpBJogX1kR2vrIZFS6TEAx0tn6Q9mXs3MZzQ0NW2WzhJ2fvtSpGLxvHnVkVJpAQJeXgAgovGWZbXwvHnV0lnCTgvsE8URI34A4DTpHA6aUhw+/PvSIcJOD6F9IJ/LnQLmpxG+f1ANWdaU2MyZT0kHCauwfWACh5kJzHcgnH8XFpdKtzKzLhQuCeOHJlAKCxZcCOAU6RyuITq1kMtNl44RVlpgYWTMV6UzuI2A0P+MUvTQRlB+/vzDEImsBxCRzuIyA6Ij9dqw83QFFsSRyEcR/vICgMVA0O4qCwQtsCACJktn8Aoxf0g6QxhpgSURTZCO4BUO7q2hvqYFlsQ8RjqCVwgYJZ0hjLTAQvZcGz1MOoeHDtfrwc7TAgvZ+uCDDaiML7D2qsYDD8SlQ4SNFlhItFgcIJ3Ba8VodKB0hrDRAgvhqirpfa08Z7q7D5HOEDZaYDkjpQN4LhKppHN+T2iBhRDzMdIZvGYZc5x0hrDRAgth4HTpDF4zRB+WzhA2WmABnE7XAJgqncNrBJyru3Q4SwssoFBTMw3AUOkcAg4pjBhxgXSIMNECy/h36QBimCv3Z3eB3hnjsUIuN4WZn5DOIYmIzojZ9hLpHGGgK7CHOJ2u4fL2ORWNme/ixYt7++I19T60wB4q1tbeAOAE6Rw+cHyxvf270iHCINSH0J253HACJrMxxxHREWAeAKIYgO1gbmNgFTM/19DU9IrbWfKZzOUgmuf2PIFCdHnctu9ye5qObPYDxHwyAceAaDiAQWAugGgHM28goleMMU8HcSP60BW4mMmMMUSfA5BET1c7ojeIOW2VSnfVzZr1htOZ8tnsFwH8FJX18EJPlMD85Xgy6fhpxc5MZqwh+gITzQbz0T36TUQrYUzWAu6OJpNrnM7khtAUuCOb/YDF/F0Q2eh7UQyAP5Jl3eDEXsbc2horlEo3Afhif8cKNebbYlVV19CMGYX+DlVoaTmNI5G5YL4QfT9FLAHIGuC/GxKJl/ubyU2BLzAvXBgvFAo3guhKOLvCPWQBN0QTicd7nYmZCpnMRUx0MxGNdzBTaDHzamL+aiyZ/GNfXlFazGbPNMBcAB91MNZuAHfEotFv0rRpeQfHdUygC9zZ0jIRRA+4XJJnAPwKpdKC+KxZbx8wTy43nIxpAtHlABpdzBRmy0H0cwYy9bbddqBfmM/lRgKYCWMuA9GpbgVi5tVgnl3f1LTSrTn6KrAF7sxmzyMgA6DeoykNAa8aYKUFvGmA7SAyxDyImEcx0SQAx0HPc51SAvAKMa9gonVMtB3MlgUMNsAYC2hkYDw8upJCQEfJshINM2c+6sV8PRXIAhey2dMZ+DOAmHQWVVHyZFnn+eldT4ErcEdLy6GWZS0DcLh0FlWRNnF19aT6iy7aJB0ECNiNHJxKWZZl/QZaXiVnhNXVdR+n0744VQpUgQuTJs0FoE+zKFFMdE6hpuYa6RxAgA6hd+Ryx0aYVwKolc6iFIAuA0ySvk4ciBWYmSkC/AJaXuUfNQTcKb3XdSAKXMjlLgfzGdI5lNoXAWcWcrnPC2fwt85cbjgx/x3AIOksSr2PbcaY46QehPD9CkzMN0LLq/xrsEX0A6nJfb0C5zOZk0H0DALwD42qaIaA02OJxNNeT+zbYnAqZYHodvg4o1J7WAzczqmU559V35ajMGnSZ1FBL8BWgXdyvrHxUq8n9eUh9Du5XEOMeRUq6/WbKvg2dzEfOziZ3O7VhL5cgaPGpKDlVcFzaK1lfcvLCX23Au/M5caVmF+E3rShgqm7RHTCANte5cVkvluBS8w/hZZXBVd1BPixV5P5agXuzOXOJ+aHpXMo1V9MNL3eth9yex7frMC8eHEVMd8inUMpJxDzzV68yM03BS62t18FYIJ0DqUccnxxxIg5bk/ii0NoTqfrCzU1rwEYLp1FKccQvbOzunrc0Asv3OHWFL5YgQu1tV+HlleFDfOwuu7uq92cQnwF7kinh0Vqal5noEE6i1Iu6GSicQfbIrevxFdgqq6+VsurQqwezK5tvyO6Am/LZAbVEK2Hd3s7K+U5Ajp2dnUdOaS5ud3psUVX4FrLugxaXhVyDDTU1dZ+1o2xxQrMqZTFzFdJza+Ul5j5S248bihW4J2NjVMAjJWaXymPjSs2Nn7Y6UHFCmycfYucUr7HzNOdHlPuHJjZtbfJKeVLLrxBUa7AlqWHz6rSjHN6QMkVWO+8UpVmmNMDSl5GigrOrZSEOqcHlCxwt+DcSklw/DNf5fSAvbAVuu+VK2jXLvCGDaDNm8FbtoC2bQMKBWDXLqCrCyACqquB2logFgMPHQoaMgR86KGgI44A19RI/whhtdXpASULvA5aYOfs2AF66SXgtdeAtjaQMQAOcK9sqQTs3Am0t4Pefvsfv9ayQCNGAOPGgSdMABr0NnUHrXN6QLkCE70IZt33uT+YgTfeAJYuBa1fX/7f/WUMsHEjsHEj6PHHwaNGAaecAhx9dHnlVv3xgtMDyhXYmCdBJPpmt0BbtQr0t78B77zj3hzMoLVrgbVrgUMPBU+ZAowf7958IcfAM06PKVZgqqp6iEslhg+eSQ6UrVtBixYBb77p7bybN4MyGfDo0aDzzgMPHert/MFniGih04OKliefzS4BcLpkhsBgBp59FvTYY+XzV0lVVeCzzwYmTdLD6p4ieiJu22c6Pazo44TMfKfk/IFRLIJaWkCLF8uXFwB27wY98ggolyt/s60Oioz5XzfGFS1wvLv7fgDrJTP43o4dwG9/C7z+unSSf/Xqq8C99wIdHdJJ/G5ddPPm37sxsGiBqbm5iwFP3yUTKO++C7rvPtCWLdJJ9ou2bAHde6+vM0pj4Js0Z44rNy6J74kVX7HiXgYel87hO+3toPvvD8bq1tEB3H8/0O74jjGBx0R/jdv2/7k1vniBKZUyEebPANC//b06O8vlzeelk/RcZyconQaKRekkftIeMeazROTABfr3J15gAIgmk2sMURKAfiNiDGjBAmC7Z6+Ydc62bUA268wNJcHXzczN0WRyjZuT+KLAANBg24uJ6JMAdkpnEfXYY8CGDdIp+ozWrweWLJGOIW0nAZfUJ5Ouv6jPNwUGgJhtt1jABQA2S2eRQOvXg5YulY7Rb/Tkk8Bbb0nHkNJmGXN+LJHIeDGZrwoMANFE4nGUSo3E/Kh0Fk+VSuCHHw7H4SczaOHC8n3VleURrq5ujDY1PeHVhL4rMADEZ816O5pInAfmOQQE4GvY/qOlS8N1Kebdd4Fly6RTeKXAwDdiK1ZMq7/ook1eTuz7++CKmcyYkmXdTcxnSWdxC3V1AXfeWX68L0yiUfAVV5SfPQ4pAv5CzJ9z+8uq/fHlCryvaDK5Jr58+Tko3/ARzmOyZcvCV16gfElp5UrpFG4xTDQ3umLFuVLlBQKwAu+rkMnMYqJ74cLeQmKMAd15J9DZKZ3EHQ0N5VU4XA89dBHRpTHb/p10EN+vwPuKJZPziflSACH4pmePN98Mb3mB8l1aa9ZIp3ASM9FlfigvELACA0AsmUyD+TvSOZxCLzi+SYP/vPSSdALnMF9Xb9v3ScfYK3AFBoDYoEHfgwu7G3iuVCpviRNytHp1WC4pPR3r7r5BOsS+Allgmjp1N4iuQMAPpemtt4Ddu6VjuK+7G9izcV6AGTZmDjU3++CB7H8IZIEBIG7bywFkpXP0B69zfJNC36K1a6Uj9FdLfVOT775SD2yBAcAQ/Uw6Q3/QJk+v+ctqa5NO0C8WcKt0hvcT6ALXL1/+VwAbpXP0WZjuvDoI3ur4nuZe2lC3YoUvn9AIdIEplTIELJLO0SelUnm7nApB27YF+YusRyiV8mX4QBcYAMAczMd3CoVwPLjQU8YE+WH/Z6UD7E/gC8xEa6Qz9AV1dUlH8F5wf2aPN+HuucAXmIgCeXLFwf0w911At6AlY7ZJZ9if4Be4VArVTbbKhyzLt5+xwBfYRCJDpDP0BVXiKzxra6UT9AkTDZbOsD+BLzABR0ln6IuKfAdvQH9mP3/GAl9gMJ8qHaFPYrGwPWJ3YJYFRKPSKfqEffwZC3SBOZ2OMHCOdI4+iUSAgQOlU3iGBw8ulziYzuFUypfhfRmqp/LV1WcDOEw6R58NCeTpe59QsH/WI3aeeKLjbxZ0QqALTMCXpTP0B48YIR3BO8OHSyfoF2NZvvysBbbA+dbWk0A0UzpHf9Do0dIRPMNjxkhH6K+mzkymUTrEewWywLx4cRV2774TAdvT67145MhQ79i4F9fUAME/2iACfsnz5vnqLyyQBS5s334diHz7zWCPRSLA2LHSKdw3blyQv8D6B6KTCiNGzJWOsa/A/akWstlLQHStdA6n8IQJ0hFcRx/8oHQE5zBf15nJfFo6xl6BKnBnLvcpBn6DgB86/5OjjgLq66VTuKehARyuc30iol8WMplPSAcBAlJgTqcj+Uzm28T8GwC+OgfpN8sCTj5ZOoVr+NRTw3jDSg0T3ZvPZq+Vvj7s+wIXM5kx+draRSD6DsK08u6DJ00K7F1KBxSNAhMnSqdwiwXge/lJkx4tZjJjJEP4EjNTPpO5nImeD/N7kQCU7xGePFk6heP4tNNC/y07MZ9liF7qzGav4XQ64vn8Xk/YE/lcbiQx38fA2dJZPGMM6J57gM0heTXysGHgSy8Nx7fPPUTMj7Ixn47PmuXZHrq++9MttrScBWBFRZUXACwLfO654ThfJAJPm1ZR5QUAJjoHkciKYjbr2W2XvvoTLmSzFxvLWgjmYdJZRBx5JDgMh9JTpgAjR0qnkHKoAR4u5HJNXkzmmwJ35HJTGbgPQDCf+nbKmWcG+rILjxpVPvetbHXM/LvObHaa2xP5osDFTGaMxZwBEMwnvp1EBHzsY8Bg324CsV88dChg2+E4Dei/agLud/sbavECcypllYjuAVA5D8ceTDwObm4G4nHpJD3X0ADMnh3Oy2F9N7BkWXe7ea1YvMD5iRM/Q4Avn7UUNXAg+JJLysXwuwEDgObm8n+rf0LMZ+UnTvyka+O7NXBPcDpdU6ipeR3AEZI5fK2zE/T73/v38tIhh4Bnzw7GPzRy1sW6usZTc7PjewmLrsD52tpPQMt7YPX14I9/HBg/XjrJvzr2WPCnPqXlPbhR+dra2W4MLFpgYp4jOX9g1NWBEwnwOeeUH0GUVlUFPv98sG0HdqtYrxHzla6M68agPVFobT2cS6X1khkCads20KJFwBtviEzPo0eDzjuv/I2z6g0DoiPjtu3o2zSrnBysN7hUmg4tb+8NHgy++GJg9WrQkiXenRsPHw4+4wxg7FhU0CvZnGQx8zQAv3ZyULECg/k0vV7YD+PHg8eNK6/Ezz4LWrfO+bcdEpVvKjnlFODoo50duwIRMBmhKTBRiLZpEEJU3pJn7FhwRwfo5ZeB114D3n677+/itSzgsMOAY44BH398uDcb8J7jn3m5AgOjBOcOn4aG8n3UkycD3d3Ahg2gtjbw1q2gLVvK7yPetav8/wHlx/xqa8s3jQwZAhoyBDx8OHD44YF9BUoAOP6Zlyxw8O4VDIrqauCoo8BHlV/p05MDaz2v9YTju9tLXkYK95PeSv0rxz/zkgUuCM6tlATHP/NyBSby6b2BSrlmi9MDyhWY+TWxuZWSsdrpASUPoZ8VnFsp7xEtdXpIsQJbxjwoNbdSEojoT06PKVbgumRyCQOvSs2vlJeYeXV02bJnnB5XrMBExBbzHVLzK+UlC/gZpVJ9vD3ugOPKyVvWLwHskMyglNsI6NjZ3X2PG2OLFniYbXcws6M3dyvlNwb4xZDm5nY3xhbfE4u7u78PXYVVeHWyMTe6Nbh4gRuam98B8y3SOZRyBfNNDU1Nrt20JF5gAIh1d/8YQJt0DqUctrlgWT9xcwJfFJiamzuJ+fvSOZRy2HeG2XaHmxP4osAAEB006A4AL0rnUMohr8Ta2n7u9iS+KTBNnbqbgaulcyjlBAaupjlzut2exzcFBoD6ROIREP1BOodS/dRan0gs9GIiXxUYACLG/AeAXdI5lOqjrogx/+XVZL4rcF0y+ToR3SadQ6m+IODWuqYmz+7x912BASAPXA/gbekcSvXS5l0eX03xZYGH2XYHiL4lnUOp3mDmawYnk9u9nNOXBQaA2PLldwN4WjqHUj30XHzlSlceWDgQX78aIZ/JnAyiZ+Djf2iUAmAIOD2WSHi+4Pi6GPFk8jkAnv+rplSvEP1aoryAzwsMAEz0DQDbpHMotR9bTak0V2py3xe43rbbwPwN6RxKvS/mr7v5tNHB+PoceC9mpmIut4iBqdJZlNqLgcfjtn0WEYm9mcb3KzBQ3j9rN9GV0Du0lH90MXCFZHmBgBQYAAbY9ioQfU86h1J7XN+QSLwsHSIwBQaA2PLlNwDw5CZxpfaHgEWxrq4fSucAAnIOvK+OdHqYVVOzHMDh0llURdpgurpOamhufkc6CBCwFRgo76FFxswGkJfOoipOnoCL/VJeIIAr8F6dmcy5FlGGgQaPpjQAXiZgJQNrmKgdxhiyrIEwZhSIJgGYACDiUZ6wK4HoRTAvB9F6NqYdlmUR80ACxjDQCOB4eLQIEdBRIrIbbHuxF/P1VGALDACdLS0TQfQAEY13cZqnQPQrUyrlDna9ryOdHmZVVycBzAHRSS5mCrPnQDSvZFmZATNmvHugX9iZyw0nYCaYPw9gsluBmHk1LOviett+3q05+irQBQYAbm2NFUqlGwFcCaDKsYGJHrRKpRuiTU1P9DoTMxUWLLiQmW8m4BjHMoUYA68ScHU8kejTC8CKLS1nmEhkLpinOxhrNzPfHq+qmkszZvjyhfSBL/BeHS0tx1uWdT2AJvT9MNaAuZWAG2LJZL9fRMXpdDRfXf0DIvpKf8cKMyb6SXzXrrnU3Fzs71iFbHYyA3MBfAx9P7zezUQtxrKuGzBjxt/7m8lNoSnwXsX580ebSORSEDWBeWIPf9trYH7AikTuis6c+abTmfLZ7BwAt0PPj99rN4iuitv2XU4PvHP+/KNNJPIFBmYDGNvD37YCzC1EdHcskVjvdCY3hK7A++pIp4dZVVWTmehYAEeSZUUZaCDmdjC/y8AqY1lLB9j2Krez5LPZfwPg+Ac1yBi4rD6RcP3dWDtaW4+zdu8+hYBjQXQIEw0koIONKVqWtY6BVWbXrmf89O1yT4W6wH5TyGZvYuBr0jn8gIAbY4nEN6VzBF3grgMHWbSt7VowL5POIY5oZbSr6zrpGGGgK7DHCrncFGbu9TfbYULGnB5ranpSOkcY6ArssZhtLwHwsHQOMUQPanmdowWWUbH7XjNwq3SGMNECC4i1tT0EYIt0Ds8RvRPftGmRdIww0QIL2PPSq0elc3iNmRd58cKvSqIFFkJAxZ0HWkRPSWcIGy2wEAZcv3nEbwyzr29LDCItsBBm3iidwXNE+r4rh2mBhVjGHPBRuTAioOJ+ZrdpgYUUo9Ed0hm8Fqura5fOEDZaYCFDpk/vAFCSzuGhblxwgS+fqQ0yLbCQPfsJV9I54VvSeyiHkRZYEtEa6QheYWCddIYw0gJLYn5ROoJXCHhBOkMYaYEFMdDvbXuCgomWSmcIIy2wpOrqB1EZX2QZAv4sHSKMtMCC6i+6aBMBf5HO4TYCFsdtu/JuXPGAFlgYE90incFtzPw/0hnCSnfkEMbMVMjlngLwIeksLnk6Ztun6SUkd+gKLIyIGMxXIZznwoaAr2h53aMF9oF4MvkcATdL53AaAT+KJRJPS+cIMy2wT0Tb2q4FsEQ6h1MYeDw6cOC3pHOEnRbYJ2jOnO6SMTYA8be+O+DlUldXgqZO3S0dJOz0SyyfyedyI8H8EIATpLP00fMgmq6XjbyhK7DPxG17YxfzR0D0oHSWPvjTrq6uj2h5vaMrsE8xM+Vzuf8k4HoAMek8B1Egom9HZ868Rb9x9pYW2OeK8+ePLkUiP6TyW/b8dsRkGEhHSqVvRGfNWisdphJpgQNiZ0vLMSXL+hKAZgDDheNsAvBAxJjb6pqaXhXOUtG0wAHDqZSVb2ycQESngnk0gDFMNJqYB4OoHsw1AOIAatH7Q+8CgF0A8iDqAnMnE20j5rVgfpOJ1rIxS+uff/5lSqWMwz+aUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUkoppZRSSimllFJKKaWUUiqA/h8HPN9t/QOkLQAAAABJRU5ErkJggg==",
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
