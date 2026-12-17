DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Shared SDK and deployment target settings.
include AxsShellXHelloBridgeBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AxsShellXHelloBridge
AxsShellXHelloBridge_FILES = Sources/AxsShellXHelloBridgeRegistration.m
AxsShellXHelloBridge_CFLAGS = -fobjc-arc
AxsShellXHelloBridge_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk


