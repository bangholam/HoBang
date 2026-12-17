# HoBang for iOS (Jailbreak CarPlay Tweak - Sileo)
# Build Rootless (iOS 15-18: Dopamine / palera1n): make package THEOS_PACKAGE_SCHEME=rootless FINALPACKAGE=1
# Build Rootful  (iOS 13-14: checkra1n / unc0ver / Taurine): make package FINALPACKAGE=1

TARGET := iphone:clang:latest:13.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard CarPlayApp

# Tối ưu dung lượng và RAM tuyệt đối cho cả iPhone cấu hình yếu (iPhone 6s / SE / 7 / 8)
ADDITIONAL_CFLAGS += -Os -fobjc-arc -fvisibility=hidden -Wno-deprecated-declarations
ADDITIONAL_OBJCFLAGS += -Os -fobjc-arc -fvisibility=hidden -Wno-deprecated-declarations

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
HoBang_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreLocation MediaPlayer AVFoundation
# Tất cả private API (FrontBoard, CarKit, CarPlayServices, MediaRemote, MobileCoreServices)
# được nạp động an toàn lúc chạy (objc_getClass / dlopen) -> biên dịch sạch trên mọi iOS SDK.

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
