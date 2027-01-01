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
/// Applies a real device mockup. The frame is stretched vertically so a long
/// screenshot fits inside the screen cut-out without distortion.
UIImage *SSApplyMockupFrame(UIImage *screenshot, NSString *fileName);
UIImage *_Nullable SSMockupPreviewImage(UIImage *screenshot, NSString *fileName, CGSize maxSize);

NS_ASSUME_NONNULL_END