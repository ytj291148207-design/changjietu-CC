#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <ReplayKit/ReplayKit.h>
#import <Photos/Photos.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreImage/CoreImage.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#import "WCShared.h"
#import "WCConfig.h"
#import "SSScrollStitcher.h"
#import "SSFrameRenderer.h"

NSString * const WCWeChatDisplayName = @"滚动长截图(微信版)";
NSString * const WCWeChatVersionString = @"1.1";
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
static CFTimeInterval gWCLastTouchTime = 0;
static CFTimeInterval gWCLastPreviewProduceTime = 0;
static BOOL gWCPaused = NO;
static BOOL gWCUsingReplayKit = NO;
static RPScreenRecorder *gWCRecorder = nil;
static NSTimer *gWCFallbackTimer = nil;
static NSInteger gWCFrameTemplate = SSFrameTemplateNone;
static NSString *gWCFrameMockup = nil;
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

#pragma mark - Floating monitor UI

@interface WCMonitorController : UIViewController
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UILabel *loadingLabel;
@property (nonatomic, strong) UILabel *pausedLabel;
@property (nonatomic, strong) UIButton *pauseButton;
@property (nonatomic, strong) UIButton *duplicateButton;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UIButton *deleteButton;
- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving;
- (void)setPaused:(BOOL)paused capturing:(BOOL)capturing;
@end

@interface WCMonitorWindow : UIWindow
@end

@implementation WCMonitorWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    WCMonitorController *controller = (WCMonitorController *)self.rootViewController;
    if (!hit || ![controller isKindOfClass:WCMonitorController.class]) return nil;
    if ([hit isDescendantOfView:controller.pauseButton] ||
        [hit isDescendantOfView:controller.duplicateButton] ||
        [hit isDescendantOfView:controller.saveButton] ||
        [hit isDescendantOfView:controller.deleteButton]) return hit;
    return nil;
}
@end

static WCMonitorWindow *gWCMonitorWindow = nil;
static WCMonitorController *gWCMonitorController = nil;

static void WCTogglePaused(void);

@implementation WCMonitorController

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
    self.previewView.userInteractionEnabled = NO;
    [self.view addSubview:self.previewView];

    self.loadingLabel = [UILabel new];
    self.loadingLabel.text = @"正在准备预览…";
    self.loadingLabel.textAlignment = NSTextAlignmentCenter;
    self.loadingLabel.numberOfLines = 0;
    self.loadingLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    self.loadingLabel.textColor = UIColor.secondaryLabelColor;
    self.loadingLabel.userInteractionEnabled = NO;
    [self.view addSubview:self.loadingLabel];

    self.pausedLabel = [UILabel new];
    self.pausedLabel.text = @"已暂停";
    self.pausedLabel.textAlignment = NSTextAlignmentCenter;
    self.pausedLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    self.pausedLabel.textColor = UIColor.whiteColor;
    self.pausedLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.62];
    self.pausedLabel.layer.cornerRadius = 10.0;
    self.pausedLabel.layer.masksToBounds = YES;
    self.pausedLabel.hidden = YES;
    self.pausedLabel.userInteractionEnabled = NO;
    [self.view addSubview:self.pausedLabel];

    self.pauseButton = [self button:@"暂停" tint:UIColor.labelColor action:@selector(pauseTapped)];
    self.duplicateButton = [self button:@"复制" tint:[UIColor colorWithRed:0.07 green:0.58 blue:0.65 alpha:1.0] action:@selector(copyTapped)];
    self.saveButton = [self button:@"保存" tint:UIColor.systemBlueColor action:@selector(saveTapped)];
    self.deleteButton = [self button:@"删除" tint:UIColor.systemRedColor action:@selector(deleteTapped)];
    [self.view addSubview:self.pauseButton];
    [self.view addSubview:self.duplicateButton];
    [self.view addSubview:self.saveButton];
    [self.view addSubview:self.deleteButton];
}

- (UIButton *)button:(NSString *)title tint:(UIColor *)tint action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration grayButtonConfiguration];
    config.title = title; // text only, no icon UI
    config.image = nil;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4.0, 2.0, 4.0, 2.0);
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = tint;
    config.titleLineBreakMode = NSLineBreakByClipping;
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey, id> *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration = config;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ [self updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving]; }); return; }
    if (preview) {
        [UIView performWithoutAnimation:^{ self.previewView.image = preview; }];
        self.loadingLabel.hidden = YES;
    } else if (!busy && !saving && !self.previewView.image) {
        self.loadingLabel.hidden = NO;
    }
    UIButtonConfiguration *saveConfig = self.saveButton.configuration;
    saveConfig.title = busy ? @"整理中…" : (saving ? @"保存中…" : (retry ? @"重试" : @"保存"));
    saveConfig.image = nil;
    self.saveButton.configuration = saveConfig;
    self.saveButton.enabled = canSave && !busy && !saving;
    self.duplicateButton.enabled = canSave && !busy && !saving;
    self.deleteButton.enabled = !saving;
    self.saveButton.alpha = self.saveButton.enabled ? 1.0 : 0.48;
    self.duplicateButton.alpha = self.duplicateButton.enabled ? 1.0 : 0.48;
    self.deleteButton.alpha = self.deleteButton.enabled ? 1.0 : 0.48;
}

- (void)setPaused:(BOOL)paused capturing:(BOOL)capturing {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ [self setPaused:paused capturing:capturing]; }); return; }
    self.pausedLabel.hidden = !(capturing && paused);
    UIButtonConfiguration *config = self.pauseButton.configuration;
    config.title = paused ? @"继续" : @"暂停";
    self.pauseButton.configuration = config;
    self.pauseButton.enabled = capturing;
    self.pauseButton.alpha = capturing ? 1.0 : 0.48;
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat previewW = 132.0, previewH = 264.0, buttonH = 34.0, gapY = 8.0, bottom = 10.0, side = 10.0, buttonGap = 5.0;
    CGFloat totalH = previewH + gapY + buttonH;
    CGFloat x = side;
    CGFloat y = CGRectGetHeight(bounds) - safe.bottom - bottom - totalH;
    y = MAX(safe.top + 6.0, y);
    self.previewView.frame = CGRectMake(x, y, previewW, previewH);
    self.loadingLabel.frame = self.previewView.frame;
    self.pausedLabel.frame = CGRectMake(x + 8.0, y + 8.0, 56.0, 22.0);
    self.pauseButton.frame = CGRectMake(x + previewW - 60.0, y + 6.0, 54.0, 28.0);
    CGFloat buttonW = (previewW - buttonGap * 2.0) / 3.0;
    CGFloat by = y + previewH + gapY;
    self.duplicateButton.frame = CGRectMake(x, by, buttonW, buttonH);
    self.saveButton.frame = CGRectMake(x + buttonW + buttonGap, by, buttonW, buttonH);
    self.deleteButton.frame = CGRectMake(x + (buttonW + buttonGap) * 2.0, by, buttonW, buttonH);
}

- (void)pauseTapped { WCTogglePaused(); }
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
    AudioServicesPlaySystemSound(4095);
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

// The monitor lives in its own window at UIWindowLevelAlert + 50. ReplayKit
// in-app capture records WeChat's main window, not this higher-level floating
// window (and the fallback path snapshots only the key window), so the panel
// can stay visible for the whole capture. The old build hid it while
// scrolling and discarded every frame taken while it was shown, which made
// it look as if capture only happened once you stopped and the preview
// popped up. Frames are now accepted whether or not the panel is visible;
// only an explicit pause stops appending.

static void WCApplyMonitorUpdate(void) {
    if (!gWCMonitorController) return;
    BOOL capturing = (gWCState == WCCaptureStateCapturing);
    BOOL saving = (gWCState == WCCaptureStateSaving);
    BOOL busy = (gWCState == WCCaptureStateProcessing);
    BOOL canSave = capturing ? gWCHasFrame : (gWCState == WCCaptureStateReview);
    [gWCMonitorController updatePreview:gWCLastPreview busy:busy canSave:canSave retry:NO saving:saving];
    [gWCMonitorController setPaused:gWCPaused capturing:capturing];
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
    gWCLastTouchTime = CACurrentMediaTime();
    // Deliberately do not hide the monitor here: it is not recorded, its
    // preview area is touch-transparent, and hiding/showing it mid-swipe was
    // what broke bottom-to-top scrolling.
}

static void WCTogglePaused(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCTogglePaused(); }); return; }
    if (gWCState != WCCaptureStateCapturing) return;
    gWCPaused = !gWCPaused;
    gWCLastTouchTime = CACurrentMediaTime();
    WCSetMonitorVisible(YES);
    WCApplyMonitorUpdate();
}

#pragma mark - Stitching

static void WCProducePreviewOnStitchQueue(BOOL force) {
    if (!gWCStitcher) return;
    // Rendering a preview (plus any mockup frame) for every accepted frame
    // blocked the serial stitch queue that ReplayKit feeds synchronously,
    // dropping frames during fast swipes until consecutive frames no longer
    // overlapped enough to match. ~4 fps is plenty for a monitor thumbnail.
    CFTimeInterval now = CACurrentMediaTime();
    if (!force && now - gWCLastPreviewProduceTime < 0.30) return;
    gWCLastPreviewProduceTime = now;
    UIImage *preview = [gWCStitcher previewImageWithMaxSize:CGSizeMake(440, 860)];
    if (!preview) return;
    if (gWCFrameMockup.length) preview = SSMockupPreviewImage(preview, gWCFrameMockup, CGSizeMake(440, 860)) ?: preview;
    else if (gWCFrameTemplate != SSFrameTemplateNone) preview = SSApplyFrameTemplate(preview, gWCFrameTemplate) ?: preview;
    preview = WCDownsamplePreview(preview, CGSizeMake(440, 860));
    gWCLastPreview = preview;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gWCState == WCCaptureStateCapturing) WCApplyMonitorUpdate();
    });
}

static void WCStitchSampleBufferOnQueue(CMSampleBufferRef sampleBuffer) {
    if (gWCState != WCCaptureStateCapturing || !gWCStitcher) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gWCLastFrameTime < 0.030) return;
    gWCLastFrameTime = now;
    if (gWCPaused) return;
    CVImageBufferRef imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!imageBuffer) return;
    BOOL appended = NO;
    OSType format = CVPixelBufferGetPixelFormatType(imageBuffer);
    if (format == kCVPixelFormatType_32BGRA) {
        CVPixelBufferLockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
        uint8_t *base = (uint8_t *)CVPixelBufferGetBaseAddress(imageBuffer);
        size_t bytesPerRow = CVPixelBufferGetBytesPerRow(imageBuffer);
        int w = (int)CVPixelBufferGetWidth(imageBuffer);
        int h = (int)CVPixelBufferGetHeight(imageBuffer);
        if (base) appended = [gWCStitcher appendPixels:base bytesPerRow:bytesPerRow width:w height:h];
        CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
    } else {
        static CIContext *ciContext = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ ciContext = [CIContext contextWithOptions:nil]; });
        CIImage *ci = [CIImage imageWithCVPixelBuffer:imageBuffer];
        if (ci) {
            CGImageRef cg = [ciContext createCGImage:ci fromRect:ci.extent];
            if (cg) {
                UIImage *image = [UIImage imageWithCGImage:cg];
                CGImageRelease(cg);
                if (image) appended = [gWCStitcher appendImage:image];
            }
        }
    }
    if (appended) {
        gWCHasFrame = YES;
        WCProducePreviewOnStitchQueue(NO);
    }
}

#pragma mark - ReplayKit / fallback capture

static UIImage *WCSnapshotKeyWindow(void) {
    UIWindow *window = WCKeyWindow();
    if (!window) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = UIScreen.mainScreen.scale;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
    }];
}

static void WCStartFallbackTimer(NSUInteger generation) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [gWCFallbackTimer invalidate];
        gWCFallbackTimer = [NSTimer scheduledTimerWithTimeInterval:0.35 repeats:YES block:^(NSTimer *timer) {
            if (generation != gWCSessionGeneration || gWCState != WCCaptureStateCapturing) {
                [timer invalidate];
                return;
            }
            if (gWCPaused) return;
            UIImage *snapshot = WCSnapshotKeyWindow();
            if (!snapshot) return;
            dispatch_async(gWCStitchQueue, ^{
                if (generation != gWCSessionGeneration || gWCState != WCCaptureStateCapturing || !gWCStitcher) return;
                if ([gWCStitcher appendImage:snapshot]) {
                    gWCHasFrame = YES;
                    WCProducePreviewOnStitchQueue(NO);
                }
            });
        }];
        [[NSRunLoop mainRunLoop] addTimer:gWCFallbackTimer forMode:NSRunLoopCommonModes];
    });
}

static void WCStartReplayKit(NSUInteger generation) {
    RPScreenRecorder *recorder = [RPScreenRecorder sharedRecorder];
    gWCRecorder = recorder;
    recorder.microphoneEnabled = NO;
    [recorder startCaptureWithHandler:^(CMSampleBufferRef sampleBuffer, RPSampleBufferType bufferType, NSError *error) {
        if (bufferType != RPSampleBufferTypeVideo) return;
        if (!CMSampleBufferIsValid(sampleBuffer)) return;
        dispatch_sync(gWCStitchQueue, ^{
            if (generation != gWCSessionGeneration) return;
            WCStitchSampleBufferOnQueue(sampleBuffer);
        });
    } completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != gWCSessionGeneration || gWCState != WCCaptureStateCapturing) {
                if (!error) [recorder stopCaptureWithHandler:nil];
                return;
            }
            if (error) {
                NSLog(@"[ScrollshotCC-WeChat] ReplayKit start failed: %@; falling back to window snapshot", error);
                gWCUsingReplayKit = NO;
                WCStartFallbackTimer(generation);
            } else {
                gWCUsingReplayKit = YES;
                NSLog(@"[ScrollshotCC-WeChat] ReplayKit capture started");
            }
        });
    }];
}

#pragma mark - Session lifecycle

static void WCEndSession(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ WCEndSession(); }); return; }
    gWCSessionGeneration++;
    gWCState = WCCaptureStateIdle;
    [gWCFallbackTimer invalidate]; gWCFallbackTimer = nil;
    if (gWCUsingReplayKit && gWCRecorder.isRecording) {
        [gWCRecorder stopCaptureWithHandler:nil];
    }
    gWCUsingReplayKit = NO;
    gWCRecorder = nil;
    if (gWCMonitorWindow) {
        gWCMonitorWindow.hidden = YES;
        gWCMonitorWindow.rootViewController = nil;
    }
    gWCMonitorWindow = nil;
    gWCMonitorController = nil;
    gWCPaused = NO;
    gWCPendingImage = nil;
    gWCLastPreview = nil;
    gWCHasFrame = NO;
    gWCSaveWhenReady = NO;
    gWCCopyWhenReady = NO;
    gWCStitcher = nil;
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
    gWCUsingReplayKit = NO;
    gWCPaused = NO;
    gWCHasFrame = NO;
    gWCPendingImage = nil;
    gWCLastPreview = nil;
    gWCLastFrameTime = 0;
    gWCLastTouchTime = CACurrentMediaTime();
    gWCLastPreviewProduceTime = 0;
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

    WCStartReplayKit(generation);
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

static void WCRequestFinish(void) {
    if (gWCState != WCCaptureStateCapturing) return;
    gWCState = WCCaptureStateProcessing;
    NSUInteger generation = gWCSessionGeneration;
    [gWCFallbackTimer invalidate]; gWCFallbackTimer = nil;
    if (gWCUsingReplayKit && gWCRecorder.isRecording) [gWCRecorder stopCaptureWithHandler:nil];
    gWCUsingReplayKit = NO;
    WCApplyMonitorUpdate();
    SSScrollStitcher *stitcher = gWCStitcher;
    dispatch_async(gWCStitchQueue, ^{
        UIImage *output = (stitcher && stitcher.frameCount > 0) ? [stitcher finish] : nil;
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
            gWCSaveWhenReady = NO;
            gWCCopyWhenReady = NO;
            if (saveNow) WCBeginSavePendingImage();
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
