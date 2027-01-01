#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#import "WCShared.h"
#import "WCConfig.h"
#import "SSScrollStitcher.h"
#import "SSFrameRenderer.h"
#import "SSLongEditor.h"

NSString * const WCWeChatDisplayName = @"滚动长截图";
NSString * const WCWeChatVersionString = @"2.2";
NSString * const WCWeChatTriggerURLString = @"weixin://scrollshot";

typedef NS_ENUM(NSInteger, WCCaptureState) {
    WCCaptureStateIdle = 0,
    WCCaptureStateCapturing,
    WCCaptureStateProcessing,
    WCCaptureStateReview,
    WCCaptureStateSaving
};

static WCCaptureState gWCState = WCCaptureStateIdle;
static NSUInteger gWCSessionGeneration = 0;
static SSScrollStitcher *gWCStitcher = nil;
static dispatch_queue_t gWCStitchQueue = NULL;
static BOOL gWCHasFrame = NO;
static CFTimeInterval gWCLastFrameTime = 0;
static CFTimeInterval gWCLastPreviewProduceTime = 0;
static CADisplayLink *gWCDisplayLink = nil;
static BOOL gWCSampleInFlight = NO;
static BOOL gWCPreviewInFlight = NO;
static BOOL gWCOpenEditorWhenReady = NO;
static BOOL gWCSuppressMonitor = NO;
static NSInteger gWCFrameTemplate = SSFrameTemplateNone;
static NSString *gWCFrameMockup = nil;
static UIImage *gWCRawPendingImage = nil; // 未套壳原图，编辑内切换素材用
static BOOL gWCCopyToPasteboard = NO;
static UIImage *gWCLastPreview = nil;
static UIImage *gWCPendingImage = nil;
static BOOL gWCSaveWhenReady = NO;
static BOOL gWCCopyWhenReady = NO;
static id gWCBackgroundObserver = nil;

@class WCMonitorController;

void WCMonitorSaveTapped(void);
void WCMonitorCopyTapped(void);
void WCMonitorDeleteTapped(void);
void WCMonitorPreviewTapped(void);

#pragma mark - Floating monitor UI

@interface WCMonitorController : UIViewController
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UILabel *loadingLabel;
@property (nonatomic, strong) UIButton *duplicateButton;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UIButton *deleteButton;
- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving;
@end

@interface WCMonitorWindow : UIWindow
@end

@implementation WCMonitorWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    WCMonitorController *controller = (WCMonitorController *)self.rootViewController;
    if (!hit || ![controller isKindOfClass:WCMonitorController.class]) return nil;
    if ([hit isDescendantOfView:controller.duplicateButton] ||
        [hit isDescendantOfView:controller.saveButton] ||
        [hit isDescendantOfView:controller.deleteButton] ||
        [hit isDescendantOfView:controller.previewView]) return hit;
    return nil;
}
@end

static WCMonitorWindow *gWCMonitorWindow = nil;
static WCMonitorController *gWCMonitorController = nil;


@implementation WCMonitorController {
    CGPoint _previewDragStart, _previewDragOrigin, _previewDragCurrent;
    BOOL _previewDragging;
    CGPoint _buttonDragStart, _buttonDragOrigin, _buttonDragCurrent;
    BOOL _buttonDragging;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    self.previewView = [UIImageView new];
    self.previewView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewView.backgroundColor = UIColor.clearColor;
    self.previewView.opaque = NO;
    self.previewView.clipsToBounds = NO;
    // Display only: touches starting on the preview (e.g. a bottom-to-top
    // swipe from the lower-left corner) must fall through to WeChat's
    // scroll view instead of being swallowed by the monitor window.
    self.previewView.userInteractionEnabled = YES;
    [self.previewView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(previewTapped)]];
    // 自定义位置：长按拖动（同越狱版 0.35s）。监控窗 hitTest 只放行
    // 预览/按键，触摸不落宿主滚动；长按默认 cancelsTouchesInView，
    // 拖完松手不会误触发预览点按/按键点击。未开启时手势直接返回。
    UILongPressGestureRecognizer *previewPan = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(previewPanned:)];
    previewPan.minimumPressDuration = 0.35;
    [self.previewView addGestureRecognizer:previewPan];
    [self.view addSubview:self.previewView];

    self.loadingLabel = [UILabel new];
    self.loadingLabel.text = @"正在准备预览…";
    self.loadingLabel.textAlignment = NSTextAlignmentCenter;
    self.loadingLabel.numberOfLines = 0;
    self.loadingLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    self.loadingLabel.textColor = UIColor.secondaryLabelColor;
    self.loadingLabel.userInteractionEnabled = NO;
    [self.view addSubview:self.loadingLabel];

    self.duplicateButton = [self button:@"复制" kind:@"copy" action:@selector(copyTapped)];
    self.saveButton = [self button:@"保存" kind:@"save" action:@selector(saveTapped)];
    self.deleteButton = [self button:@"删除" kind:@"delete" action:@selector(deleteTapped)];
    [self.view addSubview:self.duplicateButton];
    [self.view addSubview:self.saveButton];
    [self.view addSubview:self.deleteButton];
    for (UIButton *b in @[self.duplicateButton, self.saveButton, self.deleteButton]) {
        UILongPressGestureRecognizer *bp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(buttonsPanned:)];
        bp.minimumPressDuration = 0.35;
        [b addGestureRecognizer:bp];
    }
}

// 拖动中只改内存中的当前原点并 relayout，松手才写一次配置
// （CFPreferences 同步不进拖动/采集热路径，不拖 60fps）。
- (void)previewPanned:(UILongPressGestureRecognizer *)pan {
    if (!WCConfigInteger(@"monitorCustom", 0)) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        _previewDragOrigin = self.previewView.frame.origin;
        _previewDragCurrent = _previewDragOrigin;
        _previewDragStart = [pan locationInView:self.view];
        _previewDragging = YES;
    }
    if (!_previewDragging) return;
    CGPoint loc = [pan locationInView:self.view];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat pScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"previewScale", 1.0)));
    CGFloat previewW = 132.0 * pScale, previewH = 264.0 * pScale;
    CGPoint origin = CGPointMake(_previewDragOrigin.x + loc.x - _previewDragStart.x,
                                 _previewDragOrigin.y + loc.y - _previewDragStart.y);
    origin.x = MAX(4.0, MIN(origin.x, CGRectGetWidth(bounds) - previewW - 4.0));
    origin.y = MAX(safe.top + 4.0, MIN(origin.y, CGRectGetHeight(bounds) - safe.bottom - previewH - 4.0));
    _previewDragCurrent = origin;
    [self.view setNeedsLayout];
    if (pan.state == UIGestureRecognizerStateEnded ||
        pan.state == UIGestureRecognizerStateCancelled ||
        pan.state == UIGestureRecognizerStateFailed) {
        _previewDragging = NO;
        WCConfigSetObject(@"monitorX", @(origin.x / MAX(1.0, CGRectGetWidth(bounds) - previewW)));
        WCConfigSetObject(@"monitorY", @(origin.y / MAX(1.0, CGRectGetHeight(bounds) - previewH)));
        [self.view setNeedsLayout];
    }
}

- (void)buttonsPanned:(UILongPressGestureRecognizer *)pan {
    if (!WCConfigInteger(@"buttonCustom", 0)) return;
    BOOL vertical = WCConfigInteger(@"buttonLayout", 0) == 1;
    if (pan.state == UIGestureRecognizerStateBegan) {
        // 整组原点：竖排取最上键、横排取最左键
        _buttonDragOrigin = vertical ? self.deleteButton.frame.origin : self.duplicateButton.frame.origin;
        _buttonDragCurrent = _buttonDragOrigin;
        _buttonDragStart = [pan locationInView:self.view];
        _buttonDragging = YES;
    }
    if (!_buttonDragging) return;
    CGPoint loc = [pan locationInView:self.view];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat bScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"buttonScale", 1.0)));
    CGFloat buttonW = 64.0 * bScale, buttonH = 44.0 * bScale, buttonGap = 10.0;
    CGFloat totalW = vertical ? buttonW : buttonW * 3.0 + buttonGap * 2.0;
    CGFloat totalH = vertical ? buttonH * 3.0 + buttonGap * 2.0 : buttonH;
    CGPoint origin = CGPointMake(_buttonDragOrigin.x + loc.x - _buttonDragStart.x,
                                 _buttonDragOrigin.y + loc.y - _buttonDragStart.y);
    origin.x = MAX(4.0, MIN(origin.x, CGRectGetWidth(bounds) - totalW - 4.0));
    origin.y = MAX(safe.top + 4.0, MIN(origin.y, CGRectGetHeight(bounds) - safe.bottom - totalH - 4.0));
    _buttonDragCurrent = origin;
    [self.view setNeedsLayout];
    if (pan.state == UIGestureRecognizerStateEnded ||
        pan.state == UIGestureRecognizerStateCancelled ||
        pan.state == UIGestureRecognizerStateFailed) {
        _buttonDragging = NO;
        WCConfigSetObject(@"buttonX", @(origin.x / MAX(1.0, CGRectGetWidth(bounds))));
        WCConfigSetObject(@"buttonY", @(origin.y / MAX(1.0, CGRectGetHeight(bounds))));
        [self.view setNeedsLayout];
    }
}

- (UIButton *)button:(NSString *)title kind:(NSString *)kind action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityIdentifier = kind;
    [self restyleButton:button title:title kind:kind];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)restyleButton:(UIButton *)button title:(NSString *)title kind:(NSString *)kind {
    NSInteger mode = WCConfigInteger(@"btnDisplayMode", 0);
    BOOL busyTitle = [title containsString:@"…"] || [title isEqualToString:@"重试"];
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = (mode == 1 && !busyTitle) ? nil : title;
    config.image = (busyTitle || mode == 2) ? nil : WCButtonIcon(kind, (mode == 1 ? 20.0 : 13.0) * WCButtonIconScale());
    config.imagePlacement = NSDirectionalRectEdgeLeading;
    config.imagePadding = 2.5;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4.0, 2.0, 4.0, 2.0);
    config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    UIBackgroundConfiguration *bg = config.background;
    bg.cornerRadius = WCButtonCornerRadius(kind);
    config.background = bg;
    config.baseBackgroundColor = [WCButtonBackgroundColor(kind) colorWithAlphaComponent:WCButtonBackgroundAlpha(kind)];
    config.baseForegroundColor = WCButtonTextColor(kind);
    UIColor *iconColor = WCButtonIconColor(kind);
    config.imageColorTransformer = ^UIColor *(__unused UIColor *incoming) { return iconColor; };
    config.titleLineBreakMode = NSLineBreakByClipping;
    CGFloat fontSize = 10.5 * WCButtonTextScale();
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey, id> *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration = config;
    button.enabled = YES;
    button.alpha = 1.0;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.28;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);
}

- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ [self updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving]; }); return; }
    if (preview) {
        [UIView performWithoutAnimation:^{ self.previewView.image = preview; }];
        self.loadingLabel.hidden = YES;
    } else if (!busy && !saving && !self.previewView.image) {
        self.loadingLabel.hidden = NO;
    }
    NSString *saveTitle = busy ? @"整理中…" : (saving ? @"保存中…" : (retry ? @"重试" : @"保存"));
    [self restyleButton:self.duplicateButton title:@"复制" kind:@"copy"];
    [self restyleButton:self.saveButton title:saveTitle kind:@"save"];
    [self restyleButton:self.deleteButton title:@"删除" kind:@"delete"];
    // 三按键同步实体出现：永不 disabled/半透，点按由状态机守卫。
    self.saveButton.enabled = YES; self.duplicateButton.enabled = YES; self.deleteButton.enabled = YES;
    self.saveButton.alpha = 1.0; self.duplicateButton.alpha = 1.0; self.deleteButton.alpha = 1.0;
    (void)canSave;
}


- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat pScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"previewScale", 1.0)));
    CGFloat bScale = MAX(0.6, MIN(1.2, WCConfigDouble(@"buttonScale", 1.0)));
    CGFloat previewW = 132.0 * pScale, previewH = 264.0 * pScale;
    CGFloat buttonW = 64.0 * bScale, buttonH = 44.0 * bScale, buttonGap = 10.0;
    BOOL vertical = WCConfigInteger(@"buttonLayout", 0) == 1;
    CGFloat groupW = vertical ? buttonW : buttonW * 3.0 + buttonGap * 2.0;
    CGFloat groupH = vertical ? buttonH * 3.0 + buttonGap * 2.0 : buttonH;
    CGFloat side = 10.0, bottom = 10.0;
    // 横排默认按键在预览下方，默认位置预留整组高度不溢出底边
    CGFloat panelH = vertical ? previewH : previewH + 8.0 + buttonH;
    CGFloat x = side;
    CGFloat y = CGRectGetHeight(bounds) - safe.bottom - bottom - panelH;
    if (_previewDragging) {
        x = _previewDragCurrent.x;
        y = _previewDragCurrent.y;
    } else if (WCConfigInteger(@"monitorCustom", 0) && WCConfigObject(@"monitorX")) {
        x = WCConfigDouble(@"monitorX", 0) * MAX(1.0, CGRectGetWidth(bounds) - previewW);
        y = WCConfigDouble(@"monitorY", 0) * MAX(1.0, CGRectGetHeight(bounds) - previewH);
    }
    x = MAX(4.0, MIN(x, CGRectGetWidth(bounds) - previewW - 4.0));
    y = MAX(safe.top + 4.0, MIN(y, CGRectGetHeight(bounds) - safe.bottom - previewH - 4.0));
    self.previewView.frame = CGRectMake(x, y, previewW, previewH);
    self.loadingLabel.frame = self.previewView.frame;
    CGFloat bx, by;
    if (vertical) {
        // 竖排在预览右侧，预览拖到右边缘整组翻到左侧
        bx = x + previewW + 2.0;
        if (bx + buttonW > CGRectGetWidth(bounds) - 4.0) bx = x - buttonW - 2.0;
        by = y + (previewH - groupH) / 2.0;
    } else {
        // 横排在预览下方左对齐；下方放不下翻到预览上方，右溢出贴边左移
        bx = x;
        by = y + previewH + 8.0;
        if (by + buttonH > CGRectGetHeight(bounds) - safe.bottom - 4.0) by = y - 8.0 - buttonH;
    }
    if (_buttonDragging) {
        bx = _buttonDragCurrent.x;
        by = _buttonDragCurrent.y;
    } else if (WCConfigInteger(@"buttonCustom", 0) && WCConfigObject(@"buttonX")) {
        bx = WCConfigDouble(@"buttonX", 0) * CGRectGetWidth(bounds);
        by = WCConfigDouble(@"buttonY", 0) * CGRectGetHeight(bounds);
    }
    bx = MAX(4.0, MIN(bx, CGRectGetWidth(bounds) - groupW - 4.0));
    by = MAX(safe.top + 4.0, MIN(by, CGRectGetHeight(bounds) - safe.bottom - groupH - 4.0));
    if (vertical) {
        self.deleteButton.frame = CGRectMake(bx, by, buttonW, buttonH);
        self.duplicateButton.frame = CGRectMake(bx, by + buttonH + buttonGap, buttonW, buttonH);
        self.saveButton.frame = CGRectMake(bx, by + (buttonH + buttonGap) * 2.0, buttonW, buttonH);
    } else {
        self.duplicateButton.frame = CGRectMake(bx, by, buttonW, buttonH);
        self.saveButton.frame = CGRectMake(bx + buttonW + buttonGap, by, buttonW, buttonH);
        self.deleteButton.frame = CGRectMake(bx + (buttonW + buttonGap) * 2.0, by, buttonW, buttonH);
    }
}

- (void)previewTapped { WCMonitorPreviewTapped(); }
- (void)copyTapped { WCMonitorCopyTapped(); }
- (void)saveTapped { WCMonitorSaveTapped(); }
- (void)deleteTapped { WCMonitorDeleteTapped(); }

@end

#pragma mark - Small helpers

UIWindow *WCKeyWindow(void) {
    UIWindow *fallback = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.windowLevel != UIWindowLevelNormal) continue;
        if (w.isKeyWindow) return w;
        if (!fallback && !w.hidden && w.bounds.size.width > 0) fallback = w;
    }
    if (fallback) return fallback;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (!w.hidden && w.bounds.size.width > 0 && w != gWCMonitorWindow) return w;
    }
    return nil;
}

static UIWindowScene *WCAppScene(void) {
    UIWindow *kw = WCKeyWindow();
    if (kw.windowScene) return kw.windowScene;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
    }
    return nil;
}

static void WCVibrate(void) {
    NSInteger level = WCConfigInteger(@"hapticLevel", 1);
    if (level <= 0) return;
    if (level >= 4) { AudioServicesPlaySystemSound(4095); return; }
    UIImpactFeedbackStyle style = level == 1 ? UIImpactFeedbackStyleLight :
                                  level == 2 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleHeavy;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:style] impactOccurred];
}

static UIImage *WCDownsamplePreview(UIImage *image, CGSize maximum) {
    if (!image.CGImage) return image;
    size_t w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    if (!w || !h) return image;
    CGFloat scale = MIN(1.0, MIN(maximum.width / (CGFloat)w, maximum.height / (CGFloat)h));
    if (scale >= 0.999) return image;
    CGSize size = CGSizeMake(MAX(1.0, floor((CGFloat)w * scale)), MAX(1.0, floor((CGFloat)h * scale)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationHigh);
        [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
    }];
}

static UIWindow *gWCToastWindow = nil;
static void WCShowToast(NSString *message) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCShowToast(message); }); return; }
    if (message.length == 0) return;
    UIWindowScene *scene = WCAppScene();
    if (gWCToastWindow) { gWCToastWindow.hidden = YES; gWCToastWindow = nil; }
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
    window.backgroundColor = UIColor.clearColor;
    window.windowLevel = UIWindowLevelAlert + 100;
    window.userInteractionEnabled = NO;
    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = UIColor.clearColor;
    window.rootViewController = vc;
    UILabel *label = [UILabel new];
    label.text = message;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.78];
    label.layer.cornerRadius = 15.0;
    label.layer.masksToBounds = YES;
    CGSize textSize = [message sizeWithAttributes:@{ NSFontAttributeName: label.font }];
    CGFloat w = ceil(textSize.width) + 28.0, h = 34.0;
    label.frame = CGRectMake((CGRectGetWidth(window.bounds) - w) / 2.0, CGRectGetHeight(window.bounds) * 0.72, w, h);
    [vc.view addSubview:label];
    window.hidden = NO;
    gWCToastWindow = window;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gWCToastWindow == window) { window.hidden = YES; gWCToastWindow = nil; }
    });
}

static void WCProducePreviewOnStitchQueue(BOOL force);

#pragma mark - Monitor show / hide

// The monitor lives in its own window at UIWindowLevelAlert + 50. Snapshot
// capture renders only WeChat's main window, not this higher-level floating
// window (and the fallback path snapshots only the key window), so the panel
// can stay visible for the whole capture. The old build hid it while
// scrolling and discarded every frame taken while it was shown, which made
// it look as if capture only happened once you stopped and the preview
// popped up. Frames are now accepted whether or not the panel is visible;
// frames keep appending while it is visible.

static void WCApplyMonitorUpdate(void) {
    if (gWCSuppressMonitor) return;
    if (!gWCMonitorController) return;
    BOOL capturing = (gWCState == WCCaptureStateCapturing);
    BOOL saving = (gWCState == WCCaptureStateSaving);
    BOOL busy = (gWCState == WCCaptureStateProcessing);
    BOOL canSave = capturing ? gWCHasFrame : (gWCState == WCCaptureStateReview);
    [gWCMonitorController updatePreview:gWCLastPreview busy:busy canSave:canSave retry:NO saving:saving];
}

static void WCSetMonitorVisible(BOOL visible) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCSetMonitorVisible(visible); }); return; }
    if (visible) {
        if (!gWCMonitorWindow) {
            UIWindowScene *scene = WCAppScene();
            WCMonitorController *controller = [WCMonitorController new];
            [controller loadViewIfNeeded];
            WCMonitorWindow *window = scene ? [[WCMonitorWindow alloc] initWithWindowScene:scene] : [[WCMonitorWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
            window.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
            window.backgroundColor = UIColor.clearColor;
            window.windowLevel = UIWindowLevelAlert + 50;
            window.rootViewController = controller;
            window.hidden = NO;
            gWCMonitorController = controller;
            gWCMonitorWindow = window;
        } else {
            gWCMonitorWindow.hidden = NO;
        }
        WCApplyMonitorUpdate();
        if (gWCState == WCCaptureStateCapturing && gWCStitchQueue) {
            dispatch_async(gWCStitchQueue, ^{ WCProducePreviewOnStitchQueue(YES); });
        }
    } else {
        if (gWCMonitorWindow) gWCMonitorWindow.hidden = YES;
    }
}

BOOL WCIsMonitorWindow(id window) {
    return window != nil && window == (id)gWCMonitorWindow;
}

void WCNotifyTouchActivity(void) {
    if (![NSThread isMainThread]) return;
    if (gWCState != WCCaptureStateCapturing) return;
    // Deliberately do not hide the monitor here: it is not recorded, its
    // preview area is touch-transparent, and hiding/showing it mid-swipe was
    // what broke bottom-to-top scrolling.
}

#pragma mark - Stitching

static void WCProducePreviewOnStitchQueue(BOOL force) {
    if (!gWCStitcher) return;
    // Preview refreshes at 120 Hz while capture stays 60 fps. The render
    // size is kept at the monitor's 2x pixel size (396x792) so producing a
    // preview every frame stays cheap enough not to stall the stitch queue.
    CFTimeInterval now = CACurrentMediaTime();
    if (!force && now - gWCLastPreviewProduceTime < 1.0 / 120.0) return;
    gWCLastPreviewProduceTime = now;
    UIImage *preview = [gWCStitcher previewImageWithMaxSize:CGSizeMake(396, 792)];
    if (!preview) return;
    if (gWCFrameMockup.length) preview = SSMockupPreviewImage(preview, gWCFrameMockup, CGSizeMake(396, 792)) ?: preview;
    else if (gWCFrameTemplate != SSFrameTemplateNone) preview = SSApplyFrameTemplate(preview, gWCFrameTemplate) ?: preview;
    preview = WCDownsamplePreview(preview, CGSizeMake(396, 792));
    gWCLastPreview = preview;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gWCState == WCCaptureStateCapturing) WCApplyMonitorUpdate();
    });
}

#pragma mark - Window snapshot capture (no ReplayKit, no recording prompt)
//
// 只快照微信主窗口（监控窗是独立高层级窗口，不入镜），不走 ReplayKit，
// 因此不会弹「是否允许录制」。CADisplayLink 60fps 驱动，主线程把主窗口
// layer 渲染进复用的 BGRA 位图上下文，像素拷贝后送拼接队列 appendPixels。
// 拼接忙时丢帧（in-flight 门），不阻塞主线程滚动。

static CGContextRef gWCSnapshotContext = NULL;
static uint8_t *gWCSnapshotBuffer = NULL;
static size_t gWCSnapshotBytesPerRow = 0;
static int gWCSnapshotWidth = 0;
static int gWCSnapshotHeight = 0;

static BOOL WCEnsureSnapshotContext(int width, int height) {
    if (gWCSnapshotContext && gWCSnapshotWidth == width && gWCSnapshotHeight == height) return YES;
    if (gWCSnapshotContext) { CGContextRelease(gWCSnapshotContext); gWCSnapshotContext = NULL; }
    free(gWCSnapshotBuffer); gWCSnapshotBuffer = NULL;
    gWCSnapshotBytesPerRow = (size_t)width * 4;
    gWCSnapshotBuffer = malloc(gWCSnapshotBytesPerRow * (size_t)height);
    if (!gWCSnapshotBuffer) return NO;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    gWCSnapshotContext = CGBitmapContextCreate(gWCSnapshotBuffer, (size_t)width, (size_t)height,
                                               8, gWCSnapshotBytesPerRow, space,
                                               kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!gWCSnapshotContext) { free(gWCSnapshotBuffer); gWCSnapshotBuffer = NULL; return NO; }
    gWCSnapshotWidth = width;
    gWCSnapshotHeight = height;
    return YES;
}

@interface WCDisplayLinkTarget : NSObject
- (void)tick:(CADisplayLink *)link;
@end

static void WCStopDisplayLink(void) {
    [gWCDisplayLink invalidate];
    gWCDisplayLink = nil;
    gWCSampleInFlight = NO;
}

@implementation WCDisplayLinkTarget
- (void)tick:(__unused CADisplayLink *)link {
    if (gWCState != WCCaptureStateCapturing) return;
    CFTimeInterval now = CACurrentMediaTime();
    // 采集仍 60fps 门控；间隔 tick 只补一帧预览（120Hz），不采新帧。
    // in-flight 门防拼接队列堆积，忙时直接丢补帧。
    if (now - gWCLastFrameTime < 1.0 / 60.0) {
        if (gWCHasFrame && gWCStitchQueue && !gWCPreviewInFlight) {
            gWCPreviewInFlight = YES;
            dispatch_async(gWCStitchQueue, ^{
                WCProducePreviewOnStitchQueue(NO);
                dispatch_async(dispatch_get_main_queue(), ^{ gWCPreviewInFlight = NO; });
            });
        }
        return;
    }
    if (gWCSampleInFlight) return;
    UIWindow *window = WCKeyWindow();
    if (!window || window == gWCMonitorWindow) return;
    CGFloat scale = window.screen.scale > 0 ? window.screen.scale : UIScreen.mainScreen.scale;
    int width = (int)lround(window.bounds.size.width * scale);
    int height = (int)lround(window.bounds.size.height * scale);
    if (width <= 0 || height <= 0) return;
    if (!WCEnsureSnapshotContext(width, height)) return;
    gWCLastFrameTime = now;
    // 清晰度根源：renderInContext 按图层 contentsScale 栅格化（多为 1x），
    // 放大到 3x 位图就糊；越狱版走 CARenderServer 原生像素所以不糊。
    // 改 drawViewHierarchy + UIGraphicsImageRenderer 原生倍率快照，
    // 只画宿主主窗口：监控窗/toast/编辑窗都是独立窗口，不入镜。
    UIGraphicsImageRendererFormat *snapFormat = [UIGraphicsImageRendererFormat defaultFormat];
    snapFormat.scale = scale;
    snapFormat.opaque = YES;
    UIGraphicsImageRenderer *snapRenderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size format:snapFormat];
    __block BOOL snapDrawn = NO;
    UIImage *snapImage = [snapRenderer imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
        snapDrawn = [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
    }];
    CGImageRef snapCG = snapImage.CGImage;
    if (snapDrawn && snapCG &&
        (int)CGImageGetWidth(snapCG) == width && (int)CGImageGetHeight(snapCG) == height) {
        CGContextSaveGState(gWCSnapshotContext);
        CGContextSetInterpolationQuality(gWCSnapshotContext, kCGInterpolationHigh);
        // 不翻转：CGContextDrawImage 在未翻转的 CG 坐标里本就正向绘制
        // （图顶落在 rect 上沿 = 位图内存首行），与拼接器自上而下的行序一致。
        // 旧 renderInContext 路径才需要翻转（图层坐标原点左上），
        // 这里再翻一次就会上下颠倒（真机已证）。
        CGContextDrawImage(gWCSnapshotContext, CGRectMake(0, 0, width, height), snapCG);
        CGContextRestoreGState(gWCSnapshotContext);
    } else {
        // 兜底：drawViewHierarchy 失败/尺寸不符时退回旧 renderInContext。
        CGContextSaveGState(gWCSnapshotContext);
        CGContextTranslateCTM(gWCSnapshotContext, 0, height);
        CGContextScaleCTM(gWCSnapshotContext, scale, -scale);
        [window.layer renderInContext:gWCSnapshotContext];
        CGContextRestoreGState(gWCSnapshotContext);
    }
    size_t bytes = gWCSnapshotBytesPerRow * (size_t)height;
    uint8_t *copy = malloc(bytes);
    if (!copy) return;
    memcpy(copy, gWCSnapshotBuffer, bytes);
    size_t bytesPerRow = gWCSnapshotBytesPerRow;
    NSUInteger generation = gWCSessionGeneration;
    gWCSampleInFlight = YES;
    dispatch_async(gWCStitchQueue, ^{
        BOOL appended = NO;
        if (generation == gWCSessionGeneration && gWCState == WCCaptureStateCapturing && gWCStitcher) {
            appended = [gWCStitcher appendPixels:copy bytesPerRow:bytesPerRow width:width height:height];
            if (appended) {
                gWCHasFrame = YES;
                WCProducePreviewOnStitchQueue(NO);
            }
        }
        free(copy);
        dispatch_async(dispatch_get_main_queue(), ^{ gWCSampleInFlight = NO; });
    });
}
@end

static void WCStartSnapshotCapture(void) {
    WCStopDisplayLink();
    static WCDisplayLinkTarget *target = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ target = [WCDisplayLinkTarget new]; });
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:target selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        // 预览 120Hz：displaylink 上限 120，采集在 tick 内仍 1/60 门控。
        link.preferredFrameRateRange = CAFrameRateRangeMake(60.0, 120.0, 120.0);
    } else {
        link.preferredFramesPerSecond = 120;
    }
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    gWCDisplayLink = link;
}


#pragma mark - Session lifecycle

static void WCEndSession(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCEndSession(); }); return; }
    gWCSessionGeneration++;
    gWCState = WCCaptureStateIdle;
    WCStopDisplayLink();
    // Defer monitor teardown to the next runloop turn: ending the session
    // from the delete button's own handler must not deallocate the window /
    // controller while UIKit is still dispatching that touch.
    WCMonitorWindow *window = gWCMonitorWindow;
    gWCMonitorWindow = nil;
    gWCMonitorController = nil;
    if (window) {
        window.hidden = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            window.rootViewController = nil;
        });
    }
    gWCPendingImage = nil;
    gWCRawPendingImage = nil; // 会话结束清原图，防旧原图配新成品进编辑器
    gWCLastPreview = nil;
    gWCHasFrame = NO;
    gWCSaveWhenReady = NO;
    gWCCopyWhenReady = NO;
    gWCOpenEditorWhenReady = NO;
    gWCSuppressMonitor = NO;
    // The stitch queue may still be appending a frame; release the stitcher
    // on that queue, and only if a new session has not replaced it.
    SSScrollStitcher *oldStitcher = gWCStitcher;
    if (oldStitcher && gWCStitchQueue) {
        dispatch_async(gWCStitchQueue, ^{
            if (gWCStitcher == oldStitcher) gWCStitcher = nil;
        });
    } else {
        gWCStitcher = nil;
    }
}

void WCAppDidEnterBackground(void) {
    if (gWCState == WCCaptureStateCapturing || gWCState == WCCaptureStateProcessing) {
        NSLog(@"[ScrollshotCC-WeChat] app entered background; ending capture");
        WCEndSession();
    }
}

BOOL WCCaptureIsActive(void) {
    return gWCState != WCCaptureStateIdle;
}

void WCCaptureStart(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCCaptureStart(); }); return; }
    if (gWCState != WCCaptureStateIdle) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;

    gWCState = WCCaptureStateCapturing;
    gWCSessionGeneration++;
    NSUInteger generation = gWCSessionGeneration;
    gWCHasFrame = NO;
    gWCPendingImage = nil;
    gWCRawPendingImage = nil; // 新采集清旧原图，finish 时重设
    gWCLastPreview = nil;
    gWCLastFrameTime = 0;
    gWCLastPreviewProduceTime = 0;
    gWCPreviewInFlight = NO;
    gWCSaveWhenReady = NO;
    gWCCopyWhenReady = NO;
    gWCFrameTemplate = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (gWCFrameTemplate < 0 || gWCFrameTemplate >= SSFrameTemplateCount) gWCFrameTemplate = SSFrameTemplateNone;
    gWCFrameMockup = WCConfigString(@"frameMockup", @"");
    if (!SSMockupPackInstalled()) gWCFrameMockup = @"";
    gWCCopyToPasteboard = WCConfigInteger(@"copyToPasteboard", 1) != 0;

    if (!gWCStitchQueue) gWCStitchQueue = dispatch_queue_create("com.ntonia.scrollshotcc.wechat.stitch", DISPATCH_QUEUE_SERIAL);
    gWCStitcher = [SSScrollStitcher new];

    WCVibrate();
    WCSetMonitorVisible(YES);

    WCStartSnapshotCapture();
    NSLog(@"[ScrollshotCC-WeChat] capture session started gen=%lu", (unsigned long)generation);
}

static NSString *gWCPendingTriggerSource = nil;
static CFTimeInterval gWCPendingTriggerDeadline = 0;

static void WCPendingTriggerRetry(void) {
    if (!gWCPendingTriggerSource) return;
    if (gWCState != WCCaptureStateIdle) { gWCPendingTriggerSource = nil; return; }
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
        NSString *source = gWCPendingTriggerSource;
        gWCPendingTriggerSource = nil;
        NSLog(@"[ScrollshotCC-WeChat] queued trigger firing now that app is active: %@", source);
        WCCaptureStart();
        return;
    }
    if (CACurrentMediaTime() >= gWCPendingTriggerDeadline) {
        NSLog(@"[ScrollshotCC-WeChat] queued trigger expired before app became active: %@", gWCPendingTriggerSource);
        gWCPendingTriggerSource = nil;
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ WCPendingTriggerRetry(); });
}

void WCTriggerFired(NSString *source) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCTriggerFired(source); }); return; }
    if (gWCState != WCCaptureStateIdle) {
        NSLog(@"[ScrollshotCC-WeChat] trigger ignored, capture already active: %@", source);
        return;
    }
    NSLog(@"[ScrollshotCC-WeChat] trigger fired: %@", source);
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
        gWCPendingTriggerSource = nil;
        WCCaptureStart();
        return;
    }
    // Shortcuts / cold-start URL delivery: the app is still inactive here.
    // Queue instead of dropping, and start as soon as it becomes active.
    BOOL alreadyQueued = gWCPendingTriggerSource != nil;
    gWCPendingTriggerSource = source ?: @"trigger";
    gWCPendingTriggerDeadline = CACurrentMediaTime() + 5.0;
    if (!alreadyQueued) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ WCPendingTriggerRetry(); });
    }
}

#pragma mark - Save / copy / delete

static void WCBeginSavePendingImage(void) {
    if (!gWCPendingImage || gWCState != WCCaptureStateReview) return;
    gWCState = WCCaptureStateSaving;
    UIImage *image = gWCPendingImage;
    WCApplyMonitorUpdate();
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            dispatch_async(dispatch_get_main_queue(), ^{
                gWCState = WCCaptureStateReview;
                gWCSuppressMonitor = NO;
                WCSetMonitorVisible(YES);
                WCApplyMonitorUpdate();
                WCShowToast(@"没有照片添加权限");
            });
            return;
        }
        NSData *png = UIImagePNGRepresentation(image);
        if (!png) {
            dispatch_async(dispatch_get_main_queue(), ^{
                gWCState = WCCaptureStateReview;
                WCApplyMonitorUpdate();
                WCShowToast(@"PNG 编码失败");
            });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];
        } completionHandler:^(BOOL success, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!success) {
                    gWCState = WCCaptureStateReview;
                    gWCSuppressMonitor = NO;
                    WCSetMonitorVisible(YES);
                    WCApplyMonitorUpdate();
                    WCShowToast(@"保存失败");
                    NSLog(@"[ScrollshotCC-WeChat] Photos save failed: %@", error);
                    return;
                }
                if (gWCCopyToPasteboard) UIPasteboard.generalPasteboard.image = image;
                WCEndSession();
                WCShowToast(gWCCopyToPasteboard ? @"已保存并复制到剪贴板" : @"已保存到照片");
            });
        }];
    }];
}

static void WCCopyPendingImage(void) {
    if (!gWCPendingImage || gWCState != WCCaptureStateReview) return;
    UIImage *image = gWCPendingImage;
    UIPasteboard.generalPasteboard.image = image;
    WCEndSession();
    WCShowToast(@"已复制到剪贴板");
}

void WCMonitorDeleteTapped(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCMonitorDeleteTapped(); }); return; }
    if (gWCState == WCCaptureStateIdle || gWCState == WCCaptureStateSaving) return;
    WCEndSession();
    NSLog(@"[ScrollshotCC-WeChat] capture deleted; nothing saved");
}

static void WCRequestFinish(void);
static void WCOpenEditor(void) {
    if (!gWCPendingImage || gWCState != WCCaptureStateReview) return;
    UIImage *image = gWCRawPendingImage ?: gWCPendingImage;
    WCSetMonitorVisible(NO);
    SSShowLongEditorWithMockup(image,
        gWCRawPendingImage ? gWCFrameMockup : nil,
        gWCRawPendingImage ? gWCFrameTemplate : SSFrameTemplateNone,
        WCAppScene(), ^(UIImage *edited, NSInteger action) {
        if (action == 2 && edited) {
            UIPasteboard.generalPasteboard.image = edited;
            WCEndSession();
            WCShowToast(@"已复制到剪贴板");
            return;
        }
        if (action == 1 && edited) {
            gWCPendingImage = edited;
            gWCSuppressMonitor = YES;
            WCBeginSavePendingImage();
            return;
        }
        if (edited) {
            gWCPendingImage = edited;
            gWCLastPreview = WCDownsamplePreview(edited, CGSizeMake(700, 1450));
        }
        WCSetMonitorVisible(YES);
        WCApplyMonitorUpdate();
    });
}

void WCMonitorPreviewTapped(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCMonitorPreviewTapped(); }); return; }
    if (gWCState == WCCaptureStateCapturing && gWCHasFrame) {
        gWCSaveWhenReady = NO; gWCCopyWhenReady = NO; gWCOpenEditorWhenReady = YES;
        WCRequestFinish(); return;
    }
    if (gWCState == WCCaptureStateReview && gWCPendingImage) WCOpenEditor();
}

static void WCRequestFinish(void) {
    if (gWCState != WCCaptureStateCapturing) return;
    gWCState = WCCaptureStateProcessing;
    NSUInteger generation = gWCSessionGeneration;
    WCStopDisplayLink();
    WCApplyMonitorUpdate();
    SSScrollStitcher *stitcher = gWCStitcher;
    dispatch_async(gWCStitchQueue, ^{
        UIImage *output = (stitcher && stitcher.frameCount > 0) ? [stitcher finish] : nil;
        gWCRawPendingImage = output;
        if (output) {
            if (gWCFrameMockup.length) output = SSApplyMockupFrame(output, gWCFrameMockup) ?: output;
            else if (gWCFrameTemplate != SSFrameTemplateNone) output = SSApplyFrameTemplate(output, gWCFrameTemplate) ?: output;
        }
        UIImage *preview = WCDownsamplePreview(output, CGSizeMake(700, 1450));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != gWCSessionGeneration) return;
            if (!output) {
                gWCState = WCCaptureStateReview;
                WCApplyMonitorUpdate();
                return;
            }
            gWCPendingImage = output;
            gWCLastPreview = preview;
            gWCHasFrame = YES;
            gWCState = WCCaptureStateReview;
            WCApplyMonitorUpdate();
            BOOL saveNow = gWCSaveWhenReady;
            BOOL copyNow = gWCCopyWhenReady;
            BOOL editorNow = gWCOpenEditorWhenReady;
            gWCSaveWhenReady = NO;
            gWCCopyWhenReady = NO;
            gWCOpenEditorWhenReady = NO;
            if (editorNow) WCOpenEditor();
            else if (saveNow) WCBeginSavePendingImage();
            else if (copyNow) WCCopyPendingImage();
        });
    });
}

void WCMonitorSaveTapped(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCMonitorSaveTapped(); }); return; }
    if (gWCState == WCCaptureStateCapturing) { gWCSaveWhenReady = YES; gWCCopyWhenReady = NO; WCRequestFinish(); return; }
    if (gWCState == WCCaptureStateReview) WCBeginSavePendingImage();
}

void WCMonitorCopyTapped(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCMonitorCopyTapped(); }); return; }
    if (gWCState == WCCaptureStateCapturing) { gWCCopyWhenReady = YES; gWCSaveWhenReady = NO; WCRequestFinish(); return; }
    if (gWCState == WCCaptureStateReview) WCCopyPendingImage();
}

#pragma mark - Runtime install entry (called once from WCMain)

void WCInstallBackgroundObserver(void) {
    if (gWCBackgroundObserver) return;
    gWCBackgroundObserver = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                                              object:nil
                                                                               queue:NSOperationQueue.mainQueue
                                                                          usingBlock:^(__unused NSNotification *note) {
        WCAppDidEnterBackground();
    }];
}
