# TOMNY CEF Builder 0.1.0 — GPLv3 Integration
GPL-3.0-only, © 2026 TOMNY Labs. Builder only; third-party tools and CEF/Chromium have separate licenses.

Install over the accepted local 0.1.0 Release Preparation build. Close all Builder windows. Run verify.ps1, install.ps1, launch.ps1 separately with -Root. Only scripts/TOMNY-CEF-About.ps1 changes; the EXE is unchanged. Rollback uses .builder-license-backups. Do not install on RC4 or an already patched 0.1.0. Use export-release.ps1 with a NEW Destination for the licensed release. Publish both ZIPs, LICENSE, NOTICE and SHA256SUMS.txt together at v0.1.0 after approval. Do not add files to the strict update ZIP. GPL text is included offline in About. No network/publication or engine build is performed by this patch.

Windows PowerShell 5.1 / WinForms checks run in verify and install. The full source archive contains build and export scripts; build the launcher with scripts/TOMNY-CEF-BuildLauncher.ps1 (see documentation/BUILD_FROM_SOURCE.md). No license claim is made for the engine. Full new-workspace compilation and real GitHub update remain untested. Repository history audit is pending. EXE unsigned.
