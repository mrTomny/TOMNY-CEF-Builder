# TOMNY LABS - local Foundation archive. No compilation or source edits.
import argparse
import contextlib
import ctypes
import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import uuid

EXPECTED = {'run_id': 'b332c8b61bd14439b5012bd73d3ef1da', 'cef_commit': '89004482e7003e635a6178275ac8c294c1512103', 'chromium_commit': '5ff9b21a37fbc784561076fb23670ae4694bb605', 'chromium_version': '158.0.8127.108', 'packager_sha256': '2b607c57a805e8148ea79c141f92210b01770a86cb0d960bd506e58801a00626', 'args_sha256': '5cc2757595275c063a47adc9b990cc274e103fde6dc9b3e47e225192eed43232', 'sizes': {'libcef.dll': 475182592, 'libcef.dll.lib': 68662, 'libcef.dll.pdb': 6929022976, 'cefclient.exe': 4165632, 'cefsimple.exe': 2875904, 'cefclient.exe.pdb': 85000192, 'cefsimple.exe.pdb': 73039872, 'chrome_elf.dll': 2101248, 'd3dcompiler_47.dll': 4753864, 'dxcompiler.dll': 25443840, 'v8_context_snapshot.bin': 3034360, 'vk_swiftshader.dll': 5940736, 'vk_swiftshader_icd.json': 106, 'vulkan-1.dll': 1011200, 'chrome_100_percent.pak': 577271, 'chrome_200_percent.pak': 934801, 'resources.pak': 28206141, 'icudtl.dat': 10824576, 'chrome_elf.dll.pdb': 67084288, 'dxcompiler.dll.pdb': 196861952, 'vk_swiftshader.dll.pdb': 65912832, 'vulkan-1.dll.pdb': 10149888}}
RELEASE_NAME = "TOMNY CEF 0.1.0"
RUNTIME = ("chrome_elf.dll", "d3dcompiler_47.dll", "dxcompiler.dll", "libcef.dll", "v8_context_snapshot.bin", "vk_swiftshader.dll", "vk_swiftshader_icd.json", "vulkan-1.dll", "chrome_100_percent.pak", "chrome_200_percent.pak", "resources.pak", "icudtl.dat", "cefclient.exe")
SYMBOLS = ("libcef.dll.pdb", "cefclient.exe.pdb", "cefsimple.exe.pdb", "chrome_elf.dll.pdb", "dxcompiler.dll.pdb", "vk_swiftshader.dll.pdb", "vulkan-1.dll.pdb")

def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))

def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

def require(condition, message):
    if not condition:
        raise RuntimeError(message)

def paths(root):
    src = root / "chromium_git/chromium/src"
    return src, src / "cef", src / "out/Release_GN_x64"

def git(root, *args):
    env = os.environ.copy()
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["DEPOT_TOOLS_UPDATE"] = "0"
    return subprocess.check_output(["git", "-C", str(root), *args], stderr=subprocess.STDOUT, env=env)

@contextlib.contextmanager
def exclusive_worker_lock(root):
    # Same exclusive sharing contract as .NET FileShare.None in Builder.
    # OPEN_EXISTING: verification never creates or removes a lock file.
    require(os.name == "nt", "This action requires Windows")
    from ctypes import wintypes
    k = ctypes.WinDLL("kernel32", use_last_error=True)
    k.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    k.CreateFileW.restype = wintypes.HANDLE
    k.CloseHandle.argtypes = [wintypes.HANDLE]
    k.CloseHandle.restype = wintypes.BOOL
    handle = k.CreateFileW(str(root / "state/background-test.lock"), 0xC0000000, 0, None, 3, 0x80, None)
    if handle == ctypes.c_void_p(-1).value or handle is None:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        yield
    finally:
        k.CloseHandle(handle)

def preflight(root, check_git=True):
    src, cef, out = paths(root)
    state = read_json(root / "state/background-test.json")
    cfg = read_json(root / "configs/build.json")
    require(Path(cfg["root"]).resolve() == root, "Configuration root mismatch")
    require(state.get("stage") == "Compilation" and state.get("status") == "Completed" and state.get("exit_code") == 0 and state.get("active_processes") == 0, "Compilation must be completed successfully")
    require(state.get("run_id") == EXPECTED["run_id"], "Not the audited Foundation build session")
    require(cfg.get("auto_clean") is False, "auto_clean must remain false")
    require(cfg.get("cef_commit") == EXPECTED["cef_commit"], "CEF configuration mismatch")
    require(sha(out / "args.gn") == EXPECTED["args_sha256"], "GN args changed since audit")
    require(sha(cef / "tools/make_distrib.py") == EXPECTED["packager_sha256"], "CEF packaging script changed since audit")
    for name, size in EXPECTED["sizes"].items():
        p = out / name
        require(p.is_file() and p.stat().st_size == size, "Missing or changed build output: " + name)
    require(any((out / "locales").glob("*.pak")), "Missing locale resources")
    for p in (cef / "LICENSE.txt", out / "gen/components/resources/about_credits.html", cef / "cef_paths.gypi", cef / "cef_paths2.gypi"):
        require(p.is_file(), "Missing required packaging input: " + str(p))
    if check_git:
        for repo, key in ((src, "chromium_commit"), (cef, "cef_commit")):
            require(git(repo, "rev-parse", "HEAD").decode().strip() == EXPECTED[key], "Revision mismatch: " + str(repo))
    releases = root / "releases"
    require(not releases.exists() or (releases.is_dir() and releases.resolve() == releases), "Unsafe release directory")
    require(not (releases / RELEASE_NAME).exists(), "Foundation archive already exists; refusing overwrite")
    require(shutil.disk_usage(root).free >= 16 * 1024**3, "At least 16 GiB free space required for export")
    return state

def checked_copy(src, dst):
    require(src.is_file() and not dst.exists(), "Invalid copy: " + str(dst))
    shutil.copy2(src, dst)
    require(sha(src) == sha(dst), "Copy verification failed: " + str(dst))

def official_client(root, stage):
    src, cef, _ = paths(root)
    env = os.environ.copy()
    env["DEPOT_TOOLS_UPDATE"] = "0"
    env["DEPOT_TOOLS_WIN_TOOLCHAIN"] = "0"
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["PATH"] = str(root / "depot_tools") + os.pathsep + env.get("PATH", "")
    cmd = [sys.executable, "-B", str(cef / "tools/make_distrib.py"), "--output-dir", str(stage), "--distrib-subdir", "Runtime", "--ninja-build", "--x64-build", "--client", "--no-docs", "--no-symbols", "--no-archive"]
    with (stage / "packaging.log").open("wb") as log:
        subprocess.run(cmd, cwd=cef, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)

def export(root, state, packager=official_client, capture_git=True):
    src, cef, out = paths(root)
    releases = root / "releases"
    releases.mkdir(exist_ok=True)
    final = releases / RELEASE_NAME
    require(not final.exists(), "Foundation archive already exists")
    stage = releases / ("_incomplete_foundation_" + uuid.uuid4().hex)
    stage.mkdir()
    print("Export staging:", stage, flush=True)
    # CEF writes only to a newly created staging directory, never an old release.
    packager(root, stage)
    package = stage / "Runtime_client"
    runtime = package / "Release"
    require(runtime.is_dir(), "Missing CEF client distribution")
    for name in RUNTIME:
        require((runtime / name).is_file() and sha(runtime / name) == sha(out / name), "Runtime verification failed: " + name)
    locales = list((out / "locales").rglob("*.pak"))
    require(bool(locales), "No locale resources")
    for p in locales:
        q = runtime / "locales" / p.relative_to(out / "locales")
        require(q.is_file() and sha(q) == sha(p), "Locale verification failed: " + str(q))
    for name in ("LICENSE.txt", "CREDITS.html"):
        require((package / name).is_file() and (package / name).stat().st_size > 0, "Missing license/credits: " + name)
    checked_copy(out / "cefsimple.exe", runtime / "cefsimple.exe")
    symbols = stage / "Symbols"; symbols.mkdir()
    for name in SYMBOLS:
        print("Preserving:", name, flush=True)
        checked_copy(out / name, symbols / name)
    dev = stage / "SDK-partial"; dev.mkdir()
    checked_copy(out / "libcef.dll.lib", dev / "libcef.lib")
    (dev / "README.txt").write_text("Import library only. Not a complete SDK. Bootstrap targets and SDK packaging pending.\n", encoding="utf-8")
    meta = stage / "Local-build-metadata"; meta.mkdir()
    # Contains local build settings. Do not publish without review.
    for a,b in ((out / "args.gn", "args.gn"), (root / "configs/build.json", "build.json"), (root / "state/background-test.json", "build-state.json")):
        checked_copy(a, meta / b)
    if capture_git:
        for repo, label in ((src, "chromium"), (cef, "cef")):
            (meta / (label + ".tracked.patch")).write_bytes(git(repo, "diff", "--no-ext-diff", "--no-textconv", "--binary", "HEAD", "--"))
            (meta / (label + ".tracked-status.txt")).write_bytes(git(repo, "status", "--porcelain", "--untracked-files=no"))
    (stage / "README.txt").write_text("TOMNY CEF 0.1.0 - local Foundation snapshot\nRuntime_client/Release/cefclient.exe or cefsimple.exe\nRuntime verified by hashes; packaged Windows runtime not yet tested.\nSDK-partial is not a complete SDK.\nLocal-build-metadata may contain confidential build settings. Do not publish.\nTracked Git diffs only; not a full backup of all source dependencies.\n", encoding="utf-8")
    print("Calculating SHA-256 manifest...", flush=True)
    inventory = {p.relative_to(stage).as_posix(): {"bytes":p.stat().st_size,"sha256":sha(p)} for p in sorted(stage.rglob("*")) if p.is_file()}
    write_json(stage / "manifest.json", {"name": RELEASE_NAME, "status": "foundation_snapshot_packaged_runtime_not_tested", "sdk_complete": False, "created_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(), "chromium_version": EXPECTED["chromium_version"], "chromium_commit": EXPECTED["chromium_commit"], "cef_commit": EXPECTED["cef_commit"], "build_run_id": state["run_id"], "files": inventory})
    # On Windows rename fails if the destination already exists. Never replace.
    require(not final.exists(), "Destination appeared during export")
    stage.rename(final)
    print("PASS: Foundation snapshot created:", final, flush=True)
    return final

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    try:
        with exclusive_worker_lock(root):
            state = preflight(root)
            if args.verify:
                print("PASS: audited build, packaging script, resources, revisions and idle worker verified")
            else:
                export(root, state)
        return 0
    except Exception as exc:
        print("FAIL:", exc, file=sys.stderr)
        print("No existing release is overwritten. Any incomplete staging folder is retained for diagnosis.", file=sys.stderr)
        return 1

if __name__ == "__main__":
    sys.exit(main())
