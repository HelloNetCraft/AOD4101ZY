#!/usr/bin/env python3
"""Build single-file Windows executable (`airtel_AOD4101ZY_installer.exe`) via PyInstaller."""

from __future__ import annotations

import pathlib
import shutil
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
ENTRY = REPO_ROOT / "src" / "odu_manager" / "standalone_exe.py"
OUT_EXE = REPO_ROOT / "airtel_AOD4101ZY_installer.exe"


def find_pyinstaller() -> str:
    candidates = [
        shutil.which("pyinstaller"),
        r"C:\Users\prabi\AppData\Local\Programs\Python\Python310\Scripts\pyinstaller.EXE",
    ]
    for c in candidates:
        if c and pathlib.Path(c).is_file():
            return str(c)
    raise FileNotFoundError("PyInstaller not found on PATH or Python 3.10 Scripts.")


def build_exe() -> pathlib.Path:
    pyinstaller = find_pyinstaller()
    dist_dir = REPO_ROOT / "dist"
    work_dir = REPO_ROOT / "build" / "pyinstaller_exe"
    spec_dir = REPO_ROOT / "build" / "pyinstaller_spec"
    work_dir.mkdir(parents=True, exist_ok=True)
    spec_dir.mkdir(parents=True, exist_ok=True)

    cmd = [
        pyinstaller,
        "--noconfirm",
        "--clean",
        "--onefile",
        "--console",
        "--name",
        "airtel_AOD4101ZY_installer",
        "--distpath",
        str(dist_dir),
        "--workpath",
        str(work_dir),
        "--specpath",
        str(spec_dir),
        "--paths",
        str(REPO_ROOT / "src"),
        "--add-data",
        f"{REPO_ROOT / 'scripts' / 'device'};scripts/device",
        "--add-data",
        f"{REPO_ROOT / 'scripts' / 'recovery'};scripts/recovery",
        "--add-data",
        f"{REPO_ROOT / 'src'};src",
        str(ENTRY),
    ]
    res = subprocess.run(cmd, cwd=str(REPO_ROOT), capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"PyInstaller failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")

    built = dist_dir / "airtel_AOD4101ZY_installer.exe"
    if not built.is_file():
        raise FileNotFoundError(f"Expected built executable not found: {built}")
    shutil.copy2(built, OUT_EXE)
    return OUT_EXE


def main() -> int:
    exe = build_exe()
    print(f"Built standalone executable: {exe} ({exe.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
