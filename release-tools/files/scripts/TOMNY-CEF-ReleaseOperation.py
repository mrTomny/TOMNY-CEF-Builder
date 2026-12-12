"""Run an allowlisted local release tool with file-backed output and no console."""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

TOOLS = {"verify": "TOMNY-CEF-VerifyRelease.py", "sdk": "TOMNY-CEF-SdkRelease.py", "foundation": "TOMNY-CEF-Release.py", "media": "TOMNY-CEF-SdkRelease.py", "media-repack": "TOMNY-CEF-SdkRelease.py", **{k:"TOMNY-CEF-Universal.py" for k in ("package","accept","zip")}}

def run(root, mode, ident, name=None, components=None, stage=None, tool_dir=None, destination=None):
    root = Path(root).resolve(strict=True)
    if mode not in TOOLS or not re.fullmatch(r"[a-f0-9]{32}", ident):
        raise ValueError("Invalid operation")
    if mode == "verify" and not name:
        raise ValueError("Release name required")
    logs = root / "logs"
    if not logs.is_dir():
        raise ValueError("Logs directory missing")
    prefix = "verify" if mode == "verify" else "export"
    log = logs / f"{prefix}-{ident}.log"
    err = logs / f"{prefix}-{ident}.err.log"
    tool = (Path(tool_dir).resolve(strict=True) if tool_dir else root / "scripts") / TOOLS[mode]
    with log.open("xb") as out, err.open("xb") as errors:
        try:
            if not tool.is_file():
                raise FileNotFoundError(tool)
            cmd = [sys.executable, "-B", "-u", "-X", "utf8", str(tool), "--root", str(root)]
            if mode in ("package","accept","zip"):
                if not name: raise ValueError("Release name required")
                cmd += ["--action",mode,"--name",name]
                if mode=="package": cmd += ["--components",components or "sdk,runtime"]
                if mode=="zip":
                    if components is not None: cmd += ["--components",components]
                    if destination: cmd += ["--destination",destination]
                if mode=="accept":
                    if not stage: raise ValueError("Stage required")
                    cmd += ["--stage",stage]
            elif mode == "verify":
                cmd += ["--name", name, "--progress"]
            elif mode in ("media", "media-repack"):
                cmd += ["--media"]
                if mode == "media-repack":
                    cmd += ["--repack"]
            return subprocess.run(cmd, cwd=root, stdin=subprocess.DEVNULL, stdout=out, stderr=errors,
                                  creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), check=False).returncode
        except Exception as exc:
            errors.write(("FAIL: " + str(exc) + "\n").encode("utf-8", errors="replace"))
            return 1

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--root", required=True, type=Path)
    p.add_argument("--mode", choices=TOOLS, required=True)
    p.add_argument("--id", required=True)
    p.add_argument("--name")
    p.add_argument("--components")
    p.add_argument("--stage")
    p.add_argument("--tool-dir")
    p.add_argument("--destination")
    a = p.parse_args()
    return run(a.root, a.mode, a.id, a.name, a.components, a.stage, a.tool_dir, a.destination)

if __name__ == "__main__":
    sys.exit(main())
