"""Check every GRx hook against an Instagram build before shipping it.

usage: python3 -I tools/check_hooks.py Instagram.ipa|Instagram.app

Reads each IGTCanHook(<class>, @selector(<sel>), ...) from the .xm files, dumps the ObjC classes of
the app's main binary and FBSharedFramework (methods, category methods), and reports per hook:
  ok        the class implements the selector itself (GRx will install the hook)
  MISSING   class or selector not found (GRx will skip it at runtime: find the new name)
  system    a UIKit/AVFoundation class, not in Instagram's binaries (always present)
Exit status 1 when anything is MISSING.
"""
import glob
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
BINARIES = ['Instagram', 'Frameworks/FBSharedFramework.framework/FBSharedFramework',
            'PlugIns/InstagramNotificationExtension.appex/InstagramNotificationExtension']


def hooks():
    """(file, class, selector) for every IGTCanHook call."""
    out = []
    for path in sorted(glob.glob(os.path.join(ROOT, '*.xm'))):
        src = open(path).read()
        names = dict(re.findall(r'Class\s+(\w+)\s*=\s*objc_getClass\("([^"]+)"\)', src))
        for arg, sel in re.findall(r'IGTCanHook\(\s*((?:objc_getClass\("[^"]+"\))|[\w.()]+)\s*,\s*@selector\(([^)]+)\)', src):
            m = re.match(r'objc_getClass\("([^"]+)"\)', arg)
            cls = m.group(1) if m else names.get(arg, arg)
            out.append((os.path.basename(path), cls, sel))
        # Loops that pass NSSelectorFromString(sel) over a literal list (app font).
        for block in re.findall(r'for \(NSString \*\w+ in @\[([^\]]+)\]\)\s*\n?\s*ok = IGTCanHook\((\w+)', src):
            for sel in re.findall(r'@"([^"]+)"', block[0]):
                out.append((os.path.basename(path), names.get(block[1], block[1]), sel))
    return out


def dump(binary):
    """class -> set of selectors (instance and class, incl. categories)."""
    text = subprocess.run([sys.executable, '-I', os.path.join(HERE, 'objc_dump.py'), binary, '.'],
                          check=True, capture_output=True, text=True).stdout
    classes, current = {}, None
    for line in text.splitlines():
        if line.startswith('@interface '):
            current = line.split()[1]
            classes.setdefault(current, set())
        elif current and line.startswith(('  - ', '  + ')):
            classes[current].add(line.split()[1])
    return classes


def main():
    target = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        if target.endswith('.ipa'):
            for rel in BINARIES:
                dest = os.path.join(tmp, rel)
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                with open(dest, 'wb') as f:
                    subprocess.run(['unzip', '-p', target, f'Payload/*.app/{rel}'], check=True, stdout=f)
            app = tmp
        else:
            app = target
        classes = {}
        for rel in BINARIES:
            for cls, sels in dump(os.path.join(app, rel)).items():
                classes.setdefault(cls, set()).update(sels)

    missing = 0
    for file, cls, sel in hooks():
        if cls not in classes and re.match(r'(UI|AV|NS)\w+\.class$|^(meta|UIView\.class|AVPlayer\.class)$', cls):
            status = 'system'
        elif sel in classes.get(cls, ()):
            status = 'ok'
        else:
            status = 'MISSING'
            missing += 1
        print(f'{status:8} {file:16} {cls} {sel}')
    print(f'\n{missing} missing' if missing else '\nall hooks found')
    sys.exit(1 if missing else 0)


if __name__ == '__main__':
    main()
