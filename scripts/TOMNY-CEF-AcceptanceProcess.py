"""Windows smoke process isolation. Job membership verified before success."""
import ctypes as c
from ctypes import wintypes as w
import subprocess, time, os, json, datetime, sys

class Accounting(c.Structure):
    _fields_=[('TotalUserTime',c.c_longlong),('TotalKernelTime',c.c_longlong),('ThisPeriodTotalUserTime',c.c_longlong),('ThisPeriodTotalKernelTime',c.c_longlong),('TotalPageFaultCount',w.DWORD),('TotalProcesses',w.DWORD),('ActiveProcesses',w.DWORD),('TotalTerminatedProcesses',w.DWORD)]
class Basic(c.Structure):
    _fields_=[('PerProcessUserTimeLimit',c.c_longlong),('PerJobUserTimeLimit',c.c_longlong),('LimitFlags',w.DWORD),('MinimumWorkingSetSize',c.c_size_t),('MaximumWorkingSetSize',c.c_size_t),('ActiveProcessLimit',w.DWORD),('Affinity',c.c_size_t),('PriorityClass',w.DWORD),('SchedulingClass',w.DWORD)]
class IO(c.Structure):
    _fields_=[(x,c.c_ulonglong) for x in ('ReadOperationCount','WriteOperationCount','OtherOperationCount','ReadTransferCount','WriteTransferCount','OtherTransferCount')]
class Extended(c.Structure):
    _fields_=[('BasicLimitInformation',Basic),('IoInfo',IO)]+[(x,c.c_size_t) for x in ('ProcessMemoryLimit','JobMemoryLimit','PeakProcessMemoryUsed','PeakJobMemoryUsed')]
class Job:
    def __init__(self):
        k=c.WinDLL('kernel32',use_last_error=True);self.k=k
        for name,args,ret in [('CreateJobObjectW',[c.c_void_p,w.LPCWSTR],w.HANDLE),('SetInformationJobObject',[w.HANDLE,c.c_int,c.c_void_p,w.DWORD],w.BOOL),('AssignProcessToJobObject',[w.HANDLE,w.HANDLE],w.BOOL),('QueryInformationJobObject',[w.HANDLE,c.c_int,c.c_void_p,w.DWORD,c.c_void_p],w.BOOL),('CloseHandle',[w.HANDLE],w.BOOL),('TerminateJobObject',[w.HANDLE,w.UINT],w.BOOL)]:
            fn=getattr(k,name);fn.argtypes=args;fn.restype=ret
        self.h=k.CreateJobObjectW(None,None)
        if not self.h:raise c.WinError(c.get_last_error())
        lim=Extended();lim.BasicLimitInformation.LimitFlags=0x2000
        try:self.check(k.SetInformationJobObject(self.h,9,c.byref(lim),c.sizeof(lim)))
        except Exception:self.close();raise
    def check(self,ok):
        if not ok:raise c.WinError(c.get_last_error())
    def assign(self,p):self.check(self.k.AssignProcessToJobObject(self.h,int(p._handle)))
    def active(self):
        a=Accounting();self.check(self.k.QueryInformationJobObject(self.h,1,c.byref(a),c.sizeof(a),None));return a.ActiveProcesses
    def close(self):
        if self.h:self.check(self.k.CloseHandle(self.h));self.h=None


class ThreadEntry(c.Structure):
    _fields_=[('dwSize',w.DWORD),('cntUsage',w.DWORD),('th32ThreadID',w.DWORD),
              ('th32OwnerProcessID',w.DWORD),('tpBasePri',w.LONG),
              ('tpDeltaPri',w.LONG),('dwFlags',w.DWORD)]


def resume_initial_thread(pid):
    """Popen closes the initial thread handle. Find it while CREATE_SUSPENDED.

    Never resume an ambiguous process, and fail closed if the API fails.
    The process must already be in its Job before calling this function.
    """
    k=c.WinDLL('kernel32',use_last_error=True)
    for name,args,ret in (
        ('CreateToolhelp32Snapshot',[w.DWORD,w.DWORD],w.HANDLE),
        ('Thread32First',[w.HANDLE,c.POINTER(ThreadEntry)],w.BOOL),
        ('Thread32Next',[w.HANDLE,c.POINTER(ThreadEntry)],w.BOOL),
        ('OpenThread',[w.DWORD,w.BOOL,w.DWORD],w.HANDLE),
        ('ResumeThread',[w.HANDLE],w.DWORD),
        ('CloseHandle',[w.HANDLE],w.BOOL)):
        fn=getattr(k,name);fn.argtypes=args;fn.restype=ret
    snap=k.CreateToolhelp32Snapshot(0x00000004,0)  # TH32CS_SNAPTHREAD
    if not snap or snap==c.c_void_p(-1).value:raise c.WinError(c.get_last_error())
    tids=[]
    try:
        entry=ThreadEntry();entry.dwSize=c.sizeof(entry)
        ok=k.Thread32First(snap,c.byref(entry))
        while ok:
            if entry.dwSize >= ThreadEntry.th32OwnerProcessID.offset+c.sizeof(w.DWORD) and entry.th32OwnerProcessID==pid:
                tids.append(entry.th32ThreadID)
            entry.dwSize=c.sizeof(entry)
            ok=k.Thread32Next(snap,c.byref(entry))
        err=c.get_last_error()
        if err!=18:raise c.WinError(err)  # ERROR_NO_MORE_FILES
    finally:k.CloseHandle(snap)
    if len(tids)!=1:raise RuntimeError(f'Expected one suspended initial thread, found {len(tids)}')
    # THREAD_SUSPEND_RESUME | THREAD_QUERY_LIMITED_INFORMATION
    k.GetProcessIdOfThread.argtypes=[w.HANDLE];k.GetProcessIdOfThread.restype=w.DWORD
    thread=k.OpenThread(0x0802,False,tids[0])
    if not thread:raise c.WinError(c.get_last_error())
    try:
        if k.GetProcessIdOfThread(thread)!=pid:raise RuntimeError('Initial thread ownership changed')
        previous=k.ResumeThread(thread)
        if previous==0xffffffff:raise c.WinError(c.get_last_error())
        if previous!=1:raise RuntimeError(f'Unexpected initial thread suspend count: {previous}')
    finally:k.CloseHandle(thread)


def matching_processes(runtime):
    # Path equality, not a global process-name kill. Check for escaped descendants.
    exe=str(runtime/'cefclient.exe');env=os.environ.copy();env['TOMNY_SMOKE_EXE']=exe
    ps=os.path.join(os.environ['SystemRoot'],'System32','WindowsPowerShell','v1.0','powershell.exe')
    cmd="$ErrorActionPreference='Stop'; @(Get-CimInstance Win32_Process -Filter \"Name='cefclient.exe'\" | Where-Object { $_.ExecutablePath -and $_.ExecutablePath -eq $env:TOMNY_SMOKE_EXE } | Select-Object -ExpandProperty ProcessId) -join ','"
    r=subprocess.run([ps,'-NoProfile','-NonInteractive','-Command',cmd],env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=30,creationflags=subprocess.CREATE_NO_WINDOW,check=True)
    return [int(x) for x in r.stdout.decode('ascii').strip().split(',') if x.strip()]


def smoke(a,runtime,profile,logs,attempt,timeout=180):
    # Keep the existing default-style smoke contract. A native Alloy smoke is
    # a separate test, not a substitute for this acceptance gate.
    args=[str(runtime/'cefclient.exe'),'--url=about:blank',f'--cache-path={profile}','--enable-logging',f'--log-file={logs}/startup-{attempt}.log','--v=1']
    start=time.monotonic();last=0;job=None;p=None;phase='preflight';primary=None
    trace=logs/f'lifecycle-{attempt}.jsonl'
    def event(kind, **fields):
        record={'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
                'elapsed_s':round(time.monotonic()-start,3),'attempt':attempt,
                'phase':phase,'event':kind,**fields}
        try:
            with trace.open('a',encoding='utf-8') as stream:
                stream.write(json.dumps(record,ensure_ascii=True)+'\n')
        except OSError as exc:
            # Never turn a diagnostic write error into a fake runtime result.
            print('SMOKE_DIAGNOSTIC_WRITE_FAILED: '+str(exc),file=sys.stderr,flush=True)
    def fail_snapshot():
        try:
            event('failure_snapshot',pid=p.pid if p is not None else None,
                  exit_code=p.poll() if p is not None else None,
                  job_active=job.active() if job is not None else None)
        except Exception as exc:
            event('snapshot_error',error=repr(exc))
    event('begin',args=args,profile=str(profile),startup_timeout_s=timeout,
          parent_close_timeout_s=30,descendant_timeout_s=30)
    try:
        existing=matching_processes(runtime)
        event('preflight_processes',pids=existing)
        a.require(not existing,'Runtime already has processes; close them before acceptance')
        phase='job_create';job=Job();window_start=time.monotonic()
        with (logs/f'console-{attempt}.log').open('xb') as stream:
            phase='spawn'
            p=subprocess.Popen(args,cwd=runtime,stdin=subprocess.DEVNULL,stdout=stream,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW | 0x00000004)  # CREATE_SUSPENDED
            event('spawned_suspended',pid=p.pid)
            phase='job_assign';job.assign(p);event('job_assigned',pid=p.pid)
            phase='resume_initial_thread';resume_initial_thread(p.pid);event('thread_resumed',pid=p.pid)
            window_start=time.monotonic()
            phase='wait_window'
            while time.monotonic()-window_start<timeout:
                a.require(p.poll() is None,'CEF exited before visible window: '+str(p.returncode))
                hwnd=a.main_window(p.pid)
                if hwnd:break
                now=time.monotonic()
                if now-last>=2:
                    print(f'SMOKE_WAIT {attempt} {max(0,int(timeout-(now-window_start)))}',flush=True);last=now
                time.sleep(.5)
            else:raise ValueError('No responsive window within timeout; see '+str(logs))
            elapsed=round(time.monotonic()-window_start,2);event('window_found',hwnd=hwnd,pid=p.pid)
            phase='recheck_window';time.sleep(2)
            # Use the refreshed HWND, not the potentially destroyed original.
            a.require(p.poll() is None,'CEF exited before window close: '+str(p.returncode))
            current_hwnd=a.main_window(p.pid)
            a.require(current_hwnd,'Window not responsive')
            event('window_rechecked',hwnd=current_hwnd,previous_hwnd=hwnd)
            phase='close_window';a.close_window(current_hwnd);event('close_requested',hwnd=current_hwnd)
            phase='wait_parent';code=p.wait(timeout=30);event('parent_exit',exit_code=code)
            a.require(code==0,'CEF close failed: '+str(code))
            phase='wait_descendants';deadline=time.monotonic()+30
            active=job.active();event('descendants_initial',active=active)
            while active and time.monotonic()<deadline:
                time.sleep(.25);active=job.active()
            event('descendants_final',active=active)
            a.require(active==0,'CEF descendants did not exit normally')
        phase='postflight';remaining=matching_processes(runtime);event('postflight_processes',pids=remaining)
        a.require(not remaining,'CEF processes remain outside Job')
        phase='checks_passed';event('checks_passed')
        return {'attempt':attempt,'window':'about:blank','seconds_to_window':elapsed,'exit_code':0,'profile':profile.name}
    except BaseException as exc:
        primary=exc;event('fail',error_type=type(exc).__name__,error=str(exc));fail_snapshot();raise
    finally:
        phase='cleanup'
        errors=[]
        if job is not None:
            try:job.close();event('job_closed')
            except Exception as exc:errors.append(exc);event('cleanup_error',operation='job_close',error=repr(exc))
        if p is not None:
            try:
                if p.poll() is None:
                    event('forced_parent_cleanup',pid=p.pid);p.kill();p.wait(timeout=30)
            except Exception as exc:errors.append(exc);event('cleanup_error',operation='parent_cleanup',error=repr(exc))
        # Never mask the primary failure with a secondary cleanup exception.
        if primary is not None and p is not None:
            try:event('failure_remaining_processes',pids=matching_processes(runtime))
            except Exception as exc:event('snapshot_error',error=repr(exc))
        if errors and primary is None:raise errors[0]
        if not errors and primary is None:event('pass')
        if errors and primary is not None and hasattr(primary,'add_note'):
            primary.add_note('Cleanup errors: '+repr(errors))
