# -*- mode: python ; coding: utf-8 -*-
"""PyInstaller build specification for standalone portable openlab-backup."""

from __future__ import annotations

import os
from pathlib import Path

from PyInstaller.utils.hooks import collect_submodules

BUILD_MODE = os.environ.get("BAK_BUILD_MODE", "onefile").strip().lower()
if BUILD_MODE not in ("onefile", "onedir"):
    raise ValueError(f"Unsupported BAK_BUILD_MODE={BUILD_MODE!r}; expected 'onefile' or 'onedir'.")

PROJECT_DIR = Path(SPECPATH).resolve()
ENTRY_SCRIPT = PROJECT_DIR / "scripts" / "pyinstaller_entry.py"

hiddenimports: list[str] = [
    *collect_submodules("openlab_backup"),
    "pydantic",
    "pydantic_core",
    "pydantic_settings",
    "dotenv",
    "annotated_types",
    "typing_inspection",
    "structlog",
    "colorama",
]

excludes = ["pytest", "_pytest", "pluggy", "iniconfig", "pygments", "tkinter"]

a = Analysis(
    [str(ENTRY_SCRIPT)],
    pathex=[str(PROJECT_DIR / "src")],
    binaries=[],
    datas=[],
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=excludes,
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)

if BUILD_MODE == "onedir":
    exe = EXE(
        pyz,
        a.scripts,
        [],
        exclude_binaries=True,
        name="openlab-backup",
        debug=False,
        bootloader_ignore_signals=False,
        strip=False,
        upx=False,
        console=True,
        disable_windowed_traceback=False,
        argv_emulation=False,
        target_arch=None,
        codesign_identity=None,
        entitlements_file=None,
    )
    coll = COLLECT(
        exe,
        a.binaries,
        a.datas,
        strip=False,
        upx=False,
        name="openlab-backup",
    )
else:
    exe = EXE(
        pyz,
        a.scripts,
        a.binaries,
        a.datas,
        [],
        name="openlab-backup",
        debug=False,
        bootloader_ignore_signals=False,
        strip=False,
        upx=False,
        console=True,
        disable_windowed_traceback=False,
        argv_emulation=False,
        target_arch=None,
        codesign_identity=None,
        entitlements_file=None,
    )