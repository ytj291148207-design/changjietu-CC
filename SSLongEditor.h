#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
/// 长截图编辑页：点击监控窗预览进入（停止录制后）。完成回调返回编辑后图片，
/// 取消回调 nil。工具与图标 UI 对齐截图工具编辑器（彩色方砖、图标居中、文字在下）。
void SSShowLongEditor(UIImage *image, UIWindowScene *_Nullable scene,
                      void (^completion)(UIImage *_Nullable edited));
NS_ASSUME_NONNULL_END
