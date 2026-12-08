# Build and development

The current Builder prototype uses PowerShell and Windows Forms on Windows. Source import is pending; this repository is not yet runnable. Do not clone it expecting a working installer.

When importing: stage only approved controller scripts, tests, UI assets and sanitized configuration. Preserve the existing live workspace; do not point development tests at it. Use a disposable workspace for test runs.

Target prerequisite detection: Git, supported Visual Studio Build Tools, compatible Windows SDK, pinned depot_tools and upstream Python; verify requirements for the selected CEF revision rather than assume they are universal.

The controller should expose dry-run/test/status, download, prepare, compile, pause/resume and package actions with explicit exit codes. The current local UI is started with the installed TOMNY-CEF-Build.ps1 -Action UI; exact commands and paths will be documented after source import.
