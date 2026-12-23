DEBUG = 0
FINALPACKAGE = 1

include WuqinShellXHelloBridgeBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WuqinShellXHelloBridge
WuqinShellXHelloBridge_FILES = Sources/WuqinShellXHelloBridge.m Sources/WuqinShellXHelloBridgeURLRouting.m Sources/WuqinShellXHelloBridgeSettingsCommands.m Sources/WuqinShellXHelloBridgeMenuRefresh.m Sources/WuqinShellXHelloBridgeSettingsNames.m
WuqinShellXHelloBridge_CFLAGS = -fobjc-arc -Wall -Wextra
WuqinShellXHelloBridge_LIBRARIES = substrate
WuqinShellXHelloBridge_FRAMEWORKS = UIKit Foundation CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
