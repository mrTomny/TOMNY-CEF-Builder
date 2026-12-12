using System;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;
[assembly: AssemblyTitle("TOMNY CEF Builder")]
[assembly: AssemblyProduct("TOMNY CEF Builder")]
[assembly: AssemblyCompany("TOMNY Labs")]
[assembly: AssemblyVersion("0.1.0.0")]
[assembly: AssemblyFileVersion("0.1.0.0")]
[assembly: AssemblyInformationalVersion("0.1.0")]
internal static class Launcher {
    // Windows command-line quoting; no cmd.exe or shell interpretation.
    internal static string Quote(string s) {
        var b = new System.Text.StringBuilder("\""); int slashes=0;
        foreach(char c in s) {
            if(c=='\\') { slashes++; continue; }
            if(c=='\"') { b.Append('\\',slashes*2+1); b.Append(c); }
            else { b.Append('\\',slashes); b.Append(c); }
            slashes=0;
        }
        b.Append('\\',slashes*2); b.Append('"'); return b.ToString();
    }
    [STAThread] private static int Main(string[] args) {
        bool test=args.Length==1 && args[0]=="--self-test";
        bool smoke=args.Length==1 && args[0]=="--first-run-self-test";
        try {
            string home=AppDomain.CurrentDomain.BaseDirectory;
            string scripts=Path.Combine(home,"scripts");
            string controller=Path.Combine(scripts,"TOMNY-CEF-Build.ps1");
            string ps=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),@"WindowsPowerShell\v1.0\powershell.exe");
            foreach(string file in new[]{controller,Path.Combine(scripts,"TOMNY-CEF-Brand.ps1"),Path.Combine(scripts,"TOMNY-CEF-About.ps1"),Path.Combine(scripts,"TOMNY-CEF-UpdateCheck.ps1"),Path.Combine(scripts,"TOMNY-CEF-Builder.ico"),ps})
                if(!File.Exists(file)) throw new FileNotFoundException("Required file missing",file);
            if(test) {
                foreach(string name in new[]{"TOMNY-CEF-About.ps1","TOMNY-CEF-AcceptanceProcess.py","TOMNY-CEF-AttachWorkspace.ps1","TOMNY-CEF-Brand.ps1","TOMNY-CEF-Build.ps1","TOMNY-CEF-Builder.ico","TOMNY-CEF-CompilationTiming.ps1","TOMNY-CEF-GnConfig.ps1","TOMNY-CEF-GnConfig.py","TOMNY-CEF-Management.ps1","TOMNY-CEF-Management.py","TOMNY-CEF-MediaBuild.py","TOMNY-CEF-Notify.ps1","TOMNY-CEF-Release.py","TOMNY-CEF-ReleaseOperation.py","TOMNY-CEF-RuntimeAcceptance.py","TOMNY-CEF-SdkRelease.py","TOMNY-CEF-SourceManager.ps1","TOMNY-CEF-SourceManager.py","TOMNY-CEF-UiPoll.ps1","TOMNY-CEF-UiSnapshot.ps1","TOMNY-CEF-Universal.py","TOMNY-CEF-UpdateCheck.ps1","TOMNY-CEF-UpdateCore.ps1","TOMNY-CEF-UpdateRunner.ps1","TOMNY-CEF-VerifyRelease.ps1","TOMNY-CEF-VerifyRelease.py"})
                    if(!File.Exists(Path.Combine(scripts,name))) return 3;
                return Environment.Is64BitProcess ? 0 : 2;
            }
            string root=home.TrimEnd(Path.DirectorySeparatorChar);
            bool choose=false;
            bool manage=args.Length==0 || (args.Length==1 && args[0]=="--choose-workspace");
            if(smoke) choose=true;
            else if(manage) { /* Default launch uses the user workspace registry. */ }
            else if(args.Length==2 && args[0]=="--root") { root=Path.GetFullPath(args[1]).TrimEnd(Path.DirectorySeparatorChar); choose=!File.Exists(Path.Combine(root,@"configs\build.json")); }
            else if(args.Length!=0) throw new ArgumentException("Usage: TOMNY CEF Builder.exe [--root <workspace> | --choose-workspace]");
            var psi=new ProcessStartInfo(ps);
            psi.Arguments="-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "+Quote(controller)+" -Action UI -Root "+Quote(root)+(choose?" -ChooseWorkspace":"")+(manage?" -ManageWorkspaces":"")+((args.Length==1 && args[0]=="--choose-workspace")?" -ForceWorkspaceManager":"")+(smoke?" -FirstRunSelfTest":"");
            psi.WorkingDirectory=home; psi.UseShellExecute=false; psi.CreateNoWindow=true;
            using(FileStream updateGate=File.Open(Path.Combine(home,".builder-update.lock"),FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.ReadWrite))
            {
                string backups=Path.Combine(home,".builder-update-backups");
                if(Directory.Exists(backups)) foreach(string dir in Directory.GetDirectories(backups)) {
                    string journal=Path.Combine(dir,"journal.json");
                    if(File.Exists(journal) && System.Text.RegularExpressions.Regex.IsMatch(File.ReadAllText(journal),@"""state""\s*:\s*""prepared"""))
                        throw new InvalidOperationException("Interrupted update. Restore from the matching update backup before starting Builder.");
                }
                using(Process child=Process.Start(psi)) { if(child==null) throw new InvalidOperationException("Cannot start Builder"); child.WaitForExit(); return child.ExitCode; }
            }
        } catch(Exception e) {
            if(!test && !smoke) MessageBox.Show("Не удалось запустить Builder. Проверьте, что архив полностью распакован и папка доступна для записи.\n\n"+e.Message,"TOMNY CEF Builder",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }
    }
}
