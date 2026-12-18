# Wuqin SHELLX × Hello image bridge + launcher

This hand-written project intentionally avoids importing a tweak-development skill template. It combines the prior native image-action bridge and experimental screenshot UI launcher in one RootHide tweak.

- Package ID: `com.wuqin.shellxhellobridge`
- Tweak identifier: `com.wuqin.shellxhellobridge`
- One dynamic library, one SpringBoard-only injection filter.
- SHELLX 11.3 and Hello 6.8.0-8 are pinned in Debian dependencies.
- Hello action plugins remain native objects registered in `SHELLXPluginManager`; images remain processed by Hello.
- Launcher retains the prior logical ID `com.axs.shellxhellolauncher.open` to deduplicate against an older registration.
- Launcher sends one Darwin notification after an asynchronous 0ms main-queue handoff; notification delivery is not proof the UI appeared.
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
```

The source regression is static inspection, not Objective-C compilation or runtime/UI testing. This repository has not yet produced a package.
