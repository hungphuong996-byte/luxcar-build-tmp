TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := LuxCarHUD

LuxCarHUD_FILES := Tweak.x PreferencesManager.m SpeedFilter.m SpeedBubbleView.m ChimePlayer.m LayoutEngine.m DashboardOverlayView.m NativeLeftWidgetView.m SteeringVoiceController.m SiriVoiceOverlayView.m LuxCarLogger.m
LuxCarHUD_FRAMEWORKS := UIKit CoreLocation AVFoundation AudioToolbox QuartzCore Foundation WebKit Speech
LuxCarHUD_CFLAGS := -fobjc-arc -Wall -Wextra -Wno-unused-parameter

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Prefs Daemon
include $(THEOS_MAKE_PATH)/aggregate.mk
