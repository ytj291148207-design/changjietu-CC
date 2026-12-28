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
            (id)[UIColor colorWithRed:0.972 green:0.975 blue:0.988 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.935 green:0.941 blue:0.958 alpha:1.0].CGColor
        ];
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

// 机壳素材（夕熙提供，440x704 JPEG base64 内嵌，屏幕内沿 x322-998 y322-1792 / 1320x2112，圆角88px）
static UIImage *WCDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = WCDevImageFromBase64(
        @"/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAkGBwgHBgkIBwgKCgkLDRYPDQwMDRsUFRAWIB0iIiAdHx8kKDQsJCYxJx8fLT0tMTU3"
        @"Ojo6Iys/RD84QzQ5Ojf/2wBDAQoKCg0MDRoPDxo3JR8lNzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3"
        @"Nzc3Nzc3Nzf/wAARCALAAbgDASIAAhEBAxEB/8QAHAABAAIDAQEBAAAAAAAAAAAAAAEHAgMEBgUI/8QAUhABAAECAgMMBgcECAMF"
        @"CQAAAAECAwQHBRExBhITFyE2N1F0dbGzQVVxlJXSIjJUYYGR4hU1UqEIFCMzQnKTw0WywhYlQ1NjNGWChaKjpMHR/8QAFgEBAQEA"
        @"AAAAAAAAAAAAAAAAAAEC/8QAFhEBAQEAAAAAAAAAAAAAAAAAAAER/9oADAMBAAIRAxEAPwC8QAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        @"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ"
        @"CRAAAAAAAAAAAAAAAAAAAAlACRACRCQAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAACRACQAAAAAAAA"
        @"AAAAAAAAAAAAAEAACASIABGs1gkRrNYJEazWCRGs1gkRrNYJEazWCRGs1gkRrNYJEazWCRGs1gkRrNYJSx1p1gkQAkABKAEgAAAA"
        @"AAAAAAAAACEgAAIAAEAImSZYzIJmUTLCamE3IBu1o3zRN2OtHCx1g6N8b5zcLHWcLHWDp3xvnNwsdZwsdYOnfI3zn4WOs4WOsHRv"
        @"k75zcLHWcLHWDo3yd85uFjrRwsdYOnfG+c/Cx1o4aOsHTvjfObhY6zho6wdO+N85uGjrOGjrB0743zm4aOs4aOsHTvk75y8NHWcN"
        @"HWDq3ydbmi7HWypuR1g6IlOtqitnEgzSxiUgkABKAEgAAAAAAAAgAABKAEoAAAEImUywmQKpaa69SblWqHkt1W6Ozo/D4mqrFRhc"
        @"Nhv/AGrFRGuaZnZbtx6bk/y8A+vjtM2MNe/q9EXMRipjXFixTvq/bPopj75mHkdN7vsFo2uqjHaW0fgq422bMTi70e3e/Rpn2qf0"
        @"/u20vuiv/svQdq9hMFdr3tGFw8zVdxEz6blUctcz1bHodzWSOl8dbov6dxdvRturl4GmnhLur7+XVH5yD6eLzb0TFUxbv6exP308"
        @"FYpn8tcuGc3MFr5MDpmY+/Ser/pe0wWSm5PD0xGJqx+Kq9M134pj8qYh9CjKTcTT/wAJrq/zYq78y4K643MH9g0x8U/ScbmD+waY"
        @"+KfpWRxT7ifU0+83fmOKfcT6mn3m78xgrfjcwf2DTHxT9JxuYP7Bpj4p+lZHFPuJ9TT7zd+Y4p9xPqafebvzGCt+NzB/YNMfFP0n"
        @"G5g/sGmPin6VkcU+4n1NPvN35jin3E+pp95u/MYK343MH9g0x8U/ScbmD+waY+KfpWNVlVuHo+vomKf82KuR/wBSOK3cJ6ro97uf"
        @"MYK643MH9g0x8U/ScbeD+waY+KfpWLxW7hPVdHvdz5jit3Ceq6Pe7nzGCuuNzB/YNMfFP0nG5g/sGmPin6Vi8Vu4T1XR75c+Y4rd"
        @"wnquj3y58xgrrjbwf2DTHxT9Jxt4L7Bpj4p+lY1OVW4ev6miYq/y4q5P/Uy4p9xPqafebvzGCt+NvBfYNMfFP0nG3gvsGmPin6Vk"
        @"cU+4n1NPvN35jin3E+pp95u/MYK3428F9g0x8U/ScbeC+waY+KfpWRxT7ifU0+83fmOKfcT6mn3m78xgrbjdwsa4p0fpWYnbM6Tn"
        @"XHs+iyjNvBa+XA6ZiPu0nr/6Vj8U+4n1NPvN35mFeUm4mr/hNdP+XFXfmMHicJm1omaoiu/p3DffVwN+mPz1S9ZoTd9gtI1U0YLS"
        @"uAxtc7LN3Xhb0+yKvo1T7GnG5Kbk8RTMYarH4Wr0TRfiqPyqiXht0uSOl8Dbrv6CxdvSVunl4Gqng7ur7uXVP5wguzAaYsYm7wFU"
        @"V2MTEa5sXqd7Xq649Ex98a31bdzW/Lmgd2ul9z1+NGabtXsVg7Ne9qw2Imab2HmPTbqnlomOrYvbcruks6Rw+GqpxMYmxiIn+rYr"
        @"VqmuY20Vx/huR1enbAPZ01M4lzW69cN9MgzSxhIJAASgBKEgAgBIACAAAAAAAAQlAIlrrlnLTckHy9O4y5hcJqw0ROJvVxasRP8A"
        @"HV6fZEa5/B+cMxdN3NOadt6G0XVXewWDuTZsU08s4i9M6q7k9c1VbPu9q5swtLVaNwekcbRVqq0fgJm1PVevTvKZ9sRrn8VY5CaB"
        @"o0nuqvaTxFG+taNt7+nX/wCbVyU/lG+n2xALTyz3AYTcho6i/iKKLumL1H9ve28Hr/wUdUdc+n2PbA0AAAAAACs8593WK3M4TD6L"
        @"0Rc4LSGMomuu9G2zb16uT75nXy+jVKzFDf0idFYijTejtLRTVOGvYf8Aq81eimumqZ1fjFX8pQVRicXicXdqvYrEXb12qddVdyua"
        @"pn8Zad9V/FP5oEE76r+KfzN9V/FP5oATvqv4p/M31X8U/mgBvw2LxOEu03sLiLtm7TOumu3XNMx+MP0Jkxu6xW6bCYjRel7nC4/B"
        @"0RXRenbet69XL98Tq5fTrh+dZW7/AEdtFYivTekdLTTVGGs4fgIq9FVdVUTqj2RT/OFF8gKAAAAAAPE5l7gMJuv0dXfw9FFrTFmj"
        @"+wvatXCav8FfXE+ifR7FJ5eabu6D07XofSVVdnCYu7Fq9FXJOGvROqi5HVNNXJP3a36ifnbPvQVGjN1VnSeHo3trSVvf1av/ADae"
        @"Sr84mmfbMpRe2g8bXisJE34inEWqptX6Y9FdPJP4Ttj7pfXolXO4PTn9cw2jMXdq1/tLBUzcn/17U7yqfxjVP4LDtzyIN8MmEM4B"
        @"IhIAAJQkBAlAAAAAAAAAAAEokRIMami7PI31Oe7sBTmc2Jmjc3pKIn+/0pZs/wDw0Wt94vof0eMLFrcppDFavpX8bvdf3U0U6v51"
        @"S+JnVzfq77q8p6vIWne7gKJ/ixl2f+WFgsQBQAAAAAAcmltF4HTOAu4DSeGoxGFuxqqt1x+Ux1T98OsBVeLyL3P3b1VeG0lpCxRM"
        @"8lud5XEfjMa2niH0N66x/wDp0LaEFS8Q+hvXWP8A9Og4h9Deusf/AKdC2gFS8Q+hvXWP/wBOg4h9Deusf/p0LaAVXhMi9z9q9TXi"
        @"dJaQv0RPLbjeURP4xGtZOidF4HQ2AtYDRmGow+FtRqpt0R+cz1z98usAAUAAAAAAFV/0h8LF3cpo/FavpWMbvdf3VUTr/nTC1Fd5"
        @"9U77cBXP8OMtT/zQg8Zl1iaqtxmj64n6WF0pdtx7KrcVeK6dC4yMXhaKtf0ojlUZlpzMud8R5S0NzeMmxdiiZ5JQe3pZw1Wqoqpi"
        @"qNktsAlKEgAAJQkAAECQEAAAAAAAAhEpRIMKmi9slvqc97ZIKSzt3v7Bjea/3xVvtfXwT1uRHR9Z7Ve8YeRzq5vVd91eU9dkR0fW"
        @"e1XvGFgsIBQAAAAAAAAAAAAAAAAAAAAAAAAV7nv0fXu1WfGVhK9z36Pr3arPjKDwWWHB/wDYzE8Jvtf7Vp3mrZvuDj/9a3u8JXNF"
        @"VNUeh4LLTmbc74jynu7GyEHudD4uLlqKZl9aHjND4mbdcUzL12GuRcoiQbkoIBIACUAJAAABAAAAAAAAIRKUSDCpz3tjoqc97ZIK"
        @"Rzp5vVd91eU9dkR0fWe1XvGHkc6eb1XfdXlPXZEdH1ntV7xhYLCAUAAAAAAAAAAAAAAAAAAAAAAAAFe579H17tVnxlYSvc9+j692"
        @"qz4yg8BlnzNud8R5T3djZDwmWfM253xHlPeWNkIOzD17yuJer0XiNdMcryVD7Wir2rVGsHqqZ1xrS0Ya5vqYbwSAAACQAAAEJQAA"
        @"AhIAgAESlEgwqc97ZLoqc1+dVMyCks6eb1XfdXlPXZEdH1ntV7xh4vN3ERitylF+mIiLmmapiIq18nBdb2mRHR9Z7Ve8YWCwgFAA"
        @"AAAAAAAAAAAAAAAAAAAAAABXue/R9e7VZ8ZWEr3Pfo+vdqs+MoPAZZ8zbnfEeU97Y2Q8HlnzNud8R5T3ljZCDppfQwFW9qhwUuzC"
        @"ckg9Ng7nJD6NM64fGwdXJD6tmrXANwAAAJAAAAABAAAAIAARKUSDCpzX/qz7HTU5r/1Z9gKCzKjVuGw8f++K/Ll77Ijo+s9qveMK"
        @"8zAvVYjL/C3arVdqatMXNdFerXGq3MehYeRHR9Z7Ve8YWCwgFAAAAAAAAAAAAAAAAAAAAAAAABXue/R9e7VZ8ZWEr3Pfo+vdqs+M"
        @"oPA5Z8zbnfEeU97Y2Q8FllzNud8R5T3tjZCDqpdmF2uSh14XaD7GFnVqfUsVcj5WH9D6NmQd9M64S10S2AAAJQkAAAAECUAAAgSg"
        @"BEpRIMKnNe2S6anNe2ApHOjm9Vq9d1+U9fkR0fWe1XvGHkM56oq3OzNMxMftuvlidf8A4T1+RHR9Z7Ve8YWCwgFAAAAAAAAAAAAA"
        @"AAAAAAAAAAABXue/R9e7VZ8ZWEr3Pfo+vdqs+MoPA5ZczrnfEeU99Y2Q8DllzOud8R5T39jZCDppdmF2uSl2YXaD6uH9D6FlwYf0"
        @"O60Drty3Q56Jb6ZBkAAlCQAAAAEJQAAAhKAESlEgwqcuI+pV7HVU5r/1Z9gKDzLq324XDTvKKP8Aver6NFMUx/ddUPe5EdH1ntV7"
        @"xh4HMrk3DYfvmvy5e+yI6PrPar3jCwWEAoAAAAAAAAAAAAAAAAAAAAAAAAK9z36Pr3arPjKwle579H17tVnxlB4HLLmdc74jyXv7"
        @"GyHgMsuZ1zviPJWBY2Qg6qHXhdrlodeF2g+rh9kO604rHod1sHRQ3UtNDbSDZAiEgJQkAAAABCUAAAISAhEpRIMKnPf+rPsdNTmv"
        @"/Vn2AoLMvmPh++a/Ll73Ijo+s9qveMK9zCxFrFbgMLesVxXbq0xXqqjZP9nMLCyI6PrPar3jCwWEAoAAAAAAAAAAAAAAAAAAAAAA"
        @"AAK9z36Pr3arPjKwle579H17tVnxlB4HLHmdX3xHkrBsbIVxl7FE7hMTwtMVU/tWeSevgJ1fz1LHw+yEHVQ7MLtclDswu0H1MP6H"
        @"dbcVj0O22DoobKWuhspBnDJjDIAAEgAAAAAgAAAEIlKJBjU572yXRU573JEyChc1dH2NFbj7eBwsTFmzpquKNcRG23M+iIj0vc5E"
        @"dH1ntV7xh4zOC9/Wdy9N7g6re/01VMU1zEzEcFybJmHs8iOj6z2q94wsFhAKAAAAAAAAAAAAAAAAAAAAAAAACvc9+j692qz4ysJX"
        @"ue/R9e7VZ8ZQV1l/zExHe3+xKycPshXGXnLuGv8Ae3+xKyMPshB1UOvC7XLQ68NtB9Sx6HbbcdjZDttg30tkNdLbAMoZQxhlAAAJ"
        @"AAAAABAAAAIRKUSDGpovfVq9jfLRe+rPsB+fsyI1bhMNHVpiuP8A7b3+RHR9Z7Ve8YeCzL5j4fvmvy5e9yI6PrPar3jCwWEAoAAA"
        @"AAAAAAAAAAAAAAAAAAAAAK9z36Pr3arPjKwle579H17tVnxlBXuXXMi/3t/sSsfD7IVxl1zIv97f7ErIw+yEHVQ7MM5KHZhtoPp2"
        @"PQ7bbjsOy2DfS2w10tkAyhMIhMAkAEgAAAAAgAAAEIlKJBjLRe+rPsb5aLv1Z9gKAzL5j4fvmvy3vciOj6z2q94wrjdzfu4nLnB3"
        @"r9rgrlWmLmujXr1aqJhY+RHR9Z7Ve8YWCwgFAAAAAAAAAAAAAAAAAAAAAAAABXue/R9e7VZ8ZWEr3Pfo+vdqs+MoK9y65kX+9v8A"
        @"YlZOH2QrHcJibWE3A4i9fqmmiNMRTMxGvlmzqj+cws/DxyQg6qHXhtrlodeG2g+nY9DttuKx6HbbBvpbIa6WyAZQyhjDKAAASIAS"
        @"AAACAAAAQhKJBjLTc2N0tNzYCj86oinc/VFMREftuvkiNX/hPW5EdH1ntV7xh5LOz9wVd91eU9bkR0fWe1XvGFgsIBQAAAAAAAAA"
        @"AAAAAAAAAAAAAAAV7nv0fXu1WfGVhK9z36Pr3arPjKDwOWNMVbj64qiJj9s08kx/6SxsPshXWV/NCvviPJWNh9kIOuh14Zy0OvDA"
        @"+lY9DstuSw67YN9LZDXS2QDKEwiEwCQABIAAAACAAAAQiUokGMtNzY3S03NgKQzs/cFffdXlPWZEdH1ntV7xh5LOz9wV991eU9bk"
        @"R0fWe1XvGFgsIBQAAAAAAAAAAAAAAAAAAAAAAAAV7nv0fXu1WfGVhK9z36Pr3arPjKDweV/NCvviPJWNh9kK5yv5oV98R5KxsPsh"
        @"B2UOrDbXLQ68OD6Vj0Oy247Lstg3UtkNdLZAMoZQxhlAAAAkAAAABAAAAIRKUSDGWm5sbpabmwFIZ2fuCrvurynrMiOj6z2q94w8"
        @"lnZ+4K++6vKetyI6PrPar3jCwWEAoAAAAAAAAAAAAAAAAAAAAAAAAK9z36Pr3arPjKwle579H17tVnxlB4PK7mjX3zHkrHw2yFcZ"
        @"Xc0a++Y8lZGG2Qg66HXh3LQ68OD6Nl123LZ2Ou2DdSzhhSzgGUMoYwygAAAAEgAAAgAAAEIlKJBjLTc2N0tNzYCkM7P3BV33V5T1"
        @"mRHR9Z7Ve8YeTzs/cFXfdXlPWZEdH1ntV7xhYLCAUAAAAAAAAAAAAAAAAAAAAAAAAFe579H17tVnxlYSvc9+j692qz4yg8HldzRr"
        @"75jyVk4bZCtsreaNXfMeSsrDbIQddDrw7lodeHB9Cy66HLZdVAN1LOGFLOAZQyhjDKAAAAASAAACAAAAQiUokGMtNzY3VNNzYCj8"
        @"7P3BV33V5T1uRHR9Z7Ve8YeSzs/cFXfdXlPW5EdH1ntV7xhYLCAUAAAAAAAAAAAAAAAAAAAAAAAAFe579H17tVnxlYSvc9+j692q"
        @"z4yg8HlbzRq75jyVlYbZCtsreaNXfMeSsrDfVhB2UOrDuah1YcH0LLroctl1UA20tkNdLZAMoTCITAAAAAJAAABAAAAIRKUSDGpo"
        @"ubG+poubAUhnZ+4Ku+6vKetyI6PrPar3jDyWdn7gq77q8p63Ijo+s9qveMLBYQCgAAAAAAAAAAAAAAAAAAAAAAAAr3Pfo+vdqs+M"
        @"rCV7nv0fXu1WfGUHhMreaVXfMeSsvDbIVplZzSq75jyVmYbZCDsodWHc1DqsA77Lqoc1p00A3Us4YUs4BlCUQmAAAAASAAACAAAA"
        @"QiUokGFTTc2N1TTd2ApDOv8AcFXfdXlPW5EdH1ntV7xh5LOv9wVd91eU9bkR0fWe1XvGFgsIBQAAAAAAAAAAAAAAAAAAAAAAAAV7"
        @"nv0fXu1WfGVhK9z36Pr3arPjKDwmVnNKrvmPJWbhtkKyys5pVd8x5KzsNshB2UOqw5qHVYB3WnVQ5rTpoBtpZwwpZwDKEwiEwAAA"
        @"ACQAAAQAAACESlEgwqabuxuqaLuyQUjnX+4Ku+6vKetyI6PrPar3jDyWdfN+rvurynrciOj6z2q94wsFhAKAAAAAAAAAAAAAAAAA"
        @"AAAAAAACvc9+j692qz4ysJXue/R9e7VZ8ZQeEyr5p1d8x5Kz8L9WFY5V806u+Y8lZ+F2Qg7KHVYc1DqsA7bTpoc9p00A2Us4YUs4"
        @"BkmEQmAAAAASAAACAAAAQiUokGFTRd2N9TRd2ApHOvm/V33V5T1uRHR9Z7Ve8YeSzr5v1d91eU9bkR0fWe1XvGFgsIBQAAAAAAAA"
        @"AAAAAAAAAAAAAAAAV7nv0fXu1WfGVhK9z36Pr3arPjKDwmVfNOrvmPJWhhfqwq/KvmnV3zHkrQwuyEHdQ6rDmtuqwDttOihz2nRQ"
        @"DbSyhjDKAZQlCQAAAASAAACAAAAQiUokGFTRd2S31NF3YCkc6ub9XfdXlPW5EdH1ntV7xh5HOrm/V33V5T12RHR9Z7Ve8YWCwgFA"
        @"AAAAAAAAAAAAAAAAAAAAAAABXue/R9e7VZ8ZWEr3Pfo+vdqs+MoPCZV806u+Y8laGF+rCr8q+aVXfMeSs/C/VhB9C26rDltuqwDu"
        @"tuilz2nRQDZDOGEM4BMJQkAAAAEgAAAgAAAEIlKJBhU57uyXRU57uyQUjnVzfq77q8p67Ijo+s9qveMPI51c36u+6vKeuyI6PrPa"
        @"r3jCwWEAoAAAAAAAAAAAAAAAAAAAAAAAAK9z36Pr3arPjKwle579H17tVnxlB4TKzmlV3zHkrPwuyFYZWc0qu+Y8lZ2F+rCD6Ft1"
        @"2HJbddkHbadNDmtOigG2GcMKWcAlKEgAAAAkAAAEAAAAhEpRIMKnPe2Oipz3tgKRzq5v1d91eU9dkR0fWe1XvGHkc6ub9XfdXlPX"
        @"ZEdH1ntV7xhYLCAUAAAAAAAAAAAAAAAAAAAAAAAAFe579H17tVnxlYSvc9+j692qz4yg8JlZzSq75jyVnYXZCscrOaVXfMeSs7C/"
        @"VhB9C26rLltuqyDttOihz23RQDdSzhrpZwDJKISAAAACQAAAQAAACESlEgwqc97Y6KnPe2ApHOrm/V33V5T12RHR9Z7Ve8YeRzq5"
        @"vVd91eU9dkR0fWe1XvGFgsIBQAAAAAAAAAAAAAAAAAAAAAAAAV7nv0fXu1WfGVhK9z36Pr3arPjKDwmVnNKrvmPJWdhdkKxys5pV"
        @"d8x5Kz8LshB323VZc1vY6rIOu26KHPbdFAN1LOGFLOAZQlEJAAAABIAAAIAAABCJSiQYVOe9sl0VOe9sBSOdXN6rvurynrsiOj6z"
        @"2q94w8jnVzeq77q8p67Ijo+s9qveMLBYQCgAAAAAAAAAAAAAAAAAAAAAAAAr3Pfo+vdqs+MrCV7nv0fXu1WfGUHhMq+adXfMeStD"
        @"C7IVhlXzTq75jyVoYT6sIO+3DqtOa3DqtQDqtt9DTbb6AbaWcMKWyASlCQAAAASAAACAAAAQiUokGFTnvbJdFTnvbJBSOdPN6rvu"
        @"rynrsiOj6z2q94w8jnTzeq77q8p67Ijo+s9qveMLBYQCgAAAAAAAAAAAAAAAAAAAAAAAAr3Pfo+vdqs+MrCV7nv0fXu1WfGUHhcq"
        @"uadXfMeStHCRyQq7KrmpV3zHkrTwkfRhB324dVqHPbh1WoB0W4b6IarcN1MA2Us4Y0s4AShIAAAAJAAABAAAAIRKUSDCpzXtkump"
        @"zXtkgpLOnm9V33V5T12RHR9Z7Ve8YeSzs3v/AGfjea/3xVvtfXwT1uRHR9Z7Ve8YWCwgFAAAAAAAAAAAAAAAAAAAAAAAABXue/R9"
        @"e7VZ8ZWEr3Pfo+vdqs+MoPDZU81J75jyVqYSPowq7KSLc7lb3Cb7X+1o3mrZvuC//mtamDj6MIO61DqtQ02odNqAb6Ib6Ya6IbqQ"
        @"TDKEQkEgAAAAAkAAAEAAAAhEpRIMKnNe2S6qnNejkkFI5083qu+6vKesyFq324CiP4cZdj/ll53OXDzXub0jqj+40rZuz7K7Ux4v"
        @"pf0eMVF3cppDC6/pWMbvtX3VUU6v50ysFqAKAAAAAAAAAAAAAAAAAAAAAAAACu8+qt7uArj+LGWo/wCaViKr/pD4qLW5TR+F1/Sv"
        @"43favupoq1/zqhB5nKfmt/8AOY8lbWDp+jCrsq7E0blcBrj+/wBJ3rseym1FPjK1sJR9GEHZapdVulqtUumiAbaYZwxpZwCUgCQA"
        @"AAAASAAAAhICAAESlAMKmm7HI3y11wCvMxNFVaQwGk8HRTrqx2BmbUdd6zO/pj2zGuPwVrkHp6jRu6q7oy/XFNrSVveUa55OFp5a"
        @"fziao/GF6adwdzE4XfYbVGJs1xdsTOzfx6PZMa4/F+bt3+hbmgNP0aT0ZFdnBYu5N/C1U8k2LkTrqtz1VU1fy1A/Uw8Tlnu/wm6/"
        @"R1FjEV0WtMWaP7ezr1cJq/x0dcT6Y9Hse2aAAAAAAAAAAAAAAAAAAAAAAAAB+ds/NPUaS3VWtGWK4qtaNtbyvVPJwtXLV+URTH4S"
        @"tPMvd/hNyGjq7GHrou6YvUf2FnXr4PX/AI6+qI9Een2KN3B6Huad09XpTScV3sHhLkX8TVVyzfuTOum3981Vfy1pRbW4vRlWAwGi"
        @"8DVTqqwWCjhY6rt2eEqj2xGqHu8Nb1RD5OhMHct2puYjVOIu1zduzH8U7fwjZ+D0FmjVCDZRTqbqIY0w20wDKGcMYZQCUoSAAAAA"
        @"ACQAAAAAQAAhIDGWNUM0TAOa5RreM3ZbmsPpDB4mLuGnEYW/9LEWKOSuKo2Xbc+iuP8A6o/n7mqGm5biYmJgH5T05uU0tubvU6T0"
        @"ZeuYnA2699ax+F1xVanqriOWiqPv/N6zc1ndpfA26LGncJb0lbp5OGpq4O7q+/k1T+ULL05oecHjasVhK67FVe2u3OrX91UbKo9r"
        @"x+lNy2itIVTXj9C4au5O2/ga5w1c/fNPLRM/gD7uCzr3J4imJxNOPwtXpiuxFUfnTMvoUZt7iav+LV0/5sLd+VWWJy40NVM8Di9M"
        @"Yb7rmHovRH401Q45y1wWvk05i9X36Kr+ZdFucbG4n1z/APjXflONjcT65n3a78qp68sMHRaor/b96d9/hp0bXMx7Y3zXxa4P15iv"
        @"hVfzGi3ONjcT65n3a78pxsbifXM+7XflVHxa4P15ivhVfzHFrg/XmK+FV/MaLc42NxPrmfdrvynGxuJ9cz7td+VUfFpg/XeK+FV/"
        @"McWmE9d4r4VX8xotzjY3E+uZ92u/KcbG4n1zPu135VScWmE9d4r4VX8xxZ4T13ivhVfzGi2+NjcT65n3a78pxsbifXM+7XflVJxZ"
        @"4T13ivhVfzHFnhPXWL+FV/MaLb42NxPrmfdrvynGxuJ9cz7td+VUnFlhfXWL+FV/MniywvrrF/Cq/mNFtcbG4n1zPu135TjY3E+u"
        @"Z92u/KqXiywvrrF/Cq/mOLHDeusX8Kr+Y0W1xsbifXM+7XflONjcT65n3a78qpeLHDeucX8Kr+ZPFhhvXOL+FV/MaLZ42NxPrmfd"
        @"rvynGxuJ9cz7td+VU3Fhh/XOL+FV/McV+H9c4z4VX8xotnjY3E+uZ92u/Kwrzb3E0/8AFq6v8uFu/KqriuseuMZ8Kr+ZMZXWNfLp"
        @"fGzH3aKr+Y0WJjc69yeHpmcNTj8VV6IosRTH51TDw26XO7S+Ot12NBYS3o23VycNVVwl3V93Jqj8pZYXK3RuuOFvaZxH3UYe3Yif"
        @"xqqnweo0NuC0dga6a8LonC2q42XsZVOKuR7KZ1URP4SgqrQe5TS26W/OktJXbtjB3a9dzG4nXVVdnqojbcqn7vzXbuX3O2cDhsPa"
        @"s4ecPhrGubNiqddW+nbcuT6a5/KI5IfZwOhrdu7F+7VXfv6tXC3Z1zEdUeimPuiIfZs2IpjYCMPZ3sRyOyinUiijU3U0gUwziCIZ"
        @"RAEMiEgAAAAAkAAAAAAAABCQEAAgSgGMwxmGxEwDhx+FpxNiqiqOX0PH4jCzZuTRVGx72YfG0zgorjhKY5QeVmzHUx4COp2zRqnV"
        @"MI3gOPgI6jgI6nZvE7wHHFiOplFiOp1xQyigHHFiOpMWI6nZFDKKAccYeOpMYeOp2RQyigHFGHjqZRh46nbFDKLYOKMPHUmMNHU7"
        @"otsotg4Yw0dTKMNHU7ots4tg4Iw0dTKMLHU74t/czi2DgjCx1MowsdT6EW2cWvuB8+MLHU2U4SOp302m2m0DgowsdTot4eI9Drpt"
        @"tkUA0UWoj0N1NDZFLKKQYxSziExCdQEQnUAJAAAASAAAAAAAAAAAAAIEoAABAkBjqYXbcV0TTLYiQeY0hhZt1zMQ4t69RjrEXKJn"
        @"U+BfszbrnkBzb1O9bNSYgGEUpilnEMopBhFLKKWcUsopBhFKYpbIpZRSDXFLOKWcUsopBhFLKKWyKWUUgwihlFDZFLOKQa4oZxQ2"
        @"RS2RSDXTQzpobKaGymgGumhspobIpTqBjFKdTLUagRqTqEgAkAAAAAEgAAAAAAAAAAAAAAAAgSgAABCQGFUa41S+XjsNr1zqfWar"
        @"1EVQDzNVuaZ1SRD6eIw/LPI5JtagaIhlFLZwbKKAa4pZRS2RQyigGuKWUUtkUMooBhFLKKWyKGUUAwilnFLOKGcUAwilnTSzihnF"
        @"IMKaWymllFLOKQRTSziNSYgAAAAAEgAAAAAJAAAAAAAAAAAAAAAAAAAABAlAAAIJhIDmvW9bjuWuV9OqNcNNdsHzuDItuubaN4Dn"
        @"i2yi237xMUg0xQyihtillFINUUMoobIpTFIMIpZRSzillEAwillFLKIZRAIiEpAAAAAAAAAAABIAAAAAAAAAAAAAAAAAAAAAAAAC"
        @"BKAAAGNUa2QDTVSw3rfMMZgGrep1M9SdQMN6nUy1J1Ax1JiGWpOoGOplEGpIAAAAAAAAAAAACQAAAAAAAAAAAAAAAAAAAAAAAAAA"
        @"AAAQkBAkBCJhIDHUakgI1J1JANQAAAAAAAAAAAAAAJAAAAAAAAAAAAAAB//Z"
        );
    });
    return image;
}

// 示意图：色带/边框全部裁剪在屏幕内沿圆角矩形内，绝不遮机框黑边。
// values: [上安全区, 下安全区, 右安全区, 左安全区, 写入区上, 写入区下] %
@interface WCDevDiagramView : UIView
@property (nonatomic, copy) NSArray<NSNumber *> *values;
@end
@implementation WCDevDiagramView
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
    CGContextSetShadowWithColor(ctx, CGSizeZero, 7.0, [color colorWithAlphaComponent:0.9].CGColor);
    CGContextAddPath(ctx, path.CGPath);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    CGFloat r, g, bl, a;
    [color getRed:&r green:&g blue:&bl alpha:&a];
    (void)a;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[12] = {r, g, bl, 1.0,
                         MIN(1.0, r + 0.45), MIN(1.0, g + 0.45), MIN(1.0, bl + 0.45), 1.0,
                         r, g, bl, 1.0};
    CGFloat locs[3] = {0.0, 0.5, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, locs, 3);
    CGRect bb = CGPathGetBoundingBox(path.CGPath);
    CGContextDrawLinearGradient(ctx, grad, bb.origin, CGPointMake(CGRectGetMaxX(bb), CGRectGetMaxY(bb)), 0);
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
    // 机壳图等比居中，左右留 58pt 给左右安全区文字
    CGFloat availW = MAX(80.0, CGRectGetWidth(rect) - 116.0);
    CGFloat availH = CGRectGetHeight(rect) - 12.0;
    CGFloat shellW = MIN(availW, availH * 1320.0 / 2112.0);
    CGFloat shellH = shellW * 2112.0 / 1320.0;
    CGRect shell = CGRectMake((CGRectGetWidth(rect) - shellW) / 2.0, (CGRectGetHeight(rect) - shellH) / 2.0, shellW, shellH);
    [WCDevShellImage() drawInRect:shell];
    // 屏幕内沿（素材坐标换算）
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 322.0 / 1320.0,
                               CGRectGetMinY(shell) + shellH * 322.0 / 2112.0,
                               shellW * (998.0 - 322.0) / 1320.0,
                               shellH * (1792.0 - 322.0) / 2112.0);
    CGFloat radius = shellW * 88.0 / 1320.0;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat boundsPct[6] = {0, topSafe, writeTop, 100.0 - writeBottom, 100.0 - bottomSafe, 100.0};
    NSArray<UIColor *> *colors = @[WCDevSilver(), WCDevIce(), WCDevJade(), WCDevIce(), WCDevSilver()];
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
        [[colors[i] colorWithAlphaComponent:0.26] setFill];
        [path fill];
        [self strokeFluid:path color:colors[i] ctx:ctx];
    }
    // 左右安全区红色：0% 只是一条线
    if (leftSafe > 0) {
        CGRect r = CGRectMake(CGRectGetMinX(screen) + 1.0, CGRectGetMinY(screen) + 1.0,
                              CGRectGetWidth(screen) * leftSafe / 100.0, CGRectGetHeight(screen) - 2.0);
        [[WCDevRed() colorWithAlphaComponent:0.35] setFill];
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
        [[WCDevRed() colorWithAlphaComponent:0.35] setFill];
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
    CGFloat fontSize = MIN(12.0, MAX(9.0, CGRectGetWidth(screen) / 15.0));
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:fontSize weight:UIFontWeightBold],
                            NSForegroundColorAttributeName: UIColor.whiteColor};
    for (NSInteger i = 0; i < 5; i++) {
        CGFloat y0 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i] / 100.0;
        CGFloat y1 = CGRectGetMinY(screen) + CGRectGetHeight(screen) * boundsPct[i + 1] / 100.0;
        if (y1 - y0 < fontSize + 3.0) continue;
        NSString *text = [NSString stringWithFormat:@"%@%.0f-%.0f%%（%@）", names[i], boundsPct[i], boundsPct[i + 1], notes[i]];
        CGSize ts = [text sizeWithAttributes:attrs];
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
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAABbElEQVR4nO3ZsUrDUBjF8fNpfQG7OjiV6urbilAoOPkmFVetm+Csiw9wXAyWCj019yb3Jjm/8YNcvvxJsgQwMzMzM6sdyQXJRek9qkNyRnLFXyuSs9J7VYHkKcl7/vVA8qz0fkUdiONIR8SZbqR/xJlepBZxphMpIc74I2WIM95IGeOML1IHccYTqcM4w4/UQ5zhRuoxzvAiFYgznEgF49QfqYI4jfoisZ44jXoisb44jToikVyXLnHAOvX+IjHOFYDn1CU6toyI17YXn+TcZIySAkXEC4C7TLt04Tbl6QESX7EGySWAi4QjzgHc7M2eAHwmnPmeGgcAsvxaiYgtgG3b60leArjeG28i4i1hrSz8DRIcSHAgwYEEBxIcSHAgwYEEBxIcSHAgwYEEBxIcSHAgwYEEBxIcSHAgwYEEBxIcSHAgwYEEBxIcSKgl0NeRs95VESgiPgA87ow2PzPbRXJOcl56DzMzMzMz6RspVQiUOPQQLAAAAABJRU5ErkJggg==",
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAABdklEQVR4nO3aMU7DQBCF4RlIQ0FDSloocoBwCW6IUAqgo+YU9IDouQYvRTIiQhEvZNbetf2+LpZ2Nfm1sQvHTERERESkdQDmAOa159jltQcIAG7NbLn9+OruLzXnCSe1BzDbnBz7iWNmtmzlJDURyMzOD7zWu1YCNUuBCAUiFIhQIEKBCAUiFIhQIEKBCAUiFIhQIEKBCAUiFIhQIEKBCAUiFIhQIEKBCAUiFIhQIEKBiFmJTQAszOwyscWFmZ39unYD4Cqx55e7vyfWlwHgHu26y36/1N9fsDk5b9khOrZw949jF0/hHvSdWZwKtP2NP2b26NiDu39WnQDAKYCnyveafZ4BFHkIpaG9SO3ECWgnUntxAupHajdOqBip/TihQqThxAk9RhpenNBDpOHGCR1GGn6c0EGk8cQJBSONL04oEGm8cUIi0vjjhCMiTSdO+Eek6cUJB0SabpzwRyTFCQBmAFY7cVaKsweAa+Re9YiIiIiI9GMNNj8KgegxzJMAAAAASUVORK5CYII=",
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAABmUlEQVR4nO3aPU7DMByG8ccIJDaGnoEvMTGws7N2ARa4FmIABiRob8IVuAIbG0gvSyUqqConsd3EeZ/Z+df6KfXgFpxzzjnnnHPOOedc6SSdSDrc9D56maR7/fYkaXvTe+pNko71vxcjLZJ0vgJIkmaSdkrsYavEh2RoCjyXQBoqEBRCGjIQFEAaOhBkRqoBCDIi1QIEmZBqAoIMSLUBQWKkGoEgIVKtQJAIqWYgSIBUOxB0RBoDEHRAGgsQtERqdK8iaQLsNXmmY5PE86YAkq5CCF8xD0QDSboAzlpurG27GWZOgU/gNmZx1Fds8eaUxsnZjaT9mIVjOoP+pphFUUAhhA/grdN2+tVDCOE9ZmFoMnUDh/QpME888xW4DiF8J55bvjWX9m2bNf1FZExn0By4bPrmjAWoFQ6MA6g1DtQP1AkH6gbqjAP1AiXBgTqBkuFAfUBJcaAuoOQ4UA9QFhyoAygbDgwfKCsODBsoOw4MF6gITu+TdLTiysJ/4lxO0t0SzqNxViTpIPaS3TnnnHPOOeecc86t7QcRDEo2vtPxGAAAAABJRU5ErkJggg==",
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAABrUlEQVR4nO3aPU7DQBRF4TP8rIAdIEEQEiV91gEFFGwKQYEQFCyATZCCnj1QsAB0KUCiCAljex5jxverLfvpKBl7nICZmZmZmZmZmQ0laSbpsPYcoyNpS9Ktvl3Vnmk0vuI8aNlB7dmqk7Qp6f6HOJI0rz3fOhvRF5C0CdwCJ9HXihAa6L/HgcBALcSBoECtxIGAQC3FgcKBWosDBQO1GAcKBWo1DhQI1HIcGBio9TgwINAU4kDPQFOJAz0CTSkOdAw0tTgAW7kHBsbZkbRb+JzrvKWUXnMPzg4EXBPzyTkGjgLOu5KkRUrpMefYrK+YpH3gfMhQI3MsaSfnwPAXZv9dVqCU0gtwEzvKn3rKXYe6rEEXwDZw2muk1RbAc+FzrtNpke7k6+X73YqX733NQ4YtpNMalFJ6B86A+5hxxqfzIj21SL3uYlOK1Ps2P5VIg56DphBp8INi65GKPEm3HKnYVqPVSEX3Yi1GKr5ZbS1SyG6+pUhhrztaihQqY4M7rz1jdb9EmteebxS0+k+cs9qzjYaW/wZ8WXumUZK0p88fAszMzMzMzMzM7G99AA63hMU8j+EdAAAAAElFTkSuQmCC",
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAADXklEQVR4nO3Zz4uVVRzH8ffXH5gDReBlEpSIRFxIkAvBhYsZnZWoE4SStepmgi2C/oL0T1BEXbgdXVhjA4EtWlmb8Qe6kYKUghIUEmOIYDT8tJhnaLie89x7zvPc+9wr3xcMDPfMec73fO9zzvc5z4BzzjnnnHPOOeecc86NJEnbJG1rOo6hI2m9pBn9b0bS+qbjGgqSWpJ+0IvmJb3RdHyNkrRd0q+B5Cz7XdK7TcfZCEl7JT0pSc6yBUn7mo53oCQdlfS0h+QseyrpaNNx950kk3QikoRnko5Lapck75SkVU3Poy8krZN0sZdlpPLl97WksSbnUjvFK5UU2YhVvoG/PBWuykQlbUhN7EipY6koYWmOFNW42ar75v5ZP+dSqx4mc7ykb0tSq6R9tCtc7nKQtFbS+0ViTxS/r4387UArnNV1oeKbvwLsDjT/ARwwszuBfmPAB8CbHU0PgEtm9negz3bgW+CtwFjXgYNm9ihpAhG1JKhLwPPAdChgSePAh8DrkUsvABfN7GGg7wbgGxK/kFSV16ykvcCPhJMzC+yJJOdtoE08OQCvAR9L2trZYGaPgSngUqDfZuBabEmnqJQgSW3gKuFJngYOmdk/gX47gI+AV3oYZh1wRNLOzgYzWyyuczLQ71VgrmqFy1pikgz4svjp9C/wuZmdi/SdACZyxmVpuX5nZgpctw2cB0Kb+2ngCzN7njpgboIuAJ8Emv5i6a75PtBnDTANvJMz5go/AbNm9iwwxhRwmfAdfcHMPk0dLDlBWnpn/HOg6Tdgv5ndDfSJVapcuRVuq5ndSxkoZw8K3abzwK5IcsaBY9SXHIBNwDFJGzsbihh2FTG9EE7qQMkJMrNfgLMrPpoBJitUqlxlFe4RMFnEtuyMmd1PHST7OUjSliKY4KBFpdoPrM4do0fPgatmdiMSR2mc3dT2JL1SxUqVK1rhqqg1QTVWqlzRCperzrNY3ZUqV7TC5ajrLNbtTDVo0TNcqsoJKirVYXo7NgzSIvBVUXWzVUrQACtVrtIK14sqZX6CwVeqXNkVLvcs9h4wav9RuG1mc6mdkp+kizeHo5YcgB1l77tjhvsl9xDIOYv9CdzqQyz9drOIPUmVTbrF0oFxFCzkJMc555xzzjnnnHPOOefS/Ac+PN9fsNlXVwAAAABJRU5ErkJggg==",
        @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAABmJLR0QA/wD/AP+gvaeTAAADiUlEQVR4nO2Zy4tcRRSHvxMNSVyIMAPuRISO4CD4WGTjIpBslJgsAr7AzRBEXQj+BeqfoOADNIjiRJEkKj7GpWAWM4qMIJg4igHNRlQCo4h5MJ+LucLQqWr7Vt+eSY/1QW+67u+cqtN163fPbahUKpVKpVKpVCqVSqVSqVQqlWGJUqE6DVzf4VzGyUpE/FYiLCqQehC4q0S7iXwVER+2FW1rK2h2zqQVB+DuZu6taF2gCce2gtYFau7lpba6q4CliPi9rWiUQ3ovsLdUv8EsAp9GROsdVFwgAPVO4ABwzShxxsgqMB8RX5YGGKlAAOotwAPAzlFjdcwF4HhEfD9KkJELBKBOAY8AU13E64DzwLGI+HXUQJ0UCEC9DngIuKmrmIWcA96JiD+7CNZZgQDUa4FDwO1dxm3BaeBkRFzqKmCnBfqXTXK4YqcaxCg2fyuwmjsEN9DhBjqV2gO2RcR3JcGLnqTVl4AzwLL6lrqr/5qIWALmgL9LcgzJBeDtVHHUXeocsAycUV8sSdB6B6m7gf5fYxE4FBG/JK4fl8NlnUq9EfgA2NM31IuIH9ok6aoX2wMsqDP9A83j/VHgp45ywZpTHc0UZwZY4MriFFHSiy0DryWGbgZOqfsTmr+AN4Fv2uZLcBp4I2XjTe5TzVz6ebXt7oHyHfQY8Fzi+xuAefXJ/oGIuBwRJ4DPCnPC2q38bsrG1Vngk2YO/bwAPF6ScNRebBZ4BdiemdTTEbGa0LV1uKxTqQE803z6uQw8FREvD5nnCrroxfYBx0n/cieBR5tbrF83bA+X7anUHcDrwMMJ3R/AgxEx/x/xB9JVL9YDPgZ6ieEvgIOFDjfIqaaB94B7ErqzwIGI+Ha4FeTpshebAt4nPeFzwP0R8XVCl+vhsj1V41QfkT6Ms48cm466Q50zzYp6X0a3XT2sPtt8Dqupcw11v3o+k+NEU/CrFzWaRaa4lHK4ddqpZifmxmfVi5nYz6uT8469y8UMUfQnxrmWsaHuG/V2UHeqxzIxVtR7N2ItY0PtqcuZBS661jfltNPq5xntj+ptG7mWseHa2ZJb6M/qHQnNjHo2o1kYVNiJxBYO56Q7VSkO4XBuJacqRT0yoAgpLqpHNnveG4qDHW49k+9UpTjY4XQrOVUp5h1u6zlVKTYv2NcVZ87EHwH/e9Tdrr06qVQqlUqlUqlUKpVKpVKpVCqVCeQf0AzqcdhuTqQAAAAASUVORK5CYII="
    ];
}
- (void)styleDevCard:(UIStackView *)inner {
    UIView *card = inner.superview;
    // 浅色：浅色玻璃卡；深色：保持原高级深色
    card.backgroundColor = WCDynamicColor([UIColor colorWithWhite:1.0 alpha:0.72],
                                          [UIColor colorWithRed:0.086 green:0.102 blue:0.157 alpha:0.92]);
    card.layer.borderWidth = 1.0;
    if (!_devCards) _devCards = [NSMutableArray array];
    [_devCards addObject:card];
    [self updateDevAppearance];
}
// CGColor 是快照、不随动态色自动变：卡片边框与光晕在外观切换时按当前 trait 重设
- (void)updateDevAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *border = dark ? [UIColor colorWithRed:0.24 green:0.27 blue:0.39 alpha:1.0]
                           : [UIColor colorWithRed:0.78 green:0.84 blue:0.92 alpha:1.0];
    for (UIView *card in _devCards) card.layer.borderColor = border.CGColor;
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
    tile.backgroundColor = WCDevAccentColor(color, 1.0);
    tile.layer.cornerRadius = 9.0;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    [tile.widthAnchor constraintEqualToConstant:30.0].active = YES;
    [tile.heightAnchor constraintEqualToConstant:30.0].active = YES;
    UIImageView *icon = [[UIImageView alloc] initWithImage:WCDevImageFromBase64([self specIcons][(NSUInteger)index])];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [tile addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:20.0],
        [icon.heightAnchor constraintEqualToConstant:20.0]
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
    [_diagram.heightAnchor constraintEqualToConstant:440.0].active = YES;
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
