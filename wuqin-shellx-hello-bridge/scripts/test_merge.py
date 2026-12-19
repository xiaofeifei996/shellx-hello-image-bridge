#!/usr/bin/env python3
"""Regression checks for combined image-action and screenshot-menu contracts.
These inspect source structure; they do not execute iOS/Objective-C behavior.
"""
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]
SRC = (ROOT / 'Sources/WuqinShellXHelloBridge.m').read_text()
MENU_REFRESH = (ROOT / 'Sources/WuqinShellXHelloBridgeMenuRefresh.m').read_text()
CONTROL = (ROOT / 'control').read_text()
MAKE = (ROOT / 'Makefile').read_text()
README = (ROOT / 'README.md').read_text()
ROUTER = (ROOT / 'Sources/WuqinShellXHelloBridgeURLRouting.m').read_text()
MATCHER = (ROOT / 'Sources/WuqinShellXHelloBridgeURLMatch.h').read_text()
passed = 0

def check(condition, label):
    global passed
    if not condition:
        raise AssertionError(label)
    passed += 1

# Four native image actions remain in Hello/SHELLX's existing contract.
check('for (int action = 1; action <= 4; action++)' in SRC, 'native action slots 1..4')
check('NSClassFromString(@"TBPJTG")' in SRC, 'Hello native action class')
check('NSClassFromString(@"SHELLXPluginManager")' in SRC, 'SHELLX manager')
check('[plugin shouldRegister]' in SRC, 'respect Hello shouldRegister')
check('[manager registerPlugin:plugin]' in SRC, 'register native Hello actions')
check('processImage:' in SRC and '[plugin processImage:' not in SRC, 'do not process image in bridge')
check('mySnapperAction_]' in SRC and 'for (int action = 1; action <= 4; action++)' in SRC, 'set native action index')
check('existing containsObject:identifier' in SRC, 'deduplicate registered actions')
check('WuqinShellXHelloBridgeRetainedActions addObject:plugin' in SRC, 'retain registered native plugins')

# Screenshot menu remains a separate no-argument native menu plugin.
launcher = SRC.split('@implementation WuqinShellXHelloBridgeLauncherPlugin', 1)[1].split('@end', 1)[0]
check('bottomPluginActionTapped' in launcher, 'launcher tap entry')
check('isBottomPlugin' in launcher, 'bottom menu location')
check('Hello 截图' in launcher, 'visible menu label')
check('processImage:' not in launcher, 'launcher has no image handler')
check('internal_doActionBarAction:' not in launcher, 'launcher does not impersonate image action')
check('tweakIdentifier { return @"com.wuqin.shellxhellobridge"; }' in launcher, 'wuqin tweak identifier')
check('pluginIdentifier { return @"com.axs.shellxhellolauncher.open"; }' in launcher, 'legacy logical ID deduplication')
check('cn.zqbb.hello.keyboard.ai.screenshot.notif' in SRC, 'Hello screenshot notification')
check(SRC.count('notify_post(') == 1, 'exactly one notification post site')
check('WuqinShellXHelloBridgeLauncherPending ||' in SRC, 'pending guard')
check('dispatch_after(' in SRC and '(int64_t)(0.0 * NSEC_PER_SEC)' in SRC, '0ms async handoff')
check('not a UI result' in SRC, 'notification success is not UI success')
check('const NSTimeInterval delays[] = {0, 2, 5, 12, 30};' in SRC, 'finite startup retries')
check(SRC.count('__attribute__((constructor))') == 1, 'one dylib constructor')

# One package, one dylib, bounded SpringBoard + Settings injection, no skill-derived naming.
check('Package: com.wuqin.shellxhellobridge' in CONTROL, 'wuqin Debian package identity')
check('cn.zqbb.hello.keyboard.ai (= 6.8.0-8)' in CONTROL, 'pinned Hello dependency')
check('com.iosdump.shellx (= 11.3)' in CONTROL, 'pinned SHELLX dependency')
check('Conflicts: com.axs.shellxhellobridge' in CONTROL and 'com.axs.shellxhellolauncher' in CONTROL, 'replace separate prior packages')
check('Replaces: com.axs.shellxhellobridge' in CONTROL and 'com.axs.shellxhellolauncher' in CONTROL, 'package migration metadata')
check(MAKE.count('_FILES =') == 1 and all(name in MAKE for name in (
    'Sources/WuqinShellXHelloBridge.m',
    'Sources/WuqinShellXHelloBridgeURLRouting.m',
    'Sources/WuqinShellXHelloBridgeSettingsCommands.m',
    'Sources/WuqinShellXHelloBridgeMenuRefresh.m')),
    'one tweak compiles all four modules')
check('ARCHS = arm64 arm64e' in (ROOT / 'WuqinShellXHelloBridgeBuild.mk').read_text(), 'dual architecture')
filter_plist = plistlib.loads((ROOT / 'WuqinShellXHelloBridge.plist').read_bytes())
check(filter_plist == {'Filter': {'Bundles': ['com.apple.springboard', 'com.apple.Preferences']}}, 'bounded SpringBoard and Preferences filter')
check('com.wuqin.shellxhellobridge' in README, 'documentation uses wuqin package')
check('com.axs.shellxhellolauncher.open' in README, 'document the legacy runtime ID')
# The URL adapter must share, not clone, the existing screenshot requester.
check('wuqin_shellxhellobridge_installURLRouting(wuqin_shellxhellobridge_requestScreenshotUI);' in SRC, 'URL and menu share requester')
check('wuqin_shellxhellobridge_installSettingsCommand();' in SRC and
      SRC.index('wuqin_shellxhellobridge_installSettingsCommand();') <
      SRC.index('if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;'),
      'Preferences installs settings extension before host guard')
# Name refresh is scoped to SHELLX menu reconstruction in SpringBoard.
check('wuqin_shellxhellobridge_installPluginNameRefresh();' in SRC, 'install SpringBoard menu-name refresh')
check('SSAreaCaptureWindow' in MENU_REFRESH and 'reloadPluginsUI' in MENU_REFRESH,
      'hook native SHELLX plugin-menu rebuild')
check('syncPluginsToSettings' in MENU_REFRESH, 'refresh SHELLX cached plugin metadata')
check('wuqin_menurefresh_hasSignature(sharedMethod, "@", 2)' in MENU_REFRESH,
      'validate sharedInstance object-return ABI')
check('wuqin_menurefresh_methodType(sharedMethod, 0, "#")' not in MENU_REFRESH,
      'do not reject sharedInstance object argument encoding')
check(MENU_REFRESH.index('wuqin_menurefresh_syncPluginMetadata();') <
      MENU_REFRESH.index('WuqinOriginalReloadPluginsUI(self, command)'),
      'sync metadata before native menu rebuild')
check('WuqinOriginalReloadPluginsUI(self, command)' in MENU_REFRESH,
      'always preserve original menu rebuild')
check('NSBundleDidLoadNotification' in MENU_REFRESH,
      'retry hook after delayed SHELLX class load')
check('MSHookMessageEx' in MENU_REFRESH, 'hook native reload method with Substrate')
check('notify_post(' not in MENU_REFRESH, 'menu refresh does not send screenshot notification')
check('NSClassFromString(@"SpringBoard")' in ROUTER, 'hook SpringBoard only')
check('applicationOpenURL:publicURLsOnly:' in ROUTER and 'applicationOpenURL:' in ROUTER, 'legacy native URL dispatch entry points')
check('method_copyArgumentType' in ROUTER and 'method_copyReturnType' in ROUTER and 'method_getNumberOfArguments' in ROUTER, 'runtime ABI guard')
check('WuqinShellXHelloBridgeURLSingleInstalled' in ROUTER and 'WuqinShellXHelloBridgeURLPublicInstalled' in ROUTER, 'per-selector once-only installation')
check(ROUTER.count('WuqinShellXHelloBridgeURLRequest();') == 1, 'one callback site for recognized URLs')
check('notify_post(' not in ROUTER, 'URL adapter cannot duplicate notification delivery')
check('isKindOfClass:[NSURL class]' in ROUTER, 'reject non-URL objects')
check('length - offset == sizeof(target) - 1' in MATCHER and
      'memcmp(value + offset, target, sizeof(target) - 1) == 0' in MATCHER,
      'exact length and byte equality, not prefix')
check('WuqinShellXHelloBridge_LIBRARIES = substrate' in MAKE, 'link hook provider')
check('prefs://root=shellx_hello' in README, 'document canonical call URL')
print(f'PASS merged-source regression: {passed} assertions (static only; not Objective-C compile/device test)')
