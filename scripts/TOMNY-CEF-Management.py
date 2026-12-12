"""Local GN drafts, validation, preparation and manual evidence. Never edits active GN or starts a build."""
import argparse
import datetime as dt
import hashlib
import importlib.util
import shutil
import subprocess
import json
import os
import re
import sys
import uuid
from pathlib import Path

GN = 'chromium_git/chromium/src/out/Release_GN_x64/args.gn'
FIELDS = {'target_cpu': r'"(?:x64|x86|arm64)"', 'is_debug': r'true|false',
          'is_official_build': r'true|false', 'is_component_build': r'true|false',
          'enable_widevine': r'true|false', 'proprietary_codecs': r'true|false',
          'ffmpeg_branding': r'"(?:Chromium|Chrome|ChromeOS)"'}
PROFILES = {'media': {'proprietary_codecs': 'true', 'ffmpeg_branding': '"Chrome"'},
            'baseline': {}}
TESTS = ('packaged_client', 'packaged_simple', 'https_navigation', 'h264_playback',
         'aac_playback', 'vp9_playback', 'av1_playback', 'gpu_acceleration',
         'sandbox', 'sdk_integration')
RESULTS = ('PASS', 'FAIL', 'NOT_TESTED')

def require(ok, message):
    if not ok: raise ValueError(message)

def safe(root, rel, directory=False, create=False):
    """Fixed paths or validated single-segment paths only; refuse junctions."""
    p = root
    for part in Path(rel).parts:
        require(part not in ('', '.', '..') and not any(c in part for c in ':\\/'), 'Unsafe path')
        p = p / part
        if create and not p.exists():
            p.mkdir(exist_ok=True)
        st = p.lstat()
        require(not p.is_symlink() and not (getattr(st, 'st_file_attributes', 0) & 1024), 'Reparse point refused')
    require(p.is_dir() if directory else p.is_file(), 'Wrong file type')
    return p

def digest(raw): return hashlib.sha256(raw).hexdigest()

def read_json(path): return json.loads(path.read_text(encoding='utf-8-sig'))

def current(root):
    raw = safe(root, GN).read_bytes()
    text = raw.decode('utf-8-sig')
    vals = dict.fromkeys(FIELDS, 'NOT_EXPLICIT')
    for key, pattern in FIELDS.items():
        matches = re.findall(r'^\s*' + re.escape(key) + r'\s*=\s*(.*?)\s*$', text, re.M)
        if matches:
            require(len(matches) == 1, 'Duplicate GN assignment: ' + key)
            # Refuse unsupported expressions instead of interpreting them or echoing private data.
            v = matches[0].split('#', 1)[0].strip()
            require(re.fullmatch(pattern, v) is not None, 'Unsupported GN value: ' + key)
            vals[key] = v
    return {'args_sha256': digest(raw), 'explicit_args': vals,
            'note': 'NOT_EXPLICIT is not an effective GN default.'}

def completed(root):
    state = read_json(safe(root, 'state/background-test.json'))
    require(state.get('stage') == 'Compilation' and state.get('status') == 'Completed' and state.get('exit_code') == 0 and state.get('active_processes') == 0, 'Completed build required for draft')
    rid = state.get('run_id', '')
    require(re.fullmatch('[a-f0-9]{32}', rid) is not None, 'Invalid build run ID')
    return rid

def release(root, name):
    require(re.fullmatch(r'TOMNY CEF [0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?', name) is not None, 'Invalid release name')
    raw = safe(root, 'releases/' + name + '/manifest.json').read_bytes()
    m = json.loads(raw.decode('utf-8-sig'))
    require(m.get('name') == name and isinstance(m.get('files'), dict) and bool(m['files']), 'Invalid release manifest')
    return {'release': name, 'manifest_sha256': digest(raw), 'sdk_complete': m.get('sdk_complete') is True}

def releases(root):
    folder = safe(root, 'releases', directory=True)
    results = []
    for p in sorted(folder.iterdir()):
        if re.fullmatch(r'TOMNY CEF [0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?', p.name):
            try: results.append(release(root, p.name))
            except (OSError, ValueError, TypeError): continue
    return results

def save(root, category, data):
    folder = safe(root, 'state/management/' + category, directory=True, create=True)
    ident = uuid.uuid4().hex
    data = dict(data, id=ident, created_utc=dt.datetime.now(dt.timezone.utc).isoformat())
    path = folder / (ident + '.json')
    # Publish only complete records. UUID plus exclusive creation; no existing records replaced.
    tmp = folder / (ident + '.tmp')
    try:
        with tmp.open('x', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=True, indent=2); f.flush(); os.fsync(f.fileno())
        require(not path.exists(), 'Record already exists')
        tmp.rename(path)
    finally:
        if tmp.exists(): tmp.unlink()
    return dict(data, local_file=str(path))

def draft(root, profile, name):
    require(profile in PROFILES, 'Unknown profile')
    rid = completed(root)
    baseline = release(root, name)
    before = current(root)
    values = before['explicit_args']
    require(values['target_cpu'] == '"x64"' and values['is_debug'] == 'false', 'Expected Release x64')
    changes = {key: {'before_explicit': values[key], 'proposed': value} for key,value in PROFILES[profile].items() if values[key] != value}
    return save(root, 'plans', {'schema': 1, 'kind': 'gn_draft', 'status': 'DRAFT_NOT_APPLIED', 'profile': profile,
        'base_run_id': rid, 'base_args_sha256': before['args_sha256'], **baseline,
        'changes': changes, 'gn_validation': 'NOT_RUN', 'license_review': 'REQUIRED' if profile == 'media' else 'NOT_EVALUATED',
        'note': 'No build started; effective GN values, license and playback remain unverified.'})

def check(root, ident):
    require(re.fullmatch('[a-f0-9]{32}', ident) is not None, 'Invalid plan ID')
    p = read_json(safe(root, 'state/management/plans/' + ident + '.json'))
    require(p.get('id') == ident and p.get('kind') == 'gn_draft', 'Invalid plan')
    same = current(root)['args_sha256'] == p['base_args_sha256'] and completed(root) == p['base_run_id'] and release(root,p['release'])['manifest_sha256'] == p['manifest_sha256']
    return {'id': ident, 'status': 'BASE_MATCHES' if same else 'STALE', 'applied': False, 'gn_validation': 'NOT_RUN'}

# The current build controller only understands the original and SDK sessions.
# Generate into new, dedicated output directories; never change active args or build state.
MEDIA_KEYS = ('proprietary_codecs', 'ffmpeg_branding')
PINNED = {'chromium_git/chromium/src': '5ff9b21a37fbc784561076fb23670ae4694bb605',
          'chromium_git/chromium/src/cef': '89004482e7003e635a6178275ac8c294c1512103',
          'depot_tools': '132599ebbd8d22d1b1bd5ea703a6d3bc493edd71'}

def media_candidate(raw):
    """Only simple literal GN args; refuse executable expressions, imports and duplicates."""
    text = raw.decode('utf-8-sig')
    newline = '\r\n' if '\r\n' in text else '\n'
    values = {}; lines = []
    pattern = r'([ \t]*)([A-Za-z_][A-Za-z_0-9]*)([ \t]*=[ \t]*)(true|false|-?[0-9]+|"[^"\\\r\n$]*")([ \t]*(?:#.*)?)'
    for line in text.splitlines(keepends=True):
        content = line.rstrip('\r\n'); ending = line[len(content):]
        if not content.strip() or content.lstrip().startswith('#'):
            lines.append(line); continue
        m = re.fullmatch(pattern, content)
        require(m is not None, 'Unsupported GN syntax; only literal assignments accepted')
        key = m[2]; require(key not in values, 'Duplicate GN assignment: ' + key)
        values[key] = m[4]
        if key in MEDIA_KEYS:
            require(re.fullmatch(FIELDS[key],m[4]) is not None,'Unsupported media argument: '+key)
            line = m[1]+key+m[3]+PROFILES['media'][key]+m[5]+ending
        lines.append(line)
    require(values.get('target_cpu') == '"x64"' and values.get('is_debug') == 'false', 'Release x64 required')
    require(values.get('use_remoteexec','false') == 'false', 'Remote execution not supported')
    result = ''.join(lines)
    for key in MEDIA_KEYS:
        if key not in values:
            if result and not result.endswith(('\n','\r')): result += newline
            result += key+'='+PROFILES['media'][key]+newline
    return (b'\xef\xbb\xbf' if raw.startswith(b'\xef\xbb\xbf') else b'') + result.encode('utf-8')

def effective_media(text):
    result = {}
    for key in MEDIA_KEYS:
        found = re.findall(r'^\s*'+key+r'\s*=\s*([^\r\n]+)',text,re.M)
        require(len(found)==1 and re.fullmatch(FIELDS[key],found[0].strip()) is not None, 'GN effective value missing or ambiguous: '+key)
        result[key] = found[0].strip()
    return result

def validation_inputs(root, ident):
    require(re.fullmatch('[a-f0-9]{32}',ident) is not None,'Invalid plan ID')
    plan=read_json(safe(root,'state/management/plans/'+ident+'.json'))
    require(plan.get('profile')=='media' and plan.get('status')=='DRAFT_NOT_APPLIED','Media draft required')
    require(check(root,ident)['status']=='BASE_MATCHES','Stale draft; create a new draft')
    raw=safe(root,GN).read_bytes()
    manifest=read_json(safe(root,'releases/'+plan['release']+'/manifest.json'))
    require(manifest.get('build_run_id')==completed(root),'Select the release of the latest completed build')
    expected=manifest['files']['Local-build-metadata/args.gn']['sha256']
    require(digest(raw)==expected.lower() and raw==safe(root,'releases/'+plan['release']+'/Local-build-metadata/args.gn').read_bytes(),'Active GN does not match the saved release')
    vals=current(root)['explicit_args']
    changes={k:{'before_explicit':vals[k],'proposed':v} for k,v in PROFILES['media'].items() if vals[k]!=v}
    require(plan.get('changes')==changes,'Draft changes do not match the supported profile')
    return plan,raw,media_candidate(raw)

def run_hidden(cmd, cwd, env):
    return subprocess.run(cmd,cwd=cwd,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0),check=False)

def gn_environment(root):
    require(os.name=='nt','Real GN validation requires Windows')
    cfg=read_json(safe(root,'configs/build.json'))
    require(Path(cfg['root']).resolve()==root and cfg.get('auto_clean') is False,'Invalid workspace configuration')
    require(shutil.disk_usage(root).free >= (float(cfg['min_free_disk_gb'])+2)*1024**3,'Insufficient disk reserve for validation')
    env=os.environ.copy()
    for key in ('GN_ARGUMENTS','GN_DEFINES','GN_OUT_CONFIGS','GYP_DEFINES','GYP_MSVS_OVERRIDE_PATH','GYP_MSVS_VERSION','WIN_CUSTOM_TOOLCHAIN','CEF_VCVARS','CEF_INSTALL_SYSROOT','CEF_USE_GN','SDK_ROOT','SDK_VERSION','VS_CRT_ROOT','vs2026_install'):
        env.pop(key,None)
    env.update(DEPOT_TOOLS_UPDATE='0',DEPOT_TOOLS_WIN_TOOLCHAIN='0',GIT_OPTIONAL_LOCKS='0',GIT_TERMINAL_PROMPT='0',PYTHONUNBUFFERED='1',PYTHONDONTWRITEBYTECODE='1')
    env['PATH']=str(root/'depot_tools')+os.pathsep+str(Path(sys.executable).parent)+os.pathsep+env.get('PATH','')
    vswhere=Path(os.environ['ProgramFiles(x86)'])/'Microsoft Visual Studio/Installer/vswhere.exe'
    require(vswhere.is_file(),'vswhere not found')
    vs=run_hidden([str(vswhere),'-latest','-products','*','-version','[18.0,19.0)','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath','-utf8'],root,env)
    paths=vs.stdout.decode('utf-8-sig',errors='replace').strip().splitlines()
    require(vs.returncode==0 and len(paths)==1 and (Path(paths[0])/'VC/Auxiliary/Build/vcvarsall.bat').is_file(),'VS 2026 C++ toolchain not found')
    env['vs2026_install']=paths[0]
    for rel,rev in PINNED.items():
        repo=safe(root,rel,directory=True)
        git=run_hidden(['git','-C',str(repo),'rev-parse','HEAD'],root,env)
        require(git.returncode==0 and git.stdout.decode('ascii',errors='replace').strip()==rev,'Source revision mismatch: '+rel)
    return env

def generate(root, out, env):
    src=safe(root,'chromium_git/chromium/src',directory=True)
    gn=safe(root,'chromium_git/chromium/src/buildtools/win/gn.exe')
    rel=out.relative_to(src).as_posix()
    r=run_hidden([str(gn),'gen',rel,'--fail-on-unused-args'],src,env)
    (out/'gn-gen.local.log').write_bytes(r.stdout)
    require(r.returncode==0 and (out/'build.ninja').is_file(),'GN gen failed; local log: '+str(out/'gn-gen.local.log'))
    r=run_hidden([str(gn),'args',rel,'--list','--short','--fail-on-unused-args'],src,env)
    if r.returncode!=0:
        (out/'gn-args-error.local.log').write_bytes(r.stdout)
        raise ValueError('GN args failed; local log: '+str(out/'gn-args-error.local.log'))
    return effective_media(r.stdout.decode('utf-8',errors='replace'))

def validate_media(root, ident, env_factory=gn_environment, generator=generate, progress=lambda step,total:None):
    # Called under the same exclusive worker lock as packaging. No live GN writes.
    progress(1,7)
    plan,raw,candidate=validation_inputs(root,ident)
    progress(2,7)
    env=env_factory(root)
    progress(3,7)
    run=uuid.uuid4().hex
    folder=safe(root,'chromium_git/chromium/src/out',directory=True)/('TOMNY_GN_Validate_'+run)
    folder.mkdir(); baseline=folder/'baseline'; proposed=folder/'media'
    baseline.mkdir();proposed.mkdir()
    (baseline/'args.gn').write_bytes(raw);(proposed/'args.gn').write_bytes(candidate)
    report={'kind':'gn_validation','plan_id':ident,'release':plan['release'],'base_args_sha256':digest(raw),'candidate_args_sha256':digest(candidate),'directory':str(folder),'applied':False,'compiled':False,'license_review':'REQUIRED','gn_validation':'FAIL'}
    try:
        progress(4,7)
        report['baseline_effective']=generator(root,baseline,env)
        progress(5,7)
        report['media_effective']=generator(root,proposed,env)
        progress(6,7)
        require(report['media_effective']=={k:PROFILES['media'][k] for k in MEDIA_KEYS},'Effective media arguments do not match candidate')
        require(validation_inputs(root,ident)[1:]==(raw,candidate),'Base changed during validation')
        report['gn_validation']='PASS';report['status']='VALIDATED_NOT_APPLIED'
    except (OSError,ValueError,TypeError,KeyError) as e:
        report['status']='FAILED_NOT_APPLIED';report['error']=str(e)
    report['note']='Local only. Scratch args/logs may contain private build parameters. No active args change, build or playback test.'
    progress(7,7)
    return save(root,'validations',report)

def validate_locked(root,ident,progress=lambda step,total:None):
    # Reuse the already audited Windows FileShare.None implementation.
    safe(root,'state/background-test.lock')
    tool=Path(__file__).resolve().with_name('TOMNY-CEF-Release.py')
    spec=importlib.util.spec_from_file_location('tomny_foundation',tool)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    with module.exclusive_worker_lock(root):
        return validate_media(root,ident,progress=progress)

def prepare_media(root, name, env_factory=gn_environment, progress=lambda step,total:None):
    """Prepare immutable local inputs only. Never edit live args, state or Ninja graph."""
    progress(1,5)
    require(name == 'TOMNY CEF 0.1.1', 'Select TOMNY CEF 0.1.1 for Media Foundation')
    require(not (root/'releases/TOMNY CEF 0.1.2').exists(), 'Media release already exists')
    records=safe(root,'state/management/validations',directory=True)
    candidates=[]
    for path in records.glob('*.json'):
        if not re.fullmatch(r'[a-f0-9]{32}\.json',path.name): continue
        v=read_json(safe(root,'state/management/validations/'+path.name))
        if v.get('release')==name and v.get('gn_validation')=='PASS' and v.get('status')=='VALIDATED_NOT_APPLIED':
            candidates.append((v.get('created_utc',''),path.name,v))
    require(bool(candidates),'No successful validation for selected release')
    _,filename,v=max(candidates,key=lambda x:(x[0],x[1]))
    require(v.get('id')==Path(filename).stem and v.get('kind')=='gn_validation' and v.get('applied') is False and v.get('compiled') is False,'Invalid validation record')
    progress(2,5)
    plan,raw,candidate=validation_inputs(root,v['plan_id'])
    require(plan['release']==name and v['base_args_sha256']==digest(raw) and v['candidate_args_sha256']==digest(candidate),'Validation no longer matches current configuration')
    require(v['media_effective']==PROFILES['media'],'Unexpected effective parameters')
    scratch=Path(v['directory'])
    out=safe(root,'chromium_git/chromium/src/out',directory=True)
    require(scratch.parent==out and re.fullmatch('TOMNY_GN_Validate_[a-f0-9]{32}',scratch.name) is not None,'Invalid validation directory')
    require(safe(root,'chromium_git/chromium/src/out/'+scratch.name+'/baseline/args.gn').read_bytes()==raw,'Baseline validation bytes changed')
    require(safe(root,'chromium_git/chromium/src/out/'+scratch.name+'/media/args.gn').read_bytes()==candidate,'Candidate validation bytes changed')
    progress(3,5)
    env_factory(root) # recheck pinned source revisions and free disk
    require(validation_inputs(root,v['plan_id'])[1:]==(raw,candidate),'Inputs changed while preparing')
    progress(4,5)
    folder=safe(root,'state/management/preparations',directory=True,create=True)
    ident=uuid.uuid4().hex; stage=folder/('_incomplete_'+ident); final=folder/ident
    stage.mkdir()
    report={'kind':'media_preparation','id':ident,'created_utc':dt.datetime.now(dt.timezone.utc).isoformat(),
            'status':'PREPARED_NOT_APPLIED','release':name,'target_release':'TOMNY CEF 0.1.2','validation_id':v['id'],
            'plan_id':v['plan_id'],'base_run_id':completed(root),'manifest_sha256':plan['manifest_sha256'],
            'base_args_sha256':digest(raw),'candidate_args_sha256':digest(candidate),'pinned_revisions':PINNED,
            'media_effective':v['media_effective'],'license_review':'REQUIRED','applied':False,'compiled':False,
            'note':'Local preparation only. Execution controller not yet enabled. Do not publish private args.'}
    for filename,data in [('baseline.args.gn',raw),('candidate.args.gn',candidate),('preparation.json',json.dumps(report,indent=2).encode('utf-8'))]:
        with (stage/filename).open('xb') as f:
            f.write(data);f.flush();os.fsync(f.fileno())
        require((stage/filename).read_bytes()==data,'Preparation write verification failed')
    progress(5,5)
    require(validation_inputs(root,v['plan_id'])[1:]==(raw,candidate),'Inputs changed during preparation')
    require(not final.exists(),'Preparation already exists')
    stage.rename(final)
    return dict(report,local_file=str(final/'preparation.json'))

def prepare_locked(root,name,progress=lambda step,total:None):
    safe(root,'state/background-test.lock')
    tool=Path(__file__).resolve().with_name('TOMNY-CEF-Release.py')
    spec=importlib.util.spec_from_file_location('tomny_foundation',tool)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    with module.exclusive_worker_lock(root):
        return prepare_media(root,name,progress=progress)

def emit_progress(step,total):
    print('PROGRESS '+json.dumps({'step':step,'total':total}),flush=True)

def record(root, name, test, result):
    require(test in TESTS and result in RESULTS, 'Unknown test or result')
    return save(root, 'evidence', {'schema': 1, 'kind': 'manual_observation', **release(root,name), 'test':test,'result':result,'source':'operator_reported','automatic_verification':False})

def history(root, name):
    base = release(root,name)
    folder = root/'state/management/evidence'
    rows = []
    if folder.exists():
        for p in sorted(safe(root,'state/management/evidence',directory=True).glob('*.json')):
            if not re.fullmatch('[a-f0-9]{32}\\.json', p.name): continue
            item = read_json(safe(root,'state/management/evidence/'+p.name))
            if item.get('release') == name:
                rows.append({**item,'matches_manifest':item.get('manifest_sha256')==base['manifest_sha256']})
    return sorted(rows, key=lambda x:x['created_utc'])

def main():
    ap=argparse.ArgumentParser(); ap.add_argument('--root',required=True,type=Path)
    sub=ap.add_subparsers(dest='command',required=True)
    sub.add_parser('inspect');sub.add_parser('releases')
    p=sub.add_parser('draft');p.add_argument('--profile',choices=PROFILES,required=True);p.add_argument('--release',required=True)
    p=sub.add_parser('check');p.add_argument('--id',required=True)
    p=sub.add_parser('validate-media');p.add_argument('--id',required=True);p.add_argument('--progress',action='store_true')
    p=sub.add_parser('prepare-media');p.add_argument('--release',required=True);p.add_argument('--progress',action='store_true')
    p=sub.add_parser('record');p.add_argument('--release',required=True);p.add_argument('--test',choices=TESTS,required=True);p.add_argument('--result',choices=RESULTS,required=True)
    p=sub.add_parser('history');p.add_argument('--release',required=True)
    a=ap.parse_args()
    try:
        root=a.root.resolve(strict=True)
        commands={'inspect':lambda:current(root),'releases':lambda:releases(root),'draft':lambda:draft(root,a.profile,a.release),'check':lambda:check(root,a.id),'validate-media':lambda:validate_locked(root,a.id,emit_progress if a.progress else lambda s,t:None),'prepare-media':lambda:prepare_locked(root,a.release,emit_progress if a.progress else lambda s,t:None),'record':lambda:record(root,a.release,a.test,a.result),'history':lambda:history(root,a.release)}
        result=commands[a.command]()
        print(json.dumps(result,ensure_ascii=True,indent=2)); return 1 if isinstance(result,dict) and result.get('gn_validation')=='FAIL' else 0
    except (OSError,ValueError,TypeError,KeyError,RuntimeError) as e:
        print(json.dumps({'error':str(e)},ensure_ascii=True));return 1
if __name__=='__main__': sys.exit(main())
