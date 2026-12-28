#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Sandbox support directory: <Application Support>/ScrollshotCC (created on demand).
NSString *WCSupportDirectory(void);

/// Sandbox-only settings storage (NSUserDefaults, keys prefixed with "sscc_").
id _Nullable WCConfigObject(NSString *key);
double WCConfigDouble(NSString *key, double fallback);
NSInteger WCConfigInteger(NSString *key, NSInteger fallback);
NSString *WCConfigString(NSString *key, NSString *fallback);
void WCConfigSetObject(NSString *key, id value);
void WCConfigResetAll(void);


UIColor *WCColorFromHex(NSString *hex, UIColor *fallback);
NSString *WCHexFromColor(UIColor *color);
UIColor *WCButtonBackgroundColor(NSString *kind);
UIColor *WCButtonTextColor(NSString *kind);
CGFloat WCButtonCornerRadius(NSString *kind);
CGFloat WCButtonBackgroundAlpha(NSString *kind);
UIImage *WCButtonIcon(NSString *kind, CGFloat pointSize);
UIColor *WCButtonIconColor(NSString *kind);
CGFloat WCButtonIconScale(void);
CGFloat WCButtonTextScale(void);
// 套壳圆角（pt，默认 36，范围 0–80；0 = 按壳图实测）
CGFloat WCMockupCornerRadiusPt(void);
UIImage *WCSettingsIcon(NSString *name);

NS_ASSUME_NONNULL_END
