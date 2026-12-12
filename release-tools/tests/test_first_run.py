"""Offline first-workspace contract tests. No external Git or network calls."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

module_path = Path(sys.argv.pop(1)).resolve()
spec = importlib.util.spec_from_file_location('source_manager', module_path)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

CEF = '89004482e7003e635a6178275ac8c294c1512103'
CHROMIUM = '5ff9b21a37fbc784561076fb23670ae4694bb605'
DEPOT = '132599ebbd8d22d1b1bd5ea703a6d3bc493edd71'
RAW = ("{'chromium_checkout': 'refs/tags/158.0.8127.108', "
       "'depot_tools_checkout': '%s'}" % DEPOT).encode()
AUTOMATE = b'# offline automation fixture\n'
PLAN = dict(selector=CEF, cef_commit=CEF, cef_branch='8127',
            chromium_checkout='refs/tags/158.0.8127.108', chromium_commit=CHROMIUM,
            depot_tools_commit=DEPOT, automate_sha256=hashlib.sha256(AUTOMATE).hexdigest(),
            compatibility_sha256=hashlib.sha256(RAW).hexdigest(), preparation_supported=True)

class FirstRunTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='TOMNY_RC2_')
        self.addCleanup(self.tmp.cleanup)
        self.parent = Path(self.tmp.name).resolve()
        self.app = self.parent/'app'
        self.app.mkdir()
        self.target = self.parent/'new_workspace'
        self.addCleanup(patch.stopall)
        patch.object(m, 'check_bootstrap_space', return_value=32).start()
        patch.object(m, 'resolve', return_value=dict(PLAN)).start()
        patch.object(m, 'remote_bytes', side_effect=lambda c, f: RAW if f=='CHROMIUM_BUILD_COMPATIBILITY.txt' else AUTOMATE).start()
        self.git = patch.object(m, 'git', side_effect=self.fake_git).start()

    def fake_git(self,*args,**kwargs):
        if args[-2:] == ('rev-parse','HEAD'):
            return DEPOT
        if 'checkout' in args:
            (Path(args[1])/'gclient.bat').write_text('fixture only',encoding='utf-8')
        return ''

    def create(self,first=True, target=None, chromium=CHROMIUM):
        return m.bootstrap(self.app,target or self.target,CEF,chromium,DEPOT,first_run=first)

    def test_new_workspace_without_config(self):
        result=self.create()
        self.assertEqual(result['status'],'READY_FOR_FETCH')
        cfg=json.loads((self.target/'configs/build.json').read_text(encoding='utf-8'))
        self.assertEqual(cfg['root'],str(self.target))
        self.assertEqual(cfg['chromium_commit'],CHROMIUM)
        self.assertEqual(cfg['cef_commit'],CEF)
        self.assertFalse(cfg['auto_clean'])
        self.assertGreaterEqual(cfg['parallel_jobs'],1)
        self.assertFalse((self.app/'configs').exists())
        self.assertFalse((self.target/'chromium_git').exists())
        self.assertTrue((self.target/'automate/automate-git.py').is_file())
        self.assertEqual(json.loads((self.target/'state/source-bootstrap.json').read_text())['status'],'READY_FOR_FETCH')

    def test_existing_target_rejected(self):
        self.target.mkdir(); sentinel=self.target/'sentinel'; sentinel.write_text('keep')
        with self.assertRaises(ValueError): self.create()
        self.assertEqual(sentinel.read_text(),'keep'); self.git.assert_not_called()

    def test_inside_application_rejected(self):
        with self.assertRaises(ValueError): self.create(target=self.app/'child')
        self.git.assert_not_called()

    def test_other_revision_not_preparable(self):
        m.resolve.return_value=dict(PLAN,preparation_supported=False)
        with self.assertRaises(ValueError): self.create()
        self.assertFalse(self.target.exists()); self.git.assert_not_called()

    def test_pin_mismatch(self):
        with self.assertRaises(ValueError): self.create(chromium='a'*40)
        self.assertFalse(self.target.exists()); self.git.assert_not_called()

    def test_no_config_in_legacy_mode(self):
        with self.assertRaises(FileNotFoundError): self.create(first=False)
        self.assertFalse(self.target.exists())

    def test_failed_tools_checkout_no_attach_config(self):
        self.git.side_effect=RuntimeError('simulated fetch failure')
        with self.assertRaises(RuntimeError): self.create()
        self.assertFalse((self.target/'configs/build.json').exists())
        self.assertEqual(json.loads((self.target/'state/source-bootstrap.json').read_text())['status'],'FAILED')

    def test_existing_workspace_policy_preserved(self):
        (self.app/'configs').mkdir()
        config=self.app/'configs/build.json'
        old=dict(m.bootstrap_defaults(),parallel_jobs=7,cpu_limit_percent=35,min_free_ram_gb=10)
        config.write_text(json.dumps(old),encoding='utf-8')
        before=config.read_bytes()
        with self.assertRaises(ValueError): self.create()
        self.create(first=False)
        cfg=json.loads((self.target/'configs/build.json').read_text())
        self.assertEqual(cfg['parallel_jobs'],7)
        self.assertEqual(cfg['cpu_limit_percent'],35)
        self.assertEqual(config.read_bytes(),before)

    def test_default_resources(self):
        with patch.object(os,'cpu_count',return_value=1):
            self.assertEqual(m.bootstrap_defaults()['parallel_jobs'],1)
        with patch.object(os,'cpu_count',return_value=12):
            self.assertEqual(m.bootstrap_defaults()['parallel_jobs'],6)

    def test_saved_policy_and_adapter_inherited(self):
        (self.app/'configs').mkdir(); (self.app/'state').mkdir()
        (self.app/'configs/build.json').write_text(json.dumps(m.bootstrap_defaults()))
        policy={'parallel_jobs':3,'cpu_limit_percent':25,'process_priority':'Idle'}
        (self.app/'state/build-control-policy.json').write_text(json.dumps(policy))
        pref={'adapter_id':'{12345678-1234-1234-1234-123456789abc}','extra':'do not copy'}
        (self.app/'state/builder-ui-network.json').write_text(json.dumps(pref))
        self.create(first=False)
        cfg=json.loads((self.target/'configs/build.json').read_text())
        self.assertEqual({k:cfg[k] for k in policy},policy)
        self.assertEqual(json.loads((self.target/'state/builder-ui-network.json').read_text()),{'adapter_id':pref['adapter_id']})


class NetworkTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.cache=Path(self.tmp.name)/'cache.json'
        self.addCleanup(patch.stopall)
        patch.object(m,'cache_path',return_value=self.cache).start()
        patch.object(m.time,'sleep').start()
        m._cache_notes.clear()

    def response(self, data=b'hello'):
        from unittest.mock import MagicMock
        r=MagicMock();r.__enter__.return_value=r;r.geturl.return_value='https://example.com/file';r.read.return_value=data
        return r

    def test_reset_retry(self):
        with patch.object(m,'open_https',side_effect=[ConnectionResetError('reset'),self.response()]) as req:
            self.assertEqual(m.http_bytes('https://example.com/file'),b'hello');self.assertEqual(req.call_count,2)

    def test_curl_fallback(self):
        def curl(args,**kw):
            Path(args[args.index('--output')+1]).write_bytes(b'curl data')
            self.assertEqual(args[1],'-q'); self.assertNotIn('-k',args);self.assertIn('=https',args)
            return m.subprocess.CompletedProcess(args,0,b'',b'')
        with patch.object(m,'open_https',side_effect=TimeoutError('timeout')),patch.object(m.shutil,'which',return_value='curl.exe'),patch.object(m.subprocess,'run',side_effect=curl):
            self.assertEqual(m.http_bytes('https://example.com/file'),b'curl data')

    def test_tls_failure_no_curl(self):
        import ssl
        with patch.object(m,'open_https',side_effect=ssl.SSLCertVerificationError('certificate')),patch.object(m.shutil,'which') as curl:
            with self.assertRaises(m.NetworkFailure):m.http_bytes('https://example.com/file')
            curl.assert_not_called()

    def test_api_fallback(self):
        import base64
        obj={'type':'file','encoding':'base64','path':'CHROMIUM_BUILD_COMPATIBILITY.txt','content':base64.b64encode(RAW).decode(),'size':len(RAW),'sha':hashlib.sha1(b'blob '+str(len(RAW)).encode()+b'\0'+RAW).hexdigest()}
        with patch.object(m,'http_bytes',side_effect=m.NetworkFailure('raw.githubusercontent.com','reset')),patch.object(m,'http_json',return_value=obj) as api:
            self.assertEqual(m.remote_bytes(CEF,obj['path']),RAW)
            self.assertIn('?ref='+CEF,api.call_args.args[0])
            obj['sha']='a'*40
            with self.assertRaises(m.NetworkFailure):m.remote_bytes(CEF,obj['path'])

    def test_no_api_on_certificate_failure(self):
        with patch.object(m,'http_bytes',side_effect=m.NetworkFailure('raw.githubusercontent.com','certificate',fallback=False)),patch.object(m,'http_json') as api:
            with self.assertRaises(m.NetworkFailure):m.remote_bytes(CEF,'CHROMIUM_BUILD_COMPATIBILITY.txt')
            api.assert_not_called()

    def test_cache_catalog(self):
        entries=[{'branch':'8127','commit':CEF},{'branch':'8195','commit':'a'*40}]
        with patch.object(m,'http_json',return_value=[{'chromium_branch':'8127','milestone':158}]):
            self.assertEqual(m.enrich_catalog(entries)[0]['milestone'],158)
        with patch.object(m,'http_json',side_effect=OSError('offline')):
            result=m.enrich_catalog(entries);self.assertEqual(result[0]['milestone'],158);self.assertIsNone(result[1]['milestone'])
            self.assertIn('сохранённые',m.human_summary('catalog',result))

    def test_expired_and_invalid_cache(self):
        self.cache.write_text(json.dumps({'8127':[158,m.time.time()-31*86400],'8195':['bad',m.time.time()]}))
        self.assertEqual(m.read_milestones(),{})
        self.cache.write_text('bad json');self.assertEqual(m.read_milestones(),{})

    def test_git_retry(self):
        with patch.object(m,'git',side_effect=[RuntimeError('connection reset'),'refs']) as git:
            self.assertEqual(m.remote_git('ls-remote','url'),'refs');self.assertEqual(git.call_count,2)
        with patch.object(m,'git',side_effect=RuntimeError('not found')) as git:
            with self.assertRaises(RuntimeError):m.remote_git('ls-remote','url')
            self.assertEqual(git.call_count,1)

    def test_oversize_response_not_accepted(self):
        with patch.object(m,'open_https',return_value=self.response(b'abc')):
            with self.assertRaises(ValueError):m.http_bytes('https://example.com/file',limit=2)

    def test_http_redirect_rejected(self):
        with self.assertRaises(ValueError):m.HttpsRedirect().redirect_request(None,None,302,'',{},'http://example.com')

if __name__=='__main__':
    unittest.main(verbosity=2)
