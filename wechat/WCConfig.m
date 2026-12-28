#import "WCConfig.h"
#import <UIKit/UIKit.h>

static NSString *const kWCConfigPrefix = @"sscc_";

NSString *WCSupportDirectory(void) {
    static NSString *directory = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *base = [[fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
        if (!base) base = [[fm URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask] firstObject];
        // 全局版共享目录（套壳素材包跨 app 共用），不可写时回落沙盒。
        NSString *shared = @"/var/mobile/Library/ScrollshotCCGlobal";
        NSString *path = shared;
        if (![fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL] &&
            ![fm fileExistsAtPath:path]) {
            path = [base.path stringByAppendingPathComponent:@"ScrollshotCC"];
            [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
        }
        directory = path;
    });
    return directory;
}

static NSString *WCConfigStorageKey(NSString *key) {
    return [kWCConfigPrefix stringByAppendingString:key ?: @""];
}

static NSString *const kWCSharedDomain = @"com.ntonia.scrollshotcc.global";
id WCConfigObject(NSString *key) {
    if (key.length == 0) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kWCSharedDomain);
    id value = (__bridge_transfer id)CFPreferencesCopyAppValue(
        (__bridge CFStringRef)WCConfigStorageKey(key), (__bridge CFStringRef)kWCSharedDomain);
    if (value) return value;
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
    CFPreferencesSetAppValue((__bridge CFStringRef)WCConfigStorageKey(key),
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kWCSharedDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kWCSharedDomain);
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

#pragma mark - 口味调节（同控制中心版）
UIColor *WCColorFromHex(NSString *hex, UIColor *fallback) {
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

NSString *WCHexFromColor(UIColor *color) {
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

static NSString *WCButtonDefaultTextHex(NSString *kind) {
    if ([kind isEqualToString:@"copy"]) return @"#5EEAD4";
    if ([kind isEqualToString:@"delete"]) return @"#FF6B6B";
    return @"#6CB8FF"; // save
}

UIColor *WCButtonBackgroundColor(NSString *kind) {
    NSString *hex = WCConfigString([@"btnBg_" stringByAppendingString:kind], @"#1C1C1E");
    return WCColorFromHex(hex, [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0]);
}

UIColor *WCButtonTextColor(NSString *kind) {
    NSString *hex = WCConfigString([@"btnText_" stringByAppendingString:kind], WCButtonDefaultTextHex(kind));
    return WCColorFromHex(hex, UIColor.whiteColor);
}

CGFloat WCButtonCornerRadius(NSString *kind) {
    double v = WCConfigDouble([@"btnRadius_" stringByAppendingString:kind], 12.0);
    return (CGFloat)fmax(0.0, fmin(17.0, v));
}

CGFloat WCButtonBackgroundAlpha(NSString *kind) {
    double v = WCConfigDouble([@"btnAlpha_" stringByAppendingString:kind], 1.0);
    return (CGFloat)fmax(0.0, fmin(1.0, v));
}

// Solar bold-duotone button icons (copy=clipboard, save=gallery-download,
// delete=trash-bin-trash), embedded as template images tinted by text color.
UIImage *WCButtonIcon(NSString *kind, CGFloat pointSize) {
    static NSDictionary<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *dict = [NSMutableDictionary dictionary];
        NSDictionary *encoded = @{@"copy": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADbUlEQVR4nO2dQUsVURTHf6eitJIWkWSGFbUpkFq0iL5Bi4jWFQQhkZB+m4jatKh2hYuIvkBQVCgt3ERhZFotglDLIj0tZhYZWtwz45zp3fODB/J4/3t85/fmPt4duBeCIAiCIAiCIAicUNUtqjqiqk9UdV7rZ74c+6qqbvF+v61CVftVdWIdmr4W46ra7/2+AcT7Hyg/jU+Bow2XngBOiMj3huuuYINn8ZLLNN98gGPAkEPdFbRBwLlMawPtmILmgO1O5edFpMepNtAOAepZX0Rce9CGKShrarevqgPASeAIcBDoA3ZSTDObgW3lS7uA7rrrG/kGLJZ/LwA/gDngMzADvAEmgcci8q7OwrUIUNUe4ApwEThcx5gtZhK4BVwXkbmqg1UWoKpngWvA7qpj/WfMAsMiMlZlkErfAao6Ctwjv+ZDMbXeL3tgxnwFqOppYIz4Il8GzojIA0vYJEBVu4FXQCvWU1rALHBIRL6mBq2f3mGi+b/TR7GkkoxVwAVjrpMxLWskT0Gqug+YshTrcBQYEJHplJDlCjhuyOSAYOiNRcCgIZMLycvqFgEHDJlc2J8asAjoM2RyIfkHqUXALkMmF3pTAxYBrjcwWk5ybywCtv37JdmS3BuLgLas4beRrakBi4CNhkwuJPfTIiD31c+/EQKcCQHOJE/PIaBe4gpwJgQ404iAYG2S76+EAGdCgDMhwJkQ4EwIcCYEOBMCnAkBzoQAZ0KAMyHAmRDgTAhwJgQ4EwKcCQHOhABnQoAzIcCZEOBMCHAmBDgTApwJAfWynBqwCEgukhEhwJkQ4EwIcCYEOBMCnGlEwJIhkwuNCPhmyOTCQmrAIiC5SEY0IqDyZqUdzHxqwCLgoyGTCx9SAxYBs4ZMLjQiYMqQyYW3qQGLgJeGTC5MpAYsAp5TbNEYrESBF6mhZAHl/vnjqbkMeCYi71ND1hsyt425TuauJWTdvLuLYvPuvZZ8BzJDsXl38iqB6QoQkUWKzapjXajowSVL86HCPWEReQiMkreEJWBERB5ZB6jjCJNTwE3y285+Ghiq0nyo7xCfbopjAc9TbGDtfj7ZOqHAM+AOcKOciiuxHsdY7aGQMEhxjFVv+dhBcXTVn5ubblrluaaYA36u8twi8AX4VD5eU/wAfS4isRQTBEEQBEEQBEElfgGCTHqtr59O0wAAAABJRU5ErkJggg==", @"save": @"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", @"delete": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAEXUlEQVR4nO2dvYseVRTGfycbo64as2sRDUQLURuVqFjYGatIgo2KxIidIIL4LwRLbeIHimjnV6EpRESIhWlisHEVbRT8IMKywXWjJpus6+pjMe8WLhHemZ1zz8y85wfb7X3Ovfd579yZe+eegSRJkiRJkiRJJg2LrsBGJN0CHAQOANcDVwGXNZRbAc4Cp4APgXfN7Ls26jk4JF0u6bCkP+XHX5JekHRFdHs7haRpSccdO34jJyRdGd3uTiBpStInBTt/nWOStkS3PxxJTwV0/jpPRrc/dBKWtAP4HpgNqsIScKOZ/RYUn+gh+BBxnc8o9oOB8cMNeCQ4PgTXIewSJGkWOA1sjarDiDVgp5ktRQSPHAH7iO98qOqwLyp4pAGHAmNv5PGowCGXIEl3A59Hxf8f9prZ8dJBi48ASbuBo3Sr8wGOSrqrdNBiBki6QdLTwJfA7lJxazALfKZqrWiPpEtKBG30K5T0BPAMsGvMIlupVjX7xCqwPOb/zgNHzOyNukFqGyDpMeDNuuUmhENm9k6dAk0MmAP21C03IcyZ2Z11CjQx4ByQ6+kXZ9nMai1zN5mEf2pQZlL4sW6BJga83KDMpPBS3QJNlgJeA2ao7oJ2Nig/RE4DR4DX6xbc1MOQpJnNlB8KZnYmug5JkiQNcF0Qk3Q1cB9wG3AN1XrLLLDNM+4mWKXaJ14CFoGvgU/N7PfQWtVF0jZJz0taKfuSgwsXJD0np8W51keAJAPeI3iz24H3zezhtkU9DHgA+KBt3Y5wwMw+alPQYz/gUQfNrnCwbUEPA2qtBvaM1nfMPAy41kGzK1zXtqCHAV141cSLqbYFPQzo2mZ7p/EwQA6ag8XDgHMOml3hbNuCHgb067G9Hn+0LZgG1KMXBoQddihAGhBM6ztfaUA9Wm9bGlCPNCCYNCCYNCCYXhgw5Hdk8i4omF6MgDSgBnkJqkdegoJpvW0umyeSVoBLPbQDWTWz1tvkdUpyiCuiLpdWLwOGeBlyaZOXAUOciHMEBNOrETBEA1zmNS8DQnLvOLPoIZoGjI9Lm3ISHp9eTcI5AsYkDRifXz1E04Dx6dUIGOIc0CsDfnHSjcTlNtRrNXQLcIHuHketywowbWatv/ntMgLM7B9gwUM7iHmPzgffpH2nHLVL87OXsKcB3zpql8atLWnAePTSgC8ctUvj1ha3A3WqPpRzBiiSANWRVWDGzM57iLuNADNbBk566RfkhFfng3/q4red9Uvwlqe4d76g7cAPVLmC+sgi1TdmWj+atI7rCBhV/FnPGM4c9ux8KHCqXdIUVfqa/d6xWuYYsN/M1jyDFEkroCp12cfAPSXitcBJ4P4SqcqKfD9g1JC9VFl3XX9Rm2QNeBG4t3d54sZF0s2SXpW0EJIB7uIsSHpF0k2l+yPyM1ZTwO3AHcCtVB+D2EWVFnka2LGhftsZP13M3/z3ULWo3lU6T/VwOD/6+waYA74areAmSZIkSZIkSZK48y9guzrxgwI26QAAAABJRU5ErkJggg=="};
        for (NSString *key in encoded) {
            NSData *data = [[NSData alloc] initWithBase64EncodedString:encoded[key] options:0];
            UIImage *image = [UIImage imageWithData:data];
            if (image) dict[key] = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        cache = dict;
    });
    UIImage *image = cache[kind];
    if (!image) return nil;
    CGFloat scale = image.size.width / MAX(1.0, pointSize);
    return [[UIImage imageWithCGImage:image.CGImage scale:scale orientation:UIImageOrientationUp] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIColor *WCButtonIconColor(NSString *kind) {
    NSString *hex = WCConfigString([@"btnIcon_" stringByAppendingString:kind], @"");
    if (hex.length == 0) return WCButtonTextColor(kind);
    return WCColorFromHex(hex, WCButtonTextColor(kind));
}
CGFloat WCButtonIconScale(void) {
    double v = WCConfigDouble(@"btnIconScale", 1.0);
    return (CGFloat)fmax(0.5, fmin(2.0, v));
}

CGFloat WCButtonTextScale(void) {
    double v = WCConfigDouble(@"btnTextScale", 1.0);
    return (CGFloat)fmax(0.5, fmin(2.0, v));
}

CGFloat WCMockupCornerRadiusPt(void) {
    // 预览每帧都会读，配置读取要同步 CFPreferences，缓存 0.5 秒防抖；
    // 滑杆改完最多半秒后新帧生效。
    static CGFloat cached = 36.0;
    static CFTimeInterval cachedAt = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - cachedAt >= 0.5) {
        cachedAt = now;
        cached = (CGFloat)fmax(0.0, fmin(80.0, WCConfigDouble(@"cornerRadiusPt", 36.0)));
    }
    return cached;
}

// 安全区（开发者模式）：0上写入 1下写入 2右 3左 4匹配带上 5匹配带下，单位%
double SSSafeZonePercent(NSInteger which) {
    static double cached[6] = {25, 25, 3, 0, 14, 86};
    static CFTimeInterval cachedAt = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - cachedAt >= 0.5) {
        cachedAt = now;
        cached[0] = fmax(0, fmin(45, WCConfigDouble(@"safeTopWrite", 25)));
        cached[1] = fmax(0, fmin(45, WCConfigDouble(@"safeBottomWrite", 25)));
        cached[2] = fmax(0, fmin(15, WCConfigDouble(@"safeRight", 2)));
        cached[3] = fmax(0, fmin(15, WCConfigDouble(@"safeLeft", 0)));
        cached[4] = fmax(0, fmin(45, WCConfigDouble(@"safeMatchTop", 14)));
        cached[5] = fmax(55, fmin(100, WCConfigDouble(@"safeMatchBottom", 86)));
        // 安全区不能越过写入区：匹配带至少为 0
        cached[4] = fmin(cached[4], cached[0]);
        cached[5] = fmax(cached[5], 100.0 - cached[1]);
    }
    return (which >= 0 && which < 6) ? cached[which] : 0;
}
