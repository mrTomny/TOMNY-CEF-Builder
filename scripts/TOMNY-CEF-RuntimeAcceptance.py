"""Local Windows acceptance for pinned CEF 158. No build, sandbox bypass or network."""
import ctypes
import importlib.util
from types import SimpleNamespace
from ctypes import wintypes
import os
from pathlib import Path
import subprocess
import time
import uuid

SUPPLEMENT = ('libEGL.dll', 'libGLESv2.dll')
SID = '*S-1-15-2-2:(OI)(CI)(RX)'
REQUIRED = ('cefclient.exe','cefsimple.exe','libcef.dll','chrome_elf.dll',
            'd3dcompiler_47.dll','dxcompiler.dll','v8_context_snapshot.bin',
            'vk_swiftshader.dll','vk_swiftshader_icd.json','vulkan-1.dll',
            'icudtl.dat','resources.pak','chrome_100_percent.pak','chrome_200_percent.pak')


def require(ok, message):
    if not ok:
        raise ValueError(message)


def file_ok(p):
    st = p.lstat()
    require(p.is_file() and st.st_size > 0 and not p.is_symlink() and
            not (getattr(st, 'st_file_attributes', 0) & 1024), 'Unsafe or empty file: '+str(p))


def supplement(out, stage, f):
    """Local compatibility supplement, not an upstream mandatory CEF dependency.
    Old media seal is immutable; supplement has its own source digests.
    """
    runtime=stage/'Runtime_client/Release'
    sdk=stage/'SDK_minimal/Release'
    variables=stage/'SDK_minimal/cmake/cef_variables.cmake'
    file_ok(variables)
    text=variables.read_text(encoding='utf-8')
    marker='  set(CEF_BINARY_FILES\n    chrome_elf.dll\n'
    require(text.count(marker)==1,'Unknown SDK Windows binary list')
    records={}
    for name in SUPPLEMENT:
        source=out/name;file_ok(source)
        records[name]={'bytes':source.stat().st_size,'sha256':f.sha(source)}
        for directory in (runtime,sdk):
            dest=directory/name
            if not dest.exists(): f.checked_copy(source,dest)
            file_ok(dest)
            require(f.sha(dest)==records[name]['sha256'],'Supplement mismatch: '+str(dest))
    # This SDK is Release-only. Include these files when downstream CMake copies Release binaries.
    text=text.replace(marker,marker+'    libEGL.dll\n    libGLESv2.dll\n')
    variables.write_text(text,encoding='utf-8')
    for name in REQUIRED+SUPPLEMENT: file_ok(runtime/name)
    require(any((runtime/'locales').glob('*.pak')),'Runtime locales missing')
    return records


def system_exe(name):
    return str(Path(os.environ['SystemRoot'])/'System32'/name)


def hidden_run(cmd, log, timeout=60):
    with log.open('ab') as stream:
        result=subprocess.run(cmd,stdin=subprocess.DEVNULL,stdout=stream,stderr=subprocess.STDOUT,
                              creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0),timeout=timeout)
    require(result.returncode==0,'Command failed: '+str(cmd[0])+'; see '+str(log))


def grant_lpac(directory, log):
    require(directory.is_dir(),'Missing ACL directory: '+str(directory))
    hidden_run([system_exe('icacls.exe'),str(directory),'/grant',SID],log)
    # Record the effective inherited ACL on key files; Windows names are localized.
    for name in ('libcef.dll','cefclient.exe','icudtl.dat'):
        if (directory/name).is_file(): hidden_run([system_exe('icacls.exe'),str(directory/name)],log)


def main_window(pid):
    user=ctypes.WinDLL('user32',use_last_error=True)
    cb_type=ctypes.WINFUNCTYPE(wintypes.BOOL,wintypes.HWND,wintypes.LPARAM)
    user.EnumWindows.argtypes=[cb_type,wintypes.LPARAM];user.EnumWindows.restype=wintypes.BOOL
    user.GetWindowThreadProcessId.argtypes=[wintypes.HWND,ctypes.POINTER(wintypes.DWORD)]
    user.IsWindowVisible.argtypes=[wintypes.HWND];user.IsWindowVisible.restype=wintypes.BOOL
    user.GetWindowTextW.argtypes=[wintypes.HWND,wintypes.LPWSTR,ctypes.c_int]
    user.IsHungAppWindow.argtypes=[wintypes.HWND];user.IsHungAppWindow.restype=wintypes.BOOL
    found=[]
    @cb_type
    def callback(hwnd, unused):
        owner=wintypes.DWORD();user.GetWindowThreadProcessId(hwnd,ctypes.byref(owner))
        if owner.value==pid and user.IsWindowVisible(hwnd) and not user.IsHungAppWindow(hwnd):
            title=ctypes.create_unicode_buffer(512);user.GetWindowTextW(hwnd,title,len(title))
            if 'about:blank' in title.value.lower(): found.append(int(hwnd))
        return True
    if not user.EnumWindows(callback,0): raise ctypes.WinError(ctypes.get_last_error())
    return found[0] if found else None


def close_window(hwnd):
    user=ctypes.WinDLL('user32',use_last_error=True)
    user.PostMessageW.argtypes=[wintypes.HWND,wintypes.UINT,wintypes.WPARAM,wintypes.LPARAM]
    user.PostMessageW.restype=wintypes.BOOL
    require(user.PostMessageW(hwnd,0x0010,0,0),'Cannot request CEF window close')


def smoke_once(runtime, profile, logs, attempt, timeout=180):
    # Legacy SDK/media exports use the same strict process-tree acceptance.
    spec=importlib.util.spec_from_file_location('tomny_acceptance_process',Path(__file__).with_name('TOMNY-CEF-AcceptanceProcess.py'))
    process=importlib.util.module_from_spec(spec);spec.loader.exec_module(process)
    return process.smoke(SimpleNamespace(require=require,main_window=main_window,close_window=close_window),runtime,profile,logs,attempt,timeout)


def prepare_and_smoke(root,stage,out,f):
    require(os.name=='nt','Windows interactive desktop required for Runtime acceptance')
    print('PACKAGING_STAGE: Runtime dependencies and LPAC',flush=True)
    records=supplement(out,stage,f)
    logs=root/'logs'/('runtime-acceptance-'+uuid.uuid4().hex);logs.mkdir()
    profile=logs/'profile';profile.mkdir()
    for d in (stage/'Runtime_client/Release',stage/'SDK_minimal/Release',stage/'SDK_minimal/Resources'):
        grant_lpac(d,logs/'acl.log')
    # Window creation is intentionally visible; console windows are suppressed.
    runs=[]
    for attempt in (1,2):
        print(f'PACKAGING_STAGE: Runtime smoke {attempt}/2',flush=True)
        runs.append(smoke_once(stage/'Runtime_client/Release',profile,logs,attempt))
    # Verify the source hashes again, without claiming these two files were in the original build seal.
    for name,record in records.items():
        require(f.sha(out/name)==record['sha256'],'Supplement source changed during export: '+name)
    return {'runtime_smoke':'PASS','scope':'Local Windows visible window and normal exit, two launches; not a media or SDK integration test',
            'supplemental_source_files':records,'lpac_command':'icacls <runtime> /grant '+SID,
            'lpac_note':'ACLs are not reliably preserved by ZIP or copying. Reapply on deployment. SDK CMake SET_LPAC_ACLS is available.',
            'runs':runs,'diagnostic_directory':logs.name,'playback':'NOT_TESTED','sdk_integration':'NOT_TESTED'}
