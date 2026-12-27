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

// Solar bold-duotone button icons (copy=clipboard, save=gallery-download,
// delete=trash-bin-trash), embedded as template images tinted by text color.
UIImage *PCWButtonIcon(NSString *kind, CGFloat pointSize) {
    static NSDictionary<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *dict = [NSMutableDictionary dictionary];
        NSDictionary *encoded = @{@"copy": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAEYklEQVR4nO2dPY8cRRCGn7I5bDBrDNIZsEUIiMAG8SGdROQAOUBOISBGRPAb+CHE5IAQBEh2xucJYxJLdoZ0HFxg8B6C+9grghnL+PBhd3VPV+9OPdLopNNWV2+9u909b496IQiCIAiCIAiCwAlVPaKq76vq16q6qeXZ7Nt+T1WPeL/fplDV06p6eYCiH8QPqnra+30DiHcH+k/jN8ALlVNfBlZEZKty3js45Jm8513qFx/gReAdh7x30IIAb480N9DGEDQFHnFKvykiE6fcQBsCqGd+EXGtQQtD0Kh5oHSDqvoo8DSwDDxON7w8DDwIHAaW/pV76W5t1ERVPwB2gN3+XzvADNgC/gKmwA1gA/hZRP4omb+IAP1S8hW6lcVyiTYrs8TtD8ND//dCVd2gW8J+X2IJmy2Aqj4PvIF9It2m+3Z4YCngMvA6sKKqn4nI1ZwOZM0BqroCvEneKmYjpw+Z5OSeAG/1NTBjFkBVnwPOk7+SupIZn8NPmfECnFfVZ60NmARQ1SW6YafEEm4VWC/QTirrfe5cBLjQ1yQZ6zfgVeC4MXY/M+Aj6oqw3uecFWpvQrcIScY6CZ81xh3EFPgQeBk4A5yk/MS8DfxGN+ysUq74tzgDfJUalCyAqp4AnkyNuw9mwLf9NY88parHReRmSpBlCDpliBkDgqE2FgFOGmLGQvLIYBHgMUPMWDiRGmARwMs6ngeSa2MR4JghZiwk18YigJdvMw8k1yYEKEsVAYrvISwQyXaERYDYRTuYZG/MUkz3feSGCQGcCQGcCQGcCQGcSa6NZUlpEeAwcI7uGdDWrYwp3TbpRdL3DKoIYOEc8FqlXLlMuN3XLxNjqwxBFjyefs6lSp9rCeD6/KeRKn2uJYDnoydWfqyRpNYccLH/e5ZujG2ZW5PwpRrJagkwo5vQUie1hSeMNWdCAGdCAGdCAGdCAGdCAGdCAGe8Nthbckdz3M9svARoyR3NcT+z8RqCWnRHXfrkJUCL7qhLn7wEaNEdreJ+7sdrDmjJHa3qfu7HS4BwR3viPsCZEMCZEMCZEMCZEKAsyfcSFgFavIlqhRDAmeTaWO4DhhCgpjs6pPs5twLUdEeHdD/ndgjycCKHyDm3AnjMK028D4sAe4aYe+Hhjg7hflaZA3bv/ZJkarqjQ7qf26kBFgGSk9wHi+KO7qQGWIagIQRYFJJrYxFg0xAzFpJrEwKUpYoAvxtixkJybSwC/GqIGQvJZ59aBFgjDLm7ocAvqUHJAvTn53scNdw6a6lnhoJ9Q6bF53q8MR0EbhXgOyBZ7QVmivEgcJMAIrILfMowvtC8sQd8LCLJd8GQsScsIteALxi3CHvA5yJy3dpA9tEzqvoMcIFyx9nPCzeBT3KKD4XO/ul/vOAlOjfzVKl2G0TpluFXgNV+KM6ieKFUdUInwhN050wf66+jdO7r/rM1DwFePy+7xX+H0G06y/1v4M/+ukF3A7omItOqPQyCIAiCIAiCYOH4B90bynuSXSd8AAAAAElFTkSuQmCC", @"save": @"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", @"delete": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAFP0lEQVR4nO2d32sdRRTHPydJaZO2aCsaFaqIUKWorVYFH6sgFXxTEan4Jogg4n/gn9CiL6JvgoJSX3ywtiDxQVEUoiIVxWBpozb+aC35nSb5+rA3YNNdubs7Z2fvvfOBC7lDzjkz893Z2T07OxcSiUQikUgkEonEoGGxK7AZSXcAzwCPA7cAO4FtFd0tAbPAWeBD4F0z+ylEPfsOSaOSXpW0LD8uSzomaXvs9rYKSWOSJhw7fjOfSdoRu92tQNKwpFMNdv4GJyUNxW5/dCS9GKHzN3ghdvujTsKSrgWmgN2RqnABuN3M/okUn9hD8EnidT6d2E9EjB9dgKcjx4fIdYh2CpK0G5gBRmLVocMqMG5mF2IEjzkCDhO/8yGrw+FYwWMKcCRi7M08FytwlFOQpAeAL2PFL+CQmU00HbTxESBpD3CcdnU+wHFJB5sO2pgAkm6V9BLwDbCnqbgl2A18rixXdEDSliaCVjoKJT0PvAzc3KXJCFlWs5dYAea7/N/fgKNm9lbZIKUFkPQs8HZZuwHhiJm9U8agigCTwIGydgPCpJndV8agigBzQMqn5zNvZqXS3FUm4TMVbAaFX8oaVBHg9Qo2g8JrZQ2qpALeAHaRXQWNV7DvR2aAo8CbZQ1r3QxJ2lXHvl8ws4ux65BIJBIVcE2ISdoG3AbcAIwBo53PsGfcGqwBi53PAtnkesbMlrwCugggaRh4BHiQdjx0qcMqWer8EzNbC+08uACSDHgK2Bfad2ROm9l7oZ16pKP30n+dD7BP0t7QTj0EuNvBZ1u4K7RDDwFucvDZFrp9/tE1HgL086LX4G3zECD2Yi9PgrfNo7Pa9rC91XgIIAeffYuHACsOPtvCcmiHHgIEr2SL6AkBQuRNhgk7lxhh8k/BBfDI09QRYBh4DNhPdnBMAh+RJcnq+LsXWAe+remv70fAw8BBsgNjqPP3oQD+hjo+6/oLnhVtmwD35JTtD+wvr6xb+l6ArTllOwrKu/GVd+da9aVvGAABFgrKq6QAimy6Xe+ZR98LMFdQXkWAosXARTG6oe8FmC0oDzkCkgD/Q8gR4CHAYg3bXJIA5UgjoAQDK0CdYVrUOVXerhlYAdo+Aoom+m5ovwBmdplsLU0V2nwKWuu0LShejw+rJq2KOmeMcnUd6tjkUfVGLPgVEPgJUHWobiwN3IxR3KF5bCc/nb1I9Uyoy/JELwFiT8Q9cf6H9o0ACDMP9MQVECQBytBTAtQ5BYXIB3kk4ooytbVoowBFVyllBCh6j7lVeSDo31NQT6SioZ0jIMQpqCcyodBOAdo6CQ/MHBBCgIGfA+pUdpH8VEaZPExeLmqZ+vUKjpcAdYfrjzllP5ewn+rSZxl66hQ0T/WcC8AJYPo/36eBUyXsPwZ+3WR/okZ9VnEaAW5r+SW9AlxT0831ZAfJTEX7cbIliX/WrMdFMztW00cunu/wXqK+AHU7rqpwm7kUyM9VeL5O9Jej76b528uxpwBulY6A28HkKcDvjr6bxq0tngJMU+9KqC2sceUVVVDcBDCzFa68lOxVzno8jN/A+53e75z9N4FrG7wF+B6nO8iGWABOewZwFcDMloFPPWM4M9FpgxtNbCvwFdCLPx84BXztHcRdADNbBz4AznnHCsg54P1O3V1pbF8HSSPAo8D9tHdDj3WyEXvSY3uyPBrfWEPSdcBDwJ20Z2ubOeAH4Asza/QOPubPWA2RZStvJNtVcWfnMwps4eq3GbfS/chZ5+qHOktkD3UWyZ47zwJ/AOeB82aWNhlJJBKJRCKRSCQSjfAve4MYSAkhUMoAAAAASUVORK5CYII="};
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
