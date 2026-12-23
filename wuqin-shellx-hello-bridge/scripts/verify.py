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
NAME = 'WuqinShellXHelloBridge'
PKG = 'com.wuqin.shellxhellobridge'

def require(ok, message):
    if not ok:
        raise ValueError(message)

def source():
    text = (ROOT / 'Sources' / (NAME + '.m')).read_text()
    require('for (int action = 1; action <= 4; action++)' in text, 'Action slots must remain 1..4')
    require('NSClassFromString(@"SHELLXPluginManager")' in text, 'Missing native manager')
    require('NSClassFromString(@"TBPJTG")' in text, 'Missing native Hello image class')
    require('NSClassFromString(@"JRCTXM")' in text and 'UEPXOD:' in text, 'Missing screenshot UI availability check')
    require('[plugin shouldRegister]' in text, 'Native registration decision must be respected')
    entry = text.split('__attribute__((constructor))', 1)[1]
    require(entry.count('dispatch_async(dispatch_get_main_queue(), ^{') == 1 and
            entry.count('wuqin_shellxhellobridge_registerAll();') == 1 and
            'dispatch_after(' not in entry, 'Expected a single main-queue startup job')
    require('dispatch_after(' in text.split('@implementation', 1)[0], 'Missing screenshot handoff')
    require(text.count('notify_post(') == 1, 'Launcher must post exactly once per accepted tap')
    require('cn.zqbb.hello.keyboard.ai.screenshot.notif' in text, 'Wrong Hello notification')
    require('[plugin processImage:' not in text, 'Bridge must not submit images itself')
    require('internal_doActionBarAction:' not in text, 'Launcher must not reuse an image-action selector')
    require('com.axs.shellxhellolauncher.open' in text, 'Legacy launcher ID must remain for deduplication')
    router = (ROOT / 'Sources' / (NAME + 'URLRouting.m')).read_text()
    require('MSHookMessageEx' in router and 'method_copyReturnType' in router, 'URL hook must check ABI')
    settings = (ROOT / 'Sources' / (NAME + 'SettingsCommands.m')).read_text()
    require('showURLSchemes' in settings and 'SSAreaSettingsController' in settings,
            'Missing native ScreenshotShellPrefs menu hook')
    require('NSBundleDidLoadNotification' in settings,
            'Delayed-loaded preference bundle must be observed')
    require('prefs://root=shellx_hello' in settings and '点击直接复制对应URL指令。' in settings,
            'Missing Hello URL action-sheet entry')
    require('static void wuqin_shellxhellobridge_addAction' in settings and
            'static void wuqin_shellxhellobridge_showURLSchemes' in settings,
            'UIKit replacement methods must preserve void ABI')
    require('wuqin_shellxhellobridge_ownMethod(cls, selector)' in settings and
            'wuqin_shellxhellobridge_ownMethod(alertClass, selector)' in settings,
            'Only hook methods implemented on the target classes')
    require('method_getNumberOfArguments(method) != 2' in settings and
            'methodHasType(method, 1, ":")' in settings and
            'methodHasType(method, 0, "@")' in settings,
            'Check full Objective-C method ABI')
    require('UIAlertActionStyleCancel' in settings and 'OriginalAddAction(alert, command, helloAction)' in settings,
            'Hello action must be inserted before the native cancel action')
    registration = text.split('static void wuqin_shellxhellobridge_registerAll(void)', 1)[1]
    require(registration.index('wuqin_shellxhellobridge_installSettingsCommand()') <
            registration.index('isEqualToString:@"com.apple.springboard"') <
            registration.index('wuqin_shellxhellobridge_installURLRouting('),
            'Preferences must return before SpringBoard routing and plugin registration')
    require('Sources/' + NAME + 'SettingsCommands.m' in (ROOT / 'Makefile').read_text(),
            'Missing compiled Settings action-sheet adapter')
    filt = plistlib.loads((ROOT / (NAME + '.plist')).read_bytes())
    expected_bundles = ['com.apple.springboard', 'com.apple.Preferences']
    require(filt == {'Filter': {'Bundles': expected_bundles}}, 'Unexpected injection scope')
    workflow_path = ROOT.parent / '.github/workflows/wuqin-merged.yml'
    if not workflow_path.exists():
        workflow_path = ROOT / '.github/workflows/build.yml'
    workflow = workflow_path.read_text()
    require('sh build.sh roothide' in workflow, 'Missing RootHide build')
    control = (ROOT / 'control').read_text()
    require('Package: ' + PKG in control, 'Wrong package ID')
    require('Conflicts: com.axs.shellxhellobridge' in control and
            'com.axs.shellxhellolauncher' in control, 'Old packages must not coexist')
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
        require(algorithm is not None, 'Unsupported code hash type')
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
    require({x['cpu_subtype'] & 0xffffff for x in output} == {0, 2}, 'Expected both arm64 and arm64e slices')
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
    require('cn.zqbb.hello.keyboard.ai (= 6.8.0-8)' in fields.get('Depends', ''), 'Missing exact Hello dependency')
    base = 'Library/MobileSubstrate/DynamicLibraries/' + NAME
    require(set(files) == {base + '.dylib', base + '.plist'}, 'Unexpected payload files or layout')
    require(plistlib.loads(files[base + '.plist']) == {'Filter': {'Bundles': ['com.apple.springboard', 'com.apple.Preferences']}}, 'Wrong package injection filter')
    return {'file': path.name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'control': fields, 'files': sorted(files), 'macho': macho(files[base + '.dylib']), 'device_tested': False, 'signature_scope': 'CodeDirectory code-page hashes only; not CMS or iOS trust validation'}

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source-only', action='store_true')
    parser.add_argument('--packages', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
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
