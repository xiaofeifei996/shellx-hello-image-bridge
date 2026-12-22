# SHELLX × Hello 融合菜单

This hand-written project intentionally avoids importing a tweak-development skill template. It combines the prior native image-action bridge and experimental screenshot UI launcher in one RootHide tweak.

- Package ID: `com.wuqin.shellxhellobridge`
- Tweak identifier: `com.wuqin.shellxhellobridge`
- One dynamic library; injection filters only SpringBoard and `com.apple.Preferences`.
- In Preferences, the adapter waits for the delayed ScreenshotShellPrefs bundle, then scopes its extension to the native `SSAreaSettingsController/showURLSchemes` call. It inserts the Hello row before SHELLX's cancel action and preserves the native copy-to-pasteboard behavior.
- SHELLX 11.3 and Hello 6.8.0-8 are pinned in Debian dependencies.
- Hello action plugins remain native objects registered in `SHELLXPluginManager`; images remain processed by Hello.
- Launcher retains the prior logical ID `com.axs.shellxhellolauncher.open` to deduplicate against an older registration.
- Launcher sends one Darwin notification after an asynchronous 0ms main-queue handoff; notification delivery is not proof the UI appeared.
- Name refresh: Preferences requests a fixed, metadata-only Darwin wakeup on either target page. SpringBoard coalesces/rate-limits requests, invokes the ABI-checked native SHELLX sync on its main queue, then posts completion. Preferences rereads the snapshot on completion with a finite retry bound; it does not send the screenshot notification or write settings. For each Hello action 1–4, the Preferences action-menu page and SpringBoard `actionStack` share one per-action state record (`action-menu`) so edits on either side stay consistent: Hello renaming that action selects its new Hello title; a later SHELLX alias edit selects that action's new alias. Other actions are unaffected. When SHELLX edits an alias on the Preferences action-menu page, the row is re-resolved immediately on native reload or cell rebuild, without leaving the page. SpringBoard reads aliases only from `AreaActionMenuConfig` for both the initial bottom bar and the action menu, so both bars show the same names as the Preferences action menu; it no longer synchronizes titles with `AreaInitialMenuConfig`. The four Hello image actions are restored and visible in the initial bottom bar (the 1.0.0-34 hiding is removed); they remain registered and the separate `Hello 截图` launcher is unchanged. No native setting or alias is written by the adapter.
- Debian metadata declares that installation replaces/conflicts with the two former packages. Package-manager behavior can remove the existing Axs packages. Installing this unified package is a separate user/device action and has not been performed.

## Build

Use a compatible RootHide Theos installation and iPhoneOS 16.5 SDK:

```sh
THEOS=/path/to/roothide-theos sh build.sh roothide
```

The workflow pins the RootHide Theos revision and SDK source checkout. CI builds arm64 + arm64e, then performs offline package-structure and CodeDirectory code-page checks. These are not CMS/iOS trust or device-load validation.

## Local checks

```sh
python3 scripts/verify.py --source-only
python3 scripts/test_merge.py
python3 scripts/test_settings_command.py
python3 scripts/test_names_runtime.py  # macOS Foundation host fixture
python3 scripts/test_url_match.py
```

The source regression is static inspection, not Objective-C compilation or runtime/UI testing. The alias policy is restored from the 1.0.0-15 baseline; this revision restores the four Hello actions in the initial bottom bar and shares action-menu names with it. It has not yet been compiled or built. A completed CI run and its artifact are required to establish the new build result. Neither source checks nor host fixtures establish Settings injection or device UI behavior.

## Settings host regression scope

`python3 scripts/test_settings_runtime.py` requires macOS. It compiles the unchanged production Settings adapter against Foundation and a small mock UIKit/Substrate implementation, then exercises nine isolated process modes: native-list ordering/copy confirmation, duplicate registration/entry refusal, unrelated menus and exception-scope restoration, non-Preferences host refusal, delayed class and method loading, and incompatible method ABI refusal. Failed fixture assertions return nonzero. This is a Foundation/Objective-C host test, not a real UIKit, Substrate-injector or device UI test. CI saves its output in `evidence/host-settings-runtime.txt`.

## Name refresh host regression scope

`python3 scripts/test_names_runtime.py` requires macOS and compiles the actual SettingsNames and MenuRefresh production sources against Foundation with mock UIKit, Substrate, and Darwin notify. It uses a deterministic bounded scheduler and temporary snapshot files to cover name mapping, aliases, invalid-read last-good retention, Settings request/completion, SpringBoard main-thread/ABI/coalescing/rate-limit guards, and preservation of the original menu rebuild. It is a host fixture, not an iOS runtime or device UI test. CI saves output to `evidence/host-settings-names-runtime.txt`.

## URL regression scope

`python3 scripts/test_url_match.py` compiles the production C matcher and runs exact-match, mutation and negative cases on the host.
`python3 scripts/test_url_runtime.py` requires macOS: it compiles the actual production adapter with Foundation and a mock `MSHookMessageEx`. It exercises BOOL/void ABIs, invalid-signature refusal, once-only installation, missing-class retry, matching URL consumption and original argument/return forwarding. It does not exercise the actual Substrate injector or SpringBoard/Hello runtime.

Manual device checks remain unperformed. In SpringBoard, verify the four Hello image actions are visible in both the initial bottom bar and the selected-area action menu, and that both show the same names as the Preferences action menu; unrelated initial controls and the separate `Hello 截图` launcher must remain. Rename each action 1–4 in Hello and confirm only that action follows Hello in both bars; then edit that action's SHELLX `AreaActionMenuConfig` alias and confirm both bars follow the SHELLX name (not `AreaInitialMenuConfig`). Rebuild the menu after each edit. On the Preferences action-menu page, edit one Hello alias and confirm the row updates in place without going back; reopen SpringBoard's action menu and confirm the initial and action bars show the same name. Confirm selection and row order remain unchanged. For URLs, open `prefs://root=shellx_hello` from the chosen caller once and check that native `shellx_freeze/full/area` still work. No notification, install, Frida, unlock, respring or reboot is part of offline tests. Do not automatically retry a missing UI.
