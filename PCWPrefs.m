#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#import "PCWConfig.h"
#import "SSMockupPicker.h"
#import "SSFrameRenderer.h"

// ---------------------------------------------------------------------------
// Design tokens. Every size / spacing / radius below is one of a small set of
// values, so odd values get snapped to the nearest scale step instead of being
// invented per view.
// ---------------------------------------------------------------------------
static const CGFloat kPCWSpace4  = 4.0;
static const CGFloat kPCWSpace8  = 8.0;
static const CGFloat kPCWSpace12 = 12.0;
static const CGFloat kPCWSpace24 = 24.0;

static const CGFloat kPCWSize16   = 16.0;   // inline small icon
static const CGFloat kPCWSize32   = 26.0;   // row icon container
static const CGFloat kPCWSize40   = 40.0;   // slider hit container
static const CGFloat kPCWHeroSize = 56.0;   // header icon (2 × 40)

static const CGFloat kPCWCardGap    = 14.0; // 3 × 8
static const CGFloat kPCWCardPad    = 8.0;
static const CGFloat kPCWRowHeight  = 48.0; // 7 × 8
static const CGFloat kPCWRowPadX    = 16.0;
static const CGFloat kPCWIconGap    = 12.0; // icon ↔ text

static const CGFloat kPCWRadiusCard  = 18.0;
static const CGFloat kPCWRadiusInner = 16.0; // max(0, 24 - 8)
static const CGFloat kPCWRadiusIcon  = 8.0;  // max(0, 16 - 8)
static const CGFloat kPCWRadiusPill  = 12.0;

static NSString * const kPCWLegacyIconDirectory = @"/var/mobile/Library/Preferences/PicsewCC";
static const char kPCWIconChangedNotification[] = "com.ntonia.scrollshotcc.iconchanged";

static NSString *PCWCurrentDylibPath(void) {
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (dladdr((const void *)&PCWCurrentDylibPath, &info) == 0 || !info.dli_fname) return nil;
    return [NSString stringWithUTF8String:info.dli_fname];
}

static NSString *PCWResolveModuleBundlePath(void) {
    Class moduleClass = NSClassFromString(@"PicsewCC");
    if (moduleClass) {
        NSString *path = [NSBundle bundleForClass:moduleClass].bundlePath;
        if (path.length) return path;
    }
    NSString *dylib = PCWCurrentDylibPath();
    NSRange jbrootRange = dylib ? [dylib rangeOfString:@".jbroot-"] : NSMakeRange(NSNotFound, 0);
    if (jbrootRange.location != NSNotFound) {
        NSString *root = [dylib substringToIndex:jbrootRange.location];
        NSString *candidate = [root stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    NSArray<NSString *> *parents = @[ @"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application" ];
    for (NSString *parent in parents) {
        NSArray<NSString *> *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:parent error:nil];
        for (NSString *entry in [entries sortedArrayUsingSelector:@selector(compare:)]) {
            if (![entry hasPrefix:@".jbroot-"]) continue;
            NSString *candidate = [parent stringByAppendingPathComponent:entry];
            candidate = [candidate stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
        }
    }
    NSArray<NSString *> *fallbacks = @[
        @"/var/jb/Library/ControlCenter/Bundles/PicsewCC.bundle",
        @"/Library/ControlCenter/Bundles/PicsewCC.bundle"
    ];
    for (NSString *candidate in fallbacks) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    return nil;
}

static NSString *PCWResolveIconDirectory(void) {
    NSString *bundle = PCWResolveModuleBundlePath();
    if (bundle.length) return [bundle stringByAppendingPathComponent:@"CustomIcons"];
    return kPCWLegacyIconDirectory;
}

static void PCWPostIconChanged(void) { notify_post(kPCWIconChangedNotification); }

static NSBundle *PCWPrefsBundle(void) {
    Class cls = NSClassFromString(@"PCWSettingsController");
    return cls ? [NSBundle bundleForClass:cls] : [NSBundle mainBundle];
}

#pragma mark - Row control

@interface PCWRowControl : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *accessoryView;
@end

@implementation PCWRowControl
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
}
@end

@interface PCWPillLabel : UILabel
@end

@implementation PCWPillLabel
- (void)drawTextInRect:(CGRect)rect {
    UIEdgeInsets insets = UIEdgeInsetsMake(kPCWSpace4, kPCWSpace8, kPCWSpace4, kPCWSpace8);
    [super drawTextInRect:UIEdgeInsetsInsetRect(rect, insets)];
}
- (CGSize)intrinsicContentSize {
    CGSize size = [super intrinsicContentSize];
    return CGSizeMake(size.width + kPCWSpace8 * 2, size.height + kPCWSpace4 * 2);
}
@end

#pragma mark - Base settings controller

// PSViewController lives in Preferences.framework (not UIKit). Declaring the
// class here keeps the superclass reference bound by dyld flat lookup.
@interface PSViewController : UIViewController
@end

@interface PCWBaseController : PSViewController
@property (nonatomic, strong) CAGradientLayer *backgroundGradient;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@end

@implementation PCWBaseController

// PreferenceLoader / Preferences calls these after instantiating the class.
- (void)setSpecifier:(id)specifier {}
- (void)setParentController:(id)parentController {}
- (void)setRootController:(id)rootController {}
- (void)setPreferenceValue:(id)value specifier:(id)specifier {}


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
    self.stack.spacing = kPCWCardGap;
    [self.scrollView addSubview:self.stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:kPCWSpace24],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-kPCWSpace24],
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

- (UIImage *)prefsImageNamed:(NSString *)name {
    NSBundle *bundle = PCWPrefsBundle();
    NSString *path = [bundle pathForResource:name ofType:@"png"];
    return path ? [UIImage imageWithContentsOfFile:path] : nil;
}

- (PCWPillLabel *)valuePillWithText:(NSString *)text {
    PCWPillLabel *pill = [PCWPillLabel new];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.text = text;
    pill.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    pill.textColor = UIColor.systemBlueColor;
    pill.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.14];
    pill.layer.cornerRadius = kPCWRadiusPill;
    pill.layer.masksToBounds = YES;
    [pill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [pill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return pill;
}

- (UIStackView *)addCard {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = kPCWRadiusCard;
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
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:kPCWCardPad],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-kPCWCardPad],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:kPCWCardPad],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-kPCWCardPad]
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
    return [self insetView:label horizontal:kPCWRowPadX vertical:kPCWSpace8];
}

- (UIView *)hintView:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    return [self insetView:label horizontal:kPCWRowPadX vertical:kPCWSpace8];
}

- (PCWRowControl *)rowWithIcon:(NSString *)iconName
                         title:(NSString *)title
                      subtitle:(NSString *)subtitle
                     accessory:(UIView *)accessory
                       chevron:(BOOL)chevron {
    PCWRowControl *row = [PCWRowControl new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.layer.cornerRadius = kPCWRadiusInner;
    row.layer.cornerCurve = kCACornerCurveContinuous;
    row.layer.masksToBounds = YES;
    [row.heightAnchor constraintEqualToConstant:kPCWRowHeight].active = YES;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[self prefsImageNamed:iconName]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.layer.cornerRadius = kPCWRadiusIcon;
    icon.layer.cornerCurve = kCACornerCurveContinuous;
    icon.layer.masksToBounds = YES;
    [row addSubview:icon];

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.numberOfLines = 1;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [row addSubview:titleLabel];

    // Right side: [accessory] [chevron]; both vertically centered on the row.
    UIView *chevronView = nil;
    if (chevron) {
        UIImage *chevImage = [UIImage systemImageNamed:@"chevron.right"
                                   withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold]];
        chevronView = [[UIImageView alloc] initWithImage:chevImage];
        chevronView.translatesAutoresizingMaskIntoConstraints = NO;
        chevronView.tintColor = UIColor.tertiaryLabelColor;
        chevronView.contentMode = UIViewContentModeScaleAspectFit;
        [chevronView.widthAnchor constraintEqualToConstant:kPCWSize16].active = YES;
        [row addSubview:chevronView];
        [NSLayoutConstraint activateConstraints:@[
            [chevronView.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-kPCWRowPadX],
            [chevronView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
    }
    if (accessory) {
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [accessory setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [accessory setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [row addSubview:accessory];
        if (chevronView) {
            [NSLayoutConstraint activateConstraints:@[
                [accessory.trailingAnchor constraintEqualToAnchor:chevronView.leadingAnchor constant:-kPCWSpace8],
                [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
        } else {
            [NSLayoutConstraint activateConstraints:@[
                [accessory.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-kPCWRowPadX],
                [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
        }
    }
    NSLayoutXAxisAnchor *rightAnchor = chevronView ? chevronView.leadingAnchor : (accessory ? accessory.leadingAnchor : row.trailingAnchor);
    CGFloat rightConstant = -((chevronView || accessory) ? kPCWSpace8 : kPCWRowPadX);

    BOOL hasSubtitle = subtitle != nil;
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:kPCWRowPadX],
        [icon.widthAnchor constraintEqualToConstant:kPCWSize32],
        [icon.heightAnchor constraintEqualToConstant:kPCWSize32],
        [titleLabel.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:kPCWIconGap],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightAnchor constant:rightConstant]
    ]];

    UILabel *subtitleLabel = nil;
    if (hasSubtitle) {
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor].active = YES;
        [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:kPCWSpace8].active = YES;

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
            [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:kPCWSpace4]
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

- (UIStackView *)makeHeaderView {
    UIImage *image = [self prefsImageNamed:@"HeaderIcon"];

    UIImageView *iconView = [[UIImageView alloc] initWithImage:image];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [iconView.widthAnchor constraintEqualToConstant:kPCWHeroSize].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:kPCWHeroSize].active = YES;

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"滚动长截图";
    titleLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;

    UILabel *authorLabel = [UILabel new];
    authorLabel.text = @"作者：Ntonia";
    authorLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    authorLabel.textColor = UIColor.secondaryLabelColor;

    NSBundle *bundle = PCWPrefsBundle();
    NSString *version = bundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.0";
    PCWPillLabel *versionPill = [self valuePillWithText:[NSString stringWithFormat:@"v%@", version]];

    UIStackView *meta = [[UIStackView alloc] initWithArrangedSubviews:@[ authorLabel, versionPill ]];
    meta.translatesAutoresizingMaskIntoConstraints = NO;
    meta.axis = UILayoutConstraintAxisHorizontal;
    meta.alignment = UIStackViewAlignmentCenter;
    meta.spacing = kPCWSpace8;

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[ iconView, titleLabel, meta ]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.axis = UILayoutConstraintAxisVertical;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = kPCWSpace8;
    [header setCustomSpacing:kPCWSpace4 afterView:titleLabel];
    return header;
}

@end

#pragma mark - Main settings page

@interface PCWFrameSettingsController : PCWBaseController
@property (nonatomic, strong) PCWRowControl *mockupRow;
@property (nonatomic, copy) NSArray<PCWRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UIImageView *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@end

@interface PCWIconSettingsController : PCWBaseController
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) PCWPillLabel *valuePill;
@end

@interface PCWAboutController : PCWBaseController
@end




@interface PCWURLController : PCWBaseController <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *urlField;
@property (nonatomic, strong) PCWPillLabel *stateLabel;
@end

@interface PCWGestureSettingsController : PCWBaseController
@property (nonatomic, strong) PCWRowControl *urlRow;
@end

@interface PCWSettingsController : PCWBaseController
@property (nonatomic, strong) UISwitch *pasteboardSwitch;
@property (nonatomic, strong) PCWRowControl *frameRow;
@property (nonatomic, strong) PCWRowControl *iconRow;
@property (nonatomic, strong) PCWRowControl *gestureRow;
@end

@implementation PCWSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"滚动长截图";

    [self.stack addArrangedSubview:[self makeHeaderView]];

    // Top card: primary switch.
    UIStackView *switchCard = [self addCard];
    self.pasteboardSwitch = [UISwitch new];
    self.pasteboardSwitch.onTintColor = UIColor.systemGreenColor;
    [self.pasteboardSwitch addTarget:self action:@selector(pasteboardChanged:) forControlEvents:UIControlEventValueChanged];
    PCWRowControl *pasteRow = [self rowWithIcon:@"ps_clipboard"
                                          title:@"进入键盘粘贴板"
                                       subtitle:@"保存成功后复制到系统剪贴板"
                                      accessory:self.pasteboardSwitch
                                        chevron:NO];
    [switchCard addArrangedSubview:pasteRow];

    // Feature card: three navigable rows.
    UIStackView *featureCard = [self addCard];

    self.iconRow = [self rowWithIcon:@"ps_widget"
                               title:@"口味调节"
                            subtitle:@" "
                           accessory:nil
                             chevron:YES];
    [self.iconRow addTarget:self action:@selector(openIcon) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.iconRow];

    self.gestureRow = [self rowWithIcon:@"ps_hud"
                                  title:@"触发模式"
                               subtitle:@"URL 链接 + 按键手势"
                              accessory:nil
                                chevron:YES];
    [self.gestureRow addTarget:self action:@selector(openGesture) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.gestureRow];

    self.frameRow = [self rowWithIcon:@"ps_layers"
                                title:@"长截图套壳"
                             subtitle:@" "
                            accessory:nil
                              chevron:YES];
    [self.frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.frameRow];


}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUI];
    PCWPostIconChanged();
}

- (void)reloadUI {
    self.pasteboardSwitch.on = PCWConfigInteger(@"copyToPasteboard", 1) != 0;

    NSString *mockup = PCWConfigString(@"frameMockup", @"");
    if (mockup.length && SSMockupPackInstalled()) {
        NSString *display = nil;
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) { display = SSMockupDisplayName(item); break; }
        }
        self.frameRow.subtitleLabel.text = display.length ? [NSString stringWithFormat:@"真机套壳：%@", display] : @"真机套壳";
    } else if (mockup.length && !SSMockupPackInstalled()) {
        self.frameRow.subtitleLabel.text = @"真机套壳（未安装素材包）";
    } else {
        NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
        if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
        self.frameRow.subtitleLabel.text = [NSString stringWithFormat:@"风格模板：%@%@", SSFrameTemplateName(template), SSMockupPackInstalled() ? @"" : @" · 未安装素材包"];
    }

    NSString *customURL = PCWConfigString(@"customURL", @"ntonia://cjt");
    if (customURL.length == 0) {
        customURL = @"ntonia://cjt";
        PCWConfigSetObject(@"customURL", customURL);
    }
    CGFloat iconSize = fmax(8.0, fmin(48.0, PCWConfigDouble(@"iconSize", 24.0)));
    NSArray<NSString *> *hapticNames = @[@"关闭", @"轻", @"中", @"强", @"原版"];
    NSInteger hapticLevel = MAX(0, MIN(4, PCWConfigInteger(@"hapticLevel", 1)));
    self.iconRow.subtitleLabel.text = [NSString stringWithFormat:@"震动%@ · 按键外观 · 图标 %.0f pt", hapticNames[(NSUInteger)hapticLevel], iconSize];

    NSMutableArray<NSString *> *gestures = [NSMutableArray array];
    if (PCWConfigInteger(@"gestureVolumeUp", 0)) [gestures addObject:@"音量+双击"];
    if (PCWConfigInteger(@"gestureVolumeDown", 0)) [gestures addObject:@"音量-双击"];
    if (PCWConfigInteger(@"gestureLockLongPress", 0)) {
        CGFloat lockDuration = fmax(0.5, fmin(2.0, PCWConfigDouble(@"gestureLockDuration", 0.8)));
        [gestures addObject:[NSString stringWithFormat:@"锁屏长按 %.1fs", lockDuration]];
    }
    NSString *triggerSummary = gestures.count ? [gestures componentsJoinedByString:@" · "] : @"按键手势默认关闭";
    self.gestureRow.subtitleLabel.text = [NSString stringWithFormat:@"%@ · %@", customURL, triggerSummary];
}

- (void)pasteboardChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"copyToPasteboard", @(sender.isOn));
}

- (void)openFrame { [self.navigationController pushViewController:[PCWFrameSettingsController new] animated:YES]; }
- (void)openGesture { [self.navigationController pushViewController:[PCWGestureSettingsController new] animated:YES]; }
- (void)openURLPage { [self.navigationController pushViewController:[PCWURLController new] animated:YES]; }
- (void)openIcon { [self.navigationController pushViewController:[PCWIconSettingsController new] animated:YES]; }

@end

#pragma mark - Gesture settings page

@implementation PCWGestureSettingsController {
    UISwitch *_volumeUpSwitch;
    UISwitch *_volumeDownSwitch;
    UISwitch *_lockSwitch;
    UISlider *_durationSlider;
    PCWPillLabel *_durationPill;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"触发模式";

    UIStackView *urlCard = [self addCard];
    [urlCard addArrangedSubview:[self captionView:@"链接触发"]];
    self.urlRow = [self rowWithIcon:@"ps_url"
                               title:@"URL 链接触发"
                            subtitle:@"ntonia://cjt · 点击自定义"
                           accessory:nil
                             chevron:YES];
    [self.urlRow addTarget:self action:@selector(openURLPage) forControlEvents:UIControlEventTouchUpInside];
    [urlCard addArrangedSubview:self.urlRow];

    UIStackView *switchCard = [self addCard];
    [switchCard addArrangedSubview:[self captionView:@"按键手势"]];

    _volumeUpSwitch = [UISwitch new];
    _volumeUpSwitch.onTintColor = UIColor.systemGreenColor;
    [_volumeUpSwitch addTarget:self action:@selector(volumeUpChanged:) forControlEvents:UIControlEventValueChanged];
    [_volumeUpSwitch setOn:PCWConfigInteger(@"gestureVolumeUp", 0) != 0 animated:NO];
    [_volumeUpSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_volumeUpSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_volumeUpSwitch.widthAnchor constraintEqualToConstant:51.0].active = YES;
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_hud"
                                               title:@"双击音量 +"
                                            subtitle:@"连按两下音量加键开始长截图"
                                           accessory:_volumeUpSwitch
                                             chevron:NO]];

    _volumeDownSwitch = [UISwitch new];
    _volumeDownSwitch.onTintColor = UIColor.systemGreenColor;
    [_volumeDownSwitch addTarget:self action:@selector(volumeDownChanged:) forControlEvents:UIControlEventValueChanged];
    [_volumeDownSwitch setOn:PCWConfigInteger(@"gestureVolumeDown", 0) != 0 animated:NO];
    [_volumeDownSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_volumeDownSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_volumeDownSwitch.widthAnchor constraintEqualToConstant:51.0].active = YES;
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_hud"
                                               title:@"双击音量 −"
                                            subtitle:@"连按两下音量减键开始长截图"
                                           accessory:_volumeDownSwitch
                                             chevron:NO]];

    _lockSwitch = [UISwitch new];
    _lockSwitch.onTintColor = UIColor.systemGreenColor;
    [_lockSwitch addTarget:self action:@selector(lockChanged:) forControlEvents:UIControlEventValueChanged];
    [_lockSwitch setOn:PCWConfigInteger(@"gestureLockLongPress", 0) != 0 animated:NO];
    [_lockSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_lockSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_lockSwitch.widthAnchor constraintEqualToConstant:51.0].active = YES;
    [switchCard addArrangedSubview:[self rowWithIcon:@"ps_clock"
                                               title:@"长按锁屏键"
                                            subtitle:@"按住侧边/电源键达到设定时长开始长截图"
                                           accessory:_lockSwitch
                                             chevron:NO]];

    _durationPill = [self valuePillWithText:@"0.8 s"];
    _durationSlider = [UISlider new];
    _durationSlider.minimumValue = 0.3f;
    _durationSlider.maximumValue = 2.0f;
    _durationSlider.continuous = YES;
    _durationSlider.translatesAutoresizingMaskIntoConstraints = NO;
    [_durationSlider addTarget:self action:@selector(durationChanged:) forControlEvents:UIControlEventValueChanged];
    UILabel *durationLabel = [UILabel new];
    durationLabel.translatesAutoresizingMaskIntoConstraints = NO;
    durationLabel.text = @"长按时长";
    durationLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    durationLabel.textColor = UIColor.labelColor;
    [durationLabel.widthAnchor constraintEqualToConstant:78.0].active = YES;
    UIStackView *durationRow = [[UIStackView alloc] initWithArrangedSubviews:@[durationLabel, _durationSlider, _durationPill]];
    durationRow.translatesAutoresizingMaskIntoConstraints = NO;
    durationRow.axis = UILayoutConstraintAxisHorizontal;
    durationRow.alignment = UIStackViewAlignmentCenter;
    durationRow.spacing = 10.0;
    [durationRow.heightAnchor constraintEqualToConstant:44.0].active = YES;
    [switchCard addArrangedSubview:[self insetView:durationRow horizontal:kPCWRowPadX vertical:0]];

    [self reloadDuration];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *url = PCWConfigString(@"customURL", @"ntonia://cjt");
    if (url.length == 0) url = @"ntonia://cjt";
    self.urlRow.subtitleLabel.text = [NSString stringWithFormat:@"%@ · 点击自定义", url];
}

- (void)openURLPage { [self.navigationController pushViewController:[PCWURLController new] animated:YES]; }

- (void)volumeUpChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"gestureVolumeUp", @(sender.isOn));
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PCWGestureSettingsChanged" object:nil];
}

- (void)volumeDownChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"gestureVolumeDown", @(sender.isOn));
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PCWGestureSettingsChanged" object:nil];
}

- (void)lockChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"gestureLockLongPress", @(sender.isOn));
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PCWGestureSettingsChanged" object:nil];
}

- (void)reloadDuration {
    CGFloat duration = fmax(0.3, fmin(2.0, PCWConfigDouble(@"gestureLockDuration", 0.8)));
    _durationSlider.value = (float)duration;
    _durationPill.text = [NSString stringWithFormat:@"%.1f s", duration];
}

- (void)durationChanged:(UISlider *)slider {
    float v = roundf(slider.value * 10.0f) / 10.0f;
    slider.value = v;
    _durationPill.text = [NSString stringWithFormat:@"%.1f s", v];
    PCWConfigSetObject(@"gestureLockDuration", @(round(v * 100.0) / 100.0));
}

@end

#pragma mark - Frame template page


@implementation PCWFrameSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"长截图套壳";

    UIStackView *mockCard = [self addCard];
    self.mockupRow = [self rowWithIcon:@"ps_layers"
                                  title:@"真机套壳"
                               subtitle:@" "
                              accessory:nil
                                chevron:YES];
    [self.mockupRow addTarget:self action:@selector(mockupTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:self.mockupRow];

    UIStackView *styleCard = [self addCard];
    [styleCard addArrangedSubview:[self captionView:@"风格模板"]];

    NSArray<NSString *> *templateIcons = @[ @"ps_tpl_none", @"ps_tpl_card", @"ps_tpl_neon", @"ps_tpl_paper" ];
    NSMutableArray<PCWRowControl *> *rows = [NSMutableArray array];
    NSMutableArray<UIImageView *> *checks = [NSMutableArray array];
    for (NSInteger index = 0; index < SSFrameTemplateCount; index++) {
        UIImage *checkImage = [UIImage systemImageNamed:@"checkmark.circle.fill"
                                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightMedium]];
        UIImageView *check = [[UIImageView alloc] initWithImage:checkImage];
        check.tintColor = UIColor.systemBlueColor;
        check.contentMode = UIViewContentModeScaleAspectFit;
        NSString *iconName = index < (NSInteger)templateIcons.count ? templateIcons[(NSUInteger)index] : @"ps_layers";
        PCWRowControl *row = [self rowWithIcon:iconName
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

    [self.stack addArrangedSubview:[self hintView:@"真机套壳为 Picsew 原版素材（204 款，iPhone / iPad / Apple Watch）。长图按屏幕宽度缩放并纵向补长机身，不裁切内容。"]];

    [self reloadState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadState];
}

- (void)reloadState {
    NSString *mockup = PCWConfigString(@"frameMockup", @"");
    NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    BOOL pack = SSMockupPackInstalled();
    if (!pack) mockup = @"";
    self.selectedTemplate = mockup.length ? -1 : template;

    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != self.selectedTemplate);
    }

    if (!pack) {
        self.mockupRow.subtitleLabel.text = @"未安装素材包（点击查看安装说明）";
        return;
    }
    NSString *title = @"未选择（点击选择机型）";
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

- (void)templateTapped:(PCWRowControl *)sender {
    NSInteger template = sender.tag;
    if (template < 0 || template >= SSFrameTemplateCount) return;
    self.selectedTemplate = template;
    PCWConfigSetObject(@"frameTemplate", @(template));
    PCWConfigSetObject(@"frameMockup", @"");
    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != template);
    }
    self.mockupRow.subtitleLabel.text = @"未选择（点击选择机型）";
}

- (void)mockupTapped {
    if (!SSMockupPackInstalled()) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未安装套壳素材包"
                                                                         message:@"请在「设置 → 滚动长截图 → 长截图套壳」安装「滚动长截图套壳素材包」deb（rootless / roothide 对应版本）。安装后返回本页即可选择 204 款真机套壳。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    SSMockupPickerController *picker = [SSMockupPickerController new];
    [self.navigationController pushViewController:picker animated:YES];
}

@end

#pragma mark - 口味调节 page

@implementation PCWIconSettingsController {
    UISegmentedControl *_hapticSeg;
    UISegmentedControl *_targetSeg;      // 0 全部 1 复制 2 保存 3 删除
    UIButton *_previewCopy, *_previewSave, *_previewDelete;
    UIColorWell *_bgWell, *_textWell, *_iconWell;
    PCWPillLabel *_bgHexPill, *_textHexPill, *_iconHexPill;
    UISlider *_radiusSlider, *_alphaSlider, *_iconSizeSlider, *_textSizeSlider;
    UISlider *_cornerSlider;
    PCWPillLabel *_cornerPill;
    UISegmentedControl *_layoutSeg;
    UISegmentedControl *_displaySeg;
    UISwitch *_customSwitch, *_buttonCustomSwitch;
    UISlider *_previewSizeSlider, *_buttonSizeSlider;
    PCWPillLabel *_previewSizePill, *_buttonSizePill;
    PCWPillLabel *_radiusPill, *_alphaPill, *_iconSizePill, *_textSizePill;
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

- (UIButton *)previewButton:(NSString *)title symbol:(NSString *)symbol kind:(NSString *)kind {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.heightAnchor constraintEqualToConstant:34.0].active = YES;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.28;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    button.tag = [@[@"copy", @"save", @"delete"] indexOfObject:kind];
    [self stylePreviewButton:button title:title symbol:symbol kind:kind];
    return button;
}

- (void)stylePreviewButton:(UIButton *)button title:(NSString *)title symbol:(NSString *)symbol kind:(NSString *)kind {
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    NSInteger displayMode = PCWConfigInteger(@"btnDisplayMode", 0);
    config.title = displayMode == 1 ? nil : title;
    config.image = displayMode == 2 ? nil : PCWButtonIcon(kind, (displayMode == 1 ? 20.0 : 13.0) * PCWButtonIconScale());
    UIColor *iconTint = PCWButtonIconColor(kind);
    config.imageColorTransformer = ^UIColor *(UIColor *incoming) { return iconTint; };
    config.imagePadding = 2.5;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4.0, 2.0, 4.0, 2.0);
    config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    config.baseBackgroundColor = [PCWButtonBackgroundColor(kind) colorWithAlphaComponent:PCWButtonBackgroundAlpha(kind)];
    config.baseForegroundColor = PCWButtonTextColor(kind);
    UIBackgroundConfiguration *bg = config.background;
    bg.cornerRadius = PCWButtonCornerRadius(kind);
    config.background = bg;
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey,id> *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [UIFont systemFontOfSize:10.5 * PCWButtonTextScale() weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration = config;
}

- (void)refreshPreview {
    [self stylePreviewButton:_previewCopy title:@"复制" symbol:@"doc.on.doc" kind:@"copy"];
    [self stylePreviewButton:_previewSave title:@"保存" symbol:@"square.and.arrow.down" kind:@"save"];
    [self stylePreviewButton:_previewDelete title:@"删除" symbol:@"trash" kind:@"delete"];
    NSString *kind = [self representativeKind];
    _bgWell.selectedColor = PCWButtonBackgroundColor(kind);
    _textWell.selectedColor = PCWButtonTextColor(kind);
    _iconWell.selectedColor = PCWButtonIconColor(kind);
    _iconHexPill.text = PCWHexFromColor(PCWButtonIconColor(kind));
    _iconSizeSlider.value = (float)(PCWButtonIconScale() * 100.0);
    _iconSizePill.text = [NSString stringWithFormat:@"%.0f%%", PCWButtonIconScale() * 100.0];
    _textSizeSlider.value = (float)(PCWButtonTextScale() * 100.0);
    _textSizePill.text = [NSString stringWithFormat:@"%.0f%%", PCWButtonTextScale() * 100.0];
    _bgHexPill.text = PCWHexFromColor(PCWButtonBackgroundColor(kind));
    _textHexPill.text = PCWHexFromColor(PCWButtonTextColor(kind));
    CGFloat radius = PCWButtonCornerRadius(kind);
    CGFloat alpha = PCWButtonBackgroundAlpha(kind);
    _radiusSlider.value = (float)radius;
    _radiusPill.text = [NSString stringWithFormat:@"%.0f pt", radius];
    _alphaSlider.value = (float)(alpha * 100.0);
    _alphaPill.text = [NSString stringWithFormat:@"%.0f%%", alpha * 100.0];
}

- (UIView *)previewCard {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = kPCWRadiusCard;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.masksToBounds = YES;
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[(id)[UIColor colorWithRed:0.16 green:0.35 blue:0.55 alpha:1].CGColor,
                        (id)[UIColor colorWithRed:0.45 green:0.25 blue:0.55 alpha:1].CGColor,
                        (id)[UIColor colorWithRed:0.85 green:0.45 blue:0.35 alpha:1].CGColor];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [card.layer insertSublayer:gradient atIndex:0];
    // Keep gradient sized via a layout hook on the card itself.
    card.tag = 7701;
    objc_setAssociatedObject(card, "pcwGradient", gradient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UILabel *caption = [UILabel new];
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    caption.text = @"实时预览 · 与监控窗按键一致";
    caption.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    caption.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.85];

    _previewCopy = [self previewButton:@"复制" symbol:@"doc.on.doc" kind:@"copy"];
    _previewSave = [self previewButton:@"保存" symbol:@"square.and.arrow.down" kind:@"save"];
    _previewDelete = [self previewButton:@"删除" symbol:@"trash" kind:@"delete"];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_previewCopy, _previewSave, _previewDelete]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 5.0;

    [card addSubview:caption];
    [card addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [caption.topAnchor constraintEqualToAnchor:card.topAnchor constant:14.0],
        [caption.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [row.topAnchor constraintEqualToAnchor:caption.bottomAnchor constant:12.0],
        [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16.0],
    ]];
    return card;
}

- (UIView *)sliderRow:(NSString *)title slider:(UISlider *)slider pill:(PCWPillLabel *)pill {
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
    return [self insetView:row horizontal:kPCWRowPadX vertical:0];
}
- (UISegmentedControl *)segmentedWithItems:(NSArray<NSString *> *)items action:(SEL)action {
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:items];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    [seg.heightAnchor constraintEqualToConstant:32.0].active = YES;
    [seg addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return seg;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"口味调节";

    [self.stack addArrangedSubview:[self previewCard]];

    // 震动强度
    UIStackView *hapticCard = [self addCard];
    [hapticCard addArrangedSubview:[self captionView:@"震动强度"]];
    _hapticSeg = [self segmentedWithItems:@[@"关闭", @"轻", @"中", @"强", @"原版"] action:@selector(hapticChanged:)];
    [hapticCard addArrangedSubview:[self insetView:_hapticSeg horizontal:kPCWRowPadX vertical:kPCWSpace8]];
    [hapticCard addArrangedSubview:[self captionView:@"按键显示方式"]];
    _displaySeg = [self segmentedWithItems:@[@"文字+logo", @"纯logo", @"单文字"] action:@selector(displayChanged:)];
    _displaySeg.selectedSegmentIndex = PCWConfigInteger(@"btnDisplayMode", 0);
    [hapticCard addArrangedSubview:[self insetView:_displaySeg horizontal:kPCWRowPadX vertical:kPCWSpace8]];

    // 监控窗位置与按键排列
    UIStackView *positionCard = [self addCard];
    [positionCard addArrangedSubview:[self captionView:@"监控窗位置"]];
    _customSwitch = [UISwitch new];
    _customSwitch.onTintColor = UIColor.systemGreenColor;
    [_customSwitch addTarget:self action:@selector(customPositionChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self rowWithIcon:@"ps_widget" title:@"预览自定义位置" subtitle:@"开启后长按预览窗拖动" accessory:_customSwitch chevron:NO]];
    _previewSizePill = [self valuePillWithText:@"100%"];
    _previewSizeSlider = [UISlider new];
    _previewSizeSlider.minimumValue = 60.0f; _previewSizeSlider.maximumValue = 120.0f; _previewSizeSlider.continuous = YES;
    [_previewSizeSlider addTarget:self action:@selector(previewSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self sliderRow:@"预览大小" slider:_previewSizeSlider pill:_previewSizePill]];
    _buttonCustomSwitch = [UISwitch new];
    _buttonCustomSwitch.onTintColor = UIColor.systemGreenColor;
    [_buttonCustomSwitch addTarget:self action:@selector(buttonCustomChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self rowWithIcon:@"ps_widget" title:@"按键自定义位置" subtitle:@"开启后长按任意按键拖动整组" accessory:_buttonCustomSwitch chevron:NO]];
    _buttonSizePill = [self valuePillWithText:@"100%"];
    _buttonSizeSlider = [UISlider new];
    _buttonSizeSlider.minimumValue = 60.0f; _buttonSizeSlider.maximumValue = 120.0f; _buttonSizeSlider.continuous = YES;
    [_buttonSizeSlider addTarget:self action:@selector(buttonSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [positionCard addArrangedSubview:[self sliderRow:@"按键大小" slider:_buttonSizeSlider pill:_buttonSizePill]];
    _layoutSeg = [self segmentedWithItems:@[@"按键横排", @"按键竖排"] action:@selector(layoutChanged:)];
    [positionCard addArrangedSubview:[self insetView:_layoutSeg horizontal:kPCWRowPadX vertical:kPCWSpace8]];

    // 套壳圆角（pt 自定义，默认 36，0 = 直角）
    UIStackView *cornerCard = [self addCard];
    [cornerCard addArrangedSubview:[self captionView:@"套壳"]];
    _cornerPill = [self valuePillWithText:@"36 pt"];
    _cornerSlider = [UISlider new];
    _cornerSlider.minimumValue = 0.0f;
    _cornerSlider.maximumValue = 80.0f;
    _cornerSlider.continuous = YES;
    [_cornerSlider addTarget:self action:@selector(cornerRadiusChanged:) forControlEvents:UIControlEventValueChanged];
    [cornerCard addArrangedSubview:[self sliderRow:@"套壳圆角" slider:_cornerSlider pill:_cornerPill]];

    // 按键外观
    UIStackView *buttonCard = [self addCard];
    [buttonCard addArrangedSubview:[self captionView:@"监控窗按键"]];
    _targetSeg = [self segmentedWithItems:@[@"全部", @"复制", @"保存", @"删除"] action:@selector(targetChanged:)];
    _targetSeg.selectedSegmentIndex = 0;
    [buttonCard addArrangedSubview:[self insetView:_targetSeg horizontal:kPCWRowPadX vertical:kPCWSpace8]];
    [buttonCard addArrangedSubview:[self hintView:@"选「全部」一次改三个键，选单个键只改它自己。"]];

    _bgWell = [UIColorWell new];
    _bgWell.supportsAlpha = NO;
    [_bgWell addTarget:self action:@selector(bgWellChanged:) forControlEvents:UIControlEventValueChanged];
    _bgHexPill = [self valuePillWithText:@"#1C1C1E"];
    UIStackView *bgAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_bgHexPill, _bgWell]];
    bgAccessory.axis = UILayoutConstraintAxisHorizontal;
    bgAccessory.alignment = UIStackViewAlignmentCenter;
    bgAccessory.spacing = 8.0;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"背景颜色" subtitle:nil accessory:bgAccessory chevron:NO]];

    _textWell = [UIColorWell new];
    _textWell.supportsAlpha = NO;
    [_textWell addTarget:self action:@selector(textWellChanged:) forControlEvents:UIControlEventValueChanged];
    _textHexPill = [self valuePillWithText:@"#FFFFFF"];
    UIStackView *textAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_textHexPill, _textWell]];
    textAccessory.axis = UILayoutConstraintAxisHorizontal;
    textAccessory.alignment = UIStackViewAlignmentCenter;
    textAccessory.spacing = 8.0;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"文字颜色" subtitle:nil accessory:textAccessory chevron:NO]];

    _iconWell = [UIColorWell new];
    _iconWell.supportsAlpha = NO;
    [_iconWell addTarget:self action:@selector(iconWellChanged:) forControlEvents:UIControlEventValueChanged];
    _iconHexPill = [self valuePillWithText:@"#FFFFFF"];
    UIStackView *iconAccessory = [[UIStackView alloc] initWithArrangedSubviews:@[_iconHexPill, _iconWell]];
    iconAccessory.axis = UILayoutConstraintAxisHorizontal;
    iconAccessory.alignment = UIStackViewAlignmentCenter;
    iconAccessory.spacing = 8.0;
    [buttonCard addArrangedSubview:[self rowWithIcon:@"ps_palette" title:@"图标颜色" subtitle:nil accessory:iconAccessory chevron:NO]];

    _iconSizePill = [self valuePillWithText:@"100%"];
    _iconSizeSlider = [UISlider new];
    _iconSizeSlider.minimumValue = 50.0f;
    _iconSizeSlider.maximumValue = 200.0f;
    _iconSizeSlider.continuous = YES;
    [_iconSizeSlider addTarget:self action:@selector(btnIconSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [buttonCard addArrangedSubview:[self sliderRow:@"图标大小" slider:_iconSizeSlider pill:_iconSizePill]];

    _textSizePill = [self valuePillWithText:@"100%"];
    _textSizeSlider = [UISlider new];
    _textSizeSlider.minimumValue = 50.0f;
    _textSizeSlider.maximumValue = 200.0f;
    _textSizeSlider.continuous = YES;
    [_textSizeSlider addTarget:self action:@selector(btnTextSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [buttonCard addArrangedSubview:[self sliderRow:@"文字大小" slider:_textSizeSlider pill:_textSizePill]];

    _radiusPill = [self valuePillWithText:@"12 pt"];
    _radiusSlider = [UISlider new];
    _radiusSlider.minimumValue = 0.0f;
    _radiusSlider.maximumValue = 17.0f;
    _radiusSlider.continuous = YES;
    [_radiusSlider addTarget:self action:@selector(radiusChanged:) forControlEvents:UIControlEventValueChanged];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景圆弧" slider:_radiusSlider pill:_radiusPill]];

    _alphaPill = [self valuePillWithText:@"100%"];
    _alphaSlider = [UISlider new];
    _alphaSlider.minimumValue = 0.0f;
    _alphaSlider.maximumValue = 100.0f;
    _alphaSlider.continuous = YES;
    [_alphaSlider addTarget:self action:@selector(alphaChanged:) forControlEvents:UIControlEventValueChanged];
    [buttonCard addArrangedSubview:[self sliderRow:@"背景不透明度" slider:_alphaSlider pill:_alphaPill]];
    [buttonCard addArrangedSubview:[self hintView:@"默认背景完全不透明，看得最清楚；想透出底下画面就往左拉。圆弧拉满是胶囊形，拉到 0 是直角。"]];

    // 模块图标（原功能并入口味调节）
    UIStackView *sizeCard = [self addCard];
    [sizeCard addArrangedSubview:[self captionView:@"模块图标"]];
    self.valuePill = [self valuePillWithText:@"24 pt"];
    self.slider = [UISlider new];
    self.slider.minimumValue = 8.0f;
    self.slider.maximumValue = 48.0f;
    self.slider.continuous = YES;
    [self.slider addTarget:self action:@selector(iconSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [sizeCard addArrangedSubview:[self sliderRow:@"模块图标大小" slider:self.slider pill:self.valuePill]];
    [sizeCard addArrangedSubview:[self hintView:@"控制中心模块图标的显示大小（8–48 pt），调整即时生效。"]];

    PCWRowControl *folderRow = [self rowWithIcon:@"ps_folder"
                                           title:@"图标素材目录"
                                        subtitle:@"用 Filza 打开 CustomIcons"
                                       accessory:nil
                                         chevron:YES];
    [folderRow addTarget:self action:@selector(openIconDirectory) forControlEvents:UIControlEventTouchUpInside];
    [sizeCard addArrangedSubview:folderRow];

    UIStackView *resetCard = [self addCard];
    PCWRowControl *resetRow = [self rowWithIcon:@"ps_refresh"
                                          title:@"恢复口味默认"
                                       subtitle:@"震动轻 · 深色不透明按键"
                                      accessory:nil
                                        chevron:YES];
    [resetRow addTarget:self action:@selector(resetTasteTapped) forControlEvents:UIControlEventTouchUpInside];
    [resetCard addArrangedSubview:resetRow];

    [self.stack addArrangedSubview:[self hintView:@"自定义图标素材：把透明的 Icon@3x.png（144×144）或 Icon@2x.png（96×96）放进图标素材目录，返回设置页即可生效。所有口味调整下次长截图立即生效，无需 Respring。"]];

    [self reloadUI];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    for (UIView *view in self.stack.arrangedSubviews) {
        CAGradientLayer *gradient = objc_getAssociatedObject(view, "pcwGradient");
        if (gradient) gradient.frame = view.bounds;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUI];
}

- (void)reloadUI {
    CGFloat size = fmax(8.0, fmin(48.0, PCWConfigDouble(@"iconSize", 24.0)));
    self.slider.value = (float)size;
    self.valuePill.text = [NSString stringWithFormat:@"%.0f pt", size];
    NSInteger level = PCWConfigInteger(@"hapticLevel", 1);
    _hapticSeg.selectedSegmentIndex = MAX(0, MIN(4, level));
    _customSwitch.on = PCWConfigInteger(@"monitorCustom", 0) != 0;
    _layoutSeg.selectedSegmentIndex = MAX(0, MIN(1, PCWConfigInteger(@"buttonLayout", 0)));
    CGFloat pScale = MAX(0.6, MIN(1.2, PCWConfigDouble(@"previewScale", 1.0)));
    _previewSizeSlider.value = (float)(pScale * 100.0);
    _previewSizePill.text = [NSString stringWithFormat:@"%.0f%%", pScale * 100.0];
    CGFloat bScale = MAX(0.6, MIN(1.2, PCWConfigDouble(@"buttonScale", 1.0)));
    _buttonSizeSlider.value = (float)(bScale * 100.0);
    _buttonSizePill.text = [NSString stringWithFormat:@"%.0f%%", bScale * 100.0];
    _buttonCustomSwitch.on = PCWConfigInteger(@"buttonCustom", 0) != 0;
    CGFloat cornerPt = PCWMockupCornerRadiusPt();
    _cornerSlider.value = (float)cornerPt;
    _cornerPill.text = [NSString stringWithFormat:@"%.0f pt", cornerPt];
    [self refreshPreview];
}

- (void)playHapticLevel:(NSInteger)level {
    if (level <= 0) return;
    if (level >= 4) { AudioServicesPlaySystemSound(4095); return; }
    UIImpactFeedbackStyle style = level == 1 ? UIImpactFeedbackStyleLight
                                : (level == 2 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleHeavy);
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [gen prepare];
    [gen impactOccurred];
}

- (void)hapticChanged:(UISegmentedControl *)seg {
    PCWConfigSetObject(@"hapticLevel", @(seg.selectedSegmentIndex));
    [self playHapticLevel:seg.selectedSegmentIndex];
}

- (void)targetChanged:(UISegmentedControl *)seg { [self refreshPreview]; }
- (void)customPositionChanged:(UISwitch *)sender { PCWConfigSetObject(@"monitorCustom", @(sender.isOn ? 1 : 0)); }
- (void)layoutChanged:(UISegmentedControl *)seg { PCWConfigSetObject(@"buttonLayout", @(seg.selectedSegmentIndex)); }
- (void)displayChanged:(UISegmentedControl *)seg { PCWConfigSetObject(@"btnDisplayMode", @(seg.selectedSegmentIndex)); [self refreshPreview]; }
- (void)previewSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    PCWConfigSetObject(@"previewScale", @(v / 100.0));
    _previewSizePill.text = [NSString stringWithFormat:@"%.0f%%", v];
}
- (void)buttonSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    PCWConfigSetObject(@"buttonScale", @(v / 100.0));
    _buttonSizePill.text = [NSString stringWithFormat:@"%.0f%%", v];
}
- (void)buttonCustomChanged:(UISwitch *)sender { PCWConfigSetObject(@"buttonCustom", @(sender.isOn ? 1 : 0)); }

- (void)applyBackgroundHex:(NSString *)hex {
    for (NSString *kind in [self targetKinds]) PCWConfigSetObject([@"btnBg_" stringByAppendingString:kind], hex);
    [self refreshPreview];
}
- (void)applyTextHex:(NSString *)hex {
    for (NSString *kind in [self targetKinds]) PCWConfigSetObject([@"btnText_" stringByAppendingString:kind], hex);
    [self refreshPreview];
}
- (void)bgWellChanged:(UIColorWell *)well { if (well.selectedColor) [self applyBackgroundHex:PCWHexFromColor(well.selectedColor)]; }
- (void)textWellChanged:(UIColorWell *)well { if (well.selectedColor) [self applyTextHex:PCWHexFromColor(well.selectedColor)]; }
- (void)iconWellChanged:(UIColorWell *)well {
    if (!well.selectedColor) return;
    NSString *hex = PCWHexFromColor(well.selectedColor);
    for (NSString *kind in [self targetKinds]) PCWConfigSetObject([@"btnIcon_" stringByAppendingString:kind], hex);
    [self refreshPreview];
}
- (void)btnTextSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    PCWConfigSetObject(@"btnTextScale", @(v / 100.0));
    [self refreshPreview];
}
- (void)btnIconSizeChanged:(UISlider *)slider {
    float v = roundf(slider.value); slider.value = v;
    PCWConfigSetObject(@"btnIconScale", @(v / 100.0));
    [self refreshPreview];
}

- (void)cornerRadiusChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    slider.value = v;
    PCWConfigSetObject(@"cornerRadiusPt", @(v));
    _cornerPill.text = [NSString stringWithFormat:@"%.0f pt", v];
}

- (void)radiusChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    slider.value = v;
    for (NSString *kind in [self targetKinds]) PCWConfigSetObject([@"btnRadius_" stringByAppendingString:kind], @(v));
    [self refreshPreview];
}

- (void)alphaChanged:(UISlider *)slider {
    float v = roundf(slider.value);
    slider.value = v;
    for (NSString *kind in [self targetKinds]) PCWConfigSetObject([@"btnAlpha_" stringByAppendingString:kind], @(v / 100.0));
    [self refreshPreview];
}

- (void)resetTasteTapped {
    PCWConfigSetObject(@"hapticLevel", @(1));
    PCWConfigSetObject(@"cornerRadiusPt", @(36.0));
    NSDictionary<NSString *, NSString *> *textDefaults = @{@"copy": @"#5EEAD4", @"save": @"#6CB8FF", @"delete": @"#FF6B6B"};
    for (NSString *kind in @[@"copy", @"save", @"delete"]) {
        PCWConfigSetObject([@"btnBg_" stringByAppendingString:kind], @"#1C1C1E");
        PCWConfigSetObject([@"btnText_" stringByAppendingString:kind], textDefaults[kind]);
        PCWConfigSetObject([@"btnRadius_" stringByAppendingString:kind], @(12.0));
        PCWConfigSetObject([@"btnAlpha_" stringByAppendingString:kind], @(1.0));
    }
    [self reloadUI];
    [self playHapticLevel:1];
}

- (void)iconSizeChanged:(UISlider *)slider {
    float size = roundf(slider.value);
    slider.value = size;
    PCWConfigSetObject(@"iconSize", @(size));
    self.valuePill.text = [NSString stringWithFormat:@"%.0f pt", size];
    PCWPostIconChanged();
}

- (void)openIconDirectory {
    NSString *directory = PCWResolveIconDirectory();
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *encoded = [directory stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSURL *url = encoded.length ? [NSURL URLWithString:[@"filza://view" stringByAppendingString:encoded]] : nil;
    UIApplication *application = [UIApplication sharedApplication];
    if (url && [application respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [application openURL:url options:@{} completionHandler:^(BOOL success) {
            if (success) return;
            dispatch_async(dispatch_get_main_queue(), ^{ [self showIconDirectoryAlert:directory]; });
        }];
    } else {
        [self showIconDirectoryAlert:directory];
    }
}

- (void)showIconDirectoryAlert:(NSString *)directory {
    NSString *message = [NSString stringWithFormat:@"未打开 Filza。\n\n请通过 Filza/SSH 访问：\n%@\n\n替换 Icon@3x.png（144×144 透明 PNG）后返回设置页生效，必要时 Respring。", directory];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"图标素材目录"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - URL page

@implementation PCWURLController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"URL链接";

    UIStackView *card = [self addCard];

    UILabel *caption = [UILabel new];
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    caption.text = @"自定义启动链接";
    caption.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    caption.textColor = UIColor.secondaryLabelColor;
    [card addArrangedSubview:[self insetView:caption horizontal:kPCWRowPadX vertical:kPCWSpace8]];

    self.urlField = [UITextField new];
    self.urlField.translatesAutoresizingMaskIntoConstraints = NO;
    self.urlField.font = [UIFont monospacedSystemFontOfSize:16.0 weight:UIFontWeightMedium];
    self.urlField.textColor = UIColor.labelColor;
    self.urlField.backgroundColor = UIColor.tertiarySystemFillColor;
    self.urlField.layer.cornerRadius = kPCWRadiusInner;
    self.urlField.layer.cornerCurve = kCACornerCurveContinuous;
    self.urlField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPCWSpace12, kPCWSpace12)];
    self.urlField.leftViewMode = UITextFieldViewModeAlways;
    self.urlField.rightView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPCWSpace12, kPCWSpace12)];
    self.urlField.rightViewMode = UITextFieldViewModeAlways;
    self.urlField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.urlField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.urlField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.urlField.keyboardType = UIKeyboardTypeURL;
    self.urlField.returnKeyType = UIReturnKeyDone;
    self.urlField.delegate = self;
    [self.urlField addTarget:self action:@selector(urlChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.urlField.heightAnchor constraintEqualToConstant:kPCWSize40].active = YES;
    [card addArrangedSubview:[self insetView:self.urlField horizontal:kPCWRowPadX vertical:kPCWSpace8]];

    self.stateLabel = [self valuePillWithText:@"已保存"];
    [card addArrangedSubview:[self insetView:self.stateLabel horizontal:kPCWRowPadX vertical:kPCWSpace8]];

    PCWRowControl *copyRow = [self rowWithIcon:@"ps_clipboard"
                                         title:@"复制 URL"
                                      subtitle:nil
                                     accessory:nil
                                       chevron:NO];
    [copyRow addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addArrangedSubview:copyRow];

    [self.stack addArrangedSubview:[self hintView:@"在任意 App、Safari 或快捷指令里打开上方这个自定义 URL 才会启动滚动长截图。只精确匹配该地址，其他 URL（包括 ntoria:// / ntonia:// 开头但内容不同的地址）不会被拦截。"]];
    [self.stack addArrangedSubview:[self hintView:@"快捷指令中先添加「URL」+「打开 URL」两个动作；点右上「完成」保存后，返回快捷指令库再点该快捷指令卡片运行。若一直停留在编辑页，表示尚未执行。"]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadField];
}

- (void)reloadField {
    NSString *url = PCWConfigString(@"customURL", @"ntonia://cjt");
    if (url.length == 0) {
        url = @"ntonia://cjt";
        PCWConfigSetObject(@"customURL", url);
    }
    if (![self.urlField isFirstResponder]) self.urlField.text = url;
    self.stateLabel.text = @"已保存";
}

- (NSString *)normalizedURL:(NSString *)text {
    NSString *value = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) return nil;
    NSRange scheme = [value rangeOfString:@"://"];
    if (scheme.location == NSNotFound) value = [@"ntonia://" stringByAppendingString:value];
    // Accept any RFC 1738 style scheme (letters/digits/+.-), so links like
    // ntonia://cjt, shortcuts://x, foo://bar all work as a launch trigger.
    NSRange sep = [value rangeOfString:@"://"];
    if (sep.location == NSNotFound || sep.location == 0) return nil;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+.-"];
    NSString *schemeName = [value substringToIndex:sep.location];
    if ([schemeName rangeOfCharacterFromSet:[allowed invertedSet]].location != NSNotFound) return nil;
    return value;
}

- (void)urlChanged:(UITextField *)field {
    if ([self normalizedURL:field.text]) {
        self.stateLabel.text = @"已保存";
    } else {
        self.stateLabel.text = @"格式无效";
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)copyTapped {
    [self.urlField resignFirstResponder];
    NSString *url = [self normalizedURL:self.urlField.text];
    if (!url) { self.stateLabel.text = @"格式无效"; return; }
    self.urlField.text = url;
    PCWConfigSetObject(@"customURL", url);
    UIPasteboard.generalPasteboard.string = url;
    self.stateLabel.text = @"已复制";
    UIAlertController *copied = [UIAlertController alertControllerWithTitle:@"已复制到剪贴板"
                                                                     message:url
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [copied addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:copied animated:YES completion:nil];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    NSString *url = [self normalizedURL:textField.text];
    if (!url) {
        self.stateLabel.text = @"格式无效";
        return;
    }
    textField.text = url;
    PCWConfigSetObject(@"customURL", url);
    self.stateLabel.text = @"已保存";
}

@end

#pragma mark - About page


@implementation PCWAboutController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"关于";

    [self.stack addArrangedSubview:[self makeHeaderView]];

    UIStackView *infoCard = [self addCard];
    PCWRowControl *resetRow = [self rowWithIcon:@"ps_refresh"
                                          title:@"恢复默认设置"
                                       subtitle:@"重置全部参数为初始值"
                                      accessory:nil
                                        chevron:YES];
    [resetRow addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [infoCard addArrangedSubview:resetRow];

    [self.stack addArrangedSubview:[self hintView:@"设置即时生效，无需 Respring。"]];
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
    PCWConfigSetObject(@"iconSize", @(24.0));
    PCWConfigSetObject(@"frameTemplate", @(SSFrameTemplateNone));
    PCWConfigSetObject(@"frameMockup", @"");
    PCWConfigSetObject(@"copyToPasteboard", @(YES));
    PCWConfigSetObject(@"customURL", @"ntonia://cjt");
    PCWConfigSetObject(@"gestureVolumeUp", @(0));
    PCWConfigSetObject(@"gestureVolumeDown", @(0));
    PCWConfigSetObject(@"gestureLockLongPress", @(0));
    PCWConfigSetObject(@"gestureLockDuration", @(0.8));
    PCWConfigSetObject(@"hapticLevel", @(1));
    for (NSString *kind in @[@"copy", @"save", @"delete"]) {
        PCWConfigSetObject([@"btnBg_" stringByAppendingString:kind], @"#1C1C1E");
        PCWConfigSetObject([@"btnRadius_" stringByAppendingString:kind], @(12.0));
        PCWConfigSetObject([@"btnAlpha_" stringByAppendingString:kind], @(1.0));
    }
    PCWConfigSetObject(@"btnText_copy", @"#5EEAD4");
    PCWConfigSetObject(@"btnText_save", @"#6CB8FF");
    PCWConfigSetObject(@"btnText_delete", @"#FF6B6B");
    PCWPostIconChanged();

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
