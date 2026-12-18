#!/usr/bin/env python3
"""Dependency-free structural audit. Code-page hashes are not an iOS trust verdict."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import plistlib
import struct
import tarfile

ROOT = Path(__file__).resolve().parents[1]
NAME = 'AxsShellXHelloLauncher'
PKG = 'com.axs.shellxhellolauncher'

def require(ok, message):
    if not ok:
        raise ValueError(message)

def source():
    text = (ROOT / 'Sources' / (NAME + '.m')).read_text()
    require(text.count('notify_post(') == 1, 'Must have one send site only')
    require('notify_post("cn.zqbb.hello.keyboard.ai.screenshot.notif")' in text, 'Wrong native request')
    require('- (BOOL)removeSnapAfterProcessing { return YES; }' in text, 'Must use native teardown')
    require('- (void)bottomPluginActionTapped { axs_shellxhellolauncher_request(); }' in text, 'Wrong action entry')
    require('- (void)processImage:' not in text and '- (void)internal_doActionBarAction:' not in text, 'Wrong dispatcher priority')
    require('method_setImplementation' not in text and 'MSHook' not in text and 'dlopen' not in text, 'No runtime hooks/load forcing')
    require('AxsShellXHelloLauncherPending || now - AxsShellXHelloLauncherLastTap < 0.0' in text, 'Missing zero-time debounce')
    require('dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.0 * NSEC_PER_SEC)),\n                   dispatch_get_main_queue(), ^{' in text, 'Expected 0ms asynchronous main-queue handoff')
    require('0.15 * NSEC_PER_SEC' not in text and '0.35 * NSEC_PER_SEC' not in text, 'Unexpected fixed handoff wait')
    initializer = text.split('__attribute__((constructor))',1)[1]
    require('request(' not in initializer and 'notify_post' not in initializer, 'No startup sends')
    require('[manager registerPlugin:plugin]' in text and 'contains([manager plugins])' in text, 'Must confirm registration')
    require('@protocol Snapper3Plugin' not in text, 'Do not override third-party protocol')
    require(plistlib.loads((ROOT / (NAME+'.plist')).read_bytes()) == {'Filter': {'Bundles': ['com.apple.springboard']}}, 'Wrong injection scope')
    require('THEOS_PACKAGE_SCHEME = roothide' in (ROOT/'Makefile').read_text(), 'Wrong package scheme')
    require(not (ROOT/'layout/DEBIAN/postinst').exists(), 'Must not auto reload')
    print('PASS source structure (not compilation or device validation)')

def ar_members(data):
    require(data[:8] == b'!<arch>\n', 'Invalid ar magic')
    pos, out = 8, {}
    while pos < len(data):
        head = data[pos:pos + 60]
        require(len(head) == 60 and head[58:60] == b'`\n', 'Invalid ar header')
        size = int(head[48:58])
        name = head[:16].decode().strip().rstrip('/')
        body = data[pos + 60:pos + 60 + size]
        require(len(body) == size, 'Truncated ar member')
        out[name] = body
        pos += 60 + size + (size & 1)
    require(out.get('debian-binary') == b'2.0\n', 'Invalid Debian package version')
    return out

def untar(data):
    out = {}
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:*') as tf:
        for item in tf:
            name = item.name.removeprefix('./')
            require(not name.startswith('/') and '..' not in Path(name).parts, 'Unsafe archive path')
            if item.isfile():
                out[name] = tf.extractfile(item).read()
    return out

def signature(data, offset, size):
    blob = data[offset:offset + size]
    require(len(blob) == size, 'Truncated code signature')
    magic, length, count = struct.unpack_from('>III', blob)
    require(magic == 0xfade0cc0 and length <= size, 'Invalid signature superblob')
    results = []
    for idx in range(count):
        slot, off = struct.unpack_from('>II', blob, 12 + 8 * idx)
        if struct.unpack_from('>I', blob, off)[0] != 0xfade0c02:
            continue
        cd = blob[off:]
        _, cdlen, version, flags, hashes, ident, special, slots, limit, hsize, htype, platform, exp, spare = struct.unpack_from('>9I4BI', cd)
        cd = cd[:cdlen]
        require(exp < 32 and limit <= offset and len(cd) == cdlen, 'Invalid CodeDirectory bounds')
        algorithm = {1: 'sha1', 2: 'sha256', 3: 'sha256', 4: 'sha384'}.get(htype)
        # macOS ldid emits flags=0 (also seen in the loaded 5.2.0-1 bridge).
        # Report the flags, but do not confuse CS_ADHOC with page integrity or trust.
        require(htype == 2 and hsize == 32, 'Expected full SHA-256 code hashes')
        require(hashes >= 44 + special * hsize and hashes + slots * hsize <= cdlen, 'Invalid code hash table bounds')
        pagesize = (1 << exp) if exp else limit
        require(pagesize > 0 and slots == (limit + pagesize - 1) // pagesize, 'Invalid code slot count')
        for page in range(slots):
            raw = data[page * pagesize:min((page + 1) * pagesize, limit)]
            expected = cd[hashes + page * hsize:hashes + (page + 1) * hsize]
            require(hashlib.new(algorithm, raw).digest()[:hsize] == expected, 'Code page hash mismatch')
        results.append({'slot': slot, 'flags': flags, 'code_pages_verified': slots, 'hash': algorithm})
    require(results, 'No CodeDirectory found')
    return results

def macho(data):
    magic = struct.unpack_from('>I', data)[0]
    if magic in (0xcafebabe, 0xcafebabf):
        count = struct.unpack_from('>I', data, 4)[0]
        require(0 < count < 10, 'Invalid fat slice count')
        slices = []
        for i in range(count):
            if magic == 0xcafebabe:
                cpu, sub, off, size, align = struct.unpack_from('>IIIII', data, 8 + i * 20)
            else:
                cpu, sub, off, size, align, reserved = struct.unpack_from('>IIQQII', data, 8 + i * 32)
            require(off + size <= len(data), 'Truncated fat slice')
            slices.append(data[off:off + size])
    else:
        slices = [data]
    output = []
    for thin in slices:
        header = struct.unpack_from('<8I', thin)
        m, cpu, sub, kind, ncmds, cmdsize, flags, reserved = header
        require(m == 0xfeedfacf and cpu == 0x100000c and kind == 6, 'Expected arm64 dylib')
        pos, ident, loads, sig = 32, None, [], None
        for _ in range(ncmds):
            cmd, size = struct.unpack_from('<II', thin, pos)
            require(size >= 8 and pos + size <= 32 + cmdsize <= len(thin), 'Invalid load command')
            if cmd in (0xd, 0xc, 0x80000018, 0x8000001f):
                stringoff = struct.unpack_from('<I', thin, pos + 8)[0]
                value = thin[pos + stringoff:pos + size].split(b'\0', 1)[0].decode()
                if cmd == 0xd:
                    ident = value
                else:
                    loads.append(value)
            if cmd == 0x1d:
                sig = struct.unpack_from('<II', thin, pos + 8)
            pos += size
        require(ident and ident.startswith('@loader_path/.jbroot/'), 'Missing RootHide install name')
        require(not any('/var/jb/' in x for x in loads), 'Rootless load path in RootHide package')
        require(sig is not None, 'Unsigned dylib')
        output.append({'cpu_subtype': sub, 'install_name': ident, 'loads': loads, 'signatures': signature(thin, *sig)})
    expected = globals().get('EXPECTED_CPU_SUBTYPES', {0, 2})
    require(len(output) == len(expected) and {x['cpu_subtype'] & 0xffffff for x in output} == expected, 'Unexpected Mach-O slices')
    return output

def package(path):
    data = path.read_bytes()
    ar = ar_members(data)
    controls = [v for k, v in ar.items() if k.startswith('control.tar')]
    bodies = [v for k, v in ar.items() if k.startswith('data.tar')]
    require(len(controls) == len(bodies) == 1, 'Missing package tar members')
    ctl, files = untar(controls[0]), untar(bodies[0])
    fields = dict(line.split(': ', 1) for line in ctl['control'].decode().splitlines() if ': ' in line)
    require(fields.get('Package') == PKG and fields.get('Architecture') == 'iphoneos-arm64e', 'Wrong identity or package architecture')
    require(fields.get('Version') == '0.1.5', 'Wrong trial package version')
    require('cn.zqbb.hello.keyboard.ai (= 6.8.0-8)' in fields.get('Depends', ''), 'Missing exact Hello dependency')
    require(set(ctl) == {'control'}, 'Unexpected maintainer scripts/control files')
    base = 'Library/MobileSubstrate/DynamicLibraries/' + NAME
    require(set(files) == {base + '.dylib', base + '.plist'}, 'Unexpected payload files or layout')
    require(plistlib.loads(files[base + '.plist']) == {'Filter': {'Bundles': ['com.apple.springboard']}}, 'Wrong package injection filter')
    return {'file': path.name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'control': fields, 'files': sorted(files), 'macho': macho(files[base + '.dylib']), 'device_tested': False, 'signature_scope': 'CodeDirectory code-page hashes only; not CMS or iOS trust validation'}

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source-only', action='store_true')
    parser.add_argument('--packages', type=Path)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--slices', choices=['arm64', 'dual'], default='dual')
    args = parser.parse_args()
    EXPECTED_CPU_SUBTYPES = {0} if args.slices == 'arm64' else {0, 2}
    source()
    if not args.source_only:
        require(args.packages is not None, 'Specify --source-only or --packages')
        paths = sorted(args.packages.glob('*.deb'))
        require(paths, 'No deb files')
        result = [package(p) for p in paths]
        text = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
        if args.output:
            args.output.write_text(text)
        print(text)
