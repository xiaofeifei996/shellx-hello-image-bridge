#!/usr/bin/env python3
"""Execute the production C matcher on the host. Not an iOS/UI test."""
import ctypes
import os
from pathlib import Path
import random
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HEADER = ROOT / 'Sources/WuqinShellXHelloBridgeURLMatch.h'
passed = 0
with tempfile.TemporaryDirectory(prefix='wuqin-url-match-') as td:
    source = Path(td) / 'probe.c'
    library = Path(td) / ('probe.dylib' if sys.platform == 'darwin' else 'probe.so')
    source.write_text('#include "' + str(HEADER) + '"\n'
                      'int probe(const char *s, size_t n) { return wuqin_shellxhellobridge_matchesURLString(s, n); }\n')
    mode = '-dynamiclib' if sys.platform == 'darwin' else '-shared'
    subprocess.run([os.environ.get('CC', 'cc'), '-std=c11', '-Wall', '-Wextra',
                    '-Werror', '-fPIC', mode, str(source), '-o', str(library)], check=True)
    probe = ctypes.CDLL(str(library)).probe
    probe.argtypes, probe.restype = [ctypes.c_char_p, ctypes.c_size_t], ctypes.c_int

    def check(value, expected):
        global passed
        payload = None if value is None else value.encode('utf-8')
        actual = bool(probe(payload, 0 if payload is None else len(payload)))
        assert actual == expected, (value, actual, expected)
        assert actual == expected, (value, actual, expected)
        passed += 1

    accepted = ['prefs://root=shellx_hello', 'prefs:root=shellx_hello',
                'PREFS://root=shellx_hello', 'pReFs:root=shellx_hello']
    for value in accepted:
        check(value, True)
    rejected = [None, '', 'p', 'prefs:', 'prefs:/', 'prefs://',
                'prefs:///root=shellx_hello', 'prefs://root=shellx_freeze',
                'prefs://root=shellx_full', 'prefs://root=shellx_area',
                'prefs://root=General', 'prefs://root=shellx_hello2',
                'prefs://root=shellx_hello/child', 'prefs://root=shellx_hello?x=1',
                'prefs://root=shellx_hello&path=x', 'prefs://root=shellx_hello#x',
                'prefs://root=shellx_hello&root=shellx_freeze',
                'prefs://root=shellx_freeze&root=shellx_hello',
                'prefs://ROOT=shellx_hello', 'prefs://root=SHELLX_HELLO',
                'prefs://root=shellx_%68ello', 'prefs://root=shellx_hello\x00junk', 'prefs://root=shellx_hello\x00',
                'prefs://root=shellx_hello%00',
                'prefs://root=shellx_hello%20', 'prefs://root=shellx_hello\n',
                'prefs://root=shellx_hello ', ' prefs://root=shellx_hello',
                'app-prefs://root=shellx_hello', 'https://root=shellx_hello',
                'https://example.org/prefs://root=shellx_hello',
                'prefs://user@root=shellx_hello', 'prefs://root=shellx_hello:80',
                'prefs://?root=shellx_hello', 'prefs://root=shellx_hello/你好']
    for value in rejected:
        check(value, False)
    reference = re.compile(r'(?i:prefs):(?://)?root=shellx_hello', re.ASCII)
    canonical = accepted[0]
    for length in range(len(canonical)):
        check(canonical[:length], False)
    # Exhaustively change each character to every printable ASCII character.
    for i in range(len(canonical)):
        for code in range(32, 127):
            candidate = canonical[:i] + chr(code) + canonical[i + 1:]
            check(candidate, reference.fullmatch(candidate) is not None)
    rng = random.Random(20261219)
    for _ in range(400):
        candidate = ''.join(chr(rng.randrange(1, 128)) for _ in range(rng.randrange(80)))
        check(candidate, reference.fullmatch(candidate) is not None)
print(f'PASS production URL C matcher: {passed} host assertions; not Objective-C/iOS/UI validation')
