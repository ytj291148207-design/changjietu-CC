#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "WCShared.h"
#import "WCConfig.h"

#pragma mark - Swizzle helper

static NSMutableSet<NSString *> *gWCSwizzledKeys = nil;

// Swizzles `sel` on `cls` only. The old version used
// class_getInstanceMethod + method_setImplementation unconditionally, which
// rewrites the *superclass* implementation when the subclass merely inherits
// the method (common for app/scene delegate callbacks) and can break other
// plugins that hooked the same superclass. Add an override on the subclass
// instead when it does not implement the selector directly.
static void WCSwizzle(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !sel || !replacement) return;
    if (!gWCSwizzledKeys) gWCSwizzledKeys = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if ([gWCSwizzledKeys containsObject:key]) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    [gWCSwizzledKeys addObject:key];
    if (original) *original = method_getImplementation(method);

    BOOL direct = NO;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == sel) { direct = YES; break; }
    }
    if (methods) free(methods);

    if (direct) {
        method_setImplementation(method, replacement);
    } else if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        method_setImplementation(method, replacement);
    }
}

#pragma mark - URL trigger: weixin://scrollshot

static BOOL WCBundleDeclaresURLScheme(NSString *scheme) {
    if (scheme.length == 0) return NO;
    NSArray *types = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleURLTypes"];
    if (![types isKindOfClass:NSArray.class]) return NO;
    NSString *lower = scheme.lowercaseString;
    for (NSDictionary *type in types) {
        if (![type isKindOfClass:NSDictionary.class]) continue;
        NSArray *schemes = type[@"CFBundleURLSchemes"];
        if (![schemes isKindOfClass:NSArray.class]) continue;
        for (NSString *candidate in schemes) {
            if ([candidate isKindOfClass:NSString.class] && [candidate.lowercaseString isEqualToString:lower]) return YES;
        }
    }
    return NO;
}

static BOOL WCIsTriggerURL(NSURL *url) {
    if (![url isKindOfClass:NSURL.class]) return NO;
    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if (!components) return NO;
    NSString *scheme = components.scheme.lowercaseString ?: @"";
    NSString *host = components.host.lowercaseString ?: @"";
    NSString *path = components.path.lowercaseString ?: @"";
    // Accept the documented weixin://scrollshot plus harmless variants that
    // Shortcuts / other tools sometimes produce (trailing path, query items,
    // weixin:///scrollshot, weixin://dl/scrollshot).
    if ([scheme isEqualToString:@"weixin"] &&
        ([host isEqualToString:@"scrollshot"] ||
         [path isEqualToString:@"/scrollshot"] ||
         [path hasPrefix:@"/scrollshot/"])) return YES;
    // Optional: only if the signed WeChat IPA declares this scheme in its Info.plist.
    if ([scheme isEqualToString:@"ntonia"] && [host isEqualToString:@"cjt"] && WCBundleDeclaresURLScheme(@"ntonia")) return YES;
    return NO;
}

typedef BOOL (*WCAppOpenURLOptionsFn)(id, SEL, UIApplication *, NSURL *, NSDictionary *);
typedef BOOL (*WCAppOpenURLSourceFn)(id, SEL, UIApplication *, NSURL *, NSString *, id);
typedef BOOL (*WCAppHandleOpenURLFn)(id, SEL, UIApplication *, NSURL *);
typedef void (*WCSceneOpenURLContextsFn)(id, SEL, UIScene *, NSSet *);
typedef void (*WCSceneWillConnectFn)(id, SEL, UIScene *, UISceneSession *, UISceneConnectionOptions *);
typedef void (*WCSetDelegateFn)(id, SEL, id);

static WCAppOpenURLOptionsFn gWCOrigAppOpenURLOptions = NULL;
static WCAppOpenURLSourceFn gWCOrigAppOpenURLSource = NULL;
static WCAppHandleOpenURLFn gWCOrigAppHandleOpenURL = NULL;
static WCSceneOpenURLContextsFn gWCOrigSceneOpenURLContexts = NULL;
static WCSceneWillConnectFn gWCOrigSceneWillConnect = NULL;
static WCSetDelegateFn gWCOrigAppSetDelegate = NULL;
static WCSetDelegateFn gWCOrigSceneSetDelegate = NULL;

// NOTE on the old Shortcuts failure: openURL is delivered while the app is
// still UIApplicationStateInactive (Shortcuts is handing over), and the old
// WCTriggerFired dropped anything that was not already Active, so the URL
// appeared to do nothing. WCTriggerFired now queues and retries until the
// app becomes active (see WCCapture.m).
static BOOL WCAppOpenURLOptionsHook(id self, SEL _cmd, UIApplication *app, NSURL *url, NSDictionary *options) {
    if (WCIsTriggerURL(url)) {
        NSLog(@"[ScrollshotCC-WeChat] URL matched (application:openURL:options:): %@", url.absoluteString);
        WCTriggerFired(@"url");
        return YES;
    }
    return gWCOrigAppOpenURLOptions ? gWCOrigAppOpenURLOptions(self, _cmd, app, url, options) : NO;
}

static BOOL WCAppOpenURLSourceHook(id self, SEL _cmd, UIApplication *app, NSURL *url, NSString *source, id annotation) {
    if (WCIsTriggerURL(url)) {
        NSLog(@"[ScrollshotCC-WeChat] URL matched (application:openURL:sourceApplication:): %@", url.absoluteString);
        WCTriggerFired(@"url");
        return YES;
    }
    return gWCOrigAppOpenURLSource ? gWCOrigAppOpenURLSource(self, _cmd, app, url, source, annotation) : NO;
}

static BOOL WCAppHandleOpenURLHook(id self, SEL _cmd, UIApplication *app, NSURL *url) {
    if (WCIsTriggerURL(url)) {
        NSLog(@"[ScrollshotCC-WeChat] URL matched (application:handleOpenURL:): %@", url.absoluteString);
        WCTriggerFired(@"url");
        return YES;
    }
    return gWCOrigAppHandleOpenURL ? gWCOrigAppHandleOpenURL(self, _cmd, app, url) : NO;
}

static void WCSceneOpenURLContextsHook(id self, SEL _cmd, UIScene *scene, NSSet<UIOpenURLContext *> *contexts) {
    NSMutableSet<UIOpenURLContext *> *remaining = [NSMutableSet set];
    for (UIOpenURLContext *context in contexts) {
        if (WCIsTriggerURL(context.URL)) {
            NSLog(@"[ScrollshotCC-WeChat] URL matched (scene:openURLContexts:): %@", context.URL.absoluteString);
            WCTriggerFired(@"scene url");
        } else {
            [remaining addObject:context];
        }
    }
    if (remaining.count && gWCOrigSceneOpenURLContexts) {
        gWCOrigSceneOpenURLContexts(self, _cmd, scene, remaining);
    }
}

static void WCSceneWillConnectHook(id self, SEL _cmd, UIScene *scene, UISceneSession *session, UISceneConnectionOptions *options) {
    if (gWCOrigSceneWillConnect) gWCOrigSceneWillConnect(self, _cmd, scene, session, options);
    for (UIOpenURLContext *context in options.URLContexts) {
        if (WCIsTriggerURL(context.URL)) {
            NSLog(@"[ScrollshotCC-WeChat] URL matched (scene:willConnect cold start): %@", context.URL.absoluteString);
            WCTriggerFired(@"cold start url");
            break;
        }
    }
}

static void WCInstallAppDelegateHooks(Class cls) {
    if (!cls) return;
    WCSwizzle(cls, @selector(application:openURL:options:), (IMP)WCAppOpenURLOptionsHook, (IMP *)&gWCOrigAppOpenURLOptions);
    WCSwizzle(cls, @selector(application:openURL:sourceApplication:annotation:), (IMP)WCAppOpenURLSourceHook, (IMP *)&gWCOrigAppOpenURLSource);
    WCSwizzle(cls, @selector(application:handleOpenURL:), (IMP)WCAppHandleOpenURLHook, (IMP *)&gWCOrigAppHandleOpenURL);
}

static void WCInstallSceneDelegateHooks(Class cls) {
    if (!cls) return;
    WCSwizzle(cls, @selector(scene:openURLContexts:), (IMP)WCSceneOpenURLContextsHook, (IMP *)&gWCOrigSceneOpenURLContexts);
    WCSwizzle(cls, @selector(scene:willConnectToSession:options:), (IMP)WCSceneWillConnectHook, (IMP *)&gWCOrigSceneWillConnect);
}

// Hooking setDelegate: guarantees the openURL hooks exist on the real delegate
// class even when our constructor runs before UIApplicationMain creates it
// (cold start from Shortcuts), instead of hoping a later notification retries
// in time.
static void WCAppSetDelegateHook(id self, SEL _cmd, id delegate) {
    if (gWCOrigAppSetDelegate) gWCOrigAppSetDelegate(self, _cmd, delegate);
    if (delegate) WCInstallAppDelegateHooks(object_getClass(delegate));
}

static void WCSceneSetDelegateHook(id self, SEL _cmd, id delegate) {
    if (gWCOrigSceneSetDelegate) gWCOrigSceneSetDelegate(self, _cmd, delegate);
    if (delegate) WCInstallSceneDelegateHooks(object_getClass(delegate));
}

static void WCInstallDelegateHooks(void) {
    id<UIApplicationDelegate> delegate = [UIApplication sharedApplication].delegate;
    if (delegate) WCInstallAppDelegateHooks(object_getClass(delegate));
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.delegate) WCInstallSceneDelegateHooks(object_getClass(scene.delegate));
    }
}

static NSArray<NSString *> *WCSceneDelegateClassNamesFromInfoPlist(void) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSDictionary *manifest = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIApplicationSceneManifest"];
    if (![manifest isKindOfClass:NSDictionary.class]) return names;
    NSDictionary *configs = manifest[@"UISceneConfigurations"];
    if (![configs isKindOfClass:NSDictionary.class]) return names;
    for (NSString *role in configs) {
        id list = configs[role];
        if (![list isKindOfClass:NSArray.class]) continue;
        for (id entry in (NSArray *)list) {
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            NSString *className = ((NSDictionary *)entry)[@"UISceneDelegateClassName"];
            if ([className isKindOfClass:NSString.class] && className.length) [names addObject:className];
        }
    }
    return names;
}

#pragma mark - Touch observer (three-finger double tap)

static CFTimeInterval gWCThreeFingerTime = 0;

#pragma mark - Single-finger long press (5s, progress bar)
// Observer only: never consumes touches, so App long-press/scroll keep
// working. Moving >12pt, lifting, or a second finger cancels and the
// progress resets to zero; holding still for the full duration triggers once.
static UIWindow *gWCLongPressWindow = nil;
static UIView *gWCLongPressFill = nil;
static UILabel *gWCLongPressLabel = nil;
static CADisplayLink *gWCLongPressLink = nil;
static CFTimeInterval gWCLongPressStart = 0;
static CGPoint gWCLongPressOrigin = {0, 0};
static BOOL gWCLongPressArmed = NO;
static BOOL gWCLongPressFired = NO;
static BOOL gWCLongPressShown = NO;
static CFTimeInterval gWCLongPressDuration = 3.0;
// 进度条延迟显示：按下先静默计时，按住不动满 0.5s 才露面，
// 正常滑动在露面前就已移动取消，不会一滑就闪进度条。
static const CFTimeInterval kWCLongPressShowDelay = 0.5;

static void WCLongPressReset(void) {
    gWCLongPressArmed = NO;
    gWCLongPressFired = NO;
    gWCLongPressShown = NO;
    gWCLongPressStart = 0;
    [gWCLongPressLink invalidate];
    gWCLongPressLink = nil;
    if (gWCLongPressWindow) { gWCLongPressWindow.hidden = YES; gWCLongPressWindow = nil; }
    gWCLongPressFill = nil;
    gWCLongPressLabel = nil;
}

@interface WCLongPressTicker : NSObject
+ (instancetype)shared;
- (void)tick:(CADisplayLink *)link;
@end
@implementation WCLongPressTicker
+ (instancetype)shared {
    static WCLongPressTicker *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [WCLongPressTicker new]; });
    return t;
}
- (void)tick:(CADisplayLink *)link {
    if (!gWCLongPressArmed || gWCLongPressFired) return;
    CFTimeInterval elapsed = CACurrentMediaTime() - gWCLongPressStart;
    if (!gWCLongPressShown) {
        if (elapsed < kWCLongPressShowDelay) return; // 还没按稳，不显示
        gWCLongPressShown = YES;
        gWCLongPressWindow.hidden = NO;
    }
    CGFloat progress = (CGFloat)(elapsed / gWCLongPressDuration);
    if (progress >= 1.0) {
        gWCLongPressFired = YES;
        if (gWCLongPressFill.superview) {
            CGRect f = gWCLongPressFill.frame;
            f.size.width = CGRectGetWidth(gWCLongPressFill.superview.bounds);
            gWCLongPressFill.frame = f;
        }
        gWCLongPressLabel.text = @"长截图 100%";
        WCTriggerFired(@"single-finger long press");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ WCLongPressReset(); });
        return;
    }
    if (gWCLongPressFill.superview) {
        CGRect f = gWCLongPressFill.frame;
        f.size.width = CGRectGetWidth(gWCLongPressFill.superview.bounds) * progress;
        gWCLongPressFill.frame = f;
    }
    gWCLongPressLabel.text = [NSString stringWithFormat:@"长截图 %.0f%%", progress * 100.0];
}
@end

static void WCLongPressBegin(CGPoint origin) {
    WCLongPressReset();
    gWCLongPressArmed = YES;
    gWCLongPressDuration = fmax(1.0, fmin(10.0, WCConfigDouble(@"gestureLongPressSeconds", 3.0)));
    gWCLongPressStart = CACurrentMediaTime();
    gWCLongPressOrigin = origin;
    UIWindow *key = WCKeyWindow();
    UIWindowScene *scene = key.windowScene;
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                               : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
    window.backgroundColor = UIColor.clearColor;
    window.windowLevel = UIWindowLevelAlert + 90;
    window.userInteractionEnabled = NO;
    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = UIColor.clearColor;
    window.rootViewController = vc;
    // 不要背景胶囊：只留一条细进度线 + 百分比文字（靠阴影保证可读）
    CGFloat w = MIN(220.0, CGRectGetWidth(window.bounds) - 96.0);
    CGFloat top = key ? key.safeAreaInsets.top : 0.0;
    if (top < 20.0) top = 54.0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((CGRectGetWidth(window.bounds) - w) / 2.0, top + 10.0, w, 24.0)];
    card.backgroundColor = UIColor.clearColor;
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, w, 16)];
    label.text = @"长截图 0%";
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.shadowColor = UIColor.blackColor.CGColor;
    label.layer.shadowOpacity = 0.65;
    label.layer.shadowRadius = 3.0;
    label.layer.shadowOffset = CGSizeMake(0, 1);
    [card addSubview:label];
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(0, 19, w, 4)];
    track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.30];
    track.layer.cornerRadius = 2.0;
    track.layer.masksToBounds = NO;
    track.layer.shadowColor = UIColor.blackColor.CGColor;
    track.layer.shadowOpacity = 0.35;
    track.layer.shadowRadius = 3.0;
    track.layer.shadowOffset = CGSizeMake(0, 1);
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 4)];
    fill.backgroundColor = [UIColor colorWithRed:0.20 green:0.90 blue:0.55 alpha:1.0];
    fill.layer.cornerRadius = 2.0;
    fill.layer.masksToBounds = YES;
    [track addSubview:fill];
    [card addSubview:track];
    [vc.view addSubview:card];
    window.hidden = YES; // 延迟显示：tick 按稳 0.5s 后才置 NO
    gWCLongPressWindow = window;
    gWCLongPressFill = fill;
    gWCLongPressLabel = label;
    gWCLongPressLink = [CADisplayLink displayLinkWithTarget:[WCLongPressTicker shared]
                                                     selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        gWCLongPressLink.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    } else {
        gWCLongPressLink.preferredFramesPerSecond = 60;
    }
    [gWCLongPressLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void WCObserveLongPress(UIEvent *event, NSInteger active) {
    if (!WCConfigInteger(@"gestureLongPress", 0) || WCCaptureIsActive()) {
        if (gWCLongPressArmed) WCLongPressReset();
        return;
    }
    for (UITouch *touch in [event allTouches]) {
        CGPoint loc = [touch locationInView:touch.window];
        switch (touch.phase) {
            case UITouchPhaseBegan:
                if (active == 1 && !gWCLongPressArmed) WCLongPressBegin(loc);
                else if (active > 1) WCLongPressReset();
                break;
            case UITouchPhaseMoved:
                // 露面前阈值更严（6pt）：慢拖滑动也在显示前就取消；
                // 显示后保持 12pt，手指轻微抖动不误取消。
                if (gWCLongPressArmed && !gWCLongPressFired &&
                    hypot(loc.x - gWCLongPressOrigin.x, loc.y - gWCLongPressOrigin.y) >
                        (gWCLongPressShown ? 12.0 : 6.0)) {
                    WCLongPressReset(); // scrolling: cancel, progress back to 0
                }
                break;
            case UITouchPhaseEnded:
            case UITouchPhaseCancelled:
                if (!gWCLongPressFired) WCLongPressReset(); // released: back to 0
                break;
            default:
                break;
        }
    }
    if (active > 1 && gWCLongPressArmed && !gWCLongPressFired) WCLongPressReset();
}

static void WCObserveTouches(UIEvent *event) {
    if (![event isKindOfClass:UIEvent.class]) return;
    NSSet<UITouch *> *touches = [event allTouches];
    if (touches.count == 0) return;
    NSInteger active = 0, began = 0;
    for (UITouch *touch in touches) {
        UITouchPhase phase = touch.phase;
        if (phase == UITouchPhaseBegan) { began++; active++; }
        else if (phase == UITouchPhaseMoved || phase == UITouchPhaseStationary) active++;
    }
    WCObserveLongPress(event, active);
    if (active == 0) return;
    WCNotifyTouchActivity();
    if (began > 0 && active == 3 && WCConfigInteger(@"gestureThreeFinger", 0)) {
        CFTimeInterval now = CACurrentMediaTime();
        if (gWCThreeFingerTime > 0 && now - gWCThreeFingerTime < 0.6 && now - gWCThreeFingerTime > 0.05) {
            gWCThreeFingerTime = 0;
            WCTriggerFired(@"three-finger double tap");
        } else {
            gWCThreeFingerTime = now;
        }
    }
}

typedef BOOL (*WCSendEventFn)(id, SEL, UIEvent *);
static WCSendEventFn gWCOrigWindowSendEvent = NULL;
static BOOL WCWindowSendEventHook(id self, SEL _cmd, UIEvent *event) {
    if (!WCIsMonitorWindow(self)) WCObserveTouches(event);
    return gWCOrigWindowSendEvent ? gWCOrigWindowSendEvent(self, _cmd, event) : NO;
}

#pragma mark - Shake motion

typedef void (*WCMotionFn)(id, SEL, UIEventSubtype, UIEvent *);
static WCMotionFn gWCOrigWindowMotion = NULL;
static WCMotionFn gWCOrigAppMotion = NULL;

static void WCWindowMotionHook(id self, SEL _cmd, UIEventSubtype motion, UIEvent *event) {
    if (motion == UIEventSubtypeMotionShake && WCConfigInteger(@"gestureShake", 0)) {
        WCTriggerFired(@"shake");
    }
    if (gWCOrigWindowMotion) gWCOrigWindowMotion(self, _cmd, motion, event);
}

static void WCAppMotionHook(id self, SEL _cmd, UIEventSubtype motion, UIEvent *event) {
    if (motion == UIEventSubtypeMotionShake && WCConfigInteger(@"gestureShake", 0)) {
        WCTriggerFired(@"shake");
    }
    if (gWCOrigAppMotion) gWCOrigAppMotion(self, _cmd, motion, event);
}

#pragma mark - Volume trigger (removed)

// 音量双击触发已删除。保留空实现供 WCSettingsEntry 等旧调用点链接，
// 不再激活音频会话、不再观察音量变化。
void WCRefreshVolumeTriggerState(void) {}

#pragma mark - Install

void WCInstallAllHooks(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCInstallAllHooks(); }); return; }
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;

    WCSwizzle(UIWindow.class, @selector(sendEvent:), (IMP)WCWindowSendEventHook, (IMP *)&gWCOrigWindowSendEvent);
    WCSwizzle(UIWindow.class, @selector(motionEnded:withEvent:), (IMP)WCWindowMotionHook, (IMP *)&gWCOrigWindowMotion);
    WCSwizzle(UIApplication.class, @selector(motionEnded:withEvent:), (IMP)WCAppMotionHook, (IMP *)&gWCOrigAppMotion);
    WCSwizzle(UIApplication.class, @selector(setDelegate:), (IMP)WCAppSetDelegateHook, (IMP *)&gWCOrigAppSetDelegate);
    WCSwizzle(UIScene.class, @selector(setDelegate:), (IMP)WCSceneSetDelegateHook, (IMP *)&gWCOrigSceneSetDelegate);

    WCInstallSettingsEntryHook();

    for (NSString *className in WCSceneDelegateClassNamesFromInfoPlist()) {
        WCInstallSceneDelegateHooks(NSClassFromString(className));
    }

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCInstallDelegateHooks();
        WCRegisterWithPluginCollectorIfAvailable();
        WCInstallBackgroundObserver();
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCInstallDelegateHooks();
        WCRegisterWithPluginCollectorIfAvailable();
    }];

    WCInstallDelegateHooks();
    WCRegisterWithPluginCollectorIfAvailable();
    WCInstallBackgroundObserver();
    NSLog(@"[ScrollshotCC-WeChat] hooks installed");
}
