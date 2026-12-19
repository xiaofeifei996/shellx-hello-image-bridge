#!/usr/bin/env python3
"""Compile the unchanged Settings adapter against host Foundation and mock UIKit.

This is a macOS Objective-C runtime fixture, not an iOS, SpringBoard, UIKit,
or Substrate integration test.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Sources/WuqinShellXHelloBridgeSettingsCommands.m"
FIXTURE = ROOT / "scripts/test_settings_runtime.m"
INCLUDE = ROOT / "scripts/settings-test-include"
MODES = (
    "normal",
    "duplicate",
    "other",
    "springboard",
    "no-class",
    "missing-show",
    "wrong-show-return",
    "wrong-show-arity",
    "wrong-add-action",
)

if sys.platform != "darwin":
    raise SystemExit(
        "This host Foundation/Objective-C runtime fixture requires macOS; "
        "no macOS or iOS test result was produced."
    )

for path in (SOURCE, FIXTURE, INCLUDE / "UIKit/UIKit.h"):
    if not path.is_file():
        raise SystemExit(f"required test input is missing: {path.relative_to(ROOT)}")

with tempfile.TemporaryDirectory(prefix="wuqin-settings-runtime-") as temp_dir:
    stage = Path(temp_dir)
    (stage / "substrate.h").write_text(
        "#import <objc/runtime.h>\n"
        "void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original);\n",
        encoding="utf-8",
    )
    executable = stage / "settings-runtime"
    subprocess.run(
        [
            "xcrun", "clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
            "-I", str(INCLUDE), "-I", str(stage), "-framework", "Foundation",
            str(SOURCE), str(FIXTURE), "-o", str(executable),
        ],
        cwd=ROOT,
        check=True,
    )
    for mode in MODES:
        subprocess.run([str(executable), mode], cwd=ROOT, check=True)

print("PASS Settings host runtime fixture (9 isolated process modes)")
