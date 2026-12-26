#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "WCShared.h"

// ScrollshotCC WeChat edition (dylib 1.1)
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
        if (![bundle hasPrefix:@"com.tencent.xin"]) {
            NSLog(@"[ScrollshotCC-WeChat] not WeChat (bundle=%@); hooks skipped", bundle);
            return;
        }
        NSLog(@"[ScrollshotCC-WeChat] loading into %@", bundle);
        WCInstallAllHooks();
    }
}
