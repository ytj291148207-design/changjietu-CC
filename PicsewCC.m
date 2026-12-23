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
typedef NS_ENUM(NSInteger, PCWCaptureState) { PCWCaptureStateIdle=0, PCWCaptureStateStarting, PCWCaptureStateRecording, PCWCaptureStatePaused, PCWCaptureStateProcessing, PCWCaptureStateReview, PCWCaptureStateSaving };
static PCWCaptureState gPCWState=PCWCaptureStateIdle;
static UIImage *gPCWPendingImage=nil;
static BOOL gPCWHasPendingResult=NO;
static CFTimeInterval gPCWPauseStarted=0;
static NSUInteger gPCWLastPreviewFrame=0;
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

#pragma mark - Interactive live stitched-preview monitor

static void PCWMonitorPauseToggle(void);
static void PCWMonitorFinishTapped(void);
static void PCWMonitorCancelTapped(void);
static void PCWMonitorKeepTapped(void);
static void PCWMonitorDeleteTapped(void);

@interface PCWMonitorController : UIViewController
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIImageView *previewView;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,strong) UILabel *detailLabel;
@property(nonatomic,strong) UIButton *pauseButton;
@property(nonatomic,strong) UIButton *finishButton;
@property(nonatomic,strong) UIButton *cancelButton;
@property(nonatomic,strong) UIButton *keepButton;
@property(nonatomic,strong) UIButton *deleteButton;
@property(nonatomic) BOOL reviewMode;
@property(nonatomic) BOOL canResume;
@property(nonatomic) BOOL canKeep;
@property(nonatomic) BOOL saving;
@property(nonatomic) BOOL paused;
@property(nonatomic) BOOL moved;
@property(nonatomic) CGPoint storedCenter;
- (void)updatePreview:(UIImage *)preview frames:(NSUInteger)frames review:(BOOL)review canResume:(BOOL)canResume canKeep:(BOOL)canKeep saving:(BOOL)saving paused:(BOOL)paused message:(NSString *)message;
@end

@interface PCWMonitorWindow : UIWindow
@end
@implementation PCWMonitorWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit=[super hitTest:point withEvent:event];
    PCWMonitorController *controller=(PCWMonitorController *)self.rootViewController;
    if(!hit||![controller isKindOfClass:PCWMonitorController.class])return nil;
    if([hit isDescendantOfView:controller.titleLabel] || [hit isDescendantOfView:controller.pauseButton] ||
       [hit isDescendantOfView:controller.finishButton] || [hit isDescendantOfView:controller.cancelButton] ||
       [hit isDescendantOfView:controller.keepButton] || [hit isDescendantOfView:controller.deleteButton]) return hit;
    return nil;
}
@end

static PCWMonitorController *gPCWMonitorController=nil;
static PCWMonitorWindow *gPCWMonitorWindow=nil;
static BOOL gPCWSnapshotMaskAvailable=NO;

static void PCWSetSnapshotExcluded(UIView *view) {
    if(!view)return;
    @try {
        SEL selector=NSSelectorFromString(@"disableUpdateMask");
        if(view.layer && [view.layer respondsToSelector:selector]) {
            [view.layer setValue:@(1<<1) forKey:@"disableUpdateMask"];
            gPCWSnapshotMaskAvailable=YES;
        }
    } @catch(__unused NSException *e) {}
    for(UIView *child in view.subviews) PCWSetSnapshotExcluded(child);
}

@implementation PCWMonitorController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.clearColor;
    self.panel=[UIView new];
    self.panel.backgroundColor=[UIColor colorWithWhite:0.04 alpha:0.88];
    self.panel.layer.cornerRadius=14.0;
    self.panel.layer.borderWidth=0.7;
    self.panel.layer.borderColor=[UIColor colorWithWhite:1 alpha:0.2].CGColor;
    self.panel.layer.shadowColor=UIColor.blackColor.CGColor;
    self.panel.layer.shadowOpacity=0.3;
    self.panel.layer.shadowRadius=8;
    self.panel.layer.shadowOffset=CGSizeMake(0,3);
    [self.view addSubview:self.panel];
    self.titleLabel=[UILabel new];
    self.titleLabel.font=[UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
    self.titleLabel.textColor=UIColor.whiteColor;
    self.titleLabel.textAlignment=NSTextAlignmentCenter;
    self.titleLabel.adjustsFontSizeToFitWidth=YES;
    self.titleLabel.minimumScaleFactor=0.7;
    self.titleLabel.userInteractionEnabled=YES;
    [self.panel addSubview:self.titleLabel];
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panelPanned:)];
    pan.cancelsTouchesInView=NO;
    [self.titleLabel addGestureRecognizer:pan];

    self.previewView=[UIImageView new];
    self.previewView.contentMode=UIViewContentModeScaleAspectFit;
    self.previewView.backgroundColor=[UIColor colorWithWhite:0 alpha:0.6];
    self.previewView.layer.cornerRadius=8;
    self.previewView.clipsToBounds=YES;
    [self.panel addSubview:self.previewView];

    self.detailLabel=[UILabel new];
    self.detailLabel.font=[UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightMedium];
    self.detailLabel.textColor=[UIColor colorWithWhite:1 alpha:0.76];
    self.detailLabel.textAlignment=NSTextAlignmentCenter;
    self.detailLabel.adjustsFontSizeToFitWidth=YES;
    self.detailLabel.minimumScaleFactor=0.7;
    [self.panel addSubview:self.detailLabel];

    self.pauseButton=[self button:@"暂停" selector:@selector(pauseTapped) tint:UIColor.whiteColor];
    self.finishButton=[self button:@"完成" selector:@selector(finishTapped) tint:UIColor.systemGreenColor];
    self.cancelButton=[self button:@"取消" selector:@selector(cancelTapped) tint:UIColor.systemRedColor];
    self.keepButton=[self button:@"保留" selector:@selector(keepTapped) tint:UIColor.systemGreenColor];
    self.deleteButton=[self button:@"删除" selector:@selector(deleteTapped) tint:UIColor.systemRedColor];
    for(UIButton *button in @[self.pauseButton,self.finishButton,self.cancelButton,self.keepButton,self.deleteButton]) [self.panel addSubview:button];
    [self setReview:NO canResume:NO canKeep:NO saving:NO paused:NO preview:nil frames:0 message:@"向上滑动页面开始截取"];
}
- (UIButton *)button:(NSString *)title selector:(SEL)selector tint:(UIColor *)tint {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:tint forState:UIControlStateNormal];
    button.titleLabel.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
    button.backgroundColor=[tint colorWithAlphaComponent:0.15];
    button.layer.cornerRadius=7;
    button.layer.borderWidth=0.5;
    button.layer.borderColor=[tint colorWithAlphaComponent:0.42].CGColor;
    [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)setReview:(BOOL)review canResume:(BOOL)canResume canKeep:(BOOL)canKeep saving:(BOOL)saving paused:(BOOL)paused preview:(UIImage *)preview frames:(NSUInteger)frames message:(NSString *)message {
    self.reviewMode=review; self.canResume=canResume; self.canKeep=canKeep; self.saving=saving; self.paused=paused;
    if(preview)self.previewView.image=preview;
    self.titleLabel.text=saving?@"长截图 · 保存中":(review?@"长截图 · 已完成":(paused?@"长截图 · 已暂停":(frames?@"长截图 · 滚动中":@"长截图 · 等待滚动")));
    self.detailLabel.text=frames ? [NSString stringWithFormat:@"%lu 帧 · %@",(unsigned long)frames,(message.length?message:@"已拼接")] : (message ?: @"");
    NSString *pauseTitle=paused?@"继续":@"暂停";
    [self.pauseButton setTitle:pauseTitle forState:UIControlStateNormal];
    self.pauseButton.hidden=review||saving;
    self.finishButton.hidden=review||saving;
    self.cancelButton.hidden=review||saving;
    self.keepButton.hidden=!review||!canKeep||saving;
    self.deleteButton.hidden=!review||saving;
    self.pauseButton.enabled=!saving; self.finishButton.enabled=!saving; self.cancelButton.enabled=!saving;
    self.keepButton.enabled=canKeep&&!saving; self.deleteButton.enabled=!saving;
    self.detailLabel.accessibilityLabel=message ?: @"";
    [self.view setNeedsLayout];
}
- (void)updatePreview:(UIImage *)preview frames:(NSUInteger)frames review:(BOOL)review canResume:(BOOL)canResume canKeep:(BOOL)canKeep saving:(BOOL)saving paused:(BOOL)paused message:(NSString *)message {
    if(![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(),^{[self updatePreview:preview frames:frames review:review canResume:canResume canKeep:canKeep saving:saving paused:paused message:message];}); return; }
    [self setReview:review canResume:canResume canKeep:canKeep saving:saving paused:paused preview:preview frames:frames message:message];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w=108,h=232,previewH=148;
    UIEdgeInsets safe=self.view.safeAreaInsets;
    CGPoint center;
    if(self.moved)center=self.storedCenter;
    else center=CGPointMake(12+w/2,CGRectGetHeight(self.view.bounds)-safe.bottom-12-h/2);
    center.x=MAX(w/2+2,MIN(CGRectGetWidth(self.view.bounds)-w/2-2,center.x));
    center.y=MAX(safe.top+h/2+2,MIN(CGRectGetHeight(self.view.bounds)-safe.bottom-h/2-2,center.y));
    self.storedCenter=center;
    self.panel.bounds=CGRectMake(0,0,w,h); self.panel.center=center;
    self.titleLabel.frame=CGRectMake(6,5,w-12,15);
    self.previewView.frame=CGRectMake(10,23,w-20,previewH);
    self.detailLabel.frame=CGRectMake(5,174,w-10,14);
    CGFloat y=194,gap=3,bw=(w-12-gap*2)/3;
    self.pauseButton.frame=CGRectMake(6,y,bw,27);
    self.finishButton.frame=CGRectMake(6+bw+gap,y,bw,27);
    self.cancelButton.frame=CGRectMake(6+2*(bw+gap),y,bw,27);
    self.keepButton.frame=CGRectMake(6+bw+gap,y,bw,27);
    self.deleteButton.frame=CGRectMake(6+2*(bw+gap),y,bw,27);
}
- (void)panelPanned:(UIPanGestureRecognizer *)pan {
    CGPoint delta=[pan translationInView:self.view]; [pan setTranslation:CGPointZero inView:self.view];
    self.moved=YES; self.storedCenter=CGPointMake(self.panel.center.x+delta.x,self.panel.center.y+delta.y);
    [self.view setNeedsLayout]; [self.view layoutIfNeeded];
}
- (void)pauseTapped { PCWMonitorPauseToggle(); }
- (void)finishTapped { PCWMonitorFinishTapped(); }
- (void)cancelTapped { PCWMonitorCancelTapped(); }
- (void)keepTapped { PCWMonitorKeepTapped(); }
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
static void PCWMonitorUpdate(UIImage *preview, NSUInteger frames, BOOL review, BOOL canResume, BOOL canKeep, BOOL saving, BOOL paused, NSString *message) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorUpdate(preview,frames,review,canResume,canKeep,saving,paused,message);});return;}
    if(!gPCWMonitorWindow)PCWMonitorShow();
    [gPCWMonitorController updatePreview:preview frames:frames review:review canResume:canResume canKeep:canKeep saving:saving paused:paused message:message];
}


#pragma mark - SpringBoard full-screen capture

static void PCWVibrate(void) {
    AudioServicesPlaySystemSound(4095);
}

static void PCWTick(void);
static void PCWFinishCapture(void);
static void PCWStartCapture(void);
static void PCWBeginSavePendingImage(void);

static void PCWSetSelectedProgrammatically(BOOL selected) {
    if (!gPCWModule) return;
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ PCWSetSelectedProgrammatically(selected); }); return; }
    gPCWSuppressSelection = YES;
    if (!selected && [gPCWModule respondsToSelector:@selector(forceInactive)]) ((void (*)(id,SEL))objc_msgSend)(gPCWModule, @selector(forceInactive));
    else ((void (*)(id,SEL,BOOL))objc_msgSend)(gPCWModule, @selector(setSelected:), selected);
    gPCWSuppressSelection = NO;
}

static void PCWMonitorPauseToggle(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorPauseToggle();});return;}
    if(gPCWState==PCWCaptureStateRecording) {
        gPCWState=PCWCaptureStatePaused; gPCWPauseStarted=CACurrentMediaTime();
        gPCWRecordingActive=NO; // queued captures are rejected too
        [gPCWCaptureTimer invalidate]; gPCWCaptureTimer=nil;
        PCWMonitorUpdate(nil,gPCWFrameCount,NO,NO,NO,NO,YES,@"已暂停；再次点击继续");
    } else if(gPCWState==PCWCaptureStatePaused) {
        CFTimeInterval duration=gPCWPauseStarted>0?CACurrentMediaTime()-gPCWPauseStarted:0;
        gPCWFirstTick+=duration; // paused wall time does not consume the session timeout
        gPCWLastCaptureTime=0;
        gPCWPauseStarted=0;
        dispatch_async(gPCWFrameQueue,^{
            if(gPCWAccumulator)[gPCWAccumulator resumeAfterPauseForDuration:duration];
            dispatch_async(dispatch_get_main_queue(),^{
                if(gPCWState!=PCWCaptureStatePaused)return;
                gPCWState=PCWCaptureStateRecording;
                gPCWRecordingActive=YES;
                gPCWLastCaptureTime=0;
                gPCWCaptureTimer=[NSTimer timerWithTimeInterval:0.18 repeats:YES block:^(__unused NSTimer *timer){PCWTick();}];
                [[NSRunLoop mainRunLoop] addTimer:gPCWCaptureTimer forMode:NSRunLoopCommonModes];
                PCWMonitorUpdate(nil,gPCWFrameCount,NO,NO,NO,NO,NO,@"滑动页面继续截取；停止后自动完成");
            });
        });
    }
}
static void PCWMonitorFinishTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorFinishTapped();});return;}
    if(gPCWState==PCWCaptureStateRecording || gPCWState==PCWCaptureStatePaused) PCWFinishCapture();
}
static void PCWMonitorCancelTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorCancelTapped();});return;}
    if(gPCWState==PCWCaptureStateRecording || gPCWState==PCWCaptureStatePaused || gPCWState==PCWCaptureStateStarting) {
        ++gPCWStartGeneration;
        [gPCWStartTimer invalidate];gPCWStartTimer=nil;[gPCWCaptureTimer invalidate];gPCWCaptureTimer=nil;
        gPCWRecordingActive=NO;gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;
        if(!gPCWFrameQueue)gPCWFrameQueue=dispatch_queue_create("com.minis.scrollshot.capture",DISPATCH_QUEUE_SERIAL);
        SSScrollStitcher *discarded=gPCWAccumulator;
        dispatch_async(gPCWFrameQueue,^{if(gPCWAccumulator==discarded)gPCWAccumulator=nil;});
        gPCWPendingImage=nil;gPCWHasPendingResult=NO;
        PCWHUDHide();PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
        NSLog(@"[ScrollshotCC] capture cancelled by user");
    }
}
static void PCWMonitorKeepTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorKeepTapped();});return;}
    PCWBeginSavePendingImage();
}
static void PCWMonitorDeleteTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorDeleteTapped();});return;}
    if(gPCWState!=PCWCaptureStateReview || gPCWSaving)return;
    gPCWPendingImage=nil;gPCWHasPendingResult=NO;gPCWState=PCWCaptureStateIdle;gPCWAccumulator=nil;
    PCWMonitorHide();PCWSetSelectedProgrammatically(NO);PCWHUDShow(@"已删除长截图",1.4);
}

static void PCWSaveAndFinish(UIImage *image, NSError *error, BOOL saved);

static void PCWFinishCapture(void) {
    if (!gPCWRecordingActive && !gPCWCaptureTimer && !gPCWAccumulator) return;
    if (gPCWState==PCWCaptureStateProcessing || gPCWState==PCWCaptureStateSaving) return;
    gPCWState=PCWCaptureStateProcessing;
    gPCWRecordingActive=NO;
    [gPCWStartTimer invalidate]; gPCWStartTimer=nil;
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer=nil;
    NSUInteger generation=gPCWStartGeneration;
    PCWVibrate();
    PCWHUDShow(@"长截图正在整理",0.0);
    PCWMonitorUpdate(nil,gPCWFrameCount,NO,NO,NO,YES,NO,@"正在整理长截图…");
    if(!gPCWFrameQueue)gPCWFrameQueue=dispatch_queue_create("com.minis.scrollshot.capture",DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue,^{
        UIImage *preview=nil;
        UIImage *image=nil;
        if(gPCWAccumulator && gPCWFrameCount>=2) {
            // finish is intentionally deferred until the review choice; first publish a small immutable preview.
            preview=[gPCWAccumulator previewImageWithMaxSize:CGSizeMake(300,520)];
            image=[gPCWAccumulator finish];
        }
        if(image) {
            NSString *mockup=PCWConfigString(@"frameMockup",@"");
            if(mockup.length) image=SSApplyMockupFrame(image,mockup);
            else if(gPCWFrameTemplate!=SSFrameTemplateNone) image=SSApplyFrameTemplate(image,gPCWFrameTemplate);
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if(generation!=gPCWStartGeneration)return;
            if(!image) {
                NSLog(@"[ScrollshotCC] finish produced no image frames=%lu",(unsigned long)gPCWFrameCount);
                gPCWAccumulator=nil; gPCWPendingImage=nil; gPCWHasPendingResult=NO; gPCWSaving=NO; gPCWState=PCWCaptureStateIdle;
                PCWMonitorHide(); PCWSetSelectedProgrammatically(NO);
                PCWHUDShow(@"未拼出长图，请慢一点滑动",2.0);
                return;
            }
            PCWHUDHide();
            gPCWPendingImage=image; gPCWHasPendingResult=YES; gPCWSaving=NO; gPCWState=PCWCaptureStateReview;
            gPCWAccumulator=nil;
            PCWMonitorUpdate(preview,gPCWFrameCount,YES,NO,YES,NO,NO,@"长截图已完成");
            PCWSetSelectedProgrammatically(YES);
        });
    });
}

static void PCWSaveAndFinish(UIImage *image, NSError *error, BOOL saved) {
    if(!saved) {
        NSLog(@"[ScrollshotCC] Photos save failed: %@",error);
        gPCWSaving=NO; gPCWState=PCWCaptureStateReview;
        PCWMonitorUpdate(nil,gPCWFrameCount,YES,NO,gPCWHasPendingResult,NO,NO,@"保存失败，请重试或删除");
        PCWHUDShow(@"保存失败，可重试或删除",2.0);
        PCWSetSelectedProgrammatically(YES);
        return;
    }
    if(image && gPCWCopyToPasteboard) {
        UIPasteboard.generalPasteboard.image=image;
        NSLog(@"[ScrollshotCC] copied to general pasteboard");
    }
    gPCWSaving=NO; gPCWState=PCWCaptureStateIdle; gPCWHasPendingResult=NO;
    gPCWPendingImage=nil; gPCWAccumulator=nil;
    PCWMonitorHide(); PCWSetSelectedProgrammatically(NO);
    PCWHUDShow(@"已保存到照片",2.0);
}

static void PCWBeginSavePendingImage(void) {
    if(gPCWState!=PCWCaptureStateReview || !gPCWHasPendingResult || !gPCWPendingImage || gPCWSaving)return;
    gPCWSaving=YES; gPCWState=PCWCaptureStateSaving;
    UIImage *image=gPCWPendingImage;
    PCWMonitorUpdate(nil,gPCWFrameCount,YES,NO,NO,YES,NO,@"正在保存");
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if(status!=PHAuthorizationStatusAuthorized && status!=PHAuthorizationStatusLimited) {
            dispatch_async(dispatch_get_main_queue(),^{
                NSError *e=[NSError errorWithDomain:@"ScrollshotCC" code:(NSInteger)status userInfo:@{NSLocalizedDescriptionKey:@"照片图库没有添加权限"}];
                PCWSaveAndFinish(image,e,NO);
            }); return;
        }
        NSData *png=UIImagePNGRepresentation(image);
        if(!png) {
            dispatch_async(dispatch_get_main_queue(),^{
                NSError *e=[NSError errorWithDomain:@"ScrollshotCC" code:1 userInfo:@{NSLocalizedDescriptionKey:@"PNG 编码失败"}];
                PCWSaveAndFinish(image,e,NO);
            }); return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];
        } completionHandler:^(BOOL success,NSError *saveError){
            dispatch_async(dispatch_get_main_queue(),^{ PCWSaveAndFinish(image,saveError,success); });
        }];
    }];
}

static UIImage *PCWCreateScreenImageExcludingMonitor(void) {
    PCWMonitorWindow *window=gPCWMonitorWindow;
    if(!window || window.hidden) return _UICreateScreenUIImage();
    if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion>=18) return _UICreateScreenUIImage();
    // On iOS 15–17 the snapshot mask may not be honored by UICreateScreenUIImage.
    // Hide around this synchronous sample so the panel cannot be stitched into the page.
    BOOL wasHidden=window.hidden;
    window.hidden=YES;
    [CATransaction flush];
    UIImage *image=nil;
    @try { image=_UICreateScreenUIImage(); } @catch(__unused NSException *e) {}
    @finally { window.hidden=wasHidden; [CATransaction flush]; }
    return image;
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
    UIImage *image = PCWCreateScreenImageExcludingMonitor();
    if (!image) {
        NSLog(@"[ScrollshotCC] _UICreateScreenUIImage returned nil");
        if (gPCWFirstTick > 0 && now - gPCWFirstTick > 3.0) PCWFinishCapture();
        return;
    }
    NSUInteger generation = gPCWStartGeneration;
    dispatch_async(gPCWFrameQueue, ^{
        BOOL mayDrainFinalFrames=(gPCWState==PCWCaptureStateProcessing);
        if ((!gPCWRecordingActive && !mayDrainFinalFrames) || generation != gPCWStartGeneration || !gPCWAccumulator) return;
        BOOL accepted = [gPCWAccumulator appendImage:image];
        gPCWFrameCount = gPCWAccumulator.frameCount;
        UIImage *preview=nil;
        if(accepted && (gPCWFrameCount==1 || gPCWFrameCount>=gPCWLastPreviewFrame+2)) {
            preview=[gPCWAccumulator previewImageWithMaxSize:CGSizeMake(300,520)];
            if(preview)gPCWLastPreviewFrame=gPCWFrameCount;
        }
        if(preview) {
            NSUInteger frames=gPCWFrameCount;
            dispatch_async(dispatch_get_main_queue(),^{
                if(generation==gPCWStartGeneration && gPCWState==PCWCaptureStateRecording)
                    PCWMonitorUpdate(preview,frames,NO,NO,NO,NO,NO,@"滑动页面截取；停止后自动完成");
            });
        }
        if (gPCWState==PCWCaptureStateRecording && gPCWAccumulator.shouldAutoStop && gPCWFrameCount >= 2) {
            NSLog(@"[ScrollshotCC] source algorithm idle stop after %lu frames", (unsigned long)gPCWFrameCount);
            dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gPCWStartGeneration && gPCWState==PCWCaptureStateRecording) PCWFinishCapture(); });
            return;
        }
        if (gPCWFrameCount >= 60) dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gPCWStartGeneration && gPCWState==PCWCaptureStateRecording) PCWFinishCapture(); });
        if (!accepted && gPCWFrameCount==0) NSLog(@"[ScrollshotCC] waiting for scroll overlap");
    });
    if (now - gPCWFirstTick > 120.0 && gPCWState==PCWCaptureStateRecording) PCWFinishCapture();
}

static void PCWStartCapture(void) {
    if (gPCWRecordingActive || gPCWSaving || gPCWState==PCWCaptureStateReview) return;
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    gPCWState=PCWCaptureStateRecording;
    gPCWRecordingActive = YES;
    gPCWFrameCount = 0;
    gPCWLastPreviewFrame=0;
    gPCWPauseStarted=0;
    gPCWFirstTick = CACurrentMediaTime();
    gPCWLastCaptureTime = 0;
    gPCWIdleSeconds = fmax(1.0, fmin(5.0, PCWConfigDouble(@"idleSeconds", 2.3)));
    gPCWFrameTemplate = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (gPCWFrameTemplate < 0 || gPCWFrameTemplate >= SSFrameTemplateCount) gPCWFrameTemplate = SSFrameTemplateNone;
    gPCWCopyToPasteboard = PCWConfigInteger(@"copyToPasteboard", 1) != 0;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    gPCWAccumulator = [SSScrollStitcher new];
    gPCWAccumulator.idleTimeout = gPCWIdleSeconds;
    PCWMonitorShow();
    PCWMonitorUpdate(nil,0,NO,NO,NO,NO,NO,@"向上滑动页面开始截取");
    [gPCWCaptureTimer invalidate];
    gPCWCaptureTimer = [NSTimer timerWithTimeInterval:0.18 repeats:YES block:^(__unused NSTimer *timer) {
        PCWTick();
    }];
    [[NSRunLoop mainRunLoop] addTimer:gPCWCaptureTimer forMode:NSRunLoopCommonModes];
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