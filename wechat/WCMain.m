#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "WCShared.h"

// ScrollshotCC WeChat edition (dylib 1.0)
//
// Meant to be injected into a certificate-signed WeChat IPA (e.g. via a signing
// service / TrollStore / ESign style dylib injection). It has no jailbreak or
// MobileSubstrate dependencies: everything is installed from a constructor using
// the public Objective-C runtime.

__attribute__((constructor)) static void WCWeChatDylibInit(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *bundle = [NSBundle mainBundle].bundleIdentifier ?: @"";
            if (![bundle hasPrefix:@"com.tencent.xin"]) {
                NSLog(@"[ScrollshotCC-WeChat] not WeChat (bundle=%@); hooks skipped", bundle);
                return;
            }
            NSLog(@"[ScrollshotCC-WeChat] loading into %@", bundle);
            WCInstallAllHooks();
        });
    }
}
