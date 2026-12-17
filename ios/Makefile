# HoBang for iOS (Jailbreak CarPlay Tweak - Sileo)
# Rootless (iOS 15-18: Dopamine / palera1n): TARGET 15.0
# Rootful  (iOS 13-14: checkra1n / unc0ver / Taurine): TARGET 13.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
	TARGET := iphone:clang:latest:15.0
	ARCHS := arm64 arm64e
	ADDITIONAL_CFLAGS += -Xarch_arm64e -fptrauth-calls -Xarch_arm64e -fptrauth-intrinsics -Xarch_arm64e -fptrauth-objc-isa -Xarch_arm64e -fptrauth-objc-class-ro -Xarch_arm64e -fptrauth-objc-interface-sel
	ADDITIONAL_OBJCFLAGS += -Xarch_arm64e -fptrauth-calls -Xarch_arm64e -fptrauth-intrinsics -Xarch_arm64e -fptrauth-objc-isa -Xarch_arm64e -fptrauth-objc-class-ro -Xarch_arm64e -fptrauth-objc-interface-sel
else
	TARGET := iphone:clang:latest:13.0
	ARCHS := arm64 arm64e
endif

INSTALL_TARGET_PROCESSES = SpringBoard CarPlayApp

ADDITIONAL_CFLAGS += -Os -fobjc-arc -Wno-deprecated-declarations
ADDITIONAL_OBJCFLAGS += -Os -fobjc-arc -Wno-deprecated-declarations

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HoBang

HoBang_FILES = \
	src/Tweak.xm \
	src/Core/HBPreferences.m \
	src/Core/HBLayoutEngine.m \
	src/Core/HBDriverAssist.m \
	src/Core/HBSceneHostManager.m \
	src/UI/HBPaneView.m \
	src/UI/HBAppPickerOverlay.m \
	src/UI/HBDockBar.m \
	src/UI/HBDashboardController.m

HoBang_CFLAGS = -fobjc-arc -Iinclude -Isrc
# Chỉ liên kết 4 framework lõi có sẵn trong SpringBoard (giống CarPlayEnable/CarBridge)
# CoreLocation / MediaPlayer / AVFoundation / MediaRemote được dlopen động chỉ khi cắm CarPlay!
HoBang_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
