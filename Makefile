TARGET := iphone:clang:latest:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = Instagram

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GRx
GRx_FILES = Tweak.xm Clutter.xm Privacy.xm Stories.xm Feed.xm Reels.xm Social.xm Messages.xm Tabs.xm Appearance.xm ChatThemes.xm Follows.xm Session.xm Settings.mm Helpers.mm Downloader.mm Fonts.mm Keychain.mm Rebind.mm $(wildcard Pages/*.mm) Confirmations.xm Filters.xm Chats.xm Audio.xm Archive.xm Links.xm Migrate.mm
GRx_CFLAGS = -fobjc-arc -DGRX_VERSION='"$(shell grep -oP "^Version: \K.*" control)"'
# Font server with its token, e.g. GRX_FONT_SERVER=https://grx.gokay.homes/<TOKEN> make …; empty = Google Fonts only.
GRx_CFLAGS += -DGRX_FONT_SERVER='"$(GRX_FONT_SERVER)"'
# GRx accounts server (https, with the token path). Defaults to the font server, which is the same grx-repo server.
GRX_ACCOUNT_SERVER ?= $(GRX_FONT_SERVER)
GRx_CFLAGS += -DGRX_ACCOUNT_SERVER='"$(GRX_ACCOUNT_SERVER)"'
GRx_FRAMEWORKS = UIKit Foundation Photos AVFoundation Security CoreText UniformTypeIdentifiers LocalAuthentication
# Sideloading has no Substrate/ElleKit: hook with the ObjC runtime and don't link CydiaSubstrate.
GRx_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk

# Pure-logic tests, compiled and run on this machine (no Instagram or iOS needed).
test:
	c++ -std=c++17 -Wall -o .theos/logic_tests tests/logic_tests.cpp && .theos/logic_tests
.PHONY: test
