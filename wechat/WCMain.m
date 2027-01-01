#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "WCShared.h"
#import "SSFrameRenderer.h"

// ScrollshotCC global edition (2.1)
//
// Meant to be injected into a certificate-signed WeChat IPA (e.g. via a signing
// service / TrollStore / ESign style dylib injection). It has no jailbreak or
// MobileSubstrate dependencies: everything is installed from a constructor using
// the public Objective-C runtime.
//
// 1.1: hooks are installed synchronously in the constructor. The previous
// dispatch_async to the main queue could lose a cold-start weixin://scrollshot
// URL: iOS may deliver application:openURL:options: before that block runs,
// which made the Shortcuts trigger look like it did nothing.

__attribute__((constructor)) static void WCWeChatDylibInit(void) {
    @autoreleasepool {
        NSString *bundle = [NSBundle mainBundle].bundleIdentifier ?: @"";
        // 全局注入：任意 UIKit app 可用。排除 SpringBoard（与控制中心版
        // 共存，SpringBoard 侧由控制中心版负责）、系统设置（设置页走
        // PreferenceLoader bundle，避免类重复注册）、系统守护/键盘扩展。
        static NSSet<NSString *> *excluded = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            excluded = [NSSet setWithObjects:
                @"com.apple.springboard", @"com.apple.Preferences",
                @"com.apple.backboardd", @"com.apple.frontboardd",
                @"com.apple.Spotlight", @"com.apple.SiriViewService",
                @"com.apple.InCallService", @"com.apple.PassbookUIService", nil];
        });
        if ([excluded containsObject:bundle] || bundle.length == 0) {
            NSLog(@"[ScrollshotCC-Global] excluded process (bundle=%@); hooks skipped", bundle);
            return;
        }
        NSLog(@"[ScrollshotCC-WeChat] loading into %@", bundle);
        WCInstallAllHooks();
        // 安装/注销后（宿主首次启动）后台补齐套壳素材缓存；完成标记
        // 全齐后各宿主只 stat 核对，跨进程 flock 防多 App 重复扫。
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                SSMockupPrecacheAll();
            });
        }];
    }
}
