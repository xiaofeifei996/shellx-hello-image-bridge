#!/usr/bin/env python3
"""Actual-source macOS Foundation fixture; no UIKit, Darwin notify or device IO.

Each mode has a fresh Objective-C runtime. All dispatch callbacks used by the
included adapters are driven by a bounded virtual clock, not wall-clock sleeps.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
INCLUDE = ROOT / "scripts/names-test-include"
MODES = (
    "snapshot", "preferences", "springboard", "other", "off-main", "alias-follow",
    "alias-resubmit", "dialog-follow", "icon-follow", "bad-dialog-abi", "bad-item-abi",
    "first-frame", "bad-will-abi", "bad-list-abi", "bad-menu-abi", "bad-manager-shared-abi",
    "bad-manager-sync-abi", "nil-manager", "throw-manager", "late-class",
    "names-readiness", "menu-readiness",
)

if sys.platform != "darwin":
    raise SystemExit(
        "SKIP: names host Foundation/Objective-C runtime fixture requires macOS; "
        "no macOS or iOS runtime result was produced."
    )

for relative in (
    "Sources/WuqinShellXHelloBridgeSettingsNames.m",
    "Sources/WuqinShellXHelloBridgeMenuRefresh.m",
    "Sources/WuqinShellXHelloBridgeMetadata.h",
    "scripts/test_names_runtime.m",
    "scripts/names-test-include/UIKit/UIKit.h",
    "scripts/names-test-include/substrate.h",
    "scripts/names-test-include/notify.h",
    "scripts/names-test-include/roothide.h",
):
    if not (ROOT / relative).is_file():
        raise SystemExit(f"required test input is missing: {relative}")

with tempfile.TemporaryDirectory(prefix="wuqin-names-runtime-") as temp_dir:
    executable = Path(temp_dir) / "names-runtime"
    subprocess.run(
        [
            "xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-fblocks",
            "-Wall", "-Wextra", "-Werror", "-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1",
            "-I", str(INCLUDE), "-framework", "Foundation", "-framework", "CoreGraphics",
            str(ROOT / "scripts/test_names_runtime.m"), "-o", str(executable),
        ], cwd=ROOT, check=True,
    )
    for mode in MODES:
        subprocess.run([str(executable), mode], cwd=ROOT, check=True, timeout=30)

print(f"PASS names host runtime fixture ({len(MODES)} isolated process modes; "
      "mock UIKit/Substrate/notify, not iOS integration)")
