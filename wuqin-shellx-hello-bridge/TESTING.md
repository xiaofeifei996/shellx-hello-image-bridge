# SHELLX × Hello 融合菜单

This hand-written project intentionally avoids importing a tweak-development skill template. It combines the prior native image-action bridge and experimental screenshot UI launcher in one RootHide tweak.

- Package ID: `com.wuqin.shellxhellobridge`
- Tweak identifier: `com.wuqin.shellxhellobridge`
- One dynamic library; injection filters only SpringBoard and `com.apple.Preferences`.
- In Preferences, the adapter waits for the delayed ScreenshotShellPrefs bundle, then scopes its extension to the native `SSAreaSettingsController/showURLSchemes` call. It inserts the Hello row before SHELLX's cancel action and preserves the native copy-to-pasteboard behavior.
- Debian metadata requires `com.iosdump.shellx` and `cn.zqbb.hello.keyboard.ai` without version constraints. Runtime interfaces were based on SHELLX 11.3 and Hello 6.8.0-8; the local Hello 6.8.0-12 adapter adds explicit class/selector candidates only. This is not compatibility with arbitrary versions or a device acceptance result; see `HELLO-68012-COMPAT.md`. Verify the menu, native actions, and screenshot launcher on the installed versions.
- Hello action plugins remain native objects registered in `SHELLXPluginManager`; images remain processed by Hello.
- Launcher retains the prior logical ID `com.axs.shellxhellolauncher.open` to deduplicate against an older registration.
- Launcher sends one Darwin notification after an asynchronous 0ms main-queue handoff; notification delivery is not proof the UI appeared.
- Name refresh: Preferences requests a fixed, metadata-only Darwin wakeup on either target page. SpringBoard coalesces/rate-limits requests, invokes the ABI-checked native SHELLX sync on its main queue, then posts completion. Preferences rereads the snapshot on completion with a finite retry bound; it does not send a screenshot notification. Native domains are read-only. List refresh uses native `reloadSpecifiers`. Menu labels use per-scope/per-row anchors in a private defaults suite. Check `alias-follow` for save while an alert is open, stale metadata, app reactivation, mixed button order, action isolation, fallback, reset, and renaming again. The fixture shares a process, not a cross-process defaults test.
- `first-frame`: test the first returned cell and a prebuilt row before any window, did-appear call, request or scheduled job. On device, record opening both menus after saving 翻译 for 中英互译 then switching that slot to 高情商回话. Check the first live frame, re-entry and returning directly from Hello. The built-in 翻译 must stay unchanged. A system app-switcher snapshot and changes not yet written by Hello are separate from the live view. `bad-will-abi` checks fallback to did-appear if the optional hook cannot be installed.
- `alias-resubmit`: test the SHELLX 11.3 copy/replace/save sequence, including after alert dismissal. On device: set 中英互译 → 翻译, change that slot to 高情商回话 in Hello and then back (observe each change). Opening/cancelling rename, moving the item and editing the icon must not revive 翻译. Enter 翻译 again and confirm once; check the row, sheet, rename prefill and corresponding screenshot bar on reopening. Another Hello change must win again. Repeat in the other menu.
- On device: save a distinct alias for slot 4 in SHELLX, switch straight to Hello, change only slot 4, return to the same settings page, then open both screenshot bars. Confirm the new name, unchanged other actions, native tap behavior and persistence on reopening. Also test a second different alias, clearing it and changing the Hello value back. On upgrade, visit the menu before the first Hello edit so an existing alias has an observed baseline.
- Debian metadata declares that installation replaces/conflicts with the two former packages. Package-manager behavior can remove the existing Axs packages. Installing this unified package is a separate user/device action and has not been performed.

## Build

Use a compatible RootHide Theos installation and iPhoneOS 16.5 SDK:

```sh
THEOS=/path/to/roothide-theos sh build.sh roothide
```

The workflow pins the RootHide Theos revision and SDK source checkout. CI compiles only arm64e and requires a thin arm64e Mach-O dylib inside the deb, then performs offline package-structure and CodeDirectory code-page checks. These are not CMS/iOS trust or device-load validation.

## Size check (RootHide arm64e)

Release builds use `-Oz`, full LTO and `-dead_strip`. Keep the launcher's Objective-C registration and one initializer in the signed dylib. Check `macho[0].layout` in `evidence/package-verification.json`: compare the 16 KiB page-aligned segment sizes with build 52 (112 KiB, including a 64 KiB `__TEXT`, with 28,988 bytes of `__text`). Target: 96 KiB or less. A smaller file or instruction section alone does not mean a page was saved. This is a static mapping estimate, not RSS, private footprint or heap usage. Repeat the startup, menu, Preferences and URL checks on the device before acceptance.

## Local checks

```sh
python3 scripts/verify.py --source-only
python3 scripts/test_merge.py
python3 scripts/test_settings_command.py
python3 scripts/test_startup_runtime.py  # C everywhere; Objective-C fixture on macOS
python3 scripts/test_names_runtime.py  # macOS Foundation host fixture
python3 scripts/test_url_match.py
```

The source regression is static inspection, not Objective-C compilation or runtime/UI testing. Version 1.0.0-7 was the last delivered build before this revision. The Settings-list extension targets 1.0.0-8; a completed CI run and its artifact provide the build result, never this source statement. Neither source checks nor host fixtures establish Settings injection or device UI behavior.

## Single-pass startup regression

`python3 scripts/test_merge.py` checks the one main-queue dispatch and absence of startup timers or cross-attempt state. On macOS `python3 scripts/test_startup_runtime.py` compiles the real constructor, registration and screenshot requester with mock queues and dependencies. Its 132 fresh-process cases comprise the original 22 modes across `old`, `new`, `both` and `bad-old` interfaces (88); 17 negative class/ABI/pairing profiles; 21 request cases; and six old-only/new-only existing-object provenance cases. Native fakes are unrelated sibling classes. Tests enforce explicit old-first selection, structural fallback only, no alternate-class retry after authorization denial, retention of either supported existing class, and strict paired screenshot probes. Request cases exercise the real tap/request paths, 0ms handoff, Pending coalescing, exactly one original notification per accepted request and no private screenshot-method invocation. Non-macOS hosts explicitly skip all 132 cases.

Each supported host must submit only one startup job, including when authorization, a manager, a class or a module is unavailable. Other hosts submit none. Verify independent slots, existing authorized/unauthorized/foreign same-ID objects, no screenshot request during startup, and untouched built-in `translate`. Existing valid native instances must be retained without reconstruction or duplicate registration. Stubbed module results here do not validate the modules themselves.

The actual SettingsNames/MenuRefresh adapters additionally have `names-readiness` and `menu-readiness` modes in the names host fixture. They simulate a rejected save/button hook and failed notification registration, verify late lookup/button installation, keep the bundle observer until all required parts succeed, then ensure completed hooks are not stacked. Optional earlier-display/presentation hooks keep their original fallback rules. All Objective-C modes require macOS; a Linux C pass is not a substitute for running them, compiling iOS binaries, or measuring device UI/power. CI output is saved as `evidence/host-startup-runtime.txt`; changing the workflow locally does not execute CI.

Manual startup checks: start a fresh host process with all dependencies available and verify each image slot, launcher and hook. With a temporarily missing/unauthorized slot, confirm the other slots work and the bridge does not fill in the missing slot after a delay. A subsequent fresh process should check it normally. Check delayed Preferences bundle loading separately, plus both bars, aliases, custom icons, built-in translation, URL forwarding, and native image processing. Do not bypass authorization or automatically install, respring or change device settings.

## Settings host regression scope

`python3 scripts/test_settings_runtime.py` requires macOS. It compiles the unchanged production Settings adapter against Foundation and a small mock UIKit/Substrate implementation, then exercises nine isolated process modes: native-list ordering/copy confirmation, duplicate registration/entry refusal, unrelated menus and exception-scope restoration, non-Preferences host refusal, delayed class and method loading, and incompatible method ABI refusal. Failed fixture assertions return nonzero. This is a Foundation/Objective-C host test, not a real UIKit, Substrate-injector or device UI test. CI saves its output in `evidence/host-settings-runtime.txt`.

## Screenshot-menu text icon checks

- `icon-follow` exercises the actual binding and bitmap path with mock UIKit and macOS CoreGraphics, including mixed row order, separate overrides, missing and duplicate rows, nonmatching raster art, real symbol flags, and a missing replacement. Neither new hooks nor a new notification are needed.
- The 16×16 alpha grid uses the central 10×6 of four reference masks. In the offline 2×/3× render set (12–48 pt), text masks had L1 error below 220, other sampled art above 4200. Allow up to 720 for resampling, with at most 96 alpha units outside the reference region. This is not OCR or a guarantee for unknown artwork.
- Device check still required: switch one slot from a text-fallback action to proofreading and directly back; expect `sparkles` → native lasso → `sparkles`. Check both bars, set a file and an SF override independently, then clear each. Ensure button titles, taps, unrelated items and the original icon files are unchanged by the replacement.

## Name refresh host regression scope

- `dialog-follow` simulates SHELLX 11.3 selecting a row (`pendingEditItemId`), presenting `自定义` and then `重命名`. It tests retired aliases, same-text rows, all four IDs, both menus, unrelated dialogs, and cancellation without editing the row. `bad-dialog-abi` and `bad-item-abi` check optional hook fallback.
- Device check: set a Hello action to A, save B in SHELLX, then change Hello to C. Reopen the menu: row, `当前: C`, and initial rename field must agree. Cancel and reopen; save D and verify D on the same page. Repeat for the other menu, including a reordered row, and confirm icons, switches and other plugins are unchanged.

`python3 scripts/test_names_runtime.py` requires macOS and compiles the actual SettingsNames and MenuRefresh production sources against Foundation with mock UIKit, Substrate, and Darwin notify. It uses a deterministic bounded scheduler and temporary snapshot files to cover name mapping, aliases, invalid-read last-good retention, Settings request/completion, SpringBoard main-thread/ABI/coalescing/rate-limit guards, and preservation of the original menu rebuild. It is a host fixture, not an iOS runtime or device UI test. CI saves output to `evidence/host-settings-names-runtime.txt`.

## URL regression scope

`python3 scripts/test_url_match.py` compiles the production C matcher and runs exact-match, mutation and negative cases on the host.
`python3 scripts/test_url_runtime.py` requires macOS: it compiles the actual production adapter with Foundation and a mock `MSHookMessageEx`. It exercises BOOL/void ABIs, invalid-signature refusal, once-only installation, missing-class retry, matching URL consumption and original argument/return forwarding. It does not exercise the actual Substrate injector or SpringBoard/Hello runtime.

Manual device checks remain unperformed. For Settings names, change an action name in Hello and open each SHELLX plugin-list/menu-order page; verify the new default name, including after scrolling, while `取字`, `翻译`, selection and row order remain unchanged. If a page is already open, leave and reenter it; an open page is refreshed by the bounded request/completion flow, but this has not yet been exercised in real UIKit. Check that the screenshot menu remains independent. For URLs, open `prefs://root=shellx_hello` from the chosen caller once, observe Hello selection/toolbar, and check that native `shellx_freeze/full/area` still work. No notification, install, Frida, unlock, respring or reboot is part of offline tests. Do not automatically retry a missing UI.
