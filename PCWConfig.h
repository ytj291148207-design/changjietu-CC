#import <Foundation/Foundation.h>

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

NS_ASSUME_NONNULL_END