# ScrollshotCC 1.1.5

## Changes
- Preferences entry renamed from 「按键触发」 to 「触发模式」.
- Custom URL trigger entry now appears inside Trigger Modes alongside volume and lock-button gestures.
- Monitor window is raised above Control Center only while Control Center is dismissing, then lowered to the normal overlay level.
- Frame capture starts as soon as Control Center is gone; removed the extra startup grace delay.
- Shortcuts instructions clarify that the two actions must be saved with 「完成」 and then run from the Shortcuts library; the green action card in editor is not proof of execution.

## Build
- GitHub Actions run: 51836481579 (success)
- Commit: 12d5b958131c142415fc6db06d255c6c443fb2c7
- Rootless and roothide packages plus the separate mockup packages are in the release attachments.
- Device validation is still needed for preview visibility and URL dispatch.
