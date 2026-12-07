"""Build a Feather-ready IPA: inject IGG.dylib into a decrypted Instagram IPA.

usage: python3 -I tools/build_ipa.py IN.ipa IGG.dylib OUT.ipa [--strip NAME ...]

IGG is loaded by the app and by its notification extension.

--strip NAME removes a previously injected tweak (case-insensitive name match): its load commands
in every binary, its files in the app and PlugIns, its alternate icons and its URL schemes.
Instagram's alternate app icons are replaced with IGG's own from icons/ (tools/make_icons.py).
The output is unsigned; Feather signs it.
"""
import argparse
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile

MH_MAGIC_64 = 0xFEEDFACF
LOAD_DYLIB_CMDS = {0xC, 0x80000018, 0x8000001F, 0x80000023}  # LOAD, WEAK, REEXPORT, LAZY
LC_SEGMENT_64 = 0x19
INJECT_PATH = '@rpath/IGG.dylib'  # Instagram's rpath includes @executable_path/Frameworks
ICONS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'icons')
ICON_SUFFIXES = ('@2x', '@3x', '-iPad@2x', '-iPadPro@2x')  # same layout as Instagram's own alternates


def dylib_name(data, off, cmdsize):
    name_off = struct.unpack_from('<I', data, off + 8)[0]
    raw = data[off + name_off:off + cmdsize]
    return raw.split(b'\0', 1)[0].decode()


def patch_macho(path, strip, inject):
    """Remove load commands whose dylib path matches `strip`; add `inject` if given. Returns changes."""
    data = bytearray(open(path, 'rb').read())
    if len(data) < 32 or struct.unpack_from('<I', data, 0)[0] != MH_MAGIC_64:
        return []  # not a thin 64-bit Mach-O (Instagram 457 ships thin arm64)
    ncmds, sizeofcmds = struct.unpack_from('<II', data, 16)
    cmds, off, first_data = [], 32, len(data)
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', data, off)
        cmds.append(bytes(data[off:off + size]))
        if cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from('<I', data, off + 64)[0]
            for i in range(nsects):
                s = off + 72 + i * 80
                soff = struct.unpack_from('<I', data, s + 48)[0]
                if soff:
                    first_data = min(first_data, soff)
        off += size

    changes, kept = [], []
    for c in cmds:
        cmd, size = struct.unpack_from('<II', c, 0)
        if cmd in LOAD_DYLIB_CMDS:
            name = dylib_name(c, 0, size)
            if strip and strip.search(name):
                changes.append(f'removed load {name}')
                continue
            if inject and name == inject:
                inject = None  # already there
        kept.append(c)
    if inject:
        name = inject.encode() + b'\0'
        size = (24 + len(name) + 7) & ~7
        kept.append(struct.pack('<IIIIII', 0xC, size, 24, 2, 0x10000, 0x10000) + name.ljust(size - 24, b'\0'))
        changes.append(f'added load {inject}')
    if not changes:
        return []

    new_cmds = b''.join(kept)
    if 32 + len(new_cmds) > first_data:
        sys.exit(f'{path}: no room for load commands')
    struct.pack_into('<II', data, 16, len(kept), len(new_cmds))
    end = 32 + max(sizeofcmds, len(new_cmds))
    data[32:end] = new_cmds.ljust(end - 32, b'\0')
    open(path, 'wb').write(data)
    return changes


def clean_plist(path, strip):
    with open(path, 'rb') as f:
        raw = f.read()
    fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
    p = plistlib.loads(raw)
    for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
        alt = p.get(key, {}).get('CFBundleAlternateIcons', {})
        for name in [n for n in alt if strip.search(n)]:
            del alt[name]
    for url_type in p.get('CFBundleURLTypes', []):
        url_type['CFBundleURLSchemes'] = [s for s in url_type.get('CFBundleURLSchemes', []) if not strip.search(s)]
    with open(path, 'wb') as f:
        plistlib.dump(p, f, fmt=fmt)


def replace_icons(app):
    """Delete the IPA's alternate icons (plist entries and PNGs) and install the ones in icons/."""
    path = os.path.join(app, 'Info.plist')
    with open(path, 'rb') as f:
        raw = f.read()
    fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
    p = plistlib.loads(raw)
    names = sorted(f[:-len('@3x.png')] for f in os.listdir(ICONS_DIR) if f.endswith('@3x.png'))
    ours = {n: {'CFBundleIconFiles': [n + s for s in ICON_SUFFIXES]} for n in names}
    for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
        if key not in p:
            continue
        for entry in p[key].get('CFBundleAlternateIcons', {}).values():
            for f in entry.get('CFBundleIconFiles', []):
                for png in (f + '.png', f + '~ipad.png'):
                    if os.path.exists(os.path.join(app, png)):
                        os.remove(os.path.join(app, png))
        p[key]['CFBundleAlternateIcons'] = ours
    with open(path, 'wb') as f:
        plistlib.dump(p, f, fmt=fmt)
    for n in names:
        for s in ICON_SUFFIXES:
            shutil.copy2(os.path.join(ICONS_DIR, n + s + '.png'), app)
    print('alternate icons:', ', '.join(names))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ipa')
    ap.add_argument('dylib')
    ap.add_argument('out')
    ap.add_argument('--strip', action='append', default=[])
    args = ap.parse_args()
    strip = re.compile('|'.join(map(re.escape, args.strip)), re.I) if args.strip else None

    work = tempfile.mkdtemp(prefix='igg-ipa-')
    try:
        subprocess.run(['unzip', '-q', os.path.abspath(args.ipa), '-d', work], check=True)
        apps = [d for d in os.listdir(os.path.join(work, 'Payload')) if d.endswith('.app')]
        if len(apps) != 1:
            sys.exit('expected exactly one .app in Payload')
        app = os.path.join(work, 'Payload', apps[0])
        exe = plistlib.load(open(os.path.join(app, 'Info.plist'), 'rb'))['CFBundleExecutable']

        if strip:
            for root in (app, os.path.join(app, 'PlugIns'), os.path.join(app, 'Frameworks')):
                for entry in os.listdir(root) if os.path.isdir(root) else []:
                    if strip.search(entry):
                        target = os.path.join(root, entry)
                        shutil.rmtree(target) if os.path.isdir(target) else os.remove(target)
                        print('removed', os.path.relpath(target, app))
            clean_plist(os.path.join(app, 'Info.plist'), strip)
            for root, _, files in os.walk(app):
                for f in files:
                    full = os.path.join(root, f)
                    if full != os.path.join(app, exe) and (os.access(full, os.X_OK) or f.endswith('.dylib')):
                        for c in patch_macho(full, strip, None):
                            print(os.path.relpath(full, app) + ':', c)

        replace_icons(app)
        os.makedirs(os.path.join(app, 'Frameworks'), exist_ok=True)
        shutil.copy2(args.dylib, os.path.join(app, 'Frameworks', 'IGG.dylib'))
        for c in patch_macho(os.path.join(app, exe), strip, INJECT_PATH):
            print(exe + ':', c)
        # The notification extension needs IGG's storage fixes to read the login and show message text;
        # its rpath includes @executable_path/../../Frameworks, so the same load path finds the dylib.
        nse = os.path.join(app, 'PlugIns', 'InstagramNotificationExtension.appex')
        if os.path.isdir(nse):
            nse_exe = plistlib.load(open(os.path.join(nse, 'Info.plist'), 'rb'))['CFBundleExecutable']
            for c in patch_macho(os.path.join(nse, nse_exe), strip, INJECT_PATH):
                print(nse_exe + ':', c)

        out = os.path.abspath(args.out)
        if os.path.exists(out):
            os.remove(out)
        subprocess.run(['zip', '-qry', out, 'Payload'], cwd=work, check=True)
        print('wrote', out)
    finally:
        shutil.rmtree(work)


if __name__ == '__main__':
    main()
