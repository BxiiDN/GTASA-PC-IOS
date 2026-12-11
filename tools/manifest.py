"""Host-side explicit data allowlist builder/verifier. Never runs imported files."""
import argparse, hashlib, json, re
from pathlib import Path, PurePosixPath

BLOCKED={'.exe','.dll','.sys','.com','.bat','.cmd','.ps1','.sh','.py','.js','.dylib','.so','.app','.ipa','.msi','.jar','.apk','.zip','.7z','.rar'}

def safe_path(root, name):
    if not isinstance(name,str) or not name or '\\' in name or ':' in name or '\0' in name:
        raise ValueError('Invalid data path')
    parts = name.split('/')
    if any(p in ('','.','..') for p in parts) or any(PurePosixPath(p).suffix.lower() in BLOCKED for p in parts):
        raise ValueError('Unsafe or executable/archive path: '+name)
    path=root
    for part in parts:
        path=path/part
        if path.is_symlink(): raise ValueError('Symlink rejected: '+name)
    if not path.is_file(): raise ValueError('Missing regular file: '+name)
    return path

def fingerprint(path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        head=f.read(4)
        if head[:2]==b'MZ' or head in (b'\x7fELF',b'\xcf\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xce\xfa\xed\xfe',b'\xfe\xed\xfa\xce',b'\xca\xfe\xba\xbe',b'\xbe\xba\xfe\xca',b'\xca\xfe\xba\xbf',b'\xbf\xba\xfe\xca'):
            raise ValueError('Executable magic rejected: '+str(path))
        h.update(head)
        for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
    return {'size':path.stat().st_size,'sha256':h.hexdigest()}

def build(root, game_id, version, names):
    root=Path(root)
    if root.is_symlink() or not root.is_dir():raise ValueError('Root must be a real directory')
    if not re.fullmatch(r'[a-z0-9][a-z0-9-]{0,63}',game_id):raise ValueError('Invalid game ID')
    if not version or not names:raise ValueError('Version and explicit allowlist required')
    if len({n.casefold() for n in names})!=len(names):raise ValueError('Duplicate case-insensitive path')
    return {'schema':1,'game_id':game_id,'data_version':version,'files':[{'path':n,**fingerprint(safe_path(root,n))} for n in sorted(names)]}

def verify(root, expected):
    if expected.get('schema')!=1:raise ValueError('Unknown manifest schema')
    actual=build(root,expected['game_id'],expected['data_version'],[f['path'] for f in expected['files']])
    if actual!=expected:raise ValueError('Data mismatch')
    return actual

def main():
    p=argparse.ArgumentParser(description=__doc__);sub=p.add_subparsers(dest='command',required=True)
    b=sub.add_parser('build');b.add_argument('root');b.add_argument('game_id');b.add_argument('version');b.add_argument('files',nargs='+')
    v=sub.add_parser('verify');v.add_argument('root');v.add_argument('manifest')
    a=p.parse_args()
    try:
        out=build(a.root,a.game_id,a.version,a.files) if a.command=='build' else verify(a.root,json.loads(Path(a.manifest).read_text()))
        print(json.dumps(out,indent=2));return 0
    except (OSError,ValueError,TypeError,KeyError,AttributeError) as e:print(json.dumps({'error':str(e)}));return 2

if __name__=='__main__':raise SystemExit(main())
