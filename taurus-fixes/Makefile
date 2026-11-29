TARGET := iphone:clang:latest:15.0
ARCHS := arm64
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := TaurusFixes
TaurusFixes_FILES := Tweak.x
TaurusFixes_CFLAGS := -fobjc-arc -Wno-unguarded-availability-new
TaurusFixes_FRAMEWORKS := UIKit MediaPlayer PhotosUI UniformTypeIdentifiers AVFoundation CoreMedia ImageIO
# Hooks use the Objective-C runtime directly (%config generator=internal), so no Substrate link.
TaurusFixes_LOGOS_DEFAULT_GENERATOR := internal
TaurusFixes_USE_SUBSTRATE := 0

include $(THEOS_MAKE_PATH)/tweak.mk
