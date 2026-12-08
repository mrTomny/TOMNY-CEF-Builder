# TOMNY CEF Builder

A resource-aware graphical build manager for Chromium Embedded Framework by TOMNY LABS.

[Русская версия](README_RU.md) · [User guide](USER_GUIDE.md) · [Roadmap](ROADMAP.md)

**Status: private development preview, 2026-12-08.** The current PowerShell / Windows Forms controller is being exercised on a real Windows x64 build. Source code and downloadable Builder releases are not yet imported into this repository.

Current local prototype: background builds, CPU budget and priority, progress monitoring, pause/resume controls, diagnostics and logs. The separate notification add-on and combined dark UI / cumulative progress / future-build planner patch require local validation; the combined patch is not installed on the active build.

Target: choose a compatible CEF revision, select a workspace and output directory, check prerequisites, download, compile, package and validate without monopolizing a desktop PC. Multi-version orchestration and automated packaging are planned, not operational claims.

The companion [TOMNY CEF](https://github.com/mrTomny/TOMNY-CEF) repository owns engine-specific patches and binary distributions. Builder must work independently of Genesis and never silently modify an active workspace.

See [architecture](ARCHITECTURE.md), [resource management](RESOURCE_MANAGEMENT.md), [version management](VERSION_MANAGEMENT.md) and [release checklist](RELEASE_CHECKLIST.md). Licensing decision pending.
