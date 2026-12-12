"""Local Release-only SDK snapshot for the first SDK build. No compilation or cleanup."""
import argparse
import datetime
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import uuid


def load_foundation():
    p = Path(__file__).with_name('TOMNY-CEF-Release.py')
    spec = importlib.util.spec_from_file_location('foundation', p)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


f = None
NAME = 'TOMNY CEF 0.1.1'
BASE = 'TOMNY CEF 0.1.0'
BOOTSTRAP = ('bootstrap.exe', 'bootstrapc.exe')
MEDIA_FIX = 'TOMNY CEF 0.1.2.1'


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def safe(root, rel, directory=False):
    p = root
    for part in Path(rel).parts:
        require(part not in ('', '.', '..') and not any(c in part for c in ':\\/'), 'Unsafe path')
        p = p / part
        st = p.lstat()
        require(not p.is_symlink() and not (getattr(st, 'st_file_attributes', 0) & 1024), 'Reparse point refused: ' + str(p))
    require(p.is_dir() if directory else p.is_file(), 'Invalid file type: ' + str(p))
    return p


def verified_equal(a, b):
    require(a.is_file() and b.is_file() and a.stat().st_size > 0 and f.sha(a) == f.sha(b), 'File mismatch: ' + str(b))


def preflight(root, check_git=True):
    src, cef, out = f.paths(root)
    state = f.read_json(safe(root, 'state/background-test.json'))
    require(state.get('stage') == 'Compilation' and state.get('status') == 'Completed' and state.get('exit_code') == 0 and state.get('active_processes') == 0 and state.get('build_profile') == 'sdk', 'Completed SDK build required')
    sid, rid = state.get('session_id', ''), state.get('run_id', '')
    require(all(re.fullmatch('[a-f0-9]{32}', x) for x in (sid, rid)), 'Invalid build session')
    intent = f.read_json(safe(root, 'state/sdk-' + sid + '.json'))
    require(intent.get('session_id') == sid and intent.get('profile') == 'sdk', 'SDK intent mismatch')
    require(intent.get('base_run_id') == state.get('base_run_id'), 'Base run mismatch')
    base_manifest = f.read_json(safe(root, 'releases/' + BASE + '/manifest.json'))
    require(base_manifest.get('name') == BASE and base_manifest.get('build_run_id') == intent['base_run_id'], 'Foundation identity mismatch')
    args = safe(root, 'chromium_git/chromium/src/out/Release_GN_x64/args.gn')
    base_args = safe(root, 'releases/' + BASE + '/Local-build-metadata/args.gn')
    h = f.sha(args).lower()
    require(h == state['args_sha256'].lower() == intent['args_sha256'].lower() == f.sha(base_args).lower() == base_manifest['files']['Local-build-metadata/args.gn']['sha256'].lower(), 'GN args mismatch')
    require(f.sha(cef / 'tools/make_distrib.py') == f.EXPECTED['packager_sha256'], 'Unaudited packager')
    cfg = f.read_json(safe(root, 'configs/build.json'))
    require(Path(cfg['root']).resolve() == root and cfg.get('auto_clean') is False, 'Invalid workspace configuration')
    if check_git:
        for repo, key, label in ((src, 'chromium_commit', 'chromium'), (cef, 'cef_commit', 'cef')):
            require(f.git(repo, 'rev-parse', 'HEAD').decode().strip() == f.EXPECTED[key], 'Source revision mismatch')
            prev = safe(root, 'releases/' + BASE + '/Local-build-metadata/' + label + '.tracked.patch')
            require(f.sha(prev) == base_manifest['files']['Local-build-metadata/' + label + '.tracked.patch']['sha256'].lower(), 'Foundation source diff mismatch')
            require(f.git(repo, 'diff', '--no-ext-diff', '--no-textconv', '--binary', 'HEAD', '--') == prev.read_bytes(), 'Tracked source changes differ from Foundation: ' + label)
    for n in (*f.RUNTIME, 'cefsimple.exe', 'libcef.dll.lib', *BOOTSTRAP, *f.SYMBOLS):
        q = safe(root, 'chromium_git/chromium/src/out/Release_GN_x64/' + n)
        require(q.stat().st_size > 0, 'Empty build output: ' + n)
    require(not (root / 'releases' / NAME).exists(), 'SDK release already exists')
    require(shutil.disk_usage(root).free >= 16 * 1024**3, 'At least 16 GiB free required')
    return state


def minimal(root, stage):
    _, cef, _ = f.paths(root)
    env = os.environ.copy()
    env.update(DEPOT_TOOLS_UPDATE='0', DEPOT_TOOLS_WIN_TOOLCHAIN='0', PYTHONDONTWRITEBYTECODE='1', GIT_OPTIONAL_LOCKS='0')
    env['PATH'] = str(root / 'depot_tools') + os.pathsep + env.get('PATH', '')
    cmd = [sys.executable, '-B', str(cef / 'tools/make_distrib.py'), '--output-dir', str(stage), '--distrib-subdir', 'SDK', '--ninja-build', '--x64-build', '--minimal', '--no-docs', '--no-symbols', '--no-archive']
    with (stage / 'sdk-packaging.log').open('xb') as log:
        subprocess.run(cmd, cwd=cef, env=env, stdout=log, stderr=subprocess.STDOUT, check=True, creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))


def hidden_client(root, stage):
    _,cef,_=f.paths(root)
    env=os.environ.copy()
    env.update(DEPOT_TOOLS_UPDATE='0',DEPOT_TOOLS_WIN_TOOLCHAIN='0',PYTHONDONTWRITEBYTECODE='1',GIT_OPTIONAL_LOCKS='0')
    env['PATH']=str(root/'depot_tools')+os.pathsep+env.get('PATH','')
    cmd=[sys.executable,'-B',str(cef/'tools/make_distrib.py'),'--output-dir',str(stage),'--distrib-subdir','Runtime','--ninja-build','--x64-build','--client','--no-docs','--no-symbols','--no-archive']
    with (stage/'packaging.log').open('xb') as log:
        subprocess.run(cmd,cwd=cef,env=env,stdout=log,stderr=subprocess.STDOUT,check=True,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))


def export(root, state, sdk_pack=minimal, client_pack=None, *, repack=False, acceptance=None):
    media=state.get('build_profile')=='media'
    require(not repack or media, 'Repack is supported only for the current media build')
    name=MEDIA_FIX if repack else ('TOMNY CEF 0.1.2' if media else NAME)
    base='TOMNY CEF 0.1.1' if media else BASE
    _, _, out = f.paths(root)
    releases = safe(root, 'releases', True)
    final = releases / name
    require(not final.exists(), 'Refusing overwrite')
    stage = releases / (('_incomplete_media_' if media else '_incomplete_sdk_') + uuid.uuid4().hex + ' staging')
    stage.mkdir()
    print('Staging:', stage, flush=True)
    print('PACKAGING_STAGE: SDK',flush=True)
    sdk_pack(root, stage)
    print('PACKAGING_STAGE: Runtime',flush=True)
    (client_pack or hidden_client)(root, stage)
    sdk = stage / 'SDK_minimal'
    runtime = stage / 'Runtime_client/Release'
    for n in f.RUNTIME:
        verified_equal(out / n, runtime / n)
    for n in (*BOOTSTRAP, *[x for x in f.RUNTIME if x not in ('cefclient.exe', 'chrome_100_percent.pak', 'chrome_200_percent.pak', 'resources.pak', 'icudtl.dat')]):
        verified_equal(out / n, sdk / 'Release' / n)
    verified_equal(out / 'libcef.dll.lib', sdk / 'Release/libcef.lib')
    for n in ('include/cef_app.h', 'include/cef_browser.h', 'include/cef_version.h', 'CMakeLists.txt', 'LICENSE.txt', 'CREDITS.html'):
        require((sdk / n).is_file() and (sdk / n).stat().st_size > 0, 'Missing SDK file: ' + n)
    require((sdk / 'libcef_dll').is_dir() and any((sdk / 'libcef_dll').rglob('*.cc')), 'Missing wrapper sources')
    for n in ('LICENSE.txt', 'CREDITS.html'):
        require((runtime.parent / n).is_file() and (runtime.parent / n).stat().st_size > 0, 'Missing runtime notice: ' + n)
    for n in ('chrome_100_percent.pak', 'chrome_200_percent.pak', 'resources.pak', 'icudtl.dat'):
        verified_equal(out / n, sdk / 'Resources' / n)
    locales = list((out / 'locales').rglob('*.pak'))
    require(bool(locales), 'Missing locales')
    for q in locales:
        rel = q.relative_to(out / 'locales')
        verified_equal(q, runtime / 'locales' / rel)
        verified_equal(q, sdk / 'Resources/locales' / rel)
    f.checked_copy(out / 'cefsimple.exe', runtime / 'cefsimple.exe')
    symbols = stage / 'Symbols'; symbols.mkdir()
    for n in (*f.SYMBOLS, 'bootstrap.exe.pdb', 'bootstrapc.exe.pdb'):
        if n in f.SYMBOLS or (out / n).is_file():
            print('Preserving:', n, flush=True)
            f.checked_copy(out / n, symbols / n)
    meta = stage / 'Local-build-metadata'; meta.mkdir()
    for a, b in ((out / 'args.gn', 'args.gn'), (root / 'state/background-test.json', 'build-state.json'), (root / 'configs/build.json', 'build.json'), (root / ('state/'+('media-' if media else 'sdk-') + state['session_id'] + '.json'), ('media-intent.json' if media else 'sdk-intent.json'))):
        f.checked_copy(a, meta / b)
    for label in ('chromium', 'cef'):
        patch_name = label + '.tracked.patch'
        f.checked_copy(root / 'releases' / base / 'Local-build-metadata' / patch_name, meta / patch_name)
    if media:
        from importlib.util import spec_from_file_location, module_from_spec
        spec=spec_from_file_location('media_build',Path(__file__).with_name('TOMNY-CEF-MediaBuild.py'))
        mod=module_from_spec(spec);spec.loader.exec_module(mod)
        result_path=root/'state'/('media-result-'+state['run_id']+'.json')
        result=f.read_json(result_path)
        require(result['files']==mod.inventory(root,f),'Output changed during export')
        f.checked_copy(result_path,meta/'media-result.json')
        prep=root/'state/management/preparations'/state['preparation_id']
        for n in ('preparation.json','baseline.args.gn','candidate.args.gn'):
            f.checked_copy(prep/n,meta/n)
    acceptance_result={'runtime_smoke':'NOT_TESTED','scope':'No acceptance callback'}
    if acceptance is not None:
        acceptance_result=acceptance(root, stage, out, f)
        require(acceptance_result.get('runtime_smoke')=='PASS','Runtime smoke test did not pass')
    f.write_json(stage / 'runtime-acceptance.json', acceptance_result)
    (stage / 'README.txt').write_text(name+' - local Release-only minimal SDK. SDK integration NOT TESTED. Runtime smoke: '+acceptance_result['runtime_smoke']+'. No Debug SDK. Do not publish Local-build-metadata.\n'+'After copying or extracting, reapply LPAC ACLs to deployed runtime (see runtime-acceptance.json). Do not disable sandbox.\n'+('Media GN enabled; playback NOT TESTED. License review REQUIRED before distribution.\n' if media else ''), encoding='utf-8')
    print('Calculating SHA-256 manifest...', flush=True)
    files = {q.relative_to(stage).as_posix(): {'bytes': q.stat().st_size, 'sha256': f.sha(q)} for q in sorted(stage.rglob('*')) if q.is_file()}
    if acceptance is not None:
        for n, record in acceptance_result['supplemental_source_files'].items():
            for prefix in ('Runtime_client/Release/','SDK_minimal/Release/'):
                require(files[prefix+n]==record,'Packaged supplement differs: '+prefix+n)
    if media:
        sealed=result['files']
        for n in (*f.RUNTIME,'cefsimple.exe'):
            require(files['Runtime_client/Release/'+n]==sealed[n],'Packaged runtime differs from sealed output: '+n)
        for n in (*f.SYMBOLS,'bootstrap.exe.pdb','bootstrapc.exe.pdb'):
            require(files['Symbols/'+n]==sealed[n],'Packaged symbol differs from sealed output: '+n)
        for n in (*BOOTSTRAP,*[x for x in f.RUNTIME if x not in ('cefclient.exe','chrome_100_percent.pak','chrome_200_percent.pak','resources.pak','icudtl.dat')]):
            require(files['SDK_minimal/Release/'+n]==sealed[n],'Packaged SDK differs from sealed output: '+n)
        require(files['SDK_minimal/Release/libcef.lib']==sealed['libcef.dll.lib'],'Packaged import library differs from sealed output')
        for n in ('chrome_100_percent.pak','chrome_200_percent.pak','resources.pak','icudtl.dat',*(n for n in sealed if n.startswith('locales/'))):
            require(files['SDK_minimal/Resources/'+n]==sealed[n],'Packaged resource differs from sealed output: '+n)
            if n.startswith('locales/'):
                require(files['Runtime_client/Release/'+n]==sealed[n],'Packaged locale differs from sealed output: '+n)
    f.write_json(stage / 'manifest.json', {'name': name, 'status': 'media_packaged_playback_not_tested' if media else 'sdk_packaged_integration_not_tested', **({'media_effective':result['effective'],'args_sha256':state['args_sha256'],'license_review':'REQUIRED','playback':'NOT_TESTED'} if media else {}), 'runtime_smoke': acceptance_result['runtime_smoke'], 'packaging_revision': 1 if acceptance is not None else 0, 'engine_version': '0.1.2' if media else '0.1.1', 'sdk_complete': True, 'sdk_variant': 'release_only_minimal', 'created_utc': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'chromium_version': f.EXPECTED['chromium_version'], 'chromium_commit': f.EXPECTED['chromium_commit'], 'cef_commit': f.EXPECTED['cef_commit'], 'build_run_id': state['run_id'], 'base_run_id': state['base_run_id'], 'files': files})
    require(not final.exists(), 'Release appeared during export')
    stage.rename(final)
    return final


def main():
    global f
    p = argparse.ArgumentParser(); p.add_argument('--root', required=True, type=Path); p.add_argument('--verify', action='store_true'); p.add_argument('--media', action='store_true'); p.add_argument('--repack', action='store_true'); a = p.parse_args()
    try:
        require(not a.repack or a.media, "--repack requires --media")
        f = load_foundation()
        root = a.root.resolve(strict=True)
        with f.exclusive_worker_lock(root):
            if a.media:
                spec=importlib.util.spec_from_file_location('media_build',Path(__file__).with_name('TOMNY-CEF-MediaBuild.py'))
                mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
                state=mod.package_preflight(root,f,allow_existing=a.repack)
            else:
                state = preflight(root)
            if a.verify:
                print('PASS: SDK packaging preconditions')
            else:
                spec=importlib.util.spec_from_file_location('runtime_acceptance',Path(__file__).with_name('TOMNY-CEF-RuntimeAcceptance.py'))
                acc=importlib.util.module_from_spec(spec);spec.loader.exec_module(acc)
                print('PASS: Media snapshot created:' if a.media else 'PASS: SDK snapshot created:', export(root, state, repack=a.repack, acceptance=acc.prepare_and_smoke))
        return 0
    except Exception as e:
        print('FAIL:', e, file=sys.stderr)
        print('Existing release unchanged. Incomplete staging retained if created.', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
