#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "WCShared.h"
#import "WCConfig.h"

#pragma mark - Swizzle helper

static NSMutableSet<NSString *> *gWCSwizzledKeys = nil;

static void WCSwizzle(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !sel || !replacement) return;
    if (!gWCSwizzledKeys) gWCSwizzledKeys = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if ([gWCSwizzledKeys containsObject:key]) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    [gWCSwizzledKeys addObject:key];
    if (original) *original = method_getImplementation(method);
    method_setImplementation(method, replacement);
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
    NSString *path = components.path ?: @"";
    while (path.length > 0 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
    if ([scheme isEqualToString:@"weixin"] && [host isEqualToString:@"scrollshot"] && path.length == 0) return YES;
    // Optional: only if the signed WeChat IPA declares this scheme in its Info.plist.
    if ([scheme isEqualToString:@"ntonia"] && [host isEqualToString:@"cjt"] && path.length == 0 && WCBundleDeclaresURLScheme(@"ntonia")) return YES;
    return NO;
}

typedef BOOL (*WCAppOpenURLOptionsFn)(id, SEL, UIApplication *, NSURL *, NSDictionary *);
typedef BOOL (*WCAppOpenURLSourceFn)(id, SEL, UIApplication *, NSURL *, NSString *, id);
typedef BOOL (*WCAppHandleOpenURLFn)(id, SEL, UIApplication *, NSURL *);
typedef void (*WCSceneOpenURLContextsFn)(id, SEL, UIScene *, NSSet *);
typedef void (*WCSceneWillConnectFn)(id, SEL, UIScene *, UISceneSession *, UISceneConnectionOptions *);

static WCAppOpenURLOptionsFn gWCOrigAppOpenURLOptions = NULL;
static WCAppOpenURLSourceFn gWCOrigAppOpenURLSource = NULL;
static WCAppHandleOpenURLFn gWCOrigAppHandleOpenURL = NULL;
static WCSceneOpenURLContextsFn gWCOrigSceneOpenURLContexts = NULL;
static WCSceneWillConnectFn gWCOrigSceneWillConnect = NULL;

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
    for (UIOpenURLContext *context in contexts) {
        if (WCIsTriggerURL(context.URL)) {
            NSLog(@"[ScrollshotCC-WeChat] URL matched (scene:openURLContexts:): %@", context.URL.absoluteString);
            WCTriggerFired(@"scene url");
            return;
        }
    }
    if (gWCOrigSceneOpenURLContexts) gWCOrigSceneOpenURLContexts(self, _cmd, scene, contexts);
}

static void WCSceneWillConnectHook(id self, SEL _cmd, UIScene *scene, UISceneSession *session, UISceneConnectionOptions *options) {
    if (gWCOrigSceneWillConnect) gWCOrigSceneWillConnect(self, _cmd, scene, session, options);
    for (UIOpenURLContext *context in options.URLContexts) {
        if (WCIsTriggerURL(context.URL)) {
            NSLog(@"[ScrollshotCC-WeChat] URL matched (scene:willConnect cold start): %@", context.URL.absoluteString);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                WCTriggerFired(@"cold start url");
            });
            break;
        }
    }
}

static void WCInstallSceneDelegateHooks(Class cls) {
    if (!cls) return;
    WCSwizzle(cls, @selector(scene:openURLContexts:), (IMP)WCSceneOpenURLContextsHook, (IMP *)&gWCOrigSceneOpenURLContexts);
    WCSwizzle(cls, @selector(scene:willConnectToSession:options:), (IMP)WCSceneWillConnectHook, (IMP *)&gWCOrigSceneWillConnect);
}

static void WCInstallDelegateHooks(void) {
    id<UIApplicationDelegate> delegate = [UIApplication sharedApplication].delegate;
    if (delegate) {
        Class cls = object_getClass(delegate);
        WCSwizzle(cls, @selector(application:openURL:options:), (IMP)WCAppOpenURLOptionsHook, (IMP *)&gWCOrigAppOpenURLOptions);
        WCSwizzle(cls, @selector(application:openURL:sourceApplication:annotation:), (IMP)WCAppOpenURLSourceHook, (IMP *)&gWCOrigAppOpenURLSource);
        WCSwizzle(cls, @selector(application:handleOpenURL:), (IMP)WCAppHandleOpenURLHook, (IMP *)&gWCOrigAppHandleOpenURL);
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        WCInstallSceneDelegateHooks(object_getClass(scene.delegate));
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

#pragma mark - Touch observer (scroll idle detection + three-finger double tap)

static CFTimeInterval gWCThreeFingerTime = 0;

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

#pragma mark - Volume double press (AVAudioSession outputVolume KVO)

static MPVolumeView *gWCVolumeView = nil;

static void WCRestoreSystemVolume(float volume, void (^onSet)(void)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gWCVolumeView) {
            gWCVolumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(-1000.0, -1000.0, 120.0, 40.0)];
        }
        UIWindow *window = WCKeyWindow();
        if (window && !gWCVolumeView.superview) [window addSubview:gWCVolumeView];
        UISlider *slider = nil;
        for (UIView *sub in gWCVolumeView.subviews) {
            if ([sub isKindOfClass:UISlider.class]) { slider = (UISlider *)sub; break; }
        }
        if (slider) {
            [slider setValue:volume animated:NO];
            [slider sendActionsForControlEvents:UIControlEventValueChanged];
        }
        if (onSet) onSet();
    });
}

@interface WCAudioVolumeObserver : NSObject
+ (instancetype)shared;
- (void)start;
@end

@implementation WCAudioVolumeObserver {
    BOOL _started;
    BOOL _hasVolume;
    float _lastVolume;
    NSInteger _pendingDirection; // 1 = up, 2 = down
    CFTimeInterval _pendingTime;
    float _volumeBeforePending;
    float _restoreTarget;
    CFTimeInterval _restoreWindow;
}

+ (instancetype)shared {
    static WCAudioVolumeObserver *observer = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ observer = [WCAudioVolumeObserver new]; });
    return observer;
}

- (void)start {
    if (_started) return;
    _started = YES;
    @try {
        _lastVolume = [AVAudioSession sharedInstance].outputVolume;
        _hasVolume = YES;
        [[AVAudioSession sharedInstance] addObserver:self forKeyPath:@"outputVolume" options:NSKeyValueObservingOptionNew context:NULL];
    } @catch (__unused NSException *exception) {
        NSLog(@"[ScrollshotCC-WeChat] outputVolume KVO unavailable");
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (![keyPath isEqualToString:@"outputVolume"]) return;
    [self handleVolumeChange];
}

- (void)handleVolumeChange {
    float volume = [AVAudioSession sharedInstance].outputVolume;
    if (!_hasVolume) { _hasVolume = YES; _lastVolume = volume; return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (_restoreWindow > 0) {
        if (now < _restoreWindow && fabsf(volume - _restoreTarget) < 0.03f) {
            _restoreWindow = 0;
            _lastVolume = volume;
            return; // this change is our own restore
        }
        if (now >= _restoreWindow) _restoreWindow = 0;
    }
    float previous = _lastVolume;
    _lastVolume = volume;
    if (fabsf(volume - previous) < 0.0001f) return;
    NSInteger direction = volume > previous ? 1 : 2;
    NSString *key = (direction == 1) ? @"gestureVolumeUp" : @"gestureVolumeDown";
    if (!WCConfigInteger(key, 0)) { _pendingDirection = 0; return; }
    if (_pendingDirection == direction && now - _pendingTime < 0.6) {
        float restore = _volumeBeforePending;
        _pendingDirection = 0;
        _restoreTarget = restore;
        _restoreWindow = now + 0.6;
        WCRestoreSystemVolume(restore, nil);
        WCTriggerFired(direction == 1 ? @"volume+ double" : @"volume- double");
    } else {
        _pendingDirection = direction;
        _pendingTime = now;
        _volumeBeforePending = previous;
    }
}

@end

#pragma mark - Install

void WCInstallAllHooks(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCInstallAllHooks(); }); return; }
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;

    WCSwizzle(UIWindow.class, @selector(sendEvent:), (IMP)WCWindowSendEventHook, (IMP *)&gWCOrigWindowSendEvent);
    WCSwizzle(UIWindow.class, @selector(motionEnded:withEvent:), (IMP)WCWindowMotionHook, (IMP *)&gWCOrigWindowMotion);
    WCSwizzle(UIApplication.class, @selector(motionEnded:withEvent:), (IMP)WCAppMotionHook, (IMP *)&gWCOrigAppMotion);

    WCInstallSettingsEntryHook();

    for (NSString *className in WCSceneDelegateClassNamesFromInfoPlist()) {
        WCInstallSceneDelegateHooks(NSClassFromString(className));
    }

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCInstallDelegateHooks();
        [[WCAudioVolumeObserver shared] start];
        WCInstallBackgroundObserver();
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCInstallDelegateHooks();
        [[WCAudioVolumeObserver shared] start];
    }];

    WCInstallDelegateHooks();
    [[WCAudioVolumeObserver shared] start];
    WCInstallBackgroundObserver();
    NSLog(@"[ScrollshotCC-WeChat] hooks installed");
}
