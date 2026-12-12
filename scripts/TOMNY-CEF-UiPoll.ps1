# Single-flight polling slot; each invocation owns its runspace on a background thread.
if(-not ('TomnyUiPoll' -as [type])){
Add-Type -ReferencedAssemblies @([System.Management.Automation.PowerShell].Assembly.Location,'System.dll','System.Core.dll') -TypeDefinition @'
using System;
using System.Threading;
using System.Management.Automation;
public sealed class TomnyUiPoll {
    readonly object gate = new object();
    bool busy, ready, closed;
    PSObject result;
    string error;
    DateTime started;
    public bool Busy { get { lock(gate) return busy; } }
    public bool Ready { get { lock(gate) return ready; } }
    public DateTime Started { get { lock(gate) return started; } }
    public string Error { get { lock(gate) return error; } }
    public bool Start(string code, object[] args) {
        lock(gate) {
            if(closed || busy || ready) return false;
            busy=true; started=DateTime.UtcNow; error=null;
        }
        try {
            Thread t=new Thread(delegate() { Work(code,args); });
            t.IsBackground=true; t.Priority=ThreadPriority.BelowNormal; t.Start();
            return true;
        } catch(Exception e) {
            lock(gate) { busy=false; error=e.Message; ready=!closed; }
            return false;
        }
    }
    void Work(string code, object[] args) {
        PSObject value=null; string failure=null;
        try {
            using(PowerShell ps=PowerShell.Create()) {
                ps.AddScript(code);
                foreach(object arg in args) ps.AddArgument(arg);
                var output=ps.Invoke();
                if(ps.Streams.Error.Count != 0) throw new InvalidOperationException(ps.Streams.Error[0].ToString());
                if(output.Count!=1) throw new InvalidOperationException("Expected exactly one polling result.");
                value=output[0];
            }
        } catch(Exception e) { failure=e.Message; }
        lock(gate) {
            busy=false;
            if(!closed) { result=value; error=failure; ready=true; }
        }
    }
    public PSObject Take() {
        lock(gate) { if(!ready) return null; var value=result; result=null; ready=false; return value; }
    }
    public void Close() {
        // Never join/stop/dispose a blocked runspace on the UI thread. No new polls.
        lock(gate) { closed=true; ready=false; result=null; }
    }
}
'@
}
