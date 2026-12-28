#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
/// 长截图编辑页（对齐截图工具编辑器）：点击监控窗预览停止录制后进入。
/// action: 0 取消 1 完成（回监控窗） 2 复制（直接进剪贴板）
void SSShowLongEditor(UIImage *image, UIWindowScene *_Nullable scene,
                      void (^completion)(UIImage *_Nullable edited, NSInteger action));
NS_ASSUME_NONNULL_END
