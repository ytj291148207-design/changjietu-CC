# 测试说明（2.7.1）

## 安装
1. 卸载旧版 ScrollshotCC，Respring。
2. roothide 安装 `滚动长截图-1.1.1-roothide.deb`；rootless 安装 `滚动长截图-1.1.1-rootless.deb`。
3. Respring。

## 设置页
打开系统「设置 → 滚动长截图」。顶部显示新图标、作者 Ntonia、版本号 1.0。
可调项：进入键盘粘贴板、运行弹窗（宽度/高度/水平/垂直位置/文字颜色/背景颜色）、套壳模板（10 种）、图标大小与素材。

## 运行流程
1. 控制中心点「滚动长截图」→ 立即弹窗「长截图正在运行」，收起控制中心。
2. 2 秒后关闭弹窗、震动并开始采集。
3. 监控窗应显示拼接预览；暂停后滑动不会继续拼接，继续后可接着截。
4. 停止等待时间到或点完成后进入审阅；「保留」保存PNG（可配置粘贴板复制），「删除」不保存，取消会放弃采集。
5. 拖动监控窗标题栏时可移动；拖动预览区域应仍能操作底下页面。

## 日志
```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```
关注 `setting hudWidth=...`、`framed template=...`、`lossless PNG Photos saved=1`、`copied to general pasteboard`。

## 1.0 补充测试

- 图标：Sileo 包与管理界面显示 P 图标；控制中心磁贴为透明底白色半透明几何 logo。
- 向上滚动：打开页面停在靠下位置，点 CC，手指向上滑（内容向下走），检查长图顶部是否能正确补入新露出的内容；反向往下滑时检查 overlap 是否保留。
- 自动结束：无；用户点「保留」后结束并保存，点「删除」则丢弃；套壳预览应匹配最终输出。注意画布安全高度上限。
