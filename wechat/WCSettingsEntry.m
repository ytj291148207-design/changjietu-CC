#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import "WCShared.h"

static const NSInteger kWCSettingsHeaderTag = 0x57534343; // 'WSCC'

#pragma mark - Header row view

@interface WCSettingsHeaderView : UIView
@property (nonatomic, weak) UIViewController *hostController;
- (instancetype)initWithFrame:(CGRect)frame host:(UIViewController *)host;
@end

@implementation WCSettingsHeaderView {
    UIControl *_row;
    UILabel *_label;
    UIImageView *_icon;
    UIImageView *_chevron;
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

    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"photo.on.rectangle.angled"
                                                       withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium]]];
    _icon.tintColor = UIColor.systemBlueColor;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    [_row addSubview:_icon];

    _label = [UILabel new];
    _label.text = @"滚动长截图";
    _label.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
    _label.textColor = UIColor.labelColor;
    [_row addSubview:_label];

    _chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
                                                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold]]];
    _chevron.tintColor = UIColor.tertiaryLabelColor;
    _chevron.contentMode = UIViewContentModeScaleAspectFit;
    [_row addSubview:_chevron];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat horizontalInset = 16.0;
    CGFloat width = self.bounds.size.width;
    _row.frame = CGRectMake(horizontalInset, 6.0, MAX(0.0, width - horizontalInset * 2.0), 56.0);
    CGFloat rowW = _row.bounds.size.width;
    CGFloat rowH = _row.bounds.size.height;
    _icon.frame = CGRectMake(14.0, (rowH - 26.0) / 2.0, 26.0, 26.0);
    _label.frame = CGRectMake(CGRectGetMaxX(_icon.frame) + 12.0, 0.0, MAX(0.0, rowW - CGRectGetMaxX(_icon.frame) - 12.0 - 30.0), rowH);
    _chevron.frame = CGRectMake(rowW - 12.0 - 10.0, (rowH - 16.0) / 2.0, 10.0, 16.0);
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
}

void WCInstallSettingsEntryHook(void) {
    if (gWCSettingsHookInstalled) return;
    gWCSettingsHookInstalled = YES;
    Method method = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
    if (!method) return;
    gWCOrigViewDidAppear = (WCViewDidAppearFn)method_getImplementation(method);
    method_setImplementation(method, (IMP)WCViewDidAppearHook);
}
