#!/usr/bin/env python3
"""Run the real one-shot registration code with mock dependencies on macOS."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
if sys.platform != 'darwin':
    print('SKIP: startup Objective-C registration fixture requires macOS; no iOS result.')
    sys.exit(0)

with tempfile.TemporaryDirectory(prefix='wuqin-startup-') as directory:
    binary = Path(directory) / 'runtime'
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror',
                    '-I', str(ROOT / 'scripts/names-test-include'),
                    '-framework', 'Foundation', '-framework', 'CoreGraphics',
                    str(ROOT / 'scripts/test_startup_runtime.m'), '-o', str(binary)], check=True)
    for mode in ['immediate', 'deny-1', 'deny-2', 'deny-3', 'deny-4', 'deny-all',
                 'manager-reject', 'manager-missing', 'manager-nil', 'bad-collection',
                 'native-missing', 'launcher-missing', 'menu-missing', 'url-missing',
                 'preferences', 'preferences-command-missing', 'preferences-names-missing',
                 'preferences-both-missing', 'other-host', 'already-present',
                 'existing-denied', 'existing-foreign']:
        subprocess.run([str(binary), mode], check=True, timeout=20)
