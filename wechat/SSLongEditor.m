// SSLongEditor.m — 截图工具原版编辑器整文件移植（STEditor.m 本体原样，
// 工具行/参数滑杆/把手/放大镜/裁切/撤销重做/图标UI/选中站起挤位全部保留）。
// 外部依赖（套壳素材/水印/历史/删原图/冻结）用下方最小桩替代；
// 交付（保存/复制/取消）改接 SSShowLongEditor 回调；长图适配：
// 宽适配+纵向溢出，单指竖直主导方向锁定滚动（见 handleLongScrollPan）。
#import "SSLongEditor.h"
#import "SSFrameRenderer.h"
#import <Photos/Photos.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <stdlib.h>
#include <errno.h>
#include <math.h>

@interface STEditorViewController : UIViewController
- (instancetype)initWithImage:(UIImage *)image completion:(void (^)(void))completion;
@end

// ------------------------------------------------------------------ 桩：类型
typedef struct { double x, y; } STPixel;
typedef struct { STPixel p[4]; } STQuad;
typedef enum { STFrameUnknown=0, STFrameBuiltin=1, STFrameCustom=2 } STFrameKind;
#define ST_BUILTIN_ID @"builtin"
#define ST_FRAME_NO_KEEP_ORIGINAL_KEY CFSTR("STFrameNoKeepOriginal")
#define ST_EDIT_NO_KEEP_ORIGINAL_KEY CFSTR("STEditNoKeepOriginal")
#define ST_ASK_DELETE_EDIT_KEY CFSTR("STAskDeleteEditOriginal")
#define ST_EDIT_CLOSED CFSTR("com.netskao.screenshottools.overlay.editclosed")
#define ST_SHOW CFSTR("com.netskao.screenshottools.overlay.show")
typedef NS_ENUM(NSInteger, STWatermarkMode) {
    STWatermarkModeBeforeFrame = 0,
    STWatermarkModeAfterFrame = 1
};

// ------------------------------------------------------------------ 套壳素材（真机素材包）
// identifier = 素材 file 名，或 @"template:N" 合成模板；nil = 无套壳。
// 壳图/缩略图由 SSFrameRenderer 的 NSCache 预缓存并在后台 prepareForDisplay
// 预解码，切换时命中缓存只做 GPU 合成，不在主线程解码。
static NSString *gSTEditorSelectedMockupFile;
@interface STActiveFrame : NSObject
@property(nonatomic,readonly) STFrameKind kind;
@property(nonatomic,readonly) NSString *identifier;
+ (instancetype)openWithError:(NSError **)error;
- (UIImage *)applyOnce:(UIImage *)image;
- (UIImage *)applyOnce:(UIImage *)image region:(BOOL)region;
- (BOOL)readOverlayImage:(UIImage **)outImage quad:(STQuad *)outQuad;
@end
@implementation STActiveFrame {
    NSString *_identifier;
}
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [super init])) _identifier = [identifier copy];
    return self;
}
- (STFrameKind)kind {
    return [_identifier hasPrefix:@"template:"] ? STFrameBuiltin : STFrameCustom;
}
- (NSString *)identifier { return _identifier; }
+ (instancetype)openWithError:(NSError **)error {
    if (!gSTEditorSelectedMockupFile.length) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:ENOENT userInfo:nil];
        return nil;
    }
    return [[self alloc] initWithIdentifier:gSTEditorSelectedMockupFile];
}
- (UIImage *)applyOnce:(UIImage *)image {
    if (!image) return nil;
    if ([_identifier hasPrefix:@"template:"])
        return SSApplyFrameTemplate(image, [[_identifier substringFromIndex:9] integerValue]);
    return SSApplyMockupFrame(image, _identifier);
}
- (UIImage *)applyOnce:(UIImage *)image region:(BOOL)region {
    (void)region; // 长图套壳统一走真机素材拉伸合成
    return [self applyOnce:image];
}
- (BOOL)readOverlayImage:(UIImage **)outImage quad:(STQuad *)outQuad {
    (void)outImage; (void)outQuad;
    return NO; // 无 quad 暴露，预览走 SSMockupPreviewImage，全图走 applyOnce
}
@end
static UIImage *STComposite(UIImage *shot, UIImage *overlay, STQuad quad) {
    (void)shot; (void)overlay; (void)quad; return nil;
}
static UIImage *STCompositeRegion(UIImage *shot, UIImage *overlay, STQuad quad) {
    (void)shot; (void)overlay; (void)quad; return nil;
}
static BOOL STBuiltinFrameShell(UIImage **outImage, STQuad *outQuad) {
    (void)outImage; (void)outQuad; return NO;
}
// 素材短名：省略 iPhone 前缀（夕熙要求），长名由 UI 截断。
static NSString *STEditorMockupShortName(NSString *file) {
    if (!file.length) return @"无套壳";
    if ([file hasPrefix:@"template:"])
        return SSFrameTemplateName([[file substringFromIndex:9] integerValue]);
    for (NSDictionary *item in SSMockupList()) {
        if ([item[@"file"] isEqualToString:file]) {
            NSString *name = SSMockupDisplayName(item);
            if ([name hasPrefix:@"iPhone "]) name = [name substringFromIndex:7];
            else if ([name hasPrefix:@"iPhone"]) name = [name substringFromIndex:6];
            return name.length ? name : file;
        }
    }
    return file;
}
// 后台预解码：全部缩略图 + 当前素材壳图进缓存，切换/打开选材不卡主线程。
static void STEditorPrewarmMockups(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            for (NSDictionary *item in SSMockupList()) {
                UIImage *thumb = SSMockupThumbnail(item[@"file"]);
                if (thumb && [thumb respondsToSelector:@selector(prepareForDisplay)])
                    (void)[thumb performSelector:@selector(prepareForDisplay)];
            }
            NSString *selected = gSTEditorSelectedMockupFile;
            if (selected.length && ![selected hasPrefix:@"template:"]) {
                UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc]
                    initWithSize:CGSizeMake(8, 8)];
                UIImage *tiny = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                    [UIColor.grayColor setFill];
                    UIRectFill(CGRectMake(0, 0, 8, 8));
                }];
                (void)SSMockupPreviewImage(tiny, selected, CGSizeMake(64, 64));
            }
        }
    });
}

// ------------------------------------------------------------------ 桩：水印（全关）
static BOOL STWatermarkReady(void) { return NO; }
static UIImage *STWatermarkLoadImage(void) { return nil; }
static UIImage *STWatermarkApplyToImage(UIImage *base, UIImage *watermark) { return base; }
static BOOL STWatermarkShotEnabled(void) { return NO; }
static BOOL STWatermarkFrameEnabled(void) { return NO; }
static NSInteger STWatermarkModeValue(void) { return STWatermarkModeBeforeFrame; }

// ------------------------------------------------------------------ 桩：历史/toast/删原图/偏好/日志
@interface STFreezeSelectController : NSObject
+ (void)recordHistoryImage:(UIImage *)image kind:(NSString *)kind;
+ (void)showToast:(NSString *)text;
@end
@implementation STFreezeSelectController
+ (void)recordHistoryImage:(UIImage *)image kind:(NSString *)kind {}
+ (void)showToast:(NSString *)text {}
@end
static BOOL STFlag(CFStringRef key, BOOL defaultValue) { return defaultValue; }
static BOOL STAskDeleteOption(CFStringRef key) { return NO; }
static void STDiagLog(NSString *message) {}
static void STPost(CFStringRef name) {}
static void STSetForcedActiveState(BOOL forced) {}
static NSData *STSourceFingerprint(UIImage *image) { return nil; }
static void STDeleteSourceFingerprintsExcluding(NSArray<NSData *> *fingerprints,
    NSArray<NSString *> *excludedIdentifiers, void (^completion)(BOOL ok, NSString *message)) {
    if (completion) completion(NO, @"长截图编辑无原图可删");
}
static void STDeleteNewestScreenshotWithinExcluding(NSTimeInterval seconds,
    NSArray<NSString *> *excludedIdentifiers, void (^completion)(BOOL ok, NSString *message)) {
    if (completion) completion(NO, @"长截图编辑无原图可删");
}

// 图标：原素材生成方式整搬（SSLongEditorIcons.m，Solar Bold Duotone 内嵌数据）
FOUNDATION_EXPORT UIImage *STIconNamedSized(NSString *name, CGFloat pointSize);

// ------------------------------------------------------------------ 交付桥
static void (^gSSECompletion)(UIImage *, NSInteger);
static UIImage *gSSEEditedImage;
static NSInteger gSSEAction; // 0 取消 1 完成 2 复制
static NSString *gSSEInitialMockup;

#include <math.h>

// Editor-only preview cap. The source and final save remain full resolution; only the
// in-memory canvas/undo working copy is reduced to keep SpringBoard memory bounded.
static const size_t kSTEditorPreviewMaxSide = 8192; // 不降采样：编辑呈现与复制/保存同清晰度
// 工具布局：背景块严格正方形带圆弧，图标在块内水平垂直居中，文字在块正下方居中。
// 未选底砖 32×32、图标 22pt；选中底砖 42×42、图标 29pt，底边与未选齐平、向上
// 长高站起（故意效果），选中槽位同步加宽挤开左右邻居、间隙不变。
// 文字行选中前后位置不动，整排基线对齐。
// 工具行高 61pt：选中底砖 y=5..47、未选 y=15..47，文字 y=50..60（块下间距 3pt）。
// 相邻底砖间隙严格等距固定 6pt，不许贴合连体、不许有的宽有的窄：槽位宽=
// 该工具底砖边长+6，选中底砖 32→42 放大 10pt 时其槽位同步加宽 10pt，左右
// 邻居被挤开恰好放大增量，间隙全程（弹簧过冲含）恒为 6pt。总宽随选中增长
// 10pt（12 个工具未选 456/选中 466pt），超出工具栏内宽（≤384pt）由横向滚动容纳，
// 保底砖尺寸与等距间隙优先于一屏放全。按钮不裁切。
static const CGFloat kSTToolIconSize = 22.0;
static const CGFloat kSTToolSelectedIconSize = 29.0;
static const CGFloat kSTToolTileSize = 32.0;
static const CGFloat kSTToolSelectedTileSize = 42.0;
static const CGFloat kSTToolTileGap = 6.0; // 相邻底砖固定等距间隙
static const CGFloat kSTToolSlotHeight = 61.0;
static const CGFloat kSTToolCaptionHeight = 10.0;
static const CGFloat kSTToolCaptionGap = 3.0; // 背景块下沿到文字
// 透明底必须保留：带 alpha 的图一律 opaque=NO 且不垫黑，否则区域套壳的透明
// 空白在编辑呈现/复制/保存里会变黑，与套壳直出不一致。无 alpha 才走 opaque 快路径。
static BOOL STEditorImageHasAlpha(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg) return NO;
    CGImageAlphaInfo alpha = CGImageGetAlphaInfo(cg);
    return alpha != kCGImageAlphaNone && alpha != kCGImageAlphaNoneSkipFirst &&
           alpha != kCGImageAlphaNoneSkipLast;
}
static UIImage *STEditorPreviewImage(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg) return image;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    size_t longest = MAX(w, h);
    if (!longest || longest <= kSTEditorPreviewMaxSide) return image;
    CGFloat factor = (CGFloat)kSTEditorPreviewMaxSide / (CGFloat)longest;
    CGSize target = CGSizeMake(MAX(1.0, floor((CGFloat)w * factor)), MAX(1.0, floor((CGFloat)h * factor)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0; format.opaque = !STEditorImageHasAlpha(image);
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
}

// 已编码的 PNG 直接落盘：套壳/裁切在后台只编码一次，临时文件与保存/复制
// 复用同一份数据，不再二次 UIImagePNGRepresentation。
static NSString *STEditorWriteTempPNGData(NSData *data) {
    if (!data.length) return nil;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"STEditorFull_%@.png", NSUUID.UUID.UUIDString]];
    return [data writeToFile:path atomically:YES] ? path : nil;
}
static NSString *STEditorWriteTempPNG(UIImage *image) {
    if (!image.CGImage) return nil;
    return STEditorWriteTempPNGData(UIImagePNGRepresentation(image));
}
// 交付时快速编码（保存专用）：后台主动 PNG 编码真机实证 5-11 秒
// 且取消套壳后仍堆积，故套壳后台只算全图、绝不编码；保存时才
// 编码一次。不透明图走 JPEG 最高质量（编码快、视觉无损），
// 带透明（区域套壳透明空白）必须 PNG 保 alpha，走 ImageIO 直出。
static NSData *STEditorFastEncodeImage(UIImage *image) {
    if (!image.CGImage) return nil;
    if (!STEditorImageHasAlpha(image))
        return UIImageJPEGRepresentation(image, 1.0) ?:
            UIImagePNGRepresentation(image);
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(
        (__bridge CFMutableDataRef)data, CFSTR("public.png"), 1, NULL);
    if (!dest) return UIImagePNGRepresentation(image);
    CGImageDestinationAddImage(dest, image.CGImage, NULL);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    return ok && data.length ? data : UIImagePNGRepresentation(image);
}
// 临时文件扩展名按数据魔数选（JPEG/PNG 混存缓存不串格式）。
static NSString *STEditorWriteTempImageData(NSData *data) {
    if (!data.length) return nil;
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    BOOL jpeg = data.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"STEditorFull_%@.%@",
            NSUUID.UUID.UUIDString, jpeg ? @"jpg" : @"png"]];
    return [data writeToFile:path atomically:YES] ? path : nil;
}
static void STEditorRemoveTempFile(NSString *path) {
    if (path.length) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
}

// ---------------------------------------------------------------- 套壳素材缓存
// 自定义素材每次 applyOnce 都要重读 PNG+CFG 并解码壳图；这里按素材 identifier
// 缓存解码后的壳图+quad（内置素材本就常驻，同样走此路统一合成），套壳与预热
// 共用。identifier 变化（换素材）立即失效；同 id 重新导入靠 60 秒 TTL 兜底，
// 预热/套壳时过期自动重读。合成仍走 STComposite/STCompositeRegion，与
// applyOnce 完全同一路径（区域居中 aspect-fit / 整屏 cfg 合成不变）。
static NSLock *STEditorShellCacheLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}
static NSString *gSTEditorShellIdentifier;
static UIImage *gSTEditorShellImage;
static STQuad gSTEditorShellQuad;
static NSDate *gSTEditorShellDate;
static const NSTimeInterval kSTEditorShellCacheTTL = 60.0;

static BOOL STEditorCachedShell(STActiveFrame *selection, UIImage **outImage, STQuad *outQuad) {
    NSString *identifier = selection.identifier;
    if (!identifier.length) return NO;
    NSLock *lock = STEditorShellCacheLock();
    [lock lock]; // 持锁解码：预热与套壳并发时只解码一次，后到者直接命中
    BOOL fresh = gSTEditorShellImage && [gSTEditorShellIdentifier isEqualToString:identifier] &&
                 gSTEditorShellDate && fabs(gSTEditorShellDate.timeIntervalSinceNow) < kSTEditorShellCacheTTL;
    if (!fresh) {
        UIImage *shell = nil;
        STQuad quad;
        if ([selection readOverlayImage:&shell quad:&quad] && shell.CGImage) {
            // 后台线程同步解码，合成时不再等懒解码（预热时这步提前完成）。
            if ([shell respondsToSelector:@selector(prepareForDisplay)]) shell = [shell performSelector:@selector(prepareForDisplay)] ?: shell;
            gSTEditorShellIdentifier = [identifier copy];
            gSTEditorShellImage = shell;
            gSTEditorShellQuad = quad;
            gSTEditorShellDate = [NSDate date];
            fresh = YES;
        } else if (![gSTEditorShellIdentifier isEqualToString:identifier]) {
            gSTEditorShellIdentifier = nil;
            gSTEditorShellImage = nil;
            gSTEditorShellDate = nil;
        }
    }
    if (fresh) {
        if (outImage) *outImage = gSTEditorShellImage;
        if (outQuad) *outQuad = gSTEditorShellQuad;
    }
    [lock unlock];
    return fresh;
}
static void STEditorClearShellCache(void) {
    NSLock *lock = STEditorShellCacheLock();
    [lock lock];
    gSTEditorShellIdentifier = nil;
    gSTEditorShellImage = nil;
    gSTEditorShellDate = nil;
    [lock unlock];
}
static UIImage *STEditorApplyFrame(STActiveFrame *selection, UIImage *image, BOOL region) {
    UIImage *shell = nil;
    STQuad quad;
    if (STEditorCachedShell(selection, &shell, &quad)) {
        UIImage *output = region ? STCompositeRegion(image, shell, quad)
                                 : STComposite(image, shell, quad);
        if (output) return output;
    }
    return [selection applyOnce:image region:region]; // 缓存路径失败回退原路径
}

// ---------------------------------------------------------------- 套壳小图预览
// 全分辨率合成（壳图可达数千像素 + CI 透视 + 水印像素循环）是套壳
// 约 3 秒的主因，预览先出也救不了——预览本身就是全图。改：套壳先
// 用显示尺寸小图合成预览立即上屏解锁，全分辨率合成+PNG 后台补，
// 保存/复制时等全图（不降质）。STComposite 输出尺寸由壳图决定
//（scale 下限 1），只缩截图不够，必须壳图+quad 同比缩小，截图再
// 缩到 quad 框内，输出宽 ≈ maxWidth。
static UIImage *STEditorDownscaleImage(UIImage *image, CGFloat maxWidth,
                                       CGFloat maxHeight) {
    CGImageRef cg = image.CGImage;
    if (!cg) return image;
    CGFloat w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (w <= 0 || h <= 0) return image;
    CGFloat factor = 1.0;
    if (maxWidth > 0) factor = MIN(factor, maxWidth / w);
    if (maxHeight > 0) factor = MIN(factor, maxHeight / h);
    if (factor >= 1.0) return image;
    CGSize target = CGSizeMake(MAX(1.0, floor(w * factor)),
                               MAX(1.0, floor(h * factor)));
    UIGraphicsImageRendererFormat *format =
        [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = !STEditorImageHasAlpha(image); // 透明底保留，不垫黑
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }] ?: image;
}

static UIImage *STEditorApplyFramePreview(STActiveFrame *selection,
                                          UIImage *shell, STQuad quad,
                                          UIImage *image, BOOL region,
                                          CGFloat maxWidth) {
    if (!shell.CGImage || maxWidth <= 0) {
        UIImage *output = STEditorApplyFrame(selection, image, region);
        return STEditorDownscaleImage(output, maxWidth, 0);
    }
    CGFloat shellW = CGImageGetWidth(shell.CGImage);
    CGFloat factor = MIN(1.0, maxWidth / MAX(1.0, shellW));
    UIImage *smallShell = STEditorDownscaleImage(shell, maxWidth, 0);
    // 以实际缩小比缩放 quad（floor 取整后与目标宽略有出入）。
    CGFloat actual = smallShell.CGImage
        ? (CGFloat)CGImageGetWidth(smallShell.CGImage) / MAX(1.0, shellW)
        : factor;
    STQuad smallQuad = quad;
    double minX = quad.p[0].x, maxX = quad.p[0].x;
    double minY = quad.p[0].y, maxY = quad.p[0].y;
    for (int i = 0; i < 4; i++) {
        smallQuad.p[i].x = quad.p[i].x * actual;
        smallQuad.p[i].y = quad.p[i].y * actual;
        minX = MIN(minX, quad.p[i].x); maxX = MAX(maxX, quad.p[i].x);
        minY = MIN(minY, quad.p[i].y); maxY = MAX(maxY, quad.p[i].y);
    }
    // 截图缩到 quad 框内：STComposite 的 scale=max(shotW/qw,shotH/qh)
    // 下限 1，截图大于 quad 会把输出再放大回全尺寸。
    UIImage *smallShot = STEditorDownscaleImage(
        image, MAX(1.0, (maxX - minX) * actual),
        MAX(1.0, (maxY - minY) * actual));
    UIImage *output = region
        ? STCompositeRegion(smallShot, smallShell, smallQuad)
        : STComposite(smallShot, smallShell, smallQuad);
    if (output) return output;
    output = STEditorApplyFrame(selection, image, region);
    return STEditorDownscaleImage(output, maxWidth, 0);
}

// 水印加载内部是无锁全局缓存：编辑器侧（预热/套壳）串行化调用，避免并发竞态。
static UIImage *STEditorWatermarkImage(void) {
    NSLock *lock = STEditorShellCacheLock();
    [lock lock];
    UIImage *image = STWatermarkLoadImage();
    [lock unlock];
    return image;
}

void STEditorPrewarm(void) {
    static BOOL warming;
    NSLock *lock = STEditorShellCacheLock();
    [lock lock];
    if (warming) { [lock unlock]; return; } // 合并重复预热
    warming = YES;
    [lock unlock];
    // 图标缓存非线程安全，主线程异步预渲染编辑器工具图标（不阻塞调用方）。
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSString *name in @[@"mkMove", @"mkDoodle", @"mkArrow", @"mkMosaic", @"mkRect",
                                 @"mkHighlight", @"mkText", @"mkMagnifier", @"mkEditCrop",
                                 @"mkUndo", @"mkRedo", @"mkCopy"])
            (void)STIconNamedSized(name, kSTToolIconSize); // 与 refreshToolButtons 实际图标尺寸一致，预热才命中缓存
        // 选中态放大到 29pt 的样式工具图标一并预热，选中瞬间不现渲染大图。
        for (NSString *name in @[@"mkMove", @"mkDoodle", @"mkArrow", @"mkMosaic", @"mkRect",
                                 @"mkHighlight", @"mkText", @"mkMagnifier"])
            (void)STIconNamedSized(name, kSTToolSelectedIconSize);
        (void)STIconNamedSized(@"editorFrame", 15.0);
        (void)STIconNamedSized(@"editorCheck", 15.0);
        (void)STIconNamedSized(@"mkSave", 15.0);
        (void)STIconNamedSized(@"mkCancel", 15.0);
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            STActiveFrame *selection = [STActiveFrame openWithError:NULL];
            if (selection) {
                UIImage *shell = nil;
                STQuad quad;
                (void)STEditorCachedShell(selection, &shell, &quad);
            } else {
                // 无已选素材时套壳会回退内置壳，预热它即可；不改动选择文件。
                UIImage *shell = nil;
                STQuad quad;
                if (STBuiltinFrameShell(&shell, &quad) && shell)
                    if ([shell respondsToSelector:@selector(prepareForDisplay)]) (void)[shell performSelector:@selector(prepareForDisplay)];
            }
            // 合成管线预跑小图：CIContext/CIPerspectiveTransform 首次创建与
            // 着色器编译提前在后台完成，点套壳时只剩真图合成。
            {
                UIGraphicsImageRenderer *warmRenderer =
                    [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)];
                UIImage *warm = [warmRenderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                    [UIColor.grayColor setFill];
                    UIRectFill(CGRectMake(0, 0, 64, 64));
                }];
                UIImage *warmShell = nil; STQuad warmQuad;
                if (selection && STEditorCachedShell(selection, &warmShell, &warmQuad))
                    (void)STComposite(warm, warmShell, warmQuad);
                else if (STBuiltinFrameShell(&warmShell, &warmQuad) && warmShell)
                    (void)STComposite(warm, warmShell, warmQuad);
            }
            if (STWatermarkShotEnabled() && STWatermarkFrameEnabled() && STWatermarkReady()) {
                UIImage *watermark = STEditorWatermarkImage(); // 内部按路径+mtime 缓存
                if (watermark && [watermark respondsToSelector:@selector(prepareForDisplay)]) (void)[watermark performSelector:@selector(prepareForDisplay)];
            }
            NSLock *doneLock = STEditorShellCacheLock();
            [doneLock lock];
            warming = NO;
            [doneLock unlock];
        }
    });
}

static UIImage *STEditorLoadFullImage(NSString *path, UIImage *fallback) {
    UIImage *image = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
    return image.CGImage ? image : fallback;
}

// ---------------------------------------------------------------- palette & geometry
// Tool identifiers follow StayShot Edit 1.6.1's markup editor:
// arrow / doodle / mosaic / rectangle / highlight, plus undo / copy actions.
typedef NS_ENUM(NSInteger, STTool) {
    STToolArrow = 0,
    STToolDoodle = 1,
    STToolMosaic = 2,
    STToolRectangle = 3,
    STToolHighlight = 4,
    STToolText = 5,
    STToolMagnifier = 6,
    STToolUndo = 7,
    STToolRedo = 8,
    STToolCopy = 9,
    STToolCrop = 10,
    STToolMove = 11
};

static inline BOOL STToolIsStyleTool(STTool tool) {
    return tool >= STToolArrow && tool <= STToolMagnifier;
}

typedef NS_ENUM(NSInteger, STAnnotationKind) {
    STAnnotationKindArrow = 0,
    STAnnotationKindBrush = 1,
    STAnnotationKindShape = 2,
    STAnnotationKindMosaic = 3,
    STAnnotationKindRectangle = 4,
    STAnnotationKindHighlight = 5,
    STAnnotationKindText = 6,
    STAnnotationKindMagnifier = 7
};

typedef NS_ENUM(NSInteger, STShapeKind) {
    STShapeKindLine = 0,
    STShapeKindRectangle = 1,
    STShapeKindEllipse = 2
};

static UIColor *STEditorColorHex(uint32_t hex, CGFloat alpha) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0 alpha:alpha];
}

// 可选中站起的工具：样式工具 + 移动（移动无样式面板，但选中态/底砖/让位
// 与样式工具完全一致）。
static inline BOOL STToolIsSelectableTool(STTool tool) {
    return STToolIsStyleTool(tool) || tool == STToolMove;
}

// 每工具专属主色：底砖=主色 16% 半透明、字形=主色双调（与设置页同风格），
// 不再统一灰底灰图。选中底砖加深到 34% 并描主色边，图标颜色不变。
static UIColor *STToolAccentColor(NSInteger code) {
    switch (code) {
        case STToolArrow:     return [UIColor colorWithRed:0.77 green:0.0 blue:0.0 alpha:1.0]; // 深红 #C40000，底砖16%半透明呈浅红
        case STToolDoodle:    return UIColor.systemOrangeColor;
        case STToolMosaic:    return UIColor.systemPurpleColor;
        case STToolRectangle: return UIColor.systemBlueColor;
        case STToolHighlight: return [UIColor colorWithRed:0.92 green:0.65 blue:0.0 alpha:1.0];
        case STToolText:      return [UIColor colorWithRed:0.0 green:0.62 blue:0.62 alpha:1.0];
        case STToolMagnifier: return UIColor.systemIndigoColor;
        case STToolCrop:      return UIColor.systemGreenColor;
        case STToolMove:      return [UIColor colorWithRed:0.90 green:0.30 blue:0.55 alpha:1.0]; // 粉色，与其他工具区分
        case STToolCopy:      return [UIColor colorWithRed:0.15 green:0.62 blue:0.95 alpha:1.0];
        case STToolUndo:
        case STToolRedo:      return [UIColor colorWithRed:0.42 green:0.50 blue:0.62 alpha:1.0];
        default:              return UIColor.systemBlueColor;
    }
}

// StayShot palette: cyan, lime, amber, black, accent red (last two reconstructed).
__attribute__((unused)) static UIColor *STEditorPaletteColor(NSInteger index) {
    static NSArray<NSNumber *> *colors;
    if (!colors) colors = @[@0x0AC7F2, @0xA3FF00, @0xFFC20A, @0x000000, @0xFA5151];
    NSInteger i = MAX(0, MIN((NSInteger)colors.count - 1, index));
    return STEditorColorHex(colors[(NSUInteger)i].unsignedIntValue, 1.0);
}

static UIColor *STEditorAccentColor(void) { return STEditorColorHex(0xFA5151, 1.0); }

__attribute__((unused)) static CGFloat STEditorThicknessScale(NSInteger index) {
    static const CGFloat scales[3] = {0.7, 1.0, 1.35};
    return scales[(NSUInteger)MAX(0, MIN(2, index))];
}

static CGFloat STEditorBaseLineWidth(STTool tool) {
    switch (tool) {
        case STToolArrow: return 2.8;
        case STToolDoodle: return 3.4;
        case STToolRectangle: return 2.6;
        default: return 3.0;
    }
}

static CGFloat STEditorBaseFontSize(STTool tool) {
    (void)tool;
    return 21.0;
}

static inline CGPoint STPointToCanvas(CGPoint normalized, CGSize size) {
    return CGPointMake(normalized.x * size.width, normalized.y * size.height);
}

static inline CGPoint STPointToNormalized(CGPoint point, CGSize size) {
    if (size.width <= 0 || size.height <= 0) return CGPointZero;
    return CGPointMake(point.x / size.width, point.y / size.height);
}

static CGRect STRectToCanvas(CGRect rect, CGSize size) {
    rect = CGRectStandardize(rect);
    return CGRectMake(rect.origin.x * size.width, rect.origin.y * size.height,
                      rect.size.width * size.width, rect.size.height * size.height);
}

static CGRect STRectToNormalized(CGRect rect, CGSize size) {
    rect = CGRectStandardize(rect);
    if (size.width <= 0 || size.height <= 0) return CGRectZero;
    return CGRectMake(rect.origin.x / size.width, rect.origin.y / size.height,
                      rect.size.width / size.width, rect.size.height / size.height);
}

static inline CGFloat STNormalizedWidthForTool(STTool tool, CGFloat thicknessScale, CGSize canvas) {
    CGFloat minSide = MAX(1.0, MIN(canvas.width, canvas.height));
    return STEditorBaseLineWidth(tool) * thicknessScale / minSide;
}

static inline CGFloat STCanvasLineWidth(CGFloat normalizedWidth, CGSize size) {
    return MAX(1.0, normalizedWidth * MIN(size.width, size.height));
}

// Average-color sampler used for mosaic cells (StayShot samples the source image per cell).
@interface STEditorImageSampler : NSObject
- (instancetype)initWithImage:(UIImage *)image;
- (UIColor *)averageColorInNormalizedRect:(CGRect)normalizedRect;
@end

@implementation STEditorImageSampler {
    uint8_t *_pixelData;
    size_t _pixelWidth, _pixelHeight, _bytesPerRow;
}

- (instancetype)initWithImage:(UIImage *)image {
    if ((self = [super init])) {
        CGImageRef cg = image.CGImage;
        if (!cg) return self;
        // 降采样：取色只需平均值，不再为整张全尺寸图分配 w*h*4 裸像素缓冲（1290x2796 约 14.4MB）。
        size_t srcW = CGImageGetWidth(cg), srcH = CGImageGetHeight(cg);
        if (!srcW || !srcH) return self;
        const size_t kSTSamplerMaxSide = 512;
        double factor = MIN(1.0, (double)kSTSamplerMaxSide / (double)MAX(srcW, srcH));
        _pixelWidth = MAX((size_t)1, (size_t)lround(srcW * factor));
        _pixelHeight = MAX((size_t)1, (size_t)lround(srcH * factor));
        _bytesPerRow = _pixelWidth * 4;
        if (!_pixelWidth || !_pixelHeight) return self;
        _pixelData = calloc(_pixelHeight, _bytesPerRow);
        if (!_pixelData) { _pixelWidth = _pixelHeight = _bytesPerRow = 0; return self; }
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(_pixelData, _pixelWidth, _pixelHeight, 8, _bytesPerRow, cs,
                                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (context) {
            CGContextTranslateCTM(context, 0, _pixelHeight);
            CGContextScaleCTM(context, 1, -1);
            CGContextDrawImage(context, CGRectMake(0, 0, _pixelWidth, _pixelHeight), cg);
            CGContextRelease(context);
        } else {
            free(_pixelData);
            _pixelData = NULL;
            _pixelWidth = _pixelHeight = _bytesPerRow = 0;
        }
    }
    return self;
}

- (void)dealloc {
    if (_pixelData) free(_pixelData);
}

- (UIColor *)averageColorInNormalizedRect:(CGRect)normalizedRect {
    if (!_pixelData || !_pixelWidth || !_pixelHeight) return nil;
    CGRect r = CGRectIntersection(CGRectStandardize(normalizedRect), CGRectMake(0, 0, 1, 1));
    if (CGRectIsEmpty(r)) return nil;
    size_t x0 = (size_t)floor(CGRectGetMinX(r) * _pixelWidth);
    size_t y0 = (size_t)floor(CGRectGetMinY(r) * _pixelHeight);
    size_t x1 = (size_t)ceil(CGRectGetMaxX(r) * _pixelWidth);
    size_t y1 = (size_t)ceil(CGRectGetMaxY(r) * _pixelHeight);
    x0 = MIN(x0, _pixelWidth - 1);
    y0 = MIN(y0, _pixelHeight - 1);
    x1 = MAX(x0 + 1, MIN(x1, _pixelWidth));
    y1 = MAX(y0 + 1, MIN(y1, _pixelHeight));
    size_t step = MAX((size_t)1, (size_t)sqrt((double)((x1 - x0) * (y1 - y0)) / 256.0));
    uint64_t rr = 0, gg = 0, bb = 0, aa = 0, count = 0;
    for (size_t y = y0; y < y1; y += step) {
        for (size_t x = x0; x < x1; x += step) {
            uint8_t *p = _pixelData + y * _bytesPerRow + x * 4;
            rr += p[0]; gg += p[1]; bb += p[2]; aa += p[3];
            count++;
        }
    }
    if (!count) return nil;
    CGFloat a = (CGFloat)aa / (255.0 * count);
    if (a <= 0.001) return UIColor.clearColor;
    CGFloat scale = 1.0 / a;
    return [UIColor colorWithRed:MIN(1.0, (CGFloat)rr / (255.0 * count) * scale)
                           green:MIN(1.0, (CGFloat)gg / (255.0 * count) * scale)
                            blue:MIN(1.0, (CGFloat)bb / (255.0 * count) * scale)
                           alpha:a];
}

@end

// ---------------------------------------------------------------- annotation model
@interface STEditorAnnotation : NSObject <NSCopying>
@property(nonatomic) STAnnotationKind kind;
@property(nonatomic) STShapeKind shapeKind;
@property(nonatomic,strong) UIColor *color;
@property(nonatomic) CGFloat lineWidth; // normalized by min(canvas side)
@property(nonatomic) CGFloat thicknessScale;
@property(nonatomic) CGPoint start; // normalized
@property(nonatomic) CGPoint end;   // normalized
@property(nonatomic) CGRect rect;   // normalized, standardized
@property(nonatomic,strong) NSMutableArray<NSValue *> *points; // normalized CGPoint
@property(nonatomic,strong) NSMutableArray<NSValue *> *cellRects; // normalized CGRect
@property(nonatomic,strong) NSMutableArray<UIColor *> *cellColors;
@property(nonatomic) NSInteger sequenceNumber;
@property(nonatomic,copy) NSString *text;
@property(nonatomic) CGFloat strength; // highlight darkness alpha / magnifier zoom (B 相对 A 的放大倍数)
@property(nonatomic) CGFloat radius; // magnifier: A 区宽度 pt（创建时）；rect=A 区，end=B 区中心（均归一化）
@property(nonatomic) CGFloat cornerRadius; // highlight corner radius, normalized
// 预览缓存（不进保存/复制渲染）：放大镜 B 区小图、涂鸦点集包围盒。
@property(nonatomic,strong) UIImage *magnifierPreviewCache;
@property(nonatomic,copy) NSString *magnifierPreviewCacheKey;
@property(nonatomic) CGRect pointsBoundsCache;
@property(nonatomic) NSInteger pointsBoundsCacheCount;
@end

@implementation STEditorAnnotation
- (instancetype)init {
    if ((self = [super init])) {
        _color = UIColor.systemBlueColor;
        _points = [NSMutableArray array];
        _cellRects = [NSMutableArray array];
        _cellColors = [NSMutableArray array];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    STEditorAnnotation *copy = [[[self class] allocWithZone:zone] init];
    copy.kind = self.kind;
    copy.shapeKind = self.shapeKind;
    copy.color = self.color;
    copy.lineWidth = self.lineWidth;
    copy.thicknessScale = self.thicknessScale;
    copy.start = self.start;
    copy.end = self.end;
    copy.rect = self.rect;
    copy.points = [self.points mutableCopy];
    copy.cellRects = [self.cellRects mutableCopy];
    copy.cellColors = [self.cellColors mutableCopy];
    copy.sequenceNumber = self.sequenceNumber;
    copy.text = self.text;
    copy.strength = self.strength;
    copy.radius = self.radius;
    copy.cornerRadius = self.cornerRadius;
    copy.magnifierPreviewCache = self.magnifierPreviewCache;
    copy.magnifierPreviewCacheKey = self.magnifierPreviewCacheKey;
    copy.pointsBoundsCache = self.pointsBoundsCache;
    copy.pointsBoundsCacheCount = self.pointsBoundsCacheCount;
    return copy;
}
@end

static NSArray<STEditorAnnotation *> *STCopyAnnotations(NSArray<STEditorAnnotation *> *annotations) {
    NSMutableArray *copy = [NSMutableArray arrayWithCapacity:annotations.count];
    for (STEditorAnnotation *annotation in annotations) [copy addObject:[annotation copy]];
    return [copy copy];
}

static BOOL STAnnotationIsEditable(STEditorAnnotation *annotation) {
    return annotation.kind == STAnnotationKindArrow ||
           annotation.kind == STAnnotationKindRectangle ||
           annotation.kind == STAnnotationKindHighlight ||
           annotation.kind == STAnnotationKindMosaic ||
           annotation.kind == STAnnotationKindMagnifier ||
           annotation.kind == STAnnotationKindText;
}

static CGFloat STHighlightAlphaForAnnotations(NSArray<STEditorAnnotation *> *annotations) {
    CGFloat alpha = 0.0;
    for (STEditorAnnotation *annotation in annotations) {
        if (annotation.kind == STAnnotationKindHighlight) alpha = MAX(alpha, annotation.strength);
    }
    return alpha > 0.01 ? alpha : 0.55;
}

// 高亮口径与截图工具编辑界面一致（主人定）：面纱是叠加效果，不重绘
// 原图；打码是图像内容层，跟底图一样受面纱压暗（洞外盖同浓度黑、
// 洞内不盖，逐洞 EOClip 排除，多洞并集仍透亮），箭头/文字/方框/
// 涂鸦是批注层在面纱之上不压暗，放大镜整件不受高亮影响、B 区恒亮。
// SourceAtop 只压已有像素、保留 alpha，透明区不留半透明黑变灰。

// 高亮面纱跟套壳几何走（主人定，同截图工具）：cfg 跟 cfg quad、
// 长截图素材跟 manifest screen、自适应跟自适应 quad，灰层只落在
// 原图内容四边形内、跟着斜壳斜，只压原图不压壳/背景。quad 为
// 输出图归一化四角 tl tr br bl；nil = 没套壳，整幅面纱不变。
// 内容合成四边外扩 2px 盖缝（Duo 白边）：面纱裁剪同步外扩 2，
// 否则外扩环不压暗、壳边一圈白边。外扩只进壳边框底下，壳色调
// 公式/开口蒙版保证壳本体不灰。
static CGRect STHighlightVeilBoundsNormalized(
        NSArray<NSNumber *> *quadNormalized, CGSize size) {
    if (quadNormalized.count < 8) return CGRectMake(0, 0, 1, 1);
    double minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
    for (int i = 0; i < 4; i++) {
        double x = quadNormalized[2 * i].doubleValue;
        double y = quadNormalized[2 * i + 1].doubleValue;
        if (!isfinite(x) || !isfinite(y)) return CGRectMake(0, 0, 1, 1);
        minX = MIN(minX, x); maxX = MAX(maxX, x);
        minY = MIN(minY, y); maxY = MAX(maxY, y);
    }
    double ex = size.width > 0 ? 2.0 / size.width : 0;
    double ey = size.height > 0 ? 2.0 / size.height : 0;
    return CGRectMake(minX - ex, minY - ey,
                      (maxX - minX) + ex * 2, (maxY - minY) + ey * 2);
}
static BOOL STHighlightVeilPointInside(
        NSArray<NSNumber *> *quadNormalized, CGSize size,
        double nx, double ny) {
    CGRect b = STHighlightVeilBoundsNormalized(quadNormalized, size);
    return nx >= CGRectGetMinX(b) && nx <= CGRectGetMaxX(b) &&
           ny >= CGRectGetMinY(b) && ny <= CGRectGetMaxY(b);
}
static UIBezierPath *STHighlightVeilGeometryPath(
        NSArray<NSNumber *> *quadNormalized, CGSize size) {
    if (quadNormalized.count < 8 || size.width <= 0 || size.height <= 0)
        return nil;
    double cx = 0, cy = 0;
    for (int i = 0; i < 4; i++) {
        cx += quadNormalized[2 * i].doubleValue / 4.0;
        cy += quadNormalized[2 * i + 1].doubleValue / 4.0;
    }
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (int i = 0; i < 4; i++) {
        double x = quadNormalized[2 * i].doubleValue;
        double y = quadNormalized[2 * i + 1].doubleValue;
        if (!isfinite(x) || !isfinite(y)) return nil;
        CGPoint pt = CGPointMake(x * size.width + (x >= cx ? 2.0 : -2.0),
                                 y * size.height + (y >= cy ? 2.0 : -2.0));
        if (i == 0) [path moveToPoint:pt]; else [path addLineToPoint:pt];
    }
    [path closePath];
    return path;
}
// 开口蒙版：面纱只落在屏幕开口内原图上。quad 多边形/包围矩形
// 单独裁剪不够——manifest 矩形角、cfg 斜壳矩形角探出开口会压
// 壳身/背景，Duo 展开左半壳身在包围矩形外/几何拿不到时整幅
// 面纱更会压左半。蒙版 = quad 包围区（外扩 2）内且壳 alpha<250
//（开口/半透壳边，内容可见处）；壳身不透明处（Duo 左半、岛、
// 斜壳角外壳身）恒 0。quad 为 nil 时只靠壳 alpha 把关，绝不
// 整幅压。长边封顶 2048 与色调图同口径，裁剪时拉伸对齐。
static UIImage *STHighlightVeilMaskImage(UIImage *shell,
        NSArray<NSNumber *> *quadNormalized, CGSize size) {
    if (!shell.CGImage || size.width < 1 || size.height < 1) return nil;
    CGFloat factor = MIN(1.0, 2048.0 / MAX(size.width, size.height));
    size_t w = MAX(1, (size_t)llround(size.width * factor));
    size_t h = MAX(1, (size_t)llround(size.height * factor));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        NULL, w, h, 8, w * 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextTranslateCTM(ctx, 0, (CGFloat)h);
    CGContextScaleCTM(ctx, 1, -1);
    CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h),
                       shell.CGImage);
    uint8_t *px = CGBitmapContextGetData(ctx);
    if (!px) { CGContextRelease(ctx); return nil; }
    for (size_t row = 0; row < h; row++) {
        double ny = ((double)row + 0.5) / (double)h;
        for (size_t col = 0; col < w; col++) {
            double nx = ((double)col + 0.5) / (double)w;
            size_t i = row * w + col;
            BOOL inside = STHighlightVeilPointInside(
                quadNormalized, size, nx, ny);
            uint8_t a = (inside && px[i * 4 + 3] < 250) ? 255 : 0;
            px[i * 4] = a; px[i * 4 + 1] = a; px[i * 4 + 2] = a;
            px[i * 4 + 3] = a;
        }
    }
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cg) return nil;
    UIImage *mask = [UIImage imageWithCGImage:cg scale:1.0
                                  orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return mask;
}
static void STClipToHighlightVeilGeometry(
        CGContextRef ctx, NSArray<NSNumber *> *quadNormalized, CGSize size,
        UIImage *veilMask) {
    if (veilMask.CGImage) {
        CGContextClipToMask(ctx, CGRectMake(0, 0, size.width, size.height),
                            veilMask.CGImage);
        return;
    }
    UIBezierPath *path = STHighlightVeilGeometryPath(quadNormalized, size);
    if (!path) return;
    CGContextAddPath(ctx, path.CGPath);
    CGContextClip(ctx);
}

static void STDrawHighlightVeilOverImageRect(CGContextRef ctx, CGRect rect,
                                             NSArray<STEditorAnnotation *> *highlights,
                                             CGSize size, CGRect clipRect,
                                             NSArray<NSNumber *> *quadNormalized,
                                             UIImage *veilMask) {
    if (!ctx || !highlights.count || CGRectIsEmpty(rect)) return;
    CGRect target = CGRectIsNull(clipRect) ? rect
                                            : CGRectIntersection(rect, clipRect);
    if (CGRectIsEmpty(target)) return;
    CGFloat minSide = MIN(size.width, size.height);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, target);
    STClipToHighlightVeilGeometry(ctx, quadNormalized, size, veilMask);
    for (STEditorAnnotation *highlight in highlights) {
        CGRect hole = CGRectIntersection(STRectToCanvas(highlight.rect, size),
                                         CGRectMake(0, 0, size.width, size.height));
        if (CGRectIsEmpty(hole) || !CGRectIntersectsRect(hole, target)) continue;
        CGFloat radius = MIN(highlight.cornerRadius * minSide,
                             MIN(hole.size.width, hole.size.height) / 2.0);
        CGContextAddRect(ctx, CGRectMake(0, 0, size.width, size.height));
        if (radius > 0.5) {
            UIBezierPath *holePath = [UIBezierPath bezierPathWithRoundedRect:hole
                                                                cornerRadius:radius];
            CGContextAddPath(ctx, holePath.CGPath);
        } else {
            CGContextAddRect(ctx, hole);
        }
        CGContextEOClip(ctx); // 保留洞外、排除洞内；逐洞叠加即多洞并集
    }
    CGContextSetBlendMode(ctx, kCGBlendModeSourceAtop);
    CGContextSetFillColorWithColor(ctx,
        [UIColor colorWithWhite:0 alpha:STHighlightAlphaForAnnotations(highlights)].CGColor);
    CGContextFillRect(ctx, target);
    CGContextRestoreGState(ctx);
}

// 套壳后底图是带壳合成图 C = 壳 S（预乘）+ (1-壳alpha)·原图。
// 高亮只压原图、不压壳本体（含半透明壳面/岛/边框），洞外目标是
// S + (1-壳alpha)(1-浓度)·原图 = (1-浓度)·C + 浓度·S。普通黑面纱
// 只能得到 (1-浓度)·C，壳跟着灰。改画「壳色调图」：RGB 取壳预乘
// 色 S、alpha 恒满，以面纱浓度 SourceAtop 绘制；atop 保留底图
// alpha，壳外透明区仍透明。注意 atop 结果 = 浓度·色调RGB·底图alpha
// + (1-浓度)·C，只在底图不透明时等于目标式；斜壳半透明阴影/边缘
// 处底图 alpha<1，不修正阴影会被额外压暗、像旧壳高亮阴影残留。
// 故色调 RGB 预除以底图 alpha（S/底图alpha，底图 alpha>=壳 alpha
// 保证不溢出），atop 后恰为浓度·S+(1-浓度)·C，阴影本体不压暗。
// 呈现层独立图层 atop 不
// 到下面的底图，故面纱层自己画底图再 atop（STHighlightVeilView），
// 与保存渲染同一公式。canvasSize 是底图画布尺寸，band 是要生成的
// 横带（呈现层整幅缓存一张、保存渲染分带生成免全图中间位图）。
static UIImage *STHighlightShellTintImage(UIImage *shell, UIImage *base,
                                          CGSize canvasSize, CGRect band,
                                          NSArray<NSNumber *> *quadNormalized) {
    if (!shell.CGImage || canvasSize.width < 1.0 || canvasSize.height < 1.0 ||
        band.size.width < 1.0 || band.size.height < 1.0)
        return nil;
    size_t w = (size_t)llround(band.size.width);
    size_t h = (size_t)llround(band.size.height);
    if (!w || !h) return nil;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        NULL, w, h, 8, w * 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    UIImage *upShell = shell;
    if (shell.imageOrientation != UIImageOrientationUp) {
        UIGraphicsImageRendererFormat *fmt =
            [UIGraphicsImageRendererFormat defaultFormat];
        fmt.scale = 1; fmt.opaque = NO;
        fmt.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc]
            initWithSize:shell.size format:fmt];
        upShell = [renderer imageWithActions:
            ^(UIGraphicsImageRendererContext *rctx) {
                (void)rctx;
                [shell drawInRect:CGRectMake(0, 0, shell.size.width,
                                             shell.size.height)];
            }] ?: shell;
    }
    // 裸 bitmap context 原点左下：显式翻转 CTM 后 CGContextDrawImage，
    // 数据行序恒自上而下、band 切片精确（与截图工具同式）。
    CGContextTranslateCTM(ctx, 0, (CGFloat)h);
    CGContextScaleCTM(ctx, 1, -1);
    CGContextDrawImage(ctx, CGRectMake(-band.origin.x,
                                       band.size.height + band.origin.y -
                                           canvasSize.height,
                                       canvasSize.width, canvasSize.height),
                       upShell.CGImage);
    uint8_t *px = CGBitmapContextGetData(ctx);
    if (!px) { CGContextRelease(ctx); return nil; }
    // 底图 alpha 图：同 band 切片，只读 alpha 通道修正色调 RGB。
    // 拿不到底图时退回旧口径（底图不透明处仍 exact）。
    uint8_t *basePx = NULL;
    CGContextRef baseCtx = NULL;
    if (base.CGImage) {
        UIImage *upBase = base;
        if (base.imageOrientation != UIImageOrientationUp) {
            UIGraphicsImageRendererFormat *fmt =
                [UIGraphicsImageRendererFormat defaultFormat];
            fmt.scale = 1; fmt.opaque = NO;
            fmt.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc]
                initWithSize:base.size format:fmt];
            upBase = [renderer imageWithActions:
                ^(UIGraphicsImageRendererContext *rctx) {
                    (void)rctx;
                    [base drawInRect:CGRectMake(0, 0, base.size.width,
                                                base.size.height)];
                }] ?: base;
        }
        CGColorSpaceRef baseSpace = CGColorSpaceCreateDeviceRGB();
        baseCtx = CGBitmapContextCreate(
            NULL, w, h, 8, w * 4, baseSpace,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(baseSpace);
        if (baseCtx) {
            CGContextTranslateCTM(baseCtx, 0, (CGFloat)h);
            CGContextScaleCTM(baseCtx, 1, -1);
            CGContextDrawImage(baseCtx, CGRectMake(-band.origin.x,
                                       band.size.height + band.origin.y -
                                           canvasSize.height,
                                       canvasSize.width, canvasSize.height),
                               upBase.CGImage);
            basePx = CGBitmapContextGetData(baseCtx);
        }
    }
    for (size_t i = 0; i < w * h; i++) {
        uint8_t shellAlpha = px[i * 4 + 3];
        if (basePx) {
            double dstAlpha = basePx[i * 4 + 3] / 255.0;
            if (dstAlpha > 0.003) {
                for (int c = 0; c < 3; c++) {
                    double v = px[i * 4 + c] / dstAlpha;
                    px[i * 4 + c] = (uint8_t)MIN(255.0, lround(v));
                }
            }
        }
        // alpha = 开口蒙版：quad 包围区（外扩 2 盖白边）内且壳
        // 非不透明才满，Duo 左半壳身/斜壳矩形角外壳身恒 0，
        // 色调图本身就不往壳身/背景落。quad 为 nil 只靠壳 alpha。
        double nx = (band.origin.x + (double)(i % w) + 0.5) /
                    MAX(1.0, canvasSize.width);
        double ny = (band.origin.y + (double)(i / w) + 0.5) /
                    MAX(1.0, canvasSize.height);
        BOOL inOpening = shellAlpha < 250 &&
            STHighlightVeilPointInside(quadNormalized, canvasSize, nx, ny);
        if (!inOpening) { px[i * 4] = 0; px[i * 4 + 1] = 0; px[i * 4 + 2] = 0; }
        px[i * 4 + 3] = inOpening ? 255 : 0;
    }
    if (baseCtx) CGContextRelease(baseCtx);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cg) return nil;
    UIImage *tint = [UIImage imageWithCGImage:cg scale:1.0
                                  orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return tint;
}

// 保存/复制渲染：壳色调图分横带以面纱浓度盖底图。一带都没画成才
// 返回 NO 让调用方退回黑面纱；画了一部分后失败也继续其余带，绝不
// 再叠黑面纱双重压暗。
static BOOL STDrawHighlightShellTint(CGContextRef ctx, UIImage *shell,
                                     UIImage *base, CGSize size,
                                     CGFloat veilAlpha,
                                     NSArray<NSNumber *> *quadNormalized) {
    if (!ctx || !shell.CGImage || size.width < 1.0 || size.height < 1.0)
        return NO;
    BOOL drewAny = NO;
    const CGFloat bandH = 512.0;
    for (CGFloat y = 0.0; y < size.height; y += bandH) {
        CGRect band = CGRectMake(0.0, y, size.width,
                                 MIN(bandH, size.height - y));
        UIImage *tint = STHighlightShellTintImage(shell, base, size, band, quadNormalized);
        if (!tint) continue;
        UIGraphicsPushContext(ctx);
        [tint drawInRect:band blendMode:kCGBlendModeSourceAtop alpha:veilAlpha];
        UIGraphicsPopContext();
        drewAny = YES;
    }
    return drewAny;
}

// ---------------------------------------------------------------- shape recognition
// Returns -1 when the stroke should remain freehand; 0/1/2 for line/rect/ellipse.
static NSInteger STRecognizeShape(NSArray<NSValue *> *normalizedPoints, CGSize size,
                                  CGPoint *outStart, CGPoint *outEnd, CGRect *outRect) {
    if (normalizedPoints.count < 3 || size.width <= 0 || size.height <= 0) return -1;
    CGPoint first = STPointToCanvas(normalizedPoints.firstObject.CGPointValue, size);
    CGPoint last = STPointToCanvas(normalizedPoints.lastObject.CGPointValue, size);
    CGFloat minX = first.x, maxX = first.x, minY = first.y, maxY = first.y;
    for (NSValue *value in normalizedPoints) {
        CGPoint p = STPointToCanvas(value.CGPointValue, size);
        minX = MIN(minX, p.x); maxX = MAX(maxX, p.x);
        minY = MIN(minY, p.y); maxY = MAX(maxY, p.y);
    }
    CGFloat boxW = maxX - minX, boxH = maxY - minY;
    CGFloat chord = hypot(last.x - first.x, last.y - first.y);

    // Straight line: all points close to the chord.
    if (chord >= 22.0) {
        CGFloat dx = last.x - first.x, dy = last.y - first.y;
        CGFloat maxDev = 0.0, totalDev = 0.0;
        for (NSValue *value in normalizedPoints) {
            CGPoint p = value.CGPointValue;
            p = STPointToCanvas(p, size);
            CGFloat dev = fabs(dy * p.x - dx * p.y + last.x * first.y - last.y * first.x) / MAX(chord, 1e-6);
            maxDev = MAX(maxDev, dev);
            totalDev += dev;
        }
        CGFloat maxLimit = MAX(7.0, chord * 0.085);
        CGFloat avgLimit = MAX(4.5, chord * 0.035);
        if (maxDev < maxLimit && totalDev / normalizedPoints.count < avgLimit) {
            *outStart = normalizedPoints.firstObject.CGPointValue;
            *outEnd = normalizedPoints.lastObject.CGPointValue;
            return STShapeKindLine;
        }
    }

    // Closed loops only.
    CGFloat diagonal = hypot(boxW, boxH);
    if (chord > MAX(26.0, diagonal * 0.30)) return -1;
    if (boxW < 22.0 || boxH < 22.0) return -1;

    CGFloat avgRect = 0.0, avgEllipse = 0.0;
    CGFloat cx = (minX + maxX) / 2.0, cy = (minY + maxY) / 2.0;
    CGFloat rx = MAX(1.0, boxW / 2.0), ry = MAX(1.0, boxH / 2.0);
    for (NSValue *value in normalizedPoints) {
        CGPoint p = STPointToCanvas(value.CGPointValue, size);
        CGFloat dxOut = MAX(MAX(minX - p.x, 0.0), p.x - maxX);
        CGFloat dyOut = MAX(MAX(minY - p.y, 0.0), p.y - maxY);
        CGFloat dRect;
        if (dxOut > 0.0 || dyOut > 0.0) {
            dRect = hypot(dxOut, dyOut);
        } else {
            dRect = MIN(MIN(p.x - minX, maxX - p.x), MIN(p.y - minY, maxY - p.y));
        }
        avgRect += dRect;
        CGFloat normalizedRadius = hypot((p.x - cx) / rx, (p.y - cy) / ry);
        avgEllipse += fabs(normalizedRadius - 1.0) * MIN(rx, ry);
    }
    avgRect /= normalizedPoints.count;
    avgEllipse /= normalizedPoints.count;
    CGFloat limit = MAX(9.0, MIN(boxW, boxH) * 0.17);
    BOOL rectOK = avgRect < limit;
    BOOL ellipseOK = avgEllipse < limit;
    if (!rectOK && !ellipseOK) return -1;
    *outRect = STRectToNormalized(CGRectMake(minX, minY, boxW, boxH), size);
    if (ellipseOK && (!rectOK || avgEllipse * 1.05 < avgRect)) return STShapeKindEllipse;
    return STShapeKindRectangle;
}

// ---------------------------------------------------------------- shared drawing
static void STDrawArrowNumber(CGContextRef ctx, STEditorAnnotation *annotation, CGSize size) {
    if (annotation.sequenceNumber <= 0) return;
    CGFloat minSide = MIN(size.width, size.height);
    CGPoint s = STPointToCanvas(annotation.start, size);
    CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
    CGFloat radius = MAX(w * 2.6, minSide * 0.023);
    CGPoint center = CGPointMake(MIN(MAX(s.x, radius + 1.0), size.width - radius - 1.0),
                                 MIN(MAX(s.y, radius + 1.0), size.height - radius - 1.0));
    CGRect circle = CGRectMake(center.x - radius, center.y - radius, radius * 2.0, radius * 2.0);
    CGContextSaveGState(ctx);
    CGContextSetFillColorWithColor(ctx, annotation.color.CGColor);
    CGContextFillEllipseInRect(ctx, circle);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1 alpha:0.92].CGColor);
    CGContextSetLineWidth(ctx, MAX(1.0, radius * 0.14));
    CGContextStrokeEllipseInRect(ctx, CGRectInset(circle, radius * 0.07, radius * 0.07));
    CGContextRestoreGState(ctx);

    NSString *text = [NSString stringWithFormat:@"%ld", (long)annotation.sequenceNumber];
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:radius * 1.28 weight:UIFontWeightBold];
    NSDictionary<NSAttributedStringKey, id> *attrs = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: UIColor.whiteColor
    };
    CGSize textSize = [text sizeWithAttributes:attrs];
    [text drawInRect:CGRectMake(center.x - textSize.width / 2.0,
                                center.y - textSize.height / 2.0,
                                textSize.width, textSize.height)
      withAttributes:attrs];
}


// 放大镜标注式：rect = A 区（归一化），end = B 区中心（归一化），
// strength = 放大倍数，B 尺寸 = A 尺寸 × 倍数（超画布时等比封顶）。
static CGSize STMagnifierBSize(CGRect aCanvas, CGFloat zoom, CGSize size) {
    CGFloat z = MAX(1.2, MIN(4.0, zoom > 0 ? zoom : 2.0));
    CGSize b = CGSizeMake(aCanvas.size.width * z, aCanvas.size.height * z);
    CGFloat cap = MIN(1.0, MIN(size.width * 0.92 / MAX(1.0, b.width),
                               size.height * 0.92 / MAX(1.0, b.height)));
    return CGSizeMake(MAX(24.0, b.width * cap), MAX(18.0, b.height * cap));
}
static CGPoint STMagnifierClampedBCenter(CGPoint center, CGSize bSize, CGSize size) {
    CGFloat hx = MIN(bSize.width / 2.0, size.width / 2.0);
    CGFloat hy = MIN(bSize.height / 2.0, size.height / 2.0);
    return CGPointMake(MIN(MAX(hx, center.x), MAX(hx, size.width - hx)),
                       MIN(MAX(hy, center.y), MAX(hy, size.height - hy)));
}
static CGPoint STMagnifierDefaultBCenter(CGRect aCanvas, CGSize bSize, CGSize size) {
    CGFloat cx = CGRectGetMidX(aCanvas);
    CGFloat aboveY = CGRectGetMinY(aCanvas) - 18.0 - bSize.height / 2.0;
    CGFloat cy = aboveY >= bSize.height / 2.0 + 4.0
        ? aboveY
        : CGRectGetMaxY(aCanvas) + 18.0 + bSize.height / 2.0;
    return STMagnifierClampedBCenter(CGPointMake(cx, cy), bSize, size);
}
static CGRect STMagnifierBRect(STEditorAnnotation *annotation, CGSize size) {
    CGRect a = STRectToCanvas(annotation.rect, size);
    CGSize bSize = STMagnifierBSize(a, annotation.strength, size);
    CGPoint center = (annotation.end.x == 0 && annotation.end.y == 0)
        ? STMagnifierDefaultBCenter(a, bSize, size)
        : STMagnifierClampedBCenter(STPointToCanvas(annotation.end, size), bSize, size);
    return CGRectMake(center.x - bSize.width / 2.0, center.y - bSize.height / 2.0,
                      bSize.width, bSize.height);
}

// 放大镜预览只裁 A 区小块并缓存成 B 区显示尺寸的小图：滚动/选中/滑杆
// 重绘直接贴缓存，不再每帧从全图裁剪缩放。A 区/底图/B 尺寸/倍率变化
// 才重算一次（仍只是小图）。保存/复制走 previewCache=NO 的全分辨率路径。
static UIImage *STMagnifierPreviewImage(STEditorAnnotation *annotation, UIImage *baseImage,
                                        CGRect bRect, CGFloat previewScale) {
    if (!annotation || !baseImage.CGImage) return nil;
    CGRect norm = CGRectStandardize(annotation.rect);
    CGFloat scale = MAX(1.0, MIN(4.0, previewScale > 0 ? previewScale : 2.0));
    // B 区像素封顶 1024 长边，长图放大镜预览不吃内存。
    CGFloat longest = MAX(bRect.size.width, bRect.size.height) * scale;
    if (longest > 1024.0) scale *= 1024.0 / longest;
    NSString *key = [NSString stringWithFormat:@"%p|%lux%lu|%.5f,%.5f,%.5f,%.5f|%.0fx%.0f|%.2f",
        baseImage, (unsigned long)CGImageGetWidth(baseImage.CGImage),
        (unsigned long)CGImageGetHeight(baseImage.CGImage),
        norm.origin.x, norm.origin.y, norm.size.width, norm.size.height,
        bRect.size.width, bRect.size.height, scale];
    @synchronized (annotation) {
        if (annotation.magnifierPreviewCache &&
            [annotation.magnifierPreviewCacheKey isEqualToString:key])
            return annotation.magnifierPreviewCache;
    }
    CGFloat pxW = (CGFloat)CGImageGetWidth(baseImage.CGImage);
    CGFloat pxH = (CGFloat)CGImageGetHeight(baseImage.CGImage);
    CGRect cropPx = CGRectIntegral(CGRectIntersection(
        CGRectMake(norm.origin.x * pxW, norm.origin.y * pxH,
                   norm.size.width * pxW, norm.size.height * pxH),
        CGRectMake(0, 0, pxW, pxH)));
    if (cropPx.size.width <= 1 || cropPx.size.height <= 1) return nil;
    CGImageRef cropped = CGImageCreateWithImageInRect(baseImage.CGImage, cropPx);
    if (!cropped) return nil;
    UIImage *crop = [UIImage imageWithCGImage:cropped scale:1
                                  orientation:baseImage.imageOrientation];
    CGImageRelease(cropped);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = scale;
    format.opaque = NO;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:bRect.size format:format];
    UIImage *small = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextSetInterpolationQuality(ctx.CGContext, kCGInterpolationHigh);
        [crop drawInRect:CGRectMake(0, 0, bRect.size.width, bRect.size.height)];
    }];
    if (small) {
        @synchronized (annotation) {
            annotation.magnifierPreviewCache = small;
            annotation.magnifierPreviewCacheKey = key;
        }
    }
    return small;
}

// clipRect 为当前瓦片/脏区（CGRectNull = 整图，保存渲染用）；
// 只画与 clipRect 相交的部分，长图不重绘整图。
static void STDrawAnnotation(CGContextRef ctx, STEditorAnnotation *annotation, CGSize size, STEditorImageSampler *sampler, UIImage *baseImage, CGRect clipRect, BOOL previewCache, CGFloat previewScale, NSArray<STEditorAnnotation *> *highlights, NSArray<NSNumber *> *quadNormalized, UIImage *veilMask) {
    if (!ctx || !annotation || size.width <= 0 || size.height <= 0) return;
    if (annotation.kind == STAnnotationKindHighlight) return; // veil handled by caller
    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    if (annotation.kind == STAnnotationKindArrow) {
        CGPoint s = STPointToCanvas(annotation.start, size);
        CGPoint e = STPointToCanvas(annotation.end, size);
        CGContextRestoreGState(ctx);
        CGFloat length = hypot(e.x - s.x, e.y - s.y);
        if (length < 1.0) return;
        CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
        CGFloat tailHalf = MAX(0.7, w * 0.28);
        CGFloat neckHalf = MAX(1.3, w * 0.92);
        CGFloat headHalf = MAX(4.0, w * 2.30);
        CGFloat headLen = MIN(length * 0.62, MAX(9.0, headHalf * 1.55));
        CGFloat ux = (e.x - s.x) / length, uy = (e.y - s.y) / length;
        CGPoint base = CGPointMake(e.x - ux * headLen, e.y - uy * headLen);
        CGPoint perp = CGPointMake(-uy, ux);

        // Tapered shaft (thin tail -> thicker neck) with a solid triangular head.
        CGContextSaveGState(ctx);
        CGContextSetFillColorWithColor(ctx, annotation.color.CGColor);
        CGContextSetStrokeColorWithColor(ctx, annotation.color.CGColor);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        CGContextSetLineWidth(ctx, MAX(1.0, w * 0.30));
        CGContextMoveToPoint(ctx, s.x + perp.x * tailHalf, s.y + perp.y * tailHalf);
        CGContextAddLineToPoint(ctx, base.x + perp.x * neckHalf, base.y + perp.y * neckHalf);
        CGContextAddLineToPoint(ctx, base.x + perp.x * headHalf, base.y + perp.y * headHalf);
        CGContextAddLineToPoint(ctx, e.x, e.y);
        CGContextAddLineToPoint(ctx, base.x - perp.x * headHalf, base.y - perp.y * headHalf);
        CGContextAddLineToPoint(ctx, base.x - perp.x * neckHalf, base.y - perp.y * neckHalf);
        CGContextAddLineToPoint(ctx, s.x - perp.x * tailHalf, s.y - perp.y * tailHalf);
        CGContextClosePath(ctx);
        CGContextDrawPath(ctx, kCGPathFillStroke);
        CGContextRestoreGState(ctx);
        STDrawArrowNumber(ctx, annotation, size);
        return;
    }

    if (annotation.kind == STAnnotationKindBrush) {
        CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
        CGContextSetStrokeColorWithColor(ctx, annotation.color.CGColor);
        CGContextSetFillColorWithColor(ctx, annotation.color.CGColor);
        CGContextSetLineWidth(ctx, w);
        if (annotation.points.count == 1) {
            CGPoint p = STPointToCanvas(annotation.points.firstObject.CGPointValue, size);
            CGContextFillEllipseInRect(ctx, CGRectMake(p.x - w / 2.0, p.y - w / 2.0, w, w));
        } else if (annotation.points.count > 1) {
            // 只描与当前瓦片相交的线段，长涂鸦不整条重描。
            CGRect clip = CGRectIsNull(clipRect) ? CGRectInfinite
                                                 : CGRectInset(clipRect, -w, -w);
            CGPoint prev = STPointToCanvas(annotation.points.firstObject.CGPointValue, size);
            BOOL penDown = NO;
            for (NSUInteger i = 1; i < annotation.points.count; i++) {
                CGPoint p = STPointToCanvas(annotation.points[i].CGPointValue, size);
                CGRect seg = CGRectMake(MIN(prev.x, p.x), MIN(prev.y, p.y),
                                        fabs(p.x - prev.x), fabs(p.y - prev.y));
                if (CGRectIntersectsRect(seg, clip)) {
                    if (!penDown) { CGContextMoveToPoint(ctx, prev.x, prev.y); penDown = YES; }
                    CGContextAddLineToPoint(ctx, p.x, p.y);
                } else {
                    penDown = NO;
                }
                prev = p;
            }
            CGContextStrokePath(ctx);
        }
        CGContextRestoreGState(ctx);
        return;
    }

    if (annotation.kind == STAnnotationKindShape) {
        CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
        CGContextSetStrokeColorWithColor(ctx, annotation.color.CGColor);
        CGContextSetLineWidth(ctx, w);
        if (annotation.shapeKind == STShapeKindLine) {
            CGPoint s = STPointToCanvas(annotation.start, size);
            CGPoint e = STPointToCanvas(annotation.end, size);
            CGContextMoveToPoint(ctx, s.x, s.y);
            CGContextAddLineToPoint(ctx, e.x, e.y);
            CGContextStrokePath(ctx);
        } else {
            CGRect rect = STRectToCanvas(annotation.rect, size);
            rect = CGRectInset(rect, w / 2.0, w / 2.0);
            if (rect.size.width <= 0 || rect.size.height <= 0) { CGContextRestoreGState(ctx); return; }
            if (annotation.shapeKind == STShapeKindEllipse) {
                CGContextStrokeEllipseInRect(ctx, rect);
            } else {
                CGContextStrokeRect(ctx, rect);
            }
        }
        CGContextRestoreGState(ctx);
        return;
    }

    if (annotation.kind == STAnnotationKindRectangle) {
        CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
        CGRect rect = STRectToCanvas(annotation.rect, size);
        rect = CGRectInset(rect, w / 2.0, w / 2.0);
        if (rect.size.width > 0 && rect.size.height > 0) {
            CGContextSetStrokeColorWithColor(ctx, annotation.color.CGColor);
            CGContextSetLineWidth(ctx, w);
            CGFloat minSide = MIN(size.width, size.height);
            // 圆角只按用户圆角设置（默认 10，滑杆 0-36），无自动变圆：
            // 仅几何上限钳到短边一半；圆角为 0 时直角+斜接，不被
            // 全局 Round lineJoin 把粗线框角磨圆。
            CGFloat radius = MIN(MAX(0.0, annotation.cornerRadius * minSide),
                                 MIN(rect.size.width, rect.size.height) / 2.0);
            CGContextSetLineJoin(ctx, radius > 0.5 ? kCGLineJoinRound
                                                   : kCGLineJoinMiter);
            UIBezierPath *path = radius > 0.5
                ? [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius]
                : [UIBezierPath bezierPathWithRect:rect];
            CGContextAddPath(ctx, path.CGPath);
            CGContextStrokePath(ctx);
        }
        CGContextRestoreGState(ctx);
        return;
    }

    if (annotation.kind == STAnnotationKindMosaic) {
        CGRect rectCanvas = CGRectIntersection(STRectToCanvas(annotation.rect, size), CGRectMake(0, 0, size.width, size.height));
        if (rectCanvas.size.width < 1 || rectCanvas.size.height < 1) { CGContextRestoreGState(ctx); return; }
        CGFloat cell = MAX(2.0, annotation.lineWidth * MIN(size.width, size.height));
        NSInteger cols = MAX(1, (NSInteger)ceil(rectCanvas.size.width / cell));
        NSInteger rows = MAX(1, (NSInteger)ceil(rectCanvas.size.height / cell));
        // 只采样/填充与当前瓦片相交的格子。
        NSInteger r0 = 0, r1 = rows, c0 = 0, c1 = cols;
        if (!CGRectIsNull(clipRect)) {
            CGRect inter = CGRectIntersection(rectCanvas, clipRect);
            if (CGRectIsEmpty(inter)) { CGContextRestoreGState(ctx); return; }
            c0 = MAX(0, (NSInteger)floor((CGRectGetMinX(inter) - CGRectGetMinX(rectCanvas)) / cell));
            c1 = MIN(cols, (NSInteger)ceil((CGRectGetMaxX(inter) - CGRectGetMinX(rectCanvas)) / cell));
            r0 = MAX(0, (NSInteger)floor((CGRectGetMinY(inter) - CGRectGetMinY(rectCanvas)) / cell));
            r1 = MIN(rows, (NSInteger)ceil((CGRectGetMaxY(inter) - CGRectGetMinY(rectCanvas)) / cell));
        }
        for (NSInteger r = r0; r < r1; r++) {
            for (NSInteger c = c0; c < c1; c++) {
                CGRect cellRect = CGRectIntersection(CGRectMake(CGRectGetMinX(rectCanvas) + c * cell,
                                                                CGRectGetMinY(rectCanvas) + r * cell,
                                                                cell, cell), rectCanvas);
                if (cellRect.size.width < 0.5 || cellRect.size.height < 0.5) continue;
                CGRect normalized = STRectToNormalized(cellRect, size);
                UIColor *color = [sampler averageColorInNormalizedRect:normalized] ?: [UIColor colorWithWhite:0.5 alpha:1];
                CGContextSetFillColorWithColor(ctx, color.CGColor);
                CGContextFillRect(ctx, CGRectIntegral(cellRect));
            }
        }
        // 打码跟底图一起受高亮压暗（叠图特效口径）；放大镜不补盖。
        STDrawHighlightVeilOverImageRect(ctx, rectCanvas, highlights, size,
                                         clipRect, quadNormalized, veilMask);
        CGContextRestoreGState(ctx);
        return;
    }

    if (annotation.kind == STAnnotationKindText) {
        NSString *text = annotation.text;
        if (!text.length) { CGContextRestoreGState(ctx); return; }
        CGFloat minSide = MIN(size.width, size.height);
        CGFloat fontSize = MAX(10.0, annotation.lineWidth * minSide);
        UIFont *font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
        NSShadow *shadow = [NSShadow new];
        shadow.shadowBlurRadius = MAX(2.0, fontSize * 0.09);
        shadow.shadowOffset = CGSizeMake(0, MAX(1.0, fontSize * 0.04));
        shadow.shadowColor = [UIColor colorWithWhite:0 alpha:0.42];
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.alignment = NSTextAlignmentCenter;
        paragraph.lineBreakMode = NSLineBreakByWordWrapping;
        NSDictionary<NSAttributedStringKey, id> *drawAttrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: annotation.color ?: UIColor.whiteColor,
            NSShadowAttributeName: shadow,
            NSParagraphStyleAttributeName: paragraph
        };
        // start 是文字中心；长文字按画布宽度自动换行。不再把 rect 钳进画布，
        // 否则中心拖到边缘时文字视觉上卡住（与 canvasRectForTextAnnotation 一致）。
        CGFloat maxTextWidth = MAX(40.0, size.width - 16.0);
        CGRect measured = [text boundingRectWithSize:CGSizeMake(maxTextWidth, CGFLOAT_MAX)
                                             options:NSStringDrawingUsesLineFragmentOrigin
                                          attributes:drawAttrs context:nil];
        CGPoint center = STPointToCanvas(annotation.start, size);
        CGRect textRect = CGRectMake(center.x - measured.size.width / 2.0,
                                     center.y - measured.size.height / 2.0,
                                     measured.size.width, measured.size.height);
        [text drawInRect:textRect withAttributes:drawAttrs];
        CGContextRestoreGState(ctx);
        return;
    }

    if (annotation.kind == STAnnotationKindMagnifier) {
        // 放大镜标注式：rect = A 区（选择区），end = B 区中心（放大显示区），
        // strength = 放大倍数。A 框 + 引线 + B 区放大图。
        CGRect aRect = STRectToCanvas(CGRectStandardize(annotation.rect), size);
        if (aRect.size.width < 2.0 || aRect.size.height < 2.0) {
            CGContextRestoreGState(ctx);
            return;
        }
        CGRect bRect = STMagnifierBRect(annotation, size);
        UIColor *accent = (annotation.color && CGColorGetAlpha(annotation.color.CGColor) > 0.02)
            ? annotation.color : STEditorAccentColor();

        // 引线：A 四角连到 B 对应四角。
        CGContextSaveGState(ctx);
        CGContextSetStrokeColorWithColor(ctx, [accent colorWithAlphaComponent:0.85].CGColor);
        CGContextSetLineWidth(ctx, 1.2);
        CGPoint aCorners[4] = {
            CGPointMake(CGRectGetMinX(aRect), CGRectGetMinY(aRect)),
            CGPointMake(CGRectGetMaxX(aRect), CGRectGetMinY(aRect)),
            CGPointMake(CGRectGetMaxX(aRect), CGRectGetMaxY(aRect)),
            CGPointMake(CGRectGetMinX(aRect), CGRectGetMaxY(aRect))
        };
        CGPoint bCorners[4] = {
            CGPointMake(CGRectGetMinX(bRect), CGRectGetMinY(bRect)),
            CGPointMake(CGRectGetMaxX(bRect), CGRectGetMinY(bRect)),
            CGPointMake(CGRectGetMaxX(bRect), CGRectGetMaxY(bRect)),
            CGPointMake(CGRectGetMinX(bRect), CGRectGetMaxY(bRect))
        };
        for (NSInteger i = 0; i < 4; i++) {
            CGContextMoveToPoint(ctx, aCorners[i].x, aCorners[i].y);
            CGContextAddLineToPoint(ctx, bCorners[i].x, bCorners[i].y);
        }
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);

        // B 区：A 区内容放大显示（阴影 + 裁剪 + 边框）。
        CGContextSaveGState(ctx);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 3.0), 8.0,
                                    [UIColor colorWithWhite:0 alpha:0.35].CGColor);
        CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0.08 alpha:1].CGColor);
        CGContextFillRect(ctx, bRect);
        CGContextRestoreGState(ctx);

        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, bRect);
        if (previewCache && (CGRectIsNull(clipRect) || CGRectIntersectsRect(bRect, clipRect))) {
            UIImage *small = STMagnifierPreviewImage(annotation, baseImage, bRect, previewScale);
            if (small) [small drawInRect:bRect];
        } else if (!previewCache && baseImage && baseImage.CGImage && baseImage.size.width > 0 && baseImage.size.height > 0) {
            CGRect norm = CGRectStandardize(annotation.rect);
            CGFloat pxW = (CGFloat)CGImageGetWidth(baseImage.CGImage);
            CGFloat pxH = (CGFloat)CGImageGetHeight(baseImage.CGImage);
            CGRect cropPx = CGRectIntegral(CGRectIntersection(
                CGRectMake(norm.origin.x * pxW, norm.origin.y * pxH,
                           norm.size.width * pxW, norm.size.height * pxH),
                CGRectMake(0, 0, pxW, pxH)));
            if (cropPx.size.width > 1 && cropPx.size.height > 1) {
                CGImageRef cropped = CGImageCreateWithImageInRect(baseImage.CGImage, cropPx);
                if (cropped) {
                    UIImage *zoomImage = [UIImage imageWithCGImage:cropped
                                                              scale:1
                                                        orientation:baseImage.imageOrientation];
                    [zoomImage drawInRect:bRect];
                    CGImageRelease(cropped);
                }
            }
        }
        CGContextRestoreGState(ctx);

        CGContextSaveGState(ctx);
        CGContextSetStrokeColorWithColor(ctx, accent.CGColor);
        CGContextSetLineWidth(ctx, 1.6);
        CGContextStrokeRect(ctx, CGRectInset(bRect, 0.8, 0.8));
        CGContextSetLineWidth(ctx, 1.4);
        CGContextStrokeRect(ctx, CGRectInset(aRect, 0.7, 0.7));
        CGContextRestoreGState(ctx);

        CGContextRestoreGState(ctx);
        return;
    }

    CGContextRestoreGState(ctx);
}

// ---------------------------------------------------------------- canvas
// 分块绘制层：长图画布/底图只栅格化可见瓦片，不分配整图 backing、
// 不重绘整图；fadeDuration=0 避免瓦片淡入闪烁。drawRect 在后台线程
// 按瓦片调用，只读标注快照/采样器/底图，放大镜缓存有锁保护。
@interface STCanvasTiledLayer : CATiledLayer
@end
@implementation STCanvasTiledLayer
+ (CFTimeInterval)fadeDuration { return 0; }
@end

@class STCanvasView;
// 高亮面纱叠图层（与截图工具一致）：夹在底图与标注画布之间单独
// 一层，面纱不进画布、不重绘原图；缩放/平移跟画布同 center/
// transform 走 GPU。长图同样分块栅格化，只画可见瓦片。失效由画布
// 转发，不另设同步点防漏。
@interface STHighlightVeilView : UIView
@property(nonatomic,weak) STCanvasView *canvas;
@property(nonatomic,readonly) BOOL showingVeil;
// 当前底图含套壳时的壳图（与底图同画布对齐）。非空时面纱改画壳
// 色调图，半透明壳本体不压暗、只压壳内原图；nil 走普通黑面纱。
@property(nonatomic,strong) UIImage *shellImage;
// 当前底图（与画布 baseImage 同步）。底图带 alpha 或含壳时面纱层
// 自己画底图再 SourceAtop 压面纱、藏起下面的 imageView，透明区
// 不变灰、壳色调公式成立；不透明无壳仍纯面纱叠加。
@property(nonatomic,strong) UIImage *baseImage;
@property(nonatomic,copy) NSArray<NSNumber *> *quadNormalized; // 面纱跟套壳几何走
@property(nonatomic,weak) UIView *imageViewToHide;
@property(nonatomic) CGFloat baseShadowOpacity;
- (void)syncBaseVisibility;
@end

@protocol STCanvasViewDelegate <NSObject>
- (void)canvasWillChange:(STCanvasView *)canvas;
- (void)canvasDidChange:(STCanvasView *)canvas;
- (void)canvas:(STCanvasView *)canvas requestTextAtNormalizedPoint:(CGPoint)point;
- (void)canvas:(STCanvasView *)canvas didSelectAnnotation:(STEditorAnnotation *)annotation;
- (void)canvas:(STCanvasView *)canvas didLiveEditAnnotation:(STEditorAnnotation *)annotation;
@end

@interface STCanvasView : UIView
@property(nonatomic,weak) id<STCanvasViewDelegate> delegate;
@property(nonatomic,weak) STHighlightVeilView *veilView;
@property(nonatomic,strong) NSMutableArray<STEditorAnnotation *> *annotations;
@property(nonatomic) STTool tool;
@property(nonatomic,strong) UIColor *strokeColor;
@property(nonatomic) CGFloat thicknessScale;
@property(nonatomic) BOOL arrowNumberingEnabled;
@property(nonatomic,strong) STEditorImageSampler *sampler;
@property(nonatomic,strong) UIImage *baseImage;
@property(nonatomic,copy) NSArray<NSNumber *> *frameQuadNormalized; // 打码补盖面纱跟套壳几何走
@property(nonatomic,strong) UIImage *shellImage; // 开口蒙版来源（同 veilView）
@property(nonatomic) CGFloat highlightAlpha;
@property(nonatomic) CGFloat highlightCornerRadius;
@property(nonatomic) CGFloat rectCornerRadius;
@property(nonatomic) CGFloat mosaicCellSize;
@property(nonatomic) CGFloat magnifierRadius;
@property(nonatomic) CGFloat magnifierZoom;
@property(nonatomic) NSInteger selectedIndex;
@property(nonatomic) CGFloat displayZoomScale; // 画布缩放倍数，手柄按此反比保持固定屏幕尺寸
- (void)commitExternalAnnotation:(STEditorAnnotation *)annotation;
- (CGRect)canvasRectForTextAnnotation:(STEditorAnnotation *)annotation;
- (void)clampMagnifierDisplayForAnnotation:(STEditorAnnotation *)annotation;
- (STEditorAnnotation *)selectedAnnotation;
- (BOOL)isEditingExistingAnnotation;
- (STEditorAnnotation *)activeHighlightAnnotation; // 正在拉的高亮（面纱层读）
// 脏区失效：拖动/滑杆/选中只重绘标注附近瓦片，不整图 setNeedsDisplay。
- (CGRect)canvasDirtyRectForAnnotation:(STEditorAnnotation *)annotation;
- (void)invalidateRect:(CGRect)rect;
- (void)invalidateAnnotation:(STEditorAnnotation *)annotation;
- (void)invalidateChangeFromRect:(CGRect)oldRect toRect:(CGRect)newRect;
@end

@implementation STCanvasView {
    STEditorAnnotation *_active;
    BOOL _hasActive;
    BOOL _draggingExisting;
    NSInteger _editIndex;
    NSInteger _editHandle;
    NSInteger _editMagnifierPart; // 0 = A 区，1 = B 区
    BOOL _editChanged;
    CGPoint _gestureStartCanvas;
    CGPoint _editOriginalStart, _editOriginalEnd;
    CGRect _editOriginalRect;
    CGFloat _editOriginalLineWidth;
    CGFloat _editOriginalStrength;
    CGFloat _editOriginalRadius; // magnifier A 区宽度，取消手势时与 rect/end/strength 一并还原
    CGRect _editOriginalCanvasRect;
    NSMutableSet<NSString *> *_mosaicKeys;
    CGPoint _lastMosaicCanvas;
    BOOL _textTapPending;
    CGPoint _textTapStartCanvas;
    CGPoint _textTapNormalized;
    UIImage *_veilMask;
    UIImage *_veilMaskShell;
    NSArray<NSNumber *> *_veilMaskQuad;
    CGSize _veilMaskSize;
}

+ (Class)layerClass { return [STCanvasTiledLayer class]; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        CATiledLayer *tiled = (CATiledLayer *)self.layer;
        tiled.tileSize = CGSizeMake(256, 256);
        tiled.levelsOfDetail = 4; // 缩小看整张长图时用低清瓦片，不全图栅格化
        tiled.levelsOfDetailBias = 0;
        self.contentMode = UIViewContentModeRedraw;
        _annotations = [NSMutableArray array];
        _selectedIndex = -1;
        _displayZoomScale = 1.0;
        _tool = STToolArrow;
        _strokeColor = STEditorAccentColor();
        _thicknessScale = 1.0;
        _highlightAlpha = 0.55;
        _highlightCornerRadius = 12.0;
        _rectCornerRadius = 10.0;
        _mosaicCellSize = 16.0;
        _magnifierRadius = 52.0;
        _magnifierZoom = 2.2;
        _editIndex = -1;
        _editHandle = -1;
        self.multipleTouchEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
    }
    return self;
}

- (BOOL)isDrawingTool:(STTool)tool {
    return STToolIsStyleTool(tool);
}

- (STEditorAnnotation *)activeHighlightAnnotation {
    return (_hasActive && _active.kind == STAnnotationKindHighlight)
        ? _active : nil;
}
// 画布失效同步转发面纱层同区：洞几何/浓度/增删/撤销都经画布失效，
// 面纱跟着失效不漏同步。无高亮且面纱 backing 本就透明时不转发；
// 高亮刚删光时 showingVeil 为真，转发一次清残留。
- (BOOL)veilNeedsForward {
    if (!self.veilView) return NO;
    if (self.veilView.showingVeil || [self activeHighlightAnnotation])
        return YES;
    for (STEditorAnnotation *annotation in self.annotations)
        if (annotation.kind == STAnnotationKindHighlight) return YES;
    return NO;
}
- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    [self.veilView syncBaseVisibility];
    if ([self veilNeedsForward]) [self.veilView setNeedsDisplay];
}
- (void)setNeedsDisplayInRect:(CGRect)rect {
    [super setNeedsDisplayInRect:rect];
    [self.veilView syncBaseVisibility];
    if ([self veilNeedsForward])
        [self.veilView setNeedsDisplayInRect:rect];
}

- (void)commitExternalAnnotation:(STEditorAnnotation *)annotation {
    if (!annotation) return;
    [self.delegate canvasWillChange:self];
    [self.annotations addObject:annotation];
    if (STAnnotationIsEditable(annotation)) self.selectedIndex = (NSInteger)self.annotations.count - 1;
    [self.delegate canvasDidChange:self];
    if (annotation.kind == STAnnotationKindHighlight) [self setNeedsDisplay];
    else [self invalidateAnnotation:annotation];
}

- (CGPoint)clampedCanvasPoint:(CGPoint)p {
    return CGPointMake(MIN(MAX(0.0, p.x), CGRectGetWidth(self.bounds)),
                       MIN(MAX(0.0, p.y), CGRectGetHeight(self.bounds)));
}

- (CGPoint)normalizedPointForCanvasPoint:(CGPoint)p {
    return STPointToNormalized([self clampedCanvasPoint:p], self.bounds.size);
}

#pragma mark hit testing

- (STEditorAnnotation *)selectedAnnotation {
    if (self.selectedIndex < 0 || self.selectedIndex >= (NSInteger)self.annotations.count) return nil;
    return self.annotations[(NSUInteger)self.selectedIndex];
}

- (CGRect)canvasDirtyRectForAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    if (!annotation || size.width <= 0 || size.height <= 0) return CGRectNull;
    CGRect r = CGRectNull;
    if (annotation.kind == STAnnotationKindMagnifier) {
        r = CGRectUnion(STRectToCanvas(CGRectStandardize(annotation.rect), size),
                        STMagnifierBRect(annotation, size));
    } else if (annotation.kind == STAnnotationKindText) {
        r = [self canvasRectForTextAnnotation:annotation];
    } else if (annotation.kind == STAnnotationKindBrush ||
               (annotation.kind == STAnnotationKindShape && annotation.points.count > 1)) {
        @synchronized (annotation) {
            if (annotation.pointsBoundsCacheCount == (NSInteger)annotation.points.count &&
                !CGRectIsEmpty(annotation.pointsBoundsCache)) {
                r = STRectToCanvas(annotation.pointsBoundsCache, size);
            } else if (annotation.points.count) {
                CGPoint first = annotation.points.firstObject.CGPointValue;
                CGFloat minX = first.x, maxX = first.x, minY = first.y, maxY = first.y;
                for (NSValue *value in annotation.points) {
                    CGPoint p = value.CGPointValue;
                    minX = MIN(minX, p.x); maxX = MAX(maxX, p.x);
                    minY = MIN(minY, p.y); maxY = MAX(maxY, p.y);
                }
                annotation.pointsBoundsCache =
                    CGRectMake(minX, minY, maxX - minX, maxY - minY);
                annotation.pointsBoundsCacheCount = (NSInteger)annotation.points.count;
                r = STRectToCanvas(annotation.pointsBoundsCache, size);
            }
        }
        if (annotation.kind == STAnnotationKindShape && !CGRectIsEmpty(annotation.rect))
            r = CGRectIsNull(r) ? STRectToCanvas(annotation.rect, size)
                                : CGRectUnion(r, STRectToCanvas(annotation.rect, size));
    } else if (annotation.kind == STAnnotationKindArrow ||
               annotation.kind == STAnnotationKindShape) {
        CGPoint s = STPointToCanvas(annotation.start, size);
        CGPoint e = STPointToCanvas(annotation.end, size);
        r = CGRectMake(MIN(s.x, e.x), MIN(s.y, e.y), fabs(e.x - s.x), fabs(e.y - s.y));
        if (!CGRectIsEmpty(annotation.rect))
            r = CGRectUnion(r, STRectToCanvas(annotation.rect, size));
    } else {
        r = STRectToCanvas(CGRectStandardize(annotation.rect), size);
        for (NSValue *value in annotation.cellRects)
            r = CGRectUnion(r, STRectToCanvas(value.CGRectValue, size));
    }
    if (CGRectIsNull(r)) return CGRectNull;
    // 线宽/阴影/把手余量：脏区外扩后与画布取交。
    CGFloat margin = 28.0 + STCanvasLineWidth(annotation.lineWidth, size);
    r = CGRectIntersection(CGRectInset(r, -margin, -margin), self.bounds);
    return CGRectIsEmpty(r) ? CGRectNull : r;
}

- (void)invalidateRect:(CGRect)rect {
    if (CGRectIsNull(rect) || CGRectIsEmpty(rect)) return;
    CGRect dirty = CGRectIntersection(CGRectInset(rect, -4, -4), self.bounds);
    if (!CGRectIsEmpty(dirty)) [self setNeedsDisplayInRect:dirty];
}

- (void)invalidateAnnotation:(STEditorAnnotation *)annotation {
    [self invalidateRect:[self canvasDirtyRectForAnnotation:annotation]];
}

- (void)invalidateChangeFromRect:(CGRect)oldRect toRect:(CGRect)newRect {
    CGRect dirty = CGRectIsNull(oldRect) ? newRect
                 : (CGRectIsNull(newRect) ? oldRect : CGRectUnion(oldRect, newRect));
    [self invalidateRect:dirty];
}

// 选中切换只失效新旧标注附近（把手出现/消失），不整图重绘。
- (void)setSelectedIndex:(NSInteger)selectedIndex {
    if (_selectedIndex == selectedIndex) return;
    CGRect oldDirty = [self canvasDirtyRectForAnnotation:[self selectedAnnotation]];
    _selectedIndex = selectedIndex;
    CGRect newDirty = [self canvasDirtyRectForAnnotation:[self selectedAnnotation]];
    [self invalidateChangeFromRect:oldDirty toRect:newDirty];
}

- (CGRect)canvasRectForTextAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    if (!annotation.text.length || size.width <= 0 || size.height <= 0) return CGRectZero;
    CGFloat minSide = MIN(size.width, size.height);
    CGFloat fontSize = MAX(10.0, annotation.lineWidth * minSide);
    UIFont *font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = NSTextAlignmentCenter;
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSDictionary<NSAttributedStringKey, id> *attrs = @{
        NSFontAttributeName: font,
        NSParagraphStyleAttributeName: paragraph
    };
    // 与绘制一致：start 是中心、按画布宽换行测量、不钳 rect 进画布。
    CGFloat maxTextWidth = MAX(40.0, size.width - 16.0);
    CGRect measured = [annotation.text boundingRectWithSize:CGSizeMake(maxTextWidth, CGFLOAT_MAX)
                                                     options:NSStringDrawingUsesLineFragmentOrigin
                                                  attributes:attrs context:nil];
    CGPoint center = STPointToCanvas(annotation.start, size);
    return CGRectMake(center.x - measured.size.width / 2.0,
                      center.y - measured.size.height / 2.0,
                      MAX(1.0, measured.size.width), MAX(1.0, measured.size.height));
}

- (NSArray<NSValue *> *)handlesForAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    if (annotation.kind == STAnnotationKindText) {
        // 单个把手在文字右下角：拖动实时放大/缩小字号
        CGRect r = [self canvasRectForTextAnnotation:annotation];
        if (CGRectIsEmpty(r)) return @[];
        return @[[NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r))]];
    }
    if (annotation.kind == STAnnotationKindArrow) {
        return @[[NSValue valueWithCGPoint:STPointToCanvas(annotation.start, size)],
                 [NSValue valueWithCGPoint:STPointToCanvas(annotation.end, size)]];
    }
    if (annotation.kind == STAnnotationKindMagnifier) {
        // 0-3 = A 区四角（TL/TR/BR/BL），4-7 = B 区四角（同序，拖动调倍数）
        CGRect a = STRectToCanvas(CGRectStandardize(annotation.rect), size);
        CGRect b = STMagnifierBRect(annotation, size);
        return @[[NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(a), CGRectGetMinY(a))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(a), CGRectGetMinY(a))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(a), CGRectGetMaxY(a))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(a), CGRectGetMaxY(a))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(b), CGRectGetMinY(b))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(b), CGRectGetMinY(b))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(b), CGRectGetMaxY(b))],
                 [NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(b), CGRectGetMaxY(b))]];
    }
    CGRect r = STRectToCanvas(annotation.rect, size);
    return @[[NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(r), CGRectGetMinY(r))],
             [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(r), CGRectGetMinY(r))],
             [NSValue valueWithCGPoint:CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r))],
             [NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(r), CGRectGetMaxY(r))]];
}

- (NSInteger)handleAtPoint:(CGPoint)point forAnnotation:(STEditorAnnotation *)annotation {
    NSArray<NSValue *> *handles = [self handlesForAnnotation:annotation];
    if (annotation.kind == STAnnotationKindMagnifier) {
        // 放大镜角把手只认角附近一小圈，且按屏幕 pt 恒定：画布被 transform
        // 放大后坐标是画布 pt，旧 20pt 热区在 8x 缩放下等于屏幕 160pt，
        // 拖 A 主体老被角吞掉。主体核心区优先：落在 A/B 核心内且不在角的
        // 极近处，一律按主体拖动；多角接近时取最近的角，不取列表顺序。
        CGFloat zoom = MAX(1.0, self.displayZoomScale);
        CGFloat handleRadius = 11.0 / zoom;
        CGFloat exactRadius = 6.0 / zoom;
        CGFloat coreInset = 9.0 / zoom;
        NSInteger nearest = -1;
        CGFloat nearestDistance = CGFLOAT_MAX;
        for (NSUInteger i = 0; i < handles.count; i++) {
            CGPoint h = handles[i].CGPointValue;
            CGFloat distance = hypot(point.x - h.x, point.y - h.y);
            if (distance < nearestDistance) {
                nearestDistance = distance;
                nearest = (NSInteger)i;
            }
        }
        if (nearest < 0 || nearestDistance > handleRadius) return -1;
        if (nearestDistance > exactRadius) {
            CGSize size = self.bounds.size;
            CGRect a = STRectToCanvas(CGRectStandardize(annotation.rect), size);
            CGRect b = STMagnifierBRect(annotation, size);
            BOOL inCoreA = a.size.width > coreInset * 2.0 && a.size.height > coreInset * 2.0 &&
                CGRectContainsPoint(CGRectInset(a, coreInset, coreInset), point);
            BOOL inCoreB = b.size.width > coreInset * 2.0 && b.size.height > coreInset * 2.0 &&
                CGRectContainsPoint(CGRectInset(b, coreInset, coreInset), point);
            if (inCoreA || inCoreB) return -1; // 主体优先，交给 body 拖动
        }
        return nearest;
    }
    for (NSUInteger i = 0; i < handles.count; i++) {
        CGPoint h = handles[i].CGPointValue;
        if (hypot(point.x - h.x, point.y - h.y) <= 20.0) return (NSInteger)i;
    }
    return -1;
}

- (void)clampMagnifierDisplayForAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    if (annotation.kind != STAnnotationKindMagnifier || size.width <= 0 || size.height <= 0) return;
    CGRect a = CGRectStandardize(annotation.rect);
    a.origin.x = MIN(MAX(0.0, a.origin.x), MAX(0.0, 1.0 - a.size.width));
    a.origin.y = MIN(MAX(0.0, a.origin.y), MAX(0.0, 1.0 - a.size.height));
    annotation.rect = a;
    CGRect bRect = STMagnifierBRect(annotation, size);
    CGPoint center = CGPointMake(CGRectGetMidX(bRect), CGRectGetMidY(bRect));
    annotation.end = STPointToNormalized(center, size);
}

- (BOOL)point:(CGPoint)point insideBodyOfAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    if (annotation.kind == STAnnotationKindArrow) {
        CGPoint s = STPointToCanvas(annotation.start, size);
        CGPoint e = STPointToCanvas(annotation.end, size);
        CGFloat w = STCanvasLineWidth(annotation.lineWidth, size);
        CGFloat dx = e.x - s.x, dy = e.y - s.y;
        CGFloat len2 = dx * dx + dy * dy;
        CGFloat t = len2 > 1e-6 ? ((point.x - s.x) * dx + (point.y - s.y) * dy) / len2 : 0.0;
        t = MAX(0.0, MIN(1.0, t));
        CGPoint closest = CGPointMake(s.x + dx * t, s.y + dy * t);
        return hypot(point.x - closest.x, point.y - closest.y) <= MAX(16.0, w * 1.6 + 8.0);
    }
    if (annotation.kind == STAnnotationKindRectangle || annotation.kind == STAnnotationKindHighlight || annotation.kind == STAnnotationKindMosaic) {
        CGRect r = STRectToCanvas(annotation.rect, size);
        if (CGRectGetWidth(r) <= 0 || CGRectGetHeight(r) <= 0) return NO;
        if (annotation.kind == STAnnotationKindHighlight) return CGRectContainsPoint(r, point);
        CGRect expanded = CGRectInset(r, -12.0, -12.0);
        return CGRectContainsPoint(expanded, point);
    }
    if (annotation.kind == STAnnotationKindMagnifier) {
        // 主体热区放大（A 外扩屏幕 16pt、B 外扩 12pt，按缩放反比恒定），
        // 与缩小后的角热区配合，拖主体不再靠抢角。
        CGFloat zoom = MAX(1.0, self.displayZoomScale);
        CGFloat aExpand = 16.0 / zoom, bExpand = 12.0 / zoom;
        CGRect a = CGRectInset(STRectToCanvas(CGRectStandardize(annotation.rect), size),
                               -aExpand, -aExpand);
        CGRect b = CGRectInset(STMagnifierBRect(annotation, size), -bExpand, -bExpand);
        return CGRectContainsPoint(a, point) || CGRectContainsPoint(b, point);
    }
    if (annotation.kind == STAnnotationKindText) {
        CGRect r = [self canvasRectForTextAnnotation:annotation];
        return !CGRectIsEmpty(r) && CGRectContainsPoint(CGRectInset(r, -8.0, -8.0), point);
    }
    return NO;
}

// 放大镜主体归属：A/B 重叠时 A 优先。旧判定先看 B，A 落进 B 区后
// 拖 A 实际在移 B，表现为 A 拖不动/拖动怪。先认 A 实体、再 B 实体，
// 都不在实体内才看外扩热区（同样 A 先）。
- (NSInteger)magnifierPartAtPoint:(CGPoint)point forAnnotation:(STEditorAnnotation *)annotation {
    CGSize size = self.bounds.size;
    CGRect a = STRectToCanvas(CGRectStandardize(annotation.rect), size);
    CGRect b = STMagnifierBRect(annotation, size);
    if (CGRectContainsPoint(a, point)) return 0;
    if (CGRectContainsPoint(b, point)) return 1;
    CGFloat zoom = MAX(1.0, self.displayZoomScale);
    CGFloat aExpand = 16.0 / zoom, bExpand = 12.0 / zoom;
    if (CGRectContainsPoint(CGRectInset(a, -aExpand, -aExpand), point)) return 0;
    if (CGRectContainsPoint(CGRectInset(b, -bExpand, -bExpand), point)) return 1;
    return 0;
}

#pragma mark touch handling

- (BOOL)isEditingExistingAnnotation { return _draggingExisting; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    UITouch *touch = touches.anyObject;
    if (!touch) return;
    CGPoint p = [self clampedCanvasPoint:[touch locationInView:self]];
    _gestureStartCanvas = p;
    _draggingExisting = NO;
    _editIndex = -1;
    _editHandle = -1;
    _editMagnifierPart = 0;
    _editChanged = NO;
    _hasActive = NO;
    _active = nil;

    // 1. Handles of the currently selected annotation always win.
    if (self.selectedIndex >= 0 && self.selectedIndex < (NSInteger)self.annotations.count) {
        STEditorAnnotation *selected = self.annotations[(NSUInteger)self.selectedIndex];
        NSInteger handle = [self handleAtPoint:p forAnnotation:selected];
        if (handle >= 0) {
            if (selected.kind == STAnnotationKindMagnifier)
                _editMagnifierPart = handle >= 4 ? 1 : 0;
            [self beginEditingIndex:self.selectedIndex handle:handle];
            return;
        }
    }

    // 2. Topmost editable annotation (handle first, then body).
    NSInteger hitIndex = -1, hitHandle = -1;
    for (NSInteger i = (NSInteger)self.annotations.count - 1; i >= 0; i--) {
        STEditorAnnotation *annotation = self.annotations[(NSUInteger)i];
        if (!STAnnotationIsEditable(annotation)) continue;
        NSInteger handle = [self handleAtPoint:p forAnnotation:annotation];
        if (handle >= 0) { hitIndex = i; hitHandle = handle; break; }
        if ([self point:p insideBodyOfAnnotation:annotation]) { hitIndex = i; hitHandle = -1; break; }
    }
    if (hitIndex >= 0) {
        STEditorAnnotation *hit = self.annotations[(NSUInteger)hitIndex];
        if (hit.kind == STAnnotationKindMagnifier) {
            if (hitHandle >= 0) _editMagnifierPart = hitHandle >= 4 ? 1 : 0;
            else _editMagnifierPart = [self magnifierPartAtPoint:p forAnnotation:hit];
        }
        self.selectedIndex = hitIndex;
        UISelectionFeedbackGenerator *feedback = [[UISelectionFeedbackGenerator alloc] init];
        [feedback selectionChanged];
        [self.delegate canvas:self didSelectAnnotation:self.annotations[(NSUInteger)hitIndex]];
        [self beginEditingIndex:hitIndex handle:hitHandle];
        return;
    }

    // 3. Empty space: deselect and possibly start a new annotation.
    self.selectedIndex = -1; // setter 只失效旧选中附近
    if (![self isDrawingTool:self.tool]) return;
    if (self.tool == STToolText) {
        _textTapPending = YES;
        _textTapStartCanvas = p;
        _textTapNormalized = [self normalizedPointForCanvasPoint:p];
        return;
    }
    [self beginActiveAtCanvasPoint:p];
}

- (void)beginEditingIndex:(NSInteger)index handle:(NSInteger)handle {
    if (index < 0 || index >= (NSInteger)self.annotations.count) return;
    STEditorAnnotation *annotation = self.annotations[(NSUInteger)index];
    _draggingExisting = YES;
    _editIndex = index;
    _editHandle = handle;
    _editChanged = NO;
    _editOriginalStart = annotation.start;
    _editOriginalEnd = annotation.end;
    _editOriginalRect = CGRectStandardize(annotation.rect);
    _editOriginalLineWidth = annotation.lineWidth;
    _editOriginalStrength = annotation.strength;
    _editOriginalRadius = annotation.radius;
    _editOriginalCanvasRect = annotation.kind == STAnnotationKindText
        ? [self canvasRectForTextAnnotation:annotation]
        : STRectToCanvas(annotation.rect, self.bounds.size);
    [self invalidateAnnotation:annotation];
}

- (void)beginActiveAtCanvasPoint:(CGPoint)p {
    STEditorAnnotation *annotation = [[STEditorAnnotation alloc] init];
    annotation.color = self.strokeColor ?: STEditorAccentColor();
    if (self.tool == STToolMagnifier) {
        // 倍数隔离：只存标注自身 strength（+radius/rect/end），不读不写
        // 共享 thicknessScale/lineWidth，避免污染其他工具粗细。
        annotation.thicknessScale = 1.0;
        annotation.lineWidth = 0.0;
    } else {
        annotation.thicknessScale = self.thicknessScale;
        annotation.lineWidth = STNormalizedWidthForTool(self.tool, self.thicknessScale, self.bounds.size);
    }
    CGFloat minSide = MAX(1.0, MIN(self.bounds.size.width, self.bounds.size.height));
    if (self.tool == STToolMosaic) {
        annotation.lineWidth = MAX(4.0, self.mosaicCellSize) / minSide;
    } else if (self.tool == STToolHighlight) {
        annotation.strength = MAX(0.15, MIN(0.85, self.highlightAlpha));
        annotation.cornerRadius = MAX(0.0, self.highlightCornerRadius) / minSide;
    } else if (self.tool == STToolRectangle) {
        annotation.cornerRadius = MAX(0.0, self.rectCornerRadius) / minSide;
    } else if (self.tool == STToolMagnifier) {
        annotation.radius = MAX(40.0, self.magnifierRadius); // A 区宽度 pt
        annotation.strength = MAX(1.2, MIN(4.0, self.magnifierZoom));
        if (CGColorGetAlpha(annotation.color.CGColor) < 0.02)
            annotation.color = STEditorAccentColor();
    }
    CGPoint normalized = [self normalizedPointForCanvasPoint:p];
    annotation.start = normalized;
    annotation.end = normalized;
    annotation.rect = CGRectZero;
    switch (self.tool) {
        case STToolArrow: annotation.kind = STAnnotationKindArrow; break;
        case STToolDoodle: annotation.kind = STAnnotationKindBrush; break;
        case STToolMosaic: annotation.kind = STAnnotationKindMosaic; break;
        case STToolRectangle: annotation.kind = STAnnotationKindRectangle; break;
        case STToolHighlight: annotation.kind = STAnnotationKindHighlight; break;
        case STToolMagnifier: annotation.kind = STAnnotationKindMagnifier; break;
        default: return;
    }
    if (self.tool == STToolDoodle) {
        [annotation.points addObject:[NSValue valueWithCGPoint:normalized]];
    }
    _active = annotation;
    _hasActive = YES;
    // 高亮面纱覆盖整图，首次出现需整图失效（分块层只画可见瓦片）；
    // 其他工具只失效标注附近。
    if (annotation.kind == STAnnotationKindHighlight) [self setNeedsDisplay];
    else [self invalidateAnnotation:annotation];
}

- (void)updateActiveToCanvasPoint:(CGPoint)p {
    if (!_hasActive || !_active) return;
    STEditorAnnotation *annotation = _active;
    CGPoint normalized = [self normalizedPointForCanvasPoint:p];
    if (annotation.kind == STAnnotationKindArrow) {
        annotation.end = normalized;
    } else if (annotation.kind == STAnnotationKindMagnifier) {
        // 拖选 A 区；B 区默认落在 A 上方（不够则下方），松手后可再拖 B 移位。
        annotation.rect = CGRectStandardize(CGRectMake(
            MIN(annotation.start.x, normalized.x), MIN(annotation.start.y, normalized.y),
            fabs(normalized.x - annotation.start.x), fabs(normalized.y - annotation.start.y)));
        CGRect aCanvas = STRectToCanvas(annotation.rect, self.bounds.size);
        CGSize bSize = STMagnifierBSize(aCanvas, annotation.strength, self.bounds.size);
        CGPoint bCenter = STMagnifierDefaultBCenter(aCanvas, bSize, self.bounds.size);
        annotation.end = STPointToNormalized(bCenter, self.bounds.size);
    } else if (annotation.kind == STAnnotationKindRectangle || annotation.kind == STAnnotationKindHighlight || annotation.kind == STAnnotationKindMosaic) {
        annotation.end = normalized;
        annotation.rect = CGRectStandardize(STRectToNormalized(
            CGRectMake(MIN(annotation.start.x, normalized.x), MIN(annotation.start.y, normalized.y),
                       fabs(normalized.x - annotation.start.x), fabs(normalized.y - annotation.start.y)),
            CGSizeMake(1, 1)));
    } else if (annotation.kind == STAnnotationKindBrush) {
        CGPoint last = annotation.points.lastObject.CGPointValue;
        if (hypot(normalized.x - last.x, normalized.y - last.y) * MIN(self.bounds.size.width, self.bounds.size.height) >= 1.2) {
            [annotation.points addObject:[NSValue valueWithCGPoint:normalized]];
        }
    }
}

- (void)collectMosaicCellsInto:(STEditorAnnotation *)annotation fromCanvasPoint:(CGPoint)from toCanvasPoint:(CGPoint)to {
    if (!annotation) return;
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;
    if (!_mosaicKeys) _mosaicKeys = [NSMutableSet set];
    const CGFloat cell = 13.0;
    CGFloat distance = hypot(to.x - from.x, to.y - from.y);
    NSInteger steps = MAX(1, (NSInteger)ceil(distance / (cell * 0.42)));
    for (NSInteger i = 0; i <= steps; i++) {
        CGFloat t = steps > 0 ? (CGFloat)i / steps : 1.0;
        CGPoint p = CGPointMake(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t);
        NSInteger col = (NSInteger)floor(p.x / cell);
        NSInteger row = (NSInteger)floor(p.y / cell);
        CGFloat maxCol = ceil(size.width / cell) - 1.0;
        CGFloat maxRow = ceil(size.height / cell) - 1.0;
        if (col < 0) col = 0;
        if (row < 0) row = 0;
        if (col > (NSInteger)maxCol) col = (NSInteger)maxCol;
        if (row > (NSInteger)maxRow) row = (NSInteger)maxRow;
        NSString *key = [NSString stringWithFormat:@"%ld:%ld", (long)col, (long)row];
        if ([_mosaicKeys containsObject:key]) continue;
        [_mosaicKeys addObject:key];
        CGRect cellRect = CGRectIntersection(CGRectMake(col * cell, row * cell, cell, cell), self.bounds);
        if (cellRect.size.width <= 0 || cellRect.size.height <= 0) continue;
        CGRect normalizedRect = STRectToNormalized(cellRect, size);
        UIColor *sampled = [self.sampler averageColorInNormalizedRect:normalizedRect];
        [annotation.cellRects addObject:[NSValue valueWithCGRect:normalizedRect]];
        [annotation.cellColors addObject:(sampled ?: [UIColor colorWithWhite:0.5 alpha:1])];
    }
}

- (void)applyHandleDragToPoint:(CGPoint)p {
    if (_editIndex < 0 || _editIndex >= (NSInteger)self.annotations.count) return;
    STEditorAnnotation *annotation = self.annotations[(NSUInteger)_editIndex];
    CGSize size = self.bounds.size;
    CGPoint normalized = [self normalizedPointForCanvasPoint:p];

    if (annotation.kind == STAnnotationKindMagnifier) {
        CGRect original = CGRectStandardize(_editOriginalRect); // A 区归一化
        CGFloat dx = (p.x - _gestureStartCanvas.x) / MAX(1.0, size.width);
        CGFloat dy = (p.y - _gestureStartCanvas.y) / MAX(1.0, size.height);
        if (_editHandle >= 4) {
            // 拖 B 角：按手指到 B 中心的距离相对手势起点的比例调倍数，
            // 保留抓取偏移（旧实现把 B 角瞬间吸到手指位置，倍数跳变）。
            // 倍数只写标注 strength，不碰共享 thicknessScale/lineWidth。
            CGSize originalBSize = STMagnifierBSize(STRectToCanvas(original, size),
                                                    _editOriginalStrength, size);
            CGPoint bCenter = (_editOriginalEnd.x == 0 && _editOriginalEnd.y == 0)
                ? STMagnifierDefaultBCenter(STRectToCanvas(original, size), originalBSize, size)
                : STPointToCanvas(_editOriginalEnd, size);
            CGFloat startDistance = hypot(_gestureStartCanvas.x - bCenter.x,
                                          _gestureStartCanvas.y - bCenter.y);
            CGFloat currentDistance = hypot(p.x - bCenter.x, p.y - bCenter.y);
            CGFloat baseZoom = _editOriginalStrength > 0 ? _editOriginalStrength : annotation.strength;
            if (startDistance > 1.0 && baseZoom > 0) {
                annotation.strength = MAX(1.2, MIN(4.0, baseZoom * currentDistance / startDistance));
            }
            [self clampMagnifierDisplayForAnnotation:annotation];
        } else if (_editHandle >= 0) {
            // 拖 A 角：调整 A 区（对角固定），B 内容实时更新、倍数不变
            CGPoint fixed = CGPointZero;
            switch (_editHandle) {
                case 0: fixed = CGPointMake(CGRectGetMaxX(original), CGRectGetMaxY(original)); break;
                case 1: fixed = CGPointMake(CGRectGetMinX(original), CGRectGetMaxY(original)); break;
                case 2: fixed = CGPointMake(CGRectGetMinX(original), CGRectGetMinY(original)); break;
                default: fixed = CGPointMake(CGRectGetMaxX(original), CGRectGetMinY(original)); break;
            }
            // 移动角 = 原角 + 手势位移，保留抓取偏移，不吸到手指位置。
            CGPoint corner = CGPointZero;
            switch (_editHandle) {
                case 0: corner = CGPointMake(CGRectGetMinX(original), CGRectGetMinY(original)); break;
                case 1: corner = CGPointMake(CGRectGetMaxX(original), CGRectGetMinY(original)); break;
                case 2: corner = CGPointMake(CGRectGetMaxX(original), CGRectGetMaxY(original)); break;
                default: corner = CGPointMake(CGRectGetMinX(original), CGRectGetMaxY(original)); break;
            }
            CGPoint target = CGPointMake(MIN(MAX(0.0, corner.x + dx), 1.0),
                                         MIN(MAX(0.0, corner.y + dy), 1.0));
            CGFloat minW = 24.0 / MAX(1.0, size.width), minH = 18.0 / MAX(1.0, size.height);
            CGFloat x0 = MIN(fixed.x, target.x), x1 = MAX(fixed.x, target.x);
            CGFloat y0 = MIN(fixed.y, target.y), y1 = MAX(fixed.y, target.y);
            if (x1 - x0 < minW) { if (target.x < fixed.x) x0 = x1 - minW; else x1 = x0 + minW; }
            if (y1 - y0 < minH) { if (target.y < fixed.y) y0 = y1 - minH; else y1 = y0 + minH; }
            annotation.rect = CGRectMake(MAX(0.0, x0), MAX(0.0, y0),
                                         MIN(1.0, x1) - MAX(0.0, x0),
                                         MIN(1.0, y1) - MAX(0.0, y0));
            annotation.radius = annotation.rect.size.width * size.width;
            [self clampMagnifierDisplayForAnnotation:annotation];
        } else if (_editMagnifierPart == 1) {
            // 拖 B 主体：B 移位，A 不动
            CGPoint center = CGPointMake(_editOriginalEnd.x + dx, _editOriginalEnd.y + dy);
            annotation.end = center;
            [self clampMagnifierDisplayForAnnotation:annotation];
        } else {
            // 拖 A 主体：A 移位（钳在画布内），B 不动、内容实时更新
            dx = MIN(MAX(dx, -original.origin.x), 1.0 - CGRectGetMaxX(original));
            dy = MIN(MAX(dy, -original.origin.y), 1.0 - CGRectGetMaxY(original));
            annotation.rect = CGRectOffset(original, dx, dy);
        }
        return;
    }

    if (annotation.kind == STAnnotationKindArrow) {
        if (_editHandle == 0) {
            annotation.start = normalized;
        } else if (_editHandle == 1) {
            annotation.end = normalized;
        } else {
            CGFloat dx = (p.x - _gestureStartCanvas.x) / MAX(1.0, size.width);
            CGFloat dy = (p.y - _gestureStartCanvas.y) / MAX(1.0, size.height);
            CGFloat minX = MIN(_editOriginalStart.x, _editOriginalEnd.x);
            CGFloat maxX = MAX(_editOriginalStart.x, _editOriginalEnd.x);
            CGFloat minY = MIN(_editOriginalStart.y, _editOriginalEnd.y);
            CGFloat maxY = MAX(_editOriginalStart.y, _editOriginalEnd.y);
            dx = MIN(MAX(dx, -minX), 1.0 - maxX);
            dy = MIN(MAX(dy, -minY), 1.0 - maxY);
            annotation.start = CGPointMake(_editOriginalStart.x + dx, _editOriginalStart.y + dy);
            annotation.end = CGPointMake(_editOriginalEnd.x + dx, _editOriginalEnd.y + dy);
        }
        return;
    }

    if (annotation.kind == STAnnotationKindText) {
        CGFloat minSide = MAX(1.0, MIN(size.width, size.height));
        if (_editHandle == 0) {
            // 拖右下角把手缩放字号：以手势起始字号/文字框为基准（旧实现每帧
            // 用当前框重算 factor 并累乘，字号指数爆炸、与滑杆脱节）。
            CGRect orig = _editOriginalCanvasRect;
            if (CGRectIsEmpty(orig)) return;
            CGPoint center = CGPointMake(CGRectGetMidX(orig), CGRectGetMidY(orig));
            CGFloat wRatio = (p.x - center.x) / MAX(8.0, orig.size.width / 2.0);
            CGFloat hRatio = (p.y - center.y) / MAX(8.0, orig.size.height / 2.0);
            CGFloat factor = MAX(0.12, MAX(wRatio, hRatio));
            CGFloat origFont = MAX(10.0, _editOriginalLineWidth * minSide);
            CGFloat maxFont = STEditorBaseFontSize(STToolText) * 10.0; // 与滑杆上限 10.0 一致
            CGFloat newFont = MAX(10.0, MIN(maxFont, origFont * factor));
            annotation.lineWidth = newFont / minSide;
            annotation.thicknessScale = newFont / MAX(1.0, STEditorBaseFontSize(STToolText));
            return;
        }
        // 拖文字主体：中心自由跟手，只钳中心在画布内（可达全图含边缘；
        // 旧实现按错误 origin 的 rect 钳制，大字时区间反转导致卡位）。
        CGFloat dx = (p.x - _gestureStartCanvas.x) / MAX(1.0, size.width);
        CGFloat dy = (p.y - _gestureStartCanvas.y) / MAX(1.0, size.height);
        annotation.start = CGPointMake(MIN(MAX(0.0, _editOriginalStart.x + dx), 1.0),
                                       MIN(MAX(0.0, _editOriginalStart.y + dy), 1.0));
        annotation.end = annotation.start;
        return;
    }

    if (annotation.kind == STAnnotationKindRectangle || annotation.kind == STAnnotationKindHighlight || annotation.kind == STAnnotationKindMosaic) {
        CGRect original = CGRectStandardize(_editOriginalRect);
        if (_editHandle < 0) {
            CGFloat dx = (p.x - _gestureStartCanvas.x) / MAX(1.0, size.width);
            CGFloat dy = (p.y - _gestureStartCanvas.y) / MAX(1.0, size.height);
            dx = MIN(MAX(dx, -original.origin.x), 1.0 - CGRectGetMaxX(original));
            dy = MIN(MAX(dy, -original.origin.y), 1.0 - CGRectGetMaxY(original));
            annotation.rect = CGRectOffset(original, dx, dy);
            return;
        }
        CGPoint fixed = CGPointZero;
        switch (_editHandle) {
            case 0: fixed = CGPointMake(CGRectGetMaxX(original), CGRectGetMaxY(original)); break; // moving TL
            case 1: fixed = CGPointMake(CGRectGetMinX(original), CGRectGetMaxY(original)); break; // moving TR
            case 2: fixed = CGPointMake(CGRectGetMinX(original), CGRectGetMinY(original)); break; // moving BR
            default: fixed = CGPointMake(CGRectGetMaxX(original), CGRectGetMinY(original)); break; // moving BL
        }
        CGRect r = CGRectStandardize(CGRectMake(MIN(fixed.x, normalized.x), MIN(fixed.y, normalized.y),
                                                 fabs(normalized.x - fixed.x), fabs(normalized.y - fixed.y)));
        annotation.rect = r;
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    UITouch *touch = touches.anyObject;
    if (!touch) return;
    CGPoint p = [self clampedCanvasPoint:[touch locationInView:self]];

    if (_draggingExisting) {
        if (_editIndex < 0 || _editIndex >= (NSInteger)self.annotations.count) {
            // 手势中标注集被撤销/恢复替换：放弃本次编辑，不越界/不误改新标注。
            _draggingExisting = NO;
            _editChanged = NO;
            _editIndex = -1;
            _editHandle = -1;
            _editMagnifierPart = 0;
            return;
        }
        if (!_editChanged) {
            CGFloat dx = p.x - _gestureStartCanvas.x, dy = p.y - _gestureStartCanvas.y;
            if (hypot(dx, dy) < 1.0) return;
            _editChanged = YES;
            [self.delegate canvasWillChange:self];
        }
        CGRect oldDirty = [self canvasDirtyRectForAnnotation:
            self.annotations[(NSUInteger)_editIndex]];
        [self applyHandleDragToPoint:p];
        // 实时同步滑杆（字号/放大镜大小倍数随手势立即跟随）
        [self.delegate canvas:self didLiveEditAnnotation:
            self.annotations[(NSUInteger)_editIndex]];
        [self invalidateChangeFromRect:oldDirty
                                toRect:[self canvasDirtyRectForAnnotation:
            self.annotations[(NSUInteger)_editIndex]]];
        return;
    }

    if (_hasActive) {
        // 涂鸦只失效新线段附近，不随笔画变长扩大脏区。
        CGRect oldDirty;
        if (_active.kind == STAnnotationKindBrush && _active.points.count) {
            CGPoint last = STPointToCanvas(_active.points.lastObject.CGPointValue,
                                           self.bounds.size);
            oldDirty = CGRectMake(last.x - 2, last.y - 2, 4, 4);
        } else {
            oldDirty = [self canvasDirtyRectForAnnotation:_active];
        }
        [self updateActiveToCanvasPoint:p];
        [self invalidateChangeFromRect:oldDirty
                                toRect:[self canvasDirtyRectForAnnotation:_active]];
    }
}

- (STEditorAnnotation *)finalizeActiveAnnotation {
    STEditorAnnotation *annotation = _active;
    if (!annotation) return nil;
    CGSize size = self.bounds.size;
    if (annotation.kind == STAnnotationKindMagnifier) {
        CGRect aCanvas = STRectToCanvas(annotation.rect, size);
        BOOL defaultedA = NO;
        if (aCanvas.size.width < 24.0 || aCanvas.size.height < 18.0) {
            defaultedA = YES;
            // 点按/拖太小：生成默认 A 区（宽=滑杆大小）居中于落点
            CGFloat aw = MAX(40.0, MIN(size.width * 0.8, self.magnifierRadius));
            CGFloat ah = aw * 0.72;
            CGPoint c = STPointToCanvas(annotation.start, size);
            CGRect r = CGRectMake(MIN(MAX(0.0, c.x - aw / 2.0), MAX(0.0, size.width - aw)),
                                  MIN(MAX(0.0, c.y - ah / 2.0), MAX(0.0, size.height - ah)),
                                  aw, ah);
            annotation.rect = STRectToNormalized(r, size);
            aCanvas = r;
        }
        annotation.radius = aCanvas.size.width;
        CGSize bSize = STMagnifierBSize(aCanvas, annotation.strength, size);
        CGPoint bCenter = (defaultedA || (annotation.end.x == 0 && annotation.end.y == 0))
            ? STMagnifierDefaultBCenter(aCanvas, bSize, size)
            : STMagnifierClampedBCenter(STPointToCanvas(annotation.end, size), bSize, size);
        annotation.end = STPointToNormalized(bCenter, size);
        return annotation;
    }
    CGPoint s = STPointToCanvas(annotation.start, size);
    CGPoint e = STPointToCanvas(annotation.end, size);
    CGFloat minSide = MIN(size.width, size.height);

    if (annotation.kind == STAnnotationKindArrow) {
        if (hypot(e.x - s.x, e.y - s.y) < 10.0) return nil;
        if (self.arrowNumberingEnabled) {
            NSInteger maxSequence = 0;
            for (STEditorAnnotation *existing in self.annotations) {
                if (existing.kind == STAnnotationKindArrow && existing.sequenceNumber > maxSequence) {
                    maxSequence = existing.sequenceNumber;
                }
            }
            annotation.sequenceNumber = maxSequence + 1;
        } else {
            annotation.sequenceNumber = 0;
        }
        return annotation;
    }

    if (annotation.kind == STAnnotationKindRectangle || annotation.kind == STAnnotationKindHighlight || annotation.kind == STAnnotationKindMosaic) {
        CGRect r = STRectToCanvas(annotation.rect, size);
        if (CGRectGetWidth(r) < 9.0 || CGRectGetHeight(r) < 9.0) return nil;
        return annotation;
    }

    if (annotation.kind == STAnnotationKindBrush) {
        if (annotation.points.count == 0) return nil;
        CGPoint startN, endN;
        CGRect rectN;
        NSInteger recognized = STRecognizeShape(annotation.points, size, &startN, &endN, &rectN);
        if (recognized >= 0) {
            STEditorAnnotation *shape = [[STEditorAnnotation alloc] init];
            shape.kind = STAnnotationKindShape;
            shape.shapeKind = (STShapeKind)recognized;
            shape.color = annotation.color;
            shape.lineWidth = annotation.lineWidth;
            shape.thicknessScale = annotation.thicknessScale;
            shape.start = startN;
            shape.end = endN;
            shape.rect = rectN;
            shape.points = [annotation.points mutableCopy];
            return shape;
        }
        // StayShot keeps single tap dots as well as strokes.
        if (annotation.points.count == 1 || minSide > 0) return annotation;
    }
    return nil;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    UITouch *touch = touches.anyObject;
    CGPoint p = touch ? [self clampedCanvasPoint:[touch locationInView:self]] : _gestureStartCanvas;

    if (_textTapPending) {
        _textTapPending = NO;
        if (self.tool == STToolText && hypot(p.x - _textTapStartCanvas.x, p.y - _textTapStartCanvas.y) < 16.0) {
            [self.delegate canvas:self requestTextAtNormalizedPoint:_textTapNormalized];
        }
        return;
    }

    if (_draggingExisting) {
        CGRect oldDirty = (_editIndex >= 0 &&
            _editIndex < (NSInteger)self.annotations.count)
            ? [self canvasDirtyRectForAnnotation:self.annotations[(NSUInteger)_editIndex]]
            : CGRectNull;
        if (_editChanged && _editIndex >= 0 &&
            _editIndex < (NSInteger)self.annotations.count) {
            [self applyHandleDragToPoint:p];
            [self.delegate canvas:self didLiveEditAnnotation:
                self.annotations[(NSUInteger)_editIndex]];
            [self.delegate canvasDidChange:self];
        }
        CGRect newDirty = (_editIndex >= 0 &&
            _editIndex < (NSInteger)self.annotations.count)
            ? [self canvasDirtyRectForAnnotation:self.annotations[(NSUInteger)_editIndex]]
            : CGRectNull;
        _draggingExisting = NO;
        _editChanged = NO;
        _editIndex = -1;
        _editHandle = -1;
        _editMagnifierPart = 0;
        _editOriginalRadius = 0;
        [self invalidateChangeFromRect:oldDirty toRect:newDirty];
        return;
    }

    if (_hasActive) {
        BOOL wasHighlight = _active.kind == STAnnotationKindHighlight;
        CGRect oldDirty = [self canvasDirtyRectForAnnotation:_active];
        [self updateActiveToCanvasPoint:p];
        STEditorAnnotation *finished = [self finalizeActiveAnnotation];
        _active = nil;
        _hasActive = NO;
        _mosaicKeys = nil;
        if (finished) {
            [self.delegate canvasWillChange:self];
            [self.annotations addObject:finished];
            if (STAnnotationIsEditable(finished)) self.selectedIndex = (NSInteger)self.annotations.count - 1;
            [self.delegate canvasDidChange:self];
            [self invalidateChangeFromRect:oldDirty
                                    toRect:[self canvasDirtyRectForAnnotation:finished]];
        } else if (wasHighlight) {
            [self setNeedsDisplay]; // 面纱消失需整图失效（只画可见瓦片）
        } else {
            [self invalidateRect:oldDirty];
        }
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    BOOL wasActiveHighlight = _hasActive && _active.kind == STAnnotationKindHighlight;
    CGRect cancelDirty = _hasActive ? [self canvasDirtyRectForAnnotation:_active]
        : ((_editIndex >= 0 && _editIndex < (NSInteger)self.annotations.count)
            ? [self canvasDirtyRectForAnnotation:self.annotations[(NSUInteger)_editIndex]]
            : CGRectNull);
    if (_draggingExisting && _editChanged && _editIndex >= 0 &&
        _editIndex < (NSInteger)self.annotations.count) {
        STEditorAnnotation *annotation = self.annotations[(NSUInteger)_editIndex];
        if (annotation.kind == STAnnotationKindMagnifier) {
            // 系统打断手势（来电/第二指捏合等）：放大镜还原到手势前，
            // 不留半拖的 rect/end/倍数，并同步滑杆回原值。
            annotation.rect = _editOriginalRect;
            annotation.end = _editOriginalEnd;
            annotation.strength = _editOriginalStrength;
            annotation.radius = _editOriginalRadius;
            [self.delegate canvas:self didLiveEditAnnotation:annotation];
        }
        [self.delegate canvasDidChange:self];
    }
    _active = nil;
    _hasActive = NO;
    _draggingExisting = NO;
    _editChanged = NO;
    _editIndex = -1;
    _editHandle = -1;
    _editMagnifierPart = 0;
    _editOriginalRadius = 0;
    _mosaicKeys = nil;
    _textTapPending = NO;
    if (wasActiveHighlight) [self setNeedsDisplay];
    else {
        CGRect restoredDirty = (self.selectedIndex >= 0 &&
            self.selectedIndex < (NSInteger)self.annotations.count)
            ? [self canvasDirtyRectForAnnotation:
                self.annotations[(NSUInteger)self.selectedIndex]] : CGRectNull;
        [self invalidateChangeFromRect:cancelDirty toRect:restoredDirty];
    }
}

#pragma mark drawing

- (void)drawHandleAtPoint:(CGPoint)p radius:(CGFloat)radius {
    CGRect rect = CGRectMake(p.x - radius, p.y - radius, radius * 2.0, radius * 2.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:rect];
    // 实体红外圈 + 中心小白点；放大镜角热区见 handleAtPoint（屏幕 11pt，
    // 主体优先），其他工具保持 20 画布 pt。
    [STEditorAccentColor() setFill];
    [path fill];
    CGFloat core = radius * 0.42;
    [[UIColor whiteColor] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:
        CGRectMake(p.x - core, p.y - core, core * 2.0, core * 2.0)] fill];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;

    NSArray<STEditorAnnotation *> *annotations = [self.annotations copy];

    // 高亮面纱不在画布里画：独立叠图层 STHighlightVeilView 在底图
    // 与本画布之间（叠加效果，不重绘原图）。打码在画布上补盖等效
    // 面纱，放大镜不受高亮影响不补盖；正在拉的高亮也算。
    NSMutableArray<STEditorAnnotation *> *highlights = [NSMutableArray array];
    for (STEditorAnnotation *annotation in annotations) {
        if (annotation.kind == STAnnotationKindHighlight) [highlights addObject:annotation];
    }
    if (_hasActive && _active.kind == STAnnotationKindHighlight) [highlights addObject:_active];
    CGRect clipRect = CGRectIntersection(rect, self.bounds);
    if (CGRectIsEmpty(clipRect)) return;

    STEditorImageSampler *sampler = self.sampler;
    UIImage *baseImage = self.baseImage;
    UIImage *veilMask = nil;
    if (highlights.count && self.shellImage.CGImage) {
        if (!_veilMask || _veilMaskShell != self.shellImage ||
            ![_veilMaskQuad isEqualToArray:self.frameQuadNormalized ?: @[]] ||
            !CGSizeEqualToSize(_veilMaskSize, size)) {
            _veilMask = STHighlightVeilMaskImage(self.shellImage,
                                                 self.frameQuadNormalized, size);
            _veilMaskShell = self.shellImage;
            _veilMaskQuad = [self.frameQuadNormalized copy];
            _veilMaskSize = size;
        }
        veilMask = _veilMask;
    }
    CGFloat previewScale = self.contentScaleFactor;
    // 放大镜最后画：B 区恒亮，不被后加的打码补盖面纱盖住。保存同序。
    for (NSInteger pass = 0; pass < 2; pass++) {
        for (STEditorAnnotation *annotation in annotations) {
            if (annotation.kind == STAnnotationKindHighlight) continue;
            if ((annotation.kind == STAnnotationKindMagnifier) != (pass == 1)) continue;
            CGRect dirty = [self canvasDirtyRectForAnnotation:annotation];
            if (!CGRectIsNull(dirty) && !CGRectIntersectsRect(dirty, clipRect)) continue;
            STDrawAnnotation(ctx, annotation, size, sampler, baseImage,
                             clipRect, YES, previewScale, highlights, self.frameQuadNormalized, veilMask);
        }
        STEditorAnnotation *active = _hasActive ? _active : nil;
        if (active && active.kind != STAnnotationKindHighlight &&
            ((active.kind == STAnnotationKindMagnifier) == (pass == 1))) {
            CGRect dirty = [self canvasDirtyRectForAnnotation:active];
            if (CGRectIsNull(dirty) || CGRectIntersectsRect(dirty, clipRect))
                STDrawAnnotation(ctx, active, size, sampler, baseImage,
                                 clipRect, YES, previewScale, highlights, self.frameQuadNormalized, veilMask);
        }
    }

    if (self.selectedIndex >= 0 && self.selectedIndex < (NSInteger)annotations.count && !_hasActive) {
        STEditorAnnotation *selected = annotations[(NSUInteger)self.selectedIndex];
        NSArray<NSValue *> *handles = [self handlesForAnnotation:selected];
        // 手柄固定屏幕尺寸（直径约 11pt），不随图片缩放放大；
        // 画布被 transform 缩放，半径按倍数反比。热区 20pt 不变。
        CGFloat handleRadius = 5.5 / MAX(1.0, self.displayZoomScale);
        for (NSValue *value in handles) {
            CGPoint hp = value.CGPointValue;
            if (CGRectContainsPoint(CGRectInset(clipRect, -handleRadius, -handleRadius), hp))
                [self drawHandleAtPoint:hp radius:handleRadius];
        }
    }
}

@end

@implementation STHighlightVeilView {
    BOOL _showingVeil;
    BOOL _baseTakeover;
    UIImage *_tintImage;
    UIImage *_tintShell;
    UIImage *_tintBase;
    NSArray<NSNumber *> *_tintQuad;
    CGSize _tintPixelSize;
    UIImage *_veilMask;
    UIImage *_veilMaskShell;
    NSArray<NSNumber *> *_veilMaskQuad;
    CGSize _veilMaskSize;
    CGSize _lastBoundsSize;
}
+ (Class)layerClass { return [STCanvasTiledLayer class]; }
- (BOOL)showingVeil { return _showingVeil; }
- (void)setQuadNormalized:(NSArray<NSNumber *> *)quadNormalized {
    if (_quadNormalized == quadNormalized ||
        [_quadNormalized isEqualToArray:quadNormalized ?: @[]]) return;
    _quadNormalized = [quadNormalized copy];
    _tintImage = nil; _veilMask = nil;
    [self setNeedsDisplay]; // 换壳面纱几何变，整幅失效不残留旧壳灰层
}
- (void)setShellImage:(UIImage *)shellImage {
    if (_shellImage == shellImage) return;
    _shellImage = shellImage;
    _tintImage = nil; _tintShell = nil; _tintBase = nil; _veilMask = nil;
    _tintPixelSize = CGSizeZero;
    [self syncBaseVisibility];
    // 换壳无条件整幅失效：旧壳面纱/阴影瓦片不残留（不看 showingVeil，
    // 它只在 drawRect 里更新，时序上可能还没置位）。
    [self setNeedsDisplay];
}
- (void)setBaseImage:(UIImage *)baseImage {
    if (_baseImage == baseImage) return;
    _baseImage = baseImage;
    // 色调图依赖底图 alpha，换底图必须清色调缓存。
    _tintImage = nil; _tintShell = nil; _tintBase = nil;
    _tintPixelSize = CGSizeZero;
    [self syncBaseVisibility];
    [self setNeedsDisplay];
}
- (BOOL)hasHighlight {
    if ([self.canvas activeHighlightAnnotation]) return YES;
    for (STEditorAnnotation *annotation in self.canvas.annotations)
        if (annotation.kind == STAnnotationKindHighlight) return YES;
    return NO;
}
- (BOOL)needsBaseTakeover {
    if (![self hasHighlight] || !self.baseImage.CGImage) return NO;
    return self.shellImage.CGImage != nil ||
           STEditorImageHasAlpha(self.baseImage);
}
- (void)syncBaseVisibility {
    BOOL takeover = [self needsBaseTakeover];
    if (takeover == _baseTakeover) {
        if (self.imageViewToHide.hidden != takeover)
            self.imageViewToHide.hidden = takeover;
        return;
    }
    _baseTakeover = takeover;
    self.imageViewToHide.hidden = takeover;
    self.layer.shadowOpacity = takeover ? self.baseShadowOpacity : 0.0f;
    [self setNeedsDisplay]; // 翻转首帧整幅：接管画底图/退出清残留
}
- (UIImage *)shellTintImageForBoundsSize:(CGSize)size {
    UIImage *shell = self.shellImage;
    if (!shell.CGImage || size.width <= 0 || size.height <= 0) return nil;
    CGFloat factor = self.contentScaleFactor > 0 ? self.contentScaleFactor : 1.0;
    CGFloat longest = MAX(size.width, size.height);
    if (longest * factor > 2048.0) factor = 2048.0 / longest;
    factor = MIN(factor, MIN((CGFloat)CGImageGetWidth(shell.CGImage) / size.width,
                             (CGFloat)CGImageGetHeight(shell.CGImage) / size.height));
    if (factor <= 0) return nil;
    CGSize pixelSize = CGSizeMake(MAX(1.0, llround(size.width * factor)),
                                  MAX(1.0, llround(size.height * factor)));
    if (_tintImage && _tintShell == shell && _tintBase == self.baseImage &&
        [_tintQuad isEqualToArray:self.quadNormalized ?: @[]] &&
        CGSizeEqualToSize(_tintPixelSize, pixelSize))
        return _tintImage;
    UIImage *tint = STHighlightShellTintImage(
        shell, self.baseImage, pixelSize,
        CGRectMake(0, 0, pixelSize.width, pixelSize.height),
        self.quadNormalized);
    if (tint) {
        _tintImage = tint; _tintShell = shell; _tintBase = self.baseImage;
        _tintQuad = [self.quadNormalized copy];
        _tintPixelSize = pixelSize;
    }
    return tint;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (!CGSizeEqualToSize(size, _lastBoundsSize)) {
        CGRect oldRect = CGRectMake(0, 0, _lastBoundsSize.width,
                                    _lastBoundsSize.height);
        _lastBoundsSize = size;
        // 本层 masksToBounds=NO（阴影溢出），换壳 bounds 变小/变矮时
        // 旧 bounds 区域的面纱瓦片与阴影不在新 bounds 失效范围内，
        // 按新旧并集失效清残留。
        [self.layer setNeedsDisplayInRect:CGRectUnion(oldRect, self.bounds)];
        [self setNeedsDisplay];
    }
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        CATiledLayer *tiled = (CATiledLayer *)self.layer;
        tiled.tileSize = CGSizeMake(256, 256);
        tiled.levelsOfDetail = 4;
        tiled.levelsOfDetailBias = 0;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.clipsToBounds = NO;
        self.layer.masksToBounds = NO;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.0f;
        self.layer.shadowRadius = 18;
        self.layer.shadowOffset = CGSizeMake(0, 7);
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (UIImage *)veilMaskForSize:(CGSize)size {
    if (!self.shellImage.CGImage) return nil;
    if (!_veilMask || _veilMaskShell != self.shellImage ||
        ![_veilMaskQuad isEqualToArray:self.quadNormalized ?: @[]] ||
        !CGSizeEqualToSize(_veilMaskSize, size)) {
        _veilMask = STHighlightVeilMaskImage(self.shellImage,
                                             self.quadNormalized, size);
        _veilMaskShell = self.shellImage;
        _veilMaskQuad = [self.quadNormalized copy];
        _veilMaskSize = size;
    }
    return _veilMask;
}
- (void)clipOutsideHoles:(NSArray<STEditorAnnotation *> *)highlights
                    size:(CGSize)size {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat minSide = MIN(size.width, size.height);
    for (STEditorAnnotation *highlight in highlights) {
        CGRect hole = CGRectIntersection(
            STRectToCanvas(highlight.rect, size), self.bounds);
        if (CGRectIsEmpty(hole)) continue;
        CGFloat radius = MIN(highlight.cornerRadius * minSide,
                             MIN(hole.size.width, hole.size.height) / 2.0);
        CGContextAddRect(ctx, self.bounds);
        if (radius > 0.5) {
            UIBezierPath *holePath =
                [UIBezierPath bezierPathWithRoundedRect:hole
                                           cornerRadius:radius];
            CGContextAddPath(ctx, holePath.CGPath);
        } else {
            CGContextAddRect(ctx, hole);
        }
        CGContextEOClip(ctx);
    }
}
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;
    NSMutableArray<STEditorAnnotation *> *highlights = [NSMutableArray array];
    for (STEditorAnnotation *annotation in [self.canvas.annotations copy]) {
        if (annotation.kind == STAnnotationKindHighlight)
            [highlights addObject:annotation];
    }
    STEditorAnnotation *active = [self.canvas activeHighlightAnnotation];
    if (active) [highlights addObject:active];
    _showingVeil = highlights.count > 0;
    [self syncBaseVisibility];
    if (!highlights.count) return;
    CGFloat veil = STHighlightAlphaForAnnotations(highlights);
    if (_baseTakeover) {
        // 瓦片内先画底图再洞外 atop 壳色调图/黑面纱，与保存同公式：
        // 壳本体不灰、只压壳内原图、透明区仍透明。
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, rect);
        [self.baseImage drawInRect:self.bounds];
        STClipToHighlightVeilGeometry(ctx, self.quadNormalized, size,
                                      [self veilMaskForSize:size]);
        [self clipOutsideHoles:highlights size:size];
        UIImage *tint = [self shellTintImageForBoundsSize:size];
        if (tint) {
            [tint drawInRect:self.bounds
                   blendMode:kCGBlendModeSourceAtop alpha:veil];
        } else {
            CGContextSetBlendMode(ctx, kCGBlendModeSourceAtop);
            CGContextSetFillColorWithColor(ctx,
                [UIColor colorWithWhite:0 alpha:veil].CGColor);
            CGContextFillRect(ctx, self.bounds);
        }
        CGContextRestoreGState(ctx);
        return;
    }
    CGContextSaveGState(ctx);
    STClipToHighlightVeilGeometry(ctx, self.quadNormalized, size, nil);
    CGContextSetFillColorWithColor(ctx,
        [UIColor colorWithWhite:0 alpha:veil].CGColor);
    CGContextFillRect(ctx, rect);
    CGContextSetBlendMode(ctx, kCGBlendModeClear);
    CGContextSetFillColorWithColor(ctx,
        [UIColor colorWithWhite:0 alpha:1].CGColor);
    CGFloat minSide = MIN(size.width, size.height);
    for (STEditorAnnotation *highlight in highlights) {
        CGRect hole = CGRectIntersection(
            STRectToCanvas(highlight.rect, size), self.bounds);
        if (CGRectIsEmpty(hole) ||
            !CGRectIntersectsRect(CGRectInset(hole, -2, -2), rect))
            continue;
        CGFloat radius = MIN(highlight.cornerRadius * minSide,
                             MIN(hole.size.width, hole.size.height) / 2.0);
        UIBezierPath *holePath = radius > 0.5
            ? [UIBezierPath bezierPathWithRoundedRect:hole cornerRadius:radius]
            : [UIBezierPath bezierPathWithRect:hole];
        CGContextAddPath(ctx, holePath.CGPath);
        CGContextFillPath(ctx);
    }
    CGContextRestoreGState(ctx);
}
@end

// ---------------------------------------------------------------- renderer
// shellImage 非空 = image 是带壳合成图（或其裁切图），壳图与 image
// 同画布对齐：高亮面纱改画壳色调图，只压壳内原图、半透明壳本体
// 不灰、透明区不变灰，与呈现层 STHighlightVeilView 同口径。nil 走
// 普通黑 atop 面纱（同样保 alpha）。
static UIImage *STEditorRenderImage(UIImage *image, NSArray<STEditorAnnotation *> *annotations,
                                    UIImage *shellImage,
                                    NSArray<NSNumber *> *quadNormalized) {
    if (!image || !image.CGImage || image.size.width <= 0 || image.size.height <= 0) return nil;
    if (annotations.count == 0) return image;
    CGSize size = image.size;
    CGRect full = CGRectMake(0, 0, size.width, size.height);
    NSMutableArray<STEditorAnnotation *> *highlights = [NSMutableArray array];
    BOOL needsSampler = NO;
    for (STEditorAnnotation *annotation in annotations) {
        if (annotation.kind == STAnnotationKindHighlight) [highlights addObject:annotation];
        if (annotation.kind == STAnnotationKindMosaic) needsSampler = YES;
    }
    STEditorImageSampler *renderSampler = needsSampler ? [[STEditorImageSampler alloc] initWithImage:image] : nil;
    CGFloat highlightAlpha = STHighlightAlphaForAnnotations(highlights);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = !STEditorImageHasAlpha(image); // 透明底保留，不垫黑
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *veilMask = highlights.count
        ? STHighlightVeilMaskImage(shellImage, quadNormalized, size) : nil;
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
        CGContextRef ctx = rendererContext.CGContext;
        [image drawInRect:full];
        if (highlights.count) {
            CGFloat minSide = MIN(size.width, size.height);
            CGContextSaveGState(ctx);
            STClipToHighlightVeilGeometry(ctx, quadNormalized, size, veilMask);
            // 洞外 EOClip 后 SourceAtop 压面纱，与呈现接管模式同公式，
            // 不再 Clear 挖洞重绘底图（面纱是叠加效果）。
            for (STEditorAnnotation *highlight in highlights) {
                CGRect hole = CGRectIntersection(STRectToCanvas(highlight.rect, size), full);
                if (CGRectIsEmpty(hole)) continue;
                CGFloat radius = MIN(highlight.cornerRadius * minSide, MIN(hole.size.width, hole.size.height) / 2.0);
                CGContextAddRect(ctx, full);
                if (radius > 0.5) {
                    UIBezierPath *holePath = [UIBezierPath bezierPathWithRoundedRect:hole cornerRadius:radius];
                    CGContextAddPath(ctx, holePath.CGPath);
                } else {
                    CGContextAddRect(ctx, hole);
                }
                CGContextEOClip(ctx);
            }
            if (!STDrawHighlightShellTint(ctx, shellImage, image, size, highlightAlpha, quadNormalized)) {
                CGContextSetBlendMode(ctx, kCGBlendModeSourceAtop);
                CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0 alpha:highlightAlpha].CGColor);
                CGContextFillRect(ctx, full);
            }
            CGContextRestoreGState(ctx);
        }
        // 放大镜最后画，与画布呈现同序；打码补盖面纱不双重压暗底图。
        for (NSInteger pass = 0; pass < 2; pass++) {
            for (STEditorAnnotation *annotation in annotations) {
                if ((annotation.kind == STAnnotationKindMagnifier) != (pass == 1)) continue;
                STDrawAnnotation(ctx, annotation, size, renderSampler, image,
                                 CGRectNull, NO, 1.0, highlights, quadNormalized, veilMask);
            }
        }
    }];
}

// ---------------------------------------------------------------- 标注坐标映射（套壳独立层）
// 编辑标注独立于套壳层（主人定，与截图工具一致）：套壳底图永远是
// 干净原图的合成，标注不烘进底图、整批活在画布上；套壳/换壳/取消
// 套壳只把标注在原图坐标与套壳图坐标间仿射映射（开口矩形），编辑
// 特效不丢、高亮面纱永远只有一层（烘死再拉高亮会叠层变更暗）。
// 落在开口外的点不钳制：取消套壳后自然在画布外，换回套壳又回来。
static NSArray<STEditorAnnotation *> *STEditorMapAnnotations(
        NSArray<STEditorAnnotation *> *annotations, CGRect hole,
        CGSize framedSize, CGSize sourceSize, BOOL toFramed) {
    if (!annotations.count) return @[];
    if (hole.size.width <= 0 || hole.size.height <= 0 ||
        framedSize.width <= 0 || framedSize.height <= 0 ||
        sourceSize.width <= 0 || sourceSize.height <= 0)
        return nil;
    // 线宽/字号/圆角归一化口径随 minSide 变：按内容缩放折算，往返不漂移。
    double kx = hole.size.width * framedSize.width / sourceSize.width;
    double ky = hole.size.height * framedSize.height / sourceSize.height;
    double k = (kx > 0 && ky > 0) ? sqrt(kx * ky) : 1.0;
    CGFloat lineFactor = (CGFloat)(MIN(framedSize.width, framedSize.height) /
                                   (MIN(sourceSize.width, sourceSize.height) * k));
    if (!(lineFactor > 0) || !isfinite(lineFactor)) lineFactor = 1.0;
    CGPoint (^mapPoint)(CGPoint) = ^CGPoint(CGPoint p) {
        return toFramed
            ? CGPointMake(hole.origin.x + p.x * hole.size.width,
                          hole.origin.y + p.y * hole.size.height)
            : CGPointMake((p.x - hole.origin.x) / hole.size.width,
                          (p.y - hole.origin.y) / hole.size.height);
    };
    for (STEditorAnnotation *annotation in annotations) {
        annotation.start = mapPoint(annotation.start);
        annotation.end = mapPoint(annotation.end);
        if (annotation.rect.size.width > 0 && annotation.rect.size.height > 0) {
            CGRect r = CGRectStandardize(annotation.rect);
            CGPoint a = mapPoint(r.origin);
            CGPoint b = mapPoint(CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r)));
            annotation.rect = CGRectMake(MIN(a.x, b.x), MIN(a.y, b.y),
                                         fabs(b.x - a.x), fabs(b.y - a.y));
        }
        if (annotation.points.count) {
            NSMutableArray<NSValue *> *points =
                [NSMutableArray arrayWithCapacity:annotation.points.count];
            for (NSValue *value in annotation.points)
                [points addObject:[NSValue valueWithCGPoint:
                    mapPoint(value.CGPointValue)]];
            annotation.points = points;
        }
        if (annotation.cellRects.count) {
            NSMutableArray<NSValue *> *cells =
                [NSMutableArray arrayWithCapacity:annotation.cellRects.count];
            for (NSValue *value in annotation.cellRects) {
                CGRect r = CGRectStandardize(value.CGRectValue);
                CGPoint a = mapPoint(r.origin);
                CGPoint b = mapPoint(CGPointMake(CGRectGetMaxX(r),
                                                 CGRectGetMaxY(r)));
                [cells addObject:[NSValue valueWithCGRect:
                    CGRectMake(MIN(a.x, b.x), MIN(a.y, b.y),
                               fabs(b.x - a.x), fabs(b.y - a.y))]];
            }
            annotation.cellRects = cells;
        }
        annotation.lineWidth *= toFramed ? (1.0 / lineFactor) : lineFactor;
        annotation.cornerRadius *= toFramed ? (1.0 / lineFactor) : lineFactor;
        if (annotation.kind == STAnnotationKindMagnifier)
            annotation.radius = annotation.rect.size.width *
                (toFramed ? framedSize.width : sourceSize.width);
        annotation.magnifierPreviewCache = nil;
        annotation.magnifierPreviewCacheKey = nil;
        annotation.pointsBoundsCache = CGRectZero;
        annotation.pointsBoundsCacheCount = 0;
    }
    return annotations;
}

// 当前选定素材的套壳几何：真机素材走 SSFrameRenderer manifest 几何；
// 合成模板开口 = pad 内缩矩形（与 SSApplyFrameTemplate 同式），无壳图。
static BOOL STEditorFrameGeometryForFile(NSString *file, CGSize sourceSize,
                                         CGRect *outHole,
                                         CGSize *outFramedSize) {
    if (!file.length || sourceSize.width <= 0 || sourceSize.height <= 0)
        return NO;
    if ([file hasPrefix:@"template:"]) {
        CGFloat w = sourceSize.width, h = sourceSize.height;
        CGFloat pad = MAX(24.0, round(w * 0.045));
        CGSize framed = CGSizeMake(w + pad * 2, h + pad * 2);
        if (outHole) *outHole = CGRectMake(pad / framed.width,
                                           pad / framed.height,
                                           w / framed.width,
                                           h / framed.height);
        if (outFramedSize) *outFramedSize = framed;
        return YES;
    }
    return SSMockupGeometry(file, sourceSize, outHole, outFramedSize);
}

// ---------------------------------------------------------------- editor state
// 套壳全分辨率后台任务：预览小图先上屏，全图在此单飞计算。
// 保存/复制调用 fullImageForDelivery 等待全图（不降质）；取消套壳
// 只置 cancelled 让后台尽早放弃，本身不等。取消后重做回到套壳态
// 再保存时，delivery 会清掉 cancelled 重新计算，不会交付小图。
@class STEditorFrameFullJob;
typedef UIImage *(^STEditorFrameComputeBlock)(STEditorFrameFullJob *job);
@interface STEditorFrameFullJob : NSObject
@property(nonatomic) BOOL cancelled;
@property(nonatomic) BOOL backgroundClaimed;
- (instancetype)initWithCompute:(STEditorFrameComputeBlock)compute;
- (UIImage *)fullImage;            // 后台：cancelled 时放弃返回 nil
- (UIImage *)fullImageForDelivery; // 保存/复制：必等全图，必要时重算
- (UIImage *)peekFullImage;        // 非阻塞：未就绪返回 nil
@end
@implementation STEditorFrameFullJob {
    STEditorFrameComputeBlock _compute;
    NSLock *_lock;
    UIImage *_fullImage;
    BOOL _computed;
    BOOL _ready;
}
- (instancetype)initWithCompute:(STEditorFrameComputeBlock)compute {
    if ((self = [super init])) {
        _compute = [compute copy];
        _lock = [NSLock new];
    }
    return self;
}
- (UIImage *)computeLocked {
    UIImage *output = _compute ? _compute(self) : nil;
    _fullImage = output;
    _computed = YES;
    _ready = output != nil;
    return output;
}
- (UIImage *)fullImage {
    [_lock lock];
    UIImage *output = _computed ? _fullImage
        : (self.cancelled ? nil : [self computeLocked]);
    [_lock unlock];
    return output;
}
- (UIImage *)fullImageForDelivery {
    [_lock lock];
    self.cancelled = NO;
    UIImage *output = (_computed && _fullImage) ? _fullImage
                                                : [self computeLocked];
    [_lock unlock];
    return output;
}
- (UIImage *)peekFullImage {
    if (!_ready) return nil;
    [_lock lock];
    UIImage *output = _fullImage;
    [_lock unlock];
    return output;
}
@end

@interface STEditorSnapshot : NSObject
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,copy) NSString *fullResolutionBaseImagePath;
@property(nonatomic) BOOL baseImageIsSourcePreview;
@property(nonatomic,copy) NSArray<STEditorAnnotation *> *annotations;
@property(nonatomic) BOOL framed;
@property(nonatomic,copy) NSString *mockupFile;
@property(nonatomic) BOOL sourceIsRegion;  // 撤销/重做后套壳仍走对的区域/整屏路径
@property(nonatomic) BOOL watermarkBaked;  // 水印已烘进底图，再套壳不重复叠水印
@property(nonatomic,strong) STEditorSnapshot *preFrameSnapshot;
@property(nonatomic,strong) STEditorImageSampler *sampler; // 取消套壳/撤销直接复用，不在主线程重建
@property(nonatomic,strong) UIImage *framedFullImage;      // 撤销/重做回套壳态仍有全图
@property(nonatomic,strong) STEditorFrameFullJob *frameJob;
@property(nonatomic,strong) UIImage *framedShellImage; // 底图含壳时的壳图（同画布对齐），高亮只压壳内原图；裁切后为同比例裁过的壳图
@property(nonatomic) CGRect frameHoleNormalized;      // 套壳开口归一化矩形，换壳/取消时标注坐标映射用
@property(nonatomic,copy) NSArray<NSNumber *> *frameQuadNormalized; // 面纱几何四角（cfg quad/manifest/自适应 quad）
// 样式全集：滑杆/取色改选中标注后撤销，滑杆值与颜色一并回到改前。
@property(nonatomic,copy) NSArray<UIColor *> *toolColors;
@property(nonatomic,copy) NSArray<NSNumber *> *thicknessValues;
@property(nonatomic) CGFloat highlightStrength;
@property(nonatomic) CGFloat highlightCornerRadius;
@property(nonatomic) CGFloat rectCornerRadius;
@property(nonatomic) CGFloat mosaicStrength;
@property(nonatomic) CGFloat magnifierSize;
@property(nonatomic) CGFloat magnifierZoom;
@property(nonatomic) BOOL arrowNumberingEnabled;
@end
@implementation STEditorSnapshot
@end

static UIImage *STEditorNormalize(UIImage *image) {
    if (!image.CGImage) return nil;
    CGFloat w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    if (w <= 0 || h <= 0) return nil;
    // 已是 scale=1 正方向像素图：原样保留（透明与像素都不动，也省一次全图重绘）。
    if (image.scale == 1.0 && image.imageOrientation == UIImageOrientationUp) return image;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1; fmt.opaque = !STEditorImageHasAlpha(image); // 透明底保留，不垫黑
    fmt.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h) format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake(0, 0, w, h)];
    }];
}

// 底图分块视图：长图只栅格化可见瓦片，每块只裁底图对应小块绘制，
// 不把整张长图上传成一整块纹理/backing。标注在独立画布层，改标注
// 不重绘底图；底图只在换图/缩放档变化时重绘可见块。
@interface STZoomImageView : UIView
@property(nonatomic,strong) UIImage *image;
- (instancetype)initWithImage:(UIImage *)image;
@end
@implementation STZoomImageView
+ (Class)layerClass { return [STCanvasTiledLayer class]; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        CATiledLayer *tiled = (CATiledLayer *)self.layer;
        tiled.tileSize = CGSizeMake(256, 256);
        tiled.levelsOfDetail = 4; // 缩小看整张长图时用低清瓦片，不全图栅格化
        tiled.levelsOfDetailBias = 0;
        self.contentMode = UIViewContentModeRedraw;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
    }
    return self;
}
- (instancetype)initWithImage:(UIImage *)image {
    if ((self = [self initWithFrame:CGRectZero])) _image = image;
    return self;
}
- (void)setImage:(UIImage *)image {
    if (_image == image) return;
    _image = image;
    [self setNeedsDisplay];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    // 固定 shadowPath，避免阴影按整图 alpha 逐块计算。
    self.layer.shadowPath = [UIBezierPath bezierPathWithRect:self.bounds].CGPath;
}
- (void)drawRect:(CGRect)rect {
    UIImage *image = _image;
    if (!image.CGImage) return;
    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;
    CGRect clip = CGRectIntersection(rect, bounds);
    if (CGRectIsEmpty(clip)) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    if (image.imageOrientation != UIImageOrientationUp) {
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, clip);
        [image drawInRect:bounds];
        CGContextRestoreGState(ctx);
        return;
    }
    // 只裁当前瓦片对应的底图小块（外扩 2px 防块间缝）。
    CGFloat pxW = (CGFloat)CGImageGetWidth(image.CGImage);
    CGFloat pxH = (CGFloat)CGImageGetHeight(image.CGImage);
    CGFloat sx = pxW / bounds.size.width, sy = pxH / bounds.size.height;
    CGRect src = CGRectIntegral(CGRectInset(
        CGRectMake(clip.origin.x * sx, clip.origin.y * sy,
                   clip.size.width * sx, clip.size.height * sy), -2, -2));
    src = CGRectIntersection(src, CGRectMake(0, 0, pxW, pxH));
    if (CGRectIsEmpty(src)) return;
    CGImageRef cropped = CGImageCreateWithImageInRect(image.CGImage, src);
    if (!cropped) return;
    CGRect dest = CGRectMake(src.origin.x / sx, src.origin.y / sy,
                             src.size.width / sx, src.size.height / sy);
    UIImage *tile = [UIImage imageWithCGImage:cropped scale:1
                                  orientation:UIImageOrientationUp];
    CGImageRelease(cropped);
    [tile drawInRect:dest];
}
@end

@interface STToolButton : UIButton
@property(nonatomic,strong) UIImageView *iconView;
@property(nonatomic,strong) UILabel *captionLabel;
@property(nonatomic,strong) UIView *selectionBackground;
@property(nonatomic) BOOL lightForeground;   // 冻结模式：未选中的图标/文字也用白色（背景已压暗）
@property(nonatomic) BOOL toolSelected;      // 选中态：图标放大上移站起、背景块跟随加高（槽位加宽/加高由工具栏布局负责）
- (void)playPressFeedback;
@end
@implementation STToolButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        // 圆角背景块常驻（参考图：浅灰块+深灰双调图标）；选中时背景块加深，
        // 图标同时放大上移站起、背景块跟随加高、槽位加宽挤开左右邻居（故意效果）。
        _selectionBackground = [[UIView alloc] init];
        _selectionBackground.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
            return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithRed:0.17 green:0.17 blue:0.19 alpha:1.0] : [UIColor colorWithRed:0.91 green:0.91 blue:0.925 alpha:1.0];
        }];
        _selectionBackground.userInteractionEnabled = NO;
        _selectionBackground.layer.cornerRadius = 12.0;
        _selectionBackground.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_selectionBackground];
        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.userInteractionEnabled = NO;
        [self addSubview:_iconView];
        _captionLabel = [[UILabel alloc] init];
        _captionLabel.textAlignment = NSTextAlignmentCenter;
        _captionLabel.font = [UIFont systemFontOfSize:8.0 weight:UIFontWeightSemibold];
        _captionLabel.adjustsFontSizeToFitWidth = YES;
        _captionLabel.minimumScaleFactor = 0.62;
        _captionLabel.userInteractionEnabled = NO;
        [self addSubview:_captionLabel];
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 12.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    return self;
}
// 按钮尺寸只由工具栏槽位 frame 决定（选中槽位加宽、邻居让位，总宽不变），
// 禁止 UIButton 按 title/image 的 intrinsic 尺寸参与布局，否则宽度会失控。
- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, UIViewNoIntrinsicMetric);
}
- (void)playPressFeedback {
    // 按压反馈只缩小再回到原尺寸：临界阻尼（damping 1.0）不过冲，transform 永不超过 1.0。
    // 只清 transform 动画不清全部：站起/让位的 frame 弹簧在同一 layer 上，
    // removeAllAnimations 会把选中动画打断成瞬间跳变。
    [self.layer removeAnimationForKey:@"transform"];
    [UIView animateWithDuration:0.08 delay:0.0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.22 delay:0.0 usingSpringWithDamping:1.0 initialSpringVelocity:0.0
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
            self.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    // 背景块严格正方形：未选 32×32、选中 42×42，底边齐平（距槽位下沿
    // 文字高+间距+1），选中向上长高站起；图标在块内水平垂直居中；
    // 文字在块正下方居中，选中前后位置不动，整排基线对齐。
    // h=61 时：未选块 y=15..47、选中块 y=5..47、文字 y=50..60。
    CGFloat tileSize = self.toolSelected ? kSTToolSelectedTileSize : kSTToolTileSize;
    CGFloat iconSize = self.toolSelected ? kSTToolSelectedIconSize : kSTToolIconSize;
    CGFloat captionTop = h - 1.0 - kSTToolCaptionHeight;
    CGFloat tileBottom = captionTop - kSTToolCaptionGap;
    CGFloat tileTop = tileBottom - tileSize;
    CGFloat tileX = (w - tileSize) / 2.0;
    self.selectionBackground.frame = CGRectMake(tileX, tileTop, tileSize, tileSize);
    self.selectionBackground.layer.cornerRadius = tileSize * 0.30;
    self.iconView.frame = CGRectMake(tileX + (tileSize - iconSize) / 2.0,
                                     tileTop + (tileSize - iconSize) / 2.0,
                                     iconSize, iconSize);
    self.captionLabel.frame = CGRectMake(0, captionTop, w, kSTToolCaptionHeight);
}
- (void)setIcon:(UIImage *)icon title:(NSString *)title color:(UIColor *)color selected:(BOOL)selected enabled:(BOOL)enabled {
    // 选中加深背景块 + 背景块与图标一起放大站起；图标/文字颜色选中前后不变。
    // 槽位加宽/邻居让位由工具栏布局在同一弹簧动画里改 frame，本方法只记状态。
    _toolSelected = selected;
    self.selected = selected;
    UIColor *fg = self.lightForeground ? UIColor.whiteColor : [UIColor colorWithRed:0.27 green:0.27 blue:0.27 alpha:1.0];
    // 底砖=工具主色半透明（未选 16%、选中 34%+主色描边），字形主色双调；
    // 深浅模式同一套半透明主色都搭。标题保持中性色可读。
    self.selectionBackground.backgroundColor = [color colorWithAlphaComponent:selected ? 0.34 : 0.16];
    self.selectionBackground.layer.borderWidth = selected ? 1.5 : 0.0;
    self.selectionBackground.layer.borderColor = [color colorWithAlphaComponent:0.65].CGColor;
    self.iconView.image = icon;
    self.iconView.tintColor = color;
    self.captionLabel.text = title;
    self.captionLabel.textColor = fg;
    self.backgroundColor = UIColor.clearColor;
    self.enabled = enabled;
    self.alpha = enabled ? 1.0 : 0.32;
    // 选中切换要重排图标几何；工具栏在弹簧动画块内 layoutIfNeeded 使其平滑过渡，
    // 无动画路径（首帧/尺寸变化）则下一次布局直接落位。不动 transform，
    // 按压反馈动画由 playPressFeedback 独占并最终回到 identity。
    [self setNeedsLayout];
}
@end

// ---------------------------------------------------------------- crop overlay
@class STCropOverlayView;
@protocol STCropOverlayViewDelegate <NSObject>
- (void)cropOverlayDidChange:(STCropOverlayView *)overlay;
@end

// 裁切选择框：四角/四边拖拽缩放、框内拖动平移、九宫格参考线。
@interface STCropOverlayView : UIView
@property(nonatomic,weak) id<STCropOverlayViewDelegate> delegate;
@property(nonatomic) CGRect cropRect;      // 自身 bounds 坐标（=图片显示矩形坐标）
@property(nonatomic) CGFloat aspectRatio;  // 宽/高；0 = 自由
// 本视图挂在 stageView 内与底图同 center/transform，bounds 即图片
// 显示矩形：捏合/平移时框跟图走，归一化范围不变，框内与框外暗区
// 不可能错位。线宽/把手/热区按 displayZoomScale 反比补偿，屏幕恒定。
@property(nonatomic) CGFloat displayZoomScale;
- (void)setAspectRatioPreservingCenter:(CGFloat)ratio;
- (CGRect)normalizedCropRect;
@end

@implementation STCropOverlayView {
    NSInteger _dragHandle;   // 0 无，1..4 四角（左上/右上/右下/左下），5..8 四边（上/右/下/左），9 拖动整框
    CGPoint _touchStart;
    CGRect _startRect;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        // 必须收多指：裁切中双指捏合/双指平移靠 stageClip 上的手势
        // 识别器，关多指第二根手指进不来，捏合永远不触发。
        self.multipleTouchEnabled = YES;
        _displayZoomScale = 1.0;
    }
    return self;
}

- (void)setDisplayZoomScale:(CGFloat)scale {
    CGFloat clamped = MAX(0.05, scale > 0 ? scale : 1.0);
    if (fabs(_displayZoomScale - clamped) < 0.001) return;
    _displayZoomScale = clamped;
    [self setNeedsDisplay];
}

// 1 屏幕 pt 在本视图坐标里多长：线宽/把手/热区乘它即屏幕恒定。
- (CGFloat)screenUnit {
    return 1.0 / MAX(0.05, _displayZoomScale > 0 ? _displayZoomScale : 1.0);
}

- (CGFloat)minCropSide {
    CGRect b = self.bounds;
    // 放大后最小边按屏幕 48pt 反比缩小，才能精细裁小区域；
    // 缩小查看时不放大最小边，避免已选小框被钳制撑大。
    CGFloat zoom = MAX(1.0, _displayZoomScale > 0 ? _displayZoomScale : 1.0);
    return MAX(1.0, MIN(48.0 / zoom, MIN(b.size.width, b.size.height) * 0.5));
}

- (CGRect)clampRectToBounds:(CGRect)rect {
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b)) return rect;
    rect = CGRectStandardize(rect);
    // 只钳上限与位置，不按 minCropSide 撑大：最小边由拖角/拖边
    // 的 adjustedRectForHandle 与比例切换各自保证。整框平移（handle 9）
    // 与 applyZoomTransform 归一化恢复都必须原样保留框尺寸，否则
    // 放大选的小框缩回查看后第一下拖动就被撑大跳位、归一化范围漂移。
    rect.size.width = MIN(rect.size.width, b.size.width);
    rect.size.height = MIN(rect.size.height, b.size.height);
    if (rect.origin.x < 0) rect.origin.x = 0;
    if (rect.origin.y < 0) rect.origin.y = 0;
    if (CGRectGetMaxX(rect) > CGRectGetMaxX(b)) rect.origin.x = CGRectGetMaxX(b) - rect.size.width;
    if (CGRectGetMaxY(rect) > CGRectGetMaxY(b)) rect.origin.y = CGRectGetMaxY(b) - rect.size.height;
    return rect;
}

- (void)setCropRect:(CGRect)rect {
    if (CGRectIsEmpty(self.bounds)) { _cropRect = rect; [self setNeedsDisplay]; return; }
    _cropRect = [self clampRectToBounds:rect];
    [self setNeedsDisplay];
}

- (CGRect)normalizedCropRect {
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b)) return CGRectMake(0, 0, 1, 1);
    CGRect c = CGRectStandardize(CGRectIntersection(_cropRect, b));
    if (CGRectIsEmpty(c)) return CGRectMake(0, 0, 1, 1);
    return CGRectMake(c.origin.x / b.size.width, c.origin.y / b.size.height,
                      c.size.width / b.size.width, c.size.height / b.size.height);
}

- (void)setAspectRatioPreservingCenter:(CGFloat)ratio {
    _aspectRatio = MAX(0.0, ratio);
    if (_aspectRatio > 0.0001 && !CGRectIsEmpty(self.bounds)) {
        CGRect b = self.bounds;
        CGRect r = _cropRect;
        if (CGRectIsEmpty(r)) r = b;
        CGFloat cx = CGRectGetMidX(r), cy = CGRectGetMidY(r);
        // 保中心 + 保面积：旧算法把新比例塞进旧框（只缩不长），
        // 1:1→16:9→1:1 来回切框越切越小、位置感跳变。保面积后
        // 切回原比例能回到原尺寸；超 bounds 才等比缩、小于最小边
        // 才等比放大，中心只在贴边放不下时才被钳移。
        CGFloat area = MAX(1.0, r.size.width * r.size.height);
        CGFloat nw = sqrt(area * _aspectRatio);
        CGFloat nh = nw / _aspectRatio;
        CGFloat maxW = b.size.width, maxH = b.size.height;
        CGFloat fit = MIN(1.0, MIN(maxW / nw, maxH / nh));
        nw *= fit; nh *= fit;
        CGFloat minS = [self minCropSide];
        CGFloat grow = MAX(1.0, MAX(minS / nw, minS / nh));
        nw *= grow; nh *= grow;
        fit = MIN(1.0, MIN(maxW / nw, maxH / nh));
        nw *= fit; nh *= fit;
        cx = MIN(MAX(cx, nw / 2.0), MAX(nw / 2.0, maxW - nw / 2.0));
        cy = MIN(MAX(cy, nh / 2.0), MAX(nh / 2.0, maxH - nh / 2.0));
        _cropRect = CGRectMake(cx - nw / 2.0, cy - nh / 2.0, nw, nh);
    }
    [self setNeedsDisplay];
    [self.delegate cropOverlayDidChange:self];
}

#pragma mark drawing
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGRect b = self.bounds;
    CGRect c = CGRectIsEmpty(_cropRect) ? b : _cropRect;
    CGFloat u = [self screenUnit]; // 线宽/把手屏幕恒定，不随缩放变粗变细
    // 框外压暗
    UIBezierPath *mask = [UIBezierPath bezierPathWithRect:b];
    [mask appendPath:[UIBezierPath bezierPathWithRect:c]];
    mask.usesEvenOddFillRule = YES;
    [[UIColor colorWithWhite:0 alpha:0.58] setFill];
    [mask fill];
    // 九宫格参考线
    [[UIColor colorWithWhite:1 alpha:0.4] setStroke];
    UIBezierPath *grid = [UIBezierPath bezierPath];
    grid.lineWidth = 0.75 * u;
    for (NSInteger i = 1; i < 3; i++) {
        CGFloat x = c.origin.x + c.size.width * (CGFloat)i / 3.0;
        [grid moveToPoint:CGPointMake(x, c.origin.y)];
        [grid addLineToPoint:CGPointMake(x, CGRectGetMaxY(c))];
        CGFloat y = c.origin.y + c.size.height * (CGFloat)i / 3.0;
        [grid moveToPoint:CGPointMake(c.origin.x, y)];
        [grid addLineToPoint:CGPointMake(CGRectGetMaxX(c), y)];
    }
    [grid stroke];
    // 边框
    [[UIColor whiteColor] setStroke];
    UIBezierPath *border = [UIBezierPath bezierPathWithRect:c];
    border.lineWidth = 1.5 * u;
    [border stroke];
    // 四角 L 形把手
    CGFloat len = MIN(22.0 * u, MIN(c.size.width, c.size.height) * 0.3);
    UIBezierPath *corners = [UIBezierPath bezierPath];
    corners.lineWidth = 4.0 * u;
    corners.lineCapStyle = kCGLineCapRound;
    CGPoint tl = CGPointMake(c.origin.x, c.origin.y);
    CGPoint tr = CGPointMake(CGRectGetMaxX(c), c.origin.y);
    CGPoint br = CGPointMake(CGRectGetMaxX(c), CGRectGetMaxY(c));
    CGPoint bl = CGPointMake(c.origin.x, CGRectGetMaxY(c));
    [corners moveToPoint:CGPointMake(tl.x, tl.y + len)]; [corners addLineToPoint:tl]; [corners addLineToPoint:CGPointMake(tl.x + len, tl.y)];
    [corners moveToPoint:CGPointMake(tr.x - len, tr.y)]; [corners addLineToPoint:tr]; [corners addLineToPoint:CGPointMake(tr.x, tr.y + len)];
    [corners moveToPoint:CGPointMake(br.x, br.y - len)]; [corners addLineToPoint:br]; [corners addLineToPoint:CGPointMake(br.x - len, br.y)];
    [corners moveToPoint:CGPointMake(bl.x + len, bl.y)]; [corners addLineToPoint:bl]; [corners addLineToPoint:CGPointMake(bl.x, bl.y - len)];
    [corners stroke];
    // 自由模式下显示四边把手
    if (_aspectRatio <= 0.0001) {
        [[UIColor whiteColor] setFill];
        CGFloat pill = MIN(28.0 * u, MIN(c.size.width, c.size.height) * 0.22);
        CGFloat midX = CGRectGetMidX(c), midY = CGRectGetMidY(c);
        NSArray<NSValue *> *pills = @[
            [NSValue valueWithCGRect:CGRectMake(midX - pill / 2.0, c.origin.y - 2.0 * u, pill, 4.0 * u)],
            [NSValue valueWithCGRect:CGRectMake(CGRectGetMaxX(c) - 2.0 * u, midY - pill / 2.0, 4.0 * u, pill)],
            [NSValue valueWithCGRect:CGRectMake(midX - pill / 2.0, CGRectGetMaxY(c) - 2.0 * u, pill, 4.0 * u)],
            [NSValue valueWithCGRect:CGRectMake(c.origin.x - 2.0 * u, midY - pill / 2.0, 4.0 * u, pill)]
        ];
        for (NSValue *value in pills) {
            UIBezierPath *pillPath = [UIBezierPath bezierPathWithRoundedRect:value.CGRectValue cornerRadius:2.0 * u];
            [pillPath fill];
        }
    }
}

#pragma mark touch handling
- (NSInteger)handleAtPoint:(CGPoint)p {
    CGRect c = CGRectIsEmpty(_cropRect) ? self.bounds : _cropRect;
    CGFloat tol = 28.0 * [self screenUnit]; // 热区屏幕恒定，放大后不误抓远处角
    CGPoint corners[4] = {
        CGPointMake(c.origin.x, c.origin.y),
        CGPointMake(CGRectGetMaxX(c), c.origin.y),
        CGPointMake(CGRectGetMaxX(c), CGRectGetMaxY(c)),
        CGPointMake(c.origin.x, CGRectGetMaxY(c))
    };
    for (NSInteger i = 0; i < 4; i++) {
        if (hypot(p.x - corners[i].x, p.y - corners[i].y) <= tol) return i + 1;
    }
    if (_aspectRatio <= 0.0001) {
        CGFloat span = 24.0 * [self screenUnit];
        if (fabs(p.y - c.origin.y) <= span && p.x >= c.origin.x && p.x <= CGRectGetMaxX(c)) return 5;
        if (fabs(p.x - CGRectGetMaxX(c)) <= span && p.y >= c.origin.y && p.y <= CGRectGetMaxY(c)) return 6;
        if (fabs(p.y - CGRectGetMaxY(c)) <= span && p.x >= c.origin.x && p.x <= CGRectGetMaxX(c)) return 7;
        if (fabs(p.x - c.origin.x) <= span && p.y >= c.origin.y && p.y <= CGRectGetMaxY(c)) return 8;
    }
    if (CGRectContainsPoint(CGRectInset(c, 4.0 * [self screenUnit], 4.0 * [self screenUnit]), p)) return 9;
    return 0;
}

- (CGRect)adjustedRectForHandle:(NSInteger)handle delta:(CGPoint)d {
    CGRect b = self.bounds, r = _startRect;
    CGFloat W = b.size.width, H = b.size.height;
    CGFloat minS = [self minCropSide];
    if (handle == 9) {
        CGFloat nx = MIN(MAX(r.origin.x + d.x, 0.0), MAX(0.0, W - r.size.width));
        CGFloat ny = MIN(MAX(r.origin.y + d.y, 0.0), MAX(0.0, H - r.size.height));
        return CGRectMake(nx, ny, r.size.width, r.size.height);
    }
    CGFloat ratio = _aspectRatio;
    if (ratio <= 0.0001) {
        CGFloat x0 = r.origin.x, y0 = r.origin.y, x1 = CGRectGetMaxX(r), y1 = CGRectGetMaxY(r);
        if (handle == 1 || handle == 4 || handle == 8) x0 = MIN(MAX(x0 + d.x, 0.0), x1 - minS);
        if (handle == 2 || handle == 3 || handle == 6) x1 = MAX(MIN(x1 + d.x, W), x0 + minS);
        if (handle == 1 || handle == 2 || handle == 5) y0 = MIN(MAX(y0 + d.y, 0.0), y1 - minS);
        if (handle == 3 || handle == 4 || handle == 7) y1 = MAX(MIN(y1 + d.y, H), y0 + minS);
        return CGRectMake(x0, y0, x1 - x0, y1 - y0);
    }
    // 固定比例：只处理四角（对角为锚点）；其余情况保持原矩形。
    if (handle >= 1 && handle <= 4) {
        CGPoint anchor, corner;
        CGFloat dirX, dirY;
        switch (handle) {
            case 1: anchor = CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r)); corner = CGPointMake(r.origin.x, r.origin.y); dirX = -1; dirY = -1; break;
            case 2: anchor = CGPointMake(r.origin.x, CGRectGetMaxY(r)); corner = CGPointMake(CGRectGetMaxX(r), r.origin.y); dirX = 1; dirY = -1; break;
            case 3: anchor = CGPointMake(r.origin.x, r.origin.y); corner = CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r)); dirX = 1; dirY = 1; break;
            default: anchor = CGPointMake(CGRectGetMaxX(r), r.origin.y); corner = CGPointMake(r.origin.x, CGRectGetMaxY(r)); dirX = -1; dirY = 1; break;
        }
        CGPoint p = CGPointMake(corner.x + d.x, corner.y + d.y);
        CGFloat w = fabs(p.x - anchor.x), h = fabs(p.y - anchor.y);
        CGFloat ww = MAX(w, h * ratio);
        CGFloat maxW = (dirX > 0 ? W - anchor.x : anchor.x);
        CGFloat maxH = (dirY > 0 ? H - anchor.y : anchor.y);
        CGFloat limitW = MIN(maxW, maxH * ratio);
        CGFloat minW = MAX(minS, minS * ratio);
        ww = MIN(MAX(ww, minW), MAX(minW, limitW));
        CGFloat hh = ww / ratio;
        CGFloat x = dirX > 0 ? anchor.x : anchor.x - ww;
        CGFloat y = dirY > 0 ? anchor.y : anchor.y - hh;
        return CGRectMake(x, y, ww, hh);
    }
    return r;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (event.allTouches.count > 1) { _dragHandle = 0; return; } // 双指交给捏合/平移，不拖框
    UITouch *touch = touches.anyObject;
    CGPoint p = [touch locationInView:self];
    _dragHandle = [self handleAtPoint:p];
    _touchStart = p;
    _startRect = CGRectIsEmpty(_cropRect) ? self.bounds : _cropRect;
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (event.allTouches.count > 1) { _dragHandle = 0; return; } // 双指交给捏合/平移，不拖框
    if (_dragHandle == 0) return;
    UITouch *touch = touches.anyObject;
    CGPoint p = [touch locationInView:self];
    CGPoint d = CGPointMake(p.x - _touchStart.x, p.y - _touchStart.y);
    CGRect r = [self adjustedRectForHandle:_dragHandle delta:d];
    if (CGRectGetWidth(r) < 1.0 || CGRectGetHeight(r) < 1.0) return;
    _cropRect = [self clampRectToBounds:r];
    [self setNeedsDisplay];
    [self.delegate cropOverlayDidChange:self];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _dragHandle = 0; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _dragHandle = 0; }
@end

@interface STEditorViewController () <STCanvasViewDelegate, UIGestureRecognizerDelegate, UIColorPickerViewControllerDelegate, STCropOverlayViewDelegate, UITextViewDelegate>
@property(nonatomic,strong) UIImage *originalSourceImage;
@property(nonatomic,strong) UIImage *baseImage;
@property(nonatomic,copy) NSString *savedEditedAssetID;
@property(nonatomic,strong) STEditorImageSampler *sampler;
@property(nonatomic,strong) NSMutableArray<STEditorSnapshot *> *undoStack;
@property(nonatomic,strong) NSMutableArray<STEditorSnapshot *> *redoStack;
@property(nonatomic,strong) STEditorSnapshot *preFrameSnapshot;
@property(nonatomic,copy) NSString *fullResolutionBaseImagePath; // 当前 baseImage 的全分辨率临时源
@property(nonatomic,strong) UIImage *framedFullImage; // 套壳全分辨率成品（后台就绪后回填）
@property(nonatomic,strong) STEditorFrameFullJob *frameJob; // 套壳全图后台任务（预览先行）
@property(nonatomic,copy) NSString *originalSourceImagePath; // 原截图全分辨率临时源（删除原图匹配使用）
@property(nonatomic,strong) NSMutableSet<NSString *> *temporaryImagePaths; // 关闭编辑器时统一清理，撤销/重做仍可读取
@property(nonatomic) BOOL baseImageIsSourcePreview; // baseImage 是 originalSourceImage 的低清工作预览
@property(nonatomic,copy) void (^completion)(void);
@property(nonatomic) BOOL freezeMode;   // 冻结模式：冻结当前画面铺满整屏 + 立即显示编辑工具条（不进入带边框的编辑页）
@property(nonatomic,strong) UIImageView *backdropImageView;
@property(nonatomic,strong) UIView *tintOverlay;
@property(nonatomic,strong) UIVisualEffectView *blurView;
@property(nonatomic,strong) UIButton *cancelButton, *saveButton, *frameButton;
@property(nonatomic,strong) UIView *mockupSheet;
@property(nonatomic,strong) UIScrollView *mockupScroll;
@property(nonatomic,copy) NSString *selectedMockupFile;
@property(nonatomic,copy) NSString *pendingInitialMockup;
@property(nonatomic,strong) STZoomImageView *imageView;
@property(nonatomic,strong) STHighlightVeilView *veilView; // 高亮面纱叠图层（底图与画布之间）
@property(nonatomic,strong) STCanvasView *canvas;
@property(nonatomic,strong) UIImage *framedShellImage;
@property(nonatomic) CGRect frameHoleNormalized;
@property(nonatomic,copy) NSArray<NSNumber *> *frameQuadNormalized;
@property(nonatomic,strong) UIView *stageClip;
@property(nonatomic,strong) UIView *stageView;
@property(nonatomic,strong) UILabel *zoomBadge;
@property(nonatomic) CGFloat zoomScale;
@property(nonatomic) CGPoint moveVelocity;
@property(nonatomic,strong) CADisplayLink *moveLink;
@property(nonatomic) CGPoint zoomOffset;
@property(nonatomic) CGFloat pinchStartScale;
@property(nonatomic,strong) STEditorAnnotation *pinchTextAnnotation;
@property(nonatomic) CGFloat pinchStartFont;
@property(nonatomic) CGSize lastImageSize;
@property(nonatomic) CGFloat highlightStrength;
@property(nonatomic) CGFloat highlightCornerRadius;
@property(nonatomic) CGFloat rectCornerRadius;
@property(nonatomic) CGFloat mosaicStrength;
@property(nonatomic) CGFloat magnifierSize;
@property(nonatomic) CGFloat magnifierZoom;
@property(nonatomic,strong) NSMutableArray<UIColor *> *toolColors;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UISlider *> *styleSliders;
@property(nonatomic,strong) NSMutableDictionary<NSString *, UILabel *> *styleValueLabels;
@property(nonatomic,strong) UIButton *colorButton;
@property(nonatomic) NSInteger pickingTool;
@property(nonatomic,strong) UIView *toolBar;
@property(nonatomic,strong) UIVisualEffectView *toolBarBlur;
@property(nonatomic,strong) UIScrollView *toolScroll;
@property(nonatomic,strong) NSMutableArray<UIButton *> *toolButtons;
@property(nonatomic,strong) NSArray<NSValue *> *appliedToolFrames; // 已落位的工具槽位 frame（选中加宽/邻居让位后的目标值）
@property(nonatomic,strong) UIView *stylePanel;
@property(nonatomic,strong) UILabel *toastLabel;
@property(nonatomic) BOOL didAnimateIn;
@property(nonatomic,strong) UIButton *sequenceButton;
@property(nonatomic) CGFloat stylePanelWidth;
@property(nonatomic) STTool currentTool;
@property(nonatomic) BOOL arrowNumberingEnabled;
@property(nonatomic) BOOL framed;
@property(nonatomic) BOOL finished;
// 裁切
@property(nonatomic,strong) STCropOverlayView *cropOverlay;
@property(nonatomic,strong) UIView *cropBar;
@property(nonatomic,strong) UIVisualEffectView *cropBarBlur;
@property(nonatomic,strong) UIScrollView *cropRatioScroll;
@property(nonatomic,strong) NSArray<NSNumber *> *cropRatioRatios;
@property(nonatomic,strong) NSMutableArray<UIButton *> *cropRatioButtons;
@property(nonatomic,strong) UIButton *cropCancelButton, *cropApplyButton;
@property(nonatomic,strong) UILabel *cropSizeLabel;
@property(nonatomic) NSInteger cropRatioIndex;
@property(nonatomic) CGFloat cropAspectRatio;
@property(nonatomic) BOOL cropping;
@property(nonatomic) BOOL capturedScreen;   // 抓屏进入编辑器：没有相册“原图”可删
@property(nonatomic) BOOL sourceIsRegion;    // 选区图进入编辑：套壳走区域套壳，与拉框直点一致
@property(nonatomic) BOOL framingInFlight;   // 套壳后台合成中，防重入
@property(nonatomic) BOOL savingInFlight;    // 保存/删原图询问全程，防取消/复制/套壳并发
@property(nonatomic) BOOL deliveringInFlight; // 复制交付中，防连点双交付
@property(nonatomic) BOOL watermarkBaked;    // 水印已烘进当前底图（裁切保留，再套壳跳过）
@property(nonatomic) BOOL styleUndoPushed;   // 本轮滑杆连调已入撤销栈（只入一次）
@property(nonatomic) NSInteger styleUndoGeneration; // 滑杆停顿判定，过期回调不误清
@property(nonatomic) BOOL colorUndoPushed;   // 本次取色已入撤销栈（只入一次）
// 预编码复用：stateVersion 每次内容变更递增，渲染图/PNG 缓存按版本命中，
// 套壳/裁切后台编码一次后，紧接着的保存/复制不再重渲染重编码。
@property(nonatomic) NSUInteger stateVersion;
@property(nonatomic,strong) UIImage *renderedImageCache;
@property(nonatomic) NSUInteger renderedImageVersion;
@property(nonatomic,strong) NSData *renderedPNGCache;
@property(nonatomic) NSUInteger renderedPNGVersion;
@property(nonatomic,strong) UITextView *inlineTextView;   // 编辑界面内文字输入框
@property(nonatomic,strong) UIView *inlineTextBackdrop;   // 点空白处确认落字
@property(nonatomic) CGPoint inlineTextPoint;              // 归一化落字位置
- (void)runFrameFullJob:(STEditorFrameFullJob *)job version:(NSUInteger)version;
- (void)commitTextAnnotation:(NSString *)text atNormalizedPoint:(CGPoint)point;
- (void)finishInlineText:(BOOL)commit;
- (BOOL)restoreUnframedState;
- (BOOL)canRestoreUnframedState;
- (void)showAlertTitle:(NSString *)title message:(NSString *)message;
@end

@implementation STEditorViewController {
    CGFloat _thicknessValues[7];
}

- (instancetype)initWithImage:(UIImage *)image completion:(void (^)(void))completion {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        UIImage *normalizedSource = STEditorNormalize(image);
        _temporaryImagePaths = [NSMutableSet set];
        _originalSourceImagePath = STEditorWriteTempPNG(normalizedSource);
        if (_originalSourceImagePath.length) [_temporaryImagePaths addObject:_originalSourceImagePath];
        _originalSourceImage = STEditorPreviewImage(normalizedSource);
        _baseImage = _originalSourceImage;
        _baseImageIsSourcePreview = (_baseImage != normalizedSource);
        _sampler = [[STEditorImageSampler alloc] initWithImage:_baseImage];
        _undoStack = [NSMutableArray array];
        _redoStack = [NSMutableArray array];
        _completion = [completion copy];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        self.modalInPresentation = YES;
        _currentTool = STToolMove; // 默认选中移动
        for (NSInteger i = 0; i < 7; i++) _thicknessValues[i] = 1.0;
        _toolColors = [NSMutableArray array];
        for (NSInteger i = 0; i < 7; i++) [_toolColors addObject:UIColor.systemRedColor];
        _toolColors[STToolMagnifier] = STEditorAccentColor(); // A/B 框与引线颜色
        _styleSliders = [NSMutableDictionary dictionary];
        _styleValueLabels = [NSMutableDictionary dictionary];
        _arrowNumberingEnabled = NO;
        _zoomScale = 1.0;
        _zoomOffset = CGPointZero;
        _pinchStartScale = 1.0;
        _highlightStrength = 0.55;
        _highlightCornerRadius = 12.0;
        _rectCornerRadius = 10.0;
        _mosaicStrength = 16.0;
        _magnifierSize = 90.0; // A 区宽度 pt
        _magnifierZoom = 2.0;
        _pickingTool = -1;
        _toolButtons = [NSMutableArray array];
    }
    return self;
}

- (NSArray<NSArray<NSString *> *> *)toolItems {
    // {标题, 图标名, STTool 代码}；显示顺序：涂鸦在箭头左边。
    return @[
        @[@"移动", @"mkMove", @"11"],
        @[@"涂鸦", @"mkDoodle", @"1"],
        @[@"箭头", @"mkArrow", @"0"],
        @[@"打码", @"mkMosaic", @"2"],
        @[@"方框", @"mkRect", @"3"],
        @[@"高亮", @"mkHighlight", @"4"],
        @[@"文字", @"mkText", @"5"],
        @[@"放大镜", @"mkMagnifier", @"6"],
        @[@"裁切", @"mkEditCrop", @"10"],
        @[@"撤销", @"mkUndo", @"7"],
        @[@"重做", @"mkRedo", @"8"],
        @[@"复制", @"mkCopy", @"9"]
    ];
}

- (UIColor *)currentStrokeColor {
    if (!STToolIsStyleTool(self.currentTool)) return UIColor.systemRedColor;
    NSInteger tool = (NSInteger)self.currentTool;
    if (tool < 0 || tool >= (NSInteger)self.toolColors.count) return UIColor.systemRedColor;
    return self.toolColors[(NSUInteger)tool];
}

- (CGFloat)currentThicknessScale {
    // 放大镜没有粗细：倍数存 magnifierZoom/标注 strength，永不读
    // _thicknessValues[STToolMagnifier] 槽位。
    if (self.currentTool == STToolMagnifier) return 1.0;
    if (!STToolIsStyleTool(self.currentTool)) return 1.0;
    NSInteger tool = (NSInteger)self.currentTool;
    if (tool < 0 || tool >= 7) return 1.0;
    return _thicknessValues[tool];
}

#pragma mark busy guard

// 统一忙碌守卫：套壳/保存/复制任一异步进行中，锁定画布与全部出口
// （取消/保存/套壳/工具栏含滑杆取色/裁切条），回调判 finished 后再解锁。
// 否则期间新标注会被套壳回调清掉、保存会存旧图、取消会让临时文件与
// 删原图询问丢失甚至误删。入口方法另有 editorBusy 判断兜底连点。
- (BOOL)editorBusy {
    return self.framingInFlight || self.savingInFlight || self.deliveringInFlight;
}
- (void)refreshBusyState {
    BOOL busy = [self editorBusy];
    self.canvas.userInteractionEnabled = !busy && self.currentTool != STToolMove; // 移动模式画布不吃触摸
    self.toolBar.userInteractionEnabled = !busy;
    self.cropBar.userInteractionEnabled = !busy;
    if (self.cropOverlay) self.cropOverlay.userInteractionEnabled = !busy;
    self.cancelButton.enabled = !busy;
    self.saveButton.enabled = !busy;
    self.cancelButton.alpha = busy ? 0.45 : 1.0;
    self.saveButton.alpha = busy ? 0.45 : 1.0;
    self.frameButton.enabled = !busy;
    self.frameButton.alpha = busy ? 0.45 : 1.0;
    [self refreshFrameButton];
    [self refreshToolButtons];
}
- (void)noteStateChanged {
    self.stateVersion++;
    // 旧版本缓存立即释放全分辨率图/PNG，版本不符本就不会命中。
    self.renderedImageCache = nil;
    self.renderedPNGCache = nil;
}

- (void)haptic:(UIImpactFeedbackStyle)style {
    if (@available(iOS 10.0, *)) {
        UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
        [generator impactOccurred];
    }
}

- (void)bounceButton:(UIButton *)button {
    if (!button) return;
    [UIView animateWithDuration:0.08 animations:^{
        button.transform = CGAffineTransformMakeScale(0.90, 0.90);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.52 initialSpringVelocity:0.9
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{
            button.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (void)showToast:(NSString *)message {
    if (!message.length) return;
    if (!self.toastLabel) {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
        label.textAlignment = NSTextAlignmentCenter;
        label.layer.cornerRadius = 17;
        label.layer.masksToBounds = YES;
        label.alpha = 0;
        label.userInteractionEnabled = NO;
        [self.view addSubview:label];
        self.toastLabel = label;
    }
    self.toastLabel.text = message;
    CGSize size = [message sizeWithAttributes:@{NSFontAttributeName: self.toastLabel.font}];
    CGFloat width = MIN(self.view.bounds.size.width - 32, size.width + 32);
    CGFloat y = CGRectGetMinY(self.toolBar.frame) - 52;
    self.toastLabel.frame = CGRectMake((self.view.bounds.size.width - width) / 2.0, y, width, 34);
    self.toastLabel.transform = CGAffineTransformMakeTranslation(0, 8);
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.5
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.toastLabel.alpha = 1;
        self.toastLabel.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.22 delay:1.15 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.toastLabel.alpha = 0;
            self.toastLabel.transform = CGAffineTransformMakeTranslation(0, -6);
        } completion:nil];
    }];
}

- (void)applyCanvasStyle {
    self.canvas.tool = self.currentTool;
    self.canvas.strokeColor = [self currentStrokeColor];
    // 放大镜工具下不覆写共享 thicknessScale，切回其他工具时再按其槽位恢复。
    if (self.currentTool != STToolMagnifier)
        self.canvas.thicknessScale = [self currentThicknessScale];
    self.canvas.arrowNumberingEnabled = self.arrowNumberingEnabled;
    self.canvas.highlightAlpha = self.highlightStrength;
    self.canvas.highlightCornerRadius = self.highlightCornerRadius;
    self.canvas.rectCornerRadius = self.rectCornerRadius;
    self.canvas.mosaicCellSize = self.mosaicStrength;
    self.canvas.magnifierRadius = self.magnifierSize;
    self.canvas.magnifierZoom = self.magnifierZoom;
}

- (void)applyPillStyleToButton:(UIButton *)button title:(NSString *)title primary:(BOOL)primary {
    UIButtonConfiguration *style = [UIButtonConfiguration filledButtonConfiguration];
    style.title = title;
    UIImage *pillIcon = STIconNamedSized(primary ? @"mkSave" : @"mkCancel", 15.0);
    if (pillIcon) { style.image = pillIcon; style.imagePadding = 4; }
    style.contentInsets = NSDirectionalEdgeInsetsMake(6, 10, 6, 10);
    style.imagePlacement = NSDirectionalRectEdgeLeading;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.baseForegroundColor = primary ? UIColor.whiteColor : UIColor.labelColor;
    style.baseBackgroundColor = primary ? UIColor.systemBlueColor : [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.16 alpha:0.92] : [UIColor colorWithWhite:1 alpha:0.94];
    }];
    style.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attrs) {
        NSMutableDictionary *d = [attrs mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
        return d;
    };
    button.configuration = style;
    button.titleLabel.numberOfLines = 1;
    button.titleLabel.lineBreakMode = NSLineBreakByClipping;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = 0.8;
}
- (UIButton *)pillButton:(NSString *)title primary:(BOOL)primary {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [self applyPillStyleToButton:button title:title primary:primary];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.clipsToBounds = YES;
    // Frosted-white / gaussian blurred version of the edited photo as the backdrop.
    self.backdropImageView = [[UIImageView alloc] initWithImage:self.baseImage];
    self.backdropImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.backdropImageView.clipsToBounds = YES;
    self.backdropImageView.frame = self.view.bounds;
    self.backdropImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.backdropImageView];
    self.blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    self.blurView.frame = self.view.bounds;
    self.blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.blurView];
    UIView *tint = [[UIView alloc] initWithFrame:self.view.bounds];
    tint.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0 alpha:0.42] : [UIColor colorWithWhite:1 alpha:0.32];
    }];
    tint.userInteractionEnabled = NO;
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:tint];
    self.tintOverlay = tint;
    if (self.freezeMode) {
        // 冻结模式：静态画面铺满整屏，不需要背景虚化层。
        self.backdropImageView.hidden = YES;
        self.blurView.hidden = YES;
        self.tintOverlay.hidden = YES;
    }

    // Clipped stage that hosts the zoomable/pan-able image + canvas.
    self.stageClip = [[UIView alloc] initWithFrame:CGRectZero];
    self.stageClip.backgroundColor = UIColor.clearColor;
    self.stageClip.clipsToBounds = YES;
    [self.view addSubview:self.stageClip];
    self.stageView = [[UIView alloc] initWithFrame:CGRectZero];
    self.stageView.backgroundColor = UIColor.clearColor;
    [self.stageClip addSubview:self.stageView];

    self.imageView = [[STZoomImageView alloc] initWithImage:self.baseImage];
    self.imageView.contentMode = UIViewContentModeScaleToFill;
    self.imageView.backgroundColor = UIColor.clearColor;
    self.imageView.layer.cornerRadius = 0;
    self.imageView.layer.cornerCurve = kCACornerCurveContinuous;
    self.imageView.layer.shadowColor = UIColor.blackColor.CGColor;
    self.imageView.layer.shadowOpacity = 0.22;
    self.imageView.layer.shadowRadius = 18;
    self.imageView.layer.shadowOffset = CGSizeMake(0, 7);
    self.imageView.clipsToBounds = NO;
    self.imageView.layer.borderWidth = 0;
    self.imageView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.65].CGColor;
    [self.stageView addSubview:self.imageView];

    self.veilView = [[STHighlightVeilView alloc] initWithFrame:CGRectZero];
    [self.stageView addSubview:self.veilView];
    self.canvas = [[STCanvasView alloc] initWithFrame:CGRectZero];
    self.canvas.delegate = self;
    self.canvas.sampler = self.sampler;
    self.canvas.baseImage = self.baseImage;
    self.canvas.layer.cornerRadius = 0;
    self.canvas.clipsToBounds = YES;
    [self.stageView addSubview:self.canvas];
    self.canvas.veilView = self.veilView;
    self.veilView.canvas = self.canvas;
    self.veilView.imageViewToHide = self.imageView;
    self.veilView.baseImage = self.baseImage;
    self.veilView.shellImage = self.framedShellImage;
    self.canvas.shellImage = self.framedShellImage;
    self.veilView.quadNormalized = self.frameQuadNormalized;
    self.canvas.frameQuadNormalized = self.frameQuadNormalized;
    self.zoomBadge = [[UILabel alloc] init];
    self.zoomBadge.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightBold];
    self.zoomBadge.textColor = UIColor.whiteColor;
    self.zoomBadge.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.78];
    self.zoomBadge.textAlignment = NSTextAlignmentCenter;
    self.zoomBadge.layer.cornerRadius = 11;
    self.zoomBadge.clipsToBounds = YES;
    self.zoomBadge.hidden = YES;
    self.zoomBadge.userInteractionEnabled = NO;
    [self.stageClip addSubview:self.zoomBadge];

    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handlePinch:)];
    pinch.delegate = self;
    [self.stageClip addGestureRecognizer:pinch];
    // 长图单指上下滚动：方向锁定 pan。竖直主导才接管（shouldBegin 判定），
    // 接管时 cancelsTouchesInView 取消画布未落笔标注；其余方向 pan 失败，
    // 单指绘制/拖标注把手原样。捏合缩放、双指平移保留。
    UIPanGestureRecognizer *longScrollPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongScrollPan:)];
    longScrollPan.minimumNumberOfTouches = 1;
    longScrollPan.maximumNumberOfTouches = 1;
    longScrollPan.delegate = self;
    longScrollPan.delaysTouchesBegan = NO;
    longScrollPan.delaysTouchesEnded = NO;
    [self.stageClip addGestureRecognizer:longScrollPan];
    UIPanGestureRecognizer *twoFingerPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleTwoFingerPan:)];
    twoFingerPan.minimumNumberOfTouches = 2;
    twoFingerPan.maximumNumberOfTouches = 2;
    twoFingerPan.delegate = self;
    [self.stageClip addGestureRecognizer:twoFingerPan];

    // Compact merged dock: style row on top, tools row below, in one glass card.
    self.toolBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.toolBar.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.05 alpha:0.42] : [UIColor colorWithWhite:1 alpha:0.46];
    }];
    self.toolBar.layer.cornerRadius = 26;
    self.toolBar.layer.cornerCurve = kCACornerCurveContinuous;
    self.toolBar.layer.borderWidth = 0.5;
    self.toolBar.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.75].CGColor;
    self.toolBar.clipsToBounds = YES;
    self.toolBar.layer.shadowColor = UIColor.blackColor.CGColor;
    self.toolBar.layer.shadowOpacity = 0.16;
    self.toolBar.layer.shadowRadius = 18;
    self.toolBar.layer.shadowOffset = CGSizeMake(0, 8);
    self.toolBarBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    self.toolBarBlur.userInteractionEnabled = NO;
    [self.toolBar addSubview:self.toolBarBlur];
    [self.view addSubview:self.toolBar];

    self.stylePanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.stylePanel.backgroundColor = UIColor.clearColor;
    [self.toolBar addSubview:self.stylePanel];

    self.toolScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.toolScroll.showsHorizontalScrollIndicator = NO;
    self.toolScroll.alwaysBounceHorizontal = YES;
    [self.toolBar addSubview:self.toolScroll];

    NSArray<NSArray<NSString *> *> *items = [self toolItems];
    for (NSUInteger i = 0; i < items.count; i++) {
        STToolButton *button = [STToolButton buttonWithType:UIButtonTypeCustom];
        button.tag = [items[i][2] integerValue];
        button.accessibilityLabel = items[i][0];
        [button addTarget:self action:@selector(toolButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [self.toolScroll addSubview:button];
        [self.toolButtons addObject:button];
    }

    self.cancelButton = [self pillButton:@"取消" primary:NO];
    [self.cancelButton addTarget:self action:@selector(cancelPressed) forControlEvents:UIControlEventTouchUpInside];
    self.saveButton = [self pillButton:@"保存" primary:YES];
    [self.saveButton addTarget:self action:@selector(savePressed) forControlEvents:UIControlEventTouchUpInside];
    // 顶部中间套壳键（取消/保存之间）：点开底部素材条自由切换。
    self.frameButton = [self pillButton:@"套壳" primary:NO];
    [self.frameButton addTarget:self action:@selector(mockupButtonPressed) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.cancelButton];
    [self.view addSubview:self.frameButton];
    [self.view addSubview:self.saveButton];
    for (UIButton *button in @[self.cancelButton, self.frameButton, self.saveButton]) {
        button.layer.shadowColor = UIColor.blackColor.CGColor;
        button.layer.shadowOpacity = 0.10;
        button.layer.shadowRadius = 8;
        button.layer.shadowOffset = CGSizeMake(0, 3);
    }

    // 裁切控制条（默认隐藏，点工具栏「裁切」后显示）：上排比例，下排 取消 / 尺寸 / 完成。
    self.cropBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.cropBar.backgroundColor = self.toolBar.backgroundColor;
    self.cropBar.layer.cornerRadius = 26;
    self.cropBar.layer.cornerCurve = kCACornerCurveContinuous;
    self.cropBar.layer.borderWidth = 0.5;
    self.cropBar.layer.borderColor = self.toolBar.layer.borderColor;
    self.cropBar.clipsToBounds = YES;
    self.cropBar.layer.shadowColor = UIColor.blackColor.CGColor;
    self.cropBar.layer.shadowOpacity = 0.16;
    self.cropBar.layer.shadowRadius = 18;
    self.cropBar.layer.shadowOffset = CGSizeMake(0, 8);
    self.cropBar.hidden = YES;
    self.cropBarBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    self.cropBarBlur.userInteractionEnabled = NO;
    [self.cropBar addSubview:self.cropBarBlur];
    self.cropRatioScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.cropRatioScroll.showsHorizontalScrollIndicator = NO;
    self.cropRatioScroll.alwaysBounceHorizontal = YES;
    [self.cropBar addSubview:self.cropRatioScroll];
    self.cropRatioRatios = @[@0.0, @1.0, @(4.0 / 3.0), @(3.0 / 4.0), @(16.0 / 9.0), @(9.0 / 16.0)];
    NSArray<NSString *> *ratioTitles = @[@"自由", @"1:1", @"4:3", @"3:4", @"16:9", @"9:16"];
    self.cropRatioButtons = [NSMutableArray array];
    for (NSUInteger i = 0; i < ratioTitles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)i;
        button.layer.cornerRadius = 15.0;
        button.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        [button setTitle:ratioTitles[i] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(cropRatioPressed:) forControlEvents:UIControlEventTouchUpInside];
        [self.cropRatioScroll addSubview:button];
        [self.cropRatioButtons addObject:button];
    }
    self.cropCancelButton = [self pillButton:@"取消" primary:NO];
    [self.cropCancelButton addTarget:self action:@selector(cropCancelPressed) forControlEvents:UIControlEventTouchUpInside];
    self.cropApplyButton = [self pillButton:@"完成" primary:YES];
    [self.cropApplyButton addTarget:self action:@selector(cropApplyPressed) forControlEvents:UIControlEventTouchUpInside];
    self.cropSizeLabel = [[UILabel alloc] init];
    self.cropSizeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    self.cropSizeLabel.textColor = UIColor.secondaryLabelColor;
    self.cropSizeLabel.textAlignment = NSTextAlignmentCenter;
    self.cropSizeLabel.adjustsFontSizeToFitWidth = YES;
    self.cropSizeLabel.minimumScaleFactor = 0.7;
    [self.cropBar addSubview:self.cropCancelButton];
    [self.cropBar addSubview:self.cropApplyButton];
    [self.cropBar addSubview:self.cropSizeLabel];
    [self.view addSubview:self.cropBar];

    // 全图/冻结编辑同样保留磨砂卡片背景，工具按键在任意画面上都清晰。

    [self applyCanvasStyle];
    if (self.currentTool == STToolMove) self.canvas.userInteractionEnabled = NO; // 与手动点移动一致
    [self rebuildStylePanel];
    [self refreshToolButtons];
    [self refreshFrameButton];
    [self applyEditorAppearance];
    STEditorPrewarmMockups();
    if (self.pendingInitialMockup.length) {
        // 调用方传原图 + 当前素材：进来即套好，与监控窗预览一致，可再自由切换。
        NSString *initial = self.pendingInitialMockup;
        self.pendingInitialMockup = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self selectMockupFile:initial];
        });
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    CGFloat safeTop = self.view.safeAreaInsets.top;
    CGFloat safeBottom = self.view.safeAreaInsets.bottom;
    CGFloat topY = safeTop + 2;
    CGFloat topH = 36;
    self.cancelButton.frame = CGRectMake(10, topY, 78, topH);
    self.saveButton.frame = CGRectMake(bounds.size.width - 10 - 78, topY, 78, topH);
    CGFloat frameW = MIN(150.0, bounds.size.width - 78 * 2 - 36);
    self.frameButton.frame = CGRectMake((bounds.size.width - frameW) / 2.0, topY, frameW, topH);
    if (self.mockupSheet) {
        CGFloat sheetH = 176 + safeBottom;
        self.mockupSheet.frame = CGRectMake(0, bounds.size.height - sheetH,
                                            bounds.size.width, sheetH);
        self.mockupScroll.frame = CGRectMake(0, 34, bounds.size.width, 142);
    }

    // 工具栏 86→96pt：多出的 10pt 全给工具行，选中槽位加高到 61pt 让背景块
    // 跟随加高（未选中槽位仍 51pt 底对齐）；样式行高度与位置不变。
    CGFloat toolH = 96;
    CGFloat toolW = MIN(bounds.size.width - 12, 392);
    CGFloat toolY = bounds.size.height - safeBottom - 4 - toolH;
    self.toolBar.frame = CGRectMake((bounds.size.width - toolW) / 2.0, toolY, toolW, toolH);
    self.toolBarBlur.frame = self.toolBar.bounds;
    CGFloat styleH = 34;
    self.stylePanel.frame = CGRectMake(0, 0, toolW, styleH);
    CGFloat toolsTop = styleH - 1;
    CGFloat toolsH = toolH - toolsTop - 2;
    self.toolScroll.frame = CGRectMake(4, toolsTop, toolW - 8, toolsH);
    // 槽位 frame 由选中态决定（选中加宽、邻居让位、总宽不变）；目标未变时
    // apply 内部直接返回，不打断正在跑的站起弹簧；尺寸真变了才瞬间重排。
    [self applyToolButtonLayoutAnimated:NO];

    BOOL freeze = self.freezeMode;
    // 全图编辑也避让顶部按键与底部工具栏，图片不压住按键。
    CGFloat imageTop = topY + topH + 6;
    CGFloat imageBottom = CGRectGetMinY(self.toolBar.frame) - 8;
    CGFloat clipH = MAX(0.0, imageBottom - imageTop);
    self.stageClip.frame = CGRectMake(0, imageTop, bounds.size.width, clipH);
    if (self.backdropImageView.image != self.baseImage) self.backdropImageView.image = self.baseImage;
    CGFloat availW = bounds.size.width - 12;
    CGFloat availH = clipH;
    CGSize img = self.baseImage.size;
    if (img.width > 0 && img.height > 0 && availW > 0 && availH > 0) {
        BOOL imageSizeChanged = !CGSizeEqualToSize(self.lastImageSize, img);
        if (imageSizeChanged) {
            self.lastImageSize = img;
            self.zoomScale = 1.0;
            self.zoomOffset = CGPointZero;
        }
        // 长图适配：高度溢出可视区时按宽适配（不缩成细条），纵向溢出
        // 靠 zoomOffset 单指滚动查看；普通图仍整图适配原样。
        CGFloat fitScale = MIN(availW / img.width, availH / img.height);
        CGFloat widthScale = availW / img.width;
        BOOL longImage = (img.height * widthScale > availH + 1.0);
        CGFloat scale = longImage ? widthScale : fitScale;
        CGFloat dw = MAX(1.0, img.width * scale), dh = MAX(1.0, img.height * scale);
        self.stageView.transform = CGAffineTransformIdentity;
        self.stageView.bounds = CGRectMake(0, 0, bounds.size.width, clipH);
        self.stageView.center = CGPointMake(CGRectGetMidX(self.stageClip.bounds), CGRectGetMidY(self.stageClip.bounds));
        // 带缩放 transform 时直接设 frame 是未定义行为，实际会把
        // bounds 按倍率缩小：放大中一布局图片就跳回未放大尺寸、
        // zoomScale 与视觉对不上。先清 transform 设 frame，
        // 随后的 applyZoomTransform 再按 zoomScale/zoomOffset 还原。
        self.imageView.transform = CGAffineTransformIdentity;
        self.canvas.transform = CGAffineTransformIdentity;
        self.veilView.transform = CGAffineTransformIdentity;
        self.imageView.frame = self.stageView.bounds;
        self.imageView.image = self.baseImage;
        CGRect imageRect = CGRectMake((bounds.size.width-dw)/2.0,(clipH-dh)/2.0,dw,dh);
        self.imageView.frame = imageRect;
        self.imageView.layer.cornerRadius = 0.0; // 不圆角切角，与复制/保存一致
        self.imageView.layer.shadowOpacity = freeze ? 0.0 : 0.22;
        self.imageView.layer.masksToBounds = YES;
        self.canvas.frame = imageRect;
        self.canvas.layer.cornerRadius = 0.0;
        self.veilView.frame = imageRect;
        self.veilView.baseShadowOpacity = freeze ? 0.0 : 0.22;
        if (self.veilView.layer.shadowOpacity > 0.001f)
            self.veilView.layer.shadowOpacity = freeze ? 0.0f : 0.22f;
        if (imageSizeChanged && longImage) {
            // 长图初始顶对齐：offset 拉到上限即露出图片顶部。
            self.zoomOffset = CGPointMake(0, MAX(0.0, (dh - clipH) / 2.0));
        }
        [self clampZoomOffset];
        [self applyZoomTransform];
    }

    [self.view bringSubviewToFront:self.toolBar];
    if (self.mockupSheet && !self.mockupSheet.hidden)
        [self.view bringSubviewToFront:self.mockupSheet];
    [self.view bringSubviewToFront:self.cancelButton];
    [self.view bringSubviewToFront:self.frameButton];
    [self.view bringSubviewToFront:self.saveButton];
    // 裁切条与普通工具栏同位。裁切框挂在舞台内与底图同 transform，
    // 位置/尺寸由 applyZoomTransform 同步（上面布局里已调用），
    // 这里不再按视图坐标摆框，否则捏合缩放会被布局打回原位、
    // 框与底图错位。
    self.cropBar.frame = self.toolBar.frame;
    [self layoutCropBar];
    if (self.cropBar && !self.cropBar.hidden)
        [self.view bringSubviewToFront:self.cropBar];
}

#pragma mark zoom & pan

- (void)clampZoomOffset {
    CGSize sourceSize = self.imageView.bounds.size;
    CGSize scaled = CGSizeMake(sourceSize.width * self.zoomScale, sourceSize.height * self.zoomScale);
    CGSize clip = self.stageClip.bounds.size;
    CGFloat maxX = MAX(0.0, (scaled.width - clip.width) / 2.0);
    CGFloat maxY = MAX(0.0, (scaled.height - clip.height) / 2.0);
    self.zoomOffset = CGPointMake(MIN(MAX(self.zoomOffset.x, -maxX), maxX),
                                  MIN(MAX(self.zoomOffset.y, -maxY), maxY));
}

- (void)applyZoomTransform {
    CGPoint clipCenter = CGPointMake(CGRectGetMidX(self.stageClip.bounds), CGRectGetMidY(self.stageClip.bounds));
    self.stageView.center = clipCenter;
    self.stageView.transform = CGAffineTransformIdentity;
    self.imageView.center = CGPointMake(CGRectGetMidX(self.stageView.bounds)+self.zoomOffset.x,
                                        CGRectGetMidY(self.stageView.bounds)+self.zoomOffset.y);
    self.imageView.transform = CGAffineTransformMakeScale(self.zoomScale,self.zoomScale);
    self.canvas.center = self.imageView.center;
    self.canvas.transform = CGAffineTransformMakeScale(self.zoomScale,self.zoomScale);
    self.veilView.center = self.imageView.center;
    self.veilView.transform = self.canvas.transform;
    // 裁切框与底图/画布完全同位同缩放：捏合放大、双指平移、惯性
    // 滚动时框跟图走，归一化裁切范围不变，框内图与框外暗区永不
    // 错位/重影；布局改了图片显示尺寸时按归一化范围等比恢复
    // （cropRect setter 的 clamp 不撑大，归一化原样保留）。
    if (self.cropOverlay) {
        CGSize imageSize = self.imageView.bounds.size;
        if (imageSize.width > 0 && imageSize.height > 0 &&
            !CGSizeEqualToSize(self.cropOverlay.bounds.size, imageSize)) {
            CGRect norm = [self.cropOverlay normalizedCropRect];
            self.cropOverlay.bounds = CGRectMake(0, 0, imageSize.width, imageSize.height);
            self.cropOverlay.cropRect = CGRectMake(norm.origin.x * imageSize.width,
                                                   norm.origin.y * imageSize.height,
                                                   norm.size.width * imageSize.width,
                                                   norm.size.height * imageSize.height);
        }
        self.cropOverlay.center = self.imageView.center;
        self.cropOverlay.transform = self.imageView.transform;
        self.cropOverlay.displayZoomScale = self.zoomScale;
    }
    if (fabs(self.canvas.displayZoomScale - self.zoomScale) > 0.001) {
        self.canvas.displayZoomScale = self.zoomScale;
        // 只有把手半径随缩放变：只失效选中标注附近，不整图重绘。
        [self.canvas invalidateAnnotation:[self.canvas selectedAnnotation]];
    }
    // 标注矢量重绘清晰度：画布 backing 按屏幕倍率×缩放倍率栅格化，
    // 放大时箭头/方框/文字不被 transform 拉糊。倍率量化到 0.5 档
    // 避免捏合中频繁重分配；backing 长边封顶 6144 防内存爆。
    {
        CGFloat screenScale = UIScreen.mainScreen.scale;
        CGFloat quantizedZoom = ceil(self.zoomScale * 2.0) / 2.0;
        CGFloat desired = screenScale * quantizedZoom;
        CGFloat longest = MAX(self.canvas.bounds.size.width,
                              self.canvas.bounds.size.height);
        if (longest > 1.0) desired = MIN(desired, 6144.0 / longest);
        desired = MAX(screenScale, desired);
        if (fabs(self.canvas.contentScaleFactor - desired) > 0.01) {
            self.canvas.contentScaleFactor = desired;
            [self.canvas setNeedsDisplay];
        }
        if (fabs(self.imageView.contentScaleFactor - desired) > 0.01)
            self.imageView.contentScaleFactor = desired;
        if (fabs(self.veilView.contentScaleFactor - desired) > 0.01) {
            self.veilView.contentScaleFactor = desired;
            if (self.veilView.showingVeil) [self.veilView setNeedsDisplay];
        }
        // 裁切框 backing 同口径封顶：长图 bounds 很高，不封顶整块
        // backing 随缩放重分配就是内存尖峰（也是被回收的诱因）。
        // desired 有 screenScale 下限，超长图光靠它封不住，再叠
        // 长边 ≤8192px、面积 ≤8Mpx 两道上限（注入版原 setFrame
        // 封顶口径，框改挂舞台后移到这里统一算）。
        if (self.cropOverlay) {
            CGFloat ow = self.cropOverlay.bounds.size.width;
            CGFloat oh = self.cropOverlay.bounds.size.height;
            if (ow > 1.0 && oh > 1.0) {
                CGFloat cap = MIN(desired, 8192.0 / MAX(ow, oh));
                cap = MIN(cap, sqrt(8000000.0 / (ow * oh)));
                cap = MAX(cap, 0.1);
                if (fabs(self.cropOverlay.contentScaleFactor - cap) > 0.01) {
                    self.cropOverlay.contentScaleFactor = cap;
                    [self.cropOverlay setNeedsDisplay];
                }
            }
        }
    }
    BOOL zoomed = self.zoomScale > 1.02 || self.zoomScale < 0.98;
    self.zoomBadge.hidden = !zoomed;
    if (zoomed) {
        self.zoomBadge.text = [NSString stringWithFormat:@"%.1f×", self.zoomScale];
        CGSize textSize = [self.zoomBadge.text sizeWithAttributes:@{NSFontAttributeName: self.zoomBadge.font}];
        CGFloat width = MAX(44.0, textSize.width + 16.0);
        self.zoomBadge.frame = CGRectMake(CGRectGetMaxX(self.stageClip.bounds) - width - 10.0, 10.0, width, 22.0);
    }
}

- (void)resetZoomAnimated:(BOOL)animated {
    if (animated) {
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.4
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.zoomScale = 1.0;
            self.zoomOffset = CGPointZero;
            [self applyZoomTransform];
        } completion:nil];
    } else {
        self.zoomScale = 1.0;
        self.zoomOffset = CGPointZero;
        [self applyZoomTransform];
    }
}

- (void)handlePinch:(UIPinchGestureRecognizer *)gesture {
    if ([self editorBusy]) return; // 忙碌中锁定画布：捏合改字号/缩放都不进
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.pinchTextAnnotation = nil;
        // 捏合落在选中文字上 = 缩放字号（滑杆实时跟随）；否则缩放图片。
        // 裁切中捏合只缩放图片，绝不误改选中文字字号。
        STEditorAnnotation *selected = [self.canvas selectedAnnotation];
        if (!self.cropping && selected && selected.kind == STAnnotationKindText) {
            CGPoint p = [gesture locationInView:self.canvas];
            CGRect r = CGRectInset([self.canvas canvasRectForTextAnnotation:selected], -28, -28);
            if (!CGRectIsEmpty(r) && CGRectContainsPoint(r, p)) {
                CGFloat minSide = MAX(1.0, MIN(self.canvas.bounds.size.width,
                                               self.canvas.bounds.size.height));
                self.pinchTextAnnotation = selected;
                self.pinchStartFont = MAX(10.0, selected.lineWidth * minSide);
                [self pushUndoState];
                return;
            }
        }
        self.pinchStartScale = self.zoomScale;
    } else if (gesture.state == UIGestureRecognizerStateChanged) {
        if (self.pinchTextAnnotation) {
            CGFloat minSide = MAX(1.0, MIN(self.canvas.bounds.size.width,
                                           self.canvas.bounds.size.height));
            CGFloat maxFont = STEditorBaseFontSize(STToolText) * 10.0;
            CGFloat newFont = MAX(10.0, MIN(maxFont, self.pinchStartFont * gesture.scale));
            CGRect oldDirty = [self.canvas canvasDirtyRectForAnnotation:self.pinchTextAnnotation];
            self.pinchTextAnnotation.lineWidth = newFont / minSide;
            self.pinchTextAnnotation.thicknessScale =
                newFont / MAX(1.0, STEditorBaseFontSize(STToolText));
            [self canvas:self.canvas didLiveEditAnnotation:self.pinchTextAnnotation];
            CGRect newDirty = [self.canvas canvasDirtyRectForAnnotation:self.pinchTextAnnotation];
            [self.canvas invalidateRect:CGRectIsNull(oldDirty) ? newDirty
                : (CGRectIsNull(newDirty) ? oldDirty : CGRectUnion(oldDirty, newDirty))];
            return;
        }
        CGFloat rawScale = self.pinchStartScale * gesture.scale;
        CGFloat newScale = isfinite(rawScale) ? MAX(1.0/6.0, MIN(8.0, rawScale)) : self.zoomScale;
        CGFloat oldScale = MAX(0.001, self.zoomScale);
        CGPoint focal = [gesture locationInView:self.stageClip];
        CGPoint clipCenter = CGPointMake(CGRectGetMidX(self.stageClip.bounds), CGRectGetMidY(self.stageClip.bounds));
        CGFloat fx = focal.x - clipCenter.x, fy = focal.y - clipCenter.y;
        CGFloat ratio = newScale / oldScale;
        self.zoomOffset = CGPointMake(fx - (fx - self.zoomOffset.x) * ratio,
                                      fy - (fy - self.zoomOffset.y) * ratio);
        self.zoomScale = newScale;
        [self clampZoomOffset];
        [self applyZoomTransform];
    } else if (gesture.state == UIGestureRecognizerStateEnded ||
               gesture.state == UIGestureRecognizerStateCancelled ||
               gesture.state == UIGestureRecognizerStateFailed) {
        self.pinchTextAnnotation = nil;
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if ([gestureRecognizer isKindOfClass:UIPanGestureRecognizer.class] &&
        ((UIPanGestureRecognizer *)gestureRecognizer).maximumNumberOfTouches == 1) {
        if ([self editorBusy] || self.cropOverlay) return NO;
        if (self.currentTool == STToolMove) return YES;
        if ([self.canvas isEditingExistingAnnotation]) return NO; // 拖已有标注/把手优先
        // 内容必须纵向溢出（长图或已放大）才有滚动意义。
        CGFloat scaledH = self.imageView.bounds.size.height * self.zoomScale;
        if (scaledH <= self.stageClip.bounds.size.height + 1.0) return NO;
        CGPoint t = [(UIPanGestureRecognizer *)gestureRecognizer translationInView:self.stageClip];
        // 形状工具（方框/打码/高亮/放大镜）竖直拖是常态，提高滚动接管门槛；
        // 涂鸦/箭头/文字门槛低，竖直主导即滚动。
        BOOL shapeTool = (self.currentTool == STToolRectangle || self.currentTool == STToolMosaic ||
                          self.currentTool == STToolHighlight || self.currentTool == STToolMagnifier);
        CGFloat ratio = shapeTool ? 2.2 : 1.4;
        CGFloat minDist = shapeTool ? 18.0 : 12.0;
        return fabs(t.y) >= minDist && fabs(t.y) > fabs(t.x) * ratio;
    }
    return YES;
}

- (void)moveInertiaTick {
    if (self.cropping) { // 裁切中惯性不得再推图（框虽跟图走，也别漂）
        [self.moveLink invalidate]; self.moveLink = nil;
        return;
    }
    self.zoomOffset = CGPointMake(self.zoomOffset.x + self.moveVelocity.x / 60.0,
                                  self.zoomOffset.y + self.moveVelocity.y / 60.0);
    self.moveVelocity = CGPointMake(self.moveVelocity.x * 0.92, self.moveVelocity.y * 0.92);
    [self clampZoomOffset];
    [self applyZoomTransform];
    if (hypot(self.moveVelocity.x, self.moveVelocity.y) < 30.0) {
        [self.moveLink invalidate]; self.moveLink = nil;
    }
}
- (void)handleLongScrollPan:(UIPanGestureRecognizer *)gesture {
    if ([self editorBusy] || self.cropping) return; // 裁切中单指只拖框
    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self.moveLink invalidate]; self.moveLink = nil;
    }
    if (gesture.state == UIGestureRecognizerStateEnded && self.currentTool == STToolMove) {
        self.moveVelocity = [gesture velocityInView:self.stageClip];
        if (hypot(self.moveVelocity.x, self.moveVelocity.y) > 80.0) {
            self.moveLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(moveInertiaTick)];
            [self.moveLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
        return;
    }
    CGPoint translation = [gesture translationInView:self.stageClip];
    if (self.currentTool == STToolMove)
        self.zoomOffset = CGPointMake(self.zoomOffset.x + translation.x, self.zoomOffset.y + translation.y);
    else
        self.zoomOffset = CGPointMake(self.zoomOffset.x, self.zoomOffset.y + translation.y);
    [gesture setTranslation:CGPointZero inView:self.stageClip];
    [self clampZoomOffset];
    [self applyZoomTransform];
}

- (void)handleTwoFingerPan:(UIPanGestureRecognizer *)gesture {
    // 长图未放大时纵向溢出同样可双指平移（原版只在放大后平移）。
    BOOL overflow = self.imageView.bounds.size.height * self.zoomScale >
                    self.stageClip.bounds.size.height + 1.0;
    if ([self editorBusy] || (self.zoomScale <= 1.001 && !overflow)) return;
    CGPoint translation = [gesture translationInView:self.stageClip];
    self.zoomOffset = CGPointMake(self.zoomOffset.x + translation.x, self.zoomOffset.y + translation.y);
    [gesture setTranslation:CGPointZero inView:self.stageClip];
    [self clampZoomOffset];
    [self applyZoomTransform];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

#pragma mark toolbar UI

// 工具槽位 frame：基准等宽 itemW（窄屏保底 33pt、超出可滚动，宽屏封顶 54pt），
// 工具槽位 frame：槽位宽 = 该工具底砖边长 + 固定间隙 kSTToolTileGap，
// 底砖在槽位内水平居中，故任意相邻底砖间隙恒为 kSTToolTileGap（等距固定）。
// 选中底砖 32→42 放大 10pt、槽位同步加宽 10pt，左右邻居被挤开恰好放大
// 增量、间隙不变；总宽随选中增长 10pt，超出内宽由横向滚动容纳，内容放得
// 下时整排居中。槽位首尾相接平铺，邻居是真实让位不是被覆盖。
// 纵向：全部槽位占满工具行高 61pt，站起感只在按钮内的正方形背景块上
// （选中块底边齐平、向上长高），文字行整排对齐不动。
- (NSArray<NSValue *> *)toolButtonFrames {
    NSUInteger count = self.toolButtons.count;
    CGFloat innerW = self.toolScroll.bounds.size.width;
    CGFloat toolsH = self.toolScroll.bounds.size.height;
    if (!count || innerW <= 0.0 || toolsH <= 0.0) return @[];
    NSMutableArray<NSNumber *> *widths = [NSMutableArray arrayWithCapacity:count];
    CGFloat totalW = 0.0;
    for (NSUInteger i = 0; i < count; i++) {
        NSInteger code = self.toolButtons[i].tag;
        BOOL selected = STToolIsSelectableTool((STTool)code) &&
                        code == (NSInteger)self.currentTool;
        CGFloat tile = selected ? kSTToolSelectedTileSize : kSTToolTileSize;
        CGFloat width = tile + kSTToolTileGap;
        [widths addObject:@(width)];
        totalW += width;
    }
    NSMutableArray<NSValue *> *frames = [NSMutableArray arrayWithCapacity:count];
    CGFloat x = MAX(0.0, (innerW - totalW) / 2.0); // 放得下整排居中，放不下靠左滚动
    for (NSUInteger i = 0; i < count; i++) {
        CGFloat width = widths[i].doubleValue;
        // 全部槽位同高占满工具行；toolsH 异常偏小时钳制不越界。
        CGFloat slotH = MIN(kSTToolSlotHeight, toolsH);
        [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, toolsH - slotH, width, slotH)]];
        x += width;
    }
    return frames;
}

// 把槽位 frame 落到按钮上。animated 且已有旧布局、窗口在屏时用弹簧过渡：
// 全部按钮 frame 与按钮内图标/标题/背景几何在同一动画块内改到目标值，
// 同一弹簧曲线下槽位全程首尾相接（过冲时选中更宽更高、邻居更窄，仍不重叠不留缝）；
// 槽位 y/高与背景块/图标/标题同曲线过渡，标题合成 y 全程恒为工具行 43 不跳。
// 目标 frame 与已落位相同直接返回，频繁的 refresh/layout 不打断动画。
- (void)applyToolButtonLayoutAnimated:(BOOL)animated {
    NSArray<NSValue *> *frames = [self toolButtonFrames];
    if (!frames.count || frames.count != self.toolButtons.count) return;
    if (self.appliedToolFrames.count == frames.count) {
        BOOL same = YES;
        for (NSUInteger i = 0; i < frames.count; i++) {
            if (!CGRectEqualToRect(frames[i].CGRectValue,
                                   self.appliedToolFrames[i].CGRectValue)) {
                same = NO;
                break;
            }
        }
        if (same) return;
    }
    BOOL canAnimate = animated && self.appliedToolFrames.count == frames.count &&
                      self.view.window != nil;
    self.appliedToolFrames = frames;
    self.toolScroll.contentSize =
        CGSizeMake(CGRectGetMaxX(frames.lastObject.CGRectValue),
                   self.toolScroll.bounds.size.height);
    void (^applyFrames)(void) = ^{
        for (NSUInteger i = 0; i < frames.count; i++) {
            UIButton *button = self.toolButtons[i];
            button.frame = frames[i].CGRectValue;
            if ([button isKindOfClass:STToolButton.class]) {
                [button setNeedsLayout];
                [button layoutIfNeeded]; // 背景加高/图标放大上移与槽位同曲线过渡
            }
        }
    };
    if (canAnimate) {
        [UIView animateWithDuration:0.42 delay:0.0 usingSpringWithDamping:0.72
              initialSpringVelocity:0.0
                            options:UIViewAnimationOptionAllowUserInteraction |
                                    UIViewAnimationOptionBeginFromCurrentState
                         animations:applyFrames completion:nil];
        // 窄屏内容可滚动时确保站起的选中槽位完整可见；内容放得下或已可见
        // 则不动滚动位置，避免选中首个工具时被内缩目标拽出回弹。
        if (self.toolScroll.contentSize.width > self.toolScroll.bounds.size.width + 0.5) {
            for (NSUInteger i = 0; i < self.toolButtons.count; i++) {
                NSInteger code = self.toolButtons[i].tag;
                if ((STToolIsStyleTool((STTool)code) || code == STToolMove) && code == (NSInteger)self.currentTool) {
                    CGRect visible = CGRectMake(self.toolScroll.contentOffset.x, 0.0,
                                                self.toolScroll.bounds.size.width,
                                                self.toolScroll.bounds.size.height);
                    if (!CGRectContainsRect(visible, frames[i].CGRectValue))
                        [self.toolScroll scrollRectToVisible:CGRectInset(frames[i].CGRectValue, -2.0, 0.0)
                                                    animated:YES];
                    break;
                }
            }
        }
    } else {
        // 瞬间重排（首帧/旋转改尺寸）：先摘掉旧 frame 动画，否则旧弹簧会
        // 继续覆盖呈现值、结束时再跳到新值。transform 按压反馈不在此列。
        for (UIButton *button in self.toolButtons) {
            [button.layer removeAnimationForKey:@"position"];
            [button.layer removeAnimationForKey:@"bounds"];
            if ([button isKindOfClass:STToolButton.class]) {
                STToolButton *toolButton = (STToolButton *)button;
                [toolButton.iconView.layer removeAnimationForKey:@"position"];
                [toolButton.iconView.layer removeAnimationForKey:@"bounds"];
                [toolButton.captionLabel.layer removeAnimationForKey:@"position"];
                [toolButton.captionLabel.layer removeAnimationForKey:@"bounds"];
                [toolButton.selectionBackground.layer removeAnimationForKey:@"position"];
                [toolButton.selectionBackground.layer removeAnimationForKey:@"bounds"];
            }
        }
        applyFrames();
    }
}

- (void)refreshToolButtons {
    NSArray<NSArray<NSString *> *> *items = [self toolItems];
    for (NSUInteger i = 0; i < self.toolButtons.count && i < items.count; i++) {
        UIButton *button = self.toolButtons[i];
        STToolButton *toolButton = [button isKindOfClass:STToolButton.class] ? (STToolButton *)button : nil;
        NSInteger code = button.tag;
        BOOL selectable = STToolIsSelectableTool((STTool)code);
        BOOL selected = selectable && (code == (NSInteger)self.currentTool);
        BOOL enabled = ![self editorBusy];
        if (code == STToolUndo) enabled = enabled && self.undoStack.count > 0;
        else if (code == STToolRedo) enabled = enabled && self.redoStack.count > 0;
        // 选中图标按 29pt 渲染保证放大后清晰，未选中 22pt；切换时 frame 同步弹簧过渡。
        UIImage *icon = STIconNamedSized(items[i][1],
                                         selected ? kSTToolSelectedIconSize : kSTToolIconSize)
                        ?: [UIImage systemImageNamed:@"circle"];
        if (toolButton) {
            toolButton.lightForeground = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
            [toolButton setIcon:icon title:items[i][0] color:STToolAccentColor(code) selected:selected enabled:enabled];
        } else {
            UIButtonConfiguration *style = [UIButtonConfiguration plainButtonConfiguration];
            style.image = icon;
            style.title = items[i][0];
            style.imagePlacement = NSDirectionalRectEdgeTop;
            style.baseForegroundColor = STToolAccentColor(code);
            button.configuration = style;
            button.backgroundColor = [STToolAccentColor(code) colorWithAlphaComponent:selected ? 0.34 : 0.16];
            button.enabled = enabled;
            button.alpha = enabled ? 1.0 : 0.32;
        }
    }
    // 选中变化时站起/让位弹簧过渡；选中未变的刷新（忙碌/撤销等）目标 frame
    // 相同，apply 内部直接返回，不重启动画。
    [self applyToolButtonLayoutAnimated:YES];
}

- (void)refreshFrameButton {
    if (!self.frameButton) return;
    NSString *title = self.selectedMockupFile.length
        ? [NSString stringWithFormat:@"套壳 · %@", STEditorMockupShortName(self.selectedMockupFile)]
        : @"套壳";
    [self applyPillStyleToButton:self.frameButton title:title primary:NO];
    self.frameButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    BOOL busy = [self editorBusy];
    self.frameButton.enabled = !busy;
    self.frameButton.alpha = busy ? 0.45 : 1.0;
}

#pragma mark mockup sheet

- (void)mockupButtonPressed {
    if ([self editorBusy] || self.finished || self.cropping) return;
    [self haptic:UIImpactFeedbackStyleLight];
    if (self.mockupSheet && !self.mockupSheet.hidden) {
        [self hideMockupSheet];
        return;
    }
    [self showMockupSheet];
}

- (void)hideMockupSheet {
    if (!self.mockupSheet || self.mockupSheet.hidden) return;
    UIView *sheet = self.mockupSheet;
    [UIView animateWithDuration:0.22 animations:^{
        sheet.transform = CGAffineTransformMakeTranslation(0, sheet.bounds.size.height);
    } completion:^(__unused BOOL finished) {
        sheet.hidden = YES;
        sheet.transform = CGAffineTransformIdentity;
    }];
}

- (void)showMockupSheet {
    STEditorPrewarmMockups(); // 后台预解码缩略图/壳图，滑动选材不卡
    if (!SSMockupPackInstalled() || SSMockupList().count == 0) {
        [self showToast:@"未导入套壳素材包"];
        return;
    }
    if (!self.mockupSheet) {
        UIView *sheet = [[UIView alloc] initWithFrame:CGRectZero];
        sheet.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
            return trait.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithWhite:0.10 alpha:0.97]
                : [UIColor colorWithWhite:1 alpha:0.97];
        }];
        sheet.layer.cornerRadius = 22;
        sheet.layer.cornerCurve = kCACornerCurveContinuous;
        sheet.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        sheet.layer.shadowColor = UIColor.blackColor.CGColor;
        sheet.layer.shadowOpacity = 0.18;
        sheet.layer.shadowRadius = 18;
        sheet.layer.shadowOffset = CGSizeMake(0, -4);
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 200, 22)];
        title.text = @"选择套壳素材";
        title.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
        title.textColor = UIColor.labelColor;
        [sheet addSubview:title];
        UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
        [close setTitle:@"关闭" forState:UIControlStateNormal];
        close.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        close.frame = CGRectMake(self.view.bounds.size.width - 66, 6, 54, 26);
        close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [close addTarget:self action:@selector(hideMockupSheet)
            forControlEvents:UIControlEventTouchUpInside];
        [sheet addSubview:close];
        self.mockupScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
        self.mockupScroll.showsHorizontalScrollIndicator = NO;
        self.mockupScroll.alwaysBounceHorizontal = YES;
        [sheet addSubview:self.mockupScroll];
        self.mockupSheet = sheet;
        [self.view addSubview:sheet];
    }
    [self rebuildMockupItems];
    self.mockupSheet.hidden = NO;
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    [self.view bringSubviewToFront:self.mockupSheet];
    self.mockupSheet.transform =
        CGAffineTransformMakeTranslation(0, self.mockupSheet.bounds.size.height);
    [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.88
          initialSpringVelocity:0.4 options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.mockupSheet.transform = CGAffineTransformIdentity;
    } completion:nil];
    // 滚动到当前选中素材
    if (self.selectedMockupFile.length) {
        NSArray *items = SSMockupList();
        for (NSUInteger i = 0; i < items.count; i++) {
            if ([items[i][@"file"] isEqualToString:self.selectedMockupFile]) {
                CGFloat x = 12 + (i + 1) * 84.0 - self.view.bounds.size.width / 2.0 + 38;
                CGFloat maxX = MAX(0, self.mockupScroll.contentSize.width -
                                      self.mockupScroll.bounds.size.width);
                [self.mockupScroll setContentOffset:CGPointMake(MIN(MAX(0, x), maxX), 0)
                                           animated:NO];
                break;
            }
        }
    }
}

- (void)rebuildMockupItems {
    for (UIView *v in [self.mockupScroll.subviews copy]) [v removeFromSuperview];
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    [entries addObject:@{@"file": @"", @"name": @"无套壳"}];
    for (NSDictionary *item in SSMockupList())
        [entries addObject:@{@"file": item[@"file"] ?: @"",
                              @"name": STEditorMockupShortName(item[@"file"])}];
    CGFloat itemW = 76, gap = 8, x = 12;
    for (NSUInteger i = 0; i < entries.count; i++) {
        NSString *file = entries[i][@"file"];
        BOOL selected = file.length
            ? [file isEqualToString:self.selectedMockupFile]
            : self.selectedMockupFile.length == 0;
        UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(x, 4, itemW, 134)];
        UIImageView *thumb = [[UIImageView alloc]
            initWithFrame:CGRectMake(8, 0, itemW - 16, 100)];
        thumb.contentMode = UIViewContentModeScaleAspectFit;
        thumb.layer.cornerRadius = 10;
        thumb.layer.masksToBounds = YES;
        thumb.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.06];
        if (file.length) thumb.image = SSMockupThumbnail(file); // 命中预缓存
        else {
            thumb.image = [UIImage systemImageNamed:@"slash.circle"];
            thumb.tintColor = UIColor.secondaryLabelColor;
            thumb.contentMode = UIViewContentModeCenter;
        }
        if (selected) {
            thumb.layer.borderWidth = 2.5;
            thumb.layer.borderColor = UIColor.systemBlueColor.CGColor;
        }
        [cell addSubview:thumb];
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(0, 103, itemW, 28)];
        name.text = entries[i][@"name"];
        name.font = [UIFont systemFontOfSize:10.5
                                      weight:selected ? UIFontWeightBold
                                                      : UIFontWeightRegular];
        name.textColor = selected ? UIColor.systemBlueColor : UIColor.labelColor;
        name.textAlignment = NSTextAlignmentCenter;
        name.numberOfLines = 2;
        name.lineBreakMode = NSLineBreakByTruncatingTail; // 长名截断
        [cell addSubview:name];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = cell.bounds;
        button.tag = (NSInteger)i;
        button.accessibilityLabel = entries[i][@"name"];
        [button addTarget:self action:@selector(mockupItemPressed:)
            forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *previewPress =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self
                action:@selector(mockupItemLongPressed:)];
        previewPress.minimumPressDuration = 0.35;
        previewPress.allowableMovement = 14.0;
        previewPress.cancelsTouchesInView = YES;
        [button addGestureRecognizer:previewPress];
        [cell addSubview:button];
        [self.mockupScroll addSubview:cell];
        x += itemW + gap;
    }
    self.mockupScroll.contentSize = CGSizeMake(x - gap + 12, 142);
}

- (void)mockupItemLongPressed:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) {
        UIButton *sender = (UIButton *)press.view;
        NSArray *items = SSMockupList();
        NSInteger index = sender.tag - 1; // 0 = 无套壳
        if (index < 0 || index >= (NSInteger)items.count) return;
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
        SSMockupPreviewShowFromView(sender, items[(NSUInteger)index]);
    } else if (press.state == UIGestureRecognizerStateEnded ||
               press.state == UIGestureRecognizerStateCancelled ||
               press.state == UIGestureRecognizerStateFailed) {
        SSMockupPreviewHide(); // 松手关闭，不触发点按选材
    }
}

- (void)mockupItemPressed:(UIButton *)sender {
    if ([self editorBusy] || self.finished) return;
    NSMutableArray<NSString *> *files = [NSMutableArray arrayWithObject:@""];
    for (NSDictionary *item in SSMockupList()) [files addObject:item[@"file"] ?: @""];
    if (sender.tag < 0 || sender.tag >= (NSInteger)files.count) return;
    NSString *file = files[(NSUInteger)sender.tag];
    [self haptic:UIImpactFeedbackStyleLight];
    [self hideMockupSheet];
    [self selectMockupFile:file.length ? file : nil];
}

- (void)selectMockupFile:(NSString *)file {
    if ([self editorBusy] || self.finished) return;
    BOOL same = (file.length == 0 && self.selectedMockupFile.length == 0) ||
                [file isEqualToString:self.selectedMockupFile];
    if (same && (self.framed || file.length == 0)) return;
    if (file.length == 0) {
        self.selectedMockupFile = nil;
        gSTEditorSelectedMockupFile = nil;
        if (self.framed) [self framePressed]; // 取消套壳切回原图
        [self refreshFrameButton];
        return;
    }
    if (self.framed) {
        // 切换素材：先回套壳前原图再套新壳，绝不双层套壳；一次撤销
        // 回到切换前。标注独立于套壳层：回原图时逆映射、套新壳时正
        // 映射，换壳不丢编辑特效。原图真被回收时宁可明说无法切换，
        // 也不在已套壳图上再套一层，且不动撤销栈/全图任务。
        if (![self canRestoreUnframedState]) {
            [self showAlertTitle:@"无法切换套壳"
                         message:@"套壳前原图已被系统回收，无法切换素材。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        [self pushUndoState];
        self.frameJob.cancelled = YES;
        if (![self restoreUnframedState]) { // 预查后仍失败（文件损坏等）：不冒充原图继续套
            [self showAlertTitle:@"无法切换套壳"
                         message:@"套壳前原图已被系统回收，无法切换素材。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        self.selectedMockupFile = file;
        gSTEditorSelectedMockupFile = [file copy];
        [self applySelectedFramePushUndo:NO];
    } else {
        self.selectedMockupFile = file;
        gSTEditorSelectedMockupFile = [file copy];
        [self applySelectedFramePushUndo:YES];
    }
    [self refreshFrameButton];
}

- (void)addStyleSliderKey:(NSString *)key label:(NSString *)label min:(CGFloat)min max:(CGFloat)max value:(CGFloat)value sliderWidth:(CGFloat)sliderWidth x:(CGFloat *)xPtr {
    CGFloat x = *xPtr;
    UIFont *labelFont = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    CGFloat labelWidth = ceil([label sizeWithAttributes:@{NSFontAttributeName: labelFont}].width);
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(x, 8, labelWidth, 20)];
    title.font = labelFont;
    title.textColor = UIColor.secondaryLabelColor;
    title.text = label;
    title.userInteractionEnabled = NO;
    [self.stylePanel addSubview:title];
    x += labelWidth + 4.0;
    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(x, 1, sliderWidth, 34)];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = value;
    slider.minimumTrackTintColor = UIColor.systemBlueColor;
    slider.maximumTrackTintColor = [UIColor.labelColor colorWithAlphaComponent:0.16];
    slider.accessibilityIdentifier = key;
    slider.accessibilityLabel = label;
    [slider addTarget:self action:@selector(styleSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self.stylePanel addSubview:slider];
    self.styleSliders[key] = slider;
    x += sliderWidth + 2.0;
    UILabel *valueLabel = [[UILabel alloc] initWithFrame:CGRectMake(x, 8, 30, 20)];
    valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightBold];
    valueLabel.textColor = UIColor.labelColor;
    valueLabel.textAlignment = NSTextAlignmentLeft;
    valueLabel.userInteractionEnabled = NO;
    [self.stylePanel addSubview:valueLabel];
    self.styleValueLabels[key] = valueLabel;
    x += 30.0;
    *xPtr = x;
}

- (void)rebuildStylePanel {
    for (UIView *view in [self.stylePanel.subviews copy]) [view removeFromSuperview];
    [self.styleSliders removeAllObjects];
    [self.styleValueLabels removeAllObjects];
    self.sequenceButton = nil;
    self.colorButton = nil;
    if (!STToolIsStyleTool(self.currentTool)) {
        self.stylePanel.hidden = YES;
        return;
    }
    self.stylePanel.hidden = NO;
    NSInteger toolIndex = (NSInteger)self.currentTool;
    BOOL usesColor = (self.currentTool == STToolArrow || self.currentTool == STToolDoodle ||
                      self.currentTool == STToolRectangle || self.currentTool == STToolText ||
                      self.currentTool == STToolMagnifier);
    NSArray<NSString *> *keys = @[];
    NSArray<NSString *> *titles = @[];
    NSArray<NSNumber *> *mins = @[@0], *maxs = @[@1], *vals = @[@1];
    if (self.currentTool == STToolRectangle) {
        keys = @[@"thickness", @"rectRadius"];
        titles = @[@"粗细", @"圆角"];
        mins = @[@0.5, @0.0];
        maxs = @[@6.0, @36.0];
        vals = @[@(_thicknessValues[toolIndex]), @(self.rectCornerRadius)];
    } else if (self.currentTool == STToolArrow || self.currentTool == STToolDoodle) {
        keys = @[@"thickness"];
        titles = @[@"粗细"];
        // 箭头粗细上限 3 倍，涂鸦保持 2 倍。
        mins = @[@0.5];
        maxs = @[@(self.currentTool == STToolArrow ? 3.0 : 2.0)];
        vals = @[@(_thicknessValues[toolIndex])];
    } else if (self.currentTool == STToolText) {
        keys = @[@"font"];
        titles = @[@"字号"];
        mins = @[@0.5]; maxs = @[@10.0]; vals = @[@(_thicknessValues[STToolText])];
    } else if (self.currentTool == STToolHighlight) {
        keys = @[@"hlDepth", @"hlRadius"];
        titles = @[@"深浅", @"圆角"];
        mins = @[@0.15, @0.0]; maxs = @[@0.85, @36.0];
        vals = @[@(self.highlightStrength), @(self.highlightCornerRadius)];
    } else if (self.currentTool == STToolMosaic) {
        keys = @[@"mosaic"];
        titles = @[@"颗粒"];
        mins = @[@6.0]; maxs = @[@32.0]; vals = @[@(self.mosaicStrength)];
    } else if (self.currentTool == STToolMagnifier) {
        keys = @[@"magSize", @"magZoom"];
        titles = @[@"A区", @"倍数"];
        mins = @[@40.0, @1.2]; maxs = @[@220.0, @4.0];
        vals = @[@(self.magnifierSize), @(self.magnifierZoom)];
    }

    CGFloat screenWidth = MAX(self.view.bounds.size.width, UIScreen.mainScreen.bounds.size.width);
    CGFloat dockW = MIN(screenWidth - 12.0, 392.0);
    CGFloat avail = dockW - 24.0;
    if (usesColor) avail -= 32.0;
    if (self.currentTool == STToolArrow) avail -= 34.0;
    UIFont *measureFont = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    CGFloat overhead = 0.0;
    for (NSString *title in titles) {
        overhead += ceil([title sizeWithAttributes:@{NSFontAttributeName: measureFont}].width) + 4.0 + 2.0 + 30.0;
    }
    if (titles.count > 1) overhead += 8.0 * (titles.count - 1);
    CGFloat sliderWidth = titles.count ? floor((avail - overhead) / titles.count) : 80.0;
    sliderWidth = MAX(72.0, MIN(sliderWidth, 280.0));

    CGFloat x = 12.0;
    const CGFloat centerY = 18.0;
    if (usesColor) {
        UIButton *colorButton = [UIButton buttonWithType:UIButtonTypeCustom];
        colorButton.frame = CGRectMake(x, centerY - 13.0, 26.0, 26.0);
        colorButton.layer.cornerRadius = 13.0;
        colorButton.layer.borderWidth = 2.0;
        colorButton.layer.borderColor = [UIColor.labelColor colorWithAlphaComponent:0.20].CGColor;
        UIColor *current = [self currentStrokeColor];
        if (CGColorGetAlpha(current.CGColor) < 0.02) {
            colorButton.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.08];
        } else {
            colorButton.backgroundColor = current;
        }
        colorButton.accessibilityLabel = @"颜色";
        [colorButton addTarget:self action:@selector(colorPickerTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.stylePanel addSubview:colorButton];
        self.colorButton = colorButton;
        x += 32.0;
    }
    for (NSUInteger i = 0; i < keys.count; i++) {
        if (i > 0) x += 8.0;
        [self addStyleSliderKey:keys[i] label:titles[i] min:mins[i].doubleValue max:maxs[i].doubleValue
                           value:vals[i].doubleValue sliderWidth:sliderWidth x:&x];
    }
    if (self.currentTool == STToolArrow) {
        x += 4.0;
        UIButton *sequence = [UIButton buttonWithType:UIButtonTypeCustom];
        sequence.frame = CGRectMake(x, centerY - 14.0, 28.0, 28.0);
        sequence.layer.cornerRadius = 8.0;
        [sequence setTitle:@"#" forState:UIControlStateNormal];
        [sequence setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        sequence.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
        sequence.accessibilityLabel = @"箭头编号";
        [sequence addTarget:self action:@selector(sequenceButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [self.stylePanel addSubview:sequence];
        self.sequenceButton = sequence;
        x += 28.0;
    }
    self.stylePanelWidth = x + 12.0;
    if (self.stylePanelWidth > 0 && dockW > self.stylePanelWidth) {
        CGFloat shift = (dockW - self.stylePanelWidth) / 2.0;
        for (UIView *sub in self.stylePanel.subviews) sub.frame = CGRectOffset(sub.frame, shift, 0);
    }
    [self refreshStylePanelSelection];
    [self.view setNeedsLayout];
}

- (void)formatSliderValueKey:(NSString *)key {
    UILabel *label = self.styleValueLabels[key];
    if (!label) return;
    if ([key isEqualToString:@"thickness"] || [key isEqualToString:@"font"]) {
        NSInteger tool = [key isEqualToString:@"font"] ? STToolText : (NSInteger)self.currentTool;
        CGFloat thicknessValue = (tool >= 0 && tool < 7 && tool != STToolMagnifier)
            ? _thicknessValues[tool] : 1.0;
        label.text = [NSString stringWithFormat:@"%.1f", thicknessValue];
    } else if ([key isEqualToString:@"hlDepth"]) {
        label.text = [NSString stringWithFormat:@"%ld%%", (long)llround(self.highlightStrength * 100.0)];
    } else if ([key isEqualToString:@"hlRadius"]) {
        label.text = [NSString stringWithFormat:@"%ld", (long)llround(self.highlightCornerRadius)];
    } else if ([key isEqualToString:@"rectRadius"]) {
        label.text = [NSString stringWithFormat:@"%ld", (long)llround(self.rectCornerRadius)];
    } else if ([key isEqualToString:@"mosaic"]) {
        label.text = [NSString stringWithFormat:@"%ld", (long)llround(self.mosaicStrength)];
    } else if ([key isEqualToString:@"magSize"]) {
        label.text = [NSString stringWithFormat:@"%ld", (long)llround(self.magnifierSize)];
    } else if ([key isEqualToString:@"magZoom"]) {
        label.text = [NSString stringWithFormat:@"%.1f×", self.magnifierZoom];
    }
}

- (void)syncStyleSliderValues {
    for (NSString *key in self.styleSliders) {
        UISlider *slider = self.styleSliders[key];
        if ([key isEqualToString:@"thickness"] && self.currentTool != STToolMagnifier &&
            (NSInteger)self.currentTool >= 0 && (NSInteger)self.currentTool < 7)
            slider.value = _thicknessValues[(NSInteger)self.currentTool];
        else if ([key isEqualToString:@"font"]) slider.value = _thicknessValues[STToolText];
        else if ([key isEqualToString:@"hlDepth"]) slider.value = self.highlightStrength;
        else if ([key isEqualToString:@"hlRadius"]) slider.value = self.highlightCornerRadius;
        else if ([key isEqualToString:@"rectRadius"]) slider.value = self.rectCornerRadius;
        else if ([key isEqualToString:@"mosaic"]) slider.value = self.mosaicStrength;
        else if ([key isEqualToString:@"magSize"]) slider.value = self.magnifierSize;
        else if ([key isEqualToString:@"magZoom"]) slider.value = self.magnifierZoom;
        [self formatSliderValueKey:key];
    }
}

- (void)refreshStylePanelSelection {
    if (!STToolIsStyleTool(self.currentTool)) return;
    if (self.colorButton) {
        UIColor *current = [self currentStrokeColor];
        if (CGColorGetAlpha(current.CGColor) < 0.02) {
            self.colorButton.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.08];
        } else {
            self.colorButton.backgroundColor = current;
        }
        self.colorButton.layer.borderColor = [UIColor.labelColor colorWithAlphaComponent:0.20].CGColor;
    }
    if (self.sequenceButton) {
        BOOL on = self.arrowNumberingEnabled;
        self.sequenceButton.backgroundColor = on ? UIColor.systemBlueColor : [UIColor.labelColor colorWithAlphaComponent:0.08];
        [self.sequenceButton setTitleColor:(on ? UIColor.whiteColor : UIColor.labelColor) forState:UIControlStateNormal];
    }
    [self syncStyleSliderValues];
}

// 滑杆是否会改到当前选中标注（与 styleSliderChanged 的分支一一对应）。
- (BOOL)styleKey:(NSString *)key affectsAnnotation:(STEditorAnnotation *)annotation {
    if (!annotation) return NO;
    if ([key isEqualToString:@"thickness"])
        return annotation.kind == STAnnotationKindArrow || annotation.kind == STAnnotationKindRectangle;
    if ([key isEqualToString:@"font"]) return annotation.kind == STAnnotationKindText;
    if ([key isEqualToString:@"hlDepth"] || [key isEqualToString:@"hlRadius"])
        return annotation.kind == STAnnotationKindHighlight;
    if ([key isEqualToString:@"rectRadius"]) return annotation.kind == STAnnotationKindRectangle;
    if ([key isEqualToString:@"mosaic"]) return annotation.kind == STAnnotationKindMosaic;
    if ([key isEqualToString:@"magSize"] || [key isEqualToString:@"magZoom"])
        return annotation.kind == STAnnotationKindMagnifier;
    return NO;
}

- (void)styleSliderChanged:(UISlider *)slider {
    if ([self editorBusy]) return;
    NSString *key = slider.accessibilityIdentifier;
    if (!key.length) return;
    NSInteger toolIndex = (NSInteger)self.currentTool;
    CGFloat minSide = MAX(1.0, MIN(self.canvas.bounds.size.width, self.canvas.bounds.size.height));
    STEditorAnnotation *selected = nil;
    NSInteger sel = self.canvas.selectedIndex;
    if (sel >= 0 && sel < (NSInteger)self.canvas.annotations.count) selected = self.canvas.annotations[(NSUInteger)sel];
    // 改选中标注前先入撤销栈：连调只入一次，停顿 0.8 秒后下一轮再入。
    if ([self styleKey:key affectsAnnotation:selected]) {
        if (!self.styleUndoPushed) {
            [self pushUndoState];
            self.styleUndoPushed = YES;
        }
        NSInteger generation = ++self.styleUndoGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            STEditorViewController *strong = weakSelf;
            if (strong && strong.styleUndoGeneration == generation)
                strong.styleUndoPushed = NO;
        });
    }
    BOOL redraw = NO;
    CGRect sliderOldDirty = selected
        ? [self.canvas canvasDirtyRectForAnnotation:selected] : CGRectNull;
    if ([key isEqualToString:@"thickness"]) {
        // 只有带粗细滑杆的工具能写粗细槽位；面板重建后残留的旧滑杆在
        // 放大镜等工具下触发也不得污染 _thicknessValues。
        if (self.currentTool == STToolArrow || self.currentTool == STToolDoodle ||
            self.currentTool == STToolRectangle)
            _thicknessValues[toolIndex] = slider.value;
        if (selected && (selected.kind == STAnnotationKindArrow || selected.kind == STAnnotationKindRectangle)) {
            STTool baseTool = selected.kind == STAnnotationKindArrow ? STToolArrow : STToolRectangle;
            selected.lineWidth = STEditorBaseLineWidth(baseTool) * slider.value / minSide;
            selected.thicknessScale = slider.value;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"font"]) {
        _thicknessValues[STToolText] = slider.value;
        if (selected && selected.kind == STAnnotationKindText) {
            selected.lineWidth = STEditorBaseFontSize(STToolText) * slider.value / minSide;
            selected.thicknessScale = slider.value;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"hlDepth"]) {
        self.highlightStrength = slider.value;
        if (selected && selected.kind == STAnnotationKindHighlight) {
            selected.strength = slider.value;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"hlRadius"]) {
        self.highlightCornerRadius = slider.value;
        if (selected && selected.kind == STAnnotationKindHighlight) {
            selected.cornerRadius = slider.value / minSide;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"rectRadius"]) {
        self.rectCornerRadius = slider.value;
        self.canvas.rectCornerRadius = slider.value;
        if (selected && selected.kind == STAnnotationKindRectangle) {
            selected.cornerRadius = slider.value / minSide;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"mosaic"]) {
        self.mosaicStrength = slider.value;
        if (selected && selected.kind == STAnnotationKindMosaic) {
            selected.lineWidth = slider.value / minSide;
            redraw = YES;
        }
    } else if ([key isEqualToString:@"magSize"] && self.currentTool == STToolMagnifier) {
        self.magnifierSize = MAX(40.0, MIN(220.0, slider.value));
        if (selected && selected.kind == STAnnotationKindMagnifier) {
            // A 区围绕中心等比缩放至目标宽度，B 随倍数同步
            CGSize canvasSize = self.canvas.bounds.size;
            CGRect a = STRectToCanvas(selected.rect, canvasSize);
            if (a.size.width > 1) {
                CGFloat ratio = self.magnifierSize / a.size.width;
                CGSize ns = CGSizeMake(self.magnifierSize, a.size.height * ratio);
                CGPoint c = CGPointMake(CGRectGetMidX(a), CGRectGetMidY(a));
                CGRect nr = CGRectMake(MIN(MAX(0.0, c.x - ns.width / 2.0),
                                           MAX(0.0, canvasSize.width - ns.width)),
                                       MIN(MAX(0.0, c.y - ns.height / 2.0),
                                           MAX(0.0, canvasSize.height - ns.height)),
                                       MIN(ns.width, canvasSize.width),
                                       MIN(ns.height, canvasSize.height));
                selected.rect = STRectToNormalized(nr, canvasSize);
                selected.radius = nr.size.width;
                [self.canvas clampMagnifierDisplayForAnnotation:selected];
            }
            redraw = YES;
        }
    } else if ([key isEqualToString:@"magZoom"] && self.currentTool == STToolMagnifier) {
        // 倍数只写 magnifierZoom + 选中标注 strength，与粗细完全隔离。
        self.magnifierZoom = MAX(1.2, MIN(4.0, slider.value));
        if (selected && selected.kind == STAnnotationKindMagnifier) {
            selected.strength = self.magnifierZoom;
            [self.canvas clampMagnifierDisplayForAnnotation:selected];
            redraw = YES;
        }
    }
    [self formatSliderValueKey:key];
    [self applyCanvasStyle];
    if (redraw) {
        [self noteStateChanged];
        if ([key isEqualToString:@"hlDepth"]) {
            [self.canvas setNeedsDisplay]; // 面纱 alpha 整图变，只画可见瓦片
        } else {
            CGRect newDirty = selected
                ? [self.canvas canvasDirtyRectForAnnotation:selected] : CGRectNull;
            [self.canvas invalidateRect:CGRectIsNull(sliderOldDirty) ? newDirty
                : (CGRectIsNull(newDirty) ? sliderOldDirty
                                          : CGRectUnion(sliderOldDirty, newDirty))];
        }
    }
}

- (void)colorPickerTapped:(UIButton *)sender {
    if ([self editorBusy]) return;
    self.colorUndoPushed = NO;
    self.pickingTool = (NSInteger)self.currentTool;
    [self haptic:UIImpactFeedbackStyleLight];
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.selectedColor = [self currentStrokeColor];
    picker.supportsAlpha = (self.currentTool == STToolMagnifier);
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)applyPickedColor:(UIColor *)color {
    if (!color || [self editorBusy]) return;
    NSInteger tool = self.pickingTool >= 0 ? self.pickingTool : (NSInteger)self.currentTool;
    if (tool < 0 || tool >= 7 || tool >= (NSInteger)self.toolColors.count) return;
    STEditorAnnotation *annotation = nil;
    NSInteger sel = self.canvas.selectedIndex;
    if (sel >= 0 && sel < (NSInteger)self.canvas.annotations.count) {
        STEditorAnnotation *candidate = self.canvas.annotations[(NSUInteger)sel];
        if (candidate.kind == STAnnotationKindArrow || candidate.kind == STAnnotationKindRectangle ||
            candidate.kind == STAnnotationKindMagnifier || candidate.kind == STAnnotationKindText)
            annotation = candidate;
    }
    // 改选中标注（及工具色）前入撤销栈：取色器连续回调只入一次，
    // 快照里标注色与工具色都是改前值，撤销一并还原。
    if (annotation && !self.colorUndoPushed) {
        [self pushUndoState];
        self.colorUndoPushed = YES;
    }
    self.toolColors[(NSUInteger)tool] = color;
    if ((NSInteger)self.currentTool == tool) {
        self.canvas.strokeColor = color;
        [self refreshStylePanelSelection];
    }
    if (annotation) {
        annotation.color = color;
        [self noteStateChanged];
        [self.canvas invalidateAnnotation:annotation];
    }
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)controller {
    [self applyPickedColor:controller.selectedColor];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)controller {
    [self applyPickedColor:controller.selectedColor];
    self.colorUndoPushed = NO;
    self.pickingTool = -1;
}

- (void)sequenceButtonPressed:(UIButton *)sender {
    if ([self editorBusy]) return;
    self.arrowNumberingEnabled = !self.arrowNumberingEnabled;
    [self haptic:UIImpactFeedbackStyleLight];
    [self bounceButton:sender];
    [self applyCanvasStyle];
    [self refreshStylePanelSelection];
}

- (void)toolButtonPressed:(UIButton *)sender {
    if ([self editorBusy]) return; // 含复制/裁切/撤销/重做入口，忙碌中全锁
    NSInteger tag = sender.tag;
    if (tag == STToolUndo) { [self undoPressed]; return; }
    if (tag == STToolRedo) { [self redoPressed]; return; }
    if (tag == STToolCopy) { [self copyPressed]; return; }
    if (tag == STToolCrop) { [self cropPressed]; return; }
    if (tag == STToolMove) {
        self.currentTool = STToolMove;
        self.canvas.userInteractionEnabled = NO;
        [self refreshToolButtons];
        [self rebuildStylePanel];
        return;
    }
    if (!STToolIsStyleTool((STTool)tag)) return;
    self.canvas.userInteractionEnabled = YES;
    STToolButton *toolButton = [sender isKindOfClass:STToolButton.class] ? (STToolButton *)sender : nil;
    if ((NSInteger)self.currentTool == tag) {
        [toolButton playPressFeedback];
        return; // 已选中：画布无变化，不重绘
    }
    self.currentTool = (STTool)tag;
    self.canvas.selectedIndex = -1;
    [self haptic:UIImpactFeedbackStyleLight];
    // 不叠加按压缩小反馈：refreshToolButtons 的站起/让位弹簧就是选中反馈，
    // 两者叠加会互相抵消放大感。点已选中工具时仍走 playPressFeedback。
    [self applyCanvasStyle];
    [self rebuildStylePanel];
    [self refreshToolButtons];
    // 取消选中已由 canvas setter 只失效旧标注附近，选工具不整图重绘。
}

#pragma mark state & undo

- (STEditorSnapshot *)makeSnapshot {
    STEditorSnapshot *snapshot = [STEditorSnapshot new];
    snapshot.image = self.baseImage;
    snapshot.fullResolutionBaseImagePath = self.fullResolutionBaseImagePath;
    snapshot.baseImageIsSourcePreview = self.baseImageIsSourcePreview;
    snapshot.annotations = STCopyAnnotations(self.canvas.annotations);
    snapshot.framed = self.framed;
    snapshot.mockupFile = self.selectedMockupFile;
    snapshot.sourceIsRegion = self.sourceIsRegion;
    snapshot.watermarkBaked = self.watermarkBaked;
    snapshot.preFrameSnapshot = self.preFrameSnapshot;
    snapshot.sampler = self.sampler;
    snapshot.framedFullImage = self.framedFullImage;
    snapshot.frameJob = self.frameJob;
    snapshot.framedShellImage = self.framedShellImage;
    snapshot.frameHoleNormalized = self.frameHoleNormalized;
    snapshot.frameQuadNormalized = self.frameQuadNormalized;
    snapshot.toolColors = [self.toolColors copy];
    NSMutableArray<NSNumber *> *thickness = [NSMutableArray arrayWithCapacity:7];
    for (NSInteger i = 0; i < 7; i++)
        [thickness addObject:@(i == STToolMagnifier ? 1.0 : _thicknessValues[i])];
    snapshot.thicknessValues = thickness;
    snapshot.highlightStrength = self.highlightStrength;
    snapshot.highlightCornerRadius = self.highlightCornerRadius;
    snapshot.rectCornerRadius = self.rectCornerRadius;
    snapshot.mosaicStrength = self.mosaicStrength;
    snapshot.magnifierSize = self.magnifierSize;
    snapshot.magnifierZoom = self.magnifierZoom;
    snapshot.arrowNumberingEnabled = self.arrowNumberingEnabled;
    return snapshot;
}

- (void)restoreSnapshot:(STEditorSnapshot *)snapshot {
    if (!snapshot) return;
    // 取消套壳走这里：纯切回缓存图。样式与当前一致时跳过样式面板
    // 重建（整排滑杆/取色视图重建是主线程可见开销），只切图+标注。
    BOOL styleChanged = snapshot.toolColors.count &&
        ![snapshot.toolColors isEqualToArray:self.toolColors ?: @[]];
    if (!styleChanged) {
        for (NSInteger i = 0; i < 7 && i < (NSInteger)snapshot.thicknessValues.count; i++) {
            CGFloat value = i == STToolMagnifier
                ? 1.0 : snapshot.thicknessValues[(NSUInteger)i].doubleValue;
            if (fabs(value - _thicknessValues[i]) > 0.001) { styleChanged = YES; break; }
        }
    }
    if (!styleChanged)
        styleChanged = fabs(snapshot.highlightStrength - self.highlightStrength) > 0.001 ||
            fabs(snapshot.highlightCornerRadius - self.highlightCornerRadius) > 0.001 ||
            fabs(snapshot.rectCornerRadius - self.rectCornerRadius) > 0.001 ||
            fabs(snapshot.mosaicStrength - self.mosaicStrength) > 0.001 ||
            fabs(snapshot.magnifierSize - self.magnifierSize) > 0.001 ||
            fabs(snapshot.magnifierZoom - self.magnifierZoom) > 0.001 ||
            snapshot.arrowNumberingEnabled != self.arrowNumberingEnabled;
    self.baseImage = snapshot.image;
    self.fullResolutionBaseImagePath = snapshot.fullResolutionBaseImagePath;
    self.frameJob = snapshot.frameJob;
    self.framedFullImage = snapshot.framedFullImage
        ?: [snapshot.frameJob peekFullImage];
    self.baseImageIsSourcePreview = snapshot.baseImageIsSourcePreview;
    self.framed = snapshot.framed;
    self.selectedMockupFile = snapshot.mockupFile;
    gSTEditorSelectedMockupFile = [snapshot.mockupFile copy];
    self.sourceIsRegion = snapshot.sourceIsRegion;
    self.watermarkBaked = snapshot.watermarkBaked;
    self.preFrameSnapshot = snapshot.preFrameSnapshot;
    if (snapshot.toolColors.count) self.toolColors = [snapshot.toolColors mutableCopy];
    for (NSInteger i = 0; i < 7 && i < (NSInteger)snapshot.thicknessValues.count; i++)
        _thicknessValues[i] = i == STToolMagnifier
            ? 1.0 : snapshot.thicknessValues[(NSUInteger)i].doubleValue;
    _thicknessValues[STToolMagnifier] = 1.0;
    self.highlightStrength = snapshot.highlightStrength;
    self.highlightCornerRadius = snapshot.highlightCornerRadius;
    self.rectCornerRadius = snapshot.rectCornerRadius;
    self.mosaicStrength = snapshot.mosaicStrength;
    self.magnifierSize = snapshot.magnifierSize;
    self.magnifierZoom = snapshot.magnifierZoom;
    self.arrowNumberingEnabled = snapshot.arrowNumberingEnabled;
    self.styleUndoPushed = NO;
    self.styleUndoGeneration++; // 恢复前的滑杆停顿回调不得清掉恢复后的新一轮
    self.colorUndoPushed = NO;
    [self noteStateChanged];
    self.sampler = snapshot.sampler ?: [[STEditorImageSampler alloc] initWithImage:self.baseImage];
    self.framedShellImage = snapshot.framedShellImage;
    self.frameHoleNormalized = snapshot.frameHoleNormalized;
    self.frameQuadNormalized = snapshot.frameQuadNormalized;
    self.veilView.quadNormalized = snapshot.frameQuadNormalized;
    self.canvas.frameQuadNormalized = snapshot.frameQuadNormalized;
    self.veilView.shellImage = snapshot.framedShellImage;
    self.canvas.shellImage = snapshot.framedShellImage;
    self.veilView.baseImage = self.baseImage;
    self.canvas.sampler = self.sampler;
    self.canvas.baseImage = self.baseImage;
    [self.canvas.annotations setArray:STCopyAnnotations(snapshot.annotations)];
    [self.veilView syncBaseVisibility];
    self.canvas.selectedIndex = -1;
    self.imageView.image = self.baseImage;
    [self applyCanvasStyle];
    if (styleChanged) [self rebuildStylePanel]; // 滑杆/颜色/编号开关与恢复的样式一致
    [self.view setNeedsLayout];
    [self.canvas setNeedsDisplay];
    [self refreshFrameButton];
    [self refreshToolButtons];
    // 重做/撤销回套壳态：清 cancelled（取消套壳时置的），全图
    // 未就绪则重启后台全图（单飞认领，已在跑不重复；保存/复制
    // delivery 仍可等全图兜底）。
    if (self.framed && self.frameJob) {
        self.frameJob.cancelled = NO;
        if (!self.framedFullImage)
            [self runFrameFullJob:self.frameJob version:self.stateVersion];
    }
}

- (void)canvas:(STCanvasView *)canvas didSelectAnnotation:(STEditorAnnotation *)annotation {
    if (!annotation || !STToolIsStyleTool(self.currentTool)) return;
    // 换选标注即结束上一轮滑杆撤销分组：0.8 秒内改放大镜倍数再改另一
    // 标注粗细时，后者必须自己入撤销栈，不能被前一轮吞掉。
    self.styleUndoPushed = NO;
    self.styleUndoGeneration++;
    CGFloat minSide = MAX(1.0, MIN(canvas.bounds.size.width, canvas.bounds.size.height));
    STTool target = self.currentTool;
    if (annotation.kind == STAnnotationKindArrow) {
        target = STToolArrow;
        CGFloat value = annotation.lineWidth * minSide / MAX(0.1, STEditorBaseLineWidth(STToolArrow));
        _thicknessValues[STToolArrow] = MAX(0.5, MIN(3.0, value));
    } else if (annotation.kind == STAnnotationKindRectangle) {
        target = STToolRectangle;
        CGFloat value = annotation.lineWidth * minSide / MAX(0.1, STEditorBaseLineWidth(STToolRectangle));
        _thicknessValues[STToolRectangle] = MAX(0.5, MIN(6.0, value));
        self.rectCornerRadius = MAX(0.0, MIN(36.0, annotation.cornerRadius * minSide));
    } else if (annotation.kind == STAnnotationKindHighlight) {
        target = STToolHighlight;
        self.highlightStrength = MAX(0.15, MIN(0.85, annotation.strength > 0 ? annotation.strength : 0.55));
        self.highlightCornerRadius = MAX(0.0, annotation.cornerRadius * minSide);
    } else if (annotation.kind == STAnnotationKindMosaic) {
        target = STToolMosaic;
        self.mosaicStrength = MAX(6.0, MIN(32.0, annotation.lineWidth * minSide));
    } else if (annotation.kind == STAnnotationKindMagnifier) {
        target = STToolMagnifier;
        self.magnifierSize = MAX(40.0, MIN(220.0,
            annotation.rect.size.width * canvas.bounds.size.width));
        self.magnifierZoom = MAX(1.2, MIN(4.0, annotation.strength > 0 ? annotation.strength : 2.0));
        if (annotation.color) self.toolColors[STToolMagnifier] = annotation.color;
    } else if (annotation.kind == STAnnotationKindText) {
        target = STToolText;
        CGFloat value = annotation.lineWidth * minSide / MAX(0.1, STEditorBaseFontSize(STToolText));
        _thicknessValues[STToolText] = MAX(0.5, MIN(10.0, value));
        if (annotation.color) self.toolColors[STToolText] = annotation.color;
    } else {
        return;
    }
    if (target != self.currentTool) {
        self.currentTool = target;
        [self applyCanvasStyle];
        [self rebuildStylePanel];
        [self refreshToolButtons];
    } else {
        [self applyCanvasStyle];
        [self refreshStylePanelSelection];
    }
    [canvas setNeedsDisplay];
}

// 撤销/重做步数上限：与截图工具一致 200 步，撤销到底（标注独立层，
// 快照多为共享底图引用+标注副本；套壳/裁切步持有各自底图，内存告警
// 时仍只保留最近 1 步兜底）。
static const NSInteger kSTEditorUndoLimit = 200;

- (void)pushUndoState {
    [self.undoStack addObject:[self makeSnapshot]];
    while (self.undoStack.count > kSTEditorUndoLimit) [self.undoStack removeObjectAtIndex:0];
    [self.redoStack removeAllObjects];
    [self refreshToolButtons];
}

- (void)undoPressed {
    if ([self editorBusy] || !self.undoStack.count) return;
    [self haptic:UIImpactFeedbackStyleLight];
    STEditorSnapshot *current = [self makeSnapshot];
    STEditorSnapshot *snapshot = self.undoStack.lastObject;
    [self.undoStack removeLastObject];
    [self.redoStack addObject:current];
    while (self.redoStack.count > kSTEditorUndoLimit) [self.redoStack removeObjectAtIndex:0];
    [self restoreSnapshot:snapshot];
    self.canvas.alpha = 0.55;
    [UIView animateWithDuration:0.18 animations:^{ self.canvas.alpha = 1.0; }];
}

- (void)redoPressed {
    if ([self editorBusy] || !self.redoStack.count) return;
    [self haptic:UIImpactFeedbackStyleLight];
    STEditorSnapshot *current = [self makeSnapshot];
    STEditorSnapshot *snapshot = self.redoStack.lastObject;
    [self.redoStack removeLastObject];
    [self.undoStack addObject:current];
    while (self.undoStack.count > kSTEditorUndoLimit) [self.undoStack removeObjectAtIndex:0];
    [self restoreSnapshot:snapshot];
    self.canvas.alpha = 0.55;
    [UIView animateWithDuration:0.18 animations:^{ self.canvas.alpha = 1.0; }];
}

- (void)canvas:(STCanvasView *)canvas didLiveEditAnnotation:(STEditorAnnotation *)annotation {
    // 手势改字号/放大镜时滑杆与数值实时跟随（不重建面板，只同步值）。
    if (!annotation) return;
    [self noteStateChanged];
    CGFloat minSide = MAX(1.0, MIN(canvas.bounds.size.width, canvas.bounds.size.height));
    if (annotation.kind == STAnnotationKindText) {
        CGFloat value = annotation.lineWidth * minSide / MAX(0.1, STEditorBaseFontSize(STToolText));
        _thicknessValues[STToolText] = MAX(0.5, MIN(10.0, value));
    } else if (annotation.kind == STAnnotationKindMagnifier) {
        self.magnifierSize = MAX(40.0, MIN(220.0,
            annotation.rect.size.width * canvas.bounds.size.width));
        self.magnifierZoom = MAX(1.2, MIN(4.0,
            annotation.strength > 0 ? annotation.strength : 2.0));
    } else {
        return;
    }
    [self syncStyleSliderValues];
}

- (void)canvasWillChange:(STCanvasView *)canvas {
    [self pushUndoState];
}

- (void)canvasDidChange:(STCanvasView *)canvas {
    [self noteStateChanged];
    [self refreshToolButtons];
}

- (void)canvas:(STCanvasView *)canvas requestTextAtNormalizedPoint:(CGPoint)point {
    // 编辑界面内直接输入：文本框就出现在图片上、同一编辑窗口内弹系统键盘，
    // 输入实时预览；点「完成」/空白处确认落字，「取消」放弃。
    // 不再退出编辑界面去别的进程输入（旧跨进程路径已停用）。
    if (self.inlineTextView || [self editorBusy]) return; // 已在输入中/忙碌锁定，不重复开
    self.inlineTextPoint = point;

    // 编辑窗口挂前台活跃 scene（STShowEditorInternal 已选）并成为 key window，
    // 键盘焦点归编辑窗口；配合强制 Active 状态，SpringBoard 内也能弹键盘。
    UIWindow *editorWindow = self.view.window;
    [editorWindow makeKeyAndVisible];
    STSetForcedActiveState(YES);

    UIView *backdrop = [[UIView alloc] initWithFrame:self.view.bounds];
    backdrop.backgroundColor = UIColor.clearColor; // 不压暗画面
    backdrop.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [backdrop addGestureRecognizer:[[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(inlineTextBackdropTapped)]];
    [self.view addSubview:backdrop];
    self.inlineTextBackdrop = backdrop;

    UITextView *textView = [[UITextView alloc] initWithFrame:CGRectZero];
    textView.delegate = self;
    textView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    textView.layer.cornerRadius = 10;
    textView.layer.cornerCurve = kCACornerCurveContinuous;
    textView.textAlignment = NSTextAlignmentCenter;
    textView.font = [UIFont systemFontOfSize:
        STEditorBaseFontSize(STToolText) * [self currentThicknessScale]
        weight:UIFontWeightSemibold];
    textView.textColor = [self currentStrokeColor];
    textView.tintColor = UIColor.whiteColor;
    textView.returnKeyType = UIReturnKeyDone;
    textView.scrollEnabled = NO;
    textView.textContainerInset = UIEdgeInsetsMake(8, 10, 8, 10);

    UIToolbar *accessory = [[UIToolbar alloc]
        initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc]
        initWithTitle:@"取消" style:UIBarButtonItemStylePlain
               target:self action:@selector(inlineTextCancelTapped)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                             target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc]
        initWithTitle:@"完成" style:UIBarButtonItemStyleDone
               target:self action:@selector(inlineTextDoneTapped)];
    accessory.items = @[cancel, flex, done];
    textView.inputAccessoryView = accessory;

    [self.view addSubview:textView];
    self.inlineTextView = textView;
    [self layoutInlineTextView];
    [textView becomeFirstResponder];
    // 键盘动画期间窗口/scene 状态可能变化，稍后再确认一次焦点。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        STEditorViewController *strong = weakSelf;
        if (strong.inlineTextView && !strong.inlineTextView.isFirstResponder) {
            [strong.view.window makeKeyAndVisible];
            [strong.inlineTextView becomeFirstResponder];
            STDiagLog(@"inline text refocus");
        }
    });
}

- (void)layoutInlineTextView {
    UITextView *textView = self.inlineTextView;
    if (!textView) return;
    CGFloat width = MIN(320.0, self.view.bounds.size.width - 32.0);
    CGSize fit = [textView sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    CGFloat height = MAX(48.0, MIN(160.0, fit.height));
    // 落字点（归一化）换算到编辑视图坐标，文本框以该点为中心。
    CGPoint canvasPoint = CGPointMake(self.inlineTextPoint.x * self.canvas.bounds.size.width,
                                      self.inlineTextPoint.y * self.canvas.bounds.size.height);
    CGPoint center = [self.canvas convertPoint:canvasPoint toView:self.view];
    // 键盘占下半屏：落点太靠下时把输入框上移，保证输入可见
    // （落字位置仍是原落点，确认后文字回到落点，可再拖动）。
    CGFloat maxCenterY = self.view.bounds.size.height * 0.42;
    center.y = MIN(center.y, maxCenterY);
    center.x = MAX(width / 2 + 8,
                   MIN(self.view.bounds.size.width - width / 2 - 8, center.x));
    center.y = MAX(height / 2 + 60, center.y);
    textView.frame = CGRectMake(center.x - width / 2, center.y - height / 2,
                                width, height);
}

- (void)textViewDidChange:(UITextView *)textView {
    [self layoutInlineTextView]; // 输入实时预览，框随内容长高
}

- (BOOL)textView:(UITextView *)textView
    shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if ([text isEqualToString:@"\n"]) { // 回车 = 完成
        [self finishInlineText:YES];
        return NO;
    }
    return YES;
}

- (void)inlineTextBackdropTapped { [self finishInlineText:YES]; }
- (void)inlineTextDoneTapped { [self finishInlineText:YES]; }
- (void)inlineTextCancelTapped { [self finishInlineText:NO]; }

- (void)finishInlineText:(BOOL)commit {
    UITextView *textView = self.inlineTextView;
    if (!textView) return;
    NSString *text = [textView.text
        stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
    CGPoint point = self.inlineTextPoint;
    self.inlineTextView = nil;
    [textView resignFirstResponder];
    [textView removeFromSuperview];
    [self.inlineTextBackdrop removeFromSuperview];
    self.inlineTextBackdrop = nil;
    STSetForcedActiveState(NO);
    if (commit && text.length) {
        [self commitTextAnnotation:text atNormalizedPoint:point];
    }
}

- (void)commitTextAnnotation:(NSString *)text atNormalizedPoint:(CGPoint)point {
    if (!text.length || !self.canvas) return;
    STEditorAnnotation *annotation = [[STEditorAnnotation alloc] init];
    annotation.kind = STAnnotationKindText;
    annotation.text = text;
    annotation.color = [self currentStrokeColor];
    annotation.thicknessScale = [self currentThicknessScale];
    CGFloat minSide = MAX(1.0, MIN(self.canvas.bounds.size.width, self.canvas.bounds.size.height));
    annotation.lineWidth = STEditorBaseFontSize(STToolText) * [self currentThicknessScale] / minSide;
    CGPoint clamped = CGPointMake(MIN(MAX(0.02, point.x), 0.98), MIN(MAX(0.02, point.y), 0.98));
    annotation.start = clamped;
    annotation.end = clamped;
    [self.canvas commitExternalAnnotation:annotation];
    [self haptic:UIImpactFeedbackStyleMedium];
}

#pragma mark rendering / actions

// 纯输入渲染：主线程捕获状态、后台执行，保存/复制/套壳共用，不碰 VC 状态。
static UIImage *STEditorRenderFromInputs(NSString *fullPath, NSString *origPath,
                                         BOOL sourcePreview, BOOL framed,
                                         UIImage *baseImage, UIImage *origImage,
                                         NSArray<STEditorAnnotation *> *annotations,
                                         UIImage *shellImage,
                                         NSArray<NSNumber *> *quadNormalized) {
    UIImage *fullBase = fullPath.length
        ? STEditorLoadFullImage(fullPath, baseImage)
        : ((sourcePreview && !framed)
           ? STEditorLoadFullImage(origPath, origImage)
           : baseImage);
    if (!fullBase.CGImage) fullBase = baseImage;
    // 未套壳、未裁切时保留输入截图原始像素；套壳预览则从磁盘临时 PNG 读回原分辨率再合成。
    return STEditorRenderImage(fullBase, annotations, shellImage, quadNormalized) ?: fullBase;
}

- (UIImage *)renderedImage {
    if (self.renderedImageCache && self.renderedImageVersion == self.stateVersion)
        return self.renderedImageCache;
    UIImage *image = STEditorRenderFromInputs(self.fullResolutionBaseImagePath,
                                              self.originalSourceImagePath,
                                              self.baseImageIsSourcePreview, self.framed,
                                              (self.framed && self.framedFullImage) ? self.framedFullImage : self.baseImage,
                                              self.originalSourceImage,
                                              [self.canvas.annotations copy],
                                              self.framedShellImage,
                                              self.frameQuadNormalized);
    if (image) {
        self.renderedImageCache = image;
        self.renderedImageVersion = self.stateVersion;
    }
    return image;
}
// 当前版本已缓存的渲染图/PNG（无则 nil，后台补算后回填）。
- (UIImage *)cachedRenderedImage {
    return (self.renderedImageCache && self.renderedImageVersion == self.stateVersion)
        ? self.renderedImageCache : nil;
}
- (NSData *)cachedRenderedPNG {
    return (self.renderedPNGCache && self.renderedPNGVersion == self.stateVersion)
        ? self.renderedPNGCache : nil;
}
- (void)storeRenderedCacheImage:(UIImage *)image png:(NSData *)png version:(NSUInteger)version {
    if (version != self.stateVersion) return; // 期间内容已变，旧结果不入缓存
    if (image) {
        self.renderedImageCache = image;
        self.renderedImageVersion = version;
    }
    if (png) {
        self.renderedPNGCache = png;
        self.renderedPNGVersion = version;
    }
}

- (void)copyPressed {
    if ([self editorBusy] || self.finished) return; // 连点只交付一次
    self.deliveringInFlight = YES;
    [self refreshBusyState];
    NSUInteger version = self.stateVersion;
    UIImage *cached = [self cachedRenderedImage];
    NSString *fullPathIn = self.fullResolutionBaseImagePath;
    NSString *origPathIn = self.originalSourceImagePath;
    BOOL sourcePreview = self.baseImageIsSourcePreview;
    BOOL framed = self.framed;
    UIImage *baseIn = (self.framed && self.framedFullImage) ? self.framedFullImage : self.baseImage;
    UIImage *origIn = self.originalSourceImage;
    STEditorFrameFullJob *frameJob = self.framed ? self.frameJob : nil;
    NSArray<STEditorAnnotation *> *annotations = STCopyAnnotations(self.canvas.annotations);
    UIImage *shellIn = self.framedShellImage; // 高亮只压壳内原图
    NSArray<NSNumber *> *quadIn = self.frameQuadNormalized; // 面纱跟套壳几何走
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            // 套壳全图未就绪时等全图再交付，绝不交付小图预览。
            UIImage *baseForRender = baseIn;
            if (!cached && frameJob) {
                CFAbsoluteTime waitStart = CFAbsoluteTimeGetCurrent();
                UIImage *full = [frameJob fullImageForDelivery];
                if (full) baseForRender = full;
                STDiagLog([NSString stringWithFormat:
                    @"editor copy wait full %.0fms ok=%d",
                    (CFAbsoluteTimeGetCurrent() - waitStart) * 1000.0,
                    (int)(full != nil)]);
            }
            UIImage *image = cached ?: STEditorRenderFromInputs(fullPathIn, origPathIn,
                                                                sourcePreview, framed,
                                                                baseForRender, origIn, annotations, shellIn, quadIn);
            dispatch_async(dispatch_get_main_queue(), ^{
                STEditorViewController *strong = weakSelf;
                if (!strong) return;
                strong.deliveringInFlight = NO;
                if (strong.finished) return; // 已退出：不交付、不重复关界面
                if (!image) {
                    [strong refreshBusyState];
                    [strong showToast:@"复制失败，请重试"];
                    return;
                }
                [strong storeRenderedCacheImage:image png:nil version:version];
                [strong haptic:UIImpactFeedbackStyleMedium];
                // 长截图桥：复制交付给调用方（action=2），由调用方进剪贴板。
                gSSEEditedImage = image; gSSEAction = 2;
                [strong finishEditor];
            });
        }
    });
}

- (void)cancelPressed {
    if ([self editorBusy]) return; // 套壳/保存/复制中不取消，避免回调落空与临时文件泄漏
    [self finishEditor];
}

// 套壳前原图是否还在：preFrameSnapshot 与 originalSourceImage 都是
// strong 引用，didReceiveMemoryWarning 明确不丢（只清渲染缓存/壳
// 缓存、撤销栈留 1 步、清重做），releaseHeavyState 只在编辑器关闭
// 时跑。所以正常内存告警回收不掉原图；真丢只剩极端情况（临时
// 文件被系统清掉且预览图也已释放等），此时必须明说无法切换，
// 绝不拿已套壳底图冒充原图再套一层。
- (BOOL)canRestoreUnframedState {
    if (self.preFrameSnapshot.image) return YES;
    if (self.originalSourceImage) return YES;
    if (self.originalSourceImagePath.length &&
        [NSFileManager.defaultManager fileExistsAtPath:self.originalSourceImagePath])
        return YES;
    return !self.framed; // 未套壳时底图本身就是干净原图
}

// 回到未套壳状态：底图取 preFrameSnapshot（套壳前干净原图），标注
// 独立于套壳层——当前画布标注（套壳前+套壳后全部）按旧壳开口逆
// 映射回原图坐标，取消套壳/换壳都不丢编辑。preFrameSnapshot 丢失
// 时从 originalSourceImage（或其全分辨率临时文件）重建底图，标注
// 同样逆映射保留。原图真没了返回 NO 且不改任何状态，调用方明说
// 无法切换。调用方负责在恢复后重设 selectedMockupFile
// （restoreSnapshot 会按快照覆盖选择）。
- (BOOL)restoreUnframedState {
    if (![self canRestoreUnframedState]) return NO;
    NSArray<STEditorAnnotation *> *current =
        STCopyAnnotations(self.canvas.annotations);
    CGRect oldHole = self.frameHoleNormalized;
    CGSize framedSize = self.baseImage.size;
    STEditorSnapshot *snapshot = self.preFrameSnapshot;
    // 不提前清 preFrameSnapshot：重建失败返回 NO 时状态零改动；
    // 成功时 restoreSnapshot 会按快照的 preFrameSnapshot 覆盖。
    if (!snapshot || !snapshot.image) {
        snapshot = [self makeSnapshot]; // 借当前样式字段，避免滑杆/颜色被清零
        // 重建优先内存原图预览，其次磁盘全分辨率原图临时文件
        // （转预览图作底图并回填 originalSourceImage，后续换壳
        // 直接命中）；已套壳时绝不拿已套壳 baseImage 冒充原图
        // 再套一层（双层/假原图），未套壳时底图本身即干净原图。
        UIImage *rebuilt = self.originalSourceImage;
        if (!rebuilt && self.originalSourceImagePath.length) {
            UIImage *full = STEditorLoadFullImage(self.originalSourceImagePath, nil);
            if (full) rebuilt = STEditorPreviewImage(full);
            if (rebuilt) self.originalSourceImage = rebuilt; // 回填，后续换壳直接命中
        }
        snapshot.image = rebuilt ?: (self.framed ? nil : self.baseImage);
        if (!snapshot.image) return NO; // canRestore 已把关，兜底不冒充原图
        snapshot.fullResolutionBaseImagePath = nil;
        snapshot.baseImageIsSourcePreview =
            rebuilt != nil && self.originalSourceImagePath.length > 0;
        snapshot.annotations = @[];
        snapshot.framed = NO;
        snapshot.mockupFile = nil;
        snapshot.sourceIsRegion = NO;
        snapshot.watermarkBaked = NO;
        snapshot.preFrameSnapshot = nil;
        snapshot.sampler = nil;
        snapshot.framedFullImage = nil;
        snapshot.frameJob = nil;
        snapshot.framedShellImage = nil;
        snapshot.frameHoleNormalized = CGRectZero;
        snapshot.frameQuadNormalized = nil;
    }
    NSArray<STEditorAnnotation *> *mapped = current.count
        ? STEditorMapAnnotations(current, oldHole, framedSize,
                                 snapshot.image.size, NO)
        : @[];
    [self restoreSnapshot:snapshot];
    // 映射成功用映射后全集；几何不可用（旧状态）宁可原样保留标注
    // 也不丢编辑。无标注时保持快照口径。
    if (current.count) {
        [self.canvas.annotations setArray:mapped ?: current];
        self.canvas.selectedIndex = -1;
        [self.veilView syncBaseVisibility];
        [self.canvas setNeedsDisplay];
    }
    return YES;
}

- (void)framePressed {
    if ([self editorBusy] || self.finished) return;
    if (self.framed) {
        // 取消套壳：纯切回套壳前缓存图，不等后台全图/编码。
        // 只置 cancelled 让后台尽早放弃（重做回来保存时 delivery
        // 会重算），主线程零重渲染、零等待。
        CFAbsoluteTime cancelStart = CFAbsoluteTimeGetCurrent();
        if (![self canRestoreUnframedState]) {
            [self showAlertTitle:@"无法取消套壳"
                         message:@"套壳前原图已被系统回收，无法切回原图。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        self.frameJob.cancelled = YES;
        [self pushUndoState];
        if (![self restoreUnframedState]) { // 预查后仍失败：保持套壳态与选中素材不变
            [self showAlertTitle:@"无法取消套壳"
                         message:@"套壳前原图已被系统回收，无法切回原图。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        self.selectedMockupFile = nil;
        gSTEditorSelectedMockupFile = nil;
        [self refreshFrameButton];
        STDiagLog([NSString stringWithFormat:
            @"editor unframe %.0fms",
            (CFAbsoluteTimeGetCurrent() - cancelStart) * 1000.0]);
        return;
    }
    [self applySelectedFramePushUndo:YES];
}

- (void)applySelectedFramePushUndo:(BOOL)pushUndo {
    if ([self editorBusy] || self.finished) return;
    // 铁律：永不在已套壳底图上再套壳。正常路径进来 framed 必为 NO
    // （切换素材先 restoreUnframedState）；任何路径漏恢复时这里先回
    // 未套壳原图再套新壳，并保住本次选中的素材，绝不双层。
    if (self.framed) {
        NSString *wanted = self.selectedMockupFile;
        if (![self canRestoreUnframedState]) {
            [self showAlertTitle:@"无法切换套壳"
                         message:@"套壳前原图已被系统回收，无法切换素材。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        self.frameJob.cancelled = YES;
        if (![self restoreUnframedState]) { // 预查后仍失败：绝不在已套壳底图上再套一层
            [self showAlertTitle:@"无法切换套壳"
                         message:@"套壳前原图已被系统回收，无法切换素材。请先保存当前图片，再重新打开编辑。"];
            [self refreshFrameButton];
            return;
        }
        self.selectedMockupFile = wanted;
        gSTEditorSelectedMockupFile = [wanted copy];
    }
    // 与拉框直点套壳同一路径：选区图走区域套壳（居中 aspect-fit、
    // 不拉伸、无背景填充、透明空白），整屏图走 cfg+png 原合成。
    // 小图预览先行：显示尺寸（宽 ≤ 屏幕宽 2 倍）合成预览立即上屏
    // 解锁，每个壳素材切换都走此路；全分辨率合成后台补（只算图、
    // 不编码），保存/复制时等全图不降质、交付时才快速编码。
    // 预览期间 busy 锁定防标注被清。
    BOOL region = self.sourceIsRegion;
    BOOL alreadyBaked = self.watermarkBaked;
    BOOL watermarkWanted = !alreadyBaked && STWatermarkShotEnabled() &&
        STWatermarkFrameEnabled() && STWatermarkReady();
    BOOL watermarkAfter = STWatermarkModeValue() == STWatermarkModeAfterFrame;
    NSString *fullPathIn = self.fullResolutionBaseImagePath;
    NSString *origPathIn = self.originalSourceImagePath;
    BOOL sourcePreview = self.baseImageIsSourcePreview;
    UIImage *previewBaseIn = self.baseImage;
    UIImage *baseIn = self.baseImage;
    UIImage *origIn = self.originalSourceImage;
    NSArray<STEditorAnnotation *> *annotations = STCopyAnnotations(self.canvas.annotations);
    NSString *frameFile = [self.selectedMockupFile copy];
    CGSize sourceSizeIn = previewBaseIn.size;
    CGFloat previewMaxWidth = MAX(320.0, self.view.bounds.size.width * 2.0);
    STEditorSnapshot *before = [self makeSnapshot];
    self.framingInFlight = YES;
    [self refreshBusyState];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
            NSError *frameError = nil;
            STActiveFrame *selection = [STActiveFrame openWithError:&frameError];
            (void)frameError;
            UIImage *shell = nil;
            STQuad quad;
            BOOL haveShell = selection &&
                STEditorCachedShell(selection, &shell, &quad);
            CFAbsoluteTime tShell = CFAbsoluteTimeGetCurrent();
            // 标注不烘进套壳底图：整批正映射后活在画布，底图保持
            // 干净、高亮面纱只有一层。几何拿不到且有标注时整单放弃，
            // 绝不提交丢了编辑的底图。
            CGRect hole = CGRectZero;
            CGSize framedSize = CGSizeZero;
            BOOL haveGeometry = STEditorFrameGeometryForFile(
                frameFile, sourceSizeIn, &hole, &framedSize);
            NSArray<STEditorAnnotation *> *carried = haveGeometry
                ? STEditorMapAnnotations(STCopyAnnotations(annotations),
                                         hole, framedSize, sourceSizeIn, YES)
                : nil;
            // 面纱几何：cfg 跟 cfg quad、manifest 跟 screen、自适应
            // 跟自适应 quad；模板开口矩形四角。拿不到退回开口矩形。
            NSArray<NSNumber *> *veilQuad = nil;
            if (haveGeometry &&
                !SSMockupQuadNormalized(frameFile, sourceSizeIn, &veilQuad)) {
                veilQuad = @[@(CGRectGetMinX(hole)), @(CGRectGetMinY(hole)),
                             @(CGRectGetMaxX(hole)), @(CGRectGetMinY(hole)),
                             @(CGRectGetMaxX(hole)), @(CGRectGetMaxY(hole)),
                             @(CGRectGetMinX(hole)), @(CGRectGetMaxY(hole))];
            }
            // 几何拿不到也要壳图：面纱开口蒙版靠它把关，绝不整幅压
            // （Duo 左半壳身）。模板无壳图走 quad 多边形。
            UIImage *shellCanvas = ![frameFile hasPrefix:@"template:"]
                ? SSMockupShellCanvasImage(frameFile, sourceSizeIn,
                    CGSizeMake(previewMaxWidth, previewMaxWidth * 6.0))
                : nil;
            UIImage *preview = nil;
            STEditorImageSampler *sampler = nil;
            BOOL builtin = selection.kind == STFrameBuiltin;
            BOOL bakedNow = alreadyBaked;
            if (selection) {
                UIImage *smallInput = STEditorDownscaleImage(
                    previewBaseIn, previewMaxWidth, 0);
                UIImage *current = smallInput; // 干净原图合成，标注独立层
                UIImage *watermarkImage = watermarkWanted
                    ? STEditorWatermarkImage() : nil;
                if (watermarkImage && !watermarkAfter) {
                    UIImage *marked = STWatermarkApplyToImage(current, watermarkImage);
                    if (marked) { current = marked; bakedNow = YES; }
                }
                if (haveShell) {
                    preview = STEditorApplyFramePreview(selection, shell, quad,
                                                        current, region, previewMaxWidth);
                } else if (![selection.identifier hasPrefix:@"template:"]) {
                    // 真机素材小图预览：壳图命中预缓存，只合成显示尺寸
                    preview = SSMockupPreviewImage(current, selection.identifier,
                        CGSizeMake(previewMaxWidth, previewMaxWidth * 6.0));
                    if (!preview) preview = STEditorDownscaleImage(
                        STEditorApplyFrame(selection, current, region),
                        previewMaxWidth, 0);
                } else {
                    preview = STEditorDownscaleImage(
                        STEditorApplyFrame(selection, current, region),
                        previewMaxWidth, 0);
                }
                if (preview && watermarkImage && watermarkAfter) {
                    UIImage *marked = STWatermarkApplyToImage(preview, watermarkImage);
                    if (marked) { preview = marked; bakedNow = YES; }
                }
                if (preview) {
                    if ([preview respondsToSelector:@selector(prepareForDisplay)])
                        preview = [preview performSelector:@selector(prepareForDisplay)] ?: preview;
                    sampler = [[STEditorImageSampler alloc] initWithImage:preview];
                }
            }
            if (annotations.count && !carried) preview = nil; // 零副作用放弃
            CFAbsoluteTime tPreview = CFAbsoluteTimeGetCurrent();
            STDiagLog([NSString stringWithFormat:
                @"editor frame preview shell=%.0fms composite=%.0fms size=%.0fx%.0f",
                (tShell - t0) * 1000.0, (tPreview - tShell) * 1000.0,
                preview.CGImage ? (CGFloat)CGImageGetWidth(preview.CGImage) : 0,
                preview.CGImage ? (CGFloat)CGImageGetHeight(preview.CGImage) : 0]);
            dispatch_async(dispatch_get_main_queue(), ^{
                STEditorViewController *strong = weakSelf;
                if (!strong) return;
                strong.framingInFlight = NO;
                if (strong.finished) {
                    [strong refreshBusyState];
                    return;
                }
                if (!preview) {
                    [strong refreshBusyState];
                    [strong showAlertTitle:@"套壳失败" message:@"当前套壳素材无法合成，请重新选择。"];
                    return;
                }
                if (pushUndo) [strong pushUndoState];
                [strong haptic:UIImpactFeedbackStyleMedium];
                strong.preFrameSnapshot = before;
                strong.fullResolutionBaseImagePath = nil; // 全图只在内存，不再后台落盘
                strong.framedFullImage = nil;             // 全图就绪后回填
                strong.baseImage = preview;
                strong.baseImageIsSourcePreview = NO;
                strong.sampler = sampler;
                strong.canvas.sampler = sampler;
                strong.canvas.baseImage = preview;
                [strong.canvas.annotations setArray:carried ?: @[]];
                strong.canvas.selectedIndex = -1;
                strong.imageView.image = preview;
                strong.framed = YES;
                strong.framedShellImage = shellCanvas;
                strong.frameHoleNormalized = hole;
                strong.frameQuadNormalized = veilQuad;
                strong.veilView.quadNormalized = veilQuad;
                strong.canvas.frameQuadNormalized = veilQuad;
                strong.veilView.shellImage = shellCanvas;
                strong.canvas.shellImage = shellCanvas;
                strong.veilView.baseImage = preview;
                [strong.veilView syncBaseVisibility];
                strong.watermarkBaked = bakedNow;
                [strong noteStateChanged];
                NSUInteger framedVersion = strong.stateVersion;
                // 全分辨率任务：输入在套壳时刻捕获，后台 utility
                // 计算；取消套壳置 cancelled 后各阶段尽早放弃。
                STEditorFrameFullJob *job = [[STEditorFrameFullJob alloc]
                    initWithCompute:^UIImage *(STEditorFrameFullJob *job) {
                        if (job.cancelled) return nil;
                        UIImage *fullInput = fullPathIn.length
                            ? STEditorLoadFullImage(fullPathIn, baseIn)
                            : ((sourcePreview)
                               ? STEditorLoadFullImage(origPathIn, origIn)
                               : baseIn);
                        if (!fullInput.CGImage) fullInput = baseIn;
                        UIImage *current = fullInput; // 干净原图，标注独立层
                        if (job.cancelled) return nil;
                        UIImage *watermarkImage = watermarkWanted
                            ? STEditorWatermarkImage() : nil;
                        if (watermarkImage && !watermarkAfter) {
                            UIImage *marked = STWatermarkApplyToImage(current, watermarkImage);
                            if (marked) current = marked;
                        }
                        if (job.cancelled) return nil;
                        UIImage *output = STEditorApplyFrame(selection, current, region);
                        if (output && watermarkImage && watermarkAfter) {
                            UIImage *marked = STWatermarkApplyToImage(output, watermarkImage);
                            if (marked) output = marked;
                        }
                        return output;
                    }];
                strong.frameJob = job;
                [strong.view setNeedsLayout];
                [strong.canvas setNeedsDisplay];
                [strong refreshBusyState];
                [strong showToast:[NSString stringWithFormat:@"已套壳 · %@", STEditorMockupShortName(strong.selectedMockupFile)]];
                (void)builtin;
                [strong runFrameFullJob:job version:framedVersion];
            });
        }
    });
}

// 后台只算全分辨率成品图，绝不 PNG 编码/落盘（真机实证编码
// 5-11 秒且取消后堆积多任务）；编码只在保存交付时快速做一次。
// 串行队列：连点换壳/反复取消时旧任务排队后见 cancelled 直接
// 跳过，不再多任务并发抢 CPU。完成回填 framedFullImage/渲染
// 缓存（图，不含编码数据）；期间取消/换壳则丢弃不污染状态。
static dispatch_queue_t STEditorFrameFullQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create(
            "com.netskao.screenshottools.framefull",
            DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(queue,
            dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    });
    return queue;
}
- (void)runFrameFullJob:(STEditorFrameFullJob *)job version:(NSUInteger)version {
    if (!job) return;
    @synchronized (job) {
        if (job.backgroundClaimed) return;
        job.backgroundClaimed = YES;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(STEditorFrameFullQueue(), ^{
        @autoreleasepool {
            if (job.cancelled) {
                // 排队期间已取消套壳：真正放弃，不算图不编码；
                // 放回认领，重做回套壳态可重新启动。
                @synchronized (job) { job.backgroundClaimed = NO; }
                STDiagLog(@"editor frame full skipped cancelled");
                return;
            }
            CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
            UIImage *output = [job fullImage];
            STDiagLog([NSString stringWithFormat:
                @"editor frame full=%.0fms cancelled=%d ok=%d",
                (CFAbsoluteTimeGetCurrent() - t0) * 1000.0,
                (int)job.cancelled, (int)(output != nil)]);
            if (!output) {
                // 计算被取消/失败：放回认领供重做时重启。
                @synchronized (job) { job.backgroundClaimed = NO; }
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                STEditorViewController *editor = weakSelf;
                if (!editor || editor.finished || !editor.framed ||
                    editor.frameJob != job || job.cancelled) return;
                editor.framedFullImage = output;
                // output 是未烘标注的干净套壳底图：有标注时同版本也
                // 不能入渲染缓存，否则保存/复制交付无编辑的图。无标注
                // 时才入缓存（保存时以 framedFullImage 重渲染不降质）。
                if (!editor.canvas.annotations.count)
                    [editor storeRenderedCacheImage:output png:nil
                                            version:version];
            });
        }
    });
}

#pragma mark crop

- (void)layoutCropBar {
    if (!self.cropBar || CGRectIsEmpty(self.cropBar.bounds)) return;
    CGRect b = self.cropBar.bounds;
    self.cropBarBlur.frame = b;
    // 裁切条与工具栏同高（96pt）：两行（30+6+34）整体垂直居中，
    // 不再顶对齐留 22pt 空底。h=96 时比例行 y=13、操作行 y=49。
    CGFloat groupTop = MAX(4.0, floor((b.size.height - 70.0) / 2.0));
    self.cropRatioScroll.frame = CGRectMake(6.0, groupTop, MAX(0.0, b.size.width - 12.0), 30.0);
    CGFloat x = 0.0;
    for (UIButton *button in self.cropRatioButtons) {
        CGSize fit = [button sizeThatFits:CGSizeMake(240.0, 30.0)];
        CGFloat w = MAX(46.0, ceil(fit.width) + 8.0);
        button.frame = CGRectMake(x, 0.0, w, 30.0);
        x += w + 6.0;
    }
    self.cropRatioScroll.contentSize = CGSizeMake(x, 30.0);
    CGFloat rowY = groupTop + 36.0, rowH = 34.0;
    self.cropCancelButton.frame = CGRectMake(12.0, rowY, 66.0, rowH);
    self.cropApplyButton.frame = CGRectMake(b.size.width - 12.0 - 66.0, rowY, 66.0, rowH);
    self.cropSizeLabel.frame = CGRectMake(84.0, rowY, MAX(0.0, b.size.width - 168.0), rowH);
}

- (void)refreshCropRatioButtons {
    for (NSUInteger i = 0; i < self.cropRatioButtons.count; i++) {
        UIButton *button = self.cropRatioButtons[i];
        BOOL selected = ((NSInteger)i == self.cropRatioIndex);
        button.backgroundColor = selected ? UIColor.systemBlueColor : [UIColor.labelColor colorWithAlphaComponent:0.08];
        [button setTitleColor:(selected ? UIColor.whiteColor : UIColor.labelColor) forState:UIControlStateNormal];
    }
}

- (void)updateCropSizeLabel {
    if (!self.cropOverlay || !self.baseImage) return;
    CGRect norm = [self.cropOverlay normalizedCropRect];
    CGImageRef cg = self.baseImage.CGImage;
    size_t pw = cg ? CGImageGetWidth(cg) : (size_t)llround(self.baseImage.size.width);
    size_t ph = cg ? CGImageGetHeight(cg) : (size_t)llround(self.baseImage.size.height);
    if (!pw || !ph) return;
    long w = MAX(1L, (long)llround(norm.size.width * (CGFloat)pw));
    long h = MAX(1L, (long)llround(norm.size.height * (CGFloat)ph));
    self.cropSizeLabel.text = [NSString stringWithFormat:@"%ld × %ld", w, h];
}

- (void)cropOverlayDidChange:(STCropOverlayView *)overlay {
    [self updateCropSizeLabel];
}

- (void)cropRatioPressed:(UIButton *)sender {
    if ([self editorBusy]) return;
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.cropRatioRatios.count) return;
    self.cropRatioIndex = index;
    CGFloat ratio = self.cropRatioRatios[(NSUInteger)index].doubleValue;
    self.cropAspectRatio = ratio;
    [self haptic:UIImpactFeedbackStyleLight];
    [self bounceButton:sender];
    [self refreshCropRatioButtons];
    [self.cropOverlay setAspectRatioPreservingCenter:ratio];
}

- (void)cropPressed {
    if ([self editorBusy] || self.cropping || !self.baseImage) return;
    [self haptic:UIImpactFeedbackStyleLight];
    [self.moveLink invalidate]; self.moveLink = nil; // 惯性别带进裁切
    [self resetZoomAnimated:NO];
    [self.view layoutIfNeeded];
    self.cropping = YES;
    self.cropRatioIndex = 0;
    self.cropAspectRatio = 0.0;
    self.canvas.selectedIndex = -1;
    [self.canvas setNeedsDisplay];
    // 框挂舞台内（stageView，与底图/画布同级）：入框前已 resetZoom，
    // canvas.frame 即图片显示矩形；之后 applyZoomTransform 让框与
    // 底图同 center/transform，捏合放大/双指平移时长图上下把手也
    // 能平移够到，框内与框外暗区永不脱节。旧版框挂 self.view 按
    // 视图坐标摆，图一动框不动就是错位重影，且长图暗区溢出舞台
    // 盖到工具栏上。
    STCropOverlayView *overlay = [[STCropOverlayView alloc] initWithFrame:self.canvas.frame];
    overlay.delegate = self;
    overlay.aspectRatio = 0.0;
    overlay.cropRect = overlay.bounds;
    overlay.alpha = 0.0;
    self.cropOverlay = overlay;
    [self.stageView addSubview:overlay];
    [self applyZoomTransform]; // 与底图同 center/transform/线宽补偿对齐
    [self refreshCropRatioButtons];
    [self updateCropSizeLabel];
    self.toolBar.hidden = YES;
    self.toolBar.alpha = 1.0;
    for (UIButton *button in @[self.cancelButton, self.frameButton, self.saveButton]) button.hidden = YES;
    self.cropBar.hidden = NO;
    self.cropBar.alpha = 0.0;
    [self layoutCropBar];
    [self.view bringSubviewToFront:self.cropBar];
    [UIView animateWithDuration:0.2 animations:^{
        overlay.alpha = 1.0;
        self.cropBar.alpha = 1.0;
    }];
    [self showToast:@"拖动边角选择裁切范围"];
}

- (void)exitCropModeAnimated:(BOOL)animated {
    if (!self.cropping) return;
    self.cropping = NO;
    STCropOverlayView *overlay = self.cropOverlay;
    self.cropOverlay = nil;
    self.toolBar.hidden = NO;
    self.toolBar.alpha = 1.0;
    for (UIButton *button in @[self.cancelButton, self.frameButton, self.saveButton]) button.hidden = NO;
    self.cropBar.hidden = YES;
    self.cropBar.alpha = 1.0;
    [self refreshToolButtons];
    [self refreshFrameButton];
    [self clampZoomOffset]; // 裁切中缩放/平移的偏移钳回通用范围
    [self applyZoomTransform];
    if (animated && overlay) {
        [UIView animateWithDuration:0.16 animations:^{ overlay.alpha = 0.0; } completion:^(BOOL finished) {
            [overlay removeFromSuperview];
        }];
    } else {
        [overlay removeFromSuperview];
    }
}

- (void)cropCancelPressed {
    [self haptic:UIImpactFeedbackStyleLight];
    [self exitCropModeAnimated:YES];
}

- (void)cropApplyPressed {
    if ([self editorBusy] || !self.cropping || !self.cropOverlay) return;
    CGRect norm = [self.cropOverlay normalizedCropRect];
    if (norm.origin.x < 0.002 && norm.origin.y < 0.002 &&
        CGRectGetMaxX(norm) > 0.998 && CGRectGetMaxY(norm) > 0.998) {
        [self showToast:@"未调整裁切范围"];
        [self exitCropModeAnimated:YES];
        return;
    }
    if (self.framed && self.frameJob && !self.framedFullImage &&
        ![self.frameJob peekFullImage]) {
        [self showToast:@"套壳全图生成中，请稍候再裁切"];
        return;
    }
    UIImage *flat = [self renderedImage];
    CGImageRef cg = flat.CGImage;
    if (!cg) { [self showToast:@"裁切失败"]; return; }
    size_t pw = CGImageGetWidth(cg), ph = CGImageGetHeight(cg);
    CGRect px = CGRectMake(norm.origin.x * (CGFloat)pw, norm.origin.y * (CGFloat)ph,
                           norm.size.width * (CGFloat)pw, norm.size.height * (CGFloat)ph);
    px = CGRectIntegral(CGRectIntersection(px, CGRectMake(0, 0, pw, ph)));
    if (!isfinite(px.size.width) || !isfinite(px.size.height) || px.size.width < 1.0 || px.size.height < 1.0) {
        [self showToast:@"裁切失败"];
        return;
    }
    CGImageRef cropped = CGImageCreateWithImageInRect(cg, px);
    if (!cropped) { [self showToast:@"裁切失败"]; return; }
    UIImage *result = [UIImage imageWithCGImage:cropped scale:flat.scale orientation:UIImageOrientationUp];
    CGImageRelease(cropped);
    if (!result) { [self showToast:@"裁切失败"]; return; }
    // 裁切图含壳时壳图同比例裁：之后再高亮仍只压壳内原图、壳不灰。
    UIImage *croppedShell = nil;
    if (self.framedShellImage.CGImage) {
        CGFloat sw = CGImageGetWidth(self.framedShellImage.CGImage);
        CGFloat sh = CGImageGetHeight(self.framedShellImage.CGImage);
        CGRect spx = CGRectIntegral(CGRectIntersection(
            CGRectMake(norm.origin.x * sw, norm.origin.y * sh,
                       norm.size.width * sw, norm.size.height * sh),
            CGRectMake(0, 0, sw, sh)));
        CGImageRef scg = spx.size.width >= 1 && spx.size.height >= 1
            ? CGImageCreateWithImageInRect(self.framedShellImage.CGImage, spx)
            : NULL;
        if (scg) {
            croppedShell = [UIImage imageWithCGImage:scg scale:1.0
                                         orientation:UIImageOrientationUp];
            CGImageRelease(scg);
        }
    }
    [self pushUndoState];
    [self haptic:UIImpactFeedbackStyleMedium];
    if (!self.framed) self.sourceIsRegion = YES; // 裁切后是区域图，套壳走区域套壳不拉伸
    // watermarkBaked 保留不清：套壳后裁切再套壳不重复叠水印（撤销快照亦含此标记）。
    NSData *resultPNG = UIImagePNGRepresentation(result); // 编码一次，落盘与保存/复制共用
    NSString *fullPath = STEditorWriteTempPNGData(resultPNG);
    self.fullResolutionBaseImagePath = fullPath;
    if (fullPath.length) [self.temporaryImagePaths addObject:fullPath];
    self.baseImage = fullPath.length ? STEditorPreviewImage(result) : result;
    self.baseImageIsSourcePreview = NO;
    self.framed = NO;
    self.selectedMockupFile = nil;
    gSTEditorSelectedMockupFile = nil;
    self.frameJob.cancelled = YES;
    self.frameJob = nil;
    self.framedFullImage = nil;
    self.preFrameSnapshot = nil;
    self.framedShellImage = croppedShell;
    // 裁切后 quad 同步换算到裁切图归一化：再拉高亮面纱仍跟裁后
    // 屏幕区斜边走，不退回整幅矩形。无壳裁切 quad 为 nil。
    if (croppedShell && self.frameQuadNormalized.count >= 8 &&
        norm.size.width > 0.001 && norm.size.height > 0.001) {
        NSMutableArray<NSNumber *> *croppedQuad =
            [NSMutableArray arrayWithCapacity:8];
        for (int i = 0; i < 4; i++) {
            [croppedQuad addObject:@((self.frameQuadNormalized[2 * i].doubleValue -
                                      norm.origin.x) / norm.size.width)];
            [croppedQuad addObject:@((self.frameQuadNormalized[2 * i + 1].doubleValue -
                                      norm.origin.y) / norm.size.height)];
        }
        self.frameQuadNormalized = croppedQuad;
    } else {
        self.frameQuadNormalized = nil;
    }
    self.veilView.quadNormalized = self.frameQuadNormalized;
    self.canvas.frameQuadNormalized = self.frameQuadNormalized;
    self.frameHoleNormalized = CGRectZero;
    [self noteStateChanged];
    [self storeRenderedCacheImage:result png:resultPNG version:self.stateVersion];
    self.sampler = [[STEditorImageSampler alloc] initWithImage:self.baseImage];
    self.canvas.sampler = self.sampler;
    self.canvas.baseImage = self.baseImage;
    self.veilView.shellImage = croppedShell;
    self.canvas.shellImage = croppedShell;
    self.veilView.baseImage = self.baseImage;
    [self.veilView syncBaseVisibility];
    [self.canvas.annotations removeAllObjects];
    self.canvas.selectedIndex = -1;
    self.imageView.image = self.baseImage;
    [self exitCropModeAnimated:NO];
    [self.view setNeedsLayout];
    [self.canvas setNeedsDisplay];
    [self refreshFrameButton];
    [self refreshToolButtons];
    [self showToast:[NSString stringWithFormat:@"已裁切 %ld × %ld", (long)px.size.width, (long)px.size.height]];
}

- (void)applyEditorAppearance {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.tintOverlay.backgroundColor = dark ? [UIColor colorWithWhite:0 alpha:0.42] : [UIColor colorWithWhite:1 alpha:0.32];
    self.toolBar.backgroundColor = dark ? [UIColor colorWithWhite:0.05 alpha:0.78] : [UIColor colorWithWhite:1 alpha:0.82];
    self.toolBar.layer.borderColor = (dark ? [UIColor colorWithWhite:1 alpha:0.18] : [UIColor colorWithWhite:1 alpha:0.75]).CGColor;
    self.toolBarBlur.hidden = NO;
    self.cropBar.backgroundColor = dark ? [UIColor colorWithWhite:0.05 alpha:0.42] : [UIColor colorWithWhite:1 alpha:0.46];
    self.cropBar.layer.borderColor = (dark ? [UIColor colorWithWhite:1 alpha:0.18] : [UIColor colorWithWhite:1 alpha:0.75]).CGColor;
    [self applyPillStyleToButton:self.cancelButton title:@"取消" primary:NO];
    [self applyPillStyleToButton:self.saveButton title:@"保存" primary:YES];
    [self refreshFrameButton];
    [self applyPillStyleToButton:self.cropCancelButton title:@"取消" primary:NO];
    [self applyPillStyleToButton:self.cropApplyButton title:@"完成" primary:YES];
    [self layoutCropBar];
    if (self.stylePanel) [self rebuildStylePanel];
    [self refreshBusyState]; // 含套壳/工具按钮刷新，忙碌锁不被外观刷新解开
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection && previousTraitCollection.userInterfaceStyle == self.traitCollection.userInterfaceStyle) return;
    if (self.isViewLoaded) [self applyEditorAppearance];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.didAnimateIn) return;
    self.didAnimateIn = YES;
    [self.view layoutIfNeeded];
    self.stageClip.alpha = 1.0;
    self.zoomScale = 1.0; // 图片初始完整呈现，不做缩放/淡入
    [self applyZoomTransform];
    self.toolBar.transform = CGAffineTransformMakeTranslation(0, 24);
    self.toolBar.alpha = 0.0;
    self.stylePanel.transform = CGAffineTransformMakeTranslation(0, 16);
    self.stylePanel.alpha = 0.0;
    [UIView animateWithDuration:0.52 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.35
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.stageClip.alpha = 1.0;
        self.zoomScale = 1.0;
        [self applyZoomTransform];
        self.toolBar.transform = CGAffineTransformIdentity;
        self.toolBar.alpha = 1.0;
        self.stylePanel.transform = CGAffineTransformIdentity;
        self.stylePanel.alpha = 1.0;
    } completion:nil];
}

#pragma mark - Save

- (void)savePressed {
    if ([self editorBusy] || self.finished) return;
    if (gSSECompletion) {
        // 长截图桥：顶部「保存」= 完成编辑回监控窗（action=1），
        // 渲染路径与复制完全一致（等套壳全图、不降质）。
        self.deliveringInFlight = YES;
        [self refreshBusyState];
        NSUInteger version = self.stateVersion;
        UIImage *cached = [self cachedRenderedImage];
        NSString *fullPathIn = self.fullResolutionBaseImagePath;
        NSString *origPathIn = self.originalSourceImagePath;
        BOOL sourcePreview = self.baseImageIsSourcePreview;
        BOOL framed = self.framed;
        UIImage *baseIn = (self.framed && self.framedFullImage) ? self.framedFullImage : self.baseImage;
        UIImage *origIn = self.originalSourceImage;
        STEditorFrameFullJob *frameJob = self.framed ? self.frameJob : nil;
        NSArray<STEditorAnnotation *> *annotations = STCopyAnnotations(self.canvas.annotations);
        UIImage *shellIn = self.framedShellImage;
        NSArray<NSNumber *> *quadIn = self.frameQuadNormalized;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                UIImage *baseForRender = baseIn;
                if (!cached && frameJob) {
                    UIImage *full = [frameJob fullImageForDelivery];
                    if (full) baseForRender = full;
                }
                UIImage *image = cached ?: STEditorRenderFromInputs(fullPathIn, origPathIn,
                                                                    sourcePreview, framed,
                                                                    baseForRender, origIn, annotations, shellIn, quadIn);
                dispatch_async(dispatch_get_main_queue(), ^{
                    STEditorViewController *strong = weakSelf;
                    if (!strong) return;
                    strong.deliveringInFlight = NO;
                    if (strong.finished) return;
                    if (!image) {
                        [strong refreshBusyState];
                        [strong showToast:@"保存失败，请重试"];
                        return;
                    }
                    [strong storeRenderedCacheImage:image png:nil version:version];
                    gSSEEditedImage = image; gSSEAction = 1;
                    [strong finishEditor];
                });
            }
        });
        return;
    }
    // 保存全程（含删原图询问/删除）busy 锁定：期间不能取消/复制/套壳/改标注，
    // 询问不会丢、原图不会被并发操作误删。成功路径由 promptDeleteOriginal
    // 收尾 finishEditor，失败路径在此解锁。
    self.savingInFlight = YES;
    [self refreshBusyState];
    NSUInteger version = self.stateVersion;
    UIImage *cachedImage = [self cachedRenderedImage];
    NSData *cachedPNG = [self cachedRenderedPNG];
    NSString *fullPathIn = self.fullResolutionBaseImagePath;
    NSString *origPathIn = self.originalSourceImagePath;
    BOOL sourcePreview = self.baseImageIsSourcePreview;
    BOOL framed = self.framed;
    UIImage *baseIn = (self.framed && self.framedFullImage) ? self.framedFullImage : self.baseImage;
    UIImage *origIn = self.originalSourceImage;
    STEditorFrameFullJob *frameJob = self.framed ? self.frameJob : nil;
    NSArray<STEditorAnnotation *> *annotations = STCopyAnnotations(self.canvas.annotations);
    UIImage *shellIn = self.framedShellImage; // 高亮只压壳内原图
    NSArray<NSNumber *> *quadIn = self.frameQuadNormalized; // 面纱跟套壳几何走
    __weak typeof(self) weakSelf = self;
    void (^unlockWithAlert)(NSString *, NSString *) = ^(NSString *title, NSString *message) {
        STEditorViewController *strong = weakSelf;
        if (!strong) return;
        strong.savingInFlight = NO;
        [strong refreshBusyState];
        if (!strong.finished) [strong showAlertTitle:title message:message];
    };
    void (^renderAndSave)(void) = ^{
        // 渲染+PNG 编码+写临时文件全部后台；套壳/裁切刚编码过的直接复用缓存。
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                // 套壳全图未就绪时等全图再保存，绝不保存小图预览。
                UIImage *baseForRender = baseIn;
                if (!cachedImage && frameJob) {
                    CFAbsoluteTime waitStart = CFAbsoluteTimeGetCurrent();
                    UIImage *full = [frameJob fullImageForDelivery];
                    if (full) baseForRender = full;
                    STDiagLog([NSString stringWithFormat:
                        @"editor save wait full %.0fms ok=%d",
                        (CFAbsoluteTimeGetCurrent() - waitStart) * 1000.0,
                        (int)(full != nil)]);
                }
                UIImage *img = cachedImage ?: STEditorRenderFromInputs(fullPathIn, origPathIn,
                                                                       sourcePreview, framed,
                                                                       baseForRender, origIn, annotations, shellIn, quadIn);
                // 编码只在交付时做一次：不透明 JPEG 最高质量、
                // 透明 PNG（STEditorFastEncodeImage），不再等
                // 后台主动 PNG 编码。
                CFAbsoluteTime encodeStart = CFAbsoluteTimeGetCurrent();
                NSData *png = cachedPNG ?: (img ? STEditorFastEncodeImage(img) : nil);
                STDiagLog([NSString stringWithFormat:
                    @"editor save encode %.0fms bytes=%lu alpha=%d cached=%d",
                    (CFAbsoluteTimeGetCurrent() - encodeStart) * 1000.0,
                    (unsigned long)png.length,
                    (int)STEditorImageHasAlpha(img), (int)(cachedPNG != nil)]);
                if (!img && png.length) img = [UIImage imageWithData:png];
                NSString *path = STEditorWriteTempImageData(png);
                dispatch_async(dispatch_get_main_queue(), ^{
                    STEditorViewController *strong = weakSelf;
                    if (!strong) { STEditorRemoveTempFile(path); return; }
                    if (strong.finished) {
                        STEditorRemoveTempFile(path);
                        strong.savingInFlight = NO;
                        return;
                    }
                    if (!png.length || !path.length) {
                        unlockWithAlert(@"保存失败", @"无法生成图片文件。");
                        return;
                    }
                    [strong storeRenderedCacheImage:img png:png version:version];
                    NSURL *fileURL = [NSURL fileURLWithPath:path];
                    __block PHObjectPlaceholder *placeholder = nil;
                    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                        PHAssetChangeRequest *request = [PHAssetChangeRequest creationRequestForAssetFromImageAtFileURL:fileURL];
                        placeholder = request.placeholderForCreatedAsset;
                    } completionHandler:^(BOOL success, NSError *error) {
                        [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
                        NSString *createdIdentifier = placeholder.localIdentifier;
                        dispatch_async(dispatch_get_main_queue(), ^{
                            STEditorViewController *editor = weakSelf;
                            if (!editor) return;
                            if (editor.finished) { editor.savingInFlight = NO; return; }
                            if (!success) {
                                unlockWithAlert(@"保存失败", @"写入相册失败，请重试。");
                                return;
                            }
                            editor.savedEditedAssetID = createdIdentifier;
                            // 编辑保存记入历史「保存」类（套壳后保存同样走这里）。
                            [STFreezeSelectController recordHistoryImage:img kind:@"save"];
                            [editor promptDeleteOriginal]; // 保持锁定直至 finishEditor
                        });
                    }];
                });
            }
        });
    };
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
    if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
        renderAndSave();
    } else if (status == PHAuthorizationStatusNotDetermined &&
               [[NSBundle.mainBundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"] length]) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus chosen) {
            dispatch_async(dispatch_get_main_queue(), ^{
                STEditorViewController *strong = weakSelf;
                if (!strong) return;
                if (strong.finished) { strong.savingInFlight = NO; return; }
                if (chosen == PHAuthorizationStatusAuthorized || chosen == PHAuthorizationStatusLimited) renderAndSave();
                else unlockWithAlert(@"无法保存", @"没有照片写入权限。");
            });
        }];
    } else {
        unlockWithAlert(@"无法保存", @"没有照片写入权限。");
    }
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    if (self.finished) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.finished) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)promptDeleteOriginal {
    if (self.finished) return;
    if (self.capturedScreen) { [self finishEditor]; return; }   // URL/控制中心抓屏：不是相册截图，不询问也不删除
    __weak typeof(self) weakSelf = self;
    // "套壳后不保留原图" also applies to the editor's top 套壳 button.
    // Delete silently after a framed editor result; only show an error if the
    // exact source could not be removed.
    if (self.framed && STFlag(ST_FRAME_NO_KEEP_ORIGINAL_KEY, NO)) {
        [self deleteOriginalScreenshotWithCompletion:^(BOOL ok, NSString *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) {
                    UIAlertController *fail = [UIAlertController alertControllerWithTitle:@"无法删除原图" message:message preferredStyle:UIAlertControllerStyleAlert];
                    [fail addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf finishEditor]; }]];
                    [weakSelf presentViewController:fail animated:YES completion:nil];
                } else {
                    [weakSelf finishEditor];
                }
            });
        }];
        return;
    }
    // The editor has its own save prompt; when the global ask switch is off,
    // keep the original silently. Do not create a dead-end alert.
    // 「图片编辑不保留原图」开启且未开询问 → 保存后直接静默删除原图。
    if (STFlag(ST_EDIT_NO_KEEP_ORIGINAL_KEY, NO) && !STAskDeleteOption(ST_ASK_DELETE_EDIT_KEY)) {
        [self deleteOriginalScreenshotWithCompletion:^(BOOL ok, NSString *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) {
                    UIAlertController *fail = [UIAlertController alertControllerWithTitle:@"无法删除原图" message:message preferredStyle:UIAlertControllerStyleAlert];
                    [fail addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf finishEditor]; }]];
                    [weakSelf presentViewController:fail animated:YES completion:nil];
                } else {
                    [weakSelf finishEditor];
                }
            });
        }];
        return;
    }
    if (!STAskDeleteOption(ST_ASK_DELETE_EDIT_KEY)) { [self finishEditor]; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"图片已保存" message:@"是否删除原图？" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"保留原图" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [weakSelf finishEditor];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除原图" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [weakSelf deleteOriginalScreenshotWithCompletion:^(BOOL ok, NSString *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ok) { [weakSelf finishEditor]; return; }
                UIAlertController *fail = [UIAlertController alertControllerWithTitle:@"无法删除原图" message:message preferredStyle:UIAlertControllerStyleAlert];
                [fail addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf finishEditor]; }]];
                [weakSelf presentViewController:fail animated:YES completion:nil];
            });
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)deleteOriginalScreenshotWithCompletion:(void (^)(BOOL ok, NSString *message))completion {
    // Do not depend on the cross-process exchange file here. The editor keeps
    // the exact original screenshot pixels, so calculate a fresh fingerprint
    // from that image and match that one asset only.
    // 排除刚保存的编辑结果本身（否则指纹相同/相近时会把编辑后的图片删掉）。
    NSArray<NSString *> *excluded = self.savedEditedAssetID.length ? @[self.savedEditedAssetID] : nil;
    UIImage *deleteSource = STEditorLoadFullImage(self.originalSourceImagePath, self.originalSourceImage ?: self.baseImage);
    NSData *fingerprint = STSourceFingerprint(deleteSource);
    if (!fingerprint) {
        STDeleteNewestScreenshotWithinExcluding(180.0, excluded, completion);
        return;
    }
    STDeleteSourceFingerprintsExcluding(@[fingerprint], excluded, ^(BOOL ok, NSString *message) {
        if (ok) {
            if (completion) completion(YES, @"");
            return;
        }
        // Photos may not have returned the final rendition yet; use the same
        // short recent-screenshot fallback after exact matching fails.
        STDeleteNewestScreenshotWithinExcluding(180.0, excluded, completion);
    });
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    self.renderedImageCache = nil;
    self.renderedPNGCache = nil;
    STEditorClearShellCache();
    // 内存告警：只保留最近 1 步撤销、丢弃重做栈。preFrameSnapshot
    // 是套壳态唯一的未套壳底图（多与 originalSourceImage 同引用，
    // 占用小），丢弃它切换素材就会在已套壳图上再套一层，绝不丢；
    // originalSourceImage 与 originalSourceImagePath 同理绝不丢，
    // 它们是 preFrameSnapshot 缺失时 restoreUnframedState 的重建源。
    // 只有 releaseHeavyState（关闭编辑器）才释放这三者。
    while (self.undoStack.count > 1) [self.undoStack removeObjectAtIndex:0];
    [self.redoStack removeAllObjects];
}

- (void)releaseHeavyState {
    self.frameJob.cancelled = YES;
    self.frameJob = nil;
    self.framedFullImage = nil;
    self.renderedImageCache = nil;
    self.renderedPNGCache = nil;
    [self.undoStack removeAllObjects];
    [self.redoStack removeAllObjects];
    self.preFrameSnapshot = nil;
    self.framedShellImage = nil;
    self.frameQuadNormalized = nil;
    for (NSString *path in self.temporaryImagePaths) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    }
    [self.temporaryImagePaths removeAllObjects];
    self.fullResolutionBaseImagePath = nil;
    self.originalSourceImagePath = nil;
    self.originalSourceImage = nil;
    self.baseImage = nil;
    self.sampler = nil;
    self.canvas.sampler = nil;
}

- (void)finishEditor {
    if (self.finished) return;
    [self finishInlineText:NO]; // 输入中关闭编辑器：先收键盘/清输入框
    self.finished = YES;
    __weak typeof(self) weakSelf = self;
    void (^done)(void) = ^{
        [weakSelf releaseHeavyState];   // 编辑器关闭：释放撤销栈/快照/取色缓冲
        STEditorViewController *strong = weakSelf;
        if (strong.completion) {
            void (^callback)(void) = strong.completion;
            strong.completion = nil;
            callback();
        }
    };
    if (self.presentingViewController) [self dismissViewControllerAnimated:YES completion:done];
    else done();
}

@end

#pragma mark - SpringBoard editor window

// 编辑器窗口需要能成为 key window，否则弹窗里的输入框即使 becomeFirstResponder 也呼不出键盘。
@interface STEditorWindow : UIWindow
@end
@implementation STEditorWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static UIWindow *gEditorWindow;
static STEditorViewController *gEditorVC;
static __weak UIWindow *gEditorPreviousKeyWindow;

static void STEditorIncludeInSnapshot(UIView *view) {
    static NSString *const key = @"disableUpdateMask";
    SEL selector = NSSelectorFromString(key);
    if (view.layer && [view.layer respondsToSelector:selector]) {
        @try { [view.layer setValue:@0 forKey:key]; } @catch (__unused NSException *e) {}
    }
    for (UIView *sub in view.subviews) STEditorIncludeInSnapshot(sub);
}

static UIWindowScene *STEditorScene(void) {
    UIWindowScene *active = nil, *other = nil;
    // 先看现有窗口的 windowScene（SpringBoard 的 connectedScenes 不一定包含它的窗口场景）。
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        UIWindowScene *s = w.windowScene;
        if (!s || s.screen != UIScreen.mainScreen) continue;
        NSString *cls = w.rootViewController ? NSStringFromClass(w.rootViewController.class) : @"";
        if ([cls containsString:@"Screenshot"]) continue;
        if (s.activationState == UISceneActivationStateForegroundActive) { active = s; break; }
        if (!other && s.activationState != UISceneActivationStateBackground && s.activationState != UISceneActivationStateUnattached) other = s;
    }
    if (!active) for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if (![candidate isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *s = (UIWindowScene *)candidate;
        if (s.screen != UIScreen.mainScreen) continue;
        if (s.activationState == UISceneActivationStateForegroundActive) { active = s; break; }
        if (!other && s.activationState != UISceneActivationStateBackground && s.activationState != UISceneActivationStateUnattached) other = s;
    }
    return active ?: other;
}

static void STShowEditorInternal(UIImage *image, UIWindowScene *scene, BOOL capturedScreen, BOOL region) {
    if (!image) return;
    // 重入保护：编辑器已打开时忽略新的打开请求，避免重复创建编辑器窗口叠加全尺寸图片。
    if (gEditorWindow && !gEditorWindow.hidden && gEditorVC) return;
    STEditorPrewarm(); // 后台解码套壳素材/水印，用户点套壳时直接命中缓存
    if (!scene) scene = STEditorScene();
    gEditorPreviousKeyWindow = scene ? scene.keyWindow : nil;
    gEditorWindow = scene ? [[STEditorWindow alloc] initWithWindowScene:scene] : [[STEditorWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    gEditorWindow.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
    gEditorWindow.windowLevel = UIWindowLevelAlert + 13000; // 高于贴图窗12000，贴图不压编辑器
    gEditorWindow.backgroundColor = [UIColor colorWithWhite:0.96 alpha:1.0];
    gEditorVC = [[STEditorViewController alloc] initWithImage:image completion:^{
        UIWindow *closing = gEditorWindow;
        [UIView animateWithDuration:0.18 animations:^{ closing.alpha = 0; } completion:^(BOOL finished) {
            closing.hidden = YES;
            if (gEditorPreviousKeyWindow && !gEditorPreviousKeyWindow.hidden) [gEditorPreviousKeyWindow makeKeyWindow];
            gEditorPreviousKeyWindow = nil;
            if (gEditorWindow == closing) { gEditorWindow = nil; gEditorVC = nil; }
            STPost(ST_EDIT_CLOSED);
            STPost(ST_SHOW);
            if (gSSECompletion) {
                void (^bridge)(UIImage *, NSInteger) = gSSECompletion;
                UIImage *edited = gSSEEditedImage;
                NSInteger action = gSSEAction;
                gSSECompletion = nil; gSSEEditedImage = nil; gSSEAction = 0;
                bridge(action == 0 ? nil : edited, action);
            }
        }];
    }];
    if (gSSEInitialMockup.length) gEditorVC.pendingInitialMockup = gSSEInitialMockup;
    gSSEInitialMockup = nil;
    if (capturedScreen) gEditorVC.capturedScreen = YES;
    gEditorVC.sourceIsRegion = region;
    // 只有整屏图才冻结铺满；选区裁图必须完整显示在顶栏与工具条之间，
    // 否则会被工具条遮挡/放大，与复制/保存看到的图不一致。
    CGSize screenSize = UIScreen.mainScreen.bounds.size;
    CGFloat imageAspect = image.size.height > 0 ? image.size.width / image.size.height : 0;
    CGFloat screenAspect = screenSize.height > 0 ? screenSize.width / screenSize.height : 0;
    BOOL fullScreenImage = imageAspect > 0 && screenAspect > 0 &&
        fabs(imageAspect - screenAspect) / screenAspect < 0.01 &&
        image.size.width >= screenSize.width * 0.9;
    gEditorVC.freezeMode = gSSECompletion ? NO : fullScreenImage;
    if (fullScreenImage) gEditorWindow.backgroundColor = UIColor.blackColor;
    gEditorWindow.rootViewController = gEditorVC;
    gEditorWindow.alpha = 0;
    // 编辑窗口成为 key window：触摸与键盘焦点都归编辑器，
    // 添加文字时在编辑界面内直接弹系统键盘（不再跨进程输入）。
    // 关闭时 completion 里把 key 交还给之前的窗口。
    [gEditorWindow makeKeyAndVisible];
    STEditorIncludeInSnapshot(gEditorWindow);
    [UIView animateWithDuration:0.2 animations:^{ gEditorWindow.alpha = 1; }];
}

void STShowEditorInWindowWithScene(UIImage *image, UIWindowScene *scene) {
    STShowEditorInternal(image, scene, NO, NO);
}

void STShowEditorInWindow(UIImage *image) {
    STShowEditorInternal(image, nil, NO, NO);
}

void STShowEditorInWindowCaptured(UIImage *image) {
    STShowEditorInternal(image, nil, YES, NO);
}

void STShowEditorInWindowCapturedRegion(UIImage *image, BOOL region) {
    STShowEditorInternal(image, nil, YES, region);
}


#pragma mark - SSShowLongEditor bridge

void SSShowLongEditorWithMockup(UIImage *image, NSString *mockupFile,
                                NSInteger templateIndex, UIWindowScene *scene,
                                void (^completion)(UIImage *, NSInteger)) {
    if (!image) { if (completion) completion(nil, 0); return; }
    if (gEditorWindow && !gEditorWindow.hidden && gEditorVC) {
        if (completion) completion(nil, 0);
        return;
    }
    gSSECompletion = [completion copy];
    gSSEEditedImage = nil;
    gSSEAction = 0;
    NSString *initial = mockupFile.length ? mockupFile
        : (templateIndex > 0
               ? [NSString stringWithFormat:@"template:%ld", (long)templateIndex]
               : nil);
    gSTEditorSelectedMockupFile = nil;
    gSSEInitialMockup = initial;
    STShowEditorInternal(image, scene, YES, NO);
    // 交付点在 STShowEditorInternal 关闭 completion 的 gSSECompletion 分支。
}

void SSShowLongEditor(UIImage *image, UIWindowScene *scene,
                      void (^completion)(UIImage *, NSInteger)) {
    SSShowLongEditorWithMockup(image, nil, 0, scene, completion);
}
