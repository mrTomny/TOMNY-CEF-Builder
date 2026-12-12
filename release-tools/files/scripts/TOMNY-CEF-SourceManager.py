"""Resolve immutable CEF source selections and bootstrap a new, isolated workspace.
Never sync, clean or alter an existing checkout. Existing Builder owns downloads.
"""
import argparse
import ast
import base64
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import urllib.request
import urllib.error
import traceback
import tempfile
import time
from urllib.parse import urlsplit

CEF = 'https://github.com/chromiumembedded/cef.git'
CHROMIUM = 'https://chromium.googlesource.com/chromium/src.git'
DEPOT = 'https://chromium.googlesource.com/chromium/tools/depot_tools.git'
RAW = 'https://raw.githubusercontent.com/chromiumembedded/cef/'
SHA = re.compile(r'[0-9a-f]{40}')
TAG = re.compile(r'refs/tags/(\d+\.\d+\.(\d+)\.\d+)')
REF = re.compile(r'refs/(?:heads|tags)/[A-Za-z0-9][A-Za-z0-9._/-]{0,127}')


_progress = False
_stage = ''


def progress(text):
    global _stage
    _stage = text
    if _progress:
        print('TOMNY_PROGRESS:'+json.dumps({'step':text}, ensure_ascii=False), file=sys.stderr, flush=True)


MAX_BYTES = 2*1024*1024
USER_AGENT = 'TOMNY-CEF-Builder/0.1.0'
_cache_notes = []


class NetworkFailure(OSError):
    def __init__(self, host, detail, fallback=True):
        super().__init__(f'{host}: {detail}')
        self.host=host
        self.fallback=fallback


class HttpsRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        require(urlsplit(newurl).scheme=='https','HTTPS redirect required')
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def open_https(request, timeout):
    return urllib.request.build_opener(HttpsRedirect()).open(request,timeout=timeout)


def transient(exc):
    if isinstance(exc, urllib.error.HTTPError):
        return exc.code in (408, 429, 500, 502, 503, 504)
    if isinstance(exc, urllib.error.URLError):
        return transient(exc.reason)
    # Certificate failures must not trigger transport fallback.
    import ssl
    if isinstance(exc, ssl.SSLError):
        return False
    return isinstance(exc, (TimeoutError, ConnectionError, OSError, subprocess.TimeoutExpired))


def network_note(text):
    if _progress:
        print('TOMNY_PROGRESS:'+json.dumps({'step': _stage+' — '+text}, ensure_ascii=False), file=sys.stderr, flush=True)


def http_bytes(url, timeout=25, limit=MAX_BYTES):
    host = urlsplit(url).hostname
    require(urlsplit(url).scheme == 'https', 'HTTPS required')
    errors = []
    for attempt in range(2):
        try:
            request = urllib.request.Request(url, headers={'User-Agent': USER_AGENT})
            with open_https(request, timeout=timeout) as response:
                require(urlsplit(response.geturl()).scheme == 'https', 'HTTPS redirect required')
                data = response.read(limit+1)
            require(0 < len(data) <= limit, 'Invalid upstream response size')
            return data
        except (OSError, subprocess.TimeoutExpired) as exc:
            errors.append(f'Python: {exc}')
            if not transient(exc):
                raise NetworkFailure(host, '; '.join(errors), fallback=not isinstance(getattr(exc,'reason',exc),__import__('ssl').SSLError)) from exc
            if attempt == 0:
                network_note(f'Повторяем запрос к {host}')
                time.sleep(1)
    curl = shutil.which('curl.exe' if os.name == 'nt' else 'curl')
    if curl:
        network_note(f'Резервное подключение curl к {host}')
        try:
            # -q first: do not inherit curlrc options such as insecure TLS.
            with tempfile.TemporaryDirectory(prefix='tomny-http-') as temp:
                output = Path(temp)/'response'
                result = subprocess.run([curl,'-q','--fail','--silent','--show-error',
                    '--location','--max-redirs','4','--proto','=https','--proto-redir','=https',
                    '--connect-timeout',str(min(15,timeout)),'--max-time',str(timeout),
                    '--max-filesize',str(limit),'--user-agent',USER_AGENT,'--output',str(output),url],
                    capture_output=True, timeout=timeout+5, creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
                if result.returncode:
                    raise OSError(f'curl {result.returncode}: '+result.stderr.decode('utf-8','replace')[-1000:])
                with output.open('rb') as stream:
                    data = stream.read(limit+1)
                require(0 < len(data) <= limit, 'Invalid upstream response size')
                return data
        except (OSError, subprocess.TimeoutExpired) as exc:
            errors.append(str(exc))
    raise NetworkFailure(host, '; '.join(errors))


def http_json(url, timeout=25):
    data = http_bytes(url,timeout)
    if data.startswith(b")]}'\n"):
        data = data[5:]
    return json.loads(data)


def cache_path():
    local = os.environ.get('LOCALAPPDATA')
    return Path(local)/'TOMNY Labs/CEF Builder/source-milestones.json' if local else None


def read_milestone_records():
    path=cache_path()
    if path is None:
        return {}
    try:
        if path.stat().st_size > MAX_BYTES:
            return {}
        data=json.loads(path.read_text(encoding='utf-8'))
        now=time.time()
        return {k:v for k,v in data.items() if k.isdigit() and isinstance(v,list) and len(v)==2
                and type(v[0]) is int and v[0]>0 and type(v[1]) in (int,float) and 0<=now-v[1]<=30*86400}
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        return {}


def read_milestones():
    return {k:v[0] for k,v in read_milestone_records().items()}


def save_milestones(mapping):
    path=cache_path()
    if path is None:
        return
    temp=None
    try:
        records=read_milestone_records()
        records.update({k:[v,time.time()] for k,v in mapping.items()})
        path.parent.mkdir(parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=path.parent,delete=False,mode='w',encoding='utf-8') as stream:
            temp=Path(stream.name)
            json.dump(records,stream)
        temp.replace(path)
    except OSError:
        pass  # optional, never changes verification outcome
    finally:
        if temp is not None:
            try: temp.unlink(missing_ok=True)
            except OSError: pass


def chromium_tag_commit(ref):
    # Query only the requested revision, not the enormous repository ref list.
    require(TAG.fullmatch(ref), 'Invalid Chromium release tag')
    data = http_json(CHROMIUM+'/+log/'+ref+'?n=1&format=JSON')
    log = data.get('log') if isinstance(data, dict) else None
    require(isinstance(log, list) and len(log)==1 and isinstance(log[0],dict), 'Invalid Chromium tag response')
    commit = log[0].get('commit')
    require(isinstance(commit,str) and SHA.fullmatch(commit), 'Invalid Chromium commit')
    return commit


def enrich_catalog(entries):
    progress('2/2 — Получаем номера поколений Chromium (необязательно)')
    try:
        rows = http_json('https://chromiumdash.appspot.com/fetch_milestones?num=200&only_branched=true', timeout=12)
        require(isinstance(rows,list), 'Invalid milestone catalog')
        mapping = {}
        for row in rows:
            if not isinstance(row,dict): continue
            branch = str(row.get('chromium_branch',''))
            major = row.get('milestone')
            if branch.isdigit() and type(major) is int and major>0:
                if branch in mapping and mapping[branch]!=major:
                    raise ValueError('Conflicting milestone mapping')
                mapping[branch]=major
        require(bool(mapping), 'Empty milestone mapping')
        saved=read_milestones(); saved.update(mapping); save_milestones(mapping)
        if any(e['branch'] not in mapping and e['branch'] in saved for e in entries):
            _cache_notes.append('Некоторые поколения взяты из сохранённых данных (до 30 дней).')
        return [dict(e, milestone=saved.get(e['branch'])) for e in entries]
    except (OSError,ValueError,TypeError):
        # Catalog enrichment is optional; no guessed version numbers.
        mapping=read_milestones()
        _cache_notes.append('ChromiumDash недоступен. Использованы сохранённые поколения (до 30 дней).' if mapping else 'ChromiumDash недоступен. Неизвестные поколения не угадываются.')
        return [dict(e,milestone=mapping.get(e['branch'])) for e in entries]


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def git(*args, timeout=90):
    env = dict(os.environ, GIT_TERMINAL_PROMPT='0', GIT_OPTIONAL_LOCKS='0')
    p = subprocess.run(['git', *map(str, args)], capture_output=True, text=True,
                       encoding='utf-8', errors='replace', env=env, timeout=timeout,
                       creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    if p.returncode:
        raise RuntimeError(f'Git exit {p.returncode}: {p.stderr[-3000:]}')
    return p.stdout.strip()


def remote_git(*args):
    for attempt in range(2):
        try:
            return git(*args)
        except (RuntimeError, subprocess.TimeoutExpired) as exc:
            message=str(exc).lower()
            retry=isinstance(exc,subprocess.TimeoutExpired) or any(x in message for x in (
                'connection reset','failed to connect','could not resolve host','timed out','early eof',
                'recv failure','http 429','http 500','http 502','http 503','http 504','remote end hung up'))
            if not retry or attempt:
                raise
            network_note('Повторяем запрос списка Git')
            time.sleep(1)


def refs(text):
    out = {}
    for line in text.splitlines():
        parts = line.split('\t')
        require(len(parts) == 2 and SHA.fullmatch(parts[0]), 'Invalid ls-remote response')
        require(parts[1] not in out, 'Duplicate remote ref')
        out[parts[1]] = parts[0]
    return out


def resolve_ref(url, ref):
    if url == CHROMIUM and TAG.fullmatch(ref):
        return chromium_tag_commit(ref)
    r = refs(remote_git('ls-remote', '--exit-code', url, ref, ref+'^{}'))
    require(ref in r, 'Remote ref not found: '+ref)
    return r.get(ref+'^{}', r[ref])


def catalog():
    r = refs(remote_git('ls-remote', '--heads', CEF))
    return [{'branch': k.rsplit('/',1)[1], 'commit': v} for k,v in sorted(r.items(),
            key=lambda kv: int(kv[0].rsplit('/',1)[1]) if kv[0].rsplit('/',1)[1].isdigit() else -1,
            reverse=True) if re.fullmatch(r'refs/heads/\d+', k)]


def remote_bytes(commit, file):
    require(SHA.fullmatch(commit), 'Invalid commit')
    require(file in ('CHROMIUM_BUILD_COMPATIBILITY.txt','tools/automate/automate-git.py'), 'Unexpected upstream file')
    try:
        return http_bytes(RAW+commit+'/'+file,timeout=25)
    except NetworkFailure as first:
        if not first.fallback:
            raise
        # The same official repository and immutable commit via GitHub Contents API.
        network_note('Резервный источник api.github.com')
        try:
            obj=http_json('https://api.github.com/repos/chromiumembedded/cef/contents/'+file+'?ref='+commit)
            require(obj.get('type')=='file' and obj.get('encoding')=='base64' and obj.get('path')==file, 'Invalid GitHub file metadata')
            data=base64.b64decode(''.join(obj['content'].split()),validate=True)
            require(0<len(data)<=MAX_BYTES and obj.get('size')==len(data),'Invalid GitHub file size')
            blob=hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
            require(blob==obj.get('sha'),'GitHub blob checksum mismatch')
            return data
        except (OSError, ValueError, TypeError, KeyError, AttributeError) as second:
            raise NetworkFailure('raw.githubusercontent.com / api.github.com', f'{first}; {second}') from second


def compatibility(data):
    d = ast.literal_eval(data.decode('utf-8-sig'))
    require(isinstance(d, dict), 'Invalid compatibility file')
    tag, depot = d.get('chromium_checkout'), d.get('depot_tools_checkout')
    require(isinstance(tag, str) and TAG.fullmatch(tag), 'Unsupported Chromium checkout: expected release tag')
    require(isinstance(depot, str) and SHA.fullmatch(depot), 'Missing pinned depot_tools commit')
    return tag, depot


def resolve(selector):
    progress('1/5 — Определяем точную ревизию CEF')
    selector = selector.strip()
    if re.fullmatch(r'\d+', selector) and not SHA.fullmatch(selector):
        selector = 'refs/heads/'+selector
    if SHA.fullmatch(selector):
        commit = selector
    else:
        require(REF.fullmatch(selector) and '..' not in selector and '//' not in selector
                and not selector.endswith(('/', '.lock', '.')), 'Use numeric branch, full refs/heads or refs/tags, or 40-character commit')
        commit = resolve_ref(CEF, selector)
    progress('2/5 — Читаем официальный файл совместимости CEF')
    raw = remote_bytes(commit, 'CHROMIUM_BUILD_COMPATIBILITY.txt')
    tag, depot = compatibility(raw)
    if re.fullmatch(r'refs/heads/\d+', selector):
        require(selector.rsplit('/',1)[1] == TAG.fullmatch(tag).group(2), 'CEF branch/Chromium build mismatch')
    progress('3/5 — Проверяем существование Chromium '+TAG.fullmatch(tag).group(1)+' в официальном репозитории')
    chromium = resolve_ref(CHROMIUM, tag)
    progress('4/5 — Получаем штатный сценарий загрузки CEF')
    automate = remote_bytes(commit, 'tools/automate/automate-git.py')
    progress('5/5 — Проверяем поддержку подготовки сборки в Builder')
    major,_,branch,_=TAG.fullmatch(tag).group(1).split('.')
    save_milestones({branch:int(major)})
    return dict(selector=selector, cef_commit=commit, cef_branch=TAG.fullmatch(tag).group(2),
                chromium_checkout=tag, chromium_commit=chromium, depot_tools_commit=depot,
                automate_sha256=hashlib.sha256(automate).hexdigest(),
                compatibility_sha256=hashlib.sha256(raw).hexdigest(),
                preparation_supported=(commit=='89004482e7003e635a6178275ac8c294c1512103' and
                    tag=='refs/tags/158.0.8127.108' and chromium=='5ff9b21a37fbc784561076fb23670ae4694bb605' and depot=='132599ebbd8d22d1b1bd5ea703a6d3bc493edd71'))


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def inspect(root):
    cfg = read_json(root/'configs/build.json')
    result = {'config': {k: cfg.get(k) for k in ('cef_branch','cef_commit','chromium_checkout','chromium_commit','depot_tools_commit')}, 'repositories': {}}
    for name, path in [('chromium',root/'chromium_git/chromium/src'),('cef',root/'chromium_git/chromium/src/cef'),('depot_tools',root/'depot_tools')]:
        if (path/'.git').exists():
            try: result['repositories'][name] = git('-C',path,'rev-parse','HEAD')
            except (RuntimeError,subprocess.TimeoutExpired) as e: result['repositories'][name] = str(e)
        else: result['repositories'][name] = 'NOT PRESENT'
    result['build_ninja_present'] = (root/'chromium_git/chromium/src/out/Release_GN_x64/build.ninja').is_file()
    return result


def new_path(active, target):
    require(target.is_absolute(), 'Absolute workspace path required')
    require(not target.exists() and not target.is_symlink(), 'Target must not exist; existing trees are never changed')
    require(target.parent.is_dir(), 'Target parent must exist')
    target = target.parent.resolve()/target.name
    active = active.resolve()
    require(target != active and active not in target.parents and target not in active.parents, 'Workspace must be separate from active root')
    if os.name == 'nt':
        require(re.fullmatch(r'[A-Za-z]:\\[A-Za-z0-9_\\.-]+', str(target)), 'Use a local ASCII path without spaces')
    return target


def check_bootstrap_space(parent, cfg):
    # 500 GiB is a planning recommendation, not a tool-bootstrap requirement.
    reserve = float(cfg['min_free_disk_gb'])
    require(math.isfinite(reserve) and reserve >= 1, 'Invalid configured disk reserve')
    free = shutil.disk_usage(parent).free / 1024**3
    require(free >= reserve, f'Резерв диска: {reserve:g} Гб; свободно: {free:.1f} Гб')
    if free < 500:
        progress(f'Свободно {free:.1f} Гб: для полной сборки рекомендуется 500 Гб; загрузка инструментов разрешена.')
    return reserve


def bootstrap_defaults():
    return dict(parallel_jobs=max(1, (os.cpu_count() or 1)//2), cpu_limit_percent=50,
                min_free_ram_gb=8, min_free_disk_gb=32, process_priority='BelowNormal')


def bootstrap(active, target, commit, expected_chromium, expected_depot, first_run=False):
    target = new_path(active, target)
    if first_run:
        require(not (active/'configs/build.json').exists(), 'First-run mode requires an unconfigured application directory')
        cfg = bootstrap_defaults()
    else:
        cfg = read_json(active/'configs/build.json')
        # Inherit the actual saved resource policy rather than stale config defaults.
        try:
            policy=read_json(active/'state/build-control-policy.json')
            jobs,cap,priority=policy.get('parallel_jobs',cfg['parallel_jobs']),policy['cpu_limit_percent'],policy['process_priority']
            if type(jobs) is int and 1<=jobs<=2147483647 and type(cap) is int and 1<=cap<=100 and priority in ('Idle','BelowNormal','Normal'):
                cfg.update(parallel_jobs=jobs,cpu_limit_percent=cap,process_priority=priority)
        except (OSError,ValueError,TypeError,KeyError,AttributeError):
            pass
    check_bootstrap_space(target.parent, cfg)
    require(SHA.fullmatch(commit) and SHA.fullmatch(expected_chromium) and SHA.fullmatch(expected_depot), 'Invalid resolved revisions')
    plan = resolve(commit)
    require(plan['chromium_commit']==expected_chromium and plan['depot_tools_commit']==expected_depot, 'Resolved revisions changed; resolve again')
    if first_run:
        require(plan['preparation_supported'], 'This version cannot be prepared for compilation by this Builder')
    raw = remote_bytes(commit, 'CHROMIUM_BUILD_COMPATIBILITY.txt')
    automate = remote_bytes(commit, 'tools/automate/automate-git.py')
    require(hashlib.sha256(raw).hexdigest()==plan['compatibility_sha256'] and hashlib.sha256(automate).hexdigest()==plan['automate_sha256'], 'Metadata changed')
    # Exclusive directory creation. A failure leaves evidence and never touches an old workspace.
    target.mkdir()
    try:
        for name in ('configs','state','logs','tests','releases','automate','depot_tools'):
            (target/name).mkdir()
        (target/'state/source-bootstrap.json').write_text(json.dumps({'status':'PREPARING','plan':plan},indent=2),encoding='utf-8')
        progress('Подготавливаем инструменты загрузки (depot_tools)')
        git('-C',target/'depot_tools','init')
        git('-C',target/'depot_tools','remote','add','origin',DEPOT)
        git('-C',target/'depot_tools','fetch','--depth=1','origin',plan['depot_tools_commit'],timeout=900)
        git('-C',target/'depot_tools','checkout','--detach',plan['depot_tools_commit'],timeout=180)
        require(git('-C',target/'depot_tools','rev-parse','HEAD')==plan['depot_tools_commit'], 'depot_tools HEAD mismatch')
        require((target/'depot_tools/gclient.bat').is_file(), 'gclient.bat missing')
        (target/'automate/automate-git.py').write_bytes(automate)
        (target/'configs/CHROMIUM_BUILD_COMPATIBILITY.txt').write_bytes(raw)
        new = {k: cfg[k] for k in ('parallel_jobs','cpu_limit_percent','min_free_ram_gb','min_free_disk_gb','process_priority')}
        new.update({k:plan[k] for k in ('cef_branch','cef_commit','chromium_checkout','chromium_commit','depot_tools_commit','automate_sha256','compatibility_sha256')})
        new.update(project='TOMNY CEF',root=str(target),architecture='x64',configuration='Release',auto_clean=False,debug_build=False)
        # Publish the ready marker before publishing the config; the config is the attach gate.
        (target/'state/source-bootstrap.json').write_text(json.dumps({'status':'READY_FOR_FETCH','plan':plan},indent=2),encoding='utf-8')
        if not first_run:
            try:
                pref=read_json(active/'state/builder-ui-network.json')
                adapter=pref.get('adapter_id')
                if isinstance(adapter,str) and re.fullmatch(r'\{?[0-9a-fA-F-]{36}\}?',adapter):
                    (target/'state/builder-ui-network.json').write_text(json.dumps({'adapter_id':adapter}),encoding='utf-8')
            except (OSError,ValueError,TypeError,AttributeError):
                pass
        pending = target/'configs/build.json.pending'
        pending.write_text(json.dumps(new,indent=2),encoding='utf-8')
        pending.replace(target/'configs/build.json')
        return {'status':'READY_FOR_FETCH','workspace':str(target),'preparation_supported':plan['preparation_supported']}
    except Exception as exc:
        # Do not delete potentially useful diagnostics or partial downloads.
        try:
            (target/'state/source-bootstrap.json').write_text(json.dumps({'status':'FAILED','plan':plan,'error':str(exc)},indent=2),encoding='utf-8')
        except OSError:
            pass
        raise RuntimeError(f'Bootstrap incomplete at {target}; do not reuse automatically. Original error follows.') from exc


def human_summary(action, data):
    """Presentation only: no changes to selection, checks or bootstrap policy."""
    def version(tag):
        return (tag or 'не указана').removeprefix('refs/tags/')

    if action == 'inspect':
        cfg = data['config']
        lines = ['Текущая рабочая среда',
                 f"Chromium: {version(cfg.get('chromium_checkout'))}",
                 f"Ветка CEF: {cfg.get('cef_branch') or 'не указана'}", '',
                 'Проверка локальных репозиториев:']
        for key, title, pin in [('chromium', 'Chromium', 'chromium_commit'),
                                ('cef', 'CEF', 'cef_commit'),
                                ('depot_tools', 'Инструменты загрузки', 'depot_tools_commit')]:
            value = data['repositories'].get(key, 'NOT PRESENT')
            expected = cfg.get(pin)
            if value == 'NOT PRESENT':
                state = 'исходники не найдены'
            elif not SHA.fullmatch(value):
                state = 'не удалось прочитать ревизию (см. технические данные)'
            elif not expected:
                state = 'найдены; эталонная ревизия не задана'
            elif expected == value:
                state = 'ревизия совпадает с настройками'
            else:
                state = 'ревизия отличается от настроек — нужна проверка'
            lines.append(f'{title}: {state}')
        lines += ['', 'Файлы для сборки: '+('найден build.ninja' if data['build_ninja_present'] else 'build.ninja пока не найден'),
                  'Проверены только наличие файлов и Git HEAD, не содержимое правок или готовность бинарников.',
                  'Ничего не изменено. Для новой версии перейдите к шагу 2.']
        return '\n'.join(lines)
    if action == 'catalog':
        return (f'Получено веток CEF: {len(data)}.\n' + ('\n'.join(_cache_notes)+'\n' if _cache_notes else '') +
                ('Выберите поколение Chromium в списке, затем нажмите «Проверить выбранную версию».\n'
                 'Номер CEF — номер ветки исходников. Поколение из ChromiumDash справочное; точную версию покажет проверка. Если поколение неизвестно, оно не угадано.' if data else
                 'Список пуст. Попробуйте обновить его или укажите точную ревизию вручную.'))
    if action == 'resolve':
        return '\n'.join(['Совместимая пара исходников найдена.',
                          f"Chromium: {version(data['chromium_checkout'])}",
                          f"Ветка CEF: {data['cef_branch']}",
                          'Инструменты загрузки: ревизия указана CEF; фактическая загрузка ещё не проверена.',
                          'Проверены официальная привязка CEF к Chromium и наличие ревизии Chromium. Это не тест компиляции, Windows или кодеков.', '',
                          ('Подготовка сборки: поддерживается текущим Builder.' if data['preparation_supported'] else
                           'Подготовка сборки: для этой версии ещё не реализована. Можно создать среду и загрузить исходники, но пока нельзя подготовить GN и собрать её штатным способом.'),
                          '', 'Для отдельной рабочей среды выберите новую папку на шаге 3. Скачивание ещё не началось.'])
    if action == 'bootstrap':
        return '\n'.join(['Новая рабочая среда создана.', f"Папка: {data['workspace']}",
                          'Инструменты загрузки подготовлены. Chromium ещё не скачан.',
                          'Откройте Builder новой среды и отдельно запустите загрузку.',
                          ('Подготовка сборки поддерживается.' if data['preparation_supported'] else
                           'Подготовка GN для этой версии пока недоступна.')])
    raise ValueError('Unknown action')


def main():
    p=argparse.ArgumentParser(); p.add_argument('--root',required=True,type=Path); p.add_argument('--ui',action='store_true'); p.add_argument('--first-run',action='store_true')
    sub=p.add_subparsers(dest='action',required=True)
    sub.add_parser('inspect'); sub.add_parser('catalog')
    r=sub.add_parser('resolve'); r.add_argument('selector')
    b=sub.add_parser('bootstrap'); b.add_argument('target',type=Path); b.add_argument('commit'); b.add_argument('chromium'); b.add_argument('depot')
    a=p.parse_args()
    global _progress, _stage
    _stage=''
    _cache_notes.clear()
    _progress=a.ui
    try:
        if a.action=='inspect': result=inspect(a.root)
        elif a.action=='catalog':
            progress('1/2 — Получаем список веток CEF')
            result=catalog()
            if a.ui: result=enrich_catalog(result)
        elif a.action=='resolve': result=resolve(a.selector)
        else: result=bootstrap(a.root,a.target,a.commit,a.chromium,a.depot,first_run=a.first_run)
        if a.ui: result = {'result': result, 'summary': human_summary(a.action, result)}
        print(json.dumps(result,ensure_ascii=False,indent=2))
    except Exception as exc:
        if not a.ui: raise
        if isinstance(exc,NetworkFailure):
            reason=f'Не удалось получить данные: {exc.host}. Проверьте интернет и повторите операцию. Подробности в техническом отчёте.'
        elif isinstance(exc,(subprocess.TimeoutExpired, TimeoutError)) or (isinstance(exc,urllib.error.URLError) and isinstance(exc.reason,TimeoutError)):
            reason='Сервер не ответил вовремя. Проверьте соединение и повторите проверку позже.'
        elif isinstance(exc,urllib.error.HTTPError):
            reason=f'Сервер вернул HTTP {exc.code}. Данные не подтверждены.'
        elif isinstance(exc, (OSError, RuntimeError)):
            reason='Не удалось получить или обработать данные. Проверьте подключение и технический отчёт.'
        else:
            reason='Полученные данные или параметры не прошли проверку. См. технический отчёт.'
        summary='Проверка не завершена. Совместимость не подтверждена.' if a.action=='resolve' else 'Операция не завершена.'
        if a.action=='bootstrap': summary+=' Частичные данные могут остаться; не используйте папку повторно автоматически.'
        print(json.dumps({'error':str(exc),'stage':_stage,'summary':summary+'\n'+_stage+'\n'+reason,'technical':traceback.format_exc()},ensure_ascii=False))
        sys.exit(1)
    finally:
        _progress=False

if __name__=='__main__':
    main()
