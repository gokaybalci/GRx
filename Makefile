TARGET := iphone:clang:latest:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = Instagram

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GRx
GRx_FILES = Tweak.xm Privacy.xm Stories.xm Feed.xm Reels.xm Social.xm Messages.xm Tabs.xm Appearance.xm ChatThemes.xm Follows.xm Session.xm Settings.mm Helpers.mm Downloader.mm Fonts.mm Keychain.mm Rebind.mm Links.xm Migrate.mm $(wildcard Pages/*.mm)
GRx_CFLAGS = -fobjc-arc -DGRX_VERSION='"$(shell grep -oP "^Version: \K.*" control)"'
# Font server with its token, e.g. GRX_FONT_SERVER=https://igg.gokay.homes/<TOKEN> make …; empty = Google Fonts only.
GRx_CFLAGS += -DGRX_FONT_SERVER='"$(GRX_FONT_SERVER)"'
GRx_FRAMEWORKS = UIKit Foundation Photos AVFoundation Security CoreText LocalAuthentication UniformTypeIdentifiers
# Sideloading has no Substrate/ElleKit: hook with the ObjC runtime and don't link CydiaSubstrate.
GRx_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk
