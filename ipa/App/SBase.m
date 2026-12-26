#import "SBase.h"
#import <QuartzCore/QuartzCore.h>

NSString * const SAppDisplayName = @"滚动长截图";
NSString * const SAppVersionString = @"1.0";
NSString * const SAppGroupIdentifier = @"group.com.ntonia.scrollshot";

// ---------------------------------------------------------------------------
// Design tokens (same visual language as the jailbreak settings page)
// ---------------------------------------------------------------------------
static const CGFloat kWCWSpace4  = 4.0;
static const CGFloat kWCWSpace8  = 8.0;
static const CGFloat kWCWSpace24 = 24.0;

static const CGFloat kWCWSize16   = 16.0;
static const CGFloat kWCWSize32   = 32.0;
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

@interface SRowControl : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *accessoryView;
@end

@implementation SRowControl
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
}
@end

@interface SPillLabel : UILabel
@end

@implementation SPillLabel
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

@interface SBaseController : UIViewController
@property (nonatomic, strong) CAGradientLayer *backgroundGradient;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@end

@implementation SBaseController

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

- (SPillLabel *)valuePillWithText:(NSString *)text {
    SPillLabel *pill = [SPillLabel new];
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

- (SRowControl *)rowWithSymbol:(NSString *)symbol
                          title:(NSString *)title
                       subtitle:(NSString *)subtitle
                      accessory:(UIView *)accessory
                        chevron:(BOOL)chevron {
    SRowControl *row = [SRowControl new];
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
    titleLabel.text = SAppDisplayName;
    titleLabel.font = [UIFont systemFontOfSize:22.0 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;

    UILabel *authorLabel = [UILabel new];
    authorLabel.text = @"作者：Ntonia";
    authorLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    authorLabel.textColor = UIColor.secondaryLabelColor;

    SPillLabel *versionPill = [self valuePillWithText:[NSString stringWithFormat:@"v%@", SAppVersionString]];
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
