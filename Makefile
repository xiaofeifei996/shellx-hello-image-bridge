DEBUG = 0
FINALPACKAGE = 1
ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AxsShellXHelloLauncher
AxsShellXHelloLauncher_FILES = Sources/AxsShellXHelloLauncher.m
AxsShellXHelloLauncher_CFLAGS = -fobjc-arc -Wall -Wextra
AxsShellXHelloLauncher_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
