#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const PCWConfigDomain;
extern NSString *const PCWConfigPath;

/// Reads both the jailbreak preferences file and CFPreferences. Settings always
/// write both so SpringBoard sees changes immediately without needing a respring.
id _Nullable PCWConfigObject(NSString *key);
double PCWConfigDouble(NSString *key, double fallback);
NSInteger PCWConfigInteger(NSString *key, NSInteger fallback);
NSString *PCWConfigString(NSString *key, NSString *fallback);
void PCWConfigSetObject(NSString *key, id value);
NSMutableDictionary *PCWConfigDictionary(void);

// 口味调节（监控窗按键外观）。kind: @"copy" / @"save" / @"delete"
UIColor *PCWColorFromHex(NSString *hex, UIColor *fallback);
NSString *PCWHexFromColor(UIColor *color);
UIColor *PCWButtonBackgroundColor(NSString *kind);
UIColor *PCWButtonTextColor(NSString *kind);
CGFloat PCWButtonCornerRadius(NSString *kind);
CGFloat PCWButtonBackgroundAlpha(NSString *kind);
UIImage *PCWButtonIcon(NSString *kind, CGFloat pointSize);
UIColor *PCWButtonIconColor(NSString *kind);
CGFloat PCWButtonIconScale(void);
CGFloat PCWButtonTextScale(void);
// 套壳圆角（pt，默认 36，范围 0–80；0 = 直角）
CGFloat PCWMockupCornerRadiusPt(void);

NS_ASSUME_NONNULL_END