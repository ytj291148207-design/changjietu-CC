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

// 深色模式卡片不要边框（边框宽 0、阴影关）；浅色保留阴影轮廓。
// 开发者模式卡片在此之后由 styleDevCard/applyDevAppearance 覆盖：浅色加 1pt 边框、深色 0。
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
        thumbView.layer.cornerRadius = 6.0;
        thumbView.layer.masksToBounds = YES;
        [row addSubview:thumbView];
        BOOL squareIcon = fabs(thumbnail.size.width - thumbnail.size.height) < 1.0;
        CGFloat thumbW = squareIcon ? 26.0 : 30.0;
        CGFloat thumbH = squareIcon ? 26.0 : 44.0;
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

// 机壳素材（夕熙提供，裁紧机壳 410x806 JPEG base64 内嵌（原图裁 x250-1070 y250-1862），屏幕内沿换算见 drawRect）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAcFBQYFBAcGBgYIBwcICxILCwoKCxYPEA0SGhYbGhkWGRgcICgiHB4mHhgZIzAkJiorLS4tGyIyNT"
        @"EsNSgsLSz/2wBDAQcICAsJCxULCxUsHRkdLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCz/wAARCAMm"
        @"AZoDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhBy"
        @"JxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKT"
        @"lJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAA"
        @"AAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRom"
        @"JygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExc"
        @"bHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD6QpKWkoAKKQ0maAFJpM0hNNLUAOzTSaaWphegCTdRuqEvSGSg"
        @"CbdRuqDzKTzKALG6jdVfzKPMoAn3Ubqg8yjzBQBPuo3VB5lHmUAT7qN1QeZR5lAE+6jdUHmUeZQBPuo3VB5lHmUAT7qN1V/Mo8ygCxuo3VB5lJ"
        @"5lAFjdRuqv5lHmUAWN1G6q/mUeZ70AWN1G6q/mUeZQBY3Ubqr+ZR5lAFjdRuqv5lHmUAWN1G6q/mUeZ70AWd1G6q3mUvmUAWd1LuquJKUPQBYB"
        @"pQahD08NQBJmlFMBpQaAH0UmaWgBaKSigApDS000ABNNJoJpjNQAFqjZ6a74rK1fW7LRrQ3N9cLDHnaueWc/3VUcsfYUAaTS4qvPeR28RlmlSK"
        @"MdWdgoH4muK1HxFq1xYvfPNbeGNIXreX5XzWHsp+Vfodx9q8v1z4r+ANMuC0UGo+ML5f8AlvcuUhz7bu30UUAezz+O/D8LlF1JLhx/DbI0x/8A"
        @"HAarnx1bOf3GlaxOOxW02j/x4ivnm+/aK8RHKaPo+kaVF22wmVh+LHH6Vz9z8bviHckn/hI5YQe0MMcYH5LQB9S/8JnKenhzWj/2yj/+Lo/4TK"
        @"X/AKFzWv8Av1H/APF18mN8WfHrNk+K9Tz7TEUn/C1/Hn/Q2ap/3/NAH1p/wmU3/Qua1/36j/8Ai6T/AITKb/oXNa/79R//ABdfJn/C1/Hn/Q2a"
        @"p/3/ADR/wtfx5/0Nmqf9/wA0AfWf/CZTf9C5rX/fqP8A+Lo/4TKb/oXNa/79R/8AxdfJn/C1/Hn/AENmqf8Af80f8LX8ef8AQ2ap/wB/zQB9Z/"
        @"8ACZTf9C5rX/fqP/4uj/hMpf8AoXNa/wC/cf8A8XXyZ/wtfx5/0Nmqf9/zR/wtfx5/0Nmqf9/zQB9Z/wDCZS/9C5rX/fqP/wCLo/4TKX/oXNa/"
        @"79R//F18mf8AC1/Hn/Q2ap/3/NH/AAtfx5/0Nmqf9/zQB9af8JlL/wBC5rX/AH6j/wDi6T/hMpf+hc1r/v1H/wDF18mf8LX8ef8AQ2ap/wB/zR"
        @"/wtfx5/wBDZqn/AH/NAH1n/wAJlN/0Lmtf9+o//i6P+Eym/wChc1r/AL9R/wDxdfJn/C1/Hn/Q2ap/3/NH/C1/Hn/Q2ap/3/NAH1n/AMJlL/0L"
        @"mtf9+o//AIuj/hMpv+hc1r/v1H/8XXyZ/wALX8ef9DZqn/f80f8AC1/Hn/Q2ap/3/NAH1n/wmM3/AELmtf8AfqP/AOLo/wCExm/6FzWv+/Uf/w"
        @"AXXyZ/wtfx5/0Nmqf9/wA0f8LX8ef9DZqn/f8ANAH1n/wmUv8A0Lms/wDfqP8A+Lo/4TKb/oXNa/79R/8AxdfJn/C1/Hn/AENmqf8Af80f8LX8"
        @"ef8AQ2ap/wB/zQB9Z/8ACZTf9C5rX/fqP/4uk/4TKb/oXNa/79x//F18m/8AC1/Hn/Q2ap/3/NH/AAtfx5/0Nmqf9/zQB9Zf8JlN/wBC5rX/AH"
        @"6j/wDi6P8AhMpv+hc1r/v1H/8AF18m/wDC1/Hn/Q2ap/3/ADR/wtfx5/0Nmqf9/wA0AfWX/CYzf9C5rX/fqP8A+Lo/4TKb/oXNa/79R/8AxdfJ"
        @"v/C1/Hn/AENmqf8Af80f8LX8ef8AQ2ap/wB/zQB9Zf8ACZTf9C5rX/fuP/4uj/hMpv8AoXNa/wC/cf8A8XXyb/wtfx5/0Nmqf9/zR/wtfx5/0N"
        @"mqf9/zQB9ZHxlMBk+HNa/79R//ABdSy+K54UVjoGrNu6BVjJ/9Dr5IPxW8eH/mbNU/7/moo/ib42hfcnijUwemfPNAH1v/AMJlN/0Lmtf9+4//"
        @"AIulHjdE/wBdomsxD1NsG/kxr5M/4Wv48B/5GzVP+/5q1B8Z/iFbkFfFF2/tIqOP/HlNAH1dH490IkLPdS2h9Lm3ki/UjH61t2Wq2l/F5lndw3"
        @"Kf3opA4/SvlKx/aG8ZQYW+j0vU4+4ntQpP4piuh0340eDtUuFbXPDM+j3J/wCXzTJclT64+Vh+ZoA+mVmz3qZZM15f4e8S3GoWxufDOv2viqzQ"
        @"Ze2mby7qMfXAP/fSn6112i+J7LWGeGMvb3kQzLazrslT3x3HuMigDplapAapxy5qdWzQBODTgajBpwNAD6M0lFAAaaTSmmMaAEY1A74p7tWTrW"
        @"rW+j6XPf3JPlQrnC9WPQKPcnAH1oAo+IvEK6RHFDDCbvULklba2U4LnuxPZR3P4da8k8c/ELT/AAHdO920Wv8AjF1/1bf8e9gD0GO3+6OT1Jp3"
        @"xB8cT+A9Fa/kZH8Ya4mYR94WMHbA9ug9Tk9q+bo473WNTWONZry9u5MADLvK7H8ySTQBoeJfFuueLtRN7reoS3kn8KscJGPRVHCj6VteEfhN4w"
        @"8aKs2maU8dm3/L3cnyovwJ5b/gINe7fC79n/TtAgh1bxXDHqGqnDpaN80Nv9R0dv0Hv1r2sAKoUABQMADgAU7AfO+jfsqpsVtc8Snd3jsoOB/w"
        @"Jj/7LXW2n7NXgO3UCb+1LsjvJchc/wDfKivW6KdgPNU/Z9+HCf8AMFmf/evJf/iqlHwE+G4/5l8/+Bc3/wAVXotFAHnX/ChPhv8A9C8f/Aub/w"
        @"CKo/4UJ8N/+heP/gXN/wDFV6LRQB51/wAKE+G//QvH/wAC5v8A4qj/AIUJ8N/+heP/AIFzf/FV6LRQB51/woT4b/8AQvH/AMC5v/iqP+FCfDf/"
        @"AKF4/wDgXN/8VXotFAHnX/ChPhv/ANC8f/Aub/4qj/hQnw3/AOheP/gXN/8AFV6LTJporeCSeeRIoo1Lu7nCqo5JJ7CgDz3/AIUJ8N/+heP/AI"
        @"Fzf/FUf8KE+G//AELx/wDAub/4quJ8Y/tOWVheyWfhbTF1ERkqby5YpGx/2VHJHuSPpXFt+0942LZWy0ZR6eQ5/wDZ6QHtX/ChPhv/ANC8f/Au"
        @"b/4qj/hQnw3/AOheP/gXN/8AFV4p/wANO+N/+fPRv/Ad/wD4uj/hp3xv/wA+mjf+A7//ABdGgHtf/ChPhv8A9C8f/Aub/wCKo/4UJ8N/+heP/g"
        @"XN/wDFV4p/w0743/59NG/8B3/+Lo/4ad8b/wDPpo3/AIDv/wDF0aAe1/8AChPhv/0Lx/8AAub/AOKo/wCFCfDf/oXj/wCBc3/xVeKf8NO+N/8A"
        @"n00b/wAB3/8Ai6P+GnfG/wDz6aN/4Dv/APF09APa/wDhQnw3/wCheP8A4Fzf/FUf8KE+G/8A0Lx/8C5v/iq8U/4ad8b/APPpo3/gO/8A8XR/w0"
        @"743z/x56N/4Dv/APF0tAPa/wDhQnw3/wCheP8A4Fzf/FUf8KE+G/8A0Lx/8C5v/iq8w0H9qbUEukTxBoNtLbk/NJZMyOo9drEg/TIr6A8OeJdJ"
        @"8WaHDq2jXa3VpLxkcMjd1YdQR6UwOO/4UJ8N/wDoXj/4Fzf/ABVH/ChPhv8A9C8f/Aub/wCKr0WigDzr/hQnw3/6F4/+Bc3/AMVR/wAKE+G//Q"
        @"vH/wAC5v8A4qvRaKAPOv8AhQnw3/6F4/8AgXN/8VR/woT4b/8AQvH/AMC5v/iq9FooA86/4UJ8N/8AoXj/AOBc3/xVH/ChPhv/ANC+f/Aub/4q"
        @"vRaKAPN3/Z/+HD/8wORf927l/wDiqpXH7OPw+mUiO11C3PrHdk/+hA16rRQB4Nqv7K+jyox0nxFe2z9luYllX812mvMvFPwA8beG43uILSPWLV"
        @"OTJYks4HqYzhvyBr7GoosB+etpeX2j6gtxaTz2V3A3DxsY3Qj3HIr2fwd8YLTxG9vpnjWQWl+hAtNcg/dujdvMx0/3hx6jvXs3xD+EPh74gWsk"
        @"ssK2Gr4/d38KAMT2Eg/jH6+hr5E8XeENX8E+IJdI1i38qZPmR15SVOzqe4P/AOupsB9kaHr91Hfro2tbFv8AbuguE4jvE67l9GxyR+I46dZFJk"
        @"V8sfCLxyNYt4fA+u3TIcg6Relvnt5Ryse70J+76Hjoa+hfC+tTajaSW96oj1KyfybpBwC3ZwP7rDn8x2oA6pWqUGqsbcVOpoAlFLTRS0AIajY0"
        @"81G5oAhlbANcL4hvIL7xKIbuQJpWhQm/vGPTftJUH/dXLfVhXaXEixozudqqCWPoK8B+J2vSad8Grq6yUvPFd8c+ohzux9Nqov40AeG+M/FF14"
        @"y8XX+t3RINw/7uPPEUY4RB9BivoX9nj4ZR6To8fjHVYAdQvV/0JHH+piP8f+838vrXgXw78Lnxl4/0rRSD5M8wacjtEvzP+gI/Gvu2OKOGJIok"
        @"EccahEVRgKAMAD8KaAdRRRTAKKKKACiiigAooooAKKKKACiiigArwv8Aac8XXGmeH9O8N2krR/2mWmuSpwTEhAC/Qtz/AMBr3Svmz9qrTJ11fQ"
        @"NVCk27wSWxbsGDbsfiG/ShgfP1FFFSAUUUUAFFFFABRRRQAUUUoIwcjPHFACV61+zt4uuND+I8OjNIxsNZBheMngSgEo3142/jXktd58FNMm1T"
        @"4w6AkKki3n+0yEfwogLE/oB+NAH2xRRRVAFFFFABRRRQAUUUUAFFFFABRRRQAVxnxQ+Htp8RPCUti6ompW4MllcHqj/3Sf7rdD+B7V2dFAH55z"
        @"w3WlalJBKsltd2spVh0aN1P6EEV9T+D/F41rRdD8Z7gJZCNM1gDgb8gCQ/iVb6Ma84/aW8JJo/je2162j2waxGTJgcCZMBj+IKn65qH4Bagt7P"
        @"4g8I3DZh1O0M8QPaROuPcqx/75qQPquFqtIa5HwRrLat4ctWnbN1Evkzf76nax/MV1kZoAnBp1MU06gBGqJzUrVC9AHNeNrprXwdqkiHDtA0Sn"
        @"3f5B/6FXzv+0XdCC+8MaHGcJZaeZSo9XbH8kFe++Pznw9HF/z2vLdD9PNU/wBK+av2h5zL8W5os8QWdvGP++N3/s1AHTfss6Os/inWtXdc/Y7V"
        @"YEPoZGyf0Q/nX07Xhn7LFqE8Ga5dY5lvljz7LGD/AOzV7nVIAooooAKKKKACiiigAooooAKKKKACiiigArn/ABv4N0/x34VudE1HKLJh4plGWh"
        @"kH3XH9R3BIroKKAPhzxj8K/FXgq9kjv9MmntQTsvLdDJC49cj7v0ODXIGNwcFGB+lfonn9aiNtAxy0ERPqUFKwH54bG/un8qNjf3T+Vfod9ltv"
        @"+faH/v2P8KPstt/z7Q/9+x/hRYD88djf3T+VGxv7p/Kv0O+y23/PtD/37H+FH2W2/wCfaH/v2P8ACiwH547G/un8qNjf3T+Vfod9ltv+faH/AL"
        @"9j/Cj7Lbf8+0P/AH7H+FFgPzx2N/dP5UbG/un8q/Q77Lbf8+0P/fsf4UfZbb/n2h/79j/CiwHwRoXhHX/E14lto+kXd5IxxmOM7R7ljwB9TX1h"
        @"8HfhNH8OtLlu7547jXL1QszpysKdfLU9+eSe+B6V6YAFXaoAHoOBRTsAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAeUftH6Ouo/CWS8C5k"
        @"026jnB9Ax2N/6EPyr5z+Emp/2T8WfD1xu2q90sDe6yAof/AEKvrX4r2ovPhH4miIzixeQfVcN/SvijQbg2viPTbhTgxXUTg/RwaTA+sPD12dF8"
        @"ZaxYk4jF2XA9nUH+ea9Rt5BIisp4IryTxB+4+JOqFeN8UMn6sK7/AMNakJ7ZUY84pAdMpp9RrT6AEaoZKmaoJKAOP8ef8gyw/wCwjb/+hGvmL4"
        @"+E/wDC5tW56JB/6JSvp7xyjyadYBEZyNRgOB6Amvl/48sH+MerMOhSD/0SlAHtf7MUe34XXb/39SkP/jkdeyV5B+zN/wAkol/7CMv/AKClev1S"
        @"AKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDB8"
        @"eR+b8OvESf3tNuB/5Davg61OLyEj++v86+9vGX/Iia/wD9g64/9FtXwTa83kIH99f50mB9Y+KP+Si3f/XpF/6E1augXht5wueKy/E6OfHtxPsY"
        @"RSWkYViOGwzZp9s5R1YdqQHq9lOJ4Qc81armNCv8qoJrpRKpFADmqCTpU7VBJQByfjO4a2sbF1UMTfwrg+5NfLfx3Up8YdVQnJCQ/wDopT/Wvp"
        @"/x3/yDbD/sI2//AKEa+Y/j5/yWbV/9yD/0SlAHt/7M3/JJ5f8AsIy/+gpXr1eQ/szf8knl/wCwjL/6ClevVSAKKKKACiiigAooooAKKKKACiii"
        @"gAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDG8Zf8AIia//wBg64/9FtXwTaHbew"
        @"H0kU/rX3t4y/5ETX/+wdcf+i2r4Jtf+PuH/fH86TA+tvE9y58YvZsq4gtUYMDycse34UyHoKb4o/5KLd/9ekX/AKE1Pi6CkBuaPcmOQDNdUt78"
        @"o57Vw1u5SQGtpbs7Rz2oA7pqgkqdqgkoA4/x3/yDrD/sI2//AKEa+Yvj5/yWbV/9yD/0SlfTvjv/AJB1h/2Ebf8A9CNfMfx8/wCSzav/ALkH/o"
        @"lKAPb/ANmb/kk8v/YRl/8AQUr16vIf2Zv+STy/9hGX/wBBSvXqpAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQBjeMv+RE1/8A7B1x/wCi2r4Jtf8Aj7h/3x/Ovvbxl/yImv8A/YOuP/RbV8E23/"
        @"H3D/vj+dJgfWPif/kol3/16Rf+hNT4egpnif8A5KJd/wDXpF/6E1SQ9BSAspVgSnFQJUlAHqTVBJU7VBJQBx/jr/kHWH/YRt//AEI18x/Hz/ks"
        @"2r/7kH/olK+nPHX/ACDrD/sI2/8A6Ea+Y/j5/wAlm1f/AHIP/RKUAe3/ALM3/JJ5f+wjL/6ClevV5D+zN/ySeX/sIy/+gpXr1UgCiiigAooooA"
        @"KKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAxvGX/Iia//ANg6"
        @"4/8ARbV8E23/AB9w/wC+P5197eMv+RE1/wD7B1x/6Lavgm2/4+4f98fzpMD6x8T/APJRbv8A69Iv/QmqSHpTPE//ACUS7/69Iv8A0Jqkh6CkBZ"
        @"TpUlMSpKAPUWqCSp2qvJQBx/jr/kHWH/YRt/8A0I18yfHz/ks2r/7kH/olK+k/Hl7Eo02y2ytK19BISsbFFG443NjAzg4z1xXzX8fP+Szav/uQ"
        @"f+iUoA9w/Zm/5JPL/wBhGX/0FK9eryH9mb/kk8v/AGEZf/QUr16qQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUU"
        @"UAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf/7B1x/6Lavgm2/4+4f98fzr728Zf8iJr/8A2Drj/wBFtXwTbf8A"
        @"H3D/AL4/nSYH1l4n/wCSi3f/AF6Rf+hNUkPQVH4m/wCSi3f/AF6Rf+hNUsPakBZSpKYlSUAeoNVeSrDVXkoA8w8fPIni7S1DsI5JrbcueDh5f8"
        @"a8C+Pn/JZtX/3IP/RKV778QP8AkbNI/wCu1v8A+hyV4H8fP+Szav8A7kH/AKJSgD2/9mb/AJJPL/2EZf8A0FK9eryH9mb/AJJPL/2EZf8A0FK9"
        @"eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFA"
        @"GN4y/5ETX/APsHXH/otq+Cbb/j7h/3x/Ovvbxl/wAiJr//AGDrj/0W1fBNt/x9w/74/nSYH1l4m/5KJd/9ekX/AKE1Sw9BUXib/kot3/16Rf8A"
        @"oTVND0FIC0lSYqNKkoA9Paq8lWGqvJQB5N8Q9TtIviFoemvKFup3gkjTHLKHkya8N+Pn/JZtX/3IP/RKV9E+P9EtZdS0nWiSLqG8ghHyqQVLN3"
        @"I3DqehGe+a+dfj5/yWbV/9yD/0SlAHuH7M3/JJ5f8AsIy/+gpXr1eQ/szf8knl/wCwjL/6ClevVSAKKKKACiiigAooooAKKKKACiiigAooooAK"
        @"KKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDG8Zf8AIia//wBg64/9FtXwTbf8fcP++P5197"
        @"eMv+RE1/8A7B1x/wCi2r4Jtv8Aj7h/3x/OkwPrPxL/AMlFu/8Ar0i/9CapYegqLxL/AMlFu/8Ar0i/9CapoegpAWkqTFRpUlAHpzVXkqw1V5Ol"
        @"AHHeOv8AkHaf/wBhG3/ma+ZPj5/yWbV/9yD/ANEpX0345/5B9h/2Ebf+Zr5l+Pn/ACWbV/8Acg/9EpQB7f8Aszf8knl/7CMv/oKV69XkP7M3/J"
        @"J5f+wjL/6ClevVSAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooo"
        @"oAKKKKACiiigDG8Zf8iJr/8A2Drj/wBFtXwTa/8AH3D/AL4/nX3t4y/5ETX/APsHXH/otq+Cbb/j7h/3x/OkwPrPxL/yUW7/AOvSL/0Jqmh6Co"
        @"fEv/JRbv8A69Iv/QmqaHoKQFtKkxTEqSgD0xqrydKsNVeSgDzzx3cXL6tp1st5BFbRXVtI0BizJKzM4BDZ+UDb0wc187/Hz/ks2r/7kH/olK95"
        @"8frjxrpTestsPyeWvBvj5/yWbV/9yD/0SlAHt/7M3/JJ5f8AsIy/+gpXr1eQ/szf8knl/wCwjL/6ClevVSAKKKKACiiigAooooAKKKKACiiigA"
        @"ooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDG8Zf8AIia//wBg64/9FtXwTbf8fcP+"
        @"+P5197eMv+RE1/8A7B1x/wCi2r4Jtv8Aj7h/3x/OkwPrTxL/AMlFu/8Ar0i/9CapoegqHxJ/yUW7/wCvSL/0Jqnh6CkBaTpUlMSpKAPS2qCSp2"
        @"qCTpQB5f8AEAf8VdpB/wCm1v8A+hyV4H8fP+Szav8A7kH/AKJSvffiD/yNmkf9drf/ANCkrwH4+f8AJZtX/wByD/0SlAHuH7M3/JJ5f+wjL/6C"
        @"levV5D+zN/ySeX/sIy/+gpXr1UgCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAxvGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P5197eMv+RE1/wD7B1x/6Lavgm2/4+4f98fzpMD608Sf8lFvP+vS"
        @"L/0Jqnh6VB4j/wCSi3f/AF6Rf+hNViHoKQFpKlqNKkoA9Laq8lWGqCSgDy/4g/8AI2aR/wBdrf8A9CkrwL4+f8lm1f8A3IP/AESle+fEFh/wmG"
        @"krnnzrY/8Aj8leB/Hz/ks2r/7kH/olKAPb/wBmb/kk8v8A2EZf/QUr16vIf2Zv+STy/wDYRl/9BSvXqpAFFFFABRRRQAUUUUAFFFFABRRRQAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQBjeMv8AkRNf/wCwdcf+i2r4Jtv+PuH/AH"
        @"x/Ovvbxl/yImv/APYOuP8A0W1fBNt/x9w/74/nSYH1j4mmij+JNxG8qI8lpEEVmALfM3Qd6tw9BWf4wWFvHt4XRTIsNnsYjkfv+cHtWjD0FIC2"
        @"lSVGlSUAelNUElWGqB6APFfiZY3jfF/wzercGOzURo0RV8SPvk5BA28Z7kHmvG/j5/yWbV/9yD/0SlfT3jv/AJBlgP8AqI2//oRr5g+Pn/JZtX"
        @"/3IP8A0SlAHuH7M3/JJ5f+wjL/AOgpXr1eQ/szf8knl/7CMv8A6ClevVSAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKK"
        @"ACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigDG8Zf8iJr/AP2Drj/0W1fBNr/x9w/76/zr728Zf8iJr/8A2Drj/wBFtX"
        @"wTbf8AH3D/AL4/nSYH1N40/wCSjy/9cbX/ANH1rw9BWT4zGfiRN7QWv/o6teHoKQFtOlSVGlS4oA9IaoZKnaoHoA4T4gapYxNpWmSXKLez30Mk"
        @"cP8AEyhjk+w4PWvmz4+f8lm1f/cg/wDRKV9BePb2aLxRY2Yx5U0tox9ch5a+ffj5/wAlm1f/AHIP/RKUAe3/ALM3/JJ5f+wjL/6ClevV5D+zN/"
        @"ySeX/sIy/+gpXr1UgCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKK"
        @"KKACiiigAooooAxvGX/Iia//ANg64/8ARbV8E2v/AB9w/wC+P5197eMv+RE1/wD7B1x/6Lavgm2/4+4f98fzpMD6p8XjPxHuP+ve1/8AR1a0PQ"
        @"Vl+Lh/xcW6/wCve1/9HVqQdBSAtpUtRpUlAHpDVDJUzVC9AHlvxEH/ABWWkN6y2/8A6HJXgXx8/wCSzav/ALkH/olK9/8AiJ/yN2jn/ptb/wDo"
        @"UleAfHz/AJLNq/8AuQf+iUoA9v8A2Zv+STy/9hGX/wBBSvXq8h/Zm/5JPL/2EZf/AEFK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUA"
        @"FFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAGN4y/5ETX/wDsHXH/AKLavgm2/wCPuH/fH86+9vGX"
        @"/Iia/wD9g64/9FtXwTbf8fcP++P50mB9WeLefiJd/wDXva/+jq1IOgrL8WnHxEu/+ve1/wDR1akHQUgLiVJio0qWgD0Y1C9TGonoA8u+If8AyN"
        @"ukf9drf/0OSvAPj5/yWbV/9yD/ANEpXv8A8Q/+Ru0j/rtb/wDoclfP/wAfP+Szav8A7kH/AKJSgD3D9mb/AJJPL/2EZf8A0FK9eryH9mb/AJJP"
        @"L/2EZf8A0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRR"
        @"QAUUUUAFFFFAGN4y/5ETX/APsHXH/otq+Cbb/j7h/3x/Ovvbxl/wAiJr//AGDrj/0W1fBNt/x9w/74/nSYH1Z4t/5KJdf9e9r/AOjq1YOgrK8W"
        @"/wDJRLr/AK97X/0dWtB0FIC2lSfhTE6VJigD0VqiepTUT0AeNfEvWo4Pit4e0dkYyXXkyqw6AK8ma8U+Pn/JZtX/ANyD/wBEpX0X8Q/D8E2raP"
        @"r3mlZ4LqG32eUhDKWbHzEbl+8ehwe9fOnx8/5LNq/+5B/6JSgD2/8AZm/5JPL/ANhGX/0FK9eryH9mb/kk8v8A2EZf/QUr16qQBRRRQAUUUUAF"
        @"FFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/AJETX/8AsH"
        @"XH/otq+Cbb/j7h/wB8fzr728Zf8iJr/wD2Drj/ANFtXwTbf8fcP++P50mB9V+LXVfiPcqWUM1va4BPJ/fdq14BwK5/xnoUOp/F2C/kldH023SS"
        @"NV6MST1/Kuhg6CkBbSpajjqWgD0M1E9SmonoA5Dx7/yCrD/sJW//AKEa+Xfj5/yWbV/9yD/0SlfUXj3/AJBVh/2Ebf8A9CNfLvx8/wCSzav/AL"
        @"kH/olKAPcP2Zv+STy/9hGX/wBBSvXq8h/Zm/5JPL/2EZf/AEFK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFF"
        @"FFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAGN4y/5ETX/wDsHXH/AKLavgm2/wCPuH/fH86+9vGX/Iia/wD9g64/9FtXwT"
        @"bf8fcP++P50mB9b+IP+Si3n/XpF/6E1XIOgqnr/wDyUa8/69Iv/Qmq7B0FIC4lS1ElS0AehGonqU1E/SgDkPHv/IKsP+wjb/8AoRr5d+Pn/JZt"
        @"X/3IP/RKV9RePf8AkE2H/YRt/wD0I18u/Hv/AJLNq/8AuQf+iUoA9w/Zm/5JPL/2EZf/AEFK9eryH9mb/kk8v/YRl/8AQUr16qQBRRRQAUUUUA"
        @"FFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf/AOwd"
        @"cf8Aotq+Cbb/AI+4f98fzr728Zf8iJr/AP2Drj/0W1fBNr/x9w/76/zpMD631/8A5KNef9ekX/oTVeg6CqWv/wDJRrz/AK9Iv/Qmq7B0FIC5HU"
        @"tRpUlAHoJqJ6lNRPQByHj3/kFWH/YSt/8A0I18u/Hz/ks2r/7kH/olK+ovHv8AyCbD/sI2/wD6Ea+Xvj5/yWbV/wDcg/8ARKUAe3/szf8AJJ5f"
        @"+wjL/wCgpXr1eQ/szf8AJJ5f+wjL/wCgpXr1UgCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoo"
        @"ooAKKKKACiiigAooooAKKKKACiiigAooooAxvGX/Iia/8A9g64/wDRbV8E23/H3D/vj+dfe3jL/kRNf/7B1x/6Lavgm2/4+4f98fzpMD6417/k"
        @"o17/ANekX/oTVeg6CqOvf8lFvf8Ar0i/9Car8HQUgLaVLUcdS0Ad+aiepTUT0Ach49/5BVh/2Erf/wBCNfLvx8/5LNq/+5B/6JSvqLx7/wAgmw"
        @"/7CVv/AOhGvl34+f8AJZtX/wByD/0SlAHuH7M3/JJ5f+wjL/6ClevV5D+zN/ySeX/sIy/+gpXr1UgCiiigAooooAKKKKACiiigAooooAKKKKAC"
        @"iiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAxvGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P5"
        @"197eMv+RE1/wD7B1x/6Lavgm2/4+4f98fzpMD6417/AJKNef8AXpF/6E1aFv0FUNd/5KNe/wDXpF/6E1X4OgpAXE6VLio46loA701E9SmonoA5"
        @"Dx7/AMgqw/7CNv8A+hGvl34+f8lm1f8A3IP/AESlfUXj3/kFWH/YRt//AEI18vfHz/ks2r/7kH/olKAPb/2Zv+STy/8AYRl/9BSvXq8h/Zm/5J"
        @"PL/wBhGX/0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRR"
        @"RQAUUUUAFFFFAGN4y/5ETX/+wdcf+i2r4Jtv+PuH/fH86+9vGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P50mB9c67/yUa9/69Iv/AEJq0IOgrP"
        @"13/ko17/16Rf8AoTVoQdBSAuR1LTI6koA7w1C9TGoXoA5Hx7/yCrD/ALCNv/6Ea+Xvj5/yWbV/9yD/ANEpX1D49/5BVh/2Erf/ANCNfL3x8/5L"
        @"Nq/+5B/6JSgD2/8AZm/5JPL/ANhGX/0FK9eryH9mb/kk8v8A2EZf/QUr16qQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABR"
        @"RRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/AJETX/8AsHXH/otq+Cbb/j7h/wB8fzr728Zf8iJr/wD2Drj/"
        @"ANFtXwTbf8fcP++P50mB9c65/wAlGvf+vSL/ANCatG36Cs/XP+SjXv8A16Rf+hNWjAOBSAuR1LUcdS0Ad0ahepWqJ6AOR8e/8gqw/wCwjb/+hG"
        @"vl74+f8lm1f/cg/wDRKV9QePf+QVYf9hG3/wDQjXy/8fP+Szav/uQf+iUoA9v/AGZv+STy/wDYRl/9BSvXq8h/Zm/5JPL/ANhGX/0FK9eqkAUU"
        @"UUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAGN4y/w"
        @"CRE1//ALB1x/6Lavgm2/4+4f8AfH86+9vGX/Iia/8A9g64/wDRbV8E23/H3D/vj+dJgfXWuf8AJRr3/r0i/wDQmrRt+grO1v8A5KNe/wDXpF/6"
        @"E1aVv0FIC7HUuKjj6VJQB3DVE9SmonoA5Dx7/wAgqw/7CNv/AOhGvl/4+f8AJZtX/wByD/0SlfUHjz/kFWH/AGEbf/0I18vfHz/ks2r/AO5B/w"
        @"CiUoA9w/Zm/wCSTy/9hGX/ANBSvXq8h/Zm/wCSTy/9hGX/ANBSvXqpAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABR"
        @"RRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQBjeMv+RE1/wD7B1x/6Lavgm2/4+4f98fzr728Zf8AIia//wBg64/9FtXwTb"
        @"f8fcP++P50mB9d63/yUa9/69Iv/QmrSg6Cs3Wv+SjXv/XpD/6E1adv0FIC5HUuBUcY4qXFAHbGonqU1C9AHI+PP+QVYf8AYSt//QjXy/8AHz/k"
        @"s2r/AO5B/wCiUr6f8ef8guw/7CNv/wChGvmD4+f8lm1f/cg/9EpQB7f+zN/ySeX/ALCMv/oKV69XkP7M3/JJ5f8AsIy/+gpXr1UgCiiigAoooo"
        @"AKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAxvGX/ACImv/8A"
        @"YOuP/RbV8E23/H3D/vj+dfe3jL/kRNf/AOwdcf8Aotq+Cbb/AI+4f98fzpMD671r/ko17/16Rf8AoTVp2/QVm61/yUa9/wCvSL/0Jq07foKQF2"
        @"OpajjqWgDtGqF6maoXoA5Dx5/yC7D/ALCNv/6Ea+X/AI+f8lm1f/cg/wDRKV9QePP+QXYf9hK3/wDQjXy/8fP+Szav/uQf+iUoA9w/Zm/5JPL/"
        @"ANhGX/0FK9eryH9mb/kk8v8A2EZf/QUr16qQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUU"
        @"AFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/AJETX/8AsHXH/otq+Cbb/j7h/wB8fzr728Zf8iJr/wD2Drj/ANFtXwTa/wDH3D/vj+dJgfXm"
        @"s/8AJR73/r0h/wDQmrUt+grL1n/ko17/ANekP/oTVq2/QUgLsfSpcVFH0qagDsmqF6maoXoA5Dx5/wAguw/7CNv/AOhGvl/4+f8AJZtX/wByD/"
        @"0SlfUHjz/kF2H/AGEbf/0I18v/AB8/5LNq/wDuQf8AolKAPcP2Zv8Akk8v/YRl/wDQUr16vIf2Zv8Akk8v/YRl/wDQUr16qQBRRRQAUUUUAFFF"
        @"FABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf8A+wdcf+"
        @"i2r4Jtv+PuH/fH86+9vGX/ACImv/8AYOuP/RbV8E23/H3D/vj+dJgfXms/8lHvv+vSH/0Jq1bfoKytY/5KPff9ekP/AKE1a1v90UgLsdTVFHUt"
        @"AHYtUL1M1QPQByHjz/kGWH/YSt//AEI18w/Hz/ks2r/7kH/olK+nvHn/ACC7D/sI2/8A6Ea+Yfj5/wAlm1f/AHIP/RKUAe3/ALM3/JJ5f+wjL/"
        @"6ClevV5D+zN/ySeX/sIy/+gpXr1UgCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAC"
        @"iiigAooooAKKKKACiiigAooooAxvGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P5197eMv+RE1/wD7B1x/6Lavgm2/4+4f98fzpMD691j/AJKPff"
        @"8AXpD/AOhNWtb9BWTrH/JR77/r0h/9Cata36CkBejqWo46loA69qgepmqF6AOQ8ef8gyw/7CNv/wChGvmD4+f8lm1f/cg/9EpX0/47/wCQZYf9"
        @"hG3/APQjXzD8fP8Aks2r/wC5B/6JSgD2/wDZm/5JPL/2EZf/AEFK9eryH9mb/kk8v/YRl/8AQUr16qQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFF"
        @"ABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf/AOwdcf8Aotq+Cbb/AI+4f98f"
        @"zr728Zf8iJr/AP2Drj/0W1fBNt/x9w/74/nSYH17rH/JR77/AK9If/QmrXt+grI1j/ko99/15w/+hNWtbdBSA0I6lqKKpaAOtaoXqdqgkoA5Dx"
        @"3/AMgyw/7CNv8A+hGvmH4+f8lm1f8A3IP/AESlfTvjv/kGWH/YRt//AEI18w/Hz/ks2r/7kH/olKAPcP2Zv+STy/8AYRl/9BSvXq8h/Zm/5JPL"
        @"/wBhGX/0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFAGN4y/5ETX/+wdcf+i2r4Jtf+PuH/fH86+9vGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P50mB9e6x/yUe+/69If/AEJq1rboKyNY"
        @"/wCSj33/AF5w/wDoTVr23QUgNCPpU3FQR9KnoA6xqhk6VM1QydKAOP8AHf8AyDLD/sI2/wD6Ea+Yfj5/yWbV/wDcg/8ARKV9PeO/+QZYf9hG3/"
        @"8AQjXzD8fP+Szav/uQf+iUoA9w/Zm/5JPL/wBhGX/0FK9eryH9mb/kk8v/AGEZf/QUr16qQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAU"
        @"UUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf/7B1x/6Lavgm1/4+4f99f5197eMv+RE1/"
        @"8A7B1x/wCi2r4Jtv8Aj7h/3x/OkwPrzWf+SjXv/XpD/wChNWtbdBWTrP8AyUe9/wCvOH/0Jq1rboKQGhH0qeoIqmoA61qhkqZqhk6UAcf47/5B"
        @"lh/2Ebf+Zr5i+Pn/ACWbV/8Acg/9EpX0747/AOQbYf8AYRt//QjXzD8fP+Szav8A7kH/AKJSgD3D9mb/AJJPL/2EZf8A0FK9eryH9mb/AJJPL/"
        @"2EZf8A0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQA"
        @"UUUUAFFFFAGN4y/5ETX/APsHXH/otq+Cbb/j7h/3x/Ovvbxl/wAiJr//AGDrj/0W1fBNt/x9w/74/nSYH15rP/JR73/r0i/9Cata26CsnWf+Sj"
        @"3v/XpD/wChNWrbdBSA0IulT1BF0qfNAHXNVeSp2qGSgDj/AB3/AMg2w/7CNv8A+hGvmH4+f8lm1f8A3IP/AESlfT3jv/kG2H/YRt//AEI18xfH"
        @"z/ks2r/7kH/olKAPb/2Zv+STy/8AYRl/9BSvXq8h/Zm/5JPL/wBhGX/0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAGN4y/5ETX/+wdcf+i2r4Jtf+PuH/fH86+9vGX/Iia//ANg64/8A"
        @"RbV8E23/AB9w/wC+P50mB9d6z/yUe9/684f/AEJq1rboKytZ/wCSjXv/AF6Rf+hNWrbdBSA0IulTVDFU9AHWtUElTtUElAHIeO/+QbYf9hG3/w"
        @"DQjXzF8fP+Szav/uQf+iUr6c8d/wDINsP+wjb/APoRr5i+Pf8AyWbV/wDcg/8ARKUAe4fszf8AJJ5f+wjL/wCgpXr1eQ/szf8AJJ5f+wjL/wCg"
        @"pXr1UgCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAoo"
        @"ooAxvGX/Iia/8A9g64/wDRbV8E23/H3D/vj+dfe3jL/kRNf/7B1x/6Lavgm2/4+4f98fzpMD681r/ko97/ANekP/oTVq23QVlaz/yUe9/69If/"
        @"AEJq1bboKQGhF2qaoYulT0Ada1QSVO1QSdKAOQ8d/wDINsP+wjb/APoRr5h+Pn/JZtX/ANyD/wBEpX0747/5Bth/2Ebf/wBCNfMXx7/5LNq/+5"
        @"B/6JSgD3D9mb/kk8v/AGEZf/QUr16vIf2Zv+STy/8AYRl/9BSvXqpAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRR"
        @"RQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQBjeMv+RE1//sHXH/otq+Cbb/j7h/3x/Ovvbxl/yImv/wDYOuP/AEW1fBNt/w"
        @"AfcP8Avj+dJgfXms/8lHvf+vSL/wBCatW36CsrWf8Ako97/wBecP8A6E1a1t0FIDQi6VNUMXapqAOtaoJOlTtUElAHH+Ov+QbYf9hG3/8AQjXz"
        @"H8fP+Szav/uQf+iUr6c8df8AINsP+wjb/wAzXzF8fP8Aks2r/wC5B/6JSgD3D9mb/kk8v/YRl/8AQUr16vIf2Zv+STy/9hGX/wBBSvXqpAFFFF"
        @"ABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQBjeMv+RE"
        @"1/8A7B1x/wCi2r4Jtv8Aj7h/3x/Ovvbxl/yImv8A/YOuP/RbV8E23/H3D/vj+dJgfXms/wDJR77/AK9If/QmrXtugrJ1j/ko99/16Q/+hNWtbd"
        @"BSA0IqmqKKpsUAdW1QSVO1QSUAcf47/wCQbYf9hG3/APQjXzF8e/8Aks2r/wC5B/6JSvp3x3/yDrD/ALCNv/M18x/Hz/ks2r/7kH/olKAPb/2Z"
        @"v+STy/8AYRl/9BSvXq8h/Zm/5JPL/wBhGX/0FK9eqkAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUU"
        @"UAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFAGN4y/5ETX/+wdcf+i2r4Jtv+PuH/fH86+9vGX/Iia//ANg64/8ARbV8E23/AB9w/wC+P50m"
        @"B9e6x/yUe+/684f/AEJq17boKyNX/wCSj33/AF5w/wDoTVsWw4FIDQiFTYqKKp6AOoaoJKnaoJKAOO8df8g6w/7CNv8A+hGvmP4+f8lm1f8A3I"
        @"P/AESlfTvjr/kHWH/YRt/5mvmP4+f8lm1f/cg/9EpQB7f+zN/ySeX/ALCMv/oKV69XkP7M3/JJ5f8AsIy/+gpXr1UgCiiigAooooAKKKKACiii"
        @"gAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAxvGX/ACImv/8AYOuP/RbV8E"
        @"23/H3D/vj+dfe3jL/kRNf/AOwdcf8Aotq+Cbb/AI+4f98fzpMD6+1b/ko99/15w/8AoTVs23QVjat/yUe+/wCvSH/0Jq27YcCkBfiHFT4qGIVP"
        @"igDpWqCTpU7VXk6UAcf46/5B1h/2Ebf/ANCNfMfx8/5LNq/+5B/6JSvpzx1/yD9P/wCwjb/+hGvmT4+f8lm1f/cg/wDRKUAe3/szf8knl/7CMv"
        @"8A6ClevV5D+zN/ySeX/sIy/wDoKV69VIAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACii"
        @"igAooooAKKKKACiiigAooooAKKKKAMbxl/yImv8A/YOuP/RbV8E23/H3D/vj+dfe3jL/AJETX/8AsHXH/otq+Cbb/j7h/wB8fzpMD6/1Xn4j33"
        @"/XpD/6E1bdsOBWLqn/ACUe+/684f8A0Jq3LUcCkBfiHFT4qOIcVPigDoGqvJVhqryUAcr4vhjntLFZGKqL6Fsg45BNfLfx2O74vaoxbcSkOT/2"
        @"yUV9O+OwDp1gD/0Ebf8A9CNfMnx7AHxl1fAx8kH/AKJSgD3D9mb/AJJPL/2EZf8A0FK9eryD9mY5+FEw9NRl/wDQEr1+qQBRRRQAUUUUAFFFFA"
        @"BRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAY3jL/kRNf8A+wdcf+i2"
        @"r4KswGvoAehkUfrX3p4zOPAevk/9A64/9FtXwVbf8fcP++v86TA+yNSt4h4skuQ5aWW2QPyOgY44/Gta1HArC1BQPiRf4AH+hw/+hNXQWo4FIC"
        @"/EOKnxUcQ4FWNvtQBtNUElWGqCTpQBxvjvjTbA+mo2/wD6Ea+Zfj6pX4y6qT0aOAj/AL8pX054+Ujwy03/ADwuYJfwEq5/Q183/tFW5i+Knn44"
        @"ubCCUH14K/8AstAHrX7MEu/4ZX6Z+5qT/rHHXs1eC/sq3ofw54gsc/NFdRTY9mQj/wBkr3qqQBRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQ"
        @"AUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAc98QJPJ+GviSTONum3H/AKLNfCVopa9gUdTIoH51"
        @"9s/GO9Ww+DviSUnG+18kfV2C/wBa+M/DVqb3xXpNqoyZ7yGMD6uBSYH1rfjPxJ1D2tIQf++nrorVflFc85+0fELXZR0QQxfkGP8AUV01qvyikB"
        @"diWp8UyJan2igDVaoJBU5FROKAOd8V2Lah4Y1K1QZeW3cJ/vAZX9QK+df2gIPt+meEfEUYylzaNbu3upDAf+Pn8q+oZ1rw/wCIfhw6n8M/EWhI"
        @"m658P3P9oWq45MJyTj/gDN/3zQBxX7MeuLp/xEu9KkYKup2hCZ7uh3D/AMd319W1+f3hzXLnw14l0/WbQ/v7GdZlH97B5H0IyPxr700XV7PX9D"
        @"s9WsJBJa3kSzRn2PY+4PB9xTQF2iiimAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRR"
        @"QAUUUUAFFFFABRRRQAUUUo5NAHi37TmuLY/Dyz0hWHm6ldglf9iMZP8A48Vrw34L6WdU+LmhqV3R20pu39hGpb+YFaHx28aJ4v8AiPOlrL5mn6"
        @"Wv2SAg8MQfnYfVs/gBW78D9PbSfD3iLxa6Zk8sadZ+rSMQWx/44PxpMD13w2TeXGpah1F3eyMp9VXCD/0E12NsnArC8Pab/Z+l2tp1MMYUn1Pc"
        @"/icmumgTgUgJ4lqxtpsa8VLtoAummMKlNMYUAVJVyDXF+Kov7J1S18QiMPAi/ZL9CMhoGPDH2Uk59mPpXcuvFUry1juIJIZo1kjkUo6MMhgeCD"
        @"QB8S/E3wY/gnxpcWUYLadcf6RZS9niY8DPqv3T9Peu/wDgF8WIvDV3/wAIvrtwI9KupN1tO54tpT1B9Eb9Dz3Nd54y8EW+s6V/wiOqy+UVZpND"
        @"1KTnY2OYXP04PqAD1Br5l1zQtR8N6zcaVqts9td27YdG7+hB7g9QR1oA/QT6c5or5P8Ahd8fb/wlDDo/iFJdT0hMLHIpzPbj0GfvKPQ9Ox7V9L"
        @"+G/F2g+LrIXWhapb3yYyyo2JE9mQ8j8RVAbNFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQAUUUUAFFFFABRRRQA"
        @"UUUUAFFFFABRRRQAUUVX1DUbLSbJ7zUbuCztoxlpZ5Aij8TQBYrx346/FiLwpo83hzR7gNrl4m2V0P8Ax6Rkck+jkdB2HPpWD8R/2kLaCGbTPB"
        @"OZ5yCralIuET/rmp6n3PHsa+cZ57nUb5555Jbm6uH3M7Es8jE9SepJNK4Emmabd6xqttp1jC091dSCKJF6sxOBX1NomgW+njSvDFmRJZeH0Elz"
        @"KOk123P6Elvb5a474deB5vA9tHfXUCyeLdSjK2ts3IsIj96R/RsHn0HHU169oGix6ZYpboWkbJeSRvvSOeWY+5NIDVs4doFakSYqKCLAHFXEWg"
        @"B6LTsUqrTsUAWjSEU6kIoAiYVC6VZIpjLmgDD1nR7XWNPks7yLzIpPfBUjowPYjsa8k8Y+HtP1KBdG8aRvJHDlbLXIVAlhHZZPb68H2Ne4ulYP"
        @"iHR1vrMsFBdR6daAPkLxb8JfEXhdGvIYhq+k/eW+shvXb/tr1T8ePeuMtL260+5W5s7mW2nTlZInKMPoRzX1VHp13o1y0mjXkmnPn5ogN0LfVO"
        @"34YrI1jRtC1xi3iTwZBNMet7pTeVIfcqMEn6g0AeW6N8e/iDoyLH/bIv414C3sSy/+PcN+tdbaftT+Io1Au9A0u4PcxtJHn9TVW9+E3gW7Y/YP"
        @"Fd9pLnpFqNsGx7Z+Ws6T4DzS86f4x0K6Hbe7xn+RoA6xP2rbn/lp4SgP+7esP/ZKlH7Vx7+EB/4Hf/YVwx+AXiPPy6zoDD1+1t/8RTov2fvFE0"
        @"hSPU9EcgZ+S6Zv/ZadwO3/AOGrv+pQH/gd/wDa6P8Ahq7/AKlAf+B3/wBrrh3+AHiaORkfVNCRl6hrpgfy20n/AAoLxL/0F9A/8DD/APE0XA7n"
        @"/hq7/qUB/wCB3/2uj/hq7/qUB/4Hf/a64b/hQXiT/oL6B/4GH/4mj/hQXiT/AKC+gf8AgYf/AImi4Hc/8NXf9SgP/A7/AO10f8NXf9SgP/A7/w"
        @"C11w3/AAoLxJ/0F9A/8DD/APE0f8KC8Sf9BfQP/Aw//E0XA7n/AIau/wCpQH/gd/8Aa6P+Grv+pQH/AIHf/a64b/hQXiT/AKC+gf8AgYf/AImj"
        @"/hQXiT/oL6B/4GH/AOJouB3P/DV3/UoD/wADv/tdH/DV3/UoD/wO/wDtdcN/woLxJ/0F9A/8DD/8TR/woLxJ/wBBfQP/AAMP/wATRcDuf+Grv+"
        @"pQH/gd/wDa6P8Ahq7/AKlAf+B3/wBrrhv+FBeJf+gvoH/gYf8A4mj/AIUF4k/6C+gf+Bh/+JouB3P/AA1d/wBSgP8AwO/+10f8NXf9SgP/AAO/"
        @"+11w3/CgvEn/AEF9A/8AAw//ABNH/CgvEn/QX0D/AMDD/wDE0XA7n/hq7/qUB/4Hf/a6P+Grv+pQH/gd/wDa64b/AIUF4k/6C+gf+Bh/+Jo/4U"
        @"F4k/6C+gf+Bh/+JouB3P8Aw1d/1KA/8Dv/ALXR/wANXf8AUoD/AMDv/tdcN/woLxJ/0F9A/wDAw/8AxNH/AAoLxJ/0F9A/8DD/APE0XA7n/hq7"
        @"/qUB/wCB3/2uj/hq7/qUB/4Hf/a64X/hQfiT/oL6B/4GH/4ml/4UF4k/6C+gf+Bh/wDiaLgdz/w1d/1KA/8AA7/7XR/w1d/1KA/8Dv8A7XXDf8"
        @"KC8S/9BfQP/Aw//E0f8KC8Sf8AQX0D/wADD/8AE0XA7n/hq7/qUB/4Hf8A2uj/AIau/wCpQH/gd/8Aa64b/hQXiT/oL6B/4GH/AOJpP+FB+JP+"
        @"gvoH/gYf/iaLgd1/w1d/1KA/8Dv/ALXR/wANXf8AUoD/AMDv/tdcL/woPxJ/0F9A/wDAw/8AxNL/AMKC8Sf9BfQP/Aw//E0XA7n/AIau/wCpQH"
        @"/gd/8Aa6P+Grv+pQH/AIHf/a64b/hQfiT/AKC+gf8AgYf/AImj/hQXiX/oL6B/4GH/AOJouB2z/tWzfweEY/8AgV6f/iKpXH7VWsupFt4a0+I9"
        @"jJM7/wAsVy3/AAoLxJ31fQB/2+H/AOJqWP4C6ihzeeKvD9uvcid2P/oIouAmq/tG+PtRRkt7my01T3trcbh+L7q881nxFrPiK5+0axql3qEvYz"
        @"yl8fQHgfhXqVr8G/Ctu4Go+OPtTf8APLT7Xcx+hJP8q6/Rfh94V01lbSfBt3qkw6XOsybY/rs4z/3yaQHhvhfwL4h8Y3Hl6Pp0ksQOHuH+SGP/"
        @"AHnPH4da9p8FeAtM8I3QOmiLxB4lThrxl/0SxP8As+re/X0A613yaBqGpxpFqt6FtEGFsbFfJhUehI5I+mK6PT9Jgs7dILeFIYkGFRFwB+FAGb"
        @"oegLYmSeWRrq9uDunuZPvSH09lHYV0sEG0DinQwBR0q2kdABGlTqtCrUoWgAApcU4ClxQBNSUtFADSKaRT6QigCIrUbxgggjOanIpCKAOH8QaT"
        @"5UxlReD1rn2gB7V6ZfWq3EBBGTXEX1kbeYjHFAGK9sGGGAI9CM1Sl0PT5SS9jbMT3MS/4VuGOmmOgDnz4b0r/oHWv/fpakg0SxtXLQWcMLEYJR"
        @"ApI/CtvyqPK9qAMOXQNOnlMk1jbyO3VmjBJ/Gmf8I3pX/QOtf+/S1v+VS+VQBgf8I1pX/QNtf+/S0Dw1pX/QNtf+/S10HlUoi9qAOf/wCEa0r/"
        @"AKBtr/36Wl/4RrSv+gba/wDfpa6ARUoi9qAOfHhnSv8AoG2v/fpaX/hGdK/6Btr/AN+lroPK9qURe1AHP/8ACMaT/wBA21/79LS/8IxpP/QMtP"
        @"8Av0v+FdCIval8r2oA57/hGNJ/6Blp/wB+lpf+EY0n/oGWn/fpf8K6HyfalEPtQBzw8L6T/wBAy0/79LS/8ItpP/QMtP8Avyv+FdEIfalEPtQB"
        @"zv8Awi+k/wDQMtP+/K/4Uo8LaR/0C7T/AL8r/hXRiH2pRD7UAc4PC2kf9Au0/wC/K/4Uv/CK6R/0C7T/AL8r/hXSCH2pwh9qAOaHhXSP+gXaf9"
        @"+V/wAKUeFNI/6Bdp/35X/CulEPtThCPSgDmh4U0j/oF2n/AH5X/Cl/4RTSP+gXaf8Aflf8K6YQe1OEHtQBzI8J6P8A9Aqz/wC/K/4Uo8JaP/0C"
        @"rP8A78r/AIV04g9qcIPagDl/+ER0f/oFWf8A35X/AApw8I6N/wBAmz/78r/hXUiD2pwg9qAOWHhDRv8AoE2f/flf8KcPB+jf9Amz/wC/K/4V1Q"
        @"t/anCD2oA5YeD9F/6BNl/34X/Cp4vCmkRnKaXZr9IF/wAK6YW/tUi2/tQBkQaZHCoEUaxj0VQP5VbjsgMcVorB7VMsNAFOO1A7Vajhx2qdY8VI"
        @"qe1AEax47VKqU8JTwtACBacBTgKcBQAgFLilxS0AOpKKKACkoooASkoooAaRWHrNkjAtRRQByzx7XI9KZtoooANoo2iiigA20oUUUUALtFLtFF"
        @"FADglLtFFFAC7BS7RRRQA4IKUJRRQAuwU4IKKKAHBRS7BRRQA4IKdsFFFAChBTggoooAeEFKEFFFADwgpwQUUUAOCCnBBRRQA8IKeIxRRQA8Ri"
        @"niMUUUAPEYqRUFFFAEioKkCCiigBwWngUUUAOApwFFFAC4paKKAFpaKKAP/Z"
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
    (void)link;
    _flowPhase += 1.0 / 75.0; // 约 2.5 秒一循环
    if (_flowPhase > 1.0) _flowPhase -= 1.0;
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
    CGContextSetShadowWithColor(ctx, CGSizeZero, 14.0, [color colorWithAlphaComponent:1.0].CGColor);
    CGContextAddPath(ctx, path.CGPath);
    CGContextSetLineWidth(ctx, 3.0);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    CGFloat r, g, bl, a;
    [color getRed:&r green:&g blue:&bl alpha:&a];
    (void)a;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat wr = MIN(1.0, r + 0.55), wg = MIN(1.0, g + 0.55), wb = MIN(1.0, bl + 0.55);
    CGFloat comps[20] = {r, g, bl, 1.0,  wr, wg, wb, 1.0,  r, g, bl, 1.0,  wr, wg, wb, 1.0,  r, g, bl, 1.0};
    CGFloat locs[5] = {0.0, 0.25, 0.5, 0.75, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, locs, 5);
    CGRect bb = CGPathGetBoundingBox(path.CGPath);
    CGFloat shift = _flowPhase * (CGRectGetWidth(bb) + CGRectGetHeight(bb));
    CGContextDrawLinearGradient(ctx, grad,
        CGPointMake(CGRectGetMinX(bb) - shift, CGRectGetMinY(bb) - shift),
        CGPointMake(CGRectGetMaxX(bb) + (CGRectGetWidth(bb) - shift), CGRectGetMaxY(bb) + (CGRectGetHeight(bb) - shift)),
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
    if (self.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) {
        // 浅色下加深描边/填充色，炫光才看得见（银白->深银灰、冰蓝/玉髓加深）
        NSMutableArray<UIColor *> *deep = [NSMutableArray array];
        for (UIColor *c in colors) {
            CGFloat r, g, b, a;
            [c getRed:&r green:&g blue:&b alpha:&a];
            (void)a;
            [deep addObject:[UIColor colorWithRed:r * 0.55 green:g * 0.62 blue:b * 0.70 alpha:1.0]];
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
        [[colors[i] colorWithAlphaComponent:0.48] setFill];
        [path fill];
        [self strokeFluid:path color:colors[i] ctx:ctx];
    }
    // 左右安全区红色：0% 只是一条线
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 1.0, CGRectGetMinY(screen) + 1.0,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 2.0);
        [[WCDevRed() colorWithAlphaComponent:0.50] setFill];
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
        [[WCDevRed() colorWithAlphaComponent:0.50] setFill];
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
        @{@"title": @"右安全区", @"key": @"safeRight", @"def": @(3), @"min": @(0), @"max": @(15), @"invert": @NO},
        @{@"title": @"左安全区", @"key": @"safeLeft", @"def": @(0), @"min": @(0), @"max": @(15), @"invert": @NO},
        @{@"title": @"写入区上", @"key": @"safeTopWrite", @"def": @(25), @"min": @(0), @"max": @(45), @"invert": @NO},
        @{@"title": @"写入区下", @"key": @"safeBottomWrite", @"def": @(25), @"min": @(0), @"max": @(45), @"invert": @NO}
    ];
}
- (NSArray<UIColor *> *)specColors {
    return @[WCDevSilver(), WCDevSilver(), WCDevRed(), WCDevRed(), WCDevJade(), WCDevJade()];
}
- (NSArray<NSString *> *)specIcons {
    return @[
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAADGUlEQVR4nO3avWpUURSG4W95AwasFW9BgmBAO8ld6KWJjZZqo0Wwi6iI0VSxjaYWtNNqWeRsMWTM35rM2muf94EpBg7sj+HlzBkYCQAAAAAAAAAAAAAAAAAAAEhl2QN65e4bkjamt2/N7H3mHhTh7mvu/sqPe+nua9n70LEpng8L4mk+u/u17J3o0BniISIsdo54iAhHXSAeIsKhQDxENHdLiIeI5mqJ8RDR3FxCPEQ0F5cYDxGNbgXxENGoVhgPEY0mIR4iGkViPERUXQfxNENHNOT/gfzwbxdbkm5nb5nsSrpvZt+zhyzbcAF1GE8zZERDBdRxPM1wEQ0TUIF4mqEiGiKgQvE0w0RUPqCC8TRDRFQ6oMLxNOUjKhvQAPE0pSMqGdBA8TRlIyoX0IDxNCUjKhXQwPE05SIqE9AM4mlKRVQioBnF05SJqPuAZhhPUyKirgOacTxN9xF1GxDx/NV1RF0GRDzHdBtRdwERz391GVFXARHPqbqLqJuAiOfMuoqoi4CI59y6iSg9oCme15LWs7cUs6PDiH5kjriSefjksYjnItYlPcoekXoHcvd1SR8zNwzglpntZh2efQe6m3z+CO5lHp4dUPoz2ABSP8PsgLaTzx/Bm8zDUwMysx1JLzI3FPfMzD5lDsi+A0nSAxHRRTyX9DB7RDfPINMvsjuSrifOuDq9TvJzemU5kPQu+87TdBNQD9x9U9LmKZdtmdnWKvZU0MNXGAojIIQQEEIICCEEhBACQggBIYSAEEJACCEghBAQQggIIQSEEAJCCAEhhIAQQkAIISCEEBBCCAghBIQQAkIIASGEgBBCQAghIIQQEEIICCEEhBACQggBIYSAEEJACCEghBAQQggIIQSEEAJCCAEhhIAQQkAIISCEEBBCCAghBIQQAkIIASGEgBBCQAghIIQQEEIICCEEhBACQggBHfX7DNf8uvQVhRDQUftLumY2COgfZvZV0pcTLtkzs2+r2lMBAR33RIsj2pP0dMVbumfZA3rl7jck3ZTkkvbN7CB3EQAAAAAAAAAAAAAAAAAAAIAF/gCVkbWs/hejUQAAAABJRU5ErkJggg==",
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAADP0lEQVR4nO3csYtUVxiG8efYSNBCMHXUTusVDSHpFDsFW/HP21YXJEXAyhBCQlZJZW2vYKFg91l4V3aXYVn9dvc759znB1MMM3BeLg9zZ2FYkCRJkiRJkiRJkiRJkiRJkkq16gG9iogrwJXl6ZvW2pvKPb0yoEMi4gfgEXD90Euvge3W2qezX9Wvc9UDOrQpHoAby2vax4D2WW5bm+LZcyMifjqrPSMwoIOuHuM91057xEgM6KDzJ/Se1TAgpRiQUgxIKQakFANSigEpxYCUYkBKMSClGJBSDEgpBqQUA1KKASnFgJRiQEoxIKUYkFIMSCkGpBQDUooBKcWAlGJASjEgpRiQUgxIKQakFANSigEpxYCUYkBKMSClGJBSDEgpBqQUA1KKASnFgJRiQEoxIKUYkFIMSCkGpBQDUooBKcWAlGJASjEgpRiQUgxIKQakFANSigEppVUP2BMRN4GfgQuFM35cHkd5uzyqfAT+bq3tFm74qjygiLgIbAP3q7cMZgd43Fr7UDmih4B2gAfVOwb1tLX2sHJAaUARsQX8V7lhAluttZdVh1d/if6t+PwZ/Fp5eHVAUXz+DEqvYXVAfxafP4MXlYeXBrTcu3cqNwzuSWvt/8oBPfwVdgl4DmxVbxnMLnCntfa+ckT1LYzlAtwB/q3eMpBXwL3qeKCDT6A9yyfRH8Ct6i2dewXcba29qx4CHQUERnQMXcUDnQUERnSE7uKBDgMCI9qgy3ig04DAiPbpNh7oOCAwIjqPBzoPCFYdUffxwAABwSojGiIeGCQgWFVEw8QDAwUEq4hoqHhgsIBg6oiGiwcGDAimjGjIeGDQgGCqiIaNBwYOCKaIaOh4YPCAYOiIho8HJggIhoxoinhgkoBgqIimiQcmCgiGiGiqeGCygKDriKaLByYMCLqMaMp4phYRlyLin6j3MiIuV18PfYeoj8h4RlcYkfHMoiAi45nNGUZkPLM6g4iMZ3anGJHxrMUpRGQ8a3OCERnPWp1ARMazdomIjEdffEdExqODviEi49Fmx4jIeHS0JaLfN8TzLL78TET7TPl7oJMQEbeBX5anf7XW/B+OkiRJkiRJkiRJkiRJkiRJUn8+A6oiupU9zRjWAAAAAElFTkSuQmCC",
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAADHUlEQVR4nO3dvWpUURSG4W+rjRDBYG8sLQOjiGipBLwFvQUvK6XGxkIQi2AlicHKVtOL3sFnMZnKv8HZP2vteZ96WLMYXs6ZmQPnSAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACABsroBWZheyHpoZaf6XEp5ePglZCB7R3br/yrI9vXR++H4P4Qz8qJ7d3ROyIo23f+Es9WRHRp9ALJ3V/jNQtJ72zfaL3MCAS0mXWj2Jf0dsaICKifKSMioL6mi4iA+psqIgIaY5qICGicKSIioLHSR0RA46WOiIBiSBsRAcWRMiICiiVdRAQUT6qICCimNBERUFwpIiKg2MJHREDxhY6IgHIIGxEB5REyIgLKJVxEBJRPqIgIKKcwERFQXiEiIqDchkdEQPkNjYiA5jAsIgKax5CICGgu3SMioPl0jYiA5tQtIgKaV5eICGhuzSO60mqw7T1Je5Iut3qPADLcwm4V0aNSyrfaw6sHZPuqpKeSbteeHdDwa1Fr2pf05iKiHzUHtziFbUs82SwkHdYeWjWgi9MW8cT1xPa9mgNrH4FuVZ6H+h7UHMavMGykdkBfKs9Dfe9rDqsaUCnlq6TPNWeiqtellA81B7Y4hR2KiCI6lfSs9tBmD1uxfVPLL9XXWr1HAAeSno9eYg2nkh6XUr7XHtzsn+hSyrmk81bzI7B9d/QOaziTdNAiHolfYbM70/LIU/0SxgoBzat5PBIBzapLPBIBzahbPBIBzaZrPBIBzaR7PBIBzWJIPBIBzWBYPBIBZTc0HomAMhsej0RAWYWIRyKgjMLEIxFQNqHikQgok3DxSASURch4JALKIGw8EgFFFzoeiYAiCx+PREBRpYhHIqCI0sQjEVA0qeKRCCiSdPFIBBRFyngkAoogbTwSAY2WOh6JgEZKH49EQKNMEY9EQCNME49EQL1NFY9EQD1NF49EQJtaN4Yp48GGbC/8bye2d0fviqBsHxEP/pvtHdsvfxPPC9sZnqWxkWb3SNw2thda3sTbko5LKZ8GrwQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAyOsnR0XMaOqKHlwAAAAASUVORK5CYII=",
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAADLUlEQVR4nO3dPWtWQRCG4WfFTosErQXLdGpQULAQhCD+hPw+7fxoFBTBxoBIbGObaCsarGzksUi0MeBL3D0zs95XnUwmcJOXs+dwIgEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABmjRCyzF9qak25Is6U1r7X3wSqjA9prtp/7TE9vno/dDYrbXbe+eEM/viKJ3RFIrxPPLtehdKzsTvcAIttckvZC0ucKX3xq8ztSmC+g4npeSrq/4LRcHrjO9qQI6RTz4R9MERDwxpgiIeOKUD4h4YpUOiHjilQ2IeHIoGRDx5FEuIOLJpVRAxJNPmYCIJ6cSARFPXukDIp7cUgdEPPmlDYh4akgZEPHUkS4g4qklVUDEU0+agIinphQBEU9d4QERT22hARFPfWEBEc8cQgIinnksHhDxzGXRgIhnPosFRDxzWiQg4pnX8ICIZ25DAyKe+Q0LiHj+D2dHDC0Wz5rtO9FLDPRD0kFr7WDE8O4BHcfzSqu93CmDC5LuRy8xmu0Pkh601r73nDviI+yh6sTzP9mQtN17aNeAbN+UdK/nTHS1YftSz4G9/wLxvsH8LvccFv48EBbnnsN6B7TTeR762+85rGtArbW3kp73nImu9lprH3sOHPERti2J/0ORz56OrpC76n4O1Fo7tH1XRy/6vtF7/gBfJb2OXmKgb5L2W2ufRgwfchJ9HNGWakT0pbX2LHqJqoZdhbXWDiVtSXo36mcg3tDLeCKa3/BzICKa2yIHiUQ0r8VOooloToveyiCi+Sx+L4yI5hJyM5WI5hF2N56I5hD6OAcR1Rf+PBAR1RYekERElaUISCKiqtIEJBFRRakCkoiomnQBSURUScqAJCKqIm1AEhFVkDogiYiySx+QRESZlQhIIqKsygQkEVFGpQKSiCibcgFJRJRJyYAkIsqibEASEWVQOiCJiKKVD0giokhTBCQRUZRpApKIKMJUAUmniujzwHVQle1127v+u6vRuyKpFSJ6HL0jkrO9ZvvxCfE8sn0uer/qWvQCS7F9RdJtHf3OO601XgQKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMjqJ3BY02hNCnDeAAAAAElFTkSuQmCC",
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAAGOElEQVR4nO3d3atUVRzG8e8vy14ICg91k9UpiYKCoKI6RmREBCn0AlqKaVBEF3nby11d9fI3FGFF9EJFlFYXkWEZvV0EQoZFBnVjnIgIOxr5dLHnYOlRZ62ZWXvtmedzp5y1fmv2/Gb2embPPgfMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzDou2l5ArSRdDVzR++fXEfFlm+uxjpA0Jek9Hek9SVNtr88qJmmZpF0LNM+87yVd0vY6rUKSlkvae4zmmTcraUXb67WKSFoj6a8+mmfefkkb2l63tUxSSHpE0sGE5pl3UNJTkhxEJpGkxZJeyGicw70m6dS2H48VJGmJpG1DaJ55OySd1fbjsgJ0/KSVywlt3Kn/pJXLCW1cSVovaS6xIQ4qfYM9J2l924/XhkT5SWtO0j2SVkvalzjWCW0cKD9pzUq64T/zzCjv1OeE1lXKT1rfS7p4gfmWSfo2Yz4ntK5RftL69FhPtpqm/ChjXie0rlB+0npV0il9zL9Y0uaM+Z3Qaqf0a1pSxoZX+RtzX0Or0QBP6Jykewao64TWdRpS0hqgvhNaV2nISWuAdTihdY1GlLQGWI8TWldoxElrgHU5odVOhZLWAOtzQqvRgE9MdtIaYL2rVXGjTxS1kLQknacmYc1IOjdzjrFPaNV3uqQlwJtAaiP8AKyMiO8S650GrAMO39juAl6OiH2J8y0D3l1gvuP5DLgtIn5NHFdU1Q3UO/hbgNTIvQO4PfXgq7lx8H7gaCltFnguIvYmzrsEeANYkTKO5kWwKiJ2JY4r5oS2F3A0kpbTvApTm+c14KaM5pkGNnH05gGYAh7qNXbfIuI34BbghZRxwDLgU1Wc0KpsIElrgA859pN5xDDgaeDuiJhLrHc58CBweh8/fhrwgKSrUmpExAHgXuDR3lr7tQT4QJUmtKpOYb308TDwJGlrOwDcHxEvZtRbAdyaWA+aJtgGbI2IlIZA0mqad6OUz6QEPAM8llpvlKppIEmLgWeB1Mj9G3BnRHycWG8RsAa4MrHe4b4BXomIvxPrzwBvk/YuC/A6sDEi/kocNxJVNFBLSWsjzR5jGH4Cno+IPxPX0fmE1noDVZi0ck1kQmt1E11p0so1kQmttQaqPGnlmriEVvwU1rGklWuQhLYG2ExHElrRBupw0so19gmtWANJOgN4B7g+cehumqS1O7HesJNWrtyEdhFNuLgosd52ms31H4njspRsoPdpNosptgN3RMRsYq1RJa1cuQltCniL9Bfd1ohYmTgmS5EGknQd8EnisJdo9jz7E2tN02xIR7lZzrEP2BwRP6QMknQyzWk/9Rc2XBsRnyeOSVYqhc0k/KyAJ4ANGc1TImnlyk1o+4ENNMckZYO8PKVOrtoupu6naZzHU9KEmm8r3kjzKj1xZKsb3CLgLkkrlfCtw4hQRDxO00j9vqiKpLFSDdTP6WsWuDkiXkqZuJe07gZWUsEn630I4EZgvaSTkgY2x+ZmmmN1PDsy1pas5CZ6C81nMQvpetLKNaqEtiUiVg26uH6UPIWtBbYu8P9bgJmM5pmiuSzR1eYBOB/YJOnslEG9YzXD0Y/nuiGsrb+1lCo0T80fMbmO5hy9IyK+yJhjmjqTVq6shAYg6RoObZg/Kf1HYbqwZ/ifXtJaS92b5Rz/AK9HxFdtLyRFZxqopWtapWVfQ2tLJ56ICq5plZZ1Da0N1TfQGCStXFkJrbSqG6jCa1qlZV1DK6naBhrDpJUrO6GVUGUDjXHSylVtQquqgSYkaeWqMqFV8yRNYNLKVVVCq6KBJjhp5aomobXeQE5a2apIaK02kJPWwFpPaK01kJPW0LSa0Nq6L2wFTlrD1FpCK31fmJPWaBVPaCW/kXgycB9wYamaE+pH4NnUGxJylfxG4jrcPCVcQLO3LKJIA0laClxaopYBcJmkc0oUKvUONF2ojh0yXaJIbfeF2fAU2d+WaqA9herYIXtKFCnSQBHxM7CzRC0DYGfvmI9cyVPYy7iJSthJc6yLaOOT6KU0N9SdWbr2mPsd2BMRv7S9EDMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzOzTvkXmqV+kIem74oAAAAASUVORK5CYII=",
        @"iVBORw0KGgoAAAANSUhEUgAAAJAAAACQCAYAAADnRuK4AAAABmJLR0QA/wD/AP+gvaeTAAAGF0lEQVR4nO3d3YtUdRzH8fe3wiKiwKVu7BERAgMJgnJL8iKKUuhBkixTo/6GHq7yrod/oLCCXC1zwSxoN0JCQzSFIhaKArO2pxtjgyLUJP10cUZ3W92z+zs78ztnZj4v2AuZOef7m3O+c87vM2fOCGZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmXS5yF5R0HXA9sCB37R53Cvg5In7JWTRbA0laADwBLM1Vs099A7wTEadyFLsoR5EWN08eS4HHcxXL0kCSrsXNk9MtrW3ecbmOQDdlqmOTbsxRJFcDnclUxyZl2ea5GuinTHVsUpZtnqWBIuJXinRgeXwdEb/lKJQzhb0L/JCxXr/6EdiRq1jWDxIlXQw8CtyWs24fGQN2RMS/uQrW8Ul0ACuBB+qo36ME7ANGI0I5C9e2AyUtA9YBl9Q1hh5xGhiOiC/rKF7rEUDSDcBTwBV1jqOLHQe2RsTRugZQ+ylE0gDwNHBN3WPpMhPAWxFxrM5B1N5AAJIuBzYCi+seS5cYB96OiL/rHkgjGgic0BJkT1plGtNA4IQ2i9qSVplG7iQntPPUmrTKNLKBwAltitqTVpnGNhA4odGQpFWm0Q0EfZ3QxmlI0irT+AaCvkxojUpaZbqigaBvElojk1aZrtsRPZzQGpu0ytRxNf5O4PbWPw9GxKEK6+i1hFY5aUlaDgxSHL0ORcTBdg+uTM77wq4CdgL3TXtoFNgQEROJ6+uVhFYpabVe/zbg/mkPfQysi4g/2zS+UjkbaJTzX+xZR4BVEXEkcZ3dntDGqZC0JC0BRoAlMzxlNCJWzXNsc5KlgVqH2dkOrRPAwxGxP3Hd3ZrQKiUtSSuA3cDALE+9IyIOVx3cXOX6TvRdc3jOALBH0vqUFUfEaYpT4wjFPKDpBOwFtldonvXAHmZvHijmRR2Xq4HmumMvBYYkbW7F9jmJCEXEXmA70OTPTk4D70XESEpMlxSSNgNDFNuoMXI1UEoyCOBFikZK2lgRMQa8BjTx09vjwJbUmN7aBkMU2yRlynEgpU5VTZlEz2Q/xbyo2xPafJLWbmBFYr2RiFiduEwlORvoSuAj0jdGtye0cTqTtGayH1gdEX8lLldJthsLWy/oHorDcYolwCFJKxPrHQe2AF8k1munMeD1Cs0zSHEKSm2eYeDeXM0Dee9MpfWjR5uA50lLTAuBTyRtSKxXV0KbT9JaC3wKXJ1Y7xXgsYg4mVJvvuq8L2wtsBW4LGUx4FXghdSLjRmvoVW6ptVKnc8CL5G2X04Bz0TEtpR67VL3fWHLgQ9Je7dBcajeFBEnEut1+hpapWtarZ//exN4MrHeH8AjEfFZ4nJtU/vVeEmLKSbXNycu+jnwYET8nlivUwmtatJaCLwP3J1Y7yjFZPm7xOXaqvYGgnMbcRfF931SVNqIHUho41RLWlXfPAeBh1LfPJ3QiAaCc4fxN4CkiTLFYXxNROxLrNeua2hVr2kNAh9Q7fS9MfdkeSZZU1iZNiS0pPlDGxJa3yStMo05Ak3VBQmtr5JWmUY2EDQ6ofVd0irT2AaCRia0vkxaZRrdQFBbQlsDLJv20Biwq3WJJGV9XZ+0up6kBZK2Kt1E6jW0KTUXSVre+ltUcR2Dko5VGPdOSSnzP5uNii9VPSfpTOLO+EeJCa1N410r6UTiWM9IelkJX6azRE3fMeqyRu9LKk4rjTs1qDjVDlUY14Sk1Am2zYekxZK+rbCzDkhK/WhgLuNZKGlvhfF8Lyl1gm3t0JSdpoY1syXQ/BLavE8baujp1BKopomrGj6ht0S5dqictHqXOnxKkZNW71OHJrVqyKTdMmj3zpaTVv9RmxKanLT6l+Y54ZWTlkHx0yiSTlZohNTGO6nEn6ixLqHqp6K5ctLqdao+GZ6Nk1a/UPWENhMnrX6j6gltOietfqXqCU1y0rKzlB7VfU3L/k9zT2hOWnZhmj2hOWlZOUkDkoYv0DzDKm48tCk8AZyBpFuZ/E9hDkfEV3WOx8zMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMOuQ/jLeFIaVw/DUAAAAASUVORK5CYII="
    ];
}
- (void)styleDevCard:(UIStackView *)inner {
    UIView *card = inner.superview;
    // 浅色：浅色玻璃卡；深色：保持原高级深色
    card.backgroundColor = WCDynamicColor([UIColor colorWithWhite:1.0 alpha:0.97],
                                          [UIColor colorWithRed:0.086 green:0.102 blue:0.157 alpha:0.92]);
    // 深色不要边框，浅色保留 1pt 边框轮廓（updateDevAppearance 里随 trait 同步）
    card.layer.borderWidth = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) ? 0.0 : 1.0;
    if (!_devCards) _devCards = [NSMutableArray array];
    [_devCards addObject:card];
    [self updateDevAppearance];
}
// CGColor 是快照、不随动态色自动变：卡片边框与光晕在外观切换时按当前 trait 重设
- (void)updateDevAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *border = dark ? [UIColor colorWithRed:0.24 green:0.27 blue:0.39 alpha:1.0]
                           : [UIColor colorWithRed:0.62 green:0.72 blue:0.86 alpha:1.0];
    for (UIView *card in _devCards) {
        card.layer.borderWidth = dark ? 0.0 : 1.0;
        card.layer.borderColor = dark ? UIColor.clearColor.CGColor : border.CGColor;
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
    [self updateDevAppearance]; // 光晕 + 卡片边框
    [_diagram setNeedsDisplay]; // 示意图（机壳外文字色）
}
- (UIView *)devSliderRow:(NSInteger)index slider:(UISlider *)slider pill:(WCPillLabel *)pill {
    NSDictionary *s = [self specs][(NSUInteger)index];
    UIColor *color = [self specColors][(NSUInteger)index];
    UIView *tile = [UIView new];
    tile.translatesAutoresizingMaskIntoConstraints = NO;
    tile.backgroundColor = index < 2 ? [UIColor colorWithRed:0.36 green:0.42 blue:0.52 alpha:1.0]
                           : (index >= 4 ? [UIColor colorWithRed:0.04 green:0.70 blue:0.53 alpha:1.0] : WCDevAccentColor(color, 1.0));
    tile.layer.cornerRadius = 9.0;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    [tile.widthAnchor constraintEqualToConstant:34.0].active = YES;
    [tile.heightAnchor constraintEqualToConstant:34.0].active = YES;
    UIImageView *icon = [[UIImageView alloc] initWithImage:WCDevImageFromBase64([self specIcons][(NSUInteger)index])];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [tile addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:24.0],
        [icon.heightAnchor constraintEqualToConstant:24.0]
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
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[tile, label, slider, pill]];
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
