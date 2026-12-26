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
static const CGFloat kWCWSpace12 = 12.0;
static const CGFloat kWCWSpace24 = 24.0;

static const CGFloat kWCWSize16   = 16.0;
static const CGFloat kWCWSize32   = 32.0;
static const CGFloat kWCWSize40   = 40.0;
static const CGFloat kWCWHeroSize = 80.0;

static const CGFloat kWCWCardGap    = 24.0;
static const CGFloat kWCWCardPad    = 8.0;
static const CGFloat kWCWRowHeight  = 56.0;
static const CGFloat kWCWRowPadX    = 8.0;
static const CGFloat kWCWIconGap    = 12.0;
static const CGFloat kWCWRadiusCard  = 24.0;
static const CGFloat kWCWRadiusInner = 16.0;
static const CGFloat kWCWRadiusIcon  = 8.0;
static const CGFloat kWCWRadiusPill  = 12.0;

#pragma mark - Row control / pill label

@interface WCRowControl : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *accessoryView;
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
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor constant:40.0],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor constant:-40.0]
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
    pill.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.14];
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
    card.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) return [UIColor colorWithRed:0.11 green:0.11 blue:0.125 alpha:1.0];
        return [UIColor colorWithWhite:1.0 alpha:1.0];
    }];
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

- (UIImage *)symbolImage:(NSString *)name {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium]];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (WCRowControl *)rowWithSymbol:(NSString *)symbol
                          title:(NSString *)title
                       subtitle:(NSString *)subtitle
                      accessory:(UIView *)accessory
                        chevron:(BOOL)chevron {
    WCRowControl *row = [WCRowControl new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.layer.cornerRadius = kWCWRadiusInner;
    row.layer.cornerCurve = kCACornerCurveContinuous;
    row.layer.masksToBounds = YES;
    [row.heightAnchor constraintEqualToConstant:kWCWRowHeight].active = YES;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[self symbolImage:symbol]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = UIColor.systemBlueColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.layer.cornerRadius = kWCWRadiusIcon;
    icon.layer.cornerCurve = kCACornerCurveContinuous;
    icon.layer.masksToBounds = YES;
    [row addSubview:icon];

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightMedium];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.numberOfLines = 1;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [row addSubview:titleLabel];

    UIImageView *chevronView = nil;
    if (chevron) {
        UIImage *chevImage = [UIImage systemImageNamed:@"chevron.right"
                                   withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold]];
        chevronView = [[UIImageView alloc] initWithImage:chevImage];
        chevronView.translatesAutoresizingMaskIntoConstraints = NO;
        chevronView.tintColor = UIColor.tertiaryLabelColor;
        chevronView.contentMode = UIViewContentModeScaleAspectFit;
        [chevronView.widthAnchor constraintEqualToConstant:kWCWSize16].active = YES;
        [row addSubview:chevronView];
        [NSLayoutConstraint activateConstraints:@[
            [chevronView.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-kWCWRowPadX],
            [chevronView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
    }
    if (accessory) {
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:accessory];
        if (chevronView) {
            [NSLayoutConstraint activateConstraints:@[
                [accessory.trailingAnchor constraintEqualToAnchor:chevronView.leadingAnchor constant:-kWCWSpace8],
                [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
        } else {
            [NSLayoutConstraint activateConstraints:@[
                [accessory.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-kWCWRowPadX],
                [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
        }
    }
    NSLayoutXAxisAnchor *rightAnchor = chevronView ? chevronView.leadingAnchor : (accessory ? accessory.leadingAnchor : row.trailingAnchor);
    CGFloat rightConstant = -((chevronView || accessory) ? kWCWSpace8 : kWCWRowPadX);

    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:kWCWRowPadX],
        [icon.widthAnchor constraintEqualToConstant:kWCWSize32],
        [icon.heightAnchor constraintEqualToConstant:kWCWSize32],
        [titleLabel.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:kWCWIconGap],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightAnchor constant:rightConstant]
    ]];

    UILabel *subtitleLabel = nil;
    if (subtitle != nil) {
        [icon.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor].active = YES;
        [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:kWCWSpace8].active = YES;
        subtitleLabel = [UILabel new];
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        subtitleLabel.text = subtitle;
        subtitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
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
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor].active = YES;
        [titleLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor].active = YES;
    }
    row.iconView = icon;
    row.titleLabel = titleLabel;
    row.subtitleLabel = subtitleLabel;
    row.accessoryView = accessory;
    return row;
}

static UIImage *WCGradientHeaderIcon(void) {
    CGSize size = CGSizeMake(80.0, 80.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.0, 0.0, 80.0, 80.0) cornerRadius:20.0];
        [path addClip];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[ (id)[UIColor colorWithRed:0.06 green:0.62 blue:0.70 alpha:1.0].CGColor,
                             (id)[UIColor colorWithRed:0.20 green:0.40 blue:0.95 alpha:1.0].CGColor ];
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        if (gradient) {
            CGContextDrawLinearGradient(context.CGContext, gradient, CGPointMake(0.0, 0.0), CGPointMake(80.0, 80.0), 0);
            CGGradientRelease(gradient);
        }
        CGColorSpaceRelease(space);
        UIImage *symbol = [UIImage systemImageNamed:@"arrow.down.to.line"
                                  withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:36.0 weight:UIImageSymbolWeightBold]];
        symbol = [symbol imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        [symbol drawInRect:CGRectMake(22.0, 22.0, 36.0, 36.0)];
    }];
}

- (UIStackView *)makeHeaderView {
    UIImageView *iconView = [[UIImageView alloc] initWithImage:WCGradientHeaderIcon()];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [iconView.widthAnchor constraintEqualToConstant:kWCWHeroSize].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:kWCWHeroSize].active = YES;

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

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[ iconView, titleLabel, meta ]];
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
@class WCAboutController;

@interface WCSettingsController : WCBaseController
@property (nonatomic, strong) UISwitch *pasteboardSwitch;
@property (nonatomic, strong) WCRowControl *triggerRow;
@property (nonatomic, strong) WCRowControl *frameRow;
@property (nonatomic, strong) WCRowControl *aboutRow;
@end

@interface WCTriggerSettingsController : WCBaseController
@property (nonatomic, strong) WCRowControl *urlRow;
@end

@interface WCFrameSettingsController : WCBaseController <UIDocumentPickerDelegate>
@property (nonatomic, strong) WCRowControl *mockupRow;
@property (nonatomic, copy) NSArray<WCRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UIImageView *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@end

@interface WCAboutController : WCBaseController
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
    WCRowControl *pasteRow = [self rowWithSymbol:@"doc.on.clipboard"
                                            title:@"进入键盘粘贴板"
                                         subtitle:@"保存成功后复制到系统剪贴板"
                                        accessory:self.pasteboardSwitch
                                          chevron:NO];
    [switchCard addArrangedSubview:pasteRow];

    UIStackView *featureCard = [self addCard];

    self.triggerRow = [self rowWithSymbol:@"hand.tap"
                                    title:@"触发模式"
                                 subtitle:@"weixin://scrollshot · 按键手势"
                                accessory:nil
                                  chevron:YES];
    [self.triggerRow addTarget:self action:@selector(openTrigger) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.triggerRow];

    self.frameRow = [self rowWithSymbol:@"photo.on.rectangle.angled"
                                   title:@"长截图套壳"
                                subtitle:@" "
                               accessory:nil
                                 chevron:YES];
    [self.frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.frameRow];

    UIStackView *aboutCard = [self addCard];
    self.aboutRow = [self rowWithSymbol:@"info.circle"
                                   title:@"关于滚动长截图"
                                subtitle:@" "
                               accessory:nil
                                 chevron:YES];
    [self.aboutRow addTarget:self action:@selector(openAbout) forControlEvents:UIControlEventTouchUpInside];
    [aboutCard addArrangedSubview:self.aboutRow];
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

    self.aboutRow.subtitleLabel.text = [NSString stringWithFormat:@"v%@ · 微信版 · 作者 Ntonia", WCWeChatVersionString];
}

- (void)pasteboardChanged:(UISwitch *)sender {
    WCConfigSetObject(@"copyToPasteboard", @(sender.isOn));
}

- (void)openTrigger { [self.navigationController pushViewController:[WCTriggerSettingsController new] animated:YES]; }
- (void)openFrame { [self.navigationController pushViewController:[WCFrameSettingsController new] animated:YES]; }
- (void)openAbout { [self.navigationController pushViewController:[WCAboutController new] animated:YES]; }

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
    [sw.widthAnchor constraintEqualToConstant:51.0].active = YES;
    return sw;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"触发模式";

    UIStackView *urlCard = [self addCard];
    [urlCard addArrangedSubview:[self captionView:@"链接触发"]];
    self.urlRow = [self rowWithSymbol:@"link"
                                title:WCWeChatTriggerURLString
                             subtitle:@"点按复制；在快捷指令中用「打开 URL」调用"
                            accessory:nil
                              chevron:NO];
    [self.urlRow addTarget:self action:@selector(copyURL) forControlEvents:UIControlEventTouchUpInside];
    [urlCard addArrangedSubview:self.urlRow];
    [self.stack addArrangedSubview:[self hintView:@"快捷指令：添加「打开 URL」动作并填入 weixin://scrollshot → 点右上角「完成」保存 → 在快捷指令库点该快捷指令运行。只加「URL」动作不会打开链接。"]];

    UIStackView *switchCard = [self addCard];
    [switchCard addArrangedSubview:[self captionView:@"按键手势"]];

    _volumeUpSwitch = [self switchForAction:@selector(volumeUpChanged:) key:@"gestureVolumeUp"];
    [switchCard addArrangedSubview:[self rowWithSymbol:@"speaker.wave.3"
                                                 title:@"双击音量 +"
                                              subtitle:@"连按两下音量加键开始长截图"
                                             accessory:_volumeUpSwitch
                                               chevron:NO]];

    _volumeDownSwitch = [self switchForAction:@selector(volumeDownChanged:) key:@"gestureVolumeDown"];
    [switchCard addArrangedSubview:[self rowWithSymbol:@"speaker.wave.1"
                                                 title:@"双击音量 −"
                                              subtitle:@"连按两下音量减键开始长截图"
                                             accessory:_volumeDownSwitch
                                               chevron:NO]];

    _threeFingerSwitch = [self switchForAction:@selector(threeFingerChanged:) key:@"gestureThreeFinger"];
    [switchCard addArrangedSubview:[self rowWithSymbol:@"hand.tap"
                                                 title:@"三指双击屏幕"
                                              subtitle:@"三根手指连续点两下屏幕开始长截图"
                                             accessory:_threeFingerSwitch
                                               chevron:NO]];

    _shakeSwitch = [self switchForAction:@selector(shakeChanged:) key:@"gestureShake"];
    [switchCard addArrangedSubview:[self rowWithSymbol:@"iphone"
                                                 title:@"摇一摇"
                                              subtitle:@"摇动手机开始长截图"
                                             accessory:_shakeSwitch
                                               chevron:NO]];

    [self.stack addArrangedSubview:[self hintView:@"四个开关默认关闭，仅在微信前台时生效。音量键需系统音量未处于最大或最小；截图进行中不会重复触发。锁屏键长按仅越狱版支持（非越狱环境系统不允许读取锁屏键）。"]];
}

- (void)copyURL {
    UIPasteboard.generalPasteboard.string = WCWeChatTriggerURLString;
    self.urlRow.subtitleLabel.text = @"已复制到剪贴板";
}

- (void)volumeUpChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureVolumeUp", @(sender.isOn)); }
- (void)volumeDownChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureVolumeDown", @(sender.isOn)); }
- (void)threeFingerChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureThreeFinger", @(sender.isOn)); }
- (void)shakeChanged:(UISwitch *)sender { WCConfigSetObject(@"gestureShake", @(sender.isOn)); }

@end

#pragma mark - Frame settings page

@implementation WCFrameSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"长截图套壳";

    UIStackView *mockCard = [self addCard];
    self.mockupRow = [self rowWithSymbol:@"iphone"
                                   title:@"真机套壳"
                                subtitle:@" "
                               accessory:nil
                                 chevron:YES];
    [self.mockupRow addTarget:self action:@selector(mockupTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:self.mockupRow];

    WCRowControl *importRow = [self rowWithSymbol:@"square.and.arrow.down.on.square"
                                            title:@"导入套壳素材包"
                                         subtitle:@"选择素材包 zip（204 款真机套壳）"
                                        accessory:nil
                                          chevron:YES];
    [importRow addTarget:self action:@selector(importTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:importRow];

    UIStackView *styleCard = [self addCard];
    [styleCard addArrangedSubview:[self captionView:@"风格模板"]];

    NSArray<NSString *> *templateIcons = @[ @"nosign", @"rectangle.portrait", @"bolt.fill", @"doc.text" ];
    NSMutableArray<WCRowControl *> *rows = [NSMutableArray array];
    NSMutableArray<UIImageView *> *checks = [NSMutableArray array];
    for (NSInteger index = 0; index < SSFrameTemplateCount; index++) {
        UIImage *checkImage = [UIImage systemImageNamed:@"checkmark.circle.fill"
                                       withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightMedium]];
        UIImageView *check = [[UIImageView alloc] initWithImage:checkImage];
        check.tintColor = UIColor.systemBlueColor;
        check.contentMode = UIViewContentModeScaleAspectFit;
        NSString *symbol = index < (NSInteger)templateIcons.count ? templateIcons[(NSUInteger)index] : @"nosign";
        WCRowControl *row = [self rowWithSymbol:symbol
                                          title:SSFrameTemplateName(index)
                                       subtitle:nil
                                      accessory:check
                                        chevron:NO];
        row.tag = index;
        [row addTarget:self action:@selector(templateTapped:) forControlEvents:UIControlEventTouchUpInside];
        [styleCard addArrangedSubview:row];
        [rows addObject:row];
        [checks addObject:check];
    }
    self.templateRows = rows;
    self.templateChecks = checks;

    [self.stack addArrangedSubview:[self hintView:@"真机套壳为 204 款素材（iPhone / iPad / Apple Watch），需导入素材包后可选。长图按屏幕宽度缩放并纵向补长机身，不裁切内容。"]];
    [self reloadState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadState];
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

#pragma mark - About page

@implementation WCAboutController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"关于";

    [self.stack addArrangedSubview:[self makeHeaderView]];

    UIStackView *infoCard = [self addCard];
    WCRowControl *resetRow = [self rowWithSymbol:@"arrow.counterclockwise"
                                            title:@"恢复默认设置"
                                         subtitle:@"重置全部参数为初始值"
                                        accessory:nil
                                          chevron:YES];
    [resetRow addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [infoCard addArrangedSubview:resetRow];

    [self.stack addArrangedSubview:[self hintView:[NSString stringWithFormat:@"%@ %@ · 作者 Ntonia\n仅用于证书签名注入微信，不依赖越狱环境。", WCWeChatDisplayName, WCWeChatVersionString]]];
    [self.stack addArrangedSubview:[self hintView:@"设置即时生效，无需重开微信。"]];
}

- (void)resetTapped {
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"恢复默认设置"
                                                                     message:@"全部设置会恢复初始值，是否继续？"
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [weakSelf resetSettings];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)resetSettings {
    WCConfigResetAll();
    UIAlertController *done = [UIAlertController alertControllerWithTitle:@"已恢复默认设置"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf.navigationController popToRootViewControllerAnimated:YES];
    }]];
    [self presentViewController:done animated:YES completion:nil];
}

@end
