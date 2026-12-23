#import <UIKit/UIKit.h>
#import <ControlCenterUIKit/CCUIToggleModule.h>
#import <Photos/Photos.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <string.h>
#import <stdlib.h>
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
static NSUInteger gPCWStartGeneration = 0;
static int gPCWIconToken = -1;
static NSTimer *gPCWStartTimer = nil;
static NSTimer *gPCWCaptureTimer = nil;
static SSScrollStitcher *gPCWAccumulator = nil;
static dispatch_queue_t gPCWFrameQueue;
static NSUInteger gPCWFrameCount = 0;
static CFTimeInterval gPCWFirstTick = 0;
static CFTimeInterval gPCWLastCaptureTime = 0;
static NSTimeInterval gPCWIdleSeconds = 2.3;
static NSInteger gPCWFrameTemplate = SSFrameTemplateNone;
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

#pragma mark - SpringBoard full-screen capture

static void PCWVibrate(void) {
    AudioServicesPlaySystemSound(4095);
}

static void PCWSetSelectedProgrammatically(BOOL selected) {
    if (!gPCWModule) return;
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ PCWSetSelectedProgrammatically(selected); }); return; }
    gPCWSuppressSelection = YES;
    if (!selected && [gPCWModule respondsToSelector:@selector(forceInactive)]) ((void (*)(id,SEL))objc_msgSend)(gPCWModule, @selector(forceInactive));
    else ((void (*)(id,SEL,BOOL))objc_msgSend)(gPCWModule, @selector(setSelected:), selected);
    gPCWSuppressSelection = NO;
}

static void PCWSaveAndFinish(UIImage *image, NSError *error);

static void PCWFinishCapture(void) {
    if (!gPCWRecordingActive && !gPCWCaptureTimer && !gPCWAccumulator) return;
    if (gPCWSaving) return;
    gPCWSaving = YES;
    PCWVibrate(); // second vibration: automatic stop feedback
    PCWHUDShow(@"长截图运行已结束", 2.0);
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer = nil;
    gPCWRecordingActive = NO;
    NSUInteger generation = ++gPCWStartGeneration;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue, ^{
        NSError *err = nil;
        UIImage *image = nil;
        if (gPCWAccumulator && gPCWFrameCount >= 2) image = [gPCWAccumulator finish];
        if (image) {
            NSString *mockup = PCWConfigString(@"frameMockup", @"");
            if (mockup.length) {
                image = SSApplyMockupFrame(image, mockup);
                NSLog(@"[ScrollshotCC] applied real mockup %@", mockup);
            } else if (gPCWFrameTemplate != SSFrameTemplateNone) {
                image = SSApplyFrameTemplate(image, gPCWFrameTemplate);
            }
        }
        gPCWAccumulator = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != gPCWStartGeneration) return;
            PCWSaveAndFinish(image, err);
        });
    });
}

static void PCWSaveAndFinish(UIImage *image, NSError *error) {
    if (!image) {
        NSLog(@"[ScrollshotCC] stitch failed: %@", error);
        gPCWSaving = NO;
        PCWSetSelectedProgrammatically(NO);
        return;
    }
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            NSLog(@"[ScrollshotCC] Photos Add Only status=%ld", (long)status);
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSaving=NO; PCWSetSelectedProgrammatically(NO); });
            return;
        }
        NSData *png = UIImagePNGRepresentation(image);
        if (!png) {
            NSLog(@"[ScrollshotCC] PNG encoding failed");
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSaving=NO; PCWSetSelectedProgrammatically(NO); });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];
        } completionHandler:^(BOOL saved, NSError *saveError) {
            NSLog(@"[ScrollshotCC] lossless PNG Photos saved=%d error=%@", saved, saveError);
            if (saved && gPCWCopyToPasteboard) {
                UIImage *pasteboardImage = image;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIPasteboard.generalPasteboard.image = pasteboardImage;
                    NSLog(@"[ScrollshotCC] copied to general pasteboard");
                });
            }
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSaving=NO; PCWSetSelectedProgrammatically(NO); });
        }];
    }];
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
    if (now - gPCWLastCaptureTime < 0.18) return;
    gPCWLastCaptureTime = now;
    if (PCWControlCenterVisible()) return;
    UIImage *image = _UICreateScreenUIImage();
    if (!image) {
        NSLog(@"[ScrollshotCC] _UICreateScreenUIImage returned nil");
        if (gPCWFirstTick > 0 && now - gPCWFirstTick > 3.0) PCWFinishCapture();
        return;
    }
    NSUInteger generation = gPCWStartGeneration;
    dispatch_async(gPCWFrameQueue, ^{
        if (!gPCWRecordingActive || generation != gPCWStartGeneration || !gPCWAccumulator) return;
        BOOL accepted = [gPCWAccumulator appendImage:image];
        gPCWFrameCount = gPCWAccumulator.frameCount;
        if (gPCWAccumulator.shouldAutoStop && gPCWFrameCount >= 2) {
            NSLog(@"[ScrollshotCC] source algorithm idle stop after %lu frames", (unsigned long)gPCWFrameCount);
            dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gPCWStartGeneration) PCWFinishCapture(); });
            return;
        }
        if (gPCWFrameCount >= 60) dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gPCWStartGeneration) PCWFinishCapture(); });
        if (!accepted && gPCWFrameCount==0) NSLog(@"[ScrollshotCC] waiting for scroll overlap");
    });
    if (now - gPCWFirstTick > 120.0) PCWFinishCapture();
}

static void PCWStartCapture(void) {
    if (gPCWRecordingActive || gPCWSaving) return;
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    gPCWRecordingActive = YES;
    gPCWFrameCount = 0;
    gPCWFirstTick = CACurrentMediaTime();
    gPCWLastCaptureTime = 0;
    gPCWIdleSeconds = fmax(1.0, fmin(5.0, PCWConfigDouble(@"idleSeconds", 2.3)));
    gPCWFrameTemplate = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (gPCWFrameTemplate < 0 || gPCWFrameTemplate >= SSFrameTemplateCount) gPCWFrameTemplate = SSFrameTemplateNone;
    gPCWCopyToPasteboard = PCWConfigInteger(@"copyToPasteboard", 1) != 0;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    gPCWAccumulator = [SSScrollStitcher new];
    gPCWAccumulator.idleTimeout = gPCWIdleSeconds;
    [gPCWCaptureTimer invalidate];
    gPCWCaptureTimer = [NSTimer scheduledTimerWithTimeInterval:0.18 repeats:YES block:^(__unused NSTimer *timer) {
        PCWTick();
    }];
    PCWSetSelectedProgrammatically(YES);
    NSLog(@"[ScrollshotCC] SpringBoard full-screen capture started; auto stop after %.1fs idle", gPCWIdleSeconds);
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
    _selected = selected;
    [super setSelected:selected];
    [super refreshState];
    if (gPCWSuppressSelection) return;

    if (gPCWSaving) return;
    if (!selected) {
        // Auto-stop handles ending; a second tap during recording is ignored so
        // the tile state stays locked to the capture session.
        return;
    }

    if (gPCWRecordingActive || gPCWStartTimer) return;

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