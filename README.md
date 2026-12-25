# 滚动长截图 1.1.4 — SpringBoard 全屏采集 + 套壳模板

这个版本直接在 SpringBoard 的 CC 模块里采集整块屏幕，不再注入前台 App，也不要求先打开目标 App。

## 为什么能抓“任意画面”

- CC 模块运行在 SpringBoard，使用 `UICreateScreenUIImage()` 读取当前显示内容。
- SpringBoard 拥有 `com.apple.QuartzCore.global-capture` 与 `com.apple.private.tcc.allow[kTCCServicePhotosAdd]`，因此可以全屏采集并直接写照片图库。
- 采集期间跳过控制中心自身窗口；预览在后台异步准备 IOSurface 快源，准备期间先用 SpringBoard 截图 fallback 更新首帧，避免点模块后长时间空白。
- 拼接替换为用户提供的 `ScrollShotCC 0.1.3` 核心：垂直位移 ZNCC 两级搜索、均匀区域拒绝、约 50% 重叠 seam 复制、峰值回退保护；输出保留每帧原始像素尺寸，不再缩到 900px 宽。

## 使用

1. 在任意界面打开控制中心，点“滚动长截图”。点击后立即弹出“长截图正在运行”提示并收起控制中心；**2 秒后关闭提示、震动并开始采集**，不必再点模块。
2. 在目标页面慢速滚动；首次滚动后画面静止达到设置秒数时自动停止，默认 2.3 秒，可在设置页调整为 1–5 秒；设置即时生效（1.0 修复了首帧覆盖用户设定值、始终等待 2.3 秒的 bug）。
3. 监控窗实时显示已拼接长图（若选择套壳，也预览套壳后的样子），预览透明、放大且不拦截页面滚动。
4. 没有自动结束和暂停按钮；滑到目标位置后点「保存」保存 PNG，点「删除」放弃。预览透明、较大，并按当前设置显示套壳。

不再需要：

- 先打开某个 App；
- 安装 Picsew；
- 注入 App 进程；
- ReplayKit 录屏扩展。

## 1.0 设置与弹窗

- 系统「设置」根级独立入口，头部显示新图标、作者 Ntonia 与版本号。
- 设置页改为卡片分层 + 深浅自适应渐变背景；顶部保留图标、作者、版本。弹窗可调宽度/高度/垂直位置/文字颜色/背景颜色，水平固定居中；默认 190×38，位于刘海/灵动岛下方。
- 新增 10 种套壳模板：无套壳、iPhone 黑钛/银/沙漠金/深海蓝、iPad 深空灰/银、极简卡片、霓虹暗夜、柔光纸感。
- 插件内置图标、Sileo 包图标、设置项入口图标均已换成“长页面+向下箭头”的新图标。设置项入口图标改为标准 29/58/87pt 尺寸。控制中心磁贴改用用户选定的 U（透明背景绿色胶片环）素材。

## 1.0 图标与录制限制

- Sileo 包图标、设置列表图标、设置入口图标统一换成用户提供的 3D「P」图标（白底圆角方形）。
- 控制中心磁贴换成用户提供的几何迷宫 Logo：只保留白色图形，去掉深蓝背景与青色光带，透明底 + 86% 白色半透明。
- 修复反向滚动的位移符号：向上滚动时预挂画布行、只填新露出的顶部像素；修掉 SSFindOffset 负 dy 越界；去掉会拦住回滚的 peak 守卫。
- 滚动采集不会自动结束；用户点「保留」才保存，点「删除」丢弃。仍有画布安全高度上限，避免无限增长耗尽 SpringBoard 内存。

## 1.0 真机套壳

- 删除自制的 iPhone/iPad 设备套壳，仅保留 4 个非设备模板：无套壳、极简卡片、霓虹暗夜、柔光纸感。
- 并入 Picsew 原版套壳 204 款（DES-ECB 解密，密钥 `uF6dETv5`），覆盖 iPhone 158 / iPad 23 / Apple Watch 23。
- 渲染方式：按屏幕开孔宽度缩放长图，机身左右边框取中段薄条纵向拉伸，机头/机尾原图绘制，屏幕四角按开孔圆角裁切；不裁切长图内容。
- 设置页「真机套壳」进入可搜索的分组列表（缩略图 + 机型 · 颜色），选中后立即生效。
- 素材以 `assets/mockups.zip` 存放，构建时自动解压到 Resources 与 PrefsResources（缩略图 + 清单）。

## 工程

- `PicsewCC.m`：沿用 2.2.0 的 CC 图标和点击/震动逻辑；SpringBoard 全屏采集、闲置自动停止、PNG 相册保存。
- `SSScrollStitcher.mm/.h`：从用户给的 0.1.3 移植全像素分辨率 ZNCC 位移匹配与 seam 合成。
- `PCWPrefs.m`：独立系统设置项（PreferenceLoader）含停止等待时间、键盘粘贴板开关、套壳模板、图标大小和素材目录。
- `layout/Library/PreferenceLoader/Preferences/ScrollshotCC.plist`：在「设置」根级显示入口，不再挂到控制中心设置。
- `SSFrameRenderer.m/.h`：套壳模板渲染器：无套壳、iPhone 黑色钛金属、iPhone 银色、iPad 深空灰、极简卡片。
- `PCWConfig.m/.h`：直接文件 + CFPreferences 双写设置；含 `copyToPasteboard` 布尔项。
- `Resources/Info.plist`：CC bundle 元数据，含 `NSPhotoLibraryAddUsageDescription`。
- `Makefile`：只构建 CC bundle 和 Preferences tweak。

## 构建

```sh
export THEOS=/path/to/theos
./build.sh
```

输出保留输入截图的完整像素尺寸（不再强制 900px 限宽），采用 PNG 写入照片图库以避免有损二次编码。为控制内存，拼接长图高度上限为 11,000 原始像素。

## 注意

- `UICreateScreenUIImage()` 是 UIKit 私有符号；SpringBoard 进程可用。目标系统 iOS 16.3.1 仍需实测。
- 安全窗口（DRM/银行类）可能返回空白，这是系统保护行为。
- 若目标页面滚动速度过快，保持 20% 以上帧间重叠，算法才能稳定拼接。