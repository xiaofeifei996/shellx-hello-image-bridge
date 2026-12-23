DEBUG = 0
FINALPACKAGE = 1

include WuqinShellXHelloBridgeBuild.mk
# Prefer size over speed in release builds. Preserve the platform ABI and protections.
ifeq ($(DEBUG),0)
OPTFLAG = -Oz
WuqinShellXHelloBridge_CFLAGS += -flto=full
WuqinShellXHelloBridge_LDFLAGS += -Oz -flto=full -Wl,-dead_strip
endif
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WuqinShellXHelloBridge
WuqinShellXHelloBridge_FILES = Sources/WuqinShellXHelloBridge.m Sources/WuqinShellXHelloBridgeURLRouting.m Sources/WuqinShellXHelloBridgeSettingsCommands.m Sources/WuqinShellXHelloBridgeMenuRefresh.m Sources/WuqinShellXHelloBridgeSettingsNames.m
WuqinShellXHelloBridge_CFLAGS += -fobjc-arc -Wall -Wextra
WuqinShellXHelloBridge_LIBRARIES = substrate
WuqinShellXHelloBridge_FRAMEWORKS = UIKit Foundation CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
