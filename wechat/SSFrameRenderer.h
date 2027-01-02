#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SSFrameTemplate) {
    SSFrameTemplateNone = 0,
    SSFrameTemplateCard = 1,
    SSFrameTemplateNeon = 2,
    SSFrameTemplatePaper = 3,
    SSFrameTemplateCount = 4
};

NSString *SSFrameTemplateName(NSInteger templateIndex);
UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex);

/// 统一素材目录（与截图工具、越狱版共用，越狱装素材包落这里）。
NSString *SSMockupSharedDirectory(void);
/// 宿主容器素材目录 Documents/滚动长截图素材（没越狱沙盒写不了统一
/// 目录时导入落这里，只在本 App 内可用）。
NSString *_Nullable SSMockupContainerDirectory(void);
/// True when the optional mockup resource pack (or legacy bundled mockups) is installed.
BOOL SSMockupPackInstalled(void);
/// Sorted manifest entries of the real (decrypted) Picsew device mockups.
NSArray<NSDictionary *> *SSMockupList(void);
/// Clears cached manifest/list after importing or removing a mockup pack.
void SSMockupInvalidate(void);
/// 后台预缓存全部套壳素材（解码+蒙版落盘），全齐后写完成标记停止再扫；
/// 清单变化/新导入再调只补缺的。异步返回，不阻塞调用方。
void SSMockupPrecacheAll(void);
NSString *SSMockupDisplayName(NSDictionary *item);
UIImage *_Nullable SSMockupThumbnail(NSString *fileName);
/// 壳图单开展示用大图（ImageIO 按 maxPixel 生成，不整图解码；长按放大预览）。
UIImage *_Nullable SSMockupShellImage(NSString *fileName, CGFloat maxPixel);
/// 长按套壳素材放大单开展示（夕熙定）：苹果原生弹窗式过渡（背景模糊 +
/// 卡片从来源位置弹簧放大到屏幕中央），松手调用 Hide 回缩关闭。
/// overlay 不拦截触摸，长按手势的 Ended/Cancelled 能正常送达。
void SSMockupPreviewShowFromView(UIView *sourceView, NSDictionary *item);
void SSMockupPreviewHide(void);
/// Applies a real device mockup. The frame is stretched vertically so a long
/// screenshot fits inside the screen cut-out without distortion.
UIImage *SSApplyMockupFrame(UIImage *screenshot, NSString *fileName);
UIImage *_Nullable SSMockupPreviewImage(UIImage *screenshot, NSString *fileName, CGSize maxSize);
/// 套壳几何：sourceSize 原图套 fileName 素材后，屏幕开口在输出图中的
/// 归一化矩形 + 输出图尺寸。编辑器标注在原图/套壳图坐标间映射用，
/// 与 SSApplyMockupFrame/SSMockupPreviewImage 同一几何（开口 x0,y0,
/// 宽 screenW、高按原图比例拉伸）。素材不存在/几何退化返回 NO。
BOOL SSMockupGeometry(NSString *fileName, CGSize sourceSize,
                      CGRect * _Nullable outHoleNormalized,
                      CGSize * _Nullable outFramedSize);
/// 壳本体画布图：与套壳合成图同画布对齐、只有壳（开口/壳外透明），
/// 按 maxSize 同 SSMockupPreviewImage 的缩放口径出图。高亮面纱画壳
/// 色调图只压壳内原图、半透明壳本体不灰用。失败返回 nil。
/// 面纱几何四角（输出图归一化 tl tr br bl）：cfg 跟 cfg quad、长截图
/// 素材跟 manifest screen，自适应后跟自适应 quad。高亮面纱只压原图。
BOOL SSMockupQuadNormalized(NSString *fileName, CGSize sourceSize,
                            NSArray<NSNumber *> *_Nullable *_Nullable outQuad);
UIImage *_Nullable SSMockupShellCanvasImage(NSString *fileName,
                                            CGSize sourceSize, CGSize maxSize);

NS_ASSUME_NONNULL_END