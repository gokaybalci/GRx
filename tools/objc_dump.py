"""Minimal ObjC class/method lister for arm64 Mach-O with chained fixups.
usage: python3 -I objc_dump.py <binary> <class-regex>   (prints @interface-ish lines)"""
import re, struct, sys

data = open(sys.argv[1], 'rb').read()
want = re.compile(sys.argv[2])
segs, sects = [], {}
ncmds = struct.unpack_from('<I', data, 16)[0]
off = 32
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', data, off)
    if cmd == 0x19:  # LC_SEGMENT_64
        segname = data[off+8:off+24].rstrip(b'\0').decode()
        vm, vms, fo, fs = struct.unpack_from('<QQQQ', data, off+24)
        segs.append((vm, vms, fo))
        nsect = struct.unpack_from('<I', data, off+64)[0]
        for i in range(nsect):
            s = off + 72 + i*80
            sn = data[s:s+16].rstrip(b'\0').decode()
            addr, ssize, soff = struct.unpack_from('<QQI', data, s+32)
            sects[(segname, sn)] = (addr, ssize, soff)
    off += size

def fo(vm):
    for a, sz, f in segs:
        if a <= vm < a + sz:
            return f + vm - a
    return None

def ptr(vm):
    raw = struct.unpack_from('<Q', data, fo(vm))[0]
    if raw >> 63:  # bind (imported class etc.)
        return 0
    # DYLD_CHAINED_PTR_64 rebase: target in low 36 bits, high8 in bits 36..43
    return (raw & 0xFFFFFFFFF) | (((raw >> 36) & 0xFF) << 56)

def cstr(vm):
    f = fo(vm)
    if f is None:
        return '?'
    return data[f:data.index(b'\0', f)].decode('utf-8', 'replace')

def methods(ml):
    if not ml:
        return []
    f = fo(ml)
    ent, count = struct.unpack_from('<II', data, f)
    out = []
    if ent & 0x80000000:  # relative method list
        for i in range(count):
            p = ml + 8 + i*12
            n, t, _ = struct.unpack_from('<iii', data, fo(p))
            out.append((cstr(ptr(p + n)), cstr(p + 4 + t)))
    else:
        for i in range(count):
            p = ml + 8 + i*24
            out.append((cstr(ptr(p)), cstr(ptr(p + 8))))
    return out

def ro(cls):
    return ptr(cls + 32) & ~7

addr, size, soff = sects[('__DATA_CONST', '__objc_classlist')]
def dump(cls):
    r = ro(cls)
    name = cstr(ptr(r + 24))
    if not want.search(name):
        return
    sup = ptr(cls + 8)
    supname = cstr(ptr(ro(sup) + 24)) if sup else '(external)'
    print(f'@interface {name} : {supname}')
    meta = ptr(cls)
    for sel, t in (methods(ptr(ro(meta) + 32)) if meta else []):
        print(f'  + {sel}  {t}')
    for sel, t in methods(ptr(r + 32)):
        print(f'  - {sel}  {t}')
    for ivar, t in ivars(ptr(r + 48)):
        print(f'  ivar {ivar}  {t}')
    print('@end')


def ivars(il):
    if not il:
        return []
    f = fo(il)
    ent, count = struct.unpack_from('<II', data, f)
    return [(cstr(ptr(il + 8 + i*ent + 8)), cstr(ptr(il + 8 + i*ent + 16))) for i in range(count)]


for i in range(size // 8):
    try:
        dump(ptr(addr + i*8))
    except (struct.error, TypeError, ValueError):
        pass  # malformed or Swift-only metadata we don't decode

# Categories: methods added to a class outside its main @implementation.
if ('__DATA_CONST', '__objc_catlist') in sects:
    addr, size, _ = sects[('__DATA_CONST', '__objc_catlist')]
    for i in range(size // 8):
        try:
            cat = ptr(addr + i*8)
            cls = ptr(cat + 8)
            name = cstr(ptr(ro(cls) + 24)) if cls else '(external)'
            if not want.search(name):
                continue
            print(f'@interface {name} ({cstr(ptr(cat))})')
            for sel, t in methods(ptr(cat + 24)):
                print(f'  + {sel}  {t}')
            for sel, t in methods(ptr(cat + 16)):
                print(f'  - {sel}  {t}')
            print('@end')
        except (struct.error, TypeError, ValueError):
            pass
