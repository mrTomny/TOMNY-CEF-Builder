Option Explicit
Dim shell, fs, root, controller, exe, q, rc
Set shell = CreateObject("WScript.Shell")
Set fs = CreateObject("Scripting.FileSystemObject")
root = fs.GetParentFolderName(fs.GetParentFolderName(WScript.ScriptFullName))
controller = fs.BuildPath(root, "scripts\TOMNY-CEF-Build.ps1")
exe = shell.ExpandEnvironmentStrings("%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")
If Not fs.FileExists(controller) Or Not fs.FileExists(exe) Then
    MsgBox "Builder or Windows PowerShell not found.", 16, "TOMNY CEF Builder"
    WScript.Quit 1
End If
q = Chr(34)
shell.CurrentDirectory = root
If fs.FileExists(fs.BuildPath(root, "TOMNY CEF Builder.exe")) Then
    rc = shell.Run(q & fs.BuildPath(root, "TOMNY CEF Builder.exe") & q, 0, False)
    WScript.Quit rc
End If
rc = shell.Run(q & exe & q & " -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " & q & controller & q & " -Action UI -Root " & q & root & q, 0, False)
WScript.Quit rc
