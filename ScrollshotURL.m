#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>
#import <string.h>
#import <stdlib.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <QuartzCore/QuartzCore.h>

// ScrollshotCC 1.1.4 external trigger tweak (SpringBoard + UIKit apps).
// - URL trigger: ntonia://cjt (or the ntoria://cjt compatibility alias / custom URL) via Shortcuts / Safari / any app.
// - Gestures (SpringBoard): double press volume +/- and long press power button.

static const char kPCWURLStartNotification[] = "com.ntonia.scrollshotcc.urlstart";
static NSString * const kPCWPrefsDomain = @"com.ntonia.scrollshotcc";
static NSString * const kPCWDefaultURL = @"ntonia://cjt";
static const long long kPCWVolumeUpType = 102;
static const long long kPCWVolumeDownType = 103;
static const long long kPCWPowerButtonType = 104;

typedef void (^PCWOpenURLBlock)(BOOL success);
typedef void (*PCWOpenURLIMP)(id, SEL, NSURL *, NSDictionary *, PCWOpenURLBlock);
typedef BOOL (*PCWOpenURLLegacyIMP)(id, SEL, NSURL *);
typedef BOOL (*PCWCanOpenURLIMP)(id, SEL, NSURL *);
typedef BOOL (*PCWCanOpenURLWithOptionsIMP)(id, SEL, NSURL *, NSDictionary *);
typedef BOOL (*PCWSBOpenURLIMP)(id, SEL, id, NSURL *, NSDictionary *);
typedef BOOL (*PCWLSOneIMP)(id, SEL, NSURL *);
typedef BOOL (*PCWLSTwoIMP)(id, SEL, NSURL *, NSDictionary *);
typedef BOOL (*PCWLSThreeIMP)(id, SEL, NSURL *, NSDictionary *, NSError **);
typedef BOOL (*PCWPhysicalButtonIMP)(id, SEL, id);
typedef void (*PCWVolumeButtonIMP)(id, SEL, long long, BOOL);
typedef void (*PCWStartExternalFn)(void);
typedef BOOL (*PCWIsIdleFn)(void);

static PCWOpenURLIMP gOrigOpenURL = NULL;
static PCWOpenURLLegacyIMP gOrigOpenURLLegacy = NULL;
static PCWCanOpenURLIMP gOrigCanOpenURL = NULL;
static PCWCanOpenURLIMP gOrigLSCanOpenURL = NULL;
static PCWCanOpenURLWithOptionsIMP gOrigLSCanOpenURLWithOptions = NULL;
static PCWSBOpenURLIMP gOrigSBOpenURL = NULL;
static PCWLSOneIMP gOrigLSOne = NULL;
static PCWLSTwoIMP gOrigLSTwo = NULL;
static PCWLSThreeIMP gOrigLSThree = NULL;
static PCWLSTwoIMP gOrigLSSensitiveTwo = NULL;
static PCWLSThreeIMP gOrigLSSensitiveThree = NULL;
static int gURLNotifyToken = -1;
static BOOL gURLBootstrapped = NO;

// ---------------------------------------------------------------------------
// Logging (syslog + small file for device diagnostics)
// ---------------------------------------------------------------------------

static NSString * const kPCWURLLogPath = @"/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.url.log";

static void PCWURLLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[ScrollshotCC] %@", message);
    @try {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.dateFormat = @"MM-dd HH:mm:ss.SSS";
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [formatter stringFromDate:[NSDate date]], message];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        int fd = open(kPCWURLLogPath.UTF8String, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            struct stat st;
            if (fstat(fd, &st) == 0 && st.st_size > 32768) {
                close(fd);
                fd = open(kPCWURLLogPath.UTF8String, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            }
            if (fd >= 0) {
                ssize_t ignored = write(fd, data.bytes, data.length);
                (void)ignored;
                close(fd);
            }
        }
    } @catch (__unused NSException *e) {}
}

static BOOL PCWIsSpringBoardProcess(void) {
    static int cached = -1;
    if (cached < 0) {
        // Pure C check: Foundation/NSBundle is not safe to touch from a dyld
        // initializer in system daemons such as AccessibilityUIServer.
        const char *name = getprogname();
        cached = (name && strcmp(name, "SpringBoard") == 0) ? 1 : 0;
    }
    return cached == 1;
}

// ---------------------------------------------------------------------------
// Settings (multi-path; sandboxed apps may not read the file, so defaults are
// always accepted for URL matching and gesture switches default to OFF)
// ---------------------------------------------------------------------------

static id PCWPrefObject(NSString *key) {
    CFStringRef domain = (__bridge CFStringRef)kPCWPrefsDomain;
    CFPreferencesAppSynchronize(domain);
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key, domain);
    if (value) {
        id object = (__bridge_transfer id)value;
        if (object) return object;
    }
    NSArray<NSString *> *paths = @[
        @"/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.plist",
        @"/var/jb/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.plist"
    ];
    for (NSString *path in paths) {
        NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:path];
        if ([dict isKindOfClass:NSDictionary.class] && dict[key]) return dict[key];
    }
    return nil;
}

static BOOL PCWPrefBool(NSString *key) {
    id value = PCWPrefObject(key);
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

static double PCWPrefDouble(NSString *key, double fallback) {
    id value = PCWPrefObject(key);
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : fallback;
}

// ---------------------------------------------------------------------------
// URL matching (normalized: lowercase, trimmed, no trailing slash, query and
// fragment ignored)
// ---------------------------------------------------------------------------

static NSString *PCWNormalizeURLString(NSString *string) {
    if (![string isKindOfClass:NSString.class]) return nil;
    NSString *value = [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) return nil;
    NSString *decoded = value.stringByRemovingPercentEncoding ?: value;
    decoded = [decoded stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURLComponents *components = [NSURLComponents componentsWithString:decoded];
    if (components && components.scheme.length) {
        NSString *scheme = components.scheme.lowercaseString;
        NSString *host = components.host.lowercaseString ?: @"";
        NSString *path = components.path ?: @"";
        while (path.length > 0 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
        if (host.length || path.length) return [NSString stringWithFormat:@"%@://%@%@", scheme, host, path];
        return [NSString stringWithFormat:@"%@://", scheme];
    }
    NSString *lower = decoded.lowercaseString;
    while ([lower hasSuffix:@"/"]) lower = [lower substringToIndex:lower.length - 1];
    return lower;
}

static NSArray<NSString *> *PCWTriggerURLs(void) {
    // 缓存 1 秒：打开 App 的钩子每次都会走到这里（鱿鱼手势开计算器等），
    // 不能每次都同步偏好 + 读 plist 文件卡主线程。
    static NSArray<NSString *> *cached = nil;
    static CFAbsoluteTime cachedAt = 0;
    static NSObject *lock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (cached && now - cachedAt < 1.0) return cached;
        NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
        NSString *normalizedDefault = PCWNormalizeURLString(kPCWDefaultURL);
        if (normalizedDefault.length) [set addObject:normalizedDefault];
        // Accept the 1.1.3 settings typo as a compatibility alias.
        NSString *legacyDefault = PCWNormalizeURLString(@"ntoria://cjt");
        if (legacyDefault.length) [set addObject:legacyDefault];
        id custom = PCWPrefObject(@"customURL");
        if ([custom isKindOfClass:NSString.class]) {
            NSString *normalized = PCWNormalizeURLString(custom);
            if (normalized.length) [set addObject:normalized];
        }
        // Legacy domain used by older builds.
        CFPreferencesAppSynchronize(CFSTR("com.minis.scrollshotcc"));
        NSString *legacy = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("customURL"), CFSTR("com.minis.scrollshotcc"));
        if ([legacy isKindOfClass:NSString.class]) {
            NSString *normalized = PCWNormalizeURLString(legacy);
            if (normalized.length) [set addObject:normalized];
        }
        cached = set.array;
        cachedAt = now;
        return cached;
    }
}

static NSSet<NSString *> *PCWTriggerSchemes(void) {
    NSMutableSet<NSString *> *schemes = [NSMutableSet setWithObjects:@"ntonia", @"ntoria", nil];
    for (NSString *candidate in PCWTriggerURLs()) {
        NSRange range = [candidate rangeOfString:@"://"];
        if (range.location != NSNotFound && range.location > 0)
            [schemes addObject:[candidate substringToIndex:range.location]];
    }
    return schemes;
}

static BOOL PCWIsTriggerURL(NSURL *url) {
    if (!url) return NO;
    // 快路径：绝大多数打开（鱿鱼手势右滑开 AI 计算器、王者跳微信等）
    // scheme 不是触发 scheme，直接放行，不规范化、不碰其他参数。
    NSString *scheme = url.scheme.lowercaseString;
    if (!scheme.length || ![PCWTriggerSchemes() containsObject:scheme]) return NO;
    NSString *normalized = PCWNormalizeURLString(url.absoluteString);
    if (normalized.length == 0) return NO;
    for (NSString *candidate in PCWTriggerURLs()) {
        if ([normalized isEqualToString:candidate]) return YES;
    }
    return NO;
}

// ---------------------------------------------------------------------------
// Capture core loader (CC bundle is loaded once into SpringBoard; calls the
// exported C entry directly instead of depending on a CC module instance)
// ---------------------------------------------------------------------------

static PCWStartExternalFn gStartExternal = NULL;
static PCWIsIdleFn gIsIdleExternal = NULL;

static NSArray<NSString *> *PCWCoreCandidatePaths(void) {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (dladdr((const void *)&PCWCoreCandidatePaths, &info) && info.dli_fname) {
        NSString *dylib = [NSString stringWithUTF8String:info.dli_fname];
        NSRange marker = [dylib rangeOfString:@"/Library/MobileSubstrate/DynamicLibraries/"];
        if (marker.location != NSNotFound) {
            NSString *root = [dylib substringToIndex:marker.location];
            [set addObject:[root stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC"]];
        }
    }
    Class moduleClass = NSClassFromString(@"PicsewCC");
    if (moduleClass) {
        NSString *exe = [NSBundle bundleForClass:moduleClass].executablePath;
        if (exe.length) [set addObject:exe];
    }
    NSArray<NSString *> *parents = @[ @"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application" ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *parent in parents) {
        NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:parent error:nil];
        for (NSString *entry in entries) {
            if (![entry hasPrefix:@".jbroot"]) continue;
            NSString *candidate = [parent stringByAppendingPathComponent:entry];
            candidate = [candidate stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC"];
            [set addObject:candidate];
        }
    }
    [set addObjectsFromArray:@[
        @"/var/jb/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC",
        @"/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC"
    ]];
    return set.array;
}

static void PCWPreloadCCFrameworks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/ControlCenterUIKit.framework/ControlCenterUIKit", RTLD_LAZY | RTLD_GLOBAL);
    });
}

static BOOL PCWEnsureCoreLoaded(void) {
    if (gStartExternal && gIsIdleExternal) return YES;
    PCWPreloadCCFrameworks();
    gStartExternal = (PCWStartExternalFn)dlsym(RTLD_DEFAULT, "PCWStartFromExternalTrigger");
    gIsIdleExternal = (PCWIsIdleFn)dlsym(RTLD_DEFAULT, "PCWIsSessionIdleForTrigger");
    if (gStartExternal && gIsIdleExternal) {
        PCWURLLog(@"core symbols already loaded");
        return YES;
    }
    for (NSString *path in PCWCoreCandidatePaths()) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
        void *handle = dlopen(path.UTF8String, RTLD_NOW | RTLD_GLOBAL);
        if (!handle) {
            const char *err = dlerror();
            PCWURLLog(@"dlopen failed: %@ (%s)", path, err ? err : "?");
            continue;
        }
        PCWURLLog(@"dlopen ok: %@", path);
        gStartExternal = (PCWStartExternalFn)dlsym(handle, "PCWStartFromExternalTrigger");
        gIsIdleExternal = (PCWIsIdleFn)dlsym(handle, "PCWIsSessionIdleForTrigger");
        if (gStartExternal && gIsIdleExternal) return YES;
        PCWURLLog(@"core entry symbols missing after dlopen");
    }
    return NO;
}

static BOOL PCWSessionIdle(void) {
    if (PCWEnsureCoreLoaded() && gIsIdleExternal) return gIsIdleExternal();
    return YES;
}

static void PCWStartFromSpringBoard(NSString *reason) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ PCWStartFromSpringBoard(reason); });
        return;
    }
    if (PCWEnsureCoreLoaded() && gStartExternal) {
        PCWURLLog(@"starting capture via core entry (%@)", reason);
        gStartExternal();
        return;
    }
    // Legacy fallback: instantiate the CC module class directly.
    Class moduleClass = NSClassFromString(@"PicsewCC");
    if (!moduleClass) {
        PCWURLLog(@"unable to load PicsewCC core or class (%@)", reason);
        return;
    }
    id module = [[moduleClass alloc] init];
    if (!module) {
        PCWURLLog(@"module init failed");
        return;
    }
    ((void (*)(id, SEL, BOOL))objc_msgSend)(module, sel_registerName("setSelected:"), YES);
    PCWURLLog(@"started via legacy CC module instance (%@)", reason);
}

static void PCWTriggerCapture(NSString *source) {
    if (PCWIsSpringBoardProcess()) {
        PCWStartFromSpringBoard(source);
        return;
    }
    PCWURLLog(@"posting urlstart notification source=%@", source);
    notify_post(kPCWURLStartNotification);
}

// ---------------------------------------------------------------------------
// URL hooks
// ---------------------------------------------------------------------------

static void PCWOpenURLHook(id self, SEL _cmd, NSURL *url, NSDictionary *options, PCWOpenURLBlock completion) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"UIApplication openURL matched: %@", url.absoluteString);
        PCWTriggerCapture(@"UIApplication openURL:options:");
        if (completion) completion(YES);
        return;
    }
    if (gOrigOpenURL) gOrigOpenURL(self, _cmd, url, options, completion);
    else if (completion) completion(NO);
}

static BOOL PCWOpenURLLegacyHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"UIApplication openURL matched (legacy): %@", url.absoluteString);
        PCWTriggerCapture(@"UIApplication openURL:");
        return YES;
    }
    return gOrigOpenURLLegacy ? gOrigOpenURLLegacy(self, _cmd, url) : NO;
}

static BOOL PCWCanOpenURLHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"canOpenURL -> YES (%@)", NSStringFromClass([self class]));
        return YES;
    }
    return gOrigCanOpenURL ? gOrigCanOpenURL(self, _cmd, url) : NO;
}

static BOOL PCWLSCanOpenURLHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"LS canOpenURL -> YES");
        return YES;
    }
    return gOrigLSCanOpenURL ? gOrigLSCanOpenURL(self, _cmd, url) : NO;
}

static BOOL PCWLSCanOpenURLWithOptionsHook(id self, SEL _cmd, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"LS canOpenURL:withOptions: -> YES");
        return YES;
    }
    return gOrigLSCanOpenURLWithOptions ? gOrigLSCanOpenURLWithOptions(self, _cmd, url, options) : NO;
}

static BOOL PCWSBOpenURLHook(id self, SEL _cmd, id application, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) {
        PCWURLLog(@"SpringBoard application:openURL:options: matched: %@", url.absoluteString);
        PCWTriggerCapture(@"SpringBoard application:openURL:options:");
        return YES;
    }
    return gOrigSBOpenURL ? gOrigSBOpenURL(self, _cmd, application, url, options) : NO;
}

static BOOL PCWLSOneHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) { PCWURLLog(@"LS openURL matched: %@", url.absoluteString); PCWTriggerCapture(@"LS openURL:"); return YES; }
    return gOrigLSOne ? gOrigLSOne(self, _cmd, url) : NO;
}

static BOOL PCWLSTwoHook(id self, SEL _cmd, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) { PCWURLLog(@"LS openURL:withOptions: matched: %@", url.absoluteString); PCWTriggerCapture(@"LS openURL:withOptions:"); return YES; }
    return gOrigLSTwo ? gOrigLSTwo(self, _cmd, url, options) : NO;
}

static BOOL PCWLSThreeHook(id self, SEL _cmd, NSURL *url, NSDictionary *options, NSError **error) {
    if (PCWIsTriggerURL(url)) { PCWURLLog(@"LS openURL:withOptions:error: matched: %@", url.absoluteString); PCWTriggerCapture(@"LS openURL:withOptions:error:"); return YES; }
    return gOrigLSThree ? gOrigLSThree(self, _cmd, url, options, error) : NO;
}

static BOOL PCWLSSensitiveTwoHook(id self, SEL _cmd, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) { PCWURLLog(@"LS openSensitiveURL:withOptions: matched: %@", url.absoluteString); PCWTriggerCapture(@"LS openSensitiveURL:withOptions:"); return YES; }
    return gOrigLSSensitiveTwo ? gOrigLSSensitiveTwo(self, _cmd, url, options) : NO;
}

static BOOL PCWLSSensitiveThreeHook(id self, SEL _cmd, NSURL *url, NSDictionary *options, NSError **error) {
    if (PCWIsTriggerURL(url)) { PCWURLLog(@"LS openSensitiveURL:withOptions:error: matched: %@", url.absoluteString); PCWTriggerCapture(@"LS openSensitiveURL:withOptions:error:"); return YES; }
    return gOrigLSSensitiveThree ? gOrigLSSensitiveThree(self, _cmd, url, options, error) : NO;
}

// 钩子参数/返回值一律 void* 原样透传：ARC 不 retain/release 参数，
// 也不把原方法的 void/BOOL 返回寄存器当对象 retain（见泛型钩子处注释）。
typedef void *(*PCWGenericTwoIMP)(id, SEL, void *, void *);
typedef void *(*PCWGenericFourIMP)(id, SEL, void *, void *, void *, void *);
static PCWGenericTwoIMP gOrigFBOpenTwo = NULL;
static PCWGenericFourIMP gOrigFBOpenFour = NULL;
static BOOL PCWLooksLikeObject(void *obj) {
    uintptr_t v = (uintptr_t)obj;
    return v > 0x100000000ULL && (v & 0x7) == 0;
}
// 只看打开方法的首参、只做浅判断，绝不递归翻 options 字典/数组：
// 鱿鱼手势开计算器等正常打开的 options 里塞什么都与我们无关，
// 递归遍历既慢（每个字符串都触发偏好读取）又可能碰到不该碰的对象。
// 首参只可能是触发 URL（NSURL/URL 字符串）、触发 App 的 bundleId
// 字符串，或 App 对象（activateApplication: 的 SBApplication）。
static BOOL PCWFirstArgIsTrigger(void *ptr) {
    if (!PCWLooksLikeObject(ptr)) return NO;
    __unsafe_unretained id obj = (__bridge id)ptr;
    if ([obj isKindOfClass:NSURL.class]) return PCWIsTriggerURL(obj);
    if ([obj isKindOfClass:NSString.class]) {
        if ([obj isEqualToString:@"com.ntonia.scrollshottrigger"]) return YES;
        if ([obj containsString:@"://"]) return PCWIsTriggerURL([NSURL URLWithString:obj]);
        return NO; // 普通 bundleId 直接放行，不当 URL 解析
    }
    NSString *cn = NSStringFromClass([obj class]);
    if ([cn hasPrefix:@"SBApplication"] || [cn hasPrefix:@"FBApplication"] || [cn hasPrefix:@"LSApplication"]) {
        if ([obj respondsToSelector:@selector(bundleIdentifier)]) {
            __unsafe_unretained id b = [(id)obj bundleIdentifier];
            if (PCWLooksLikeObject((__bridge void *)b) && [b isKindOfClass:NSString.class])
                return [b isEqualToString:@"com.ntonia.scrollshottrigger"];
        }
    }
    return NO;
}
static NSMutableDictionary<NSString *, NSValue *> *gPCWFBOrig = nil;
static IMP PCWFBOrigFor(id self, SEL _cmd) {
    // 沿类链查找：子类实例命中父类钩子时取父类原 IMP，
    // 绝不按 selector 名回退到别的类的实现（iOS 15-17 类层级不同会串）。
    for (Class c = [self class]; c; c = class_getSuperclass(c)) {
        NSValue *v = gPCWFBOrig[[NSString stringWithFormat:@"%@|%@", NSStringFromClass(c), NSStringFromSelector(_cmd)]];
        if (v) return (IMP)v.pointerValue;
    }
    return NULL;
}
static void PCWCallCompletion(void *ptr) {
    if (!PCWLooksLikeObject(ptr)) return;
    __unsafe_unretained id c = (__bridge id)ptr;
    if ([c isKindOfClass:NSClassFromString(@"NSBlock")])
        // 打开类 completion 多为 (BOOL) 或 (BOOL, NSError *)：多传一个
        // nil 无害，少传会让 block 读到垃圾寄存器。
        ((void (^)(BOOL, id))c)(YES, nil);
}
// FB 钩子同样 void* 返回原样透传 x0：原方法可能返回 BOOL（YES=0x1），
// 声明 void 时 x0 不保证保留、声明 id 时 ARC 会 objc_retain(0x1) 崩
// （2026-12-29 22:07 鱿鱼 launchApplicationWithIdentifier:suspended:
// 与 22:09 ios-mcp openURL: 两份 .ips 均为 retain 0x1）。
static void *PCWFBOpenTwoHook(id self, SEL _cmd, void *a, void *b) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"FB open matched %@", NSStringFromSelector(_cmd)); PCWTriggerCapture(@"FB open"); return NULL; }
    IMP orig = PCWFBOrigFor(self, _cmd);
    if (orig) return ((PCWGenericTwoIMP)orig)(self, _cmd, a, b);
    if (gOrigFBOpenTwo) return gOrigFBOpenTwo(self, _cmd, a, b);
    return NULL;
}
typedef void *(*PCWGenericThreeIMP)(id, SEL, void *, void *, void *);
static PCWGenericThreeIMP gOrigFBOpenThree = NULL;
static void *PCWFBOpenThreeHook(id self, SEL _cmd, void *a, void *b, void *c) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"FB open3 matched %@", NSStringFromSelector(_cmd)); PCWTriggerCapture(@"FB open"); PCWCallCompletion(c); return NULL; }
    IMP orig = PCWFBOrigFor(self, _cmd);
    if (orig) return ((PCWGenericThreeIMP)orig)(self, _cmd, a, b, c);
    if (gOrigFBOpenThree) return gOrigFBOpenThree(self, _cmd, a, b, c);
    return NULL;
}
static void *PCWFBOpenFourHook(id self, SEL _cmd, void *a, void *b, void *c, void *d) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"FB open4 matched %@", NSStringFromSelector(_cmd)); PCWTriggerCapture(@"FB open"); PCWCallCompletion(d); return NULL; }
    IMP orig = PCWFBOrigFor(self, _cmd);
    if (orig) return ((PCWGenericFourIMP)orig)(self, _cmd, a, b, c, d);
    if (gOrigFBOpenFour) return gOrigFBOpenFour(self, _cmd, a, b, c, d);
    return NULL;
}


// 泛型钩子的参数全是 id，ARC 会在函数入口对 id 参数做 retain，
// 函数体里的 PCWLooksLikeObject 守卫根本来不及执行：
// launchApplicationWithIdentifier:suspended: 的 BOOL 参数（YES=0x1）
// 就这样被 objc_retain(0x1) 崩掉 SpringBoard（2026-12-29 .ips，
// StayAliveLite 调用，iOS 15.4.1 roothide 注销安全模式）。
// 所以装钩子前必须按 type encoding 严格校验：返回值与每个参数
// 都必须是对象（@/@?/#），混有 BOOL/整数/结构体/指针的方法一律不钩。
static BOOL PCWSkipTypeEncoding(const char **pp) {
    const char *p = *pp;
    while (*p == 'r' || *p == 'n' || *p == 'N' || *p == 'o' || *p == 'O' || *p == 'R' || *p == 'V') p++;
    if (!*p) return NO;
    if (*p == '@') {
        p++;
        if (*p == '?') p++;
        else if (*p == '"') { p++; while (*p && *p != '"') p++; if (*p == '"') p++; }
    } else if (*p == '{' || *p == '(' || *p == '[') {
        char open = *p, close = (open == '{') ? '}' : (open == '(') ? ')' : ']';
        int depth = 0;
        while (*p) {
            if (*p == '"') { p++; while (*p && *p != '"') p++; if (*p) p++; continue; }
            if (*p == open) depth++;
            else if (*p == close && --depth == 0) { p++; break; }
            p++;
        }
        if (depth != 0) return NO;
    } else if (*p == '^') {
        p++;
        if (!PCWSkipTypeEncoding(&p)) return NO;
    } else {
        p++; // 标量/SEL/Class 等单字符编码
    }
    while (*p >= '0' && *p <= '9') p++; // 栈偏移
    *pp = p;
    return YES;
}
static BOOL PCWMethodSignatureIsObjectOnly(Method method, NSUInteger expectedArgs) {
    const char *enc = method_getTypeEncoding(method);
    if (!enc) return NO;
    const char *p = enc;
    // 返回值只接受 void/对象/BOOL（钩子返回 void* 原样透传 x0，ARC 不 retain）
    if (*p != 'v' && *p != '@' && *p != 'B') return NO;
    if (!PCWSkipTypeEncoding(&p)) return NO;
    // self 必须是 @、_cmd 必须是 :
    if (*p != '@' || !PCWSkipTypeEncoding(&p)) return NO;
    if (*p != ':' || !PCWSkipTypeEncoding(&p)) return NO;
    NSUInteger args = 0;
    while (*p) {
        const char *argStart = p;
        while (*argStart == 'r' || *argStart == 'n' || *argStart == 'N' || *argStart == 'o' ||
               *argStart == 'O' || *argStart == 'R' || *argStart == 'V') argStart++;
        if (*argStart != '@' && *argStart != '#') return NO; // 非对象参数绝不钩
        if (!PCWSkipTypeEncoding(&p)) return NO;
        args++;
    }
    return args == expectedArgs;
}

// iOS16 快捷指令打开路径泛型拦截：扫描打开服务类 open/activate 方法，
// 参数含触发 App/URL 即原地触发不打开 App；其余原样放行。
// launchApplication* 传 bundleId+BOOL、不含 URL，钩它无用只会崩，已删。
static NSMutableDictionary<NSString *, NSValue *> *gPCWGenericOrig = nil;
static IMP PCWGenericOrigFor(id self, SEL _cmd) {
    for (Class c = [self class]; c; c = class_getSuperclass(c)) {
        NSValue *v = gPCWGenericOrig[[NSString stringWithFormat:@"%@|%@", NSStringFromClass(c), NSStringFromSelector(_cmd)]];
        if (v) return (IMP)v.pointerValue;
    }
    return NULL;
}
// 按真实参数个数分钩子：少参方法绝不读多余寄存器（垃圾值会被
// 当对象 retain 崩，如截屏 Ditto 预热的 0x2780）。
// 返回值/参数全 void*：旧版钩子声明返回 id，ARC 会把原方法的
// void/BOOL 返回寄存器当对象 objc_autoreleaseReturnValue——鱿鱼手势
// 右滑开 AI 计算器走 activate/open 路径时 x0 残值不是对象，
// 与 ScrollshotURL 同装即安全模式，关任一都没事（2026-12-29 群反馈）。
// 现在只看首参是否 ntonia 触发，其余参数与返回值原样透传不碰。
static void *PCWGenericOpenHook1(id self, SEL _cmd, void *a) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"generic open matched %@ %@", NSStringFromClass([self class]), NSStringFromSelector(_cmd)); PCWTriggerCapture(@"generic open"); return NULL; }
    IMP orig = PCWGenericOrigFor(self, _cmd);
    return orig ? ((void *(*)(id, SEL, void *))orig)(self, _cmd, a) : NULL;
}
static void *PCWGenericOpenHook2(id self, SEL _cmd, void *a, void *b) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"generic open matched %@ %@", NSStringFromClass([self class]), NSStringFromSelector(_cmd)); PCWTriggerCapture(@"generic open"); if ([NSStringFromSelector(_cmd) containsString:@"completion"]) PCWCallCompletion(b); return NULL; }
    IMP orig = PCWGenericOrigFor(self, _cmd);
    return orig ? ((void *(*)(id, SEL, void *, void *))orig)(self, _cmd, a, b) : NULL;
}
static void *PCWGenericOpenHook3(id self, SEL _cmd, void *a, void *b, void *c) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"generic open matched %@ %@", NSStringFromClass([self class]), NSStringFromSelector(_cmd)); PCWTriggerCapture(@"generic open"); if ([NSStringFromSelector(_cmd) containsString:@"completion"]) PCWCallCompletion(c); return NULL; }
    IMP orig = PCWGenericOrigFor(self, _cmd);
    return orig ? ((void *(*)(id, SEL, void *, void *, void *))orig)(self, _cmd, a, b, c) : NULL;
}
static void *PCWGenericOpenHook4(id self, SEL _cmd, void *a, void *b, void *c, void *d) {
    if (PCWFirstArgIsTrigger(a)) { PCWURLLog(@"generic open matched %@ %@", NSStringFromClass([self class]), NSStringFromSelector(_cmd)); PCWTriggerCapture(@"generic open"); if ([NSStringFromSelector(_cmd) containsString:@"completion"]) PCWCallCompletion(d); return NULL; }
    IMP orig = PCWGenericOrigFor(self, _cmd);
    return orig ? ((void *(*)(id, SEL, void *, void *, void *, void *))orig)(self, _cmd, a, b, c, d) : NULL;
}
static void PCWInstallGenericOpenHooks(void) {
    if (!gPCWGenericOrig) gPCWGenericOrig = [NSMutableDictionary dictionary];
    // 只扫打开服务与激活入口：SBWorkspace/FBWorkspace/SBSceneManager 等
    // scene 内部路径与 ntonia 触发无关，系统/鱿鱼切换 App 常走，钩了只增冲突面。
    for (NSString *cn in @[@"FBSystemService", @"FBSOpenApplicationService", @"SBApplicationController", @"SBUIController", @"SpringBoard"]) {
        Class fc = objc_getClass(cn.UTF8String);
        if (!fc) continue;
        unsigned int count = 0;
        Method *methods = class_copyMethodList(fc, &count);
        for (unsigned int i = 0; i < count; i++) {
            SEL sel = method_getName(methods[i]);
            NSString *sn = NSStringFromSelector(sel);
            NSString *low = sn.lowercaseString;
            if (![low hasPrefix:@"openapplication"] && ![low hasPrefix:@"openurl"] && ![low hasPrefix:@"activateapplication"]) continue;
            if ([low containsString:@"canopen"] || [low containsString:@"isopen"]) continue;
            NSUInteger args = [[sn componentsSeparatedByString:@":"] count] - 1;
            if (args == 0 || args > 4) continue;
            if (!PCWMethodSignatureIsObjectOnly(methods[i], args)) continue;
            NSString *key = [NSString stringWithFormat:@"%@|%@", cn, sn];
            if (gPCWGenericOrig[key]) continue;
            if (gPCWFBOrig[key]) continue; // 已被显式 FB 钩子包裹，绝不双层钩同一方法
            gPCWGenericOrig[key] = [NSValue valueWithPointer:(void *)method_getImplementation(methods[i])];
            IMP hook = args == 1 ? (IMP)PCWGenericOpenHook1 : args == 2 ? (IMP)PCWGenericOpenHook2 : args == 3 ? (IMP)PCWGenericOpenHook3 : (IMP)PCWGenericOpenHook4;
            method_setImplementation(methods[i], hook);
            PCWURLLog(@"generic hook %@ %@", cn, sn);
        }
        free(methods);
    }
}

static BOOL PCWMethodDefinedInClass(Class cls, SEL sel) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == sel) { found = YES; break; }
    }
    free(methods);
    return found;
}
static void PCWHookFB(Class cls, NSString *sn, IMP replacement) {
    Method method = class_getInstanceMethod(cls, sel_registerName(sn.UTF8String));
    if (!method) return;
    // 继承来的方法绝不在子类名下重复钩：method_setImplementation 改的是
    // 父类实现，第二次钩会把自己的钩子存成 orig 造成无限递归。
    // 父类若在钩子名单里，其钩子已覆盖子类实例（orig 沿类链查找）。
    if (!PCWMethodDefinedInClass(cls, sel_registerName(sn.UTF8String))) {
        PCWURLLog(@"FB hook skipped (inherited) %@ %@", NSStringFromClass(cls), sn);
        return;
    }
    NSUInteger args = [[sn componentsSeparatedByString:@":"] count] - 1;
    if (!PCWMethodSignatureIsObjectOnly(method, args)) {
        PCWURLLog(@"FB hook skipped (non-object args) %@ %@", NSStringFromClass(cls), sn);
        return;
    }
    if (!gPCWFBOrig) gPCWFBOrig = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), sn];
    if (gPCWFBOrig[key]) return;
    gPCWFBOrig[key] = [NSValue valueWithPointer:(void *)method_getImplementation(method)];
    method_setImplementation(method, replacement);
}
static void PCWHookMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) {
        PCWURLLog(@"hook skipped: -[%@ %@] not found", NSStringFromClass(cls), NSStringFromSelector(sel));
        return;
    }
    if (original) *original = method_getImplementation(method);
    method_setImplementation(method, replacement);
}

// ---------------------------------------------------------------------------
// Gesture triggers (SpringBoard only)
// ---------------------------------------------------------------------------

static PCWVolumeButtonIMP gOrigVolumeButton = NULL;
static PCWPhysicalButtonIMP gOrigPhysicalButton = NULL;
static BOOL gVolumeHookInstalled = NO;
static BOOL gPendingVolActive = NO;
static long long gPendingVolType = 0;
static BOOL gPendingVolUpSeen = NO;
static NSUInteger gPendingVolGen = 0;
static NSInteger gSwallowVolUp[2] = { 0, 0 };
static BOOL gPowerDownActive = NO;
static NSUInteger gPowerGen = 0;
static CFTimeInterval gFallbackLastVolume[2] = { 0, 0 };

static BOOL PCWDeviceIsLocked(void) {
    Class lockManagerClass = objc_getClass("SBLockScreenManager");
    if (!lockManagerClass) return NO;
    id manager = nil;
    SEL sharedIfExists = sel_registerName("sharedInstanceIfExists");
    SEL shared = sel_registerName("sharedInstance");
    if ([(id)lockManagerClass respondsToSelector:sharedIfExists]) manager = ((id (*)(id, SEL))objc_msgSend)((id)lockManagerClass, sharedIfExists);
    else if ([(id)lockManagerClass respondsToSelector:shared]) manager = ((id (*)(id, SEL))objc_msgSend)((id)lockManagerClass, shared);
    if (!manager) return NO;
    SEL lockedSel = sel_registerName("isUILocked");
    if (![(id)manager respondsToSelector:lockedSel]) lockedSel = sel_registerName("isLocked");
    if ([(id)manager respondsToSelector:lockedSel]) return ((BOOL (*)(id, SEL))objc_msgSend)(manager, lockedSel);
    return NO;
}

static void PCWTriggerGesture(NSString *name) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (PCWDeviceIsLocked()) {
            PCWURLLog(@"gesture %@ ignored (device locked)", name);
            return;
        }
        if (!PCWSessionIdle()) {
            PCWURLLog(@"gesture %@ ignored (session busy)", name);
            return;
        }
        PCWURLLog(@"gesture triggered: %@", name);
        PCWStartFromSpringBoard([NSString stringWithFormat:@"gesture %@", name]);
    });
}

static void PCWVolumeButtonHook(id self, SEL _cmd, long long type, BOOL isDown) {
    PCWVolumeButtonIMP orig = gOrigVolumeButton;
    if (!orig) return;
    if (type != kPCWVolumeUpType && type != kPCWVolumeDownType) {
        orig(self, _cmd, type, isDown);
        return;
    }
    NSInteger idx = (type == kPCWVolumeUpType) ? 0 : 1;
    NSString *key = (type == kPCWVolumeUpType) ? @"gestureVolumeUp" : @"gestureVolumeDown";
    BOOL enabled = PCWPrefBool(key);
    if (!enabled || !PCWSessionIdle()) {
        if (gPendingVolActive && gPendingVolType == type) {
            gPendingVolGen++;
            gPendingVolActive = NO;
            gPendingVolType = 0;
            gPendingVolUpSeen = NO;
        }
        orig(self, _cmd, type, isDown);
        return;
    }
    if (isDown) {
        if (gPendingVolActive && gPendingVolType == type) {
            BOOL firstUpSeen = gPendingVolUpSeen;
            gPendingVolActive = NO;
            gPendingVolType = 0;
            gPendingVolUpSeen = NO;
            gPendingVolGen++;
            gSwallowVolUp[idx] += (firstUpSeen ? 0 : 1) + 1;
            PCWTriggerGesture(type == kPCWVolumeUpType ? @"volume+ double" : @"volume- double");
            return;
        }
        gPendingVolType = type;
        gPendingVolActive = YES;
        gPendingVolUpSeen = NO;
        NSUInteger generation = ++gPendingVolGen;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!gPendingVolActive || gPendingVolGen != generation || gPendingVolType != type) return;
            BOOL upSeen = gPendingVolUpSeen;
            gPendingVolActive = NO;
            gPendingVolType = 0;
            gPendingVolUpSeen = NO;
            orig(self, _cmd, type, YES);
            if (upSeen) orig(self, _cmd, type, NO);
        });
        return;
    }
    if (gPendingVolActive && gPendingVolType == type) {
        gPendingVolUpSeen = YES;
        return;
    }
    if (gSwallowVolUp[idx] > 0) {
        gSwallowVolUp[idx] -= 1;
        return;
    }
    orig(self, _cmd, type, isDown);
}

static void PCWPhysicalButtonHook(id self, SEL _cmd, id event) {
    @try {
        if ([event respondsToSelector:@selector(allPresses)]) {
            NSSet *presses = ((NSSet *(*)(id, SEL))objc_msgSend)(event, sel_registerName("allPresses"));
            for (id press in presses) {
                NSInteger pressType = ((NSInteger (*)(id, SEL))objc_msgSend)(press, sel_registerName("type"));
                // Physical-button presses report force 0; phase carries
                // began/ended. Using force meant lock long-press never fired.
                NSInteger phase = ((NSInteger (*)(id, SEL))objc_msgSend)(press, sel_registerName("phase"));
                BOOL down = (phase == 0 || phase == 1 || phase == 2);
                if (pressType == kPCWPowerButtonType) {
                    if (down) {
                        if (gPowerDownActive) continue;
                        gPowerDownActive = YES;
                        NSUInteger generation = ++gPowerGen;
                        if (PCWPrefBool(@"gestureLockLongPress")) {
                            double duration = PCWPrefDouble(@"gestureLockDuration", 0.8);
                            if (duration < 0.3) duration = 0.3;
                            if (duration > 2.0) duration = 2.0;
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                if (!gPowerDownActive || gPowerGen != generation) return;
                                gPowerDownActive = NO;
                                PCWURLLog(@"lock button long press detected (%.2f s)", duration);
                                PCWTriggerGesture(@"lock long press");
                            });
                        }
                    } else {
                        gPowerDownActive = NO;
                        gPowerGen++;
                    }
                } else if (!gVolumeHookInstalled && down && (pressType == kPCWVolumeUpType || pressType == kPCWVolumeDownType)) {
                    // Fallback detection if SBVolumeControl hook is unavailable.
                    NSString *key = (pressType == kPCWVolumeUpType) ? @"gestureVolumeUp" : @"gestureVolumeDown";
                    if (PCWPrefBool(key)) {
                        NSInteger idx = (pressType == kPCWVolumeUpType) ? 0 : 1;
                        CFTimeInterval now = CACurrentMediaTime();
                        if (gFallbackLastVolume[idx] > 0 && now - gFallbackLastVolume[idx] < 0.45) {
                            gFallbackLastVolume[idx] = 0;
                            PCWTriggerGesture(idx == 0 ? @"volume+ double (fallback)" : @"volume- double (fallback)");
                        } else {
                            gFallbackLastVolume[idx] = now;
                        }
                    }
                }
            }
        }
    } @catch (__unused NSException *e) {}
    if (gOrigPhysicalButton) gOrigPhysicalButton(self, _cmd, event);
}

static void PCWInstallGestureHooks(void) {
    Class volumeClass = objc_getClass("SBVolumeControl");
    if (volumeClass) {
        Method method = class_getInstanceMethod(volumeClass, sel_registerName("handleVolumeButtonWithType:down:"));
        if (method) {
            gOrigVolumeButton = (PCWVolumeButtonIMP)method_getImplementation(method);
            method_setImplementation(method, (IMP)PCWVolumeButtonHook);
            gVolumeHookInstalled = YES;
            PCWURLLog(@"volume gesture hook installed");
        } else {
            PCWURLLog(@"SBVolumeControl handleVolumeButtonWithType:down: not found (fallback enabled)");
        }
    } else {
        PCWURLLog(@"SBVolumeControl class not found (fallback enabled)");
    }
    Class sbClass = objc_getClass("SpringBoard");
    if (sbClass) {
        Method method = class_getInstanceMethod(sbClass, sel_registerName("_handlePhysicalButtonEvent:"));
        if (method) {
            gOrigPhysicalButton = (PCWPhysicalButtonIMP)method_getImplementation(method);
            method_setImplementation(method, (IMP)PCWPhysicalButtonHook);
            PCWURLLog(@"physical button hook installed");
        } else {
            PCWURLLog(@"_handlePhysicalButtonEvent: not found");
        }
    }
}

// ---------------------------------------------------------------------------
// Bootstrap
// ---------------------------------------------------------------------------

static void PCWInstallURLHooks(void) {
    if (gURLBootstrapped) return;
    gURLBootstrapped = YES;
    PCWURLLog(@"installing hooks process=%@", [NSProcessInfo processInfo].processName);

    Class appClass = objc_getClass("UIApplication");
    if (appClass) {
        PCWHookMethod(appClass, sel_registerName("openURL:options:completionHandler:"), (IMP)PCWOpenURLHook, (IMP *)&gOrigOpenURL);
        PCWHookMethod(appClass, sel_registerName("openURL:"), (IMP)PCWOpenURLLegacyHook, (IMP *)&gOrigOpenURLLegacy);
        PCWHookMethod(appClass, sel_registerName("canOpenURL:"), (IMP)PCWCanOpenURLHook, (IMP *)&gOrigCanOpenURL);
    }

    Class lsClass = objc_getClass("LSApplicationWorkspace");
    if (!lsClass) {
        dlopen("/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY | RTLD_GLOBAL);
        lsClass = objc_getClass("LSApplicationWorkspace");
    }
    if (lsClass) {
        PCWHookMethod(lsClass, sel_registerName("openURL:"), (IMP)PCWLSOneHook, (IMP *)&gOrigLSOne);
        PCWHookMethod(lsClass, sel_registerName("openURL:withOptions:"), (IMP)PCWLSTwoHook, (IMP *)&gOrigLSTwo);
        PCWHookMethod(lsClass, sel_registerName("openURL:withOptions:error:"), (IMP)PCWLSThreeHook, (IMP *)&gOrigLSThree);
        PCWHookMethod(lsClass, sel_registerName("openSensitiveURL:withOptions:"), (IMP)PCWLSSensitiveTwoHook, (IMP *)&gOrigLSSensitiveTwo);
        PCWHookMethod(lsClass, sel_registerName("openSensitiveURL:withOptions:error:"), (IMP)PCWLSSensitiveThreeHook, (IMP *)&gOrigLSSensitiveThree);
        PCWHookMethod(lsClass, sel_registerName("canOpenURL:"), (IMP)PCWLSCanOpenURLHook, (IMP *)&gOrigLSCanOpenURL);
        PCWHookMethod(lsClass, sel_registerName("canOpenURL:withOptions:"), (IMP)PCWLSCanOpenURLWithOptionsHook, (IMP *)&gOrigLSCanOpenURLWithOptions);
    } else {
        PCWURLLog(@"LSApplicationWorkspace class not found");
    }

    if (PCWIsSpringBoardProcess()) {
        Class sbClass = objc_getClass("SpringBoard");
        PCWHookMethod(sbClass, sel_registerName("application:openURL:options:"), (IMP)PCWSBOpenURLHook, (IMP *)&gOrigSBOpenURL);
        for (NSString *cn in @[@"FBSystemService", @"FBSOpenApplicationService", @"SBApplicationController"]) {
            Class fc = objc_getClass(cn.UTF8String);
            if (!fc) continue;
            for (NSString *sn in @[@"openURL:options:", @"openURL:withOptions:"]) PCWHookFB(fc, sn, (IMP)PCWFBOpenTwoHook);
            for (NSString *sn in @[@"openApplication:options:completion:", @"openURL:options:completion:", @"openURL:withOptions:completion:"]) PCWHookFB(fc, sn, (IMP)PCWFBOpenThreeHook);
            for (NSString *sn in @[@"openURL:options:originator:completion:", @"openApplication:options:originator:completion:", @"openURL:withOptions:originator:completion:"]) PCWHookFB(fc, sn, (IMP)PCWFBOpenFourHook);
        }
        PCWInstallGestureHooks();

        notify_register_dispatch(kPCWURLStartNotification, &gURLNotifyToken,
                                 dispatch_get_main_queue(), ^(__unused int token) {
            PCWURLLog(@"SpringBoard received urlstart notification");
            PCWStartFromSpringBoard(@"urlstart notification");
        });
        // 截图工具真联动：start 触发长截图（等同控制中心），ping 回 alive 供预检安装
        static int gLinkStartToken, gLinkPingToken;
        notify_register_dispatch("com.netskao.scrollshot.start", &gLinkStartToken,
                                 dispatch_get_main_queue(), ^(__unused int token) {
            PCWURLLog(@"link start received");
            PCWStartFromSpringBoard(@"screenshottools link");
        });
        notify_register_dispatch("com.netskao.scrollshot.ping", &gLinkPingToken,
                                 dispatch_get_main_queue(), ^(__unused int token) {
            notify_post("com.netskao.scrollshot.alive");
        });
        notify_post("com.netskao.scrollshot.alive");
        PCWInstallGenericOpenHooks();
        PCWURLLog(@"SpringBoard notify listener registered");
    }
}

__attribute__((constructor)) static void PCWURLInit(void) {
    // Never touch ObjC/Foundation here: this runs inside every injected
    // process during dlopen, including daemons without a loaded UIKit state.
    // Hop to the main queue and install hooks once the process is up.
    dispatch_async(dispatch_get_main_queue(), ^{
        @autoreleasepool {
            PCWInstallURLHooks();
        }
    });
}
