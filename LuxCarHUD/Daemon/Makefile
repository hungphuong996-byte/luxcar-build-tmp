TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TOOL_NAME := luxcard
luxcard_INSTALL_PATH := /usr/libexec
luxcard_FILES := main.m
luxcard_FRAMEWORKS := Foundation AVFoundation AudioToolbox
luxcard_CFLAGS := -fobjc-arc -Wall -Wextra -Wno-unused-parameter
luxcard_LDFLAGS := -Wl,-sectcreate,__TEXT,__info_plist,Info.plist
luxcard_CODESIGN_FLAGS := -Sluxcard.entitlements

include $(THEOS_MAKE_PATH)/tool.mk
