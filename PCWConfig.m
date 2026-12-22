#import "PCWConfig.h"

NSString *const PCWConfigDomain = @"com.ntonia.scrollshotcc";
NSString *const PCWConfigPath = @"/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.plist";
static NSArray<NSString *> *PCWLegacyPaths(void) {
    return @[@"/var/mobile/Library/Preferences/com.minis.scrollshotcc.plist",
             @"/var/mobile/Library/Preferences/com.minis.picsewcc.plist"];
}

static NSDictionary *PCWFileDictionary(NSString *path) {
    id value = [NSDictionary dictionaryWithContentsOfFile:path];
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

static NSDictionary *PCWDaemonDictionary(void) {
    CFPropertyListRef value = CFPreferencesCopyMultiple(NULL,
        (__bridge CFStringRef)PCWConfigDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *dictionary = (__bridge_transfer NSDictionary *)value;
    return [dictionary isKindOfClass:[NSDictionary class]] ? dictionary : nil;
}

NSMutableDictionary *PCWConfigDictionary(void) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *legacyPath in PCWLegacyPaths()) {
        NSDictionary *legacy = PCWFileDictionary(legacyPath);
        if (legacy) [result addEntriesFromDictionary:legacy]; // migrate old prefs
    }
    NSDictionary *daemon = PCWDaemonDictionary();
    if (daemon) [result addEntriesFromDictionary:daemon];
    NSDictionary *file = PCWFileDictionary(PCWConfigPath);
    if (file) [result addEntriesFromDictionary:file]; // direct write wins for immediate UI feedback
    return result;
}

id PCWConfigObject(NSString *key) {
    id value = PCWConfigDictionary()[key];
    if (value == nil || value == (id)kCFNull) return nil;
    return value;
}

double PCWConfigDouble(NSString *key, double fallback) {
    id value = PCWConfigObject(key);
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : fallback;
}

NSInteger PCWConfigInteger(NSString *key, NSInteger fallback) {
    id value = PCWConfigObject(key);
    return [value isKindOfClass:[NSNumber class]] ? [value integerValue] : fallback;
}

NSString *PCWConfigString(NSString *key, NSString *fallback) {
    id value = PCWConfigObject(key);
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

void PCWConfigSetObject(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)PCWConfigDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)PCWConfigDomain);

    NSMutableDictionary *dict = PCWConfigDictionary();
    dict[key] = value;
    BOOL ok = [dict writeToFile:PCWConfigPath atomically:YES];
    if (!ok) {
        NSLog(@"[ScrollshotCC] settings write failed: %@", PCWConfigPath);
    }
    NSLog(@"[ScrollshotCC] setting %@=%@", key, value);
}