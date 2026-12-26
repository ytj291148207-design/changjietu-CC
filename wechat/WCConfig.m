#import "WCConfig.h"

static NSString *const kWCConfigPrefix = @"sscc_";

NSString *WCSupportDirectory(void) {
    static NSString *directory = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *base = [[fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
        if (!base) base = [[fm URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask] firstObject];
        NSString *path = [base.path stringByAppendingPathComponent:@"ScrollshotCC"];
        [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
        directory = path;
    });
    return directory;
}

static NSString *WCConfigStorageKey(NSString *key) {
    return [kWCConfigPrefix stringByAppendingString:key ?: @""];
}

id WCConfigObject(NSString *key) {
    if (key.length == 0) return nil;
    return [[NSUserDefaults standardUserDefaults] objectForKey:WCConfigStorageKey(key)];
}

double WCConfigDouble(NSString *key, double fallback) {
    id value = WCConfigObject(key);
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : fallback;
}

NSInteger WCConfigInteger(NSString *key, NSInteger fallback) {
    id value = WCConfigObject(key);
    return [value isKindOfClass:NSNumber.class] ? [value integerValue] : fallback;
}

NSString *WCConfigString(NSString *key, NSString *fallback) {
    id value = WCConfigObject(key);
    return [value isKindOfClass:NSString.class] ? value : fallback;
}

void WCConfigSetObject(NSString *key, id value) {
    if (key.length == 0) return;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (value == nil) [defaults removeObjectForKey:WCConfigStorageKey(key)];
    else [defaults setObject:value forKey:WCConfigStorageKey(key)];
}

void WCConfigResetAll(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSDictionary *all = [defaults dictionaryRepresentation];
    for (NSString *key in all) {
        if ([key hasPrefix:kWCConfigPrefix]) [defaults removeObjectForKey:key];
    }
}
