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

include $(THEOS_MAKE_PATH)/bundle.mk
