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
SETTINGS_NAMES = (ROOT / 'Sources/WuqinShellXHelloBridgeSettingsNames.m').read_text()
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
check('@[@"TBPJTG", @"NYIBQT"]' in SRC and
      'wuqin_shellxhellobridge_nativeClassIsSupported(cls)' in SRC and
      'wuqin_shellxhellobridge_nativeClassForPlugin(nil)' in SRC,
      'explicit old/new native action classes, ABI checked before construction')
check('wuqin_shellxhellobridge_nativeClassForPlugin(value)' in SRC,
      'existing objects from either supported class are retained without duplicates')
probe = SRC.split('static BOOL wuqin_shellxhellobridge_launcherAvailable(void)', 1)[1].split(
    'static BOOL wuqin_shellxhellobridge_containsLauncher', 1)[0]
check('NSClassFromString(@"JRCTXM"), NSSelectorFromString(@"UEPXOD:")' in probe and
      'NSClassFromString(@"TOOMZY"), NSSelectorFromString(@"GHXOAG:")' in probe and
      probe.count('wuqin_shellxhellobridge_launcherInterfaceIsSupported(') == 2,
      'only the two paired, versioned screenshot ABI probes')
check('objc_getClassList' not in SRC and '[cls GHXOAG:' not in SRC and
      'performSelector:' not in SRC, 'no class scan or direct private screenshot call')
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
# Only a single, non-delayed constructor job may perform registration. The
# screenshot handoff above runs on user input and is deliberately separate.
check(SRC.count('__attribute__((constructor))') == 1, 'one dylib constructor')
entry = SRC.split('__attribute__((constructor))', 1)[1]
startup = SRC.split('static void wuqin_shellxhellobridge_registerImageActions(', 1)[1]
check(entry.count('dispatch_async(dispatch_get_main_queue(), ^{') == 1 and
      startup.count('dispatch_async(') == 1 and
      entry.count('wuqin_shellxhellobridge_registerAll();') == 1 and
      SRC.count('wuqin_shellxhellobridge_registerAll();') == 1,
      'one asynchronous main-queue registration, no successor')
check(not any(term in startup for term in ('dispatch_after', 'dispatch_source_', 'NSTimer',
          'afterDelay:', 'systemUptime', 'dispatch_time(')), 'no startup timers or deadlines')
check(not (ROOT / 'Sources/WuqinShellXHelloBridgeStartup.h').exists() and
      not any(term in SRC for term in ('WuqinShellXHelloBridgeStartup', 'scheduleNextStartup',
          'startupNext', 'startupReady', 'WuqinShellXHelloBridgeLauncherRegistered')),
      'no retry scheduler or cross-attempt flags')

# One package, one dylib, bounded SpringBoard + Settings injection, no skill-derived naming.
check('Package: com.wuqin.shellxhellobridge' in CONTROL, 'wuqin Debian package identity')
depends_line = next(line for line in CONTROL.splitlines() if line.startswith('Depends:'))
depends = [item.strip() for item in depends_line.partition(':')[2].split(',')]
for package_id in ('cn.zqbb.hello.keyboard.ai', 'com.iosdump.shellx'):
    check([item for item in depends if package_id in item] == [package_id],
          f'{package_id} required without a version constraint')
check('Conflicts: com.axs.shellxhellobridge' in CONTROL and 'com.axs.shellxhellolauncher' in CONTROL, 'replace separate prior packages')
check('Replaces: com.axs.shellxhellobridge' in CONTROL and 'com.axs.shellxhellolauncher' in CONTROL, 'package migration metadata')
check(MAKE.count('_FILES =') == 1 and all(name in MAKE for name in (
    'Sources/WuqinShellXHelloBridge.m',
    'Sources/WuqinShellXHelloBridgeURLRouting.m',
    'Sources/WuqinShellXHelloBridgeSettingsCommands.m',
    'Sources/WuqinShellXHelloBridgeMenuRefresh.m',
    'Sources/WuqinShellXHelloBridgeSettingsNames.m')),
    'one tweak compiles all five modules')
build = (ROOT / 'WuqinShellXHelloBridgeBuild.mk').read_text()
check('include WuqinShellXHelloBridgeBuild.mk' in MAKE and not re.search(r'(?m)^\s*ARCHS\b', MAKE),
      'use the shared architecture definition')
check(re.findall(r'(?m)^\s*ARCHS\s*=\s*(.+)$', build) == ['arm64e'], 'arm64e only')
filter_plist = plistlib.loads((ROOT / 'WuqinShellXHelloBridge.plist').read_bytes())
check(filter_plist == {'Filter': {'Bundles': ['com.apple.springboard', 'com.apple.Preferences']}}, 'bounded SpringBoard and Preferences filter')
check('com.wuqin.shellxhellobridge' in README, 'documentation uses wuqin package')
check('com.axs.shellxhellolauncher.open' in README, 'document the legacy runtime ID')
# The URL adapter must share, not clone, the existing screenshot requester.
check('wuqin_shellxhellobridge_installURLRouting(wuqin_shellxhellobridge_requestScreenshotUI)' in SRC, 'URL and menu share requester')
check('wuqin_shellxhellobridge_installSettingsCommand()' in SRC and
      SRC.index('wuqin_shellxhellobridge_installSettingsCommand()') <
      SRC.index('if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;'),
      'Preferences installs settings extension before host guard')
# Name refresh is scoped to SHELLX menu reconstruction in SpringBoard.
check('wuqin_shellxhellobridge_installPluginNameRefresh()' in SRC, 'install SpringBoard menu-name refresh')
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
check('notify_post("cn.zqbb.hello.keyboard.ai.screenshot.notif")' not in MENU_REFRESH and
      'notify_post(WUQIN_SHELLX_METADATA_COMPLETED)' in MENU_REFRESH,
      'metadata request does not post a screenshot notification')

# Preferences requests a bounded metadata-only sync and consumes the completion.
check('WUQIN_SHELLX_METADATA_REQUEST' in SETTINGS_NAMES and
      'WUQIN_SHELLX_METADATA_COMPLETED' in SETTINGS_NAMES and
      'notify_register_dispatch' in SETTINGS_NAMES and 'notify_post(WUQIN_SHELLX_METADATA_REQUEST)' in SETTINGS_NAMES,
      'request a bounded native-name snapshot refresh on page entry')
check('syncPluginsToSettings' not in SETTINGS_NAMES and
      'O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK' in SETTINGS_NAMES,
      'Settings only reads native metadata and does not write the snapshot')
check('WUQIN_SHELLX_METADATA_REQUEST' in MENU_REFRESH and
      'WUQIN_SHELLX_METADATA_COMPLETED' in MENU_REFRESH and
      'notify_register_dispatch' in MENU_REFRESH and
      'notify_post(WUQIN_SHELLX_METADATA_COMPLETED)' in MENU_REFRESH,
      'SpringBoard owns the bounded snapshot producer and completion wakeup')
check('WuqinMetadataRequestPending' in MENU_REFRESH and 'WuqinMetadataLastSync + 1.0' in MENU_REFRESH,
      'coalesce and rate-limit native snapshot requests')
check('notify_post(' not in MENU_REFRESH.split('static void wuqin_menurefresh_reloadPluginsUI', 1)[1].split('static void wuqin_menurefresh_registerMetadataRequests', 1)[0],
      'metadata request does not post a screenshot notification')
list_appear, menu_appear = SETTINGS_NAMES.split('static void wuqin_shellxsettingsnames_listAppear', 1)[1].split(
    'static void wuqin_shellxsettingsnames_menuAppear', 1)
check(list_appear.index('WuqinShellXSettingsNamesListAppear(self, cmd, animated);') <
      list_appear.index('NSSelectorFromString(@"reloadSpecifiers")'),
      'original list lifecycle runs before native specifier reload')
check('wuqin_shellxsettingsnames_read(&baseline)' in menu_appear and 'wuqin_shellxsettingsnames_read(' not in SETTINGS_NAMES.split(
      'static UITableViewCell *wuqin_shellxsettingsnames_cell', 1)[1].split('static BOOL', 1)[0],
      'order page reads on entry, not per cell')
check(all(f'WuqinShellXSettingsNamesAction{number}' in SETTINGS_NAMES for number in range(1, 5)) and
      'wuqin_shellxsettingsnames_actions()' in SETTINGS_NAMES and
      '[@"plugin_" stringByAppendingString:identifier]' in SETTINGS_NAMES and 'isEqual:row[@"id"]' in SETTINGS_NAMES,
      'metadata names map only by exact action identifiers 1..4')
check('wantSnapperAction%lu' in SETTINGS_NAMES and 'old[@"anchor"]' in SETTINGS_NAMES and
      'WuqinShellXSettingsNamesSave(self, cmd);' in SETTINGS_NAMES and 'st_mtime' not in SETTINGS_NAMES,
      'observe aliases at save, not by whole-file time')
check('NSSelectorFromString(@"pendingEditItemId")' in SETTINGS_NAMES and
      'MSHookMessageEx(cls, present,' in SETTINGS_NAMES and
      'MSHookMessageEx(UIViewController' not in SETTINGS_NAMES,
      'customization dialogs are matched by native selection on the menu class only')
dialog = SETTINGS_NAMES.split('static void wuqin_shellxsettingsnames_dialog(', 1)[1].split(
    'static void wuqin_shellxsettingsnames_applyMenuNames', 1)[0]
check('WuqinShellXSettingsNamesPageNamesKey' in dialog and 'names[rowID]' in dialog and
      'alert.message =' in dialog and 'field.text =' in dialog and
      all(s not in dialog for s in ('_read(', '_resolve(', 'saveConfig', 'setObject:', 'setItems:', 'mutableCopy')),
      'sheet and rename prompt reuse the page display map without reading or saving preferences')
check('pluginForId:' in MENU_REFRESH and 'target == WuqinMenuRefreshWindow' in MENU_REFRESH and
      'pluginInitBtnTapped:' in MENU_REFRESH and 'pluginActionBtnTapped:' in MENU_REFRESH,
      'both bars map on binding inside the rebuilding window')
check('snapshotConfirmsActionChange' in SETTINGS_NAMES and
      'wuqin_shellxsettingsnames_cancelChangedPageRetries(names)' in SETTINGS_NAMES,
      'any observed action 1..4 name change cancels delayed retries')
check('if (!wuqin_shellxsettingsnames_read(&names)) return;' in SETTINGS_NAMES,
      'invalid metadata completion preserves the bounded retry path')
check('retry >= 2' in SETTINGS_NAMES and 'delays[] = {0.8, 1.6}' in SETTINGS_NAMES,
      'metadata request retry is finite and bounded')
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
