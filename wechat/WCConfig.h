#import <Foundation/Foundation.h>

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

NS_ASSUME_NONNULL_END
