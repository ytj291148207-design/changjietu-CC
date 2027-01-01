# ScrollshotCC WeChat edition — single dylib injected into a certificate-signed
# WeChat IPA. No jailbreak / MobileSubstrate dependency: constructor + runtime
# swizzling only (window-snapshot capture, sandbox settings storage).
TARGET := iphone:clang:16.5:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ScrollshotCCWeChat
ScrollshotCCWeChat_FILES = WCMain.m WCConfig.m WCIcons.m WCZipReader.m WCCapture.m WCTriggers.m WCSettingsEntry.m WCSettings.m SSScrollStitcher.mm SSFrameRenderer.m SSMockupPicker.m SSLongEditor.m SSLongEditorIcons.m
ScrollshotCCWeChat_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
ScrollshotCCWeChat_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Photos AudioToolbox AVFoundation CoreVideo CoreImage MediaPlayer UniformTypeIdentifiers
ScrollshotCCWeChat_LDFLAGS = -Wl,-undefined,dynamic_lookup -lz -lm -lcompression
ScrollshotCCWeChat_INSTALL = 0

BUNDLE_NAME = ScrollshotGlobalPrefs
ScrollshotGlobalPrefs_BUNDLE_EXTENSION = bundle
ScrollshotGlobalPrefs_FILES = WCPrefs.m WCConfig.m WCIcons.m WCZipReader.m WCSettings.m SSFrameRenderer.m SSMockupPicker.m
ScrollshotGlobalPrefs_RESOURCE_DIRS = PrefsResources
ScrollshotGlobalPrefs_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
ScrollshotGlobalPrefs_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Photos AudioToolbox AVFoundation MediaPlayer UniformTypeIdentifiers
ScrollshotGlobalPrefs_INSTALL_PATH = /Library/PreferenceBundles
ScrollshotGlobalPrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup -lz -lm -lcompression

include $(THEOS_MAKE_PATH)/bundle.mk
include $(THEOS_MAKE_PATH)/tweak.mk
