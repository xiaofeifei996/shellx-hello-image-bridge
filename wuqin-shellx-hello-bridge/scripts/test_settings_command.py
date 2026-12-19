#!/usr/bin/env python3
"""Static regression checks for the SHELLX command-list adapter."""
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "Sources/WuqinShellXHelloBridge.m").read_text()
ADAPTER = (ROOT / "Sources/WuqinShellXHelloBridgeSettingsCommands.m").read_text()
MAKE = (ROOT / "Makefile").read_text()
PLIST = plistlib.loads((ROOT / "WuqinShellXHelloBridge.plist").read_bytes())
checks = 0

def check(condition, label):
    global checks
    if not condition:
        raise AssertionError(label)
    checks += 1

check('isEqualToString:@"com.apple.Preferences"' in ADAPTER, "Preferences host only")
check("NSBundleDidLoadNotification" in ADAPTER, "retry after delayed bundle load")
check('objc_getClass("SSAreaSettingsController")' in ADAPTER and
      'NSSelectorFromString(@"showURLSchemes")' in ADAPTER and
      "wuqin_shellxhellobridge_ownMethod(cls, selector)" in ADAPTER,
      "exact SHELLX controller-owned selector")
check('WuqinShellXHelloBridgeSheetTitle = @"调用指令"' in ADAPTER and
      "UIAlertControllerStyleActionSheet" in ADAPTER and
      'WuqinShellXHelloBridgeSheetMessage = @"点击直接复制对应URL指令。"' in ADAPTER,
      "match native action sheet identity")
check('prefs://root=shellx_hello' in ADAPTER and
      'Hello 截图：prefs://root=shellx_hello' in ADAPTER,
      "add exact Hello URL entry")
check('UIAlertActionStyleCancel' in ADAPTER and
      "OriginalAddAction(alert, command, helloAction)" in ADAPTER,
      "insert before native cancel action")
check("UIPasteboard generalPasteboard].string = url" in ADAPTER and
      'WuqinShellXHelloBridgeCopiedTitle = @"已复制"' in ADAPTER,
      "preserve native copy-and-confirm behavior")
check("OriginalShowURLSchemes)(self, command)" in ADAPTER,
      "forward to original native implementation")
settings_start = SOURCE.index("static void wuqin_shellxhellobridge_registerAll(void)")
settings_body = SOURCE[settings_start:SOURCE.index("__attribute__((constructor))", settings_start)]
guard = 'if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;'
check(settings_body.index("wuqin_shellxhellobridge_installSettingsCommand();") <
      settings_body.index(guard) <
      settings_body.index("wuqin_shellxhellobridge_installURLRouting(") <
      settings_body.index('NSClassFromString(@"SHELLXPluginManager")'),
      "Preferences returns before SpringBoard routing and plugin registration")
check("Sources/WuqinShellXHelloBridgeSettingsCommands.m" in MAKE,
      "compile Settings adapter")
check(PLIST == {"Filter": {"Bundles": ["com.apple.springboard", "com.apple.Preferences"]}},
      "inject only SpringBoard and Preferences")
print(f"PASS Settings command static regression ({checks}/11)")
