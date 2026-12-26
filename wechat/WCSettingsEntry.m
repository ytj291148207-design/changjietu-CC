#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#import "WCShared.h"

static const NSInteger kWCSettingsHeaderTag = 0x57534343; // 'WSCC'

#pragma mark - 插件收纳 (WCPluginsMgr) compatibility
//
// 插件收纳 (wcplugins.dylib) collects plugin settings pages through
//   +[WCPluginsMgr sharedInstance]
//   -[WCPluginsMgr registerControllerWithTitle:version:controller:]
// where `controller` is an NSString class name (verified from that dylib's
// Objective-C metadata: WCPluginModel.controller is NSString, and its list
// controller instantiates it via NSClassFromString and pushes it).
//
// Dylib load order is not guaranteed, so registration is retried on
// did-finish-launching / did-become-active / opening WeChat's settings page,
// and only marked done after it actually succeeds. Once registered, our own
// standalone row at the top of WeChat settings is suppressed so the entry
// lives only inside 插件 → 滚动长截图. Without 插件收纳, the standalone
// text-only row remains as the fallback entry.

static BOOL gWCRegisteredWithPluginCollector = NO;

BOOL WCRegisterWithPluginCollectorIfAvailable(void) {
    if (gWCRegisteredWithPluginCollector) return YES;
    Class managerClass = NSClassFromString(@"WCPluginsMgr");
    if (!managerClass) return NO;
    SEL sharedSel = NSSelectorFromString(@"sharedInstance");
    SEL registerSel = NSSelectorFromString(@"registerControllerWithTitle:version:controller:");
    if (![managerClass respondsToSelector:sharedSel]) return NO;
    id manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, sharedSel);
    if (!manager || ![manager respondsToSelector:registerSel]) return NO;
    ((void (*)(id, SEL, NSString *, NSString *, NSString *))objc_msgSend)(
        manager, registerSel, @"滚动长截图", WCWeChatVersionString, @"WCSettingsController");
    gWCRegisteredWithPluginCollector = YES;
    NSLog(@"[ScrollshotCC-WeChat] registered with 插件收纳 (WCPluginsMgr)");
    return YES;
}

#pragma mark - Header row view (text only, no icon UI)

@interface WCSettingsHeaderView : UIView
@property (nonatomic, weak) UIViewController *hostController;
- (instancetype)initWithFrame:(CGRect)frame host:(UIViewController *)host;
@end

@implementation WCSettingsHeaderView {
    UIControl *_row;
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame host:(UIViewController *)host {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _hostController = host;
    self.backgroundColor = UIColor.clearColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    _row = [UIControl new];
    _row.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _row.layer.cornerRadius = 12.0;
    _row.layer.cornerCurve = kCACornerCurveContinuous;
    _row.layer.masksToBounds = YES;
    [_row addTarget:self action:@selector(rowTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_row];

    _label = [UILabel new];
    _label.text = @"滚动长截图";
    _label.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
    _label.textColor = UIColor.labelColor;
    [_row addSubview:_label];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat horizontalInset = 16.0;
    CGFloat width = self.bounds.size.width;
    _row.frame = CGRectMake(horizontalInset, 6.0, MAX(0.0, width - horizontalInset * 2.0), 56.0);
    _label.frame = CGRectMake(16.0, 0.0, MAX(0.0, _row.bounds.size.width - 32.0), _row.bounds.size.height);
}

- (void)rowTapped {
    UIViewController *host = self.hostController;
    if (!host) return;
    UIViewController *settings = WCSettingsViewControllerCreate();
    if (!settings) return;
    if (host.navigationController) {
        [host.navigationController pushViewController:settings animated:YES];
    } else {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
        [host presentViewController:nav animated:YES completion:nil];
    }
}

@end

#pragma mark - Settings page detection

static UITableView *WCFirstTableViewInView(UIView *view) {
    if (!view) return nil;
    UITableView *best = nil;
    CGFloat bestArea = 0.0;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:view];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:UITableView.class]) {
            CGFloat area = v.bounds.size.width * v.bounds.size.height;
            if (area > bestArea) { bestArea = area; best = (UITableView *)v; }
        }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
    return best;
}

static BOOL WCIsSettingsTitle(NSString *title) {
    if (![title isKindOfClass:NSString.class] || title.length == 0) return NO;
    NSString *t = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([t isEqualToString:@"设置"] || [t isEqualToString:@"設定"]) return YES;
    return [t.lowercaseString isEqualToString:@"settings"];
}

static BOOL WCControllerLooksLikeWeChatSettings(UIViewController *vc) {
    NSString *title = vc.navigationItem.title;
    if (![title isKindOfClass:NSString.class] || title.length == 0) title = vc.title;
    if (WCIsSettingsTitle(title)) return YES;
    UIView *titleView = vc.navigationItem.titleView;
    if ([titleView isKindOfClass:UILabel.class] && WCIsSettingsTitle(((UILabel *)titleView).text)) return YES;
    return NO;
}

static void WCConsiderSettingsEntry(UIViewController *vc) {
    if (!vc) return;
    if ([NSStringFromClass([vc class]) hasPrefix:@"WCSettings"]) return; // our own pages
    UINavigationController *nav = vc.navigationController;
    if (!nav || nav.viewControllers.count < 2) return;
    if (!WCControllerLooksLikeWeChatSettings(vc)) return;
    UITableView *table = WCFirstTableViewInView(vc.view);
    if (!table) return;
    // Prefer the 插件收纳 entry when that dylib is present; remove our
    // standalone row if it was injected before 插件收纳 finished loading.
    if (WCRegisterWithPluginCollectorIfAvailable()) {
        if (table.tableHeaderView && table.tableHeaderView.tag == kWCSettingsHeaderTag) {
            table.tableHeaderView = nil;
        }
        return;
    }
    UIView *header = table.tableHeaderView;
    if (header && header.tag == kWCSettingsHeaderTag) return;
    CGFloat width = table.bounds.size.width > 0 ? table.bounds.size.width : vc.view.bounds.size.width;
    WCSettingsHeaderView *entry = [[WCSettingsHeaderView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 68.0) host:vc];
    entry.tag = kWCSettingsHeaderTag;
    table.tableHeaderView = entry;
    NSLog(@"[ScrollshotCC-WeChat] settings row injected into %@", NSStringFromClass([vc class]));
}

#pragma mark - viewDidAppear hook

typedef void (*WCViewDidAppearFn)(id, SEL, BOOL);
static WCViewDidAppearFn gWCOrigViewDidAppear = NULL;
static BOOL gWCSettingsHookInstalled = NO;

static void WCViewDidAppearHook(id self, SEL _cmd, BOOL animated) {
    if (gWCOrigViewDidAppear) gWCOrigViewDidAppear(self, _cmd, animated);
    if ([self isKindOfClass:UIViewController.class]) WCConsiderSettingsEntry((UIViewController *)self);
    // WeChat may deactivate the audio session after voice/video playback;
    // re-arm the volume trigger (internally throttled, no-op when disabled).
    WCRefreshVolumeTriggerState();
}

void WCInstallSettingsEntryHook(void) {
    if (gWCSettingsHookInstalled) return;
    gWCSettingsHookInstalled = YES;
    Method method = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
    if (!method) return;
    gWCOrigViewDidAppear = (WCViewDidAppearFn)method_getImplementation(method);
    method_setImplementation(method, (IMP)WCViewDidAppearHook);
}
