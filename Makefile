# Standalone scrollshot CC bundle (SpringBoard capture) + Preferences pane.
export THEOS_PACKAGE_DIR = build
ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:15.0

# The 204 Picsew mockup assets live in assets/mockups.zip (kept out of git
# worktrees to save space). Prepare them automatically for bare `make package`
# builds too, not only through build.sh — otherwise the Preferences bundle and
# the CC capture bundle ship without any frames/material thumbnails.
MOCKUP_MANIFEST := Resources/Mockups/manifest.json
PREFS_MOCKUP_MANIFEST := PrefsResources/Mockups/manifest.json
$(shell if [ ! -f "$(MOCKUP_MANIFEST)" ] || [ ! -f "$(PREFS_MOCKUP_MANIFEST)" ] || [ ! -d Resources/Mockups/thumbs ] || [ ! -d PrefsResources/Mockups/thumbs ]; then \
    rm -rf Resources/Mockups PrefsResources/Mockups; \
    unzip -q -o assets/mockups.zip -d Resources; \
    mkdir -p PrefsResources/Mockups; \
    cp -a Resources/Mockups/manifest.json PrefsResources/Mockups/; \
    cp -a Resources/Mockups/thumbs PrefsResources/Mockups/; \
fi)

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PicsewCC ScrollshotCCPrefs
PicsewCC_BUNDLE_EXTENSION = bundle
PicsewCC_FILES = PicsewCC.m SSScrollStitcher.mm SSFrameRenderer.m PCWConfig.m
PicsewCC_RESOURCE_DIRS = Resources
PicsewCC_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
PicsewCC_FRAMEWORKS = UIKit CoreGraphics QuartzCore Photos AudioToolbox AVFoundation
PicsewCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PicsewCC_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup -lm

ScrollshotCCPrefs_BUNDLE_EXTENSION = bundle
ScrollshotCCPrefs_FILES = PCWPrefs.m PCWConfig.m SSFrameRenderer.m SSMockupPicker.m
ScrollshotCCPrefs_RESOURCE_DIRS = PrefsResources
ScrollshotCCPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ScrollshotCCPrefs_FRAMEWORKS = UIKit CoreGraphics
ScrollshotCCPrefs_INSTALL_PATH = /Library/PreferenceBundles
ScrollshotCCPrefs_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup

TWEAK_NAME = ScrollshotURL
ScrollshotURL_FILES = ScrollshotURL.m
ScrollshotURL_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
ScrollshotURL_FRAMEWORKS = UIKit Foundation
ScrollshotURL_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
include $(THEOS_MAKE_PATH)/tweak.mk