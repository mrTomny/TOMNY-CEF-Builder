"""Version-neutral GN configuration for an already prepared Release x64 workspace.
Only allowlisted literal overrides; private baseline bytes stay local. No build on apply.
"""
import argparse
import datetime as dt
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from pathlib import Path


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(name+'.py'))
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod); return mod


m = load('TOMNY-CEF-Management')
f = load('TOMNY-CEF-Release')
require = m.require
GN = m.GN
SRC = 'chromium_git/chromium/src'
STORE = 'state/gn-config'
ACTIVE = 'state/gn-config-active.json'
FIELDS = {
    'proprietary_codecs': ('true', 'false'),
    'ffmpeg_branding': ('Chromium', 'Chrome', 'ChromeOS'),
    'enable_widevine': ('true', 'false'),
    'is_official_build': ('true', 'false'),
    'symbol_level': ('0', '1', '2'),
    'generate_about_credits': ('true', 'false'),
    'chrome_pgo_phase': ('0', '1', '2'),
}
FIXED = {'target_cpu': '"x64"', 'is_debug': 'false', 'is_component_build': 'false'}
PATTERN = re.compile(r'([ \t]*)([A-Za-z_][A-Za-z_0-9]*)([ \t]*=[ \t]*)(true|false|-?[0-9]+|"[^"\\\r\n$]*")([ \t]*(?:#.*)?)')


def sha(raw): return hashlib.sha256(raw).hexdigest()


def parse(raw):
    text = raw.decode('utf-8-sig'); values = {}; rows = []
    for line in text.splitlines(keepends=True):
        content = line.rstrip('\r\n'); ending = line[len(content):]
        if not content.strip() or content.lstrip().startswith('#'):
            rows.append((line, None, ending)); continue
        match = PATTERN.fullmatch(content)
        require(match is not None, 'Unsupported GN syntax; literal assignments only. Use external editor for complex GN.')
        key = match[2]; require(key not in values, 'Duplicate GN assignment: '+key)
        values[key] = match[4]; rows.append((line, match, ending))
    require(values.get('target_cpu') == '"x64"' and values.get('is_debug') == 'false' and re.search(r'(?m)^\s*target_cpu\s*=\s*"x64"\s*$',text) and re.search(r'(?m)^\s*is_debug\s*=\s*false\s*$',text), 'Only explicit Release x64 is supported')
    require(values.get('is_component_build', 'false') == 'false', 'Component builds are not supported')
    require(values.get('use_remoteexec', 'false') == 'false', 'Remote execution is not supported')
    return values, rows


def clean_changes(changes):
    require(isinstance(changes, dict), 'Invalid overrides')
    for key, value in changes.items():
        require(key in FIELDS and value in FIELDS[key], 'Unsupported GN override: '+str(key))
    return dict(changes)


def candidate(raw, changes):
    changes = clean_changes(changes); values, rows = parse(raw)
    overrides = {k: ('"'+v+'"' if k=='ffmpeg_branding' else v) for k,v in changes.items()}
    newline = '\r\n' if b'\r\n' in raw else '\n'; result = []
    for line, match, ending in rows:
        if match and match[2] in overrides and overrides[match[2]] != match[4]:
            line = match[1]+match[2]+match[3]+overrides[match[2]]+match[5]+ending
        result.append(line)
    text = ''.join(result)
    for key, value in overrides.items():
        if key not in values:
            if text and not text.endswith(('\n','\r')): text += newline
            text += key+'='+value+newline
    return (b'\xef\xbb\xbf' if raw.startswith(b'\xef\xbb\xbf') else b'')+text.encode('utf-8')


def read_active(root): return m.safe(root, GN).read_bytes()


def state(root):
    p = root/'state/background-test.json'
    if not p.exists(): return None
    return m.read_json(m.safe(root,'state/background-test.json'))


def idle(root, apply=False):
    s = state(root)
    if s is None:
        require(not apply, 'Complete a build before applying GN through Builder'); return None
    require(s.get('status')=='Completed' and s.get('exit_code')==0 and s.get('active_processes')==0,
            'Complete or resume the previous operation before changing GN')
    if apply:
        require(s.get('stage')=='Compilation' and re.fullmatch('[a-fA-F0-9]{64}',s.get('args_sha256') or ''),
                'A completed build with an args hash is required to apply GN safely')
    return s


def public_values(raw):
    values,_ = parse(raw)
    return {k: values.get(k,'NOT_EXPLICIT') for k in (*FIXED,*FIELDS)}


def inspect(root, changes=None):
    raw=read_active(root); changed=candidate(raw,changes or {}); s=state(root)
    return {'status':'PREVIEW_NOT_APPLIED','args_sha256':sha(raw),'candidate_sha256':sha(changed),
            'explicit':public_values(raw),'candidate':public_values(changed),'changes':clean_changes(changes or {}),
            'profiles':list_profiles(root),'build_status':s.get('status','UNKNOWN') if s else 'NOT_STARTED',
            'rebuild_required':bool(s and s.get('args_sha256') and s['args_sha256'].lower()!=sha(raw)),
            'changed':raw!=changed, 'license_review':'REQUIRED'}


def path_dir(root, rel): return m.safe(root,rel,directory=True,create=True)


def write_new(path, raw):
    stream=path.open('xb')
    try:
        with stream:
            stream.write(raw); stream.flush(); os.fsync(stream.fileno())
    except OSError:
        path.unlink()
        raise


def json_bytes(obj): return json.dumps(obj,ensure_ascii=True,indent=2).encode('utf-8')


def atomic(path, raw):
    tmp=path.with_name(path.name+'.'+uuid.uuid4().hex+'.tmp')
    try:
        write_new(tmp,raw); os.replace(tmp,path)
    finally:
        if tmp.exists(): tmp.unlink()


def profile_name(name):
    require(isinstance(name,str) and re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_-]{0,47}',name) and not re.fullmatch(r'(?i)CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9]',name),'Profile name: 1–48 ASCII letters, digits, _ or -')
    return name


def list_profiles(root):
    folder=root/STORE/'profiles'
    if not folder.exists(): return []
    return sorted(p.stem for p in m.safe(root,STORE+'/profiles',directory=True).glob('*.json') if re.fullmatch(r'[A-Za-z0-9_-]{1,48}',p.stem))


def save_profile(root,name,changes):
    name=profile_name(name); changes=clean_changes(changes); require(bool(changes),'Select at least one override')
    folder=path_dir(root,STORE+'/profiles'); target=folder/(name+'.json')
    write_new(target,json_bytes({'schema':1,'name':name,'changes':changes}))
    return {'status':'PROFILE_SAVED','name':name,'changes':changes,'profiles':list_profiles(root)}


def read_profile(root,name):
    name=profile_name(name); data=m.read_json(m.safe(root,STORE+'/profiles/'+name+'.json'))
    require(data.get('schema')==1 and data.get('name')==name,'Invalid profile')
    return {'status':'PROFILE_LOADED','name':name,'changes':clean_changes(data['changes']),'profiles':list_profiles(root)}


def run(cmd,cwd,env,timeout=600):
    return subprocess.run(cmd,cwd=cwd,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0),timeout=timeout,check=False)


def toolchain_env(root):
    require(os.name=='nt','Real GN requires Windows')
    cfg=m.read_json(m.safe(root,'configs/build.json'))
    require(Path(cfg['root']).resolve()==root and cfg.get('auto_clean') is False,'Invalid workspace config')
    require(shutil.disk_usage(root).free >= (float(cfg['min_free_disk_gb'])+2)*1024**3,'Insufficient disk reserve for GN')
    env=os.environ.copy()
    for k in list(env):
        if k in ('GN_ARGUMENTS','GN_DEFINES','GN_OUT_CONFIGS','GYP_DEFINES','GYP_MSVS_OVERRIDE_PATH','GYP_MSVS_VERSION','WIN_CUSTOM_TOOLCHAIN','CEF_VCVARS','CEF_INSTALL_SYSROOT','CEF_USE_GN','SDK_ROOT','SDK_VERSION','VS_CRT_ROOT') or re.fullmatch(r'vs\d{4}_install',k,re.I):
            env.pop(k,None)
    env.update(DEPOT_TOOLS_UPDATE='0',DEPOT_TOOLS_WIN_TOOLCHAIN='0',GIT_OPTIONAL_LOCKS='0',GIT_TERMINAL_PROMPT='0',PYTHONUNBUFFERED='1',PYTHONDONTWRITEBYTECODE='1')
    env['PATH']=str(root/'depot_tools')+os.pathsep+str(Path(sys.executable).parent)+os.pathsep+env.get('PATH','')
    # Let the checkout's vs_toolchain select its supported VS generation, not Builder.
    # Populate hints for all discovered installations (most recent per product year).
    # Windows os.environ is case-insensitive, but its copied dict is not.
    pf=next((v for k,v in env.items() if k.upper()=='PROGRAMFILES(X86)'),None)
    require(pf,'ProgramFiles(x86) missing')
    vs=Path(pf)/'Microsoft Visual Studio/Installer/vswhere.exe'; require(vs.is_file(),'vswhere not found')
    r=run([str(vs),'-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-format','json','-utf8'],root,env,30)
    require(r.returncode==0,'vswhere failed')
    env.update(vs_hints(json.loads(r.stdout.decode('utf-8-sig'))))
    return env


def vs_hints(entries):
    require(isinstance(entries,list),'Invalid vswhere response')
    hints={}
    for row in entries:
        year=str(row.get('catalog',{}).get('productLineVersion','')); path=Path(row.get('installationPath',''))
        if not re.fullmatch(r'20\d\d',year) or not path.is_absolute() or not (path/'VC/Auxiliary/Build/vcvarsall.bat').is_file(): continue
        version=tuple(int(x) for x in row['installationVersion'].split('.'))
        if year not in hints or version>hints[year][0]: hints[year]=(version,str(path))
    require(bool(hints),'No supported C++ installation discovered by vswhere')
    return {'vs'+year+'_install':path for year,(_,path) in hints.items()}


def identity(root,env):
    result={}
    for name,rel in (('chromium',SRC),('cef',SRC+'/cef'),('depot_tools','depot_tools')):
        r=run(['git','-C',str(m.safe(root,rel,directory=True)),'rev-parse','HEAD'],root,env,30)
        v=r.stdout.decode('ascii',errors='replace').strip();require(r.returncode==0 and re.fullmatch('[a-f0-9]{40}',v),'Cannot read Git revision: '+name);result[name]=v
        diff=run(['git','-C',str(root/rel),'diff','--no-ext-diff','--no-textconv','--binary','HEAD','--'],root,env,180)
        require(diff.returncode==0,'Cannot read tracked source changes: '+name);result[name+'_tracked_diff_sha256']=sha(diff.stdout)
    result['gn_sha256']=f.sha(m.safe(root,SRC+'/buildtools/win/gn.exe'))
    result['toolchain_hints']={k:v for k,v in env.items() if re.fullmatch(r'vs\d{4}_install',k,re.I)}
    return result


def effective(text):
    values={}
    for key in (*FIXED,*FIELDS):
        found=re.findall(r'^\s*'+re.escape(key)+r'\s*=\s*([^\r\n]+)',text,re.M)
        require(len(found)<=1,'Ambiguous effective argument: '+key)
        if found: values[key]=found[0].strip()
    for key,val in FIXED.items():require(values.get(key)==val,'Unsupported effective configuration: '+key)
    return values


def generate(root,out,env,logdir):
    src=m.safe(root,SRC,directory=True); gn=m.safe(root,SRC+'/buildtools/win/gn.exe'); rel=out.relative_to(src).as_posix()
    for name,args in [('gen',['gen',rel,'--fail-on-unused-args']),('args',['args',rel,'--list','--short','--fail-on-unused-args'])]:
        log=logdir/('gn-'+name+'.local.log')
        try:r=run([str(gn),*args],src,env)
        except subprocess.TimeoutExpired as e:
            log.write_bytes(e.stdout or b'');raise ValueError('GN timed out; local log: '+str(log)) from e
        log.write_bytes(r.stdout)
        require(r.returncode==0,'GN '+name+' failed; local log: '+str(log))
    require((out/'build.ninja').is_file(),'GN did not generate build.ninja')
    return effective(r.stdout.decode('utf-8',errors='replace'))


def check_effective(values,changes):
    for key,val in FIXED.items():require(values.get(key)==val,'Unsupported effective configuration: '+key)
    for key,val in changes.items():
        expected='"'+val+'"' if key=='ffmpeg_branding' else val
        require(values.get(key)==expected,'GN effective argument does not match: '+key)


def record_path(root,ident):
    require(re.fullmatch('[a-f0-9]{32}',ident or ''),'Invalid validation ID')
    return m.safe(root,STORE+'/validations/'+ident,directory=True)


def validate(root,changes,env_factory=toolchain_env,identity_factory=identity,generator=generate):
    s=idle(root); base_run=s.get('run_id') if s else None; raw=read_active(root); changes=clean_changes(changes); proposed=candidate(raw,changes)
    env=env_factory(root); source=identity_factory(root,env); ident=uuid.uuid4().hex
    folder=path_dir(root,STORE+'/validations')/ident; folder.mkdir()
    write_new(folder/'baseline.args.gn',raw); write_new(folder/'candidate.args.gn',proposed)
    out=m.safe(root,SRC+'/out',directory=True)/('TOMNY_GN_Config_'+ident);out.mkdir()
    write_new(out/'args.gn',proposed)
    vals=generator(root,out,env,folder);check_effective(vals,changes)
    require(read_active(root)==raw and identity_factory(root,env)==source,'Inputs changed during validation')
    data={'schema':1,'status':'VALIDATED_NOT_APPLIED','id':ident,'base_sha256':sha(raw),'candidate_sha256':sha(proposed),
          'changes':changes,'base_run_id':base_run,'source':source,'effective':vals,'changed':raw!=proposed,'scratch':str(out),'license_review':'REQUIRED'}
    write_new(folder/'validation.json',json_bytes(data));return data


def apply(root,ident,env_factory=toolchain_env,identity_factory=identity):
    s=idle(root,apply=True); folder=record_path(root,ident); data=m.read_json(m.safe(root,STORE+'/validations/'+ident+'/validation.json'))
    require(data.get('schema')==1 and data.get('id')==ident and data.get('status')=='VALIDATED_NOT_APPLIED','Validation required')
    require(data.get('base_run_id')==s.get('run_id'),'Build changed since validation; validate again')
    raw=read_active(root); changes=clean_changes(data['changes']); proposed=candidate(raw,changes)
    require(sha(raw)==data['base_sha256'] and sha(proposed)==data['candidate_sha256'],'Stale validation; validate again')
    require(m.safe(root,STORE+'/validations/'+ident+'/baseline.args.gn').read_bytes()==raw and m.safe(root,STORE+'/validations/'+ident+'/candidate.args.gn').read_bytes()==proposed,'Validation files changed')
    scratch=SRC+'/out/TOMNY_GN_Config_'+ident
    require(m.safe(root,scratch+'/args.gn').read_bytes()==proposed,'Scratch GN changed')
    m.safe(root,scratch+'/build.ninja')
    check_effective(data['effective'],changes)
    require(identity_factory(root,env_factory(root))==data['source'],'Source or toolchain changed; validate again')
    require(raw!=proposed,'No changes to apply')
    # Durable backup before changing active args. Record is local, never included by installer.
    tx=uuid.uuid4().hex; backup=path_dir(root,STORE+'/backups')/tx; backup.mkdir()
    write_new(backup/'args.gn',raw)
    meta={'schema':1,'id':tx,'validation_id':ident,'before_sha256':sha(raw),'after_sha256':sha(proposed),'base_run_id':s['run_id']}
    write_new(backup/'backup.json',json_bytes(meta))
    active=root/ACTIVE
    old_marker=m.safe(root,ACTIVE).read_bytes() if active.exists() else None
    # Marker first: a failed replacement cannot certify a build. Retain the backup.
    atomic(active,json_bytes(meta))
    try:
        require(read_active(root)==raw,'Active args changed before apply')
        atomic(m.safe(root,GN),proposed)
        require(read_active(root)==proposed,'Active args verification failed')
    except (OSError,ValueError):
        if read_active(root)==raw:
            if old_marker is None:active.unlink()
            else:atomic(active,old_marker)
        raise
    return {'status':'APPLIED_REBUILD_REQUIRED','backup_id':tx,'args_sha256':sha(proposed),'compiled':False,'license_review':'REQUIRED'}


def restore(root):
    s=idle(root,apply=True); meta=m.read_json(m.safe(root,ACTIVE));tx=meta['id']
    require(re.fullmatch('[a-f0-9]{32}',tx),'Invalid backup ID')
    folder=m.safe(root,STORE+'/backups/'+tx,directory=True)
    require(m.read_json(m.safe(root,STORE+'/backups/'+tx+'/backup.json'))==meta,'Backup metadata mismatch')
    require(s['run_id']==meta['base_run_id'],'Build changed since apply; restore through a new validated configuration instead')
    raw=read_active(root);before=m.safe(root,STORE+'/backups/'+tx+'/args.gn').read_bytes()
    require(sha(raw)==meta['after_sha256'] and sha(before)==meta['before_sha256'],'Active args or backup changed')
    parse(before);atomic(m.safe(root,GN),before);require(read_active(root)==before,'Restore verification failed')
    return {'status':'RESTORED','args_sha256':sha(before),'rebuild_required':sha(before)!=s['args_sha256'].lower(),'backup_id':tx}


def regenerate(root,run_id):
    # Called only by the worker that holds the exclusive lock, before autoninja.
    s=state(root);require(s and s.get('run_id')==run_id and s.get('status') in ('Starting','Running') and s.get('build_profile')=='universal','Worker identity mismatch')
    raw=read_active(root);require(sha(raw)==s['args_sha256'].lower(),'GN changed before generation')
    parse(raw);env=toolchain_env(root);logs=path_dir(root,'logs')/('gn-build-'+run_id);logs.mkdir()
    generate(root,m.safe(root,SRC+'/out/Release_GN_x64',directory=True),env,logs)
    require(read_active(root)==raw,'GN args changed during generation');print('GN_CONFIG: regenerated active graph',flush=True)


def parse_sets(items):
    result={}
    for item in items:
        key,sep,val=item.partition('=');require(sep and key not in result,'Invalid or duplicate override');result[key]=val
    return clean_changes(result)


def main():
    p=argparse.ArgumentParser();p.add_argument('--root',required=True,type=Path);p.add_argument('action',choices=['inspect','preview','validate','apply','restore','save-profile','load-profile','regenerate']);p.add_argument('--set',action='append',default=[]);p.add_argument('--id');p.add_argument('--name');p.add_argument('--run')
    a=p.parse_args();root=a.root.resolve();changes=parse_sets(a.set)
    if a.action=='regenerate':regenerate(root,a.run);return
    if a.action in ('inspect','preview'):result=inspect(root,changes)
    elif a.action=='load-profile':result=read_profile(root,a.name)
    elif a.action=='save-profile':result=save_profile(root,a.name,changes)
    else:
        # Attached prepared workspaces may not have a controller lock file yet.
        lock=root/'state/background-test.lock'
        if not lock.exists():
            m.safe(root,'state',directory=True)
            try:write_new(lock,b'')
            except FileExistsError:pass
        m.safe(root,'state/background-test.lock')
        with f.exclusive_worker_lock(root):
            if a.action=='validate':result=validate(root,changes)
            elif a.action=='apply':result=apply(root,a.id)
            else:result=restore(root)
    print(json.dumps(result,ensure_ascii=True),flush=True)


if __name__=='__main__':
    try:main()
    except (OSError,ValueError,TypeError,KeyError,subprocess.SubprocessError) as e:
        print('FAIL: '+str(e),file=sys.stderr,flush=True);sys.exit(1)
