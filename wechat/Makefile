# ScrollshotCC WeChat edition — single dylib injected into a certificate-signed
# WeChat IPA. No jailbreak / MobileSubstrate dependency: constructor + runtime
# swizzling only (ReplayKit in-app capture, sandbox settings storage).
TARGET := iphone:clang:16.5:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ScrollshotCCWeChat
ScrollshotCCWeChat_FILES = WCMain.m WCConfig.m WCZipReader.m WCCapture.m WCTriggers.m WCSettingsEntry.m WCSettings.m SSScrollStitcher.mm SSFrameRenderer.m SSMockupPicker.m
ScrollshotCCWeChat_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
ScrollshotCCWeChat_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Photos AudioToolbox AVFoundation CoreVideo CoreImage MediaPlayer UniformTypeIdentifiers
ScrollshotCCWeChat_LDFLAGS = -Wl,-undefined,dynamic_lookup -lz -lm
ScrollshotCCWeChat_INSTALL = 0

include $(THEOS_MAKE_PATH)/tweak.mk
