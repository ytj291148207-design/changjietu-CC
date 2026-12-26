# 滚动长截图（IPA 1.0，方案 A）

独立 App「滚动长截图」+ ReplayKit 广播上传扩展（Broadcast Upload Extension）+ iOS 18+ ControlWidget。

## 组成

| 目标 | Bundle ID | 说明 |
|---|---|---|
| Scrollshot（App） | `com.ntonia.scrollshot` | 主界面：启动系统录屏、查看/复制/保存/删除结果、套壳设置、关于 |
| ScrollshotBroadcast（App Extension） | `com.ntonia.scrollshot.broadcast` | 系统录屏广播扩展：监听屏幕帧，页面变化时把帧存到 App Group |
| ScrollshotWidget（WidgetKit） | `com.ntonia.scrollshot.widget` | iOS 18+ ControlWidget（控制中心「滚动长截图」按钮，点按打开 App）+ 小尺寸主屏小组件 |

三个 target 共用 App Group：`group.com.ntonia.scrollshot`。

## 使用流程（方案 A）

1. 打开 App → 「启动系统录屏」右侧的录屏按钮 → 系统面板里选「滚动长截图」→ 开始广播。
2. 切到任意 App 滚动页面（扩展每 0.1s 检查一次屏幕，页面变化时保存一帧 JPEG；最多 80 帧）。
3. 在控制中心停止录屏（红色录制指示）。扩展收到结束回调后把 manifest 标记 finished。
4. 回到「滚动长截图」App：自动读取 App Group 里的帧，用 SSScrollStitcher 拼接 → 顶部出现「待保存结果」，可 复制 / 保存到相册 / 删除。
5. 套壳：长截图套壳 → 选 4 款风格模板之一，或导入 204 款套壳素材包 zip（同微信版）。

限制：录制期间状态栏有红点；没有悬浮预览；扩展内存上限 50MB（因此扩展只存帧，拼接在主 App 做）。

## iOS 18+ 控制中心控件

- 长按控制中心空白处 → 添加控制 → 「滚动长截图」→ 拖动加入控制中心。
- 点按该控件会打开 App 到主页（`ScrollshotOpenIntent`，openAppWhenRun=true）。
- iOS 16/17 没有 ControlWidget 接口，不显示该控件；主屏小组件仍可用。
- 另有 URL Scheme `scrollshot://start`（小组件点击 / 快捷指令打开 App）。

## 签名说明（未签名 IPA）

产物是 `CODE_SIGNING_ALLOWED=NO` 的未签名 IPA，需要自行签名安装：

- **TrollStore**：直接安装即可（保留 App Group 权限）。
- **付费开发者证书**：签名时保留 App Group `group.com.ntonia.scrollshot`（entitlements 文件在 `App/Scrollshot.entitlements`、`Broadcast/ScrollshotBroadcast.entitlements`、`Widget/ScrollshotWidget.entitlements`）。
- **免费个人证书**：不支持 App Group。此时自动启用「剪贴板降级通道」：录制期间帧存在扩展私有临时目录，停止录屏时扩展内用降低后的画布预算（20MB）拼接约 600 宽的结果（帧用 ImageIO 缩略图解码，避免扩展 50MB 内存上限），把 PNG 写入系统剪贴板（带自定义类型 `com.ntonia.scrollshot.capture` 标记）；打开 App 时自动从剪贴板取回并套壳（如弹「允许粘贴」请点允许）。画质约 600 宽、不支持真机套壳细节？——套壳在主 App 中照常应用。想要全分辨率请用带 App Group 的签名。

## 源码结构

- `App/`：`SAppMain.m`（入口/主页）、`SAppSettings.m`（套壳/关于/导入素材包）、`SBase.h/.m`（卡片 UI 基础）、`SSScrollStitcher.*`（拼接引擎）、`SSFrameRenderer.*`（4 模板 + 204 套壳渲染）、`SSMockupPicker.*`、`WCZipReader.*`、`WCConfig.*`
- `Broadcast/SampleHandler.m`：ReplayKit 广播扩展（BGRA 缩略图变化检测 + CIContext JPEG 写帧 + manifest）
- `Widget/ScrollshotWidget.swift`：ControlWidget（iOS 18+）+ 小组件
- `project.yml`：XcodeGen 工程描述；CI 在 macOS runner 上用 `xcodegen generate` + `xcodebuild` 构建
