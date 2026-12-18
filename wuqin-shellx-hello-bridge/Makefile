DEBUG = 0
FINALPACKAGE = 1
ARCHS = arm64 arm64e

include WuqinShellXHelloBridgeBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WuqinShellXHelloBridge
WuqinShellXHelloBridge_FILES = Sources/WuqinShellXHelloBridge.m
WuqinShellXHelloBridge_CFLAGS = -fobjc-arc -Wall -Wextra
WuqinShellXHelloBridge_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
