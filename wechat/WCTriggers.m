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

#pragma mark - Volume double press
//
// Why it only worked on the video page before:
//  1. The code only KVO-observed AVAudioSession.outputVolume and never
//     activated the audio session. In a chat page the session is inactive, so
//     the volume keys adjust the *ringer* volume and outputVolume never
//     changes. Playing a video activates a playback session, the keys switch
//     to media volume, outputVolume moves, and the double-press was seen.
//  2. WCRestoreSystemVolume left its MPVolumeView permanently attached to
//     the main window; iOS hides the system volume HUD whenever an
//     MPVolumeView exists in the hierarchy, so the HUD never came back.
//
// Fix: while (and only while) a volume gesture is enabled and WeChat is in
// the foreground, activate a Playback + MixWithOthers session so the keys
// drive media volume everywhere; restore the previous category and
// deactivate when the gesture is turned off or WeChat leaves the foreground.
// The restore MPVolumeView is created for the single restore and removed
// immediately afterwards, so the HUD behaves normally again.

static void WCRestoreSystemVolume(float volume) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = WCKeyWindow();
        if (!window) return;
        MPVolumeView *volumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(-1000.0, -1000.0, 120.0, 40.0)];
        volumeView.userInteractionEnabled = NO;
        [window addSubview:volumeView];
        UISlider *slider = nil;
        for (UIView *sub in volumeView.subviews) {
            if ([sub isKindOfClass:UISlider.class]) { slider = (UISlider *)sub; break; }
        }
        if (slider) {
            [slider setValue:volume animated:NO];
            [slider sendActionsForControlEvents:UIControlEventValueChanged];
        }
        // Remove it again right away: a resident MPVolumeView suppresses the
        // system volume HUD for as long as it stays in the window.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [volumeView removeFromSuperview];
        });
    });
}

@interface WCAudioVolumeObserver : NSObject
+ (instancetype)shared;
- (void)refresh;
@end

@implementation WCAudioVolumeObserver {
    BOOL _observing;
    BOOL _hasVolume;
    float _lastVolume;
    NSInteger _pendingDirection; // 1 = up, 2 = down
    CFTimeInterval _pendingTime;
    float _volumeBeforePending;
    CFTimeInterval _restoreWindow;
    BOOL _sessionActivatedByUs;
    NSString *_savedCategory;
    NSString *_savedMode;
    AVAudioSessionCategoryOptions _savedOptions;
    CFTimeInterval _lastRefreshTime;
    NSTimer *_keepAliveTimer;
    CFTimeInterval _lastChangeTime;
    NSInteger _burstCount;
    BOOL _systemHookArmed;
    CFTimeInterval _lastSystemKeyTime;
    NSInteger _lastSystemDirection;
    float _lastSystemVolume;
    BOOL _hasSystemVolume;
    float _restoreTarget;
    NSInteger _lastChangeDirection;
    CFTimeInterval _lastEdgePressTime;
    CFTimeInterval _sliderCooldownUntil;
    NSInteger _confirmDirection;
    float _confirmRestore;
    NSUInteger _confirmGeneration;
}

+ (instancetype)shared {
    static WCAudioVolumeObserver *observer = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ observer = [WCAudioVolumeObserver new]; });
    return observer;
}

- (BOOL)volumeGestureEnabled {
    return WCConfigInteger(@"gestureVolumeUp", 0) || WCConfigInteger(@"gestureVolumeDown", 0);
}

- (void)startObservingIfNeeded {
    if (_observing) return;
    _observing = YES;
    @try {
        _lastVolume = [AVAudioSession sharedInstance].outputVolume;
        _hasVolume = YES;
        [[AVAudioSession sharedInstance] addObserver:self
                                          forKeyPath:@"outputVolume"
                                             options:NSKeyValueObservingOptionNew
                                             context:NULL];
    } @catch (__unused NSException *exception) {
        NSLog(@"[ScrollshotCC-WeChat] outputVolume KVO unavailable");
    }
}

- (void)deactivateSessionIfNeeded {
    _pendingDirection = 0;
    _confirmDirection = 0;
    _confirmGeneration++;
    if (!_sessionActivatedByUs) return;
    _sessionActivatedByUs = NO;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    // If WeChat has taken the session over (call / recording), deactivating
    // here would cut that off; ownership has transferred, just forget ours.
    if (![session.category isEqualToString:AVAudioSessionCategoryPlayback]) {
        _savedCategory = nil;
        _savedMode = nil;
        _savedOptions = 0;
        return;
    }
    NSError *error = nil;
    // Only restore the category if it is still the one we set; if WeChat has
    // since taken the session over (call, recording, video), leave it alone.
    if ([session.category isEqualToString:AVAudioSessionCategoryPlayback] &&
        _savedCategory.length && ![_savedCategory isEqualToString:AVAudioSessionCategoryPlayback]) {
        [session setCategory:_savedCategory
                        mode:_savedMode.length ? _savedMode : AVAudioSessionModeDefault
                     options:_savedOptions
                       error:&error];
        if (error) NSLog(@"[ScrollshotCC-WeChat] restore audio category failed: %@", error);
        error = nil;
    }
    [session setActive:NO
           withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                 error:&error];
    if (error) NSLog(@"[ScrollshotCC-WeChat] deactivate audio session failed: %@", error);
    _savedCategory = nil;
    _savedMode = nil;
    _savedOptions = 0;
}

- (void)refresh {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
        return;
    }
    BOOL enabled = [self volumeGestureEnabled];
    UIApplicationState state = [UIApplication sharedApplication].applicationState;
    if (!enabled || state != UIApplicationStateActive) {
        [_keepAliveTimer invalidate];
        _keepAliveTimer = nil;
        [self deactivateSessionIfNeeded];
        return;
    }
    // WeChat can deactivate the session at any time (voice message, video
    // end) without a page change to trigger refresh; re-assert every second
    // so the keys never silently fall back to ringer volume.
    if (!_keepAliveTimer) {
        __weak typeof(self) weakSelf = self;
        _keepAliveTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *timer) {
            [weakSelf refresh];
        }];
        [[NSRunLoop mainRunLoop] addTimer:_keepAliveTimer forMode:NSRunLoopCommonModes];
    }
    [self startObservingIfNeeded];
    [self installSystemVolumeHook];

    AVAudioSession *session = [AVAudioSession sharedInstance];
    // Never fight a call / voice recording for the session.
    if ([session.category isEqualToString:AVAudioSessionCategoryPlayAndRecord]) {
        CFTimeInterval now = CACurrentMediaTime();
        if (now - _lastRefreshTime > 5.0) {
            _lastRefreshTime = now;
            NSLog(@"[ScrollshotCC-WeChat] volume trigger: session is PlayAndRecord, not overriding");
        }
        return;
    }
    // Re-asserting on every page appearance is enough to recover after
    // WeChat deactivates the session (e.g. after a voice message); throttle
    // the steady-state case.
    CFTimeInterval now = CACurrentMediaTime();
    BOOL alreadyArmed = _sessionActivatedByUs &&
        [session.category isEqualToString:AVAudioSessionCategoryPlayback];
    if (alreadyArmed && now - _lastRefreshTime < 0.9) {
        return;
    }
    _lastRefreshTime = now;

    if (!_sessionActivatedByUs && !_savedCategory) {
        _savedCategory = session.category;
        _savedMode = session.mode;
        _savedOptions = session.categoryOptions;
    }
    NSError *error = nil;
    [session setCategory:AVAudioSessionCategoryPlayback
                    mode:AVAudioSessionModeDefault
                 options:AVAudioSessionCategoryOptionMixWithOthers
                   error:&error];
    if (error) {
        NSLog(@"[ScrollshotCC-WeChat] set Playback category failed: %@", error);
        return;
    }
    [session setActive:YES error:&error];
    if (error) {
        NSLog(@"[ScrollshotCC-WeChat] activate audio session failed: %@", error);
        return;
    }
    BOOL wasArmed = _sessionActivatedByUs;
    _sessionActivatedByUs = YES;
    if (!wasArmed) {
        _lastVolume = session.outputVolume;
        _hasVolume = YES;
        _lastSystemVolume = _lastVolume;
        _hasSystemVolume = YES;
        _pendingDirection = 0;
        NSLog(@"[ScrollshotCC-WeChat] volume trigger armed (media session active, volume=%.3f)", _lastVolume);
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (![keyPath isEqualToString:@"outputVolume"]) return;
    [self handleVolumeChange];
}

// 滑杆嫌疑（连续小步/高频/非整格/第三步）：整串作废并冷却，
// 冷却期内任何变化都不计次，拖动持续则顺延冷却。
- (void)noteSliderSuspectAt:(CFTimeInterval)now {
    _pendingDirection = 0;
    _confirmDirection = 0;
    _confirmGeneration++;
    _sliderCooldownUntil = now + 0.8;
}

- (void)registerPressDirection:(NSInteger)direction previousVolume:(float)previous now:(CFTimeInterval)now {
    NSString *key = (direction == 1) ? @"gestureVolumeUp" : @"gestureVolumeDown";
    if (!WCConfigInteger(key, 0)) { _pendingDirection = 0; return; }
    if (now < _sliderCooldownUntil) { _pendingDirection = 0; return; }
    if (_pendingDirection == direction && now - _pendingTime < 0.8) {
        // 双击不立即触发：延迟 0.4s 确认其后无第三次变化。
        // 实体双击是恰好两整格后安静；滑杆拖动/长按连发会有第三步，
        // 第三步到达即取消确认并进冷却（见 handleVolumeChange）。
        _pendingDirection = 0;
        _confirmDirection = direction;
        _confirmRestore = _volumeBeforePending;
        NSUInteger generation = ++_confirmGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || generation != strongSelf->_confirmGeneration ||
                strongSelf->_confirmDirection != direction) return;
            strongSelf->_confirmDirection = 0;
            strongSelf->_restoreTarget = strongSelf->_confirmRestore;
            strongSelf->_restoreWindow = CACurrentMediaTime() + 1.0;
            WCRestoreSystemVolume(strongSelf->_confirmRestore);
            WCTriggerFired(direction == 1 ? @"volume+ double" : @"volume- double");
        });
    } else {
        // 反向键打断时保留最初音量作回弹基准，避免净偏移一格。
        if (!(_pendingDirection != 0 && _pendingDirection != direction && now - _pendingTime < 0.8)) {
            _volumeBeforePending = previous;
        }
        _pendingDirection = direction;
        _pendingTime = now;
    }
}

- (void)handleVolumeChange {
    float volume = [AVAudioSession sharedInstance].outputVolume;
    if (!_hasVolume) { _hasVolume = YES; _lastVolume = volume; return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (_restoreWindow > 0) {
        if (now < _restoreWindow && fabsf(volume - _restoreTarget) < 0.001f) {
            _lastVolume = volume;
            _lastSystemVolume = volume;
            _hasSystemVolume = YES;
            return; // our own restore echoing back through KVO (may be delayed)
        }
        if (now >= _restoreWindow) _restoreWindow = 0;
    }
    float previous = _lastVolume;
    _lastVolume = volume;
    if (fabsf(volume - previous) < 0.0001f) return;
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        _pendingDirection = 0;
        return;
    }
    NSInteger direction = volume > previous ? 1 : 2;
    // 只认实体键：滑杆拖动是连续小增量高频事件，实体键是固定步进
    // （1/16=0.0625，系统音量格）且事件稀疏。过滤规则：
    // 1) 步进须贴近整格（0.055~0.070）或贴边到 0/1 的整格残差，
    //    系统确认也不能绕过步进检查（reason 可能误报）；
    // 2) 非整格步/高频步（<120ms，系统确认实体键除外）判滑杆嫌疑：
    //    整串作废 + 0.8s 冷却，冷却内变化顺延冷却、不计次——
    //    拖动尾部凑出的整格步也落在冷却里，凑不成双击；
    // 3) 双击后的第三步（拖动未停/长按连发）取消延迟确认并进冷却。
    float step = fabsf(volume - previous);
    BOOL edgeStep = (volume <= 0.001f || volume >= 0.999f) && step > 0.005f && step <= 0.070f;
    BOOL gridStep = (step >= 0.055f && step <= 0.070f) || edgeStep;
    BOOL systemConfirmed = _systemHookArmed &&
        _lastSystemDirection == direction && (now - _lastSystemKeyTime) < 0.25;
    CFTimeInterval sinceLastChange = _lastChangeTime > 0 ? now - _lastChangeTime : 999;
    if (sinceLastChange < 0.12) {
        _burstCount++;
    } else {
        _burstCount = 0;
    }
    _lastChangeTime = now;
    _lastChangeDirection = direction;
    if (now < _sliderCooldownUntil) {
        // 冷却内仍在变 = 还在拖，顺延；不计次。
        if (sinceLastChange < 0.35) _sliderCooldownUntil = now + 0.8;
        _pendingDirection = 0;
        return;
    }
    if (_confirmDirection != 0) {
        // 双击确认窗内又来一步：不是干净双击，整串作废。
        [self noteSliderSuspectAt:now];
        return;
    }
    if (!gridStep || (!systemConfirmed && (sinceLastChange < 0.12 || _burstCount >= 2))) {
        [self noteSliderSuspectAt:now];
        return;
    }
    [self registerPressDirection:direction previousVolume:previous now:now];
}

// AVSystemController 系统音量变化通知带 change reason：只有明确含
// hardware/button 的才算实体确认；其余（含 ExplicitVolumeChange）
// 含糊来源不计次、非整格步直接判滑杆嫌疑进冷却。
- (void)systemVolumeChanged:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    NSString *reason = info[@"AVSystemController_AudioVolumeChangeReasonNotificationParameter"];
    NSNumber *volumeNum = info[@"AVSystemController_AudioVolumeNotificationParameter"];
    if (![reason isKindOfClass:NSString.class]) return;
    NSString *lower = reason.lowercaseString;
    // 只认明确的硬件 reason；"VolumeChange"/"ExplicitVolumeChange" 滑杆与
    // 实体键都可能出现，属含糊来源，不作实体确认、也不单独计次，
    // 靠步进特征+冷却+延迟确认区分。非硬件 reason 永不计次。
    BOOL hardware = [lower containsString:@"hardware"] || [lower containsString:@"button"];
    float volume = volumeNum ? volumeNum.floatValue : [AVAudioSession sharedInstance].outputVolume;
    if (!hardware) {
        // 非硬件来源的非整格步 = 滑杆/程序设置，提前进冷却，
        // 不等 KVO 那步来判，拖动尾巴更难凑双击。
        if (_hasSystemVolume) {
            float step = fabsf(volume - _lastSystemVolume);
            BOOL edgeStep = (volume <= 0.001f || volume >= 0.999f) && step > 0.005f && step <= 0.070f;
            if (step >= 0.0001f && !edgeStep && !(step >= 0.055f && step <= 0.070f) &&
                !(CACurrentMediaTime() < _restoreWindow && fabsf(volume - _restoreTarget) < 0.001f)) {
                [self noteSliderSuspectAt:CACurrentMediaTime()];
            }
        }
        _lastSystemVolume = volume;
        _hasSystemVolume = YES;
        return;
    }
    CFTimeInterval now = CACurrentMediaTime();
    _systemHookArmed = YES;
    _lastSystemKeyTime = now;
    // 方向与上次系统音量比，不与 _lastVolume 比：通知可能在 KVO 之后到，
    // 那时 _lastVolume 已是新值，音量-会被误判成音量+。
    if (_hasSystemVolume && fabsf(volume - _lastSystemVolume) >= 0.0001f) {
        _lastSystemDirection = volume > _lastSystemVolume ? 1 : 2;
    } else if (volume >= 0.999f) {
        _lastSystemDirection = 1;
    } else if (volume <= 0.001f) {
        _lastSystemDirection = 2;
    }
    BOOL edgeNoChange = _hasVolume && fabsf(volume - _lastVolume) < 0.0001f &&
        (volume >= 0.999f || volume <= 0.001f);
    _lastSystemVolume = volume;
    _hasSystemVolume = YES;
    // 贴边无变化：满格按音量+ / 零格按音量- 不产生 KVO，靠此通知计次。
    // 去重：刚靠变化到达边缘的那次已由 KVO 计过（0.3s 内同向），
    // 同一次按压的重复通知 80ms 内只计一次；快速双击间隔大于 80ms 可计两次。
    if (edgeNoChange &&
        [UIApplication sharedApplication].applicationState == UIApplicationStateActive &&
        !(now - _lastChangeTime < 0.3 && _lastChangeDirection == _lastSystemDirection) &&
        now - _lastEdgePressTime > 0.08) {
        _lastEdgePressTime = now;
        [self registerPressDirection:_lastSystemDirection previousVolume:volume now:now];
    }
}

- (void)installSystemVolumeHook {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(systemVolumeChanged:)
                                                     name:@"AVSystemController_SystemVolumeDidChangeNotification"
                                                   object:nil];
        // 尝试 hook AVSystemController 的音量设置入口，记录调用来源；
        // 类/方法不存在时静默跳过，靠通知 reason + 步进过滤。
        Class cls = NSClassFromString(@"AVSystemController");
        if (cls) NSLog(@"[ScrollshotCC-WeChat] AVSystemController present, reason filter armed");
    });
}

@end

void WCRefreshVolumeTriggerState(void) {
    [[WCAudioVolumeObserver shared] refresh];
}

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
        WCRefreshVolumeTriggerState();
        WCInstallBackgroundObserver();
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCInstallDelegateHooks();
        WCRegisterWithPluginCollectorIfAvailable();
        WCRefreshVolumeTriggerState();
    }];
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        WCRefreshVolumeTriggerState(); // deactivates the media session we armed
    }];
    [center addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ WCRefreshVolumeTriggerState(); });
        }
    }];

    WCInstallDelegateHooks();
    WCRegisterWithPluginCollectorIfAvailable();
    WCRefreshVolumeTriggerState();
    WCInstallBackgroundObserver();
    NSLog(@"[ScrollshotCC-WeChat] hooks installed");
}
