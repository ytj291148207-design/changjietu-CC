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
#pragma mark - 口味调节

UIColor *PCWColorFromHex(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]]) return fallback;
    NSString *s = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (s.length == 3) {
        NSMutableString *expanded = [NSMutableString string];
        for (NSUInteger i = 0; i < 3; i++) {
            NSString *c = [s substringWithRange:NSMakeRange(i, 1)];
            [expanded appendString:c]; [expanded appendString:c];
        }
        s = expanded;
    }
    if (s.length != 6) return fallback;
    unsigned int value = 0;
    if (![[NSScanner scannerWithString:s] scanHexInt:&value]) return fallback;
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0 alpha:1.0];
}

NSString *PCWHexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat white = 0;
        if ([color getWhite:&white alpha:&a]) { r = g = b = white; }
    }
    return [NSString stringWithFormat:@"#%02X%02X%02X",
            (unsigned int)lround(fmax(0, fmin(1, r)) * 255),
            (unsigned int)lround(fmax(0, fmin(1, g)) * 255),
            (unsigned int)lround(fmax(0, fmin(1, b)) * 255)];
}

static NSString *PCWButtonDefaultTextHex(NSString *kind) {
    if ([kind isEqualToString:@"copy"]) return @"#5EEAD4";
    if ([kind isEqualToString:@"delete"]) return @"#FF6B6B";
    return @"#6CB8FF"; // save
}

UIColor *PCWButtonBackgroundColor(NSString *kind) {
    NSString *hex = PCWConfigString([@"btnBg_" stringByAppendingString:kind], @"#1C1C1E");
    return PCWColorFromHex(hex, [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0]);
}

UIColor *PCWButtonTextColor(NSString *kind) {
    NSString *hex = PCWConfigString([@"btnText_" stringByAppendingString:kind], PCWButtonDefaultTextHex(kind));
    return PCWColorFromHex(hex, UIColor.whiteColor);
}

CGFloat PCWButtonCornerRadius(NSString *kind) {
    double v = PCWConfigDouble([@"btnRadius_" stringByAppendingString:kind], 12.0);
    return (CGFloat)fmax(0.0, fmin(17.0, v));
}

CGFloat PCWButtonBackgroundAlpha(NSString *kind) {
    double v = PCWConfigDouble([@"btnAlpha_" stringByAppendingString:kind], 1.0);
    return (CGFloat)fmax(0.0, fmin(1.0, v));
}
