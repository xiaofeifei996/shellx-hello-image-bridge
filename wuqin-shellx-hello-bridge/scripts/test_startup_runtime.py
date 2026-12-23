#!/usr/bin/env python3
"""Run real startup/request code with old/new Hello metadata fakes on macOS.

Every case gets a fresh process; non-Darwin hosts explicitly skip Foundation.
No device, private screenshot implementation, or production source is modified.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
# Preserve all original 22 cases, including unsupported hosts and dependencies.
MODES = (
    'immediate', 'deny-1', 'deny-2', 'deny-3', 'deny-4', 'deny-all',
    'manager-reject', 'manager-missing', 'manager-nil', 'bad-collection',
    'native-missing', 'launcher-missing', 'menu-missing', 'url-missing',
    'preferences', 'preferences-command-missing', 'preferences-names-missing',
    'preferences-both-missing', 'other-host', 'already-present',
    'existing-denied', 'existing-foreign',
)
PROFILES = ('old', 'new', 'both', 'bad-old')
NEGATIVE_PROFILES = (
    'native-bad-new', 'native-none', 'native-both-bad',
    *(f'launcher-{version}-{fault}' for version in ('old', 'new')
      for fault in ('return', 'argument', 'arity-short', 'arity-extra', 'instance', 'crossed')),
    'launcher-crossed', 'launcher-none',
)
EXISTING_MODES = ('already-present', 'existing-denied', 'existing-foreign')


def runtime_cases():
    """132 independent cases; tuples are argv[1:] for the shared real-code fixture."""
    for profile in PROFILES:
        for mode in MODES:
            yield mode, profile
    for profile in NEGATIVE_PROFILES:
        yield 'immediate', profile
    # Both versions alone and bad ABI/class combinations exercise actual request
    # or launcher-tap entry points, including reject-without-notify behavior.
    for profile in (*PROFILES, *NEGATIVE_PROFILES):
        yield 'request', profile
    # The default both profile mixes sibling instances. Also test collections
    # containing only old or only new objects, despite old-first factory choice.
    for provenance in ('old', 'new'):
        for mode in EXISTING_MODES:
            yield mode, 'both', provenance


def main():
    if sys.platform != 'darwin':
        print('SKIP: startup/request Objective-C fixture requires macOS Foundation; '
              '132 cases not executed; no iOS/UI result.')
        return
    with tempfile.TemporaryDirectory(prefix='wuqin-startup-') as directory:
        binary = Path(directory) / 'runtime'
        subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT / 'scripts/names-test-include'),
                        '-framework', 'Foundation', '-framework', 'CoreGraphics',
                        str(ROOT / 'scripts/test_startup_runtime.m'), '-o', str(binary)], check=True)
        cases = tuple(runtime_cases())
        for case in cases:
            subprocess.run([str(binary), *case], check=True, timeout=20)
        print(f'PASS: {len(cases)} host startup/request cases (mock dependencies; not iOS/UI).')


if __name__ == '__main__':
    main()
