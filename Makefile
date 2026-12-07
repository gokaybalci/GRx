TARGET := iphone:clang:latest:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = Instagram

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = IGG
IGG_FILES = Tweak.xm Privacy.xm Stories.xm Feed.xm Reels.xm Social.xm Messages.xm Tabs.xm Appearance.xm ChatThemes.xm Follows.xm Session.xm Settings.mm Helpers.mm Downloader.mm Keychain.mm Rebind.mm
IGG_CFLAGS = -fobjc-arc -DIGG_VERSION='"$(shell grep -oP "^Version: \K.*" control)"'
IGG_FRAMEWORKS = UIKit Foundation Photos AVFoundation Security
# Sideloading has no Substrate/ElleKit: hook with the ObjC runtime and don't link CydiaSubstrate.
IGG_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk
