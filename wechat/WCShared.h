#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const WCWeChatDisplayName;      // 滚动长截图(微信版)
FOUNDATION_EXPORT NSString * const WCWeChatVersionString;    // 1.0
FOUNDATION_EXPORT NSString * const WCWeChatTriggerURLString; // weixin://scrollshot

/// YES while a capture / review / save session is open.
BOOL WCCaptureIsActive(void);
/// Starts a capture session (main thread; ignored when already active or app not active).
void WCCaptureStart(void);
/// Central trigger entry: queues until the app is active, then starts a capture.
void WCTriggerFired(NSString *source);
/// Re-evaluates the volume-key trigger: activates the media audio session only
/// while a volume gesture is enabled and WeChat is in the foreground.
void WCRefreshVolumeTriggerState(void);
/// YES when `window` is our floating monitor window (so touches on it are not page scrolling).
BOOL WCIsMonitorWindow(id _Nullable window);
/// Called from the UIWindow sendEvent hook for touches in WeChat's own windows.
void WCNotifyTouchActivity(void);
/// Ends a capture session when the app goes to the background.
void WCAppDidEnterBackground(void);

/// Creates the WeChat-embedded settings page.
UIViewController *WCSettingsViewControllerCreate(void);

/// Imports a mockup pack zip into the sandbox; returns YES on success and a message.
BOOL WCImportMockupPackAtURL(NSURL *zipURL, NSString * _Nullable * _Nullable message);

/// Installs all runtime hooks (URL, gestures, settings entry, touch observer).
void WCInstallAllHooks(void);
/// Installs the UIViewController.viewDidAppear hook that injects the settings row.
void WCInstallSettingsEntryHook(void);
/// Registers the settings page with 插件收纳 (WCPluginsMgr) when that dylib is
/// present. Returns YES once registered; safe to call repeatedly (load order
/// between dylibs is not guaranteed, so callers retry on become-active).
BOOL WCRegisterWithPluginCollectorIfAvailable(void);
/// Registers the background-notification observer used to end capture safely.
void WCInstallBackgroundObserver(void);
/// Frontmost WeChat window (used for volume restore helper).
UIWindow * _Nullable WCKeyWindow(void);

NS_ASSUME_NONNULL_END
