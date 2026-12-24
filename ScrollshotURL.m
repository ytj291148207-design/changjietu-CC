#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>
#import <string.h>

// ScrollshotCC URL trigger. Loaded into SpringBoard and apps; opening any
// ntoria://... (or the alias schemes below) starts the long screenshot flow.
static const char kPCWURLStartNotification[] = "com.ntonia.scrollshotcc.urlstart";

typedef void (*PCWOpenURLBlock)(BOOL success);
typedef void (*PCWOpenURLIMP)(id, SEL, NSURL *, NSDictionary *, PCWOpenURLBlock);
typedef BOOL (*PCWOpenURLLegacyIMP)(id, SEL, NSURL *);
typedef BOOL (*PCWSBOpenURLIMP)(id, SEL, id, NSURL *, NSDictionary *);
typedef BOOL (*PCWLSOneIMP)(id, SEL, NSURL *);
typedef BOOL (*PCWLSTwoIMP)(id, SEL, NSURL *, NSDictionary *);
typedef BOOL (*PCWLSThreeIMP)(id, SEL, NSURL *, NSDictionary *, NSError **);

static PCWOpenURLIMP gOrigOpenURL = NULL;
static PCWOpenURLLegacyIMP gOrigOpenURLLegacy = NULL;
static PCWSBOpenURLIMP gOrigSBOpenURL = NULL;
static PCWLSOneIMP gOrigLSOne = NULL;
static PCWLSTwoIMP gOrigLSTwo = NULL;
static PCWLSThreeIMP gOrigLSThree = NULL;
static int gURLNotifyToken = -1;
static BOOL gURLBootstrapped = NO;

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

static NSString *PCWConfiguredURL(void) {
    CFStringRef domain = CFSTR("com.ntonia.scrollshotcc");
    CFPreferencesAppSynchronize(domain);
    NSString *custom = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(CFSTR("customURL"), domain);
    if (custom.length == 0)
        custom = (__bridge_transfer NSString *)CFPreferencesCopyAppValue(
            CFSTR("customURL"), CFSTR("com.minis.scrollshotcc"));
    if (custom.length == 0) {
        NSDictionary *file = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.plist"];
        id value = file[@"customURL"];
        if ([value isKindOfClass:[NSString class]]) custom = value;
    }
    if (custom.length == 0) {
        NSDictionary *file = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/jb/var/mobile/Library/Preferences/com.ntonia.scrollshotcc.plist"];
        id value = file[@"customURL"];
        if ([value isKindOfClass:[NSString class]]) custom = value;
    }
    custom = [custom stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (custom.length == 0) custom = @"ntonia://cjt";
    return custom;
}

static BOOL PCWIsTriggerURL(NSURL *url) {
    if (!url) return NO;
    if (url.scheme.length == 0 || url.absoluteString.length == 0) return NO;
    NSString *custom = PCWConfiguredURL();
    // Exact custom URL only. Never treat arbitrary ntoria:// links as triggers:
    // Clippa and other tweaks use their own ntoria:// shortcuts (e.g. ntoria://tk).
    BOOL match = [url.absoluteString.lowercaseString isEqualToString:custom.lowercaseString];
    if (match) NSLog(@"[ScrollshotCC] URL trigger matched: %@", url.absoluteString);
    return match;
}

static NSString *PCWCCBundleExecutablePath(void) {
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (dladdr((const void *)&PCWIsTriggerURL, &info) && info.dli_fname) {
        NSString *dylib = [NSString stringWithUTF8String:info.dli_fname];
        NSRange marker = [dylib rangeOfString:@"/Library/MobileSubstrate/DynamicLibraries/"];
        if (marker.location != NSNotFound) {
            NSString *root = [dylib substringToIndex:marker.location];
            NSString *candidate = [root stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
        }
    }
    for (NSString *candidate in @[
             @"/var/jb/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC",
             @"/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC"]) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    return nil;
}

static void PCWStartFromSpringBoard(void) {
    Class moduleClass = NSClassFromString(@"PicsewCC");
    if (!moduleClass) {
        NSString *path = PCWCCBundleExecutablePath();
        if (path.length) dlopen(path.UTF8String, RTLD_NOW | RTLD_GLOBAL);
        moduleClass = NSClassFromString(@"PicsewCC");
    }
    if (!moduleClass) {
        NSLog(@"[ScrollshotCC] URL trigger: unable to load PicsewCC module");
        return;
    }
    id module = [[moduleClass alloc] init];
    if (!module) return;
    ((void (*)(id, SEL, BOOL))objc_msgSend)(module, sel_registerName("setSelected:"), YES);
}

static void PCWTriggerCapture(void) {
    if (PCWIsSpringBoardProcess()) {
        PCWStartFromSpringBoard();
        return;
    }
    // Any app process: ask SpringBoard to run the CC module.
    notify_post(kPCWURLStartNotification);
}

static void PCWOpenURLHook(id self, SEL _cmd, NSURL *url, NSDictionary *options, PCWOpenURLBlock completion) {
    if (PCWIsTriggerURL(url)) {
        PCWTriggerCapture();
        if (completion) completion(YES);
        return;
    }
    if (gOrigOpenURL) gOrigOpenURL(self, _cmd, url, options, completion);
}

static BOOL PCWOpenURLLegacyHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) {
        PCWTriggerCapture();
        return YES;
    }
    return gOrigOpenURLLegacy ? gOrigOpenURLLegacy(self, _cmd, url) : NO;
}

static BOOL PCWSBOpenURLHook(id self, SEL _cmd, id application, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) {
        PCWTriggerCapture();
        return YES;
    }
    return gOrigSBOpenURL ? gOrigSBOpenURL(self, _cmd, application, url, options) : NO;
}

static BOOL PCWLSOneHook(id self, SEL _cmd, NSURL *url) {
    if (PCWIsTriggerURL(url)) { PCWTriggerCapture(); return YES; }
    return gOrigLSOne ? gOrigLSOne(self, _cmd, url) : NO;
}

static BOOL PCWLSTwoHook(id self, SEL _cmd, NSURL *url, NSDictionary *options) {
    if (PCWIsTriggerURL(url)) { PCWTriggerCapture(); return YES; }
    return gOrigLSTwo ? gOrigLSTwo(self, _cmd, url, options) : NO;
}

static BOOL PCWLSThreeHook(id self, SEL _cmd, NSURL *url, NSDictionary *options, NSError **error) {
    if (PCWIsTriggerURL(url)) { PCWTriggerCapture(); return YES; }
    return gOrigLSThree ? gOrigLSThree(self, _cmd, url, options, error) : NO;
}

static void PCWHookMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    *original = method_getImplementation(method);
    method_setImplementation(method, replacement);
}

static void PCWInstallURLHooks(void) {
    if (gURLBootstrapped) return;
    gURLBootstrapped = YES;

    Class appClass = objc_getClass("UIApplication");
    if (appClass) {
        PCWHookMethod(appClass, sel_registerName("openURL:options:completionHandler:"),
                      (IMP)PCWOpenURLHook, (IMP *)&gOrigOpenURL);
        PCWHookMethod(appClass, sel_registerName("openURL:"),
                      (IMP)PCWOpenURLLegacyHook, (IMP *)&gOrigOpenURLLegacy);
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
    }

    if (PCWIsSpringBoardProcess()) {
        Class sbClass = objc_getClass("SpringBoard");
        PCWHookMethod(sbClass, sel_registerName("application:openURL:options:"),
                      (IMP)PCWSBOpenURLHook, (IMP *)&gOrigSBOpenURL);

        notify_register_dispatch(kPCWURLStartNotification, &gURLNotifyToken,
                                 dispatch_get_main_queue(), ^(__unused int token) {
            PCWStartFromSpringBoard();
        });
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
