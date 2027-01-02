TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := LuxCarHUDPrefs

LuxCarHUDPrefs_FILES := LuxCarHUDRootListController.m LuxCarAppPickerController.m LuxCarVoicePickerController.m
LuxCarHUDPrefs_FRAMEWORKS := UIKit AVFoundation
LuxCarHUDPrefs_PRIVATE_FRAMEWORKS := Preferences
LuxCarHUDPrefs_INSTALL_PATH := /Library/PreferenceBundles
LuxCarHUDPrefs_CFLAGS := -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
