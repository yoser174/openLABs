"""Manifest, checksum, and restore-note helpers for backup bundles."""

from __future__ import annotations

import hashlib
import json
import platform
from datetime import datetime
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1
MANIFEST_NAME = "manifest.json"
RESTORE_README_NAME = "RESTORE_README.txt"
KEYSTORE_DIR_NAME = "jasper-keystore"


def sha256_file(path: Path, chunk_size: int = 1024 * 1024) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(chunk_size), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_manifest(
    *,
    app_version: str,
    started_at: datetime,
    finished_at: datetime,
    status: str,
    parts: dict[str, dict[str, Any]],
    keystore_files: list[str],
) -> dict[str, Any]:
    return {
        "schema_version": SCHEMA_VERSION,
        "application": "openlab-backup",
        "version": app_version,
        "host": platform.node(),
        "started_at": started_at.isoformat(timespec="seconds"),
        "finished_at": finished_at.isoformat(timespec="seconds"),
        "duration_sec": round((finished_at - started_at).total_seconds(), 2),
        "status": status,
        "parts": parts,
        "keystore": {
            "included": bool(keystore_files),
            "files": keystore_files,
        },
    }


def write_json(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def render_restore_readme(manifest: dict[str, Any]) -> str:
    parts = manifest.get("parts", {})
    db_part = parts.get("database", {})
    jasper_part = parts.get("jasper", {})
    db_file = db_part.get("file") or "openlab.dump"
    jasper_file = jasper_part.get("file") or "jasperserver.zip"
    keystore_files = manifest.get("keystore", {}).get("files", [])
    keystore_note = (
        "   - Salin "
        + ", ".join(keystore_files)
        + " ke folder keystore JRS (ks/ksp pada buildomatic/build_conf/default/keystore.init.properties).\n"
        if keystore_files
        else "   - (Keystore tidak disertakan; import resource terenkripsi akan butuh key server asal.)\n"
    )
    return (
        "OpenLABs Automated Backup\n"
        "=========================\n\n"
        f"Dibuat  : {manifest.get('finished_at', '-')}\n"
        f"Status  : {manifest.get('status', '-')}\n"
        f"Host    : {manifest.get('host', '-')}\n"
        f"Database: {db_part.get('target', '-')} ({db_part.get('status', '-')})\n"
        f"Jasper  : {jasper_part.get('home', '-')} ({jasper_part.get('status', '-')})\n\n"
        "Isi bundle\n"
        "---------\n"
        f"  {db_file}          : pg_dump custom format (-Fc)\n"
        f"  {jasper_file}      : export repository JasperReports Server (--everything)\n"
        f"  {MANIFEST_NAME}    : checksum & metadata\n"
        "  RESTORE_README.txt : petunjuk ini\n\n"
        "Restore database (DESTRUKTIF bila REPLACE=1)\n"
        "-------------------------------------------\n"
        "  1. Ekstrak bundle ini ke folder sementara.\n"
        "  2. set PGPASSWORD=<password postgres target>\n"
        "     set LISAPP_PWD=<password lis_app>\n"
        "  3. db\\tools\\restore_openlab.bat <host> <port> "
        f"{db_file} English_Indonesia.1252\n"
        "     REPLACE=1 akan DROP database openlab yang sudah ada.\n\n"
        "Restore JasperReports Server\n"
        "----------------------------\n"
        f"{keystore_note}"
        "  cd <JRS_HOME>\\buildomatic\n"
        "  java -cp \"conf_source/ieCe;build_conf/default;conf_source/ieCe/lib/*;.\" "
        "-Xms128m -Xmx512m com.jaspersoft.jasperserver.export.ImportCommand import "
        f"--input-zip {jasper_file} --update --skip-user-update --broken-dependencies include\n\n"
        "Verifikasi bundle\n"
        "-----------------\n"
        "  openlab-backup verify <bundle.zip>\n"
    )