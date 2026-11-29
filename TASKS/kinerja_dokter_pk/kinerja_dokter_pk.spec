# -*- mode: python ; coding: utf-8 -*-
"""PyInstaller build specification for standalone portable kinerja-dokter-pk."""

from __future__ import annotations

import os
from pathlib import Path

import psycopg
import psycopg_binary
from PyInstaller.utils.hooks import (
    collect_data_files,
    collect_dynamic_libs,
    collect_submodules,
)

BUILD_MODE = os.environ.get("KDP_BUILD_MODE", "onefile").strip().lower()
if BUILD_MODE not in ("onefile", "onedir"):
    raise ValueError(f"Unsupported KDP_BUILD_MODE={BUILD_MODE!r}; expected 'onefile' or 'onedir'.")

PROJECT_DIR = Path(SPECPATH).resolve()
ENTRY_SCRIPT = PROJECT_DIR / "scripts" / "pyinstaller_entry.py"
MIGRATION_SQL = PROJECT_DIR.parent.parent / "db" / "migrations" / "0030_kinerja_dokter_pk_sync.sql"
assert MIGRATION_SQL.is_file(), f"Missing migration SQL: {MIGRATION_SQL}"

datas: list[tuple[str, str]] = [
    (str(MIGRATION_SQL), "migrations"),
    *collect_data_files("tzdata"),
    *collect_data_files("psycopg"),
]

binaries: list[tuple[str, str]] = []
seen_binaries: set[tuple[str, str]] = set()


def _add_binary(src: str, dest: str) -> None:
    key = (os.path.normcase(os.path.abspath(src)), dest)
    if key not in seen_binaries:
        seen_binaries.add(key)
        binaries.append((src, dest))


for src_path, dest_dir in collect_dynamic_libs("psycopg_binary"):
    _add_binary(src_path, dest_dir)

site_packages_dir = Path(psycopg_binary.__file__).resolve().parent.parent
libs_dir = site_packages_dir / "psycopg_binary.libs"
if libs_dir.is_dir():
    for dll in sorted(libs_dir.glob("*.dll")):
        _add_binary(str(dll), "psycopg_binary.libs")

for dll in sorted(site_packages_dir.glob("msvcp140*.dll")):
    _add_binary(str(dll), ".")

hiddenimports: list[str] = [
    *collect_submodules("kinerja_dokter_pk"),
    "pyodbc",
    "psycopg",
    "psycopg_binary",
    "psycopg_binary.pq",
    "psycopg_binary._psycopg",
    "psycopg_binary.version",
    "sqlalchemy.dialects.postgresql",
    "sqlalchemy.dialects.postgresql.psycopg",
    "sqlalchemy.sql.default_comparator",
    "pydantic",
    "pydantic_core",
    "pydantic_settings",
    "dotenv",
    "annotated_types",
    "typing_inspection",
    "structlog",
    "colorama",
    "tzdata",
    "zoneinfo",
]

excludes = ["pytest", "_pytest", "pluggy", "iniconfig", "pygments", "tkinter"]

a = Analysis(
    [str(ENTRY_SCRIPT)],
    pathex=[str(PROJECT_DIR / "src")],
    binaries=binaries,
    datas=datas,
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
        name="kinerja-dokter-pk",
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
        name="kinerja-dokter-pk",
    )
else:
    exe = EXE(
        pyz,
        a.scripts,
        a.binaries,
        a.datas,
        [],
        name="kinerja-dokter-pk",
        debug=False,
        bootloader_ignore_signals=False,
        strip=False,
        upx=False,
        upx_exclude=[],
        runtime_tmpdir=None,
        console=True,
        disable_windowed_traceback=False,
        argv_emulation=False,
        target_arch=None,
        codesign_identity=None,
        entitlements_file=None,
    )
