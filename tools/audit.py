"""Read-only offline PE/IPA structural audit; not a signature verifier."""
import argparse, hashlib, json, plistlib, struct, zipfile
from pathlib import Path, PurePosixPath


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def pe(path):
    with open(path, 'rb') as f:
        header = f.read(64)
        if len(header) != 64 or header[:2] != b'MZ':
            raise ValueError('Not an MZ executable')
        offset = struct.unpack_from('<I', header, 60)[0]
        if offset < 64 or offset > Path(path).stat().st_size - 24:
            raise ValueError('Invalid PE offset')
        f.seek(offset)
        raw = f.read(24)
        if raw[:4] != b'PE\0\0':
            raise ValueError('Not a PE executable')
        machine, sections, _, _, _, optional_size, flags = struct.unpack('<HHIIIHH', raw[4:])
        optional = f.read(optional_size)
        if len(optional) != optional_size or optional_size < 2:
            raise ValueError('Truncated optional header')
        magic = struct.unpack_from('<H', optional)[0]
        if magic not in (0x10b, 0x20b):
            raise ValueError('Unknown PE optional header')
        if optional_size < (96 if magic == 0x10b else 112):
            raise ValueError('Short PE optional header')
        if (machine == 0x14c and magic != 0x10b) or (machine in (0x8664, 0xaa64) and magic != 0x20b):
            raise ValueError('Machine and PE format disagree')
        if not sections or f.tell() + sections * 40 > Path(path).stat().st_size:
            raise ValueError('Invalid section table')
        entry = struct.unpack_from('<I', optional, 16)[0]
    return {'architecture': {0x14c:'x86',0x8664:'x64',0xaa64:'arm64'}.get(machine, hex(machine)),
            'sections': sections, 'entry_rva': hex(entry), 'dll': bool(flags & 0x2000),
            'sha256':sha256(path), 'size':Path(path).stat().st_size,
            'scope':'header only; not proof of compatibility or complete PE validity'}


def macho(stream, size):
    raw = stream.read(32)
    if len(raw) != 32 or raw[:4] != b'\xcf\xfa\xed\xfe':
        raise ValueError('Expected thin little-endian 64-bit Mach-O; universal binaries require separate inspection')
    _, cpu, subtype, filetype, ncmd, cmdsize, _, _ = struct.unpack('<8I', raw)
    if cpu != 0x0100000c or filetype != 2:
        raise ValueError('Main executable is not an ARM64 Mach-O executable')
    if cmdsize > min(size-32, 16*1024*1024) or ncmd > cmdsize//8:
        raise ValueError('Invalid Mach-O load commands')
    cmds = stream.read(cmdsize)
    if len(cmds) != cmdsize:
        raise ValueError('Truncated commands')
    platforms, signature = [], False
    offset = 0
    for _ in range(ncmd):
        if offset+8 > len(cmds): raise ValueError('Truncated command')
        cmd, n = struct.unpack_from('<II', cmds, offset)
        if n < 8 or n % 8 or offset+n > len(cmds): raise ValueError('Invalid command size')
        if cmd == 0x32:
            if n < 24: raise ValueError('Invalid build version command')
            platforms.append(struct.unpack_from('<I', cmds, offset+8)[0])
        elif cmd == 0x25:  # LC_VERSION_MIN_IPHONEOS
            if n < 16: raise ValueError('Invalid minimum version command')
            platforms.append(2)
        elif cmd == 0x1d:
            if n < 16: raise ValueError('Invalid signature command')
            start, count = struct.unpack_from('<II', cmds, offset+8)
            signature = count > 0 and start >= 32+cmdsize and start+count <= size
        offset += n
    if offset != cmdsize or set(platforms) != {2}:
        raise ValueError('Not an identified iOS device build (simulator/macOS not accepted)')
    return {'architecture':'arm64','platform':'iOS device','signature_blob_present':signature}


def ipa(path):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        if len(names) != len(set(names)):
            raise ValueError('Duplicate ZIP member')
        for name in names:
            p = PurePosixPath(name)
            if p.is_absolute() or '..' in p.parts or '\\' in name:
                raise ValueError('Unsafe archive path')
        infos = [n for n in names if len(PurePosixPath(n).parts)==3 and n.startswith('Payload/') and n.endswith('.app/Info.plist')]
        if len(infos)!=1: raise ValueError('Expected one top-level iOS app')
        info = infos[0]
        if z.getinfo(info).file_size > 1024*1024: raise ValueError('Info.plist too large')
        data = plistlib.loads(z.read(info))
        exe = data.get('CFBundleExecutable')
        if not isinstance(exe,str) or not exe or '/' in exe or '\\' in exe or exe in ('.','..'):
            raise ValueError('Invalid executable name')
        member = info.rsplit('/',1)[0]+'/'+exe
        with z.open(member) as f:
            result = macho(f,z.getinfo(member).file_size)
        result.update({'bundle_id':data.get('CFBundleIdentifier'), 'sha256':sha256(path),
                       'scope':'main executable structure only; no signing/provisioning, dependency or gameplay verification'})
        return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kind',choices=['pe','ipa']);parser.add_argument('path',type=Path)
    args=parser.parse_args()
    try: print(json.dumps({'ok':True, 'report':{'pe':pe,'ipa':ipa}[args.kind](args.path)},indent=2));return 0
    except (OSError, ValueError, KeyError, TypeError, struct.error, zipfile.BadZipFile, plistlib.InvalidFileException) as exc:
        print(json.dumps({'ok':False,'error':str(exc)}));return 2

if __name__=='__main__': raise SystemExit(main())
