#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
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
static const CGFloat kPCWSpace16 = 16.0;
static const CGFloat kPCWSpace24 = 24.0;

static const CGFloat kPCWSize16   = 16.0;   // inline small icon
static const CGFloat kPCWSize24   = 24.0;   // swatch / compact control
static const CGFloat kPCWSize32   = 32.0;   // row icon container
static const CGFloat kPCWSize40   = 40.0;   // slider hit container
static const CGFloat kPCWHeroSize = 80.0;   // header icon (2 × 40)

static const CGFloat kPCWPageInset  = 16.0; // 2 × 8
static const CGFloat kPCWCardGap    = 24.0; // 3 × 8
static const CGFloat kPCWCardPad    = 8.0;
static const CGFloat kPCWRowHeight  = 56.0; // 7 × 8
static const CGFloat kPCWRowPadX    = 8.0;
static const CGFloat kPCWIconGap    = 12.0; // icon ↔ text

static const CGFloat kPCWRadiusCard  = 24.0;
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

static UIColor *PCWColorFromHexString(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]]) return fallback;
    const char *s = hex.UTF8String;
    if (!s) return fallback;
    if (*s == '#') s++;
    size_t len = strlen(s);
    if (len != 6 && len != 8) return fallback;
    unsigned int v = 0;
    for (size_t i = 0; i < len; i++) {
        int c = s[i], n;
        if (c >= '0' && c <= '9') n = c - '0';
        else if (c >= 'a' && c <= 'f') n = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') n = c - 'A' + 10;
        else return fallback;
        v = (v << 4) | (unsigned int)n;
    }
    if (len == 6) {
        return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                               green:((v >> 8) & 0xFF) / 255.0
                                blue:(v & 0xFF) / 255.0 alpha:1.0];
    }
    return [UIColor colorWithRed:((v >> 24) & 0xFF) / 255.0
                           green:((v >> 16) & 0xFF) / 255.0
                            blue:((v >> 8) & 0xFF) / 255.0
                           alpha:(v & 0xFF) / 255.0];
}

static NSString *PCWHexStringFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        if ([color getWhite:&r alpha:&a]) g = b = r;
        else { r = g = b = a = 1; }
    }
    return [NSString stringWithFormat:@"%02X%02X%02X%02X",
        (unsigned)round(fmax(0, fmin(1, r)) * 255),
        (unsigned)round(fmax(0, fmin(1, g)) * 255),
        (unsigned)round(fmax(0, fmin(1, b)) * 255),
        (unsigned)round(fmax(0, fmin(1, a)) * 255)];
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
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor constant:kPCWPageInset],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor constant:-kPCWPageInset],
        [self.stack.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor constant:-(kPCWPageInset * 2)]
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
    titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightMedium];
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
        [icon.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor].active = YES;
        [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:kPCWSpace8].active = YES;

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
    NSBundle *bundle = PCWPrefsBundle();
    NSString *version = bundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.0";
    UIImage *image = [self prefsImageNamed:@"HeaderIcon"];

    UIImageView *iconView = [[UIImageView alloc] initWithImage:image];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [iconView.widthAnchor constraintEqualToConstant:kPCWHeroSize].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:kPCWHeroSize].active = YES;

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"滚动长截图";
    titleLabel.font = [UIFont systemFontOfSize:24.0 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;

    UILabel *authorLabel = [UILabel new];
    authorLabel.text = @"作者：Ntonia";
    authorLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    authorLabel.textColor = UIColor.secondaryLabelColor;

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

@interface PCWIdleController : PCWBaseController
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) PCWPillLabel *valuePill;
@end

@interface PCWFrameSettingsController : PCWBaseController
@property (nonatomic, strong) PCWRowControl *mockupRow;
@property (nonatomic, copy) NSArray<PCWRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UIImageView *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@end

@interface PCWHUDSettingsController : PCWBaseController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UIView *previewPill;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) NSLayoutConstraint *previewWidthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *previewHeightConstraint;
@property (nonatomic, strong) UISlider *widthSlider;
@property (nonatomic, strong) UISlider *heightSlider;
@property (nonatomic, strong) UISlider *verticalSlider;
@property (nonatomic, strong) PCWPillLabel *widthValueLabel;
@property (nonatomic, strong) PCWPillLabel *heightValueLabel;
@property (nonatomic, strong) PCWPillLabel *verticalValueLabel;
@property (nonatomic, strong) UIView *textSwatch;
@property (nonatomic, strong) UIView *backgroundSwatch;
@property (nonatomic) NSInteger colorTarget;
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

@interface PCWSettingsController : PCWBaseController
@property (nonatomic, strong) UISwitch *pasteboardSwitch;
@property (nonatomic, strong) PCWRowControl *idleRow;
@property (nonatomic, strong) PCWRowControl *frameRow;
@property (nonatomic, strong) PCWRowControl *hudRow;
@property (nonatomic, strong) PCWRowControl *urlRow;
@property (nonatomic, strong) PCWRowControl *iconRow;
@property (nonatomic, strong) PCWRowControl *aboutRow;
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

    // Feature card: four navigable rows.
    UIStackView *featureCard = [self addCard];

    self.idleRow = [self rowWithIcon:@"ps_clock"
                               title:@"自动结束与震动"
                            subtitle:@" "
                           accessory:nil
                             chevron:YES];
    [self.idleRow addTarget:self action:@selector(openIdle) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.idleRow];

    self.frameRow = [self rowWithIcon:@"ps_layers"
                                title:@"长截图套壳"
                             subtitle:@" "
                            accessory:nil
                              chevron:YES];
    [self.frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.frameRow];

    self.hudRow = [self rowWithIcon:@"ps_hud"
                              title:@"运行弹窗"
                           subtitle:@" "
                          accessory:nil
                            chevron:YES];
    [self.hudRow addTarget:self action:@selector(openHUD) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.hudRow];

    self.urlRow = [self rowWithIcon:@"ps_url"
                               title:@"URL 链接"
                            subtitle:@"ntonia://cjt · 点击自定义"
                           accessory:nil
                             chevron:YES];
    [self.urlRow addTarget:self action:@selector(openURLPage) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.urlRow];

    self.iconRow = [self rowWithIcon:@"ps_widget"
                               title:@"磁贴图标"
                            subtitle:@" "
                           accessory:nil
                             chevron:YES];
    [self.iconRow addTarget:self action:@selector(openIcon) forControlEvents:UIControlEventTouchUpInside];
    [featureCard addArrangedSubview:self.iconRow];

    // Bottom card: about.
    UIStackView *aboutCard = [self addCard];
    self.aboutRow = [self rowWithIcon:@"ps_info"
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
    PCWPostIconChanged();
}

- (void)reloadUI {
    self.pasteboardSwitch.on = PCWConfigInteger(@"copyToPasteboard", 1) != 0;

    double idle = fmax(1.0, fmin(5.0, PCWConfigDouble(@"idleSeconds", 2.3)));
    self.idleRow.subtitleLabel.text = [NSString stringWithFormat:@"停止滚动 %.1f 秒后自动完成", idle];

    NSString *mockup = PCWConfigString(@"frameMockup", @"");
    if (mockup.length) {
        NSString *display = nil;
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) { display = SSMockupDisplayName(item); break; }
        }
        self.frameRow.subtitleLabel.text = display.length ? [NSString stringWithFormat:@"真机套壳：%@", display] : @"真机套壳";
    } else {
        NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
        if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
        self.frameRow.subtitleLabel.text = [NSString stringWithFormat:@"风格模板：%@", SSFrameTemplateName(template)];
    }

    CGFloat hudW = fmax(50.0, fmin(200.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat hudH = fmax(10.0, fmin(50.0, PCWConfigDouble(@"hudHeight", 38.0)));
    self.hudRow.subtitleLabel.text = [NSString stringWithFormat:@"%.0f × %.0f pt · 灵动岛下方居中", hudW, hudH];
    NSString *customURL = PCWConfigString(@"customURL", @"ntonia://cjt");
    if (customURL.length == 0) customURL = @"ntonia://cjt";
    self.urlRow.subtitleLabel.text = [NSString stringWithFormat:@"%@ · 点击自定义", customURL];

    CGFloat iconSize = fmax(8.0, fmin(48.0, PCWConfigDouble(@"iconSize", 24.0)));
    self.iconRow.subtitleLabel.text = [NSString stringWithFormat:@"图标大小 %.0f pt", iconSize];

    NSBundle *bundle = PCWPrefsBundle();
    NSString *version = bundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.0";
    self.aboutRow.subtitleLabel.text = [NSString stringWithFormat:@"v%@ · 作者 Ntonia", version];
}

- (void)pasteboardChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"copyToPasteboard", @(sender.isOn));
}

- (void)openIdle { [self.navigationController pushViewController:[PCWIdleController new] animated:YES]; }
- (void)openFrame { [self.navigationController pushViewController:[PCWFrameSettingsController new] animated:YES]; }
- (void)openHUD { [self.navigationController pushViewController:[PCWHUDSettingsController new] animated:YES]; }
- (void)openURLPage { [self.navigationController pushViewController:[PCWURLController new] animated:YES]; }
- (void)openIcon { [self.navigationController pushViewController:[PCWIconSettingsController new] animated:YES]; }
- (void)openAbout { [self.navigationController pushViewController:[PCWAboutController new] animated:YES]; }

@end

#pragma mark - Auto stop page


@implementation PCWIdleController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自动结束与震动";

    UIStackView *card = [self addCard];
    self.valuePill = [self valuePillWithText:@"2.3 秒"];
    PCWRowControl *row = [self rowWithIcon:@"ps_clock"
                                     title:@"停止滚动后自动完成"
                                  subtitle:nil
                                 accessory:self.valuePill
                                   chevron:NO];
    [card addArrangedSubview:row];

    self.slider = [UISlider new];
    self.slider.minimumValue = 1.0f;
    self.slider.maximumValue = 5.0f;
    self.slider.continuous = YES;
    [self.slider.heightAnchor constraintEqualToConstant:kPCWSize40].active = YES;
    [self.slider addTarget:self action:@selector(idleChanged:) forControlEvents:UIControlEventValueChanged];
    [card addArrangedSubview:[self insetView:self.slider horizontal:kPCWRowPadX vertical:kPCWSpace8]];
    [card addArrangedSubview:[self hintView:@"页面首次滚动后，停止移动达到该时间会自动结束采集并进入监控窗审阅；保留时才保存照片。即时生效，无需 Respring。"]];

    [self reloadUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUI];
}

- (void)reloadUI {
    double idle = fmax(1.0, fmin(5.0, PCWConfigDouble(@"idleSeconds", 2.3)));
    idle = round(idle * 10.0) / 10.0;
    self.slider.value = (float)idle;
    self.valuePill.text = [NSString stringWithFormat:@"%.1f 秒", idle];
}

- (void)idleChanged:(UISlider *)slider {
    double seconds = fmax(1.0, fmin(5.0, (double)slider.value));
    seconds = round(seconds * 10.0) / 10.0;
    slider.value = (float)seconds;
    PCWConfigSetObject(@"idleSeconds", @(seconds));
    self.valuePill.text = [NSString stringWithFormat:@"%.1f 秒", seconds];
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
    self.selectedTemplate = mockup.length ? -1 : template;

    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != self.selectedTemplate);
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
    SSMockupPickerController *picker = [SSMockupPickerController new];
    [self.navigationController pushViewController:picker animated:YES];
}

@end

#pragma mark - HUD page


@implementation PCWHUDSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"运行弹窗";

    // Preview card.
    UIStackView *previewCard = [self addCard];
    UIView *previewStage = [UIView new];
    previewStage.translatesAutoresizingMaskIntoConstraints = NO;
    previewStage.backgroundColor = UIColor.tertiarySystemFillColor;
    previewStage.layer.cornerRadius = kPCWRadiusInner;
    previewStage.layer.cornerCurve = kCACornerCurveContinuous;
    [previewStage.heightAnchor constraintEqualToConstant:kPCWHeroSize + kPCWSpace16].active = YES;

    self.previewPill = [UIView new];
    self.previewPill.translatesAutoresizingMaskIntoConstraints = NO;
    self.previewPill.layer.masksToBounds = YES;
    self.previewPill.layer.borderWidth = 1.0;
    [previewStage addSubview:self.previewPill];

    self.previewLabel = [UILabel new];
    self.previewLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.previewLabel.text = @"长截图正在运行";
    self.previewLabel.textAlignment = NSTextAlignmentCenter;
    self.previewLabel.adjustsFontSizeToFitWidth = YES;
    self.previewLabel.minimumScaleFactor = 0.7;
    [self.previewPill addSubview:self.previewLabel];

    self.previewWidthConstraint = [self.previewPill.widthAnchor constraintEqualToConstant:190.0];
    self.previewHeightConstraint = [self.previewPill.heightAnchor constraintEqualToConstant:38.0];
    [NSLayoutConstraint activateConstraints:@[
        self.previewWidthConstraint,
        self.previewHeightConstraint,
        [self.previewPill.centerXAnchor constraintEqualToAnchor:previewStage.centerXAnchor],
        [self.previewPill.centerYAnchor constraintEqualToAnchor:previewStage.centerYAnchor],
        [self.previewLabel.leadingAnchor constraintEqualToAnchor:self.previewPill.leadingAnchor constant:kPCWSpace12],
        [self.previewLabel.trailingAnchor constraintEqualToAnchor:self.previewPill.trailingAnchor constant:-kPCWSpace12],
        [self.previewLabel.centerYAnchor constraintEqualToAnchor:self.previewPill.centerYAnchor]
    ]];
    [previewCard addArrangedSubview:previewStage];

    // Size sliders card.
    UIStackView *sizeCard = [self addCard];

    self.widthValueLabel = [self valuePillWithText:@"190 pt"];
    self.widthSlider = [self sliderWithMin:50.0 max:200.0 action:@selector(widthChanged:)];
    [sizeCard addArrangedSubview:[self sliderBlockWithTitle:@"弹窗宽度" slider:self.widthSlider valueLabel:self.widthValueLabel]];

    self.heightValueLabel = [self valuePillWithText:@"38 pt"];
    self.heightSlider = [self sliderWithMin:10.0 max:50.0 action:@selector(heightChanged:)];
    [sizeCard addArrangedSubview:[self sliderBlockWithTitle:@"弹窗高度" slider:self.heightSlider valueLabel:self.heightValueLabel]];

    self.verticalValueLabel = [self valuePillWithText:@"10 pt"];
    self.verticalSlider = [self sliderWithMin:-50.0 max:500.0 action:@selector(verticalChanged:)];
    [sizeCard addArrangedSubview:[self sliderBlockWithTitle:@"垂直位置（灵动岛下方）" slider:self.verticalSlider valueLabel:self.verticalValueLabel]];

    // Colors card.
    UIStackView *colorCard = [self addCard];
    self.textSwatch = [self makeSwatch];
    PCWRowControl *textRow = [self rowWithIcon:@"ps_palette"
                                         title:@"文字颜色"
                                      subtitle:nil
                                     accessory:self.textSwatch
                                       chevron:YES];
    [textRow addTarget:self action:@selector(textColorTapped) forControlEvents:UIControlEventTouchUpInside];
    [colorCard addArrangedSubview:textRow];

    self.backgroundSwatch = [self makeSwatch];
    PCWRowControl *bgRow = [self rowWithIcon:@"ps_palette"
                                      title:@"背景颜色"
                                   subtitle:nil
                                  accessory:self.backgroundSwatch
                                    chevron:YES];
    [bgRow addTarget:self action:@selector(backgroundColorTapped) forControlEvents:UIControlEventTouchUpInside];
    [colorCard addArrangedSubview:bgRow];

    [self.stack addArrangedSubview:[self hintView:@"弹窗始终水平居中；垂直位置可在 -50 ~ 500 pt 之间调节，文字和背景颜色支持透明度。全部即时生效。"]];

    [self updateAppearance];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateAppearance];
}

- (UISlider *)sliderWithMin:(float)min max:(float)max action:(SEL)action {
    UISlider *slider = [UISlider new];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.continuous = YES;
    [slider.heightAnchor constraintEqualToConstant:kPCWSize40].active = YES;
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return slider;
}

- (UIView *)sliderBlockWithTitle:(NSString *)title slider:(UISlider *)slider valueLabel:(PCWPillLabel *)valueLabel {
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    titleLabel.textColor = UIColor.labelColor;
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[ titleLabel, valueLabel ]];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    header.distribution = UIStackViewDistributionEqualSpacing;
    UIStackView *block = [[UIStackView alloc] initWithArrangedSubviews:@[ header, slider ]];
    block.axis = UILayoutConstraintAxisVertical;
    block.alignment = UIStackViewAlignmentFill;
    block.spacing = kPCWSpace8;
    return [self insetView:block horizontal:kPCWRowPadX vertical:kPCWSpace8];
}

- (UIView *)makeSwatch {
    UIView *swatch = [UIView new];
    swatch.translatesAutoresizingMaskIntoConstraints = NO;
    swatch.layer.cornerRadius = kPCWRadiusPill;
    swatch.layer.borderWidth = 1.0;
    swatch.layer.borderColor = UIColor.separatorColor.CGColor;
    [swatch.widthAnchor constraintEqualToConstant:kPCWSize24].active = YES;
    [swatch.heightAnchor constraintEqualToConstant:kPCWSize24].active = YES;
    return swatch;
}

- (void)updateAppearance {
    CGFloat width = fmax(50.0, fmin(200.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat height = fmax(10.0, fmin(50.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat top = fmax(-50.0, fmin(500.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
    self.widthSlider.value = (float)width;
    self.heightSlider.value = (float)height;
    self.verticalSlider.value = (float)top;
    self.widthValueLabel.text = [NSString stringWithFormat:@"%.0f pt", width];
    self.heightValueLabel.text = [NSString stringWithFormat:@"%.0f pt", height];
    self.verticalValueLabel.text = [NSString stringWithFormat:@"%.0f pt", top];

    self.previewWidthConstraint.constant = width;
    self.previewHeightConstraint.constant = height;
    self.previewPill.layer.cornerRadius = height / 2.0;

    UIColor *textColor = PCWColorFromHexString(PCWConfigString(@"hudTextColor", @"058A38FF"),
        [UIColor colorWithRed:0.02 green:0.54 blue:0.22 alpha:1.0]);
    UIColor *bgColor = PCWColorFromHexString(PCWConfigString(@"hudBackgroundColor", @"FFFFFFF2"),
        [UIColor colorWithWhite:1.0 alpha:0.95]);
    self.previewPill.backgroundColor = bgColor;
    self.previewPill.layer.borderColor = [textColor colorWithAlphaComponent:0.35].CGColor;
    self.previewLabel.textColor = textColor;
    self.previewLabel.font = [UIFont systemFontOfSize:fmax(8.0, fmin(16.0, height * 0.38)) weight:UIFontWeightSemibold];
    self.textSwatch.backgroundColor = textColor;
    self.backgroundSwatch.backgroundColor = bgColor;
}

- (void)widthChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudWidth", @(value));
    [self updateAppearance];
}

- (void)heightChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudHeight", @(value));
    [self updateAppearance];
}

- (void)verticalChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudVerticalOffset", @(value));
    [self updateAppearance];
}

- (void)textColorTapped { [self presentColorPicker:0]; }
- (void)backgroundColorTapped { [self presentColorPicker:1]; }

- (void)presentColorPicker:(NSInteger)target {
    self.colorTarget = target;
    NSString *key = target == 0 ? @"hudTextColor" : @"hudBackgroundColor";
    NSString *fallback = target == 0 ? @"058A38FF" : @"FFFFFFF2";
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = YES;
    picker.selectedColor = PCWColorFromHexString(PCWConfigString(key, fallback), UIColor.systemGreenColor);
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)applyPickedColor:(UIColor *)color {
    if (!color) return;
    NSString *key = self.colorTarget == 0 ? @"hudTextColor" : @"hudBackgroundColor";
    PCWConfigSetObject(key, PCWHexStringFromColor(color));
    [self updateAppearance];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self applyPickedColor:viewController.selectedColor];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self applyPickedColor:viewController.selectedColor];
}

@end

#pragma mark - Icon page


@implementation PCWIconSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"磁贴图标";

    UIStackView *sizeCard = [self addCard];
    self.valuePill = [self valuePillWithText:@"24 pt"];
    PCWRowControl *sizeRow = [self rowWithIcon:@"ps_widget"
                                         title:@"磁贴图标大小"
                                      subtitle:nil
                                     accessory:self.valuePill
                                       chevron:NO];
    [sizeCard addArrangedSubview:sizeRow];

    self.slider = [UISlider new];
    self.slider.minimumValue = 8.0f;
    self.slider.maximumValue = 48.0f;
    self.slider.continuous = YES;
    [self.slider.heightAnchor constraintEqualToConstant:kPCWSize40].active = YES;
    [self.slider addTarget:self action:@selector(iconSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [sizeCard addArrangedSubview:[self insetView:self.slider horizontal:kPCWRowPadX vertical:kPCWSpace8]];
    [sizeCard addArrangedSubview:[self hintView:@"控制中心磁贴 logo 的显示大小（8–48 pt），调整即时生效。"]];

    UIStackView *actionCard = [self addCard];
    PCWRowControl *folderRow = [self rowWithIcon:@"ps_folder"
                                           title:@"图标素材目录"
                                        subtitle:@"用 Filza 打开 CustomIcons"
                                       accessory:nil
                                         chevron:YES];
    [folderRow addTarget:self action:@selector(openIconDirectory) forControlEvents:UIControlEventTouchUpInside];
    [actionCard addArrangedSubview:folderRow];

    PCWRowControl *refreshRow = [self rowWithIcon:@"ps_refresh"
                                            title:@"刷新磁贴图标"
                                         subtitle:@"替换素材后立即重新读取"
                                        accessory:nil
                                          chevron:YES];
    [refreshRow addTarget:self action:@selector(refreshIcon) forControlEvents:UIControlEventTouchUpInside];
    [actionCard addArrangedSubview:refreshRow];

    [self.stack addArrangedSubview:[self hintView:@"自定义素材：把透明的 Icon@3x.png（144×144）或 Icon@2x.png（96×96）放进该目录，返回设置页或点“刷新磁贴图标”即可生效。"]];

    [self reloadUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUI];
}

- (void)reloadUI {
    CGFloat size = fmax(8.0, fmin(48.0, PCWConfigDouble(@"iconSize", 24.0)));
    self.slider.value = (float)size;
    self.valuePill.text = [NSString stringWithFormat:@"%.0f pt", size];
}

- (void)iconSizeChanged:(UISlider *)slider {
    float size = roundf(slider.value);
    slider.value = size;
    PCWConfigSetObject(@"iconSize", @(size));
    self.valuePill.text = [NSString stringWithFormat:@"%.0f pt", size];
    PCWPostIconChanged();
}

- (void)refreshIcon {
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
    NSString *message = [NSString stringWithFormat:@"未打开 Filza。\n\n请通过 Filza/SSH 访问：\n%@\n\n替换 Icon@3x.png（144×144 透明 PNG）后点刷新或 Respring。", directory];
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
    self.title = @"URL 链接";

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

    [self.stack addArrangedSubview:[self hintView:@"在任意 App、Safari 或快捷指令里打开该 URL 就会直接启动滚动长截图。兼容 ntonia://任意内容，也支持自定义任意 scheme（如 shortcuts://x、foo://bar）；打开后同样触发长截图。"]];
    [self.stack addArrangedSubview:[self hintView:@"快捷指令示例：添加「打开 URL」动作，填 ntonia://cjt，运行后等待第一次震动并让横幅消失，再滑动要截的内容。"]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadField];
}

- (void)reloadField {
    NSString *url = PCWConfigString(@"customURL", @"ntonia://cjt");
    if (url.length == 0) url = @"ntonia://cjt";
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
    PCWConfigSetObject(@"idleSeconds", @(2.3));
    PCWConfigSetObject(@"frameTemplate", @(SSFrameTemplateNone));
    PCWConfigSetObject(@"frameMockup", @"");
    PCWConfigSetObject(@"copyToPasteboard", @(YES));
    PCWConfigSetObject(@"hudWidth", @(190.0));
    PCWConfigSetObject(@"hudHeight", @(38.0));
    PCWConfigSetObject(@"hudVerticalOffset", @(10.0));
    PCWConfigSetObject(@"customURL", @"ntonia://cjt");
    PCWConfigSetObject(@"hudTextColor", @"058A38FF");
    PCWConfigSetObject(@"hudBackgroundColor", @"FFFFFFF2");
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
