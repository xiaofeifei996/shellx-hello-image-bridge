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
HEADER = (ROOT / 'Sources/WuqinShellXHelloBridgeMetadata.h').read_text()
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
    'Sources/WuqinShellXHelloBridgeMenuRefresh.m',
    'Sources/WuqinShellXHelloBridgeSettingsNames.m')),
    'one tweak compiles all five modules')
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
check('WuqinHelloActionIdentifier(identifier)' in SETTINGS_NAMES and
      'WuqinHelloRowIdentifier(item[@"id"])' in SETTINGS_NAMES and
      'SettingsNamesAction2' not in SETTINGS_NAMES,
      'one helper covers Hello actions 1 to 4 with no per-action branch')
check('wuqin_shellx_alias_preferred' not in SETTINGS_NAMES and
      'wuqin_shellx_alias_preferred' not in HEADER and
      'wuqin_shellx_alias_preferred' not in MENU_REFRESH and
      '> hello + 1.0' not in SETTINGS_NAMES,
      'file-modification recency rule is gone')
check('NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(' in SETTINGS_NAMES and
      'NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(' in HEADER,
      'per-action resolver is shared by both processes')
check('helloChanged' in SETTINGS_NAMES and 'initialChanged' in SETTINGS_NAMES and
      'actionChanged' in SETTINGS_NAMES and 'winner = @"hello"' in SETTINGS_NAMES and
      '@"initial": i ?: @""' in SETTINGS_NAMES and '@"action": a ?: @""' in SETTINGS_NAMES,
      'each action remembers its own Hello name, both menu aliases and winner')
check('wuqin_shellxsettingsnames_resolve(' in MENU_REFRESH and
      'wuqin_shellxsettingsnames_aliases(@"springboard-initial", &initialAliases)' in MENU_REFRESH and
      'wuqin_shellxsettingsnames_aliases(@"springboard-action", &actionAliases)' in MENU_REFRESH and
      'names, initialAliases, initialAvailable, actionAliases, actionAvailable,' in MENU_REFRESH,
      'SpringBoard reads both SHELLX menus and resolves shared names for both bars')
check('if (!rows) { *output = @{}; return YES; }' in SETTINGS_NAMES and
      "SHELLX's restore-defaults removes the whole menu key" in SETTINGS_NAMES,
      'missing menu key after restore-defaults is a valid empty alias configuration')
check('NSString *wuqin_shellxsettingsnames_sharedScope(void)' in SETTINGS_NAMES and
      'NSString *wuqin_shellxsettingsnames_sharedScope(void)' in HEADER and
      'static NSString * const WuqinShellXSettingsNamesSharedScope = @"action-menu"' in SETTINGS_NAMES and
      'wuqin_shellxsettingsnames_menuDisplay(NSDictionary *hello, id controller)' in SETTINGS_NAMES and
      'wuqin_shellxsettingsnames_isInitialMenuPage(controller)' in SETTINGS_NAMES and
      'wuqin_shellxsettingsnames_isActionMenuPage(controller)' in SETTINGS_NAMES and
      'for (NSString *legacy in @[@"prefs-menu", @"springboard-action"])' in SETTINGS_NAMES,
      'Preferences and SpringBoard share one action-menu state record with legacy migration')
check('NSDictionary *names = wuqin_shellxsettingsnames_displayForMenu(self);' in SETTINGS_NAMES and
      'static NSDictionary *wuqin_shellxsettingsnames_displayForMenu(id controller)' in SETTINGS_NAMES and
      '[lastAliases isEqualToDictionary:aliases]' in SETTINGS_NAMES and
      'wuqin_shellxsettingsnames_menuReloadSpecifiers(id self, SEL cmd)' in SETTINGS_NAMES and
      'MSHookMessageEx(cls, reload, (IMP)wuqin_shellxsettingsnames_menuReloadSpecifiers' in SETTINGS_NAMES,
      'SHELLX alias edits re-resolve on cell build and native menu reload without re-entering')
check('BOOL wuqin_shellxsettingsnames_aliases(NSString *scope' in SETTINGS_NAMES and
      'if (!initialAvailable && !actionAvailable && !record)' in SETTINGS_NAMES and
      'BOOL initialChanged = initialAvailable && record && !legacy &&' in SETTINGS_NAMES and
      'BOOL actionChanged = actionAvailable && record && !legacy &&' in SETTINGS_NAMES and
      'if (!rows) { *output = @{}; return YES; }' in SETTINGS_NAMES,
      'resolver preserves the last valid alias only when the plist is unreadable')
check('else if ([winner isEqualToString:@"action"]) shown = i.length ? i :' in SETTINGS_NAMES and
      'else if ([winner isEqualToString:@"initial"]) shown = a.length ? a :' in SETTINGS_NAMES,
      'restoring one menu falls back to the other menu alias before Hello name')
check('WuqinHelloActionIdentifier(candidate)' in MENU_REFRESH and
      'control.hidden = NO' in MENU_REFRESH and
      '.hidden = YES' not in MENU_REFRESH and
      '[bars[i] unsignedIntegerValue] != 1' not in MENU_REFRESH and
      'Both the initial bottom bar and the selected-area action menu stay' in MENU_REFRESH,
      'restore Hello actions in the initial bar and apply shared action-menu names to both bars')
check(SETTINGS_NAMES.count('com.wuqin.shellxhellobridge.namestate') == 1 and
      'CFPreferencesSetAppValue' in SETTINGS_NAMES and 'CFPreferencesCopyAppValue' in SETTINGS_NAMES and
      'writeToFile' not in SETTINGS_NAMES,
      'adapter state is kept only in its own preferences domain')
check('NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(' in SETTINGS_NAMES and
      'static NSString *wuqin_shellxsettingsnames_text(id value)' in SETTINGS_NAMES,
      'resolve normalizes empty values before deciding')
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
