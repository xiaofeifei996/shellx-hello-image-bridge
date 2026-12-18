#!/usr/bin/env python3
"""Compile and execute production URL routing with host Foundation + mock hooks.
macOS only; this is not SpringBoard, Substrate or Hello UI validation.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
if sys.platform != 'darwin':
    raise SystemExit('This native Foundation fixture requires macOS; no iOS result was produced.')
with tempfile.TemporaryDirectory(prefix='wuqin-url-runtime-') as td:
    stage = Path(td)
    (stage / 'substrate.h').write_text('#import <objc/runtime.h>\n'
        'void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original);\n')
    executable = stage / 'url-runtime'
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-Wall', '-Wextra', '-Werror',
                    '-I', str(stage), '-framework', 'Foundation',
                    str(ROOT / 'Sources/WuqinShellXHelloBridgeURLRouting.m'),
                    str(ROOT / 'scripts/test_url_runtime.m'), '-o', str(executable)], check=True)
    for mode in ['bool', 'void', 'mixed', 'invalid-return', 'invalid-url',
                 'invalid-arity', 'invalid-flag']:
        subprocess.run([str(executable), mode], check=True)
