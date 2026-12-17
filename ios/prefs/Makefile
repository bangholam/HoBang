ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
	TARGET := iphone:clang:latest:15.0
	ARCHS := arm64 arm64e
else
	TARGET := iphone:clang:latest:13.0
	ARCHS := arm64 arm64e
endif

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = HoBangPrefs

HoBangPrefs_FILES = \
	HBRootListController.m \
	HBAppSelectorController.m

HoBangPrefs_FRAMEWORKS = UIKit Foundation CoreGraphics
HoBangPrefs_PRIVATE_FRAMEWORKS = Preferences
HoBangPrefs_INSTALL_PATH = /Library/PreferenceBundles
HoBangPrefs_CFLAGS = -Os -fobjc-arc -I../include -Wno-deprecated-declarations
ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ifeq ($(THEOS_CURRENT_ARCH),arm64e)
	HoBangPrefs_CFLAGS += -fptrauth-calls -fptrauth-intrinsics -fptrauth-objc-isa -fptrauth-objc-class-ro -fptrauth-objc-interface-sel
	HoBangPrefs_OBJCFLAGS += -fptrauth-calls -fptrauth-intrinsics -fptrauth-objc-isa -fptrauth-objc-class-ro -fptrauth-objc-interface-sel
endif
endif

include $(THEOS_MAKE_PATH)/bundle.mk

# Đóng gói entry.plist vào PreferenceLoader để hiện mục "HoBang" trong Cài đặt iOS giống CarBridge
internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/HoBang.plist$(ECHO_END)
