"""Independent packaging of a prepared Windows x64 CEF workspace.
Uses the checkout's make_distrib, not pinned release constants. No source edits.
"""
import argparse, datetime, hashlib, math, importlib.util, json, os, re, shutil, subprocess, sys, time, uuid, zipfile
from pathlib import Path


def load(name):
    spec=importlib.util.spec_from_file_location(name,Path(__file__).with_name(name+'.py'))
    m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m

f=load('TOMNY-CEF-Release')
a=load('TOMNY-CEF-RuntimeAcceptance')
process=load('TOMNY-CEF-AcceptanceProcess')
JOURNAL='builder-package.json'
COMPONENTS={'sdk','runtime','symbols'}
# CEF can generate these logs in its executable directory even with --log-file.
# Exact paths only: do not exempt arbitrary .log files or binary resources.
MUTABLE_LOGS=frozenset({'Runtime_client/Release/debug.log','SDK_minimal/Release/debug.log','Runtime_client/Release/console.log','SDK_minimal/Release/console.log'})
MUTABLE_LOGS_LOWER=frozenset(n.casefold() for n in MUTABLE_LOGS)


def require(ok,msg):
    if not ok: raise ValueError(msg)


def name_ok(name):
    require(isinstance(name,str) and re.fullmatch(r'[\w][\w .-]{0,95}',name) and not name.endswith((' ','.')) and not name.startswith('_incomplete') and not re.fullmatch(r'(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?',name),'Invalid release name')
    return name


def safe(p):
    require(p.exists() and not p.is_symlink() and not (getattr(p.lstat(),'st_file_attributes',0)&1024),'Missing or unsafe path: '+str(p));return p


def files(root):
    safe(root);result=[]
    for folder,dirs,names in os.walk(root,followlinks=False):
        for n in dirs+names: safe(Path(folder)/n)
        result.extend(Path(folder)/n for n in names)
    return sorted(result)


def atomic_json(path,data):
    tmp=path.with_name(path.name+'.'+uuid.uuid4().hex+'.tmp')
    try:
        f.write_json(tmp,data);os.replace(tmp,path)
    finally:
        if tmp.exists(): tmp.unlink()


class Progress:
    def __init__(self,phase,total,count):
        self.phase=phase;self.total=total;self.count=count;self.done=0;self.index=0;self.start=time.monotonic();self.last=0
    def emit(self,path,force=False):
        now=time.monotonic()
        if not force and now-self.last<.5:return
        self.last=now;elapsed=now-self.start;rate=self.done/elapsed if elapsed>=1 else 0
        eta=max(0,math.ceil((self.total-self.done)/rate)) if rate>0 and self.total>0 else -1
        print('PACK_PROGRESS '+json.dumps(dict(phase=self.phase,done=self.done,total=self.total,files=self.index,file_total=self.count,rate=round(rate),eta=eta,file=str(path)),ensure_ascii=False),flush=True)
    def chunk(self,n,p):self.done+=n;self.emit(p)
    def finish(self,p):self.index+=1;self.emit(p,self.index==self.count)


def digest(p,progress=None):
    safe(p);h=hashlib.sha256();size=p.stat().st_size
    with p.open('rb') as r:
        for b in iter(lambda:r.read(4*1024*1024),b''):
            h.update(b)
            if progress:progress.chunk(len(b),p.name)
    require(p.stat().st_size==size,'File size changed: '+str(p))
    if progress:progress.finish(p.name)
    return {'bytes':size,'sha256':h.hexdigest()}


def inventory(stage,phase='hash',exclude=(JOURNAL,'manifest.json')):
    items=[p for p in files(stage) if p.relative_to(stage).as_posix() not in exclude]
    progress=Progress(phase,sum(p.stat().st_size for p in items),len(items))
    return {p.relative_to(stage).as_posix():digest(p,progress) for p in items}


def quarantine_debug_logs(root,stage):
    # Preserve diagnostic output outside the distributable tree. Never touch
    # the source output directory or an already published release.
    candidates=[p for p in files(stage) if p.relative_to(stage).as_posix().casefold() in MUTABLE_LOGS_LOWER]
    if not candidates:return
    logs=safe(root/'logs')/('package-debug-'+uuid.uuid4().hex)
    logs.mkdir()
    for p in candidates:
        rel=p.relative_to(stage);dest=logs/rel;dest.parent.mkdir(parents=True,exist_ok=True)
        safe(p);require(p.is_file(),'Not a debug log file: '+str(p))
        p.rename(dest)
        print('PACKAGING_STAGE: preserved transient log '+str(rel)+' -> '+str(dest),flush=True)


def immutable_records(records):
    return {n:r for n,r in records.items() if n.casefold() not in MUTABLE_LOGS_LOWER}


def copy_symbols(out,stage):
    binaries={p.name for directory in (stage/'SDK_minimal/Release',stage/'Runtime_client/Release') if directory.is_dir() for p in directory.iterdir() if p.suffix.lower() in ('.dll','.exe')}
    names=sorted(p for p in out.glob('*.pdb') if p.name[:-4] in binaries);require(bool(names),'No matching PDB files')
    dest=stage/'Symbols';dest.mkdir();progress=Progress('symbols',sum(p.stat().st_size for p in names),len(names))
    for p in names:
        safe(p)
        with p.open('rb') as r,(dest/p.name).open('xb') as w:
            for b in iter(lambda:r.read(4*1024*1024),b''):
                w.write(b);progress.chunk(len(b),p.name)
        require((dest/p.name).stat().st_size==p.stat().st_size,'Copy size mismatch');progress.finish(p.name)


def git_revision(repo):
    env=os.environ.copy();env.update(GIT_OPTIONAL_LOCKS='0',DEPOT_TOOLS_UPDATE='0')
    result=subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],env=env,stderr=subprocess.STDOUT,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0)).decode('ascii').strip()
    require(re.fullmatch(r'[a-f0-9]{40}',result),'Invalid Git revision');return result


def source_info(root):
    src,cef,out=f.paths(root);state=f.read_json(root/'state/background-test.json')
    require(state.get('stage')=='Compilation' and state.get('status')=='Completed' and state.get('exit_code')==0 and state.get('active_processes')==0,'Completed idle compilation required')
    args=safe(out/'args.gn');args_hash=f.sha(args);text=args.read_text(encoding='utf-8-sig')
    require(re.search(r'(?m)^\s*target_cpu\s*=\s*"x64"\s*$',text) and re.search(r'(?m)^\s*is_debug\s*=\s*false\s*$',text),'Release x64 GN required')
    if state.get('args_sha256'):require(args_hash.lower()==state['args_sha256'].lower(),'GN arguments changed after build')
    version=dict(re.findall(r'(?m)^(MAJOR|MINOR|BUILD|PATCH)=(\d+)\s*$',safe(src/'chrome/VERSION').read_text()))
    require(len(version)==4,'Cannot detect Chromium version')
    info={'chromium_version':'.'.join(version[k] for k in ('MAJOR','MINOR','BUILD','PATCH')),'chromium_commit':git_revision(src),'cef_commit':git_revision(cef),'build_run_id':state['run_id'],'args_sha256':args_hash,'packager_sha256':f.sha(safe(cef/'tools/make_distrib.py'))}
    for field in ('chromium_commit','cef_commit','packager_sha256'):
        if state.get(field):require(state[field].lower()==info[field].lower(),'Build identity changed: '+field)
    if state.get('build_profile')=='media':
        seal=f.read_json(root/'state'/('media-result-'+state['run_id']+'.json'));require(seal['run_id']==state['run_id'] and seal['args_sha256'].lower()==args_hash.lower(),'Media seal mismatch');info['media_effective']=seal['effective'];info['sealed_files']=seal['files']
    return info


def official_pack(root,stage,kind):
    _,cef,_=f.paths(root);env=os.environ.copy();env.update(DEPOT_TOOLS_UPDATE='0',DEPOT_TOOLS_WIN_TOOLCHAIN='0',PYTHONDONTWRITEBYTECODE='1',GIT_OPTIONAL_LOCKS='0',PYTHONUTF8='1');env['PATH']=str(root/'depot_tools')+os.pathsep+env.get('PATH','')
    mode,base,expected=('minimal','SDK','SDK_minimal') if kind=='sdk' else ('client','Runtime','Runtime_client')
    print('PACKAGING_STAGE: '+kind,flush=True)
    cmd=[sys.executable,'-B',str(cef/'tools/make_distrib.py'),'--output-dir',str(stage),'--distrib-subdir',base,'--ninja-build','--x64-build','--'+mode,'--no-docs','--no-symbols','--no-archive']
    with (stage/(kind+'-packaging.log')).open('xb') as log:
        child=subprocess.Popen(cmd,cwd=cef,env=env,stdout=log,stderr=subprocess.STDOUT,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
        start=time.monotonic()
        while child.poll() is None:
            time.sleep(2)
            target=stage/expected
            if target.is_dir():
                entries=list(target.rglob('*'));count=0;size=0
                for entry in entries:
                    try:
                        if entry.is_file():size+=entry.stat().st_size;count+=1
                    except OSError:continue
                print('PACK_PROGRESS '+json.dumps(dict(phase=kind,done=size,total=0,files=count,file_total=0,rate=round(size/max(time.monotonic()-start,.001)),eta=-1,file='')),flush=True)
        require(child.returncode==0,'make_distrib failed; see '+str(log.name))
    require((stage/expected/'Release').is_dir(),'Unsupported make_distrib layout: '+expected)


def supplement(out,stage):
    # Optional local ANGLE pair, only where the actual build supplies both.
    pair=a.SUPPLEMENT
    present=[(out/n).is_file() for n in pair];require(all(present) or not any(present),'Partial ANGLE pair in output')
    if not all(present):return
    for directory in (stage/'Runtime_client/Release',stage/'SDK_minimal/Release'):
        if not directory.is_dir():continue
        for n in pair:
            target=directory/n
            if not target.exists():shutil.copy2(safe(out/n),target)
            require(f.sha(target)==f.sha(out/n),'ANGLE supplement mismatch')
    cmake=stage/'SDK_minimal/cmake/cef_variables.cmake'
    if cmake.is_file():
        text=cmake.read_text(encoding='utf-8');marker='  set(CEF_BINARY_FILES\n    chrome_elf.dll\n'
        if not all(n in text for n in pair):
            require(text.count(marker)==1 and not any(n in text for n in pair),'Unknown SDK CMake binary list; cannot safely supplement')
            cmake.write_text(text.replace(marker,marker+'    libEGL.dll\n    libGLESv2.dll\n'),encoding='utf-8')


def verify_payload(stage,out,info):
    # Compare each output binary/resource against the actual source tree, including the old media seal.
    sealed=info.get('sealed_files',{});required=[]
    for part in ('Runtime_client/Release','SDK_minimal/Release','SDK_minimal/Resources','Symbols'):
        directory=stage/part
        if not directory.is_dir():continue
        for p in files(directory):
            rel=p.relative_to(directory).as_posix();source='libcef.dll.lib' if rel=='libcef.lib' else rel
            if (out/source).is_file():required.append((p,source))
            elif p.suffix.lower() in ('.dll','.exe','.bin','.pak','.dat','.pdb','.lib'):raise ValueError('No matching build output: '+str(p))
    require(any(p.name=='libcef.dll' for p,_ in required) or (stage/'Symbols').is_dir(),'No engine output in package')
    progress=Progress('verify_payload',sum(p.stat().st_size for p,_ in required),len(required))
    for p,n in required:
        actual=digest(p,progress);expected=sealed.get(n) or digest(out/n)
        require(actual==expected,'Build output mismatch: '+str(p))
    for d in (stage/'Runtime_client/Release',stage/'SDK_minimal/Release'):
        if d.is_dir():
            for n in ('libcef.dll','chrome_elf.dll'):a.file_ok(d/n)
    if (stage/'Runtime_client').is_dir():
        for n in ('cefclient.exe','icudtl.dat','resources.pak','chrome_100_percent.pak','chrome_200_percent.pak','v8_context_snapshot.bin'):a.file_ok(stage/'Runtime_client/Release'/n)
        require(any((stage/'Runtime_client/Release/locales').rglob('*.pak')),'No Runtime locales')
        for n in ('LICENSE.txt','CREDITS.html'):a.file_ok(stage/'Runtime_client'/n)
    if (stage/'SDK_minimal').is_dir():
        for n in ('CMakeLists.txt','include/cef_app.h','Release/libcef.lib','Resources/icudtl.dat','LICENSE.txt','CREDITS.html'):a.file_ok(stage/'SDK_minimal'/n)


def create(root,name,components):
    name_ok(name);components=set(components);require(components and components<=COMPONENTS,'Select components')
    require('sdk' in components or 'runtime' in components,'Select SDK or Runtime')
    info=source_info(root);_,_,out=f.paths(root);releases=root/'releases';releases.mkdir(exist_ok=True);safe(releases)
    require(not (releases/name).exists(),'Release already exists')
    cfg=f.read_json(root/'configs/build.json');estimate=sum(p.stat().st_size for p in out.glob('*.pdb')) if 'symbols' in components else 0
    require(shutil.disk_usage(releases).free>estimate+(float(cfg['min_free_disk_gb'])+4)*1024**3,'Insufficient disk reserve')
    stage=releases/('_incomplete_universal_'+uuid.uuid4().hex);stage.mkdir();print('Staging: '+str(stage),flush=True)
    for kind in ('sdk','runtime'):
        if kind in components:official_pack(root,stage,kind)
    if 'runtime' in components and (out/'cefsimple.exe').is_file():shutil.copy2(out/'cefsimple.exe',stage/'Runtime_client/Release/cefsimple.exe')
    if 'symbols' in components:copy_symbols(out,stage)
    supplement(out,stage);quarantine_debug_logs(root,stage);verify_payload(stage,out,info)
    meta=stage/'Local-build-metadata';meta.mkdir();shutil.copy2(out/'args.gn',meta/'args.gn')
    print('PACKAGING_STAGE: build identity',flush=True)
    info2=source_info(root);require(info2==info,'Build identity changed during packaging')
    seal=info.pop('sealed_files',None)
    data={'schema':1,'name':name,'components':sorted(components),'source':info,'files':inventory(stage),'status':'PACKAGED_NOT_ACCEPTED'}
    atomic_json(stage/JOURNAL,data);print('PASS: packaged, awaiting acceptance: '+stage.name,flush=True);return stage


def recover_legacy(root,stage,name):
    # Old 0.0.9.3.4 staging lacks a checkpoint. Match it against the immutable media seal
    # and old release manifest, allowing only known packaging logs and exact CMake supplement.
    info=source_info(root);require('sealed_files' in info,'Legacy recovery requires sealed media build')
    _,_,out=f.paths(root);sealed=info['sealed_files'];verify_payload(stage,out,info)
    candidates=[]
    for p in (root/'releases').glob('*/manifest.json'):
        if p.parent.name.startswith('_incomplete'):continue
        m=f.read_json(p)
        if m.get('build_run_id')==info['build_run_id'] and m.get('args_sha256','').lower()==info['args_sha256'].lower():candidates.append((p.parent,m))
    require(len(candidates)==1,'Expected one original manifest for legacy recovery')
    base,m=candidates[0];old=immutable_records(m['files']);actual=inventory(stage)
    require(not (stage/'manifest.json').exists(),'Legacy staging has unexpected final manifest')
    ignore={'README.txt','runtime-acceptance.json','sdk-packaging.log','packaging.log','manifest.json'}
    cm='SDK_minimal/cmake/cef_variables.cmake'
    for n,record in old.items():
        if n in ignore:continue
        require(n in actual,'Missing legacy file: '+n)
        if n==cm:
            original=safe(base/n);require(digest(original)==record,'Original CMake changed')
            marker='  set(CEF_BINARY_FILES\n    chrome_elf.dll\n';text=original.read_text(encoding='utf-8');require(text.count(marker)==1,'Unknown original CMake')
            require((stage/n).read_text(encoding='utf-8')==text.replace(marker,marker+'    libEGL.dll\n    libGLESv2.dll\n'),'Unexpected CMake changes')
        else:require(actual[n]==record,'Legacy file mismatch: '+n)
    allowed={prefix+n for prefix in ('SDK_minimal/Release/','Runtime_client/Release/') for n in a.SUPPLEMENT}
    require(set(actual)-set(old)<=allowed|ignore,'Unexpected legacy files')
    require(all(actual.get(prefix+n)==digest(out/n) for prefix in ('SDK_minimal/Release/','Runtime_client/Release/') for n in a.SUPPLEMENT),'Legacy supplements changed')
    info.pop('sealed_files');data={'schema':1,'name':name,'components':['runtime','sdk','symbols'],'source':info,'files':actual,'status':'PACKAGED_NOT_ACCEPTED'}
    atomic_json(stage/JOURNAL,data);return data


def grant_utf8(directory,log):
    import ctypes
    require(os.name=='nt','Windows required for ACL and runtime acceptance')
    cp=ctypes.WinDLL('kernel32').GetOEMCP()
    commands=[[a.system_exe('icacls.exe'),str(directory),'/grant',a.SID]]
    commands.extend([a.system_exe('icacls.exe'),str(directory/n)] for n in ('libcef.dll','cefclient.exe','icudtl.dat') if (directory/n).is_file())
    for cmd in commands:
        result=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,timeout=60,creationflags=subprocess.CREATE_NO_WINDOW)
        with log.open('a',encoding='utf-8') as stream:stream.write(result.stdout.decode('cp'+str(cp),errors='replace'))
        require(result.returncode==0,'ACL command failed; see '+str(log))


def accept(root,stage_name,name):
    require(re.fullmatch(r'_incomplete_[A-Za-z0-9_]+(?: staging)?',stage_name),'Invalid staging directory');name_ok(name)
    stage=safe(safe(root/'releases')/stage_name);require(stage.is_dir(),'Not a staging directory')
    require(not (stage.parent/name).exists(),'Release exists')
    require(not (stage/'manifest.json').exists(),'Unexpected final manifest in staging')
    if (stage/'Runtime_client/Release/cefclient.exe').is_file() and os.name=='nt':
        require(not process.matching_processes(stage/'Runtime_client/Release'),'Runtime has active processes; close them before acceptance')
    quarantine_debug_logs(root,stage)
    data=f.read_json(safe(stage/JOURNAL)) if (stage/JOURNAL).exists() else recover_legacy(root,stage,name)
    require(data['schema']==1 and data['name']==name and data['status']=='PACKAGED_NOT_ACCEPTED','Staging identity mismatch')
    require(set(data['components'])<=COMPONENTS and bool(set(data['components'])&{'sdk','runtime'}),'Invalid staged components')
    for component,directory in (('sdk','SDK_minimal'),('runtime','Runtime_client'),('symbols','Symbols')):
        require((stage/directory).is_dir()==(component in data['components']),'Staging component mismatch: '+component)
    expected=immutable_records(data['files'])
    require(inventory(stage)==expected,'Staging files changed; refusing acceptance')
    if expected!=data['files']:
        data['files']=expected;atomic_json(stage/JOURNAL,data)
    logs=root/'logs'/('runtime-acceptance-'+uuid.uuid4().hex);logs.mkdir()
    runtime=stage/'Runtime_client/Release'
    for d in (runtime,stage/'SDK_minimal/Release',stage/'SDK_minimal/Resources'):
        if d.is_dir():grant_utf8(d,logs/'acl.log')
    runs=[]
    if runtime.is_dir():
        for i in (1,2):
            profile=logs/('profile-'+str(i));profile.mkdir()
            print('PACKAGING_STAGE: Runtime smoke '+str(i)+'/2 (fresh profile)',flush=True)
            runs.append(process.smoke(a,runtime,profile,logs,i))
    acceptance={'runtime_smoke':'PASS' if runs else 'NOT_TESTED','scope':'Two cold starts with separate profiles; retained-profile restart and SDK integration NOT_TESTED','runs':runs,'diagnostic_directory':logs.name,'playback':'NOT_TESTED'}
    quarantine_debug_logs(root,stage)
    require(inventory(stage)==data['files'],'Package changed during acceptance')
    # Output metadata is prepared separately so a failure remains retryable.
    report=stage/'runtime-acceptance.json';manifest=stage/'manifest.json'
    require(not report.exists() and not manifest.exists(),'Unexpected finalization files')
    try:
        f.write_json(report,acceptance)
        m={**data['source'],'name':name,'status':'packaged_runtime_accepted' if runs else 'packaged_sdk_not_runtime_tested','runtime_smoke':acceptance['runtime_smoke'],'sdk_complete':'sdk' in data['components'],'sdk_variant':'release_only_minimal' if 'sdk' in data['components'] else None,'created_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'license_review':'REQUIRED','playback':'NOT_TESTED','files':{**data['files'],report.name:digest(report),JOURNAL:digest(stage/JOURNAL)}}
        f.write_json(manifest,m);require(not (stage.parent/name).exists(),'Release appeared during acceptance')
        stage.rename(stage.parent/name)
    except Exception:
        for p in (report,manifest):
            if p.exists():p.unlink()
        raise
    final=stage.parent/name
    print('PASS: published '+str(final),flush=True)


COMPONENT_DIRS={'sdk':'SDK_minimal','runtime':'Runtime_client','symbols':'Symbols'}


def export_destination(root,destination):
    dest=Path(destination) if destination else root/'exports'
    require(dest.is_absolute(),'Export directory must be absolute')
    # Reject reparse points before resolving, including ancestor directories.
    for ancestor in reversed([dest,*dest.parents]):
        if ancestor.exists() or ancestor.is_symlink():safe(ancestor)
    dest=dest.resolve()
    releases=(root/'releases').resolve()
    require(dest!=releases and releases not in dest.parents,'Export directory must be outside releases')
    if dest==(root/'exports').resolve():dest.mkdir(exist_ok=True)
    else:require(dest.is_dir(),'Export directory does not exist')
    return safe(dest)


def archive(root,name,components=None,destination=None):
    name_ok(name);target=safe(safe(root/'releases')/name);m=f.read_json(safe(target/'manifest.json'))
    expected=m['files'];require(isinstance(expected,dict) and expected,'Empty release inventory')
    # Ignore only exact, unlisted transient logs. Listed files remain strictly checked.
    ignored=[p.relative_to(target).as_posix() for p in files(target) if p.relative_to(target).as_posix().casefold() in MUTABLE_LOGS_LOWER and p.relative_to(target).as_posix() not in expected]
    for n in ignored:print('INFO: transient log excluded: '+n,flush=True)
    actual=inventory(target,exclude=('manifest.json',*ignored))
    missing=sorted(set(expected)-set(actual));extra=sorted(set(actual)-set(expected));changed=sorted(n for n in set(expected)&set(actual) if expected[n]!=actual[n])
    if missing or extra or changed:
        for label,values in (('MISSING',missing),('EXTRA',extra),('CHANGED',changed)):
            for n in values:print(label+': '+n,flush=True)
        raise ValueError(f'Release inventory mismatch: missing={len(missing)}, extra={len(extra)}, changed={len(changed)}')
    available={k for k,d in COMPONENT_DIRS.items() if any(n.startswith(d+'/') for n in expected)}
    if components is None:selected=available
    else:
        selected=set(components);require(selected and selected<=COMPONENTS,'Select export components');require(selected<=available,'Requested component absent: '+', '.join(sorted(selected-available)))
    require(selected,'No distributable components')
    dest=export_destination(root,destination)
    # Keep old all-components CLI naming; explicit selections have distinct names.
    suffix='' if components is None else ' - '+' + '.join({'sdk':'SDK','runtime':'Runtime Client','symbols':'Symbols'}[k] for k in COMPONENT_DIRS if k in selected)
    final=dest/(name+suffix+'.zip');side=final.with_suffix('.zip.sha256')
    require(not final.exists() and not side.exists(),'Export exists: '+str(final))
    entries=[p for p in files(target) if p.relative_to(target).parts[0] in {COMPONENT_DIRS[k] for k in selected} and p.relative_to(target).as_posix().casefold() not in MUTABLE_LOGS_LOWER]
    require(entries,'No distributable components');progress=Progress('zip',sum(p.stat().st_size for p in entries),len(entries));tmp=dest/(uuid.uuid4().hex+'.tmp')
    records={}
    try:
        with zipfile.ZipFile(tmp,'x',zipfile.ZIP_DEFLATED,compresslevel=5,allowZip64=True) as z:
            for p in entries:
                rel=p.relative_to(target).as_posix();safe(p);h=hashlib.sha256();size=0
                with p.open('rb') as r,z.open(rel,'w',force_zip64=True) as w:
                    for b in iter(lambda:r.read(4*1024*1024),b''):
                        w.write(b);h.update(b);size+=len(b);progress.chunk(len(b),p.name)
                require(rel in expected and {'bytes':size,'sha256':h.hexdigest()}==expected[rel],'File changed during ZIP: '+rel)
                records[rel]=expected[rel];progress.finish(p.name)
            z.writestr('DEPLOYMENT.txt','Windows x64 CEF package. License review REQUIRED. After extraction apply LPAC read/execute ACL to the deployed runtime directory: icacls <runtime> /grant *S-1-15-2-2:(OI)(CI)(RX). Do not disable sandbox. SDK integration and playback are separate checks.\n')
            z.writestr('EXPORT_MANIFEST.json',json.dumps({'name':name,'chromium_version':m.get('chromium_version'),'components':sorted(selected),'license_review':'REQUIRED','files':records},ensure_ascii=False,indent=2))
        print('PACKAGING_STAGE: ZIP CRC',flush=True)
        with zipfile.ZipFile(tmp) as z:require(z.testzip() is None,'ZIP CRC failure')
        checksum=digest(tmp,Progress('hash',tmp.stat().st_size,1))['sha256']
        require(not final.exists() and not side.exists(),'Export appeared')
        with side.open('x',encoding='utf-8') as stream:stream.write(checksum+'  '+final.name+'\n')
        try:
            if os.name=='nt':tmp.rename(final) # Windows rename refuses an existing destination.
            else:os.link(tmp,final) # Exclusive publication on POSIX test systems.
        except Exception:side.unlink();raise
        print('PASS: local ZIP, license review REQUIRED: '+str(final),flush=True)
        return final
    finally:
        if tmp.exists():tmp.unlink()

def main():
    p=argparse.ArgumentParser();p.add_argument('--root',required=True,type=Path);p.add_argument('--action',required=True,choices=('package','accept','zip'));p.add_argument('--name',required=True);p.add_argument('--components');p.add_argument('--stage');p.add_argument('--destination');args=p.parse_args()
    try:
        root=args.root.resolve(strict=True)
        with f.exclusive_worker_lock(root):
            if args.action=='package':create(root,args.name,(args.components or 'sdk,runtime').split(','))
            elif args.action=='accept':accept(root,args.stage,args.name)
            else:archive(root,args.name,args.components.split(',') if args.components is not None else None,args.destination)
        return 0
    except Exception as e:print('FAIL: '+str(e),file=sys.stderr,flush=True);return 1

if __name__=='__main__':sys.exit(main())
