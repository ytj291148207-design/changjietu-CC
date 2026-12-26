#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const SAppDisplayName;
FOUNDATION_EXPORT NSString * const SAppVersionString;
FOUNDATION_EXPORT NSString * const SAppGroupIdentifier;

/// Row control used inside settings cards.
@interface SRowControl : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *accessoryView;
@end

/// Pill-shaped small value label.
@interface SPillLabel : UILabel
@end

/// Scrollable card-based settings base controller.
@interface SBaseController : UIViewController
@property (nonatomic, strong) CAGradientLayer *backgroundGradient;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;

- (SPillLabel *)valuePillWithText:(NSString *)text;
- (UIStackView *)addCard;
- (UIView *)insetView:(UIView *)content horizontal:(CGFloat)h vertical:(CGFloat)v;
- (UIView *)captionView:(NSString *)text;
- (UIView *)hintView:(NSString *)text;
- (UIImage *)symbolImage:(NSString *)name;
- (SRowControl *)rowWithSymbol:(NSString *)symbol
                         title:(NSString *)title
                      subtitle:(nullable NSString *)subtitle
                     accessory:(nullable UIView *)accessory
                       chevron:(BOOL)chevron;
- (UIStackView *)makeHeaderView;
@end

/// Imports a mockup pack zip into the app sandbox (replaces existing Mockups folder).
BOOL SImportMockupPackAtURL(NSURL *zipURL, NSString * _Nullable * _Nullable outMessage);

NS_ASSUME_NONNULL_END
