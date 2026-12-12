import argparse, hashlib, json, os, sys
from pathlib import Path, PurePosixPath

def require(ok, msg):
    if not ok: raise ValueError(msg)

def sha(path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(4*1024*1024),b''): h.update(chunk)
    return h.hexdigest()

def reparse(path):
    st=path.lstat()
    return path.is_symlink() or bool(getattr(st,'st_file_attributes',0)&1024)

def verify(root,name,progress=None):
    require(name not in ('','.','..') and not any(c in name for c in '/\\:"<>|?*') and not name.startswith('_incomplete'), 'Invalid release name')
    root=root.resolve(strict=True); releases=root/'releases'; target=releases/name
    require(releases.is_dir() and not reparse(releases), 'Unsafe releases directory')
    require(target.is_dir() and not reparse(target), 'Unsafe release directory')
    manifest=target/'manifest.json'
    require(manifest.is_file() and not reparse(manifest),'Invalid manifest')
    data=json.loads(manifest.read_text(encoding='utf-8-sig'))
    files=data['files']; require(isinstance(files,dict) and bool(files),'Empty inventory')
    seen=set()
    for done, (rel, item) in enumerate(files.items()):
        if progress is not None: progress(done,len(files),rel)
        require(isinstance(rel,str) and not any(c in rel for c in '\\:"<>|?*'), 'Invalid inventory path')
        pp=PurePosixPath(rel)
        require(not pp.is_absolute() and rel==pp.as_posix() and all(x not in ('','.','..') and not x.endswith((' ','.')) for x in pp.parts) and rel.lower()!='manifest.json','Unsafe inventory path: '+rel)
        require(rel.casefold() not in seen,'Duplicate inventory path');seen.add(rel.casefold())
        p=target
        for part in pp.parts:
            p=p/part;require(p.exists() and not reparse(p),'Missing or unsafe path: '+rel)
        require(p.is_file() and p.stat().st_size==item['bytes'],'Size mismatch: '+rel)
        require(sha(p).lower()==item['sha256'].lower(),'SHA-256 mismatch: '+rel)
    actual=set()
    for folder, dirs, names in os.walk(target,followlinks=False):
        for n in dirs+names: require(not reparse(Path(folder)/n),'Unexpected reparse point')
        for n in names:
            rel=(Path(folder)/n).relative_to(target).as_posix()
            if rel!='manifest.json': actual.add(rel.casefold())
    require(seen <= actual,'Missing inventory files')
    if actual-seen: print('WARNING: unlisted files:',len(actual-seen),'; not covered by manifest. No files removed.')
    return len(files)

def main():
    p=argparse.ArgumentParser();p.add_argument('--root',required=True,type=Path);p.add_argument('--name',required=True);p.add_argument('--progress',action='store_true');a=p.parse_args()
    try:
        progress=(lambda done,total,rel: print(f'PROGRESS {done}/{total} {rel}',flush=True)) if a.progress else None
        print('PASS: verified',verify(a.root,a.name,progress),'files. Manifest is local, not a signature.');return 0
    except Exception as e: print('FAIL:',e,file=sys.stderr);return 1
if __name__=='__main__': sys.exit(main())
