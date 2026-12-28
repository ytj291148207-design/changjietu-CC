# Standalone scrollshot CC bundle (SpringBoard capture) + Preferences pane.
export THEOS_PACKAGE_DIR = build
ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:15.0

# The 204 real-device mockups are shipped separately in the optional
# 「滚动长截图套壳素材包」 resource package (pack-resource.sh).
# The plugin bundles only contain the 4 built-in style templates.

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PicsewCC ScrollshotCCPrefs
PicsewCC_BUNDLE_EXTENSION = bundle
PicsewCC_FILES = PicsewCC.m SSScrollStitcher.mm SSFrameRenderer.m PCWConfig.m SSLongEditor.m SSLongEditorIcons.m
PicsewCC_RESOURCE_DIRS = Resources
PicsewCC_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
PicsewCC_FRAMEWORKS = UIKit CoreGraphics QuartzCore Photos AudioToolbox AVFoundation
PicsewCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PicsewCC_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup -lm

ScrollshotCCPrefs_BUNDLE_EXTENSION = bundle
ScrollshotCCPrefs_FILES = PCWPrefs.m PCWConfig.m SSFrameRenderer.m SSMockupPicker.m
ScrollshotCCPrefs_RESOURCE_DIRS = PrefsResources
ScrollshotCCPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ScrollshotCCPrefs_FRAMEWORKS = UIKit CoreGraphics AudioToolbox
ScrollshotCCPrefs_INSTALL_PATH = /Library/PreferenceBundles
ScrollshotCCPrefs_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup

TWEAK_NAME = ScrollshotURL
ScrollshotURL_FILES = ScrollshotURL.m
ScrollshotURL_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
ScrollshotURL_FRAMEWORKS = UIKit Foundation QuartzCore
ScrollshotURL_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup


APPLICATION_NAME = ScrollshotTrigger
ScrollshotTrigger_FILES = ScrollshotTriggerApp.m
ScrollshotTrigger_RESOURCE_DIRS = TriggerResources
ScrollshotTrigger_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ScrollshotTrigger_FRAMEWORKS = UIKit Foundation
ScrollshotTrigger_INSTALL_PATH = /Applications
ScrollshotTrigger_LDFLAGS = -Wl,-fixup_chains

include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/bundle.mk
include $(THEOS_MAKE_PATH)/tweak.mk