"""Local media build transaction; plan locks workspace, worker phases use its held lock."""
import argparse
import datetime as dt
import importlib.util
import json
import os
from pathlib import Path
import re
import sys
import shutil
import time
import uuid


def load(name):
    p = Path(__file__).with_name(name)
    spec = importlib.util.spec_from_file_location(name, p)
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    return mod

m = load('TOMNY-CEF-Management.py')
BASE = 'TOMNY CEF 0.1.1'
NAME = 'TOMNY CEF 0.1.2'
require = m.require
safe = m.safe
read = m.read_json

def ident(value):
    require(isinstance(value, str) and re.fullmatch('[a-f0-9]{32}',value) is not None, 'Invalid session or record ID')
    return value


def publish(path, data):
    tmp = path.with_name(path.name + '.' + uuid.uuid4().hex + '.tmp')
    try:
        with tmp.open('xb') as stream:
            stream.write(json.dumps(data, indent=2).encode()); stream.flush(); os.fsync(stream.fileno())
        require(not path.exists(), 'Refusing to overwrite record')
        tmp.rename(path)
    finally:
        if tmp.exists(): tmp.unlink()


def state(root):
    for attempt in range(5):
        try: return read(safe(root,'state/background-test.json'))
        except PermissionError:
            if attempt==4: raise
            time.sleep(.1)


def inputs(root, prep_id, allow_existing=False):
    folder = 'state/management/preparations/' + ident(prep_id) + '/'
    p = read(safe(root,folder+'preparation.json'))
    raw = safe(root,folder+'baseline.args.gn').read_bytes()
    candidate = safe(root,folder+'candidate.args.gn').read_bytes()
    require(p.get('id')==prep_id and p.get('kind')=='media_preparation' and p.get('status')=='PREPARED_NOT_APPLIED' and p.get('applied') is False and p.get('compiled') is False, 'Invalid preparation')
    require(p.get('release')==BASE and p.get('target_release')==NAME and p.get('pinned_revisions')==m.PINNED and p.get('media_effective')==m.PROFILES['media'] and p.get('license_review')=='REQUIRED','Unexpected media preparation')
    require(m.digest(raw)==p['base_args_sha256'] and m.digest(candidate)==p['candidate_args_sha256'] and candidate==m.media_candidate(raw) and candidate!=raw,'Preparation bytes changed or no changes')
    manifest_path = safe(root,'releases/'+BASE+'/manifest.json')
    base = read(manifest_path)
    require(m.digest(manifest_path.read_bytes())==p['manifest_sha256'] and base.get('name')==BASE and base.get('build_run_id')==p['base_run_id'],'Base release mismatch')
    require(raw==safe(root,'releases/'+BASE+'/Local-build-metadata/args.gn').read_bytes() and m.digest(raw)==base['files']['Local-build-metadata/args.gn']['sha256'].lower(),'Base configuration mismatch')
    v = read(safe(root,'state/management/validations/'+ident(p['validation_id'])+'.json'))
    require(v.get('id')==p['validation_id'] and v.get('kind')=='gn_validation' and v.get('status')=='VALIDATED_NOT_APPLIED' and v.get('gn_validation')=='PASS' and v.get('release')==BASE and v.get('plan_id')==p['plan_id'] and v.get('applied') is False and v.get('compiled') is False,'Validation record mismatch')
    require(v.get('base_args_sha256')==p['base_args_sha256'] and v.get('candidate_args_sha256')==p['candidate_args_sha256'] and v.get('media_effective')==m.PROFILES['media'],'Validation hash mismatch')
    plan=read(safe(root,'state/management/plans/'+ident(p['plan_id'])+'.json'))
    require(plan.get('id')==p['plan_id'] and plan.get('kind')=='gn_draft' and plan.get('profile')=='media' and plan.get('release')==BASE and plan.get('base_run_id')==p['base_run_id'] and plan.get('manifest_sha256')==p['manifest_sha256'] and plan.get('base_args_sha256')==p['base_args_sha256'],'Plan mismatch')
    if not allow_existing:
        require(not (root/'releases'/NAME).exists(),'Media release already exists')
    return p,raw,candidate,base


def check_source(root, f, base, env_factory=m.gn_environment):
    env=env_factory(root) # pinned HEADs, disk and toolchain
    src,cef,_=f.paths(root)
    require(f.sha(cef/'tools/make_distrib.py')==f.EXPECTED['packager_sha256'],'Unaudited packager')
    for repo,label in ((src,'chromium'),(cef,'cef')):
        rel='Local-build-metadata/'+label+'.tracked.patch'
        patch=safe(root,'releases/'+BASE+'/'+rel)
        require(f.sha(patch)==base['files'][rel]['sha256'].lower(),'Base source diff mismatch')
        result=m.run_hidden(['git','-C',str(repo),'diff','--no-ext-diff','--no-textconv','--binary','HEAD','--'],root,env)
        require(result.returncode==0 and result.stdout==patch.read_bytes(),'Tracked source changes differ: '+label)
    return env


def plan(root,f,source_check=check_source):
    s=state(root)
    require(s.get('stage')=='Compilation' and s.get('status')=='Completed' and s.get('exit_code')==0 and s.get('active_processes')==0 and s.get('build_profile')=='sdk','Completed SDK 0.1.1 required')
    folder=safe(root,'state/management/preparations',directory=True)
    records=[]
    for d in folder.iterdir():
        if re.fullmatch('[a-f0-9]{32}',d.name):
            p=read(safe(root,'state/management/preparations/'+d.name+'/preparation.json'))
            if p.get('base_run_id')==s['run_id']: records.append((p['created_utc'],d.name))
    require(bool(records),'No preparation for completed SDK build')
    prep_id=max(records)[1]
    p,raw,candidate,base=inputs(root,prep_id)
    require(p['base_run_id']==s['run_id'] and s.get('args_sha256','').lower()==m.digest(raw) and safe(root,m.GN).read_bytes()==raw,'Active SDK configuration changed')
    source_check(root,f,base)
    sid=uuid.uuid4().hex
    intent={'profile':'media','session_id':sid,'base_run_id':ident(s['run_id']),'preparation_id':prep_id,'args_sha256':m.digest(candidate),'base_args_sha256':m.digest(raw),'manifest_sha256':p['manifest_sha256'],'target_release':NAME,'created_utc':dt.datetime.now(dt.timezone.utc).isoformat()}
    saved=root/'state'/('compilation-'+s['run_id']+'.json')
    if not saved.exists(): publish(saved,s)
    publish(root/'state'/('media-'+sid+'.json'),intent)
    return sid


def worker_inputs(root,sid,rid,allow_existing=False):
    sid,rid=ident(sid),ident(rid)
    i=read(safe(root,'state/media-'+sid+'.json'))
    p,raw,candidate,base=inputs(root,i['preparation_id'],allow_existing=allow_existing)
    require(i.get('profile')=='media' and i.get('session_id')==sid and i.get('target_release')==NAME and i.get('base_run_id')==p['base_run_id'] and i.get('base_args_sha256')==m.digest(raw) and i.get('args_sha256')==m.digest(candidate) and i.get('manifest_sha256')==p['manifest_sha256'],'Build intent mismatch')
    s=state(root)
    require(s.get('stage')=='Compilation' and s.get('build_profile')=='media' and s.get('session_id')==sid and s.get('run_id')==rid and s.get('args_sha256','').lower()==i['args_sha256'] and s.get('base_run_id')==i['base_run_id'] and s.get('preparation_id')==i['preparation_id'],'Worker identity mismatch')
    return i,raw,candidate,base,s


def apply(root,sid,rid,f,source_check=check_source,generator=m.generate):
    print('MEDIA_STAGE: CHECK',flush=True)
    i,raw,candidate,base,s=worker_inputs(root,sid,rid)
    require(s.get('status') in ('Starting','Running'),'Active worker required')
    env=source_check(root,f,base)
    args=safe(root,m.GN)
    actual=args.read_bytes()
    require(actual in (raw,candidate),'Active args differ from prepared baseline and candidate')
    print('MEDIA_STAGE: APPLY 1/3',flush=True)
    if actual==raw:
        tmp=args.with_name('args.gn.tomny-'+rid+'.tmp')
        try:
            with tmp.open('xb') as stream:
                stream.write(candidate); stream.flush(); os.fsync(stream.fileno())
            require(args.read_bytes()==raw,'Active args changed during application')
            os.replace(tmp,args)
        finally:
            if tmp.exists(): tmp.unlink()
    require(args.read_bytes()==candidate,'Candidate write verification failed')
    print('MEDIA_STAGE: GN 2/3',flush=True)
    require(generator(root,args.parent,env)==m.PROFILES['media'],'Effective GN media settings mismatch')
    require(args.read_bytes()==candidate,'GN args changed during generation')
    print('MEDIA_STAGE: COMPILE 3/3',flush=True)


def inventory(root,f,progress=lambda done,total,name:None):
    _,_,out=f.paths(root)
    names=set((*f.RUNTIME,*f.SYMBOLS,'cefsimple.exe','libcef.dll.lib','bootstrap.exe','bootstrapc.exe','bootstrap.exe.pdb','bootstrapc.exe.pdb'))
    # Bootstrap PDBs are expected from the successful SDK run.
    locs=list((out/'locales').rglob('*.pak')); require(bool(locs),'Missing locales')
    names.update(q.relative_to(out).as_posix() for q in locs)
    files={}
    for index,name in enumerate(sorted(names),1):
        q=safe(root,'chromium_git/chromium/src/out/Release_GN_x64/'+name)
        require(q.stat().st_size>0,'Missing/empty output: '+name)
        files[name]={'bytes':q.stat().st_size,'sha256':f.sha(q)}
        progress(index,len(names),name)
    return files


def seal(root,sid,rid,f,source_check=check_source):
    print('MEDIA_STAGE: SEAL',flush=True)
    i,raw,candidate,base,s=worker_inputs(root,sid,rid)
    require(s.get('status') in ('Starting','Running'),'Active worker required')
    env=source_check(root,f,base)
    args=safe(root,m.GN); require(args.read_bytes()==candidate,'Active candidate changed')
    src,_,out=f.paths(root)
    gn=safe(root,'chromium_git/chromium/src/buildtools/win/gn.exe')
    r=m.run_hidden([str(gn),'args','out/Release_GN_x64','--list','--short','--fail-on-unused-args'],src,env)
    require(r.returncode==0 and m.effective_media(r.stdout.decode('utf-8',errors='replace'))==m.PROFILES['media'],'Final effective GN check failed')
    files=inventory(root,f,lambda done,total,name:print(f'MEDIA_HASH: {done}/{total} {name}',flush=True))
    require(files['libcef.dll']['sha256']!=base['files']['SDK_minimal/Release/libcef.dll']['sha256'].lower(),'libcef.dll unchanged from 0.1.1; refusing to seal old engine')
    require(args.read_bytes()==candidate,'Active candidate changed during seal')
    publish(root/'state'/('media-result-'+rid+'.json'),{'kind':'media_build_result','session_id':sid,'run_id':rid,'preparation_id':i['preparation_id'],'args_sha256':i['args_sha256'],'effective':m.PROFILES['media'],'files':files})
    print('MEDIA_STAGE: SEALED',flush=True)


def package_preflight(root,f,source_check=check_source,allow_existing=False):
    s=state(root)
    require(s.get('status')=='Completed' and s.get('exit_code')==0 and s.get('active_processes')==0,'Completed idle media build required')
    i,raw,candidate,base,s=worker_inputs(root,s['session_id'],s['run_id'],allow_existing=allow_existing)
    if allow_existing:
        old=read(safe(root,'releases/'+NAME+'/manifest.json'))
        require(old.get('name')==NAME and old.get('build_run_id')==s['run_id'] and old.get('args_sha256')==s['args_sha256'],'Existing media release identity mismatch')
        require(not (root/'releases'/(NAME+'.1')).exists(),'Corrected release already exists')
    source_check(root,f,base)
    cfg=read(safe(root,'configs/build.json'))
    require(shutil.disk_usage(root).free >= (float(cfg['min_free_disk_gb'])+16)*1024**3,'Insufficient disk reserve for media export')
    require(safe(root,m.GN).read_bytes()==candidate,'Active candidate changed')
    result=read(safe(root,'state/media-result-'+ident(s['run_id'])+'.json'))
    require(result.get('kind')=='media_build_result' and result.get('session_id')==i['session_id'] and result.get('run_id')==s['run_id'] and result.get('preparation_id')==i['preparation_id'] and result.get('args_sha256')==i['args_sha256'] and result.get('effective')==m.PROFILES['media'],'Build result identity mismatch')
    require(result.get('files')==inventory(root,f),'Output changed since successful compilation')
    require(result['files']['libcef.dll']['sha256']!=base['files']['SDK_minimal/Release/libcef.dll']['sha256'].lower(),'Old engine output refused')
    return s


def main():
    parser=argparse.ArgumentParser(); parser.add_argument('--root',required=True,type=Path); parser.add_argument('--mode',choices=('plan','apply','seal'),required=True); parser.add_argument('--session'); parser.add_argument('--run')
    a=parser.parse_args()
    try:
        root=a.root.resolve(strict=True); f=load('TOMNY-CEF-Release.py')
        if a.mode=='plan':
            with f.exclusive_worker_lock(root): print(plan(root,f),flush=True)
        else:
            # Worker owns FileShare.None throughout the native job. No independent apply/seal.
            try:
                with f.exclusive_worker_lock(root): pass
            except OSError as exc:
                if getattr(exc,'winerror',None) not in (32,33): raise
            else:
                raise ValueError('Worker lock is not held; use Builder to run media phases')
            if a.mode=='apply': apply(root,a.session,a.run,f)
            else: seal(root,a.session,a.run,f)
        return 0
    except Exception as exc:
        print('FAIL: '+str(exc),file=sys.stderr,flush=True);return 1

if __name__=='__main__': sys.exit(main())
