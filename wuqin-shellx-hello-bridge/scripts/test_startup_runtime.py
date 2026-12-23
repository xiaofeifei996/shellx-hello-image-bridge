#!/usr/bin/env python3
"""Execute production C scheduling everywhere and real registration on macOS.
No sleep, network, iOS injection or device/UI/power measurement.
"""
from pathlib import Path
import os
import shlex
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='wuqin-startup-') as directory:
    output = Path(directory)
    cc = shlex.split(os.environ.get('CC', 'cc'))
    subprocess.run([*cc, '-std=c11', '-Wall', '-Wextra', '-Werror',
                    str(ROOT / 'scripts/test_startup_scheduler.c'), '-o', str(output / 'scheduler')], check=True)
    subprocess.run([str(output / 'scheduler')], check=True, timeout=20)
    if sys.platform != 'darwin':
        print('SKIP: startup Objective-C registration fixture requires macOS; C result above is not an Objective-C/iOS result.')
    else:
        subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT / 'scripts/names-test-include'),
                        '-framework', 'Foundation', '-framework', 'CoreGraphics',
                        str(ROOT / 'scripts/test_startup_runtime.m'), '-o', str(output / 'runtime')], check=True)
        for mode in ['immediate', 'partial-auth', 'partial-reject', 'never-auth',
                     'native-late', 'manager-missing', 'launcher-late', 'menu-late',
                     'url-late', 'preferences', 'preferences-partial',
                     'preferences-missing', 'bad-collection', 'other-host', 'already-present',
                     'existing-auth-late', 'existing-never-auth', 'existing-foreign']:
            subprocess.run([str(output / 'runtime'), mode], check=True, timeout=20)
