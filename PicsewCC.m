#import <UIKit/UIKit.h>
#import <ControlCenterUIKit/CCUIToggleModule.h>
#import <Photos/Photos.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <string.h>
#import <stdlib.h>
#include <dlfcn.h>
#import "SSScrollStitcher.h"
#import "SSFrameRenderer.h"
#import "PCWConfig.h"

// Private UIKit screen capture used by SpringBoard's own screenshot pipeline.
extern UIImage *_UICreateScreenUIImage(void);

// Add-only TCC text for the SpringBoard host process; SpringBoard also carries
// the PhotosAdd private entitlement used by the native screenshot pipeline.
@interface NSBundle (ScrollshotPhotoUsage)
- (NSDictionary *)scrollshot_infoDictionary;
- (id)scrollshot_objectForInfoDictionaryKey:(NSString *)key;
@end
@implementation NSBundle (ScrollshotPhotoUsage)
- (NSDictionary *)scrollshot_infoDictionary {
    NSDictionary *d=[self scrollshot_infoDictionary];
    if(self!=NSBundle.mainBundle || d[@"NSPhotoLibraryAddUsageDescription"]) return d;
    NSMutableDictionary *m=[d mutableCopy] ?: [NSMutableDictionary dictionary];
    m[@"NSPhotoLibraryAddUsageDescription"]=@"保存滚动长截图到照片图库";
    return m;
}
- (id)scrollshot_objectForInfoDictionaryKey:(NSString *)key {
    id v=[self scrollshot_objectForInfoDictionaryKey:key];
    if(self==NSBundle.mainBundle && [key isEqualToString:@"NSPhotoLibraryAddUsageDescription"] && !v) return @"保存滚动长截图到照片图库";
    return v;
}
@end

static NSString * const kPCWIconDirectory = @"/var/mobile/Library/Preferences/PicsewCC";
static const char kPCWIconChangedNotification[] = "com.ntonia.scrollshotcc.iconchanged";
static const CGFloat kPCWTileCanvasSize = 56.0;

@interface CCUIContentModuleContext : NSObject
- (id)delegate;
- (void)dismissModule;
@end

static id gPCWModule = nil;
static BOOL gPCWRecordingActive = NO;
static BOOL gPCWSuppressSelection = NO;
static BOOL gPCWSaving = NO;
typedef NS_ENUM(NSInteger, PCWCaptureState) { PCWCaptureStateIdle=0, PCWCaptureStateStarting, PCWCaptureStateRecording, PCWCaptureStateProcessing, PCWCaptureStateReview, PCWCaptureStateSaving };
static PCWCaptureState gPCWState=PCWCaptureStateIdle;
static UIImage *gPCWPendingImage=nil;
static BOOL gPCWHasPendingResult=NO;
static NSUInteger gPCWStartGeneration = 0;
static NSInteger gPCWFrameTemplate = SSFrameTemplateNone;
static NSString *gPCWFrameMockup=nil;
static BOOL gPCWHasCapturedFrame=NO;
static BOOL gPCWSaveWhenReady=NO;
static int gPCWIconToken = -1;
static NSTimer *gPCWStartTimer = nil;
static NSTimer *gPCWCaptureTimer = nil;
static CADisplayLink *gPCWDisplayLink = nil;
static BOOL gPCWSampleInFlight = NO;
static SSScrollStitcher *gPCWAccumulator = nil;
static dispatch_queue_t gPCWFrameQueue;
static NSUInteger gPCWFrameCount = 0;
static CFTimeInterval gPCWLastCaptureTime = 0;
static BOOL gPCWCopyToPasteboard = NO;
static UIWindow *gPCWHUDWindow = nil;
static UIView *gPCWHUDPill = nil;
static UILabel *gPCWHUDLabel = nil;
static NSTimer *gPCWHUDTimer = nil;
static NSLayoutConstraint *gPCWHUDWidthConstraint = nil;
static NSLayoutConstraint *gPCWHUDHeightConstraint = nil;
static NSLayoutConstraint *gPCWHUDCenterXConstraint = nil;
static NSLayoutConstraint *gPCWHUDTopConstraint = nil;

#pragma mark - HUD

static UIWindow *PCWHUDWindow(void) {
    if (gPCWHUDWindow) return gPCWHUDWindow;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes.allObjects) {
        if (![candidate isKindOfClass:[UIWindowScene class]]) continue;
        if (scene == nil || candidate.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)candidate;
            if (scene.activationState == UISceneActivationStateForegroundActive) break;
        }
    }
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                             : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame = UIScreen.mainScreen.bounds;
    window.windowLevel = UIWindowLevelAlert + 20.0;
    window.backgroundColor = UIColor.clearColor;
    window.userInteractionEnabled = NO;
    window.hidden = YES;
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = UIColor.clearColor;
    window.rootViewController = root;

    UIView *pill = [UIView new];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.95];
    pill.layer.cornerRadius = 19.0;
    pill.layer.masksToBounds = YES;
    pill.layer.borderWidth = 1.0;
    pill.layer.borderColor = [UIColor colorWithRed:0.10 green:0.68 blue:0.33 alpha:0.35].CGColor;
    [root.view addSubview:pill];
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.textColor = [UIColor colorWithRed:0.02 green:0.54 blue:0.22 alpha:1.0];
    label.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.72;
    label.numberOfLines = 1;
    [pill addSubview:label];

    gPCWHUDWidthConstraint = [pill.widthAnchor constraintEqualToConstant:190.0];
    gPCWHUDHeightConstraint = [pill.heightAnchor constraintEqualToConstant:38.0];
    gPCWHUDCenterXConstraint = [pill.centerXAnchor constraintEqualToAnchor:root.view.centerXAnchor constant:0.0];
    gPCWHUDTopConstraint = [pill.topAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.topAnchor constant:10.0];
    [NSLayoutConstraint activateConstraints:@[
        gPCWHUDCenterXConstraint,
        gPCWHUDTopConstraint,
        gPCWHUDWidthConstraint,
        gPCWHUDHeightConstraint,
        [label.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:12.0],
        [label.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-12.0],
        [label.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor]
    ]];
    gPCWHUDPill = pill;
    gPCWHUDLabel = label;
    gPCWHUDWindow = window;
    return window;
}

static UIColor *PCWHUDColorFromHex(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]]) return fallback;
    const char *s = hex.UTF8String;
    if (!s) return fallback;
    if (*s == '#') s++;
    size_t len = strlen(s);
    if (len != 6 && len != 8) return fallback;
    unsigned int v = 0;
    for (size_t i = 0; i < len; i++) {
        int c = s[i], n;
        if (c >= '0' && c <= '9') n = c - '0';
        else if (c >= 'a' && c <= 'f') n = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') n = c - 'A' + 10;
        else return fallback;
        v = (v << 4) | (unsigned int)n;
    }
    if (len == 6) {
        return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                               green:((v >> 8) & 0xFF) / 255.0
                                blue:(v & 0xFF) / 255.0 alpha:1.0];
    }
    return [UIColor colorWithRed:((v >> 24) & 0xFF) / 255.0
                           green:((v >> 16) & 0xFF) / 255.0
                            blue:((v >> 8) & 0xFF) / 255.0
                           alpha:(v & 0xFF) / 255.0];
}

static void PCWHUDApplySettings(void) {
    if (!gPCWHUDPill || !gPCWHUDLabel) return;
    CGFloat width = fmax(50.0, fmin(200.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat height = fmax(10.0, fmin(50.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat top = fmax(-50.0, fmin(500.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
    gPCWHUDWidthConstraint.constant = width;
    gPCWHUDHeightConstraint.constant = height;
    gPCWHUDCenterXConstraint.constant = 0.0;
    gPCWHUDTopConstraint.constant = top;
    UIColor *textColor = PCWHUDColorFromHex(PCWConfigString(@"hudTextColor", @"058A38FF"),
        [UIColor colorWithRed:0.02 green:0.54 blue:0.22 alpha:1.0]);
    UIColor *bgColor = PCWHUDColorFromHex(PCWConfigString(@"hudBackgroundColor", @"FFFFFFF2"),
        [UIColor colorWithWhite:1.0 alpha:0.95]);
    gPCWHUDPill.backgroundColor = bgColor;
    gPCWHUDPill.layer.cornerRadius = height / 2.0;
    gPCWHUDPill.layer.borderColor = [textColor colorWithAlphaComponent:0.35].CGColor;
    gPCWHUDLabel.textColor = textColor;
    gPCWHUDLabel.font = [UIFont systemFontOfSize:fmax(8.0, fmin(16.0, height * 0.38))
                                         weight:UIFontWeightSemibold];
}

static void PCWHUDHide(void) {
    if (gPCWHUDTimer) { [gPCWHUDTimer invalidate]; gPCWHUDTimer = nil; }
    if (!gPCWHUDWindow) return;
    gPCWHUDWindow.hidden = YES;
    gPCWHUDWindow.alpha = 0.0;
    gPCWHUDLabel.text = nil;
}

static void PCWHUDShow(NSString *text, NSTimeInterval duration) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ PCWHUDShow(text, duration); });
        return;
    }
    UIWindow *window = PCWHUDWindow();
    if (gPCWHUDTimer) { [gPCWHUDTimer invalidate]; gPCWHUDTimer = nil; }
    PCWHUDApplySettings();
    gPCWHUDLabel.text = text;
    window.hidden = NO;
    window.alpha = 1.0;
    [window layoutIfNeeded];
    if (duration > 0.0) {
        gPCWHUDTimer = [NSTimer scheduledTimerWithTimeInterval:duration repeats:NO block:^(__unused NSTimer *timer) {
            PCWHUDHide();
        }];
    }
}

#pragma mark - Settings and glyph

static CGFloat PCWConfiguredIconSize(void) {
    CGFloat size = PCWConfigDouble(@"iconSize", 24.0);
    if (size < 8.0 || size > 48.0) size = 24.0;
    return size;
}

static UIImage *PCWCropTransparentGlyph(UIImage *image) {
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) return image;
    NSUInteger width = CGImageGetWidth(cgImage);
    NSUInteger height = CGImageGetHeight(cgImage);
    if (width < 2 || height < 2) return image;

    NSUInteger bytesPerRow = width;
    uint8_t *alpha = calloc(height * bytesPerRow, sizeof(uint8_t));
    if (!alpha) return image;
    CGContextRef context = CGBitmapContextCreate(alpha, width, height, 8, bytesPerRow, NULL, kCGImageAlphaOnly);
    if (!context) {
        free(alpha);
        return image;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImage);

    NSUInteger minX = width, minY = height, maxX = 0, maxY = 0;
    for (NSUInteger y = 0; y < height; y++) {
        for (NSUInteger x = 0; x < width; x++) {
            // Ignore faint glow. The Picsew logo has a soft right-side glow;
            // centering only the solid body avoids an optical left shift.
            if (alpha[y * bytesPerRow + x] <= 96) continue;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    CGContextRelease(context);
    free(alpha);
    if (minX == width || minY == height) return image;

    CGRect crop = CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1);
    CGImageRef cropped = CGImageCreateWithImageInRect(cgImage, crop);
    if (!cropped) return image;
    UIImage *result = [UIImage imageWithCGImage:cropped scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cropped);
    return result;
}

static UIImage *PCWCreateGlyphCanvas(UIImage *image) {
    if (!image) return nil;
    CGFloat targetSize = PCWConfiguredIconSize();
    CGFloat canvasSide = kPCWTileCanvasSize;
    CGSize canvas = CGSizeMake(canvasSide, canvasSide);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = UIScreen.mainScreen.scale;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGSize source = image.size;
        if (source.width <= 0.0 || source.height <= 0.0) return;
        CGFloat scale = MIN(targetSize / source.width, targetSize / source.height);
        CGSize drawSize = CGSizeMake(source.width * scale, source.height * scale);
        CGRect rect = CGRectMake((canvasSide - drawSize.width) / 2.0, (canvasSide - drawSize.height) / 2.0, drawSize.width, drawSize.height);
        [image drawInRect:rect];
    }];
}

static UIImage *PCWLoadCustomGlyph(void) {
    NSString *bundlePath = [[NSBundle bundleForClass:NSClassFromString(@"PicsewCC") ?: [NSObject class]] bundlePath];
    NSMutableArray<NSString *> *roots = [NSMutableArray array];
    if (bundlePath) [roots addObject:[bundlePath stringByAppendingPathComponent:@"CustomIcons"]];
    [roots addObject:kPCWIconDirectory];
    NSArray<NSArray *> *candidates = @[
        @[@"Icon@3x.png", @3.0],
        @[@"Glyph@3x.png", @3.0],
        @[@"Icon@2x.png", @2.0],
        @[@"Glyph@2x.png", @2.0],
        @[@"Icon.png", @1.0],
        @[@"Glyph.png", @1.0]
    ];
    for (NSString *customRoot in roots) {
        for (NSArray *candidate in candidates) {
            NSString *path = [customRoot stringByAppendingPathComponent:candidate[0]];
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (!data) continue;
            UIImage *image = [UIImage imageWithData:data scale:[candidate[1] doubleValue]];
            if (image.CGImage) return image;
        }
    }
    return nil;
}

static UIImage *PCWLoadGlyph(void) {
    UIImage *image = PCWLoadCustomGlyph();
    if (!image) {
        NSBundle *bundle = [NSBundle bundleForClass:NSClassFromString(@"PicsewCC") ?: [NSObject class]];
        image = [UIImage imageNamed:@"Icon" inBundle:bundle compatibleWithTraitCollection:nil];
    }
    if (!image) return nil;
    return PCWCreateGlyphCanvas(PCWCropTransparentGlyph(image));
}

#pragma mark - Live stitched preview monitor

static void PCWMonitorSaveTapped(void);
static void PCWMonitorDeleteTapped(void);

@interface PCWMonitorController : UIViewController
@property(nonatomic,strong) UIImageView *previewView;
@property(nonatomic,strong) UIButton *saveButton;
@property(nonatomic,strong) UIButton *deleteButton;
- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving;
@end

@interface PCWMonitorWindow : UIWindow
@end
@implementation PCWMonitorWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit=[super hitTest:point withEvent:event];
    PCWMonitorController *controller=(PCWMonitorController *)self.rootViewController;
    if(!hit||![controller isKindOfClass:PCWMonitorController.class])return nil;
    if([hit isDescendantOfView:controller.saveButton] || [hit isDescendantOfView:controller.deleteButton]) return hit;
    return nil; // Preview itself never intercepts page scrolling.
}
@end

static PCWMonitorController *gPCWMonitorController=nil;
static PCWMonitorWindow *gPCWMonitorWindow=nil;
static void PCWSetSnapshotExcluded(UIView *view) {
    if(!view)return;
    @try { [view.layer setValue:@(1<<1) forKey:@"disableUpdateMask"]; } @catch(__unused NSException *e) {}
    for(UIView *child in view.subviews) PCWSetSnapshotExcluded(child);
}

@implementation PCWMonitorController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.clearColor;
    self.previewView=[UIImageView new];
    self.previewView.contentMode=UIViewContentModeScaleAspectFit;
    self.previewView.backgroundColor=UIColor.clearColor;
    self.previewView.opaque=NO;
    self.previewView.clipsToBounds=NO;
    [self.view addSubview:self.previewView];
    self.saveButton=[self button:@"保存" tint:UIColor.systemGreenColor action:@selector(saveTapped)];
    self.deleteButton=[self button:@"删除" tint:UIColor.systemRedColor action:@selector(deleteTapped)];
    [self.view addSubview:self.saveButton];
    [self.view addSubview:self.deleteButton];
}
- (UIButton *)button:(NSString *)title tint:(UIColor *)tint action:(SEL)action {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.titleLabel.font=[UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    button.backgroundColor=[tint colorWithAlphaComponent:0.86];
    button.layer.cornerRadius=10.0;
    button.layer.shadowColor=UIColor.blackColor.CGColor;
    button.layer.shadowOpacity=0.2;
    button.layer.shadowRadius=4.0;
    button.layer.shadowOffset=CGSizeMake(0,2);
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving {
    if(![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(),^{[self updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving];}); return; }
    if(preview) [UIView performWithoutAnimation:^{ self.previewView.image=preview; }];
    [self.saveButton setTitle:busy?@"整理中…":(saving?@"保存中…":(retry?@"重试":@"保存")) forState:UIControlStateNormal];
    self.saveButton.enabled=canSave&&!busy&&!saving;
    self.deleteButton.enabled=!saving;
    self.saveButton.alpha=self.saveButton.enabled?1.0:0.48;
    self.deleteButton.alpha=self.deleteButton.enabled?1.0:0.48;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat previewW=158.0, previewH=320.0, buttonH=42.0, gapY=8.0, bottom=10.0, side=10.0, buttonGap=8.0;
    CGFloat totalH=previewH+gapY+buttonH;
    CGFloat x=side;
    CGFloat y=CGRectGetHeight(bounds)-safe.bottom-bottom-totalH;
    y=MAX(safe.top+6.0,y);
    self.previewView.frame=CGRectMake(x,y,previewW,previewH);
    CGFloat buttonW=(previewW-buttonGap)/2.0;
    CGFloat by=y+previewH+gapY;
    self.saveButton.frame=CGRectMake(x,by,buttonW,buttonH);
    self.deleteButton.frame=CGRectMake(x+buttonW+buttonGap,by,buttonW,buttonH);
}
- (void)saveTapped { PCWMonitorSaveTapped(); }
- (void)deleteTapped { PCWMonitorDeleteTapped(); }
@end

static UIWindowScene *PCWMonitorScene(void) {
    UIWindowScene *fallback=nil;
    for(UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if(![candidate isKindOfClass:UIWindowScene.class])continue;
        UIWindowScene *scene=(UIWindowScene *)candidate;
        if(scene.screen!=UIScreen.mainScreen)continue;
        if(scene.activationState==UISceneActivationStateForegroundActive)return scene;
        if(!fallback)fallback=scene;
    }
    return fallback;
}
static void PCWMonitorShow(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorShow();});return;}
    if(gPCWMonitorWindow){gPCWMonitorWindow.hidden=NO;return;}
    UIWindowScene *scene=PCWMonitorScene();
    PCWMonitorController *controller=[PCWMonitorController new]; [controller loadViewIfNeeded];
    PCWMonitorWindow *window=scene?[[PCWMonitorWindow alloc]initWithWindowScene:scene]:[[PCWMonitorWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    window.frame=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
    window.backgroundColor=UIColor.clearColor; window.windowLevel=UIWindowLevelAlert+1000; window.rootViewController=controller; window.hidden=NO;
    gPCWMonitorController=controller; gPCWMonitorWindow=window;
    PCWSetSnapshotExcluded(window);
}
static void PCWMonitorHide(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorHide();});return;}
    PCWMonitorWindow *window=gPCWMonitorWindow; gPCWMonitorWindow=nil; gPCWMonitorController=nil;
    if(window){window.hidden=YES;window.rootViewController=nil;}
}
static void PCWMonitorUpdate(UIImage *preview, BOOL busy, BOOL canSave, BOOL retry, BOOL saving) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorUpdate(preview,busy,canSave,retry,saving);});return;}
    if(!gPCWMonitorWindow)PCWMonitorShow();
    [gPCWMonitorController updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving];
}


#pragma mark - Clippa-style fast capture source (CARenderServerSnapshot + IOSurface)

typedef void *(*PCWIOSurfaceCreateFn)(CFDictionaryRef);
typedef int (*PCWIOSurfaceLockFn)(void *, uint32_t, void *);
typedef int (*PCWIOSurfaceUnlockFn)(void *, uint32_t, void *);
typedef void *(*PCWIOSurfaceGetBaseAddressFn)(void *);
typedef size_t (*PCWIOSurfaceGetBytesPerRowFn)(void *);
typedef int (*PCWCARenderServerSnapshotFn)(uint32_t, CFDictionaryRef);

static PCWIOSurfaceCreateFn gPCWIOSurfaceCreate;
static PCWIOSurfaceLockFn gPCWIOSurfaceLock;
static PCWIOSurfaceUnlockFn gPCWIOSurfaceUnlock;
static PCWIOSurfaceGetBaseAddressFn gPCWIOSurfaceBase;
static PCWIOSurfaceGetBytesPerRowFn gPCWIOSurfaceRowBytes;
static PCWCARenderServerSnapshotFn gPCWSnapshot;

static CFStringRef PCWDlsymCFString(void *handle, const char *name) {
    void *p = dlsym(handle ? handle : RTLD_DEFAULT, name);
    return p ? *(CFStringRef *)p : NULL;
}

@interface PCWFastScreenSource : NSObject
@property(nonatomic) int width;
@property(nonatomic) int height;
@property(nonatomic,strong) NSDictionary *options;
@property(nonatomic) uint64_t lastHash;
@property(nonatomic) BOOL hasHash;
@property(nonatomic) void *surface;
- (instancetype)initWithSize:(CGSize)points scale:(CGFloat)scale excludedContexts:(NSArray<NSNumber *> *)contexts;
- (BOOL)captureChangedWithHandler:(void (^)(const uint8_t *pixels, size_t bytesPerRow, int width, int height))handler;
@end

@implementation PCWFastScreenSource
- (instancetype)initWithSize:(CGSize)points scale:(CGFloat)scale excludedContexts:(NSArray<NSNumber *> *)contexts {
    self = [super init];
    if (!self) return nil;
    static dispatch_once_t onceToken;
    static void *qc = NULL;
    static void *io = NULL;
    dispatch_once(&onceToken, ^{
        qc = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_LAZY | RTLD_GLOBAL);
        io = dlopen("/System/Library/PrivateFrameworks/IOSurface.framework/IOSurface", RTLD_LAZY | RTLD_GLOBAL);
        gPCWSnapshot = (PCWCARenderServerSnapshotFn)dlsym(qc ? qc : RTLD_DEFAULT, "CARenderServerSnapshot");
        gPCWIOSurfaceCreate = (PCWIOSurfaceCreateFn)dlsym(io ? io : RTLD_DEFAULT, "IOSurfaceCreate");
        gPCWIOSurfaceLock = (PCWIOSurfaceLockFn)dlsym(io ? io : RTLD_DEFAULT, "IOSurfaceLock");
        gPCWIOSurfaceUnlock = (PCWIOSurfaceUnlockFn)dlsym(io ? io : RTLD_DEFAULT, "IOSurfaceUnlock");
        gPCWIOSurfaceBase = (PCWIOSurfaceGetBaseAddressFn)dlsym(io ? io : RTLD_DEFAULT, "IOSurfaceGetBaseAddress");
        gPCWIOSurfaceRowBytes = (PCWIOSurfaceGetBytesPerRowFn)dlsym(io ? io : RTLD_DEFAULT, "IOSurfaceGetBytesPerRow");
    });
    if (!gPCWSnapshot || !gPCWIOSurfaceCreate || !gPCWIOSurfaceLock || !gPCWIOSurfaceUnlock || !gPCWIOSurfaceBase || !gPCWIOSurfaceRowBytes) return nil;
    int w = (int)llround(points.width * scale);
    int h = (int)llround(points.height * scale);
    if (w < 64 || h < 64) return nil;
    CFStringRef kWidth = PCWDlsymCFString(io, "kIOSurfaceWidth");
    CFStringRef kHeight = PCWDlsymCFString(io, "kIOSurfaceHeight");
    CFStringRef kBytesPerElement = PCWDlsymCFString(io, "kIOSurfaceBytesPerElement");
    CFStringRef kBytesPerRow = PCWDlsymCFString(io, "kIOSurfaceBytesPerRow");
    CFStringRef kAllocSize = PCWDlsymCFString(io, "kIOSurfaceAllocSize");
    CFStringRef kPixelFormat = PCWDlsymCFString(io, "kIOSurfacePixelFormat");
    CFStringRef kAlign = PCWDlsymCFString(io, "kIOSurfaceBytesPerRow");
    if (!kWidth || !kHeight || !kBytesPerElement || !kBytesPerRow || !kAllocSize || !kPixelFormat) return nil;
    size_t rowBytes = (size_t)w * 4;
    // Align rows to 64 bytes; BGRA is the native render-server pixel format.
    rowBytes = (rowBytes + 63) & ~63ull;
    NSDictionary *props = @{
        (__bridge NSString *)kWidth: @(w),
        (__bridge NSString *)kHeight: @(h),
        (__bridge NSString *)kBytesPerElement: @(4),
        (__bridge NSString *)kBytesPerRow: @(rowBytes),
        (__bridge NSString *)kAllocSize: @(rowBytes * (size_t)h),
        (__bridge NSString *)kPixelFormat: @(0x42475241u),
    };
    (void)kAlign;
    void *surface = gPCWIOSurfaceCreate((__bridge CFDictionaryRef)props);
    if (!surface) return nil;
    CFStringRef kMode = PCWDlsymCFString(qc, "kCASnapshotMode");
    CFStringRef kModeExclude = PCWDlsymCFString(qc, "kCASnapshotModeExcludeContextList");
    CFStringRef kContextList = PCWDlsymCFString(qc, "kCASnapshotContextList");
    CFStringRef kContextId = PCWDlsymCFString(qc, "kCASnapshotContextId");
    CFStringRef kDisplayName = PCWDlsymCFString(qc, "kCASnapshotDisplayName");
    CFStringRef kDestination = PCWDlsymCFString(qc, "kCASnapshotDestination");
    CFStringRef kSizeWidth = PCWDlsymCFString(qc, "kCASnapshotSizeWidth");
    CFStringRef kSizeHeight = PCWDlsymCFString(qc, "kCASnapshotSizeHeight");
    if (!kMode || !kModeExclude || !kContextList || !kContextId || !kDisplayName || !kDestination || !kSizeWidth || !kSizeHeight) return nil;
    NSMutableArray *list = [NSMutableArray array];
    for (NSNumber *number in contexts) {
        if (number.unsignedIntValue == 0) continue;
        [list addObject:@{ (__bridge NSString *)kContextId: number }];
    }
    self.options = @{
        (__bridge NSString *)kMode: (__bridge NSString *)kModeExclude,
        (__bridge NSString *)kContextList: list,
        (__bridge NSString *)kDisplayName: @"LCD",
        (__bridge NSString *)kDestination: (__bridge id)(CFTypeRef)surface,
        (__bridge NSString *)kSizeWidth: @(w),
        (__bridge NSString *)kSizeHeight: @(h),
    };
    if (!self.options) return nil;
    self.surface = surface;
    self.width = w;
    self.height = h;
    return self;
}
- (void)dealloc {
    if (_surface) CFRelease((CFTypeRef)_surface);
}
- (BOOL)captureChangedWithHandler:(void (^)(const uint8_t *, size_t, int, int))handler {
    if (!self.surface || !self.options) return NO;
    if (!gPCWSnapshot(0, (__bridge CFDictionaryRef)self.options)) return NO;
    if (gPCWIOSurfaceLock(self.surface, 1, NULL) != 0) return NO;
    const uint8_t *base = (const uint8_t *)gPCWIOSurfaceBase(self.surface);
    size_t rowBytes = gPCWIOSurfaceRowBytes(self.surface);
    uint64_t hash = 1469598103934665603ULL;
    if (base) {
        for (size_t i = 0; i + 4 <= rowBytes * (size_t)self.height; i += 12) {
            hash ^= (uint64_t)(base[i] | ((uint64_t)base[i + 1] << 8) | ((uint64_t)base[i + 2] << 16));
            hash *= 1099511628211ULL;
        }
    }
    BOOL changed = !self.hasHash || hash != self.lastHash;
    if (changed && base) {
        self.lastHash = hash;
        self.hasHash = YES;
        handler(base, rowBytes, self.width, self.height);
    }
    gPCWIOSurfaceUnlock(self.surface, 1, NULL);
    return changed;
}
@end

static PCWFastScreenSource *gPCWFastSource = nil;

static NSArray<NSNumber *> *PCWExcludedWindowContexts(void) {
    NSMutableOrderedSet<NSNumber *> *set = [NSMutableOrderedSet orderedSet];
    NSArray<UIWindow *> *windows = @[];
    if (gPCWMonitorWindow) windows = [windows arrayByAddingObject:gPCWMonitorWindow];
    if (gPCWHUDWindow) windows = [windows arrayByAddingObject:gPCWHUDWindow];
    for (UIWindow *w in windows) {
        @try {
            id context = [w.layer valueForKey:@"context"];
            NSNumber *contextId = [context valueForKey:@"contextId"];
            if ([contextId isKindOfClass:NSNumber.class] && contextId.unsignedIntValue) [set addObject:contextId];
        } @catch (__unused NSException *e) {}
    }
    return set.array;
}

static PCWFastScreenSource *PCWGetFastSource(void) {
    if (gPCWFastSource) return gPCWFastSource;
    CGSize size = UIScreen.mainScreen.bounds.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    gPCWFastSource = [[PCWFastScreenSource alloc] initWithSize:size scale:scale excludedContexts:PCWExcludedWindowContexts()];
    if (!gPCWFastSource) NSLog(@"[ScrollshotCC] CARenderServerSnapshot fast source unavailable");
    return gPCWFastSource;
}

static void PCWTick(void);

@interface PCWDisplayClock : NSObject
@end
@implementation PCWDisplayClock
- (void)tick:(CADisplayLink *)link { PCWTick(); }
@end
#pragma mark - SpringBoard full-screen capture

static void PCWVibrate(void) { AudioServicesPlaySystemSound(4095); }

static void PCWTick(void);
static void PCWFinishCapture(void);
static void PCWStartCapture(void);
static void PCWBeginSavePendingImage(void);
static void PCWPhotoSaveCompleted(UIImage *image,NSError *error,BOOL saved);

static void PCWSetSelectedProgrammatically(BOOL selected) {
    if(!gPCWModule)return;
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWSetSelectedProgrammatically(selected);});return;}
    gPCWSuppressSelection=YES;
    if(!selected && [gPCWModule respondsToSelector:@selector(forceInactive)]) ((void(*)(id,SEL))objc_msgSend)(gPCWModule,@selector(forceInactive));
    else ((void(*)(id,SEL,BOOL))objc_msgSend)(gPCWModule,@selector(setSelected:),selected);
    gPCWSuppressSelection=NO;
}

static UIImage *PCWDownsamplePreview(UIImage *image,CGSize maximum) {
    if(!image.CGImage)return image;
    size_t w=CGImageGetWidth(image.CGImage),h=CGImageGetHeight(image.CGImage);
    if(!w||!h)return image;
    CGFloat scale=MIN(1.0,MIN(maximum.width/(CGFloat)w,maximum.height/(CGFloat)h));
    if(scale>=0.999)return image;
    CGSize size=CGSizeMake(MAX(1.0,floor((CGFloat)w*scale)),MAX(1.0,floor((CGFloat)h*scale)));
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=1;format.opaque=NO;
    return [[[UIGraphicsImageRenderer alloc]initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){
        CGContextSetInterpolationQuality(context.CGContext,kCGInterpolationHigh);
        [image drawInRect:CGRectMake(0,0,size.width,size.height)];
    }];
}

static void PCWStopCaptureClock(void) {
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer = nil;
    [gPCWDisplayLink invalidate]; gPCWDisplayLink = nil;
}

static void PCWMonitorDeleteTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorDeleteTapped();});return;}
    if(gPCWState==PCWCaptureStateIdle || gPCWState==PCWCaptureStateSaving)return;
    ++gPCWStartGeneration;
    [gPCWStartTimer invalidate];gPCWStartTimer=nil;
    PCWStopCaptureClock();
    gPCWRecordingActive=NO;gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;
    SSScrollStitcher *discarded=gPCWAccumulator;
    if(!gPCWFrameQueue)gPCWFrameQueue=dispatch_queue_create("com.minis.scrollshot.capture",DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue,^{if(gPCWAccumulator==discarded)gPCWAccumulator=nil;});
    gPCWPendingImage=nil;gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;gPCWSaveWhenReady=NO;
    PCWHUDHide();PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
    NSLog(@"[ScrollshotCC] long screenshot deleted; no Photos or pasteboard write");
}

static void PCWMonitorSaveTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorSaveTapped();});return;}
    if(gPCWState==PCWCaptureStateRecording && gPCWHasCapturedFrame) { gPCWSaveWhenReady=YES; PCWFinishCapture(); return; }
    if(gPCWState==PCWCaptureStateReview && gPCWHasPendingResult) PCWBeginSavePendingImage();
}

static void PCWPhotoSaveCompleted(UIImage *image,NSError *error,BOOL saved) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWPhotoSaveCompleted(image,error,saved);});return;}
    if(!saved) {
        NSLog(@"[ScrollshotCC] Photos save failed: %@",error);
        gPCWSaving=NO;gPCWState=PCWCaptureStateReview;
        PCWMonitorUpdate(nil,NO,YES,YES,NO);
        PCWHUDShow(@"保存失败；可重试或删除",2.0);
        return;
    }
    if(image && gPCWCopyToPasteboard) {
        UIPasteboard.generalPasteboard.image=image;
        NSLog(@"[ScrollshotCC] copied to general pasteboard after successful save");
    }
    gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;
    gPCWPendingImage=nil;gPCWAccumulator=nil;
    PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
    PCWHUDShow(@"已保存到照片",2.0);
}

static void PCWBeginSavePendingImage(void) {
    if(!gPCWHasPendingResult || !gPCWPendingImage || gPCWSaving)return;
    gPCWSaving=YES;gPCWState=PCWCaptureStateSaving;
    UIImage *image=gPCWPendingImage;
    PCWMonitorUpdate(nil,YES,NO,NO,YES);
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status){
        if(status!=PHAuthorizationStatusAuthorized && status!=PHAuthorizationStatusLimited) {
            NSError *error=[NSError errorWithDomain:@"ScrollshotCC" code:(NSInteger)status userInfo:@{NSLocalizedDescriptionKey:@"照片图库没有添加权限"}];
            PCWPhotoSaveCompleted(image,error,NO);return;
        }
        NSData *png=UIImagePNGRepresentation(image);
        if(!png) {
            NSError *error=[NSError errorWithDomain:@"ScrollshotCC" code:1 userInfo:@{NSLocalizedDescriptionKey:@"PNG 编码失败"}];
            PCWPhotoSaveCompleted(image,error,NO);return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];
        } completionHandler:^(BOOL success,NSError *error){ PCWPhotoSaveCompleted(image,error,success); }];
    }];
}

static void PCWFinishCapture(void) {
    if(gPCWState!=PCWCaptureStateRecording || !gPCWHasCapturedFrame)return;
    gPCWState=PCWCaptureStateProcessing;gPCWRecordingActive=NO;
    PCWStopCaptureClock();
    NSUInteger generation=gPCWStartGeneration;
    PCWMonitorUpdate(nil,YES,NO,NO,NO);
    if(!gPCWFrameQueue)gPCWFrameQueue=dispatch_queue_create("com.minis.scrollshot.capture",DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue,^{
        UIImage *output=(gPCWAccumulator && gPCWFrameCount>0)?[gPCWAccumulator finish]:nil;
        if(output) {
            if(gPCWFrameMockup.length) output=SSApplyMockupFrame(output,gPCWFrameMockup) ?: output;
            else if(gPCWFrameTemplate!=SSFrameTemplateNone) output=SSApplyFrameTemplate(output,gPCWFrameTemplate) ?: output;
        }
        UIImage *preview=PCWDownsamplePreview(output,CGSizeMake(700,1450));
        dispatch_async(dispatch_get_main_queue(),^{
            if(generation!=gPCWStartGeneration || gPCWState!=PCWCaptureStateProcessing)return;
            if(!output) {
                gPCWState=PCWCaptureStateReview;gPCWSaving=NO;
                PCWMonitorUpdate(nil,NO,NO,NO,NO);
                PCWHUDShow(@"没生成长图，请继续滑动或删除",2.0);
                return;
            }
            gPCWPendingImage=output;gPCWHasPendingResult=YES;gPCWSaving=NO;gPCWState=PCWCaptureStateReview;
            PCWMonitorUpdate(preview,NO,YES,NO,NO);
            BOOL saveNow=gPCWSaveWhenReady;
            gPCWSaveWhenReady=NO;
            if(saveNow) PCWBeginSavePendingImage();
        });
    });
}

static BOOL PCWControlCenterVisible(void) {
    static CFTimeInterval lastLog = 0;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.hidden || w.alpha < 0.01) continue;
        NSString *windowClass = NSStringFromClass([w class]);
        NSString *controllerClass = w.rootViewController ? NSStringFromClass([w.rootViewController class]) : @"";
        if ([windowClass containsString:@"ControlCenter"] || [windowClass containsString:@"CCUI"] ||
            [controllerClass containsString:@"ControlCenter"] || [controllerClass containsString:@"CCUI"]) {
            CFTimeInterval now = CACurrentMediaTime();
            if (now - lastLog > 2.0) { NSLog(@"[ScrollshotCC] skipping frame while CC window is visible (%@/%@)",windowClass,controllerClass); lastLog=now; }
            return YES;
        }
    }
    return NO;
}

static void PCWTick(void) {
    if (!gPCWRecordingActive || !gPCWAccumulator) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gPCWLastCaptureTime < 0.030) return;
    gPCWLastCaptureTime = now;
    if (PCWControlCenterVisible()) return;
    if (gPCWSampleInFlight) return;
    PCWFastScreenSource *source = PCWGetFastSource();
    UIImage *fallbackImage = nil;
    if (!source) {
        fallbackImage = _UICreateScreenUIImage();
        if (!fallbackImage) return;
    }
    gPCWSampleInFlight = YES;
    NSUInteger generation = gPCWStartGeneration;
    dispatch_async(gPCWFrameQueue, ^{
        @autoreleasepool {
            __block BOOL appended = NO;
            if (gPCWRecordingActive && generation == gPCWStartGeneration && gPCWAccumulator) {
                if (source) {
                    [source captureChangedWithHandler:^(const uint8_t *pixels, size_t bytesPerRow, int w, int h) {
                        if (!gPCWRecordingActive || generation != gPCWStartGeneration || !gPCWAccumulator) return;
                        if ([gPCWAccumulator appendPixels:pixels bytesPerRow:bytesPerRow width:w height:h]) {
                            gPCWFrameCount = gPCWAccumulator.frameCount;
                            gPCWHasCapturedFrame = YES;
                            appended = YES;
                        }
                    }];
                } else if (fallbackImage && [gPCWAccumulator appendImage:fallbackImage]) {
                    gPCWFrameCount = gPCWAccumulator.frameCount;
                    gPCWHasCapturedFrame = YES;
                    appended = YES;
                }
            }
            if (appended) {
                UIImage *preview = [gPCWAccumulator previewImageWithMaxSize:CGSizeMake(440, 860)];
                if (preview) {
                    if (gPCWFrameMockup.length) preview = SSMockupPreviewImage(preview, gPCWFrameMockup, CGSizeMake(440, 860)) ?: preview;
                    else if (gPCWFrameTemplate != SSFrameTemplateNone) preview = SSApplyFrameTemplate(preview, gPCWFrameTemplate) ?: preview;
                    preview = PCWDownsamplePreview(preview, CGSizeMake(440, 860));
                }
                if (preview) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (generation == gPCWStartGeneration && gPCWState == PCWCaptureStateRecording)
                            PCWMonitorUpdate(preview, NO, YES, NO, NO);
                    });
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSampleInFlight = NO; });
        }
    });
}
static void PCWStartCapture(void) {
    if (gPCWRecordingActive || gPCWSaving || gPCWState==PCWCaptureStateReview) return;
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    gPCWState=PCWCaptureStateRecording;
    gPCWRecordingActive = YES;
    gPCWFrameCount = 0;
    gPCWSaveWhenReady=NO;
    gPCWHasCapturedFrame=NO;
    gPCWLastCaptureTime = 0;
    gPCWFrameTemplate = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (gPCWFrameTemplate < 0 || gPCWFrameTemplate >= SSFrameTemplateCount) gPCWFrameTemplate = SSFrameTemplateNone;
    gPCWFrameMockup=PCWConfigString(@"frameMockup", @"");
    gPCWCopyToPasteboard = PCWConfigInteger(@"copyToPasteboard", 1) != 0;
    gPCWHasCapturedFrame=NO;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    gPCWAccumulator = [SSScrollStitcher new];
    PCWMonitorShow();
    PCWMonitorUpdate(nil,NO,NO,NO,NO);
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer = nil;
    [gPCWDisplayLink invalidate]; gPCWDisplayLink = nil;
    static PCWDisplayClock *clockTarget = nil;
    if (!clockTarget) clockTarget = [PCWDisplayClock new];
    gPCWDisplayLink = [CADisplayLink displayLinkWithTarget:clockTarget selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        gPCWDisplayLink.preferredFrameRateRange = CAFrameRateRangeMake(20.0, 30.0, 30.0);
    } else {
        gPCWDisplayLink.preferredFramesPerSecond = 30;
    }
    [gPCWDisplayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    gPCWFastSource = nil;
    PCWGetFastSource();
    PCWSetSelectedProgrammatically(YES);
    NSLog(@"[ScrollshotCC] SpringBoard full-screen capture started; waiting for user save");
}

#pragma mark - Module

@interface PicsewCC : CCUIToggleModule {
    BOOL _selected;
}
@property (nonatomic, strong) CCUIContentModuleContext *pcwContext;
- (void)forceInactive;
- (void)dismissControlCenter;
@end

@implementation PicsewCC

- (instancetype)init {
    self = [super init];
    if (self) {
        gPCWModule = self;
        notify_register_dispatch(kPCWIconChangedNotification, &gPCWIconToken, dispatch_get_main_queue(), ^(__unused int token) {
            if (!gPCWModule) return;
            if ([gPCWModule respondsToSelector:@selector(reconfigureView)]) {
                ((void (*)(id, SEL))objc_msgSend)(gPCWModule, @selector(reconfigureView));
            }
            [gPCWModule refreshState];
        });
    }
    return self;
}

- (UIImage *)iconGlyph {
    UIImage *glyph = PCWLoadGlyph();
    return glyph ?: [UIImage systemImageNamed:@"record.circle"];
}

- (UIImage *)selectedIconGlyph {
    UIImage *glyph = PCWLoadGlyph();
    return glyph ?: [UIImage systemImageNamed:@"record.circle.fill"];
}

- (UIColor *)selectedColor { return UIColor.systemRedColor; }
- (BOOL)isSelected { return _selected; }

- (void)setContentModuleContext:(id)context {
    _pcwContext = (CCUIContentModuleContext *)context;
}

- (void)dismissControlCenter {
    id context = self.pcwContext;
    if (!context) return;
    // CCUIContentModuleContext's dismissModule only dismisses expanded content.
    // The actual Control Center overlay is dismissed by its delegate.
    id delegate = [context respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(context, @selector(delegate)) : nil;
    SEL dismissSel = NSSelectorFromString(@"dismissControlCenterForContentModuleContext:");
    if (delegate && [delegate respondsToSelector:dismissSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(delegate, dismissSel, context);
        return;
    }
    if ([context respondsToSelector:@selector(dismissModule)]) {
        ((void (*)(id, SEL))objc_msgSend)(context, @selector(dismissModule));
    }
}

- (void)forceInactive {
    _selected = NO;
    // CCUIToggleModule keeps its own selected state as well. Synchronize it so
    // the tile really turns off after the broadcast ends.
    [super setSelected:NO];
    [super refreshState];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_selected = NO;
        [super refreshState];
    });
}

- (void)setSelected:(BOOL)selected {
    if(!gPCWSuppressSelection && (gPCWSaving || gPCWState!=PCWCaptureStateIdle)) {
        _selected=YES;
        [super setSelected:YES];
        [super refreshState];
        return;
    }
    _selected = selected;
    [super setSelected:selected];
    [super refreshState];
    if (gPCWSuppressSelection) return;
    if (!selected) {
        // Auto-stop handles ending; a second tap during recording is ignored so
        // the tile state stays locked to the capture session.
        return;
    }

    if (gPCWRecordingActive || gPCWStartTimer) return;

    // Lock the selected tile during startup to prevent duplicate sessions.
    gPCWState=PCWCaptureStateStarting;
    // Tap: show the status popup, dismiss CC, wait 2s, hide popup, then vibrate/start.
    PCWHUDShow(@"长截图正在运行", 0.0);
    dispatch_async(dispatch_get_main_queue(), ^{ [self dismissControlCenter]; });
    NSUInteger generation = ++gPCWStartGeneration;
    gPCWStartTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:NO block:^(__unused NSTimer *timer) {
        if (generation != gPCWStartGeneration) return;
        gPCWStartTimer = nil;
        PCWHUDHide();          // hide before vibrate/start so popup is never captured
        PCWVibrate();          // first vibration: capture starts now
        PCWStartCapture();
    }];
}
@end