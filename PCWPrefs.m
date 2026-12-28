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

@interface PCWDeveloperController : PCWBaseController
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

    // 最底部单独一项：开发者模式
    UIStackView *devCard = [self addCard];
    PCWRowControl *devRow = [self rowWithIcon:@"ps_hud"
                                         title:@"开发者模式"
                                      subtitle:@"安全区调节"
                                     accessory:nil
                                       chevron:YES];
    [devRow addTarget:self action:@selector(openDeveloper) forControlEvents:UIControlEventTouchUpInside];
    [devCard addArrangedSubview:devRow];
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
- (void)openDeveloper { [self.navigationController pushViewController:[PCWDeveloperController new] animated:YES]; }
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
    CAGradientLayer *_previewGradient;
    UILabel *_previewCaption;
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
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [card.layer insertSublayer:gradient atIndex:0];
    // Keep gradient sized via a layout hook on the card itself.
    card.tag = 7701;
    objc_setAssociatedObject(card, "pcwGradient", gradient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _previewGradient = gradient;

    UILabel *caption = [UILabel new];
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    caption.text = @"实时预览 · 与监控窗按键一致";
    caption.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    _previewCaption = caption;
    [self updatePreviewAppearance];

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

// 预览卡底图模拟壁纸：深色保持原浓彩渐变+白字，浅色换浅彩渐变+深字。
- (void)updatePreviewAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (dark) {
        _previewGradient.colors = @[(id)[UIColor colorWithRed:0.16 green:0.35 blue:0.55 alpha:1].CGColor,
                                    (id)[UIColor colorWithRed:0.45 green:0.25 blue:0.55 alpha:1].CGColor,
                                    (id)[UIColor colorWithRed:0.85 green:0.45 blue:0.35 alpha:1].CGColor];
        _previewCaption.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.85];
    } else {
        _previewGradient.colors = @[(id)[UIColor colorWithRed:0.62 green:0.78 blue:0.95 alpha:1].CGColor,
                                    (id)[UIColor colorWithRed:0.80 green:0.72 blue:0.95 alpha:1].CGColor,
                                    (id)[UIColor colorWithRed:0.98 green:0.80 blue:0.68 alpha:1].CGColor];
        _previewCaption.textColor = [[UIColor colorWithRed:0.10 green:0.14 blue:0.22 alpha:1] colorWithAlphaComponent:0.85];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self updatePreviewAppearance];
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
    [self updatePreviewAppearance];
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
    self.urlField.tintColor = UIColor.systemBlueColor;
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

#pragma mark - 开发者模式（安全区）
static UIImage *PCWDevImageFromBase64(NSString *b64) {
    NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    return data ? [UIImage imageWithData:data] : nil;
}
static UIColor *PCWDevSilver(void) { return [UIColor colorWithRed:0.88 green:0.91 blue:0.94 alpha:1.0]; }
static UIColor *PCWDevIce(void) { return [UIColor colorWithRed:0.43 green:0.78 blue:1.00 alpha:1.0]; }
static UIColor *PCWDevJade(void) { return [UIColor colorWithRed:0.35 green:0.86 blue:0.70 alpha:1.0]; }
static UIColor *PCWDevRed(void) { return [UIColor colorWithRed:1.00 green:0.24 blue:0.35 alpha:1.0]; }
// 开发者模式跟随系统深浅：色带/机壳素材色（银白/冰蓝/玉髓绿/红）不变，
// 页面底/玻璃卡/文字用 dynamic color，深色保持原高级深蓝黑，浅色浅玻璃+深字。
static UIColor *PCWDevDynamic(UIColor *light, UIColor *dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    }];
}
static UIColor *PCWDevCardColor(void) {
    return PCWDevDynamic([UIColor colorWithWhite:1.0 alpha:0.78],
                         [UIColor colorWithRed:0.086 green:0.102 blue:0.157 alpha:0.92]);
}
static UIColor *PCWDevCardBorderColor(void) {
    return PCWDevDynamic([UIColor colorWithRed:0.78 green:0.85 blue:0.93 alpha:1.0],
                         [UIColor colorWithRed:0.24 green:0.27 blue:0.39 alpha:1.0]);
}
static UIColor *PCWDevCaptionColor(void) {
    return PCWDevDynamic([UIColor colorWithRed:0.25 green:0.32 blue:0.42 alpha:1.0],
                         [UIColor colorWithRed:0.71 green:0.78 blue:0.86 alpha:1.0]);
}
static UIColor *PCWDevHintColor(void) {
    return PCWDevDynamic([UIColor colorWithRed:0.38 green:0.44 blue:0.54 alpha:1.0],
                         [UIColor colorWithRed:0.60 green:0.66 blue:0.76 alpha:1.0]);
}
static UIColor *PCWDevLabelColor(void) {
    return PCWDevDynamic([UIColor colorWithRed:0.08 green:0.11 blue:0.16 alpha:1.0],
                         UIColor.whiteColor);
}
static UIColor *PCWDevTrackColor(void) {
    return PCWDevDynamic([UIColor colorWithRed:0.82 green:0.86 blue:0.92 alpha:1.0],
                         [UIColor colorWithRed:0.24 green:0.27 blue:0.39 alpha:1.0]);
}
// pill/按钮文字：深色用色带本色，浅色加深保证可读（银白->石板灰、冰蓝->深蓝、玉髓->深绿、红->深红）。
static UIColor *PCWDevSilverText(void) { return PCWDevDynamic([UIColor colorWithRed:0.32 green:0.38 blue:0.46 alpha:1.0], PCWDevSilver()); }
static UIColor *PCWDevJadeText(void)   { return PCWDevDynamic([UIColor colorWithRed:0.00 green:0.55 blue:0.42 alpha:1.0], PCWDevJade()); }
static UIColor *PCWDevRedText(void)    { return PCWDevDynamic([UIColor colorWithRed:0.85 green:0.12 blue:0.25 alpha:1.0], PCWDevRed()); }

// 机壳素材（夕熙提供，440x704 JPEG base64 内嵌，屏幕内沿 x322-998 y322-1792 / 1320x2112，圆角88px）
static UIImage *PCWDevShellImage(void) {
    static UIImage *image = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = PCWDevImageFromBase64(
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
@interface PCWDevDiagramView : UIView
@property (nonatomic, copy) NSArray<NSNumber *> *values;
@end
@implementation PCWDevDiagramView
- (void)setValues:(NSArray<NSNumber *> *)values { _values = [values copy]; [self setNeedsDisplay]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self setNeedsDisplay];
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
    [PCWDevShellImage() drawInRect:shell];
    // 屏幕内沿（素材坐标换算）
    CGRect screen = CGRectMake(CGRectGetMinX(shell) + shellW * 322.0 / 1320.0,
                               CGRectGetMinY(shell) + shellH * 322.0 / 2112.0,
                               shellW * (998.0 - 322.0) / 1320.0,
                               shellH * (1792.0 - 322.0) / 2112.0);
    CGFloat radius = shellW * 88.0 / 1320.0;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat boundsPct[6] = {0, topSafe, writeTop, 100.0 - writeBottom, 100.0 - bottomSafe, 100.0};
    NSArray<UIColor *> *colors = @[PCWDevSilver(), PCWDevIce(), PCWDevJade(), PCWDevIce(), PCWDevSilver()];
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
        [[PCWDevRed() colorWithAlphaComponent:0.35] setFill];
        UIRectFill(r);
        [self strokeFluid:[UIBezierPath bezierPathWithRect:r] color:PCWDevRed() ctx:ctx];
    } else {
        CGContextSetStrokeColorWithColor(ctx, PCWDevRed().CGColor);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextMoveToPoint(ctx, CGRectGetMinX(screen) + 1.5, CGRectGetMinY(screen));
        CGContextAddLineToPoint(ctx, CGRectGetMinX(screen) + 1.5, CGRectGetMaxY(screen));
        CGContextStrokePath(ctx);
    }
    if (rightSafe > 0) {
        CGFloat w = CGRectGetWidth(screen) * rightSafe / 100.0;
        CGRect r = CGRectMake(CGRectGetMaxX(screen) - w - 1.0, CGRectGetMinY(screen) + 1.0, w, CGRectGetHeight(screen) - 2.0);
        [[PCWDevRed() colorWithAlphaComponent:0.35] setFill];
        UIRectFill(r);
        [self strokeFluid:[UIBezierPath bezierPathWithRect:r] color:PCWDevRed() ctx:ctx];
    } else {
        CGContextSetStrokeColorWithColor(ctx, PCWDevRed().CGColor);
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
    // 机壳外侧文字落在卡片底色上：浅色模式用深红保证可读；屏内白字+阴影两模式不变。
    UIColor *sideColor = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? PCWDevRed() : [PCWDevRedText() resolvedColorWithTraitCollection:self.traitCollection];
    NSDictionary *sideCenter = @{NSFontAttributeName: [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold],
                                 NSForegroundColorAttributeName: sideColor,
                                 NSParagraphStyleAttributeName: center};
    NSString *leftText = [NSString stringWithFormat:@"左安全区\n%.0f%%", leftSafe];
    NSString *rightText = [NSString stringWithFormat:@"右安全区\n%.0f%%", rightSafe];
    [leftText drawInRect:CGRectMake(0, CGRectGetMidY(screen) - 16.0, CGRectGetMinX(shell) - 2.0, 32.0) withAttributes:sideCenter];
    [rightText drawInRect:CGRectMake(CGRectGetMaxX(shell) + 2.0, CGRectGetMidY(screen) - 16.0,
                                      CGRectGetWidth(rect) - CGRectGetMaxX(shell) - 2.0, 32.0) withAttributes:sideCenter];
}
@end

@implementation PCWDeveloperController {
    NSMutableArray<UISlider *> *_sliders;
    NSMutableArray<PCWPillLabel *> *_pills;
    PCWDevDiagramView *_diagram;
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
    return @[PCWDevSilver(), PCWDevSilver(), PCWDevRed(), PCWDevRed(), PCWDevJade(), PCWDevJade()];
}
- (NSArray<UIColor *> *)specTextColors {
    return @[PCWDevSilverText(), PCWDevSilverText(), PCWDevRedText(), PCWDevRedText(), PCWDevJadeText(), PCWDevJadeText()];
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
    card.backgroundColor = PCWDevCardColor();
    card.layer.borderWidth = 1.0;
    // borderColor 是 CGColor、不随 trait 自动变，登记后在 applyDevAppearance 里重解析。
    card.layer.borderColor = [PCWDevCardBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    if (!_devCards) _devCards = [NSMutableArray array];
    [_devCards addObject:card];
}
// CGColor 类属性（卡边框、光晕、背景渐变）+ 示意图在深浅切换时手动刷新；
// 其余 UIColor 属性已是 dynamic color，系统自动切换。
- (void)applyDevAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    CGColorRef border = [PCWDevCardBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    for (UIView *card in _devCards) card.layer.borderColor = border;
    CGFloat glowAlpha = dark ? 0.32 : 0.20;
    _glowA.colors = @[(id)[PCWDevIce() colorWithAlphaComponent:glowAlpha].CGColor,
                      (id)[PCWDevIce() colorWithAlphaComponent:0.0].CGColor];
    _glowB.colors = @[(id)[PCWDevJade() colorWithAlphaComponent:glowAlpha].CGColor,
                      (id)[PCWDevJade() colorWithAlphaComponent:0.0].CGColor];
    [_diagram setNeedsDisplay];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection]; // 基类刷新背景渐变（走下方 override）
    [self applyDevAppearance];
}
- (UIView *)devSliderRow:(NSInteger)index slider:(UISlider *)slider pill:(PCWPillLabel *)pill {
    NSDictionary *s = [self specs][(NSUInteger)index];
    UIColor *color = [self specColors][(NSUInteger)index];
    UIView *tile = [UIView new];
    tile.translatesAutoresizingMaskIntoConstraints = NO;
    tile.backgroundColor = color;
    tile.layer.cornerRadius = 9.0;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    [tile.widthAnchor constraintEqualToConstant:30.0].active = YES;
    [tile.heightAnchor constraintEqualToConstant:30.0].active = YES;
    UIImageView *icon = [[UIImageView alloc] initWithImage:PCWDevImageFromBase64([self specIcons][(NSUInteger)index])];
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
    label.textColor = PCWDevLabelColor();
    [label.widthAnchor constraintEqualToConstant:72.0].active = YES;
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumTrackTintColor = color;
    slider.maximumTrackTintColor = PCWDevTrackColor();
    pill.textColor = [self specTextColors][(NSUInteger)index];
    pill.backgroundColor = [color colorWithAlphaComponent:0.16];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[tile, label, slider, pill]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    [row.heightAnchor constraintEqualToConstant:48.0].active = YES;
    return [self insetView:row horizontal:kPCWRowPadX vertical:0];
}
- (CAGradientLayer *)glowLayer:(UIColor *)color {
    CAGradientLayer *layer = [CAGradientLayer layer];
    if (@available(iOS 13.0, *)) layer.type = kCAGradientLayerRadial;
    CGFloat glowAlpha = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.32 : 0.20;
    layer.colors = @[(id)[color colorWithAlphaComponent:glowAlpha].CGColor, (id)[color colorWithAlphaComponent:0.0].CGColor];
    layer.locations = @[@0.0, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.5);
    layer.endPoint = CGPointMake(1.0, 1.0);
    return layer;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"开发者模式";
    // 跟随系统深浅：深色深蓝黑高级感，浅色浅冰蓝底 + 浅玻璃卡（只影响本页）
    self.view.backgroundColor = PCWDevDynamic([UIColor colorWithRed:0.965 green:0.975 blue:0.990 alpha:1.0],
                                              [UIColor colorWithRed:0.039 green:0.047 blue:0.078 alpha:1.0]);
    [self updateBackgroundGradient];
    _glowA = [self glowLayer:PCWDevIce()];
    _glowB = [self glowLayer:PCWDevJade()];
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
    caption.textColor = PCWDevCaptionColor();
    [diagramCard addArrangedSubview:[self insetView:caption horizontal:kPCWRowPadX vertical:8.0]];
    _diagram = [PCWDevDiagramView new];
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
        PCWPillLabel *pill = [self valuePillWithText:@"0%"];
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
    hint.textColor = PCWDevHintColor();
    hint.numberOfLines = 0;
    [card addArrangedSubview:[self insetView:hint horizontal:kPCWRowPadX vertical:8.0]];
    UIStackView *resetCard = [self addCard];
    [self styleDevCard:resetCard];
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"恢复安全区默认" forState:UIControlStateNormal];
    [reset setTitleColor:PCWDevRedText() forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    [reset addTarget:self action:@selector(resetSafe) forControlEvents:UIControlEventTouchUpInside];
    [resetCard addArrangedSubview:[self insetView:reset horizontal:kPCWRowPadX vertical:8.0]];
    [self applyDevAppearance];
    [self reloadSafe];
}
- (void)updateBackgroundGradient {
    // 开发者模式跟随系统外观：深色原深蓝黑，浅色浅冰蓝
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (dark) {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.039 green:0.047 blue:0.078 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.055 green:0.070 blue:0.125 alpha:1.0].CGColor
        ];
    } else {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.965 green:0.975 blue:0.990 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.920 green:0.945 blue:0.970 alpha:1.0].CGColor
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
    double stored = PCWConfigDouble(s[@"key"], [s[@"invert"] boolValue] ? 100.0 - [s[@"def"] doubleValue] : [s[@"def"] doubleValue]);
    return [s[@"invert"] boolValue] ? 100.0 - stored : stored;
}
- (void)storeValue:(double)v forSpec:(NSDictionary *)s {
    PCWConfigSetObject(s[@"key"], @([s[@"invert"] boolValue] ? 100.0 - v : v));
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
