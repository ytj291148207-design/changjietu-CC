# 测试说明（2.7.1）

## 安装
1. 卸载旧版 ScrollshotCC，Respring。
2. roothide 安装 `ScrollshotCC-2.7.1-roothide.deb`；rootless 安装 `ScrollshotCC-2.7.1-rootless.deb`。
3. Respring。

## 设置页
打开系统「设置 → 滚动长截图」。顶部显示新图标、作者 Ntonia、版本号 1.0。
可调项：停止滚动后自动保存（1–5s）、进入键盘粘贴板、运行弹窗（宽度/高度/水平/垂直位置/文字颜色/背景颜色）、套壳模板（10 种）、图标大小与素材。

## 运行流程
1. 控制中心点「滚动长截图」→ 立即弹窗「长截图正在运行」，收起控制中心。
2. 2 秒后关闭弹窗、震动并开始采集。
3. 慢速滚动，停止滚动达到设置秒数后自动停止，第二次震动并弹窗「长截图运行已结束」。
4. 拼接 → 套壳（可选）→ PNG 保存相册 → 若开关开启，复制到系统粘贴板。

## 日志
```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```
关注 `setting hudWidth=...`、`framed template=...`、`lossless PNG Photos saved=1`、`copied to general pasteboard`。

## 1.0 补充测试

- 图标：Sileo 包与管理界面显示 P 图标；控制中心磁贴为透明底白色半透明几何 logo。
- 向上滚动：打开页面停在靠下位置，点 CC，手指向上滑（内容向下走），静止等待自动结束；检查长图顶部是否为后捕获内容。
- 自动结束：滚动期间不会在 12 帧左右被截断；停止滚动超过设定的空闲秒数才结束。最长 120 秒 / 60 帧。
