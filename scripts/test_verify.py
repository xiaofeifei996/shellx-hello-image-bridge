#!/usr/bin/env python3
"""Synthetic regression: integrity validation is not a CS_ADHOC/trust verdict."""
import hashlib
import importlib.util
from pathlib import Path
import struct
spec = importlib.util.spec_from_file_location('verify', Path(__file__).with_name('verify.py'))
v = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v)

def fixture(flags=0, hash_size=32):
    code = b'code-page-fixture' * 16
    ident = b'fixture\0'
    hash_offset = 88 + len(ident)
    length = hash_offset + 32
    cd = struct.pack('>9I4BI', 0xfade0c02, length, 0x20400, flags, hash_offset,
                     88, 0, 1, len(code), hash_size, 2, 0, 12, 0)
    cd += bytes(88 - len(cd)) + ident + hashlib.sha256(code).digest()
    sig = struct.pack('>5I', 0xfade0cc0, 20 + len(cd), 1, 0, 20) + cd
    return code + sig, len(code), len(sig)

def rejects(data, off, size, message):
    try:
        v.signature(data, off, size)
    except (ValueError, struct.error):
        return
    raise AssertionError(message)

for flags in (0, 2):
    data, off, size = fixture(flags)
    result = v.signature(data, off, size)
    assert result[0]['flags'] == flags and result[0]['code_pages_verified'] == 1
    corrupt = bytearray(data); corrupt[0] ^= 1
    rejects(bytes(corrupt), off, size, 'Corrupt code page accepted')
data, off, size = fixture(hash_size=0)
rejects(data, off, size, 'Zero-size digest accepted')
data, off, size = fixture()
rejects(data[:-1], off, size, 'Truncated signature accepted')
print('PASS signature regression: 6 cases (flags=0/2 valid; corruption, zero hash and truncation rejected)')
