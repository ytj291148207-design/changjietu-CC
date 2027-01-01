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
#import "SSLongEditor.h"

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
static UIImage *gPCWRawPendingImage=nil; // 未套壳原图，编辑内切换素材用
static BOOL gPCWHasCapturedFrame=NO;
static BOOL gPCWSaveWhenReady=NO;
static int gPCWIconToken = -1;
static NSTimer *gPCWCaptureTimer = nil;
static CADisplayLink *gPCWDisplayLink = nil;
static BOOL gPCWSampleInFlight = NO;
static SSScrollStitcher *gPCWAccumulator = nil;
static dispatch_queue_t gPCWFrameQueue;
static NSUInteger gPCWFrameCount = 0;
static CFTimeInterval gPCWLastCaptureTime = 0;
static CFTimeInterval gPCWLastPreviewTime = 0;
static BOOL gPCWPreviewInFlight = NO;
static BOOL gPCWCopyToPasteboard = NO;
static BOOL gPCWCopyWhenReady = NO;
static BOOL gPCWOpenEditorWhenReady = NO;
static BOOL gPCWSuppressMonitor = NO;
static NSHashTable *gPCWModuleInstances = nil;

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
static void PCWMonitorCopyTapped(void);
static void PCWMonitorPreviewTapped(void);
static void PCWShowToast(NSString *message);

@interface PCWMonitorController : UIViewController
@property(nonatomic,strong) UIImageView *previewView;
@property(nonatomic,strong) UILabel *loadingLabel;
@property(nonatomic,strong) UIButton *duplicateButton;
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
    if([hit isDescendantOfView:controller.duplicateButton] || [hit isDescendantOfView:controller.saveButton] || [hit isDescendantOfView:controller.deleteButton]) return hit;
    if([hit isDescendantOfView:controller.previewView]) return hit;
    return nil; // Preview itself never intercepts page scrolling.
}
@end

static PCWMonitorController *gPCWMonitorController=nil;
static PCWMonitorWindow *gPCWMonitorWindow=nil;
static BOOL PCWControlCenterVisible(void);
static void PCWSetSnapshotExcluded(UIView *view) {
    if(!view)return;
    @try { [view.layer setValue:@(1<<1) forKey:@"disableUpdateMask"]; } @catch(__unused NSException *e) {}
    for(UIView *child in view.subviews) PCWSetSnapshotExcluded(child);
}

@implementation PCWMonitorController {
    CGPoint _dragOrigin;
    CGPoint _dragStart;
    BOOL _hasDragOrigin;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.clearColor;
    self.previewView=[UIImageView new];
    self.previewView.contentMode=UIViewContentModeScaleAspectFit;
    self.previewView.backgroundColor=UIColor.clearColor;
    self.previewView.opaque=NO;
    self.previewView.clipsToBounds=NO;
    [self.view addSubview:self.previewView];
    self.loadingLabel=[UILabel new];
    self.loadingLabel.text=@"正在加载预览…";
    self.loadingLabel.textAlignment=NSTextAlignmentCenter;
    self.loadingLabel.numberOfLines=0;
    self.loadingLabel.font=[UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    self.loadingLabel.textColor=UIColor.secondaryLabelColor;
    [self.view addSubview:self.loadingLabel];
    self.duplicateButton=[self button:@"复制" symbol:@"doc.on.doc" kind:@"copy" action:@selector(copyTapped)];
    self.saveButton=[self button:@"保存" symbol:@"square.and.arrow.down" kind:@"save" action:@selector(saveTapped)];
    self.deleteButton=[self button:@"删除" symbol:@"trash" kind:@"delete" action:@selector(deleteTapped)];
    [self.view addSubview:self.duplicateButton];
    [self.view addSubview:self.saveButton];
    [self.view addSubview:self.deleteButton];
    self.previewView.userInteractionEnabled=YES;
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(previewTapped)];
    [self.previewView addGestureRecognizer:tap];
    UILongPressGestureRecognizer *pan=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(previewPanned:)];
    pan.minimumPressDuration=0.35;
    [self.previewView addGestureRecognizer:pan];
    for(UIButton *b in @[self.duplicateButton,self.saveButton,self.deleteButton]){
        UILongPressGestureRecognizer *bp=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(buttonsPanned:)];
        bp.minimumPressDuration=0.35;
        [b addGestureRecognizer:bp];
    }
}
- (void)buttonsPanned:(UILongPressGestureRecognizer *)pan {
    if(!PCWConfigInteger(@"buttonCustom",0))return;
    if(pan.state==UIGestureRecognizerStateBegan){
        _dragOrigin=self.duplicateButton.frame.origin;
        _dragStart=[pan locationInView:self.view];
        _hasDragOrigin=YES;
    }
    if(!_hasDragOrigin)return;
    CGPoint loc=[pan locationInView:self.view];
    CGPoint translation=CGPointMake(loc.x-_dragStart.x,loc.y-_dragStart.y);
    CGRect bounds=self.view.bounds;
    CGPoint origin=CGPointMake(_dragOrigin.x+translation.x,_dragOrigin.y+translation.y);
    origin.x=MAX(0.0,MIN(origin.x,CGRectGetWidth(bounds)-60.0));
    origin.y=MAX(0.0,MIN(origin.y,CGRectGetHeight(bounds)-40.0));
    PCWConfigSetObject(@"buttonX",@(origin.x/MAX(1.0,CGRectGetWidth(bounds))));
    PCWConfigSetObject(@"buttonY",@(origin.y/MAX(1.0,CGRectGetHeight(bounds))));
    [self.view setNeedsLayout];
}
- (void)previewPanned:(UILongPressGestureRecognizer *)pan {
    if(!PCWConfigInteger(@"monitorCustom",0))return;
    if(pan.state==UIGestureRecognizerStateBegan){
        _dragOrigin=self.previewView.frame.origin;
        _dragStart=[pan locationInView:self.view];
        _hasDragOrigin=YES;
    }
    CGPoint loc=[pan locationInView:self.view];
    CGPoint translation=CGPointMake(loc.x-_dragStart.x,loc.y-_dragStart.y);
    if(!_hasDragOrigin)return;
    CGPoint origin=CGPointMake(_dragOrigin.x+translation.x,_dragOrigin.y+translation.y);
    CGRect bounds=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    BOOL vertical=PCWConfigInteger(@"buttonLayout",0)==1;
    CGFloat pScale=MAX(0.6,MIN(1.2,PCWConfigDouble(@"previewScale",1.0)));
    CGFloat bScale=MAX(0.6,MIN(1.2,PCWConfigDouble(@"buttonScale",1.0)));
    CGFloat panelH=vertical?320.0*pScale:320.0*pScale+8.0+34.0*bScale;
    origin.x=MAX(4.0,MIN(origin.x,CGRectGetWidth(bounds)-158.0*pScale-4.0));
    origin.y=MAX(safe.top+4.0,MIN(origin.y,CGRectGetHeight(bounds)-safe.bottom-panelH-4.0));
    PCWConfigSetObject(@"monitorX",@(origin.x/MAX(1.0,CGRectGetWidth(bounds)-158.0*pScale)));
    PCWConfigSetObject(@"monitorY",@(origin.y/MAX(1.0,CGRectGetHeight(bounds)-panelH)));
    [self.view setNeedsLayout];
}
- (UIButton *)button:(NSString *)title symbol:(NSString *)symbol kind:(NSString *)kind action:(SEL)action {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config=[UIButtonConfiguration filledButtonConfiguration];
    config.title=title;
    config.image=[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9.0 weight:UIImageSymbolWeightSemibold]];
    config.imagePadding=2.5;
    config.contentInsets=NSDirectionalEdgeInsetsMake(4.0,2.0,4.0,2.0);
    config.cornerStyle=UIButtonConfigurationCornerStyleFixed;
    config.baseBackgroundColor=[PCWButtonBackgroundColor(kind) colorWithAlphaComponent:PCWButtonBackgroundAlpha(kind)];
    config.baseForegroundColor=PCWButtonTextColor(kind);
    UIBackgroundConfiguration *bg=config.background;
    bg.cornerRadius=PCWButtonCornerRadius(kind);
    config.background=bg;
    button.layer.shadowColor=UIColor.blackColor.CGColor;
    button.layer.shadowOpacity=0.28;
    button.layer.shadowRadius=6.0;
    button.layer.shadowOffset=CGSizeMake(0,2);
    config.titleLineBreakMode=NSLineBreakByClipping;
    config.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey,id> *out=[incoming mutableCopy];
        out[NSFontAttributeName]=[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration=config;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)updatePreview:(UIImage *)preview busy:(BOOL)busy canSave:(BOOL)canSave retry:(BOOL)retry saving:(BOOL)saving {
    if(![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(),^{[self updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving];}); return; }
    if(preview) {
        [UIView performWithoutAnimation:^{ self.previewView.image=preview; }];
        self.loadingLabel.hidden=YES;
    } else if (!busy && !saving && !self.previewView.image) {
        self.loadingLabel.hidden=NO;
    }
    UIButtonConfiguration *saveConfig=self.saveButton.configuration;
    NSInteger displayMode=PCWConfigInteger(@"btnDisplayMode",0);
    BOOL busyTitle=busy||saving||retry;
    saveConfig.title=(displayMode==1&&!busyTitle)?nil:(busy?@"整理中…":(saving?@"保存中…":(retry?@"重试":@"保存")));
    saveConfig.image=(busyTitle||displayMode==2)?nil:PCWButtonIcon(@"save",(displayMode==1?20.0:13.0)*PCWButtonIconScale());
    UIColor *saveTint=PCWButtonIconColor(@"save");
    saveConfig.imageColorTransformer=^UIColor *(UIColor *incoming){ return saveTint; };
    self.saveButton.configuration=saveConfig;
    // 三键始终 enabled 同步出现：disabled 态会把复制/保存背景变透明卡一下，
    // 删除一直 enabled 所以只有它正常。点击由状态机守卫，无帧时点了没反应。
    self.saveButton.enabled=YES;
    self.duplicateButton.enabled=YES;
    self.deleteButton.enabled=YES;
    (void)canSave;
    // 不用整钮透明度表示禁用：否则复制/保存刚出现时与删除颜色不一致。
    self.saveButton.alpha=1.0;
    self.duplicateButton.alpha=1.0;
    self.deleteButton.alpha=1.0;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat pScale=MAX(0.6,MIN(1.2,PCWConfigDouble(@"previewScale",1.0)));
    CGFloat bScale=MAX(0.6,MIN(1.2,PCWConfigDouble(@"buttonScale",1.0)));
    CGFloat previewW=158.0*pScale, previewH=320.0*pScale, buttonH=34.0*bScale, gapY=8.0, side=10.0, buttonGap=5.0;
    BOOL vertical=PCWConfigInteger(@"buttonLayout",0)==1;
    CGFloat panelH=vertical?previewH:previewH+gapY+buttonH;
    CGFloat x=side, y=CGRectGetHeight(bounds)-safe.bottom-10.0-panelH;
    if(PCWConfigInteger(@"monitorCustom",0)&&PCWConfigObject(@"monitorX")){
        x=PCWConfigDouble(@"monitorX",0)*MAX(1.0,CGRectGetWidth(bounds)-previewW);
        y=PCWConfigDouble(@"monitorY",0)*MAX(1.0,CGRectGetHeight(bounds)-panelH);
    }
    x=MAX(4.0,MIN(x,CGRectGetWidth(bounds)-previewW-4.0));
    y=MAX(safe.top+4.0,MIN(y,CGRectGetHeight(bounds)-safe.bottom-panelH-4.0));
    self.previewView.frame=CGRectMake(x,y,previewW,previewH);
    self.loadingLabel.frame=self.previewView.frame;
    CGFloat groupX=x, groupY=y;
    if(PCWConfigInteger(@"buttonCustom",0)&&PCWConfigObject(@"buttonX")){
        groupX=PCWConfigDouble(@"buttonX",0)*CGRectGetWidth(bounds);
        groupY=PCWConfigDouble(@"buttonY",0)*CGRectGetHeight(bounds);
    }
    if(vertical){
        CGFloat bw=64.0*bScale, bh=44.0*bScale;
        CGFloat bx=PCWConfigInteger(@"buttonCustom",0)?groupX:(x+previewW+buttonGap+bw>CGRectGetWidth(bounds)-4.0?x-buttonGap-bw:x+previewW+buttonGap);
        CGFloat by=PCWConfigInteger(@"buttonCustom",0)?groupY:y;
        self.duplicateButton.frame=CGRectMake(bx,by,bw,bh);
        self.saveButton.frame=CGRectMake(bx,by+bh+buttonGap,bw,bh);
        self.deleteButton.frame=CGRectMake(bx,by+(bh+buttonGap)*2.0,bw,bh);
    }else{
        CGFloat buttonW=(158.0-buttonGap*2.0)/3.0*bScale;
        CGFloat bx=PCWConfigInteger(@"buttonCustom",0)?groupX:x;
        CGFloat by=PCWConfigInteger(@"buttonCustom",0)?groupY:y+previewH+gapY;
        self.duplicateButton.frame=CGRectMake(bx,by,buttonW,buttonH);
        self.saveButton.frame=CGRectMake(bx+buttonW+buttonGap,by,buttonW,buttonH);
        self.deleteButton.frame=CGRectMake(bx+(buttonW+buttonGap)*2.0,by,buttonW,buttonH);
    }
    [self restyleButton:self.duplicateButton title:@"复制" symbol:@"doc.on.doc" kind:@"copy" scale:bScale];
    NSString *saveTitle=self.saveButton.configuration.title?:@"保存";
    [self restyleButton:self.saveButton title:saveTitle symbol:[saveTitle isEqualToString:@"保存"]?@"square.and.arrow.down":nil kind:@"save" scale:bScale];
    [self restyleButton:self.deleteButton title:@"删除" symbol:@"trash" kind:@"delete" scale:bScale];
}
- (void)restyleButton:(UIButton *)button title:(NSString *)title symbol:(NSString *)symbol kind:(NSString *)kind scale:(CGFloat)scale {
    (void)scale; // 文字/图标大小独立调节，不跟随按键背景大小
    UIButtonConfiguration *config=button.configuration;
    NSInteger displayMode=PCWConfigInteger(@"btnDisplayMode",0); // 0 文字+logo 1 纯logo 2 单文字
    BOOL busyTitle=[title containsString:@"…"]||[title isEqualToString:@"重试"];
    config.title=(displayMode==1&&!busyTitle)?nil:title;
    config.image=(symbol&&displayMode!=2)?PCWButtonIcon(kind,(displayMode==1?20.0:13.0)*PCWButtonIconScale()):nil;
    UIColor *tint=PCWButtonIconColor(kind);
    config.imageColorTransformer=^UIColor *(UIColor *incoming){ return tint; };
    config.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey,id> *out=[incoming mutableCopy];
        out[NSFontAttributeName]=[UIFont systemFontOfSize:10.5*PCWButtonTextScale() weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration=config;
}
- (void)previewTapped { PCWMonitorPreviewTapped(); }
- (void)copyTapped { PCWMonitorCopyTapped(); }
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
static void PCWMonitorLowerAfterControlCenterDismisses(PCWMonitorWindow *window) {
    if(!window || window!=gPCWMonitorWindow)return;
    if(PCWControlCenterVisible()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            PCWMonitorLowerAfterControlCenterDismisses(window);
        });
        return;
    }
    window.windowLevel=UIWindowLevelAlert+1000;
}
static void PCWMonitorShow(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorShow();});return;}
    if(gPCWMonitorWindow){gPCWMonitorWindow.hidden=NO;return;}
    BOOL ccVisible=PCWControlCenterVisible();
    UIWindowScene *scene=PCWMonitorScene();
    PCWMonitorController *controller=[PCWMonitorController new]; [controller loadViewIfNeeded];
    PCWMonitorWindow *window=scene?[[PCWMonitorWindow alloc]initWithWindowScene:scene]:[[PCWMonitorWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    window.frame=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
    window.backgroundColor=UIColor.clearColor; window.windowLevel=ccVisible?(UIWindowLevelAlert+10000):(UIWindowLevelAlert+1000); window.rootViewController=controller; window.hidden=NO;
    gPCWMonitorController=controller; gPCWMonitorWindow=window;
    PCWSetSnapshotExcluded(window);
    if(ccVisible) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        PCWMonitorLowerAfterControlCenterDismisses(window);
    });
}
static void PCWPrewarmFastSource(void);
static void PCWMonitorHide(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorHide();});return;}
    PCWMonitorWindow *window=gPCWMonitorWindow; gPCWMonitorWindow=nil; gPCWMonitorController=nil;
    if(window){window.hidden=YES;window.rootViewController=nil;}
    PCWPrewarmFastSource();
}
static void PCWMonitorUpdate(UIImage *preview, BOOL busy, BOOL canSave, BOOL retry, BOOL saving) {
    if(gPCWSuppressMonitor) return;
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorUpdate(preview,busy,canSave,retry,saving);});return;}
    if(!gPCWMonitorWindow)PCWMonitorShow();
    [gPCWMonitorController updatePreview:preview busy:busy canSave:canSave retry:retry saving:saving];
}

static UIWindow *gPCWToastWindow=nil;
static void PCWShowToast(NSString *message) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWShowToast(message);});return;}
    if(message.length==0)return;
    UIWindowScene *scene=PCWMonitorScene();
    if(gPCWToastWindow){gPCWToastWindow.hidden=YES;gPCWToastWindow=nil;}
    UIWindow *window=scene?[[UIWindow alloc]initWithWindowScene:scene]:[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    window.frame=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
    window.backgroundColor=UIColor.clearColor; window.windowLevel=UIWindowLevelAlert+1200; window.userInteractionEnabled=NO;
    UIViewController *vc=[UIViewController new]; vc.view.backgroundColor=UIColor.clearColor; window.rootViewController=vc;
    UILabel *label=[UILabel new];
    label.text=message; label.textColor=UIColor.whiteColor; label.font=[UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    label.textAlignment=NSTextAlignmentCenter; label.backgroundColor=[UIColor colorWithWhite:0.0 alpha:0.78];
    label.layer.cornerRadius=15.0; label.layer.masksToBounds=YES;
    CGSize textSize=[message sizeWithAttributes:@{NSFontAttributeName:label.font}];
    CGFloat w=ceil(textSize.width)+28.0, h=34.0;
    label.frame=CGRectMake((CGRectGetWidth(window.bounds)-w)/2.0, CGRectGetHeight(window.bounds)*0.72, w, h);
    [vc.view addSubview:label]; window.hidden=NO; gPCWToastWindow=window;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(gPCWToastWindow==window){window.hidden=YES;gPCWToastWindow=nil;}
    });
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
- (void)updateExcludedContexts:(NSArray<NSNumber *> *)contexts;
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
- (void)updateExcludedContexts:(NSArray<NSNumber *> *)contexts {
    if (!self.options) return;
    NSMutableDictionary *opts = [self.options mutableCopy];
    for (NSString *key in opts.allKeys) {
        if ([key containsString:@"ContextList"]) {
            NSMutableArray *list = [NSMutableArray array];
            NSString *idKey = nil;
            for (NSDictionary *entry in opts[key]) idKey = entry.allKeys.firstObject;
            if (!idKey) idKey = @"contextId";
            for (NSNumber *number in contexts) {
                if (number.unsignedIntValue) [list addObject:@{idKey: number}];
            }
            opts[key] = list;
        }
    }
    self.options = opts;
    self.hasHash = NO;
}
- (BOOL)captureChangedWithHandler:(void (^)(const uint8_t *, size_t, int, int))handler {
    if (!self.surface || !self.options) return NO;
    if (!gPCWSnapshot(0, (__bridge CFDictionaryRef)self.options)) return NO;
    if (gPCWIOSurfaceLock(self.surface, 1, NULL) != 0) return NO;
    const uint8_t *base = (const uint8_t *)gPCWIOSurfaceBase(self.surface);
    size_t rowBytes = gPCWIOSurfaceRowBytes(self.surface);
    uint64_t hash = 1469598103934665603ULL;
    if (base) {
        for (size_t i = 0; i + 4 <= rowBytes * (size_t)self.height; i += 64) {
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
    for (UIWindow *w in windows) {
        @try {
            id context = [w.layer valueForKey:@"context"];
            NSNumber *contextId = [context valueForKey:@"contextId"];
            if ([contextId isKindOfClass:NSNumber.class] && contextId.unsignedIntValue) [set addObject:contextId];
        } @catch (__unused NSException *e) {}
    }
    return set.array;
}

static void PCWPrepareFastScreenSourceAsync(void) {
    CGSize size = UIScreen.mainScreen.bounds.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    NSArray<NSNumber *> *contexts = PCWExcludedWindowContexts();
    NSUInteger generation = gPCWStartGeneration;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            PCWFastScreenSource *source = [[PCWFastScreenSource alloc] initWithSize:size scale:scale excludedContexts:contexts];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != gPCWStartGeneration || !gPCWRecordingActive) return;
                gPCWFastSource = source;
                if (!source) NSLog(@"[ScrollshotCC] CARenderServerSnapshot fast source unavailable; using screenshot fallback");
            });
        }
    });
}

// Prewarm a fresh fast source while idle (after a session ends / at load)
// so the next trigger captures instantly, like Clippa's preview window.
static void PCWPrewarmFastSource(void) {
    CGSize size = UIScreen.mainScreen.bounds.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            PCWFastScreenSource *source = [[PCWFastScreenSource alloc] initWithSize:size scale:scale excludedContexts:@[]];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!gPCWRecordingActive && source) gPCWFastSource = source;
            });
        }
    });
}

static void PCWTick(void);

@interface PCWDisplayClock : NSObject
@end
@implementation PCWDisplayClock
- (void)tick:(CADisplayLink *)link { PCWTick(); }
@end
#pragma mark - SpringBoard full-screen capture

static void PCWVibrate(void) {
    // 口味调节 · 震动强度：0 关闭 / 1 轻（默认）/ 2 中 / 3 强 / 4 原版
    NSInteger level=PCWConfigInteger(@"hapticLevel",1);
    if(level<=0)return;
    if(level>=4){ AudioServicesPlaySystemSound(4095); return; }
    UIImpactFeedbackStyle style=level==1?UIImpactFeedbackStyleLight:(level==2?UIImpactFeedbackStyleMedium:UIImpactFeedbackStyleHeavy);
    UIImpactFeedbackGenerator *gen=[[UIImpactFeedbackGenerator alloc]initWithStyle:style];
    [gen prepare]; [gen impactOccurred];
}

static void PCWTick(void);
static void PCWFinishCapture(void);
static void PCWStartCapture(void);
static void PCWBeginSavePendingImage(void);
static void PCWPhotoSaveCompleted(UIImage *image,NSError *error,BOOL saved);
static void PCWCopyPendingImage(void);

static void PCWSetSelectedProgrammatically(BOOL selected) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWSetSelectedProgrammatically(selected);});return;}
    NSMutableArray *modules=[NSMutableArray array];
    if(gPCWModuleInstances){ @synchronized(gPCWModuleInstances){ for(id m in gPCWModuleInstances.allObjects) if(m) [modules addObject:m]; } }
    if(gPCWModule && ![modules containsObject:gPCWModule]) [modules addObject:gPCWModule];
    if(modules.count==0)return;
    gPCWSuppressSelection=YES;
    for(id module in modules) {
        if(!selected && [module respondsToSelector:@selector(forceInactive)]) ((void(*)(id,SEL))objc_msgSend)(module,@selector(forceInactive));
        else if([module respondsToSelector:@selector(setSelected:)]) ((void(*)(id,SEL,BOOL))objc_msgSend)(module,@selector(setSelected:),selected);
    }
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


static void PCWStopCaptureClock(void);
static void PCWOpenEditor(void) {
    if(!gPCWHasPendingResult || !gPCWPendingImage) return;
    UIImage *image=gPCWRawPendingImage ?: gPCWPendingImage;
    PCWMonitorHide();
    SSShowLongEditorWithMockup(image,
        gPCWRawPendingImage ? gPCWFrameMockup : nil,
        gPCWRawPendingImage ? gPCWFrameTemplate : SSFrameTemplateNone,
        PCWMonitorScene(), ^(UIImage *edited, NSInteger action){
        if(action==2 && edited) {
            UIPasteboard.generalPasteboard.image=edited;
            ++gPCWStartGeneration; PCWStopCaptureClock();
            gPCWRecordingActive=NO;gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;
            gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;gPCWPendingImage=nil;gPCWRawPendingImage=nil;gPCWAccumulator=nil;
            PCWSetSelectedProgrammatically(NO);
            PCWShowToast(@"已复制到剪贴板");
            return;
        }
        if(action==1 && edited) {
            // 编辑保存：存相册后预览消失、会话结束，不再回监控窗
            gPCWPendingImage=edited; gPCWHasPendingResult=YES; gPCWSaving=NO;
            gPCWState=PCWCaptureStateReview;
            gPCWSuppressMonitor=YES; PCWMonitorHide();
            PCWBeginSavePendingImage();
            return;
        }
        if(edited) gPCWPendingImage=edited;
        gPCWState=PCWCaptureStateReview; gPCWHasPendingResult=YES;
        PCWMonitorUpdate(PCWDownsamplePreview(gPCWPendingImage,CGSizeMake(570,1140)),NO,YES,NO,NO);
    });
}
static void PCWMonitorPreviewTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorPreviewTapped();});return;}
    // 点击预览：停止录制长截图，进入编辑页面（可放大缩小滑动）
    if(gPCWState==PCWCaptureStateRecording && gPCWHasCapturedFrame) {
        gPCWSaveWhenReady=NO; gPCWCopyWhenReady=NO; gPCWOpenEditorWhenReady=YES;
        PCWFinishCapture(); return;
    }
    if(gPCWState==PCWCaptureStateReview && gPCWHasPendingResult) PCWOpenEditor();
}

static void PCWStopCaptureClock(void) {
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer = nil;
    [gPCWDisplayLink invalidate]; gPCWDisplayLink = nil;
}

static void PCWMonitorDeleteTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorDeleteTapped();});return;}
    if(gPCWState==PCWCaptureStateIdle || gPCWState==PCWCaptureStateSaving)return;
    ++gPCWStartGeneration;
    PCWStopCaptureClock();
    gPCWRecordingActive=NO;gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;
    SSScrollStitcher *discarded=gPCWAccumulator;
    if(!gPCWFrameQueue)gPCWFrameQueue=dispatch_queue_create("com.minis.scrollshot.capture",DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue,^{if(gPCWAccumulator==discarded)gPCWAccumulator=nil;});
    gPCWPendingImage=nil;gPCWRawPendingImage=nil;gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;gPCWSaveWhenReady=NO;gPCWCopyWhenReady=NO;gPCWOpenEditorWhenReady=NO;
    PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
    NSLog(@"[ScrollshotCC] long screenshot deleted; no Photos or pasteboard write");
}

static void PCWMonitorSaveTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorSaveTapped();});return;}
    if(gPCWState==PCWCaptureStateRecording && gPCWHasCapturedFrame) { gPCWCopyWhenReady=NO; gPCWSaveWhenReady=YES; PCWFinishCapture(); return; }
    if(gPCWState==PCWCaptureStateReview && gPCWHasPendingResult) PCWBeginSavePendingImage();
}

static void PCWMonitorCopyTapped(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWMonitorCopyTapped();});return;}
    if(gPCWState==PCWCaptureStateRecording && gPCWHasCapturedFrame) { gPCWSaveWhenReady=NO; gPCWCopyWhenReady=YES; PCWFinishCapture(); return; }
    if(gPCWState==PCWCaptureStateReview && gPCWHasPendingResult) { gPCWCopyWhenReady=NO; PCWCopyPendingImage(); }
}

static void PCWPhotoSaveCompleted(UIImage *image,NSError *error,BOOL saved) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWPhotoSaveCompleted(image,error,saved);});return;}
    if(!saved) {
        NSLog(@"[ScrollshotCC] Photos save failed: %@",error);
        gPCWSaving=NO;gPCWState=PCWCaptureStateReview;gPCWSuppressMonitor=NO;
        PCWMonitorUpdate(nil,NO,YES,YES,NO);
        return;
    }
    if(image && gPCWCopyToPasteboard) {
        UIPasteboard.generalPasteboard.image=image;
        NSLog(@"[ScrollshotCC] copied to general pasteboard after successful save");
    }
    gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;
    gPCWPendingImage=nil;gPCWRawPendingImage=nil;gPCWAccumulator=nil;gPCWSaveWhenReady=NO;gPCWCopyWhenReady=NO;
    gPCWSuppressMonitor=NO;
    PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
    PCWShowToast(@"已保存到相册");
}

static void PCWCopyPendingImage(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWCopyPendingImage();});return;}
    if(!gPCWHasPendingResult || !gPCWPendingImage)return;
    UIImage *image=gPCWPendingImage;
    UIPasteboard.generalPasteboard.image=image;
    ++gPCWStartGeneration;
    PCWStopCaptureClock();
    gPCWRecordingActive=NO;gPCWSaving=NO;gPCWState=PCWCaptureStateIdle;gPCWHasPendingResult=NO;gPCWHasCapturedFrame=NO;
    gPCWPendingImage=nil;gPCWRawPendingImage=nil;gPCWAccumulator=nil;gPCWSaveWhenReady=NO;gPCWCopyWhenReady=NO;gPCWFrameCount=0;
    PCWMonitorHide();PCWSetSelectedProgrammatically(NO);
    PCWShowToast(@"已复制到剪贴板");
    NSLog(@"[ScrollshotCC] long screenshot copied to pasteboard; Photos untouched");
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
        gPCWRawPendingImage=output;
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
                return;
            }
            gPCWPendingImage=output;gPCWHasPendingResult=YES;gPCWSaving=NO;gPCWState=PCWCaptureStateReview;
            PCWMonitorUpdate(preview,NO,YES,NO,NO);
            BOOL saveNow=gPCWSaveWhenReady;
            BOOL copyNow=gPCWCopyWhenReady;
            gPCWSaveWhenReady=NO;
            gPCWCopyWhenReady=NO;
            if(gPCWOpenEditorWhenReady) { gPCWOpenEditorWhenReady=NO; PCWOpenEditor(); }
            else if(saveNow) PCWBeginSavePendingImage();
            else if(copyNow) PCWCopyPendingImage();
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

// 生成一帧监控窗预览并上屏。采集帧（60fps）与预览补帧（120Hz）共用：
// 必须在 gPCWFrameQueue 上调用，与 appendPixels 串行，画布读取才安全。
static void PCWProducePreview(NSUInteger generation) {
    if (generation != gPCWStartGeneration || !gPCWAccumulator) return;
    UIImage *preview = [gPCWAccumulator previewImageWithMaxSize:CGSizeMake(570, 1140)];
    if (preview) {
        NSString *mockup = gPCWFrameMockup;
        SSFrameTemplate tmpl = gPCWFrameTemplate;
        static BOOL composing = NO;
        static UIImage *pendingPreview = nil;
        static NSUInteger styledGeneration = 0;
        if (!mockup.length && tmpl == SSFrameTemplateNone) {
            UIImage *raw = PCWDownsamplePreview(preview, CGSizeMake(570, 1140));
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation == gPCWStartGeneration && gPCWState == PCWCaptureStateRecording)
                    PCWMonitorUpdate(raw, NO, YES, NO, NO);
            });
        } else if (composing) {
            pendingPreview = preview; // latest wins, no flicker
        } else {
            composing = YES;
            // First frame: compose styled synchronously before
            // showing anything. Nothing is scrolling yet, so the
            // monitor appears with shell+image together, no flash.
            if (styledGeneration != generation) {
                UIImage *styled = mockup.length
                    ? SSMockupPreviewImage(preview, mockup, CGSizeMake(570, 1140))
                    : SSApplyFrameTemplate(preview, tmpl);
                styled = PCWDownsamplePreview(styled ?: preview, CGSizeMake(570, 1140));
                styledGeneration = generation;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (generation == gPCWStartGeneration && gPCWState == PCWCaptureStateRecording)
                        PCWMonitorUpdate(styled, NO, YES, NO, NO);
                });
            }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                UIImage *current = preview;
                while (current) {
                    @autoreleasepool {
                        UIImage *styled = mockup.length
                            ? SSMockupPreviewImage(current, mockup, CGSizeMake(570, 1140))
                            : SSApplyFrameTemplate(current, tmpl);
                        styled = PCWDownsamplePreview(styled ?: current, CGSizeMake(570, 1140));
                        dispatch_async(dispatch_get_main_queue(), ^{
                            if (generation == gPCWStartGeneration && gPCWState == PCWCaptureStateRecording) {
                                styledGeneration = generation;
                                PCWMonitorUpdate(styled, NO, YES, NO, NO);
                            }
                        });
                    }
                    @synchronized ([PCWFastScreenSource class]) {
                        current = pendingPreview;
                        pendingPreview = nil;
                        if (!current) composing = NO;
                    }
                }
            });
        }
    }
}


// 预览 120Hz 补帧：采集仍 60fps 门控，间隔 tick 只重生成预览上屏，
// 不采新帧、不动拼接。in-flight 门防队列堆积，忙时直接丢补帧。
static void PCWPreviewOnlyTick(CFTimeInterval now) {
    if (gPCWState != PCWCaptureStateRecording || !gPCWHasCapturedFrame) return;
    if (!gPCWAccumulator || !gPCWFrameQueue || gPCWPreviewInFlight) return;
    if (now - gPCWLastPreviewTime < 1.0 / 120.0) return;
    gPCWLastPreviewTime = now;
    gPCWPreviewInFlight = YES;
    NSUInteger generation = gPCWStartGeneration;
    dispatch_async(gPCWFrameQueue, ^{
        @autoreleasepool { PCWProducePreview(generation); }
        dispatch_async(dispatch_get_main_queue(), ^{ gPCWPreviewInFlight = NO; });
    });
}

static void PCWTick(void) {
    if (!gPCWRecordingActive || !gPCWAccumulator) return;
    CFTimeInterval now = CACurrentMediaTime();
    // The private screenshot fallback is heavier than the IOSurface source.
    // Throttle it while the fast source is being initialized off-main-thread.
    CFTimeInterval minimumInterval = gPCWFastSource ? 1.0 / 60.0 : 0.120;
    if (now - gPCWLastCaptureTime < minimumInterval) { PCWPreviewOnlyTick(now); return; }
    gPCWLastCaptureTime = now;
    BOOL ccVisible = PCWControlCenterVisible();
    // Never stitch Control Center itself into the capture. As soon as it has
    // fully dismissed, take the first fallback frame without an extra grace
    // delay so the monitor preview can appear immediately on the underlying app.
    if (ccVisible) return;
    if (gPCWSampleInFlight) return;
    PCWFastScreenSource *source = gPCWFastSource;
    UIImage *fallbackImage = nil;
    if (!source) {
        // Do not block the main thread while the IOSurface fast source is being
        // prepared. Keep using the lightweight SpringBoard screenshot fallback
        // until the fast source is ready, so the first preview appears promptly.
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
            if (appended) PCWProducePreview(generation);
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSampleInFlight = NO; });
        }
    });
}
static void PCWStartCapture(void) {
    if (gPCWRecordingActive || gPCWSaving || gPCWState==PCWCaptureStateReview) return;
    gPCWState=PCWCaptureStateRecording;
    gPCWRecordingActive = YES;
    gPCWFrameCount = 0;
    gPCWSaveWhenReady=NO;
    gPCWCopyWhenReady=NO;
    gPCWHasCapturedFrame=NO;
    gPCWLastCaptureTime = 0;
    gPCWLastPreviewTime = 0;
    gPCWPreviewInFlight = NO;
    gPCWFrameTemplate = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (gPCWFrameTemplate < 0 || gPCWFrameTemplate >= SSFrameTemplateCount) gPCWFrameTemplate = SSFrameTemplateNone;
    gPCWFrameMockup=PCWConfigString(@"frameMockup", @"");
    gPCWRawPendingImage=nil; // 新采集清旧原图，finish 时重设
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
        // 预览 120Hz：displaylink 上限 120，采集在 PCWTick 内仍 1/60 门控。
        gPCWDisplayLink.preferredFrameRateRange = CAFrameRateRangeMake(60.0, 120.0, 120.0);
    } else {
        gPCWDisplayLink.preferredFramesPerSecond = 120;
    }
    [gPCWDisplayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    // Keep the fast source alive between sessions: re-preparing it on
    // every trigger was the ~1s wait before the first preview frame.
    if (gPCWFastSource) [gPCWFastSource updateExcludedContexts:PCWExcludedWindowContexts()];
    else PCWPrepareFastScreenSourceAsync();
    PCWSetSelectedProgrammatically(YES);
    NSLog(@"[ScrollshotCC] SpringBoard full-screen capture started; waiting for user save");
}

__attribute__((visibility("default"))) __attribute__((used)) BOOL PCWIsSessionIdleForTrigger(void) {
    return (gPCWState==PCWCaptureStateIdle && !gPCWRecordingActive && !gPCWSaving) ? YES : NO;
}

__attribute__((visibility("default"))) __attribute__((used)) void PCWStartFromExternalTrigger(void) {
    if(![NSThread isMainThread]){dispatch_async(dispatch_get_main_queue(),^{PCWStartFromExternalTrigger();});return;}
    if(!PCWIsSessionIdleForTrigger()){NSLog(@"[ScrollshotCC] external trigger ignored (busy state=%ld)",(long)gPCWState);return;}
    ++gPCWStartGeneration;
    PCWVibrate();
    PCWStartCapture();
    NSLog(@"[ScrollshotCC] external trigger started capture");
}

#pragma mark - Module

@interface PicsewCC : CCUIToggleModule {
    BOOL _selected;
}
@property (nonatomic, strong) CCUIContentModuleContext *pcwContext;
- (void)forceInactive;
- (void)pcwResetSuperSelected;
- (void)dismissControlCenter;
@end

@implementation PicsewCC
+ (void)load {
    // Prewarm right after install/respring so even the first trigger is instant.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        PCWPrewarmFastSource();
    });
    // 安装/注销后后台补齐套壳素材解码+蒙版缓存（全齐有完成标记，
    // 之后只 stat 核对）。不在 +load/ctor 同步跑、不碰 UIScreen/
    // systemImageNamed：等 SpringBoard 启动完成（桌面起来）再延迟
    // 15 秒（主人定版）；通知已错过（bundle 晚加载、桌面早已起来）
    // 时 60 秒兜底，once 防重复。
    static dispatch_once_t precacheOnce;
    void (^schedulePrecache)(NSTimeInterval) = ^(NSTimeInterval delay) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            dispatch_once(&precacheOnce, ^{ SSMockupPrecacheAll(); });
        });
    };
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidFinishLaunchingNotification
                    object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { schedulePrecache(15.0); }];
    schedulePrecache(60.0);
}

- (instancetype)init {
    self = [super init];
    if (self) {
        gPCWModule = self;
        if(!gPCWModuleInstances) gPCWModuleInstances=[NSHashTable weakObjectsHashTable];
        @synchronized(gPCWModuleInstances){ [gPCWModuleInstances addObject:self]; }
        _selected = (gPCWState!=PCWCaptureStateIdle || gPCWRecordingActive || gPCWSaving);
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
- (BOOL)isSelected { if(gPCWState==PCWCaptureStateIdle && !gPCWRecordingActive && !gPCWSaving) return NO; return _selected; }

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

- (void)pcwResetSuperSelected {
    _selected = NO;
    // CCUIToggleModule keeps its own selected state as well. Synchronize it so
    // the tile really turns off after the session ends.
    [super setSelected:NO];
    [super refreshState];
    SEL redraw = NSSelectorFromString(@"reconfigureView");
    if ([self respondsToSelector:redraw]) ((void(*)(id,SEL))objc_msgSend)(self, redraw);
}

- (void)forceInactive {
    [self pcwResetSuperSelected];
    __weak typeof(self) weakSelf = self;
    NSArray<NSNumber *> *delays = @[ @0.12, @0.45, @0.9 ];
    for (NSNumber *delay in delays) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            PicsewCC *strong = weakSelf;
            if (!strong) return;
            if (gPCWState != PCWCaptureStateIdle || gPCWRecordingActive || gPCWSaving) return;
            ((void(*)(id,SEL))objc_msgSend)(strong, @selector(pcwResetSuperSelected));
        });
    }
    NSLog(@"[ScrollshotCC] module reset selected=NO state=Idle");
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

    if (gPCWRecordingActive) return;

    // Lock the selected tile during startup to prevent duplicate sessions.
    gPCWState=PCWCaptureStateStarting;
    ++gPCWStartGeneration;
    // Dismiss Control Center and start capture immediately (no 2-second delay).
    dispatch_async(dispatch_get_main_queue(), ^{
        [self dismissControlCenter];
        PCWVibrate();
        PCWStartCapture();
    });
}
@end