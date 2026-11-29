"""Bundle creation, verification, and sidecar checksum helpers."""

from __future__ import annotations

import hashlib
import json
import os
import zipfile
from pathlib import Path
from typing import Any, Iterable

from openlab_backup.manifest import MANIFEST_NAME, sha256_file

_TEXT_SUFFIXES = {".json", ".txt", ".md", ".xml"}


def create_bundle(staging_dir: Path, dest_zip: Path, entries: Iterable[Path]) -> None:
    """Write entries (relative to staging) into dest_zip atomically."""
    tmp_path = dest_zip.parent / f"{dest_zip.name}.tmp"
    try:
        with zipfile.ZipFile(tmp_path, "w", compression=zipfile.ZIP_DEFLATED, allowZip64=True) as archive:
            for path in entries:
                arcname = path.relative_to(staging_dir).as_posix()
                compress = (
                    zipfile.ZIP_DEFLATED
                    if path.suffix.lower() in _TEXT_SUFFIXES
                    else zipfile.ZIP_STORED
                )
                archive.write(path, arcname, compress_type=compress)
        os.replace(tmp_path, dest_zip)
    finally:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)


def write_sha256_sidecar(bundle: Path, digest: str) -> Path:
    sidecar = bundle.with_name(f"{bundle.name}.sha256")
    sidecar.write_text(f"{digest}  {bundle.name}\n", encoding="utf-8")
    return sidecar


def _sha256_member(archive: zipfile.ZipFile, name: str) -> str:
    digest = hashlib.sha256()
    with archive.open(name) as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_manifest(bundle: Path) -> dict[str, Any]:
    with zipfile.ZipFile(bundle) as archive:
        return json.loads(archive.read(MANIFEST_NAME).decode("utf-8"))


def verify_bundle(bundle: Path) -> list[str]:
    """Return a list of problems; empty means the bundle is intact."""
    problems: list[str] = []
    if not bundle.is_file():
        return [f"bundle tidak ditemukan: {bundle}"]

    try:
        with zipfile.ZipFile(bundle) as archive:
            bad_member = archive.testzip()
            if bad_member is not None:
                problems.append(f"member zip rusak: {bad_member}")
            names = set(archive.namelist())
            if MANIFEST_NAME not in names:
                return problems + [f"{MANIFEST_NAME} tidak ada di dalam bundle"]
            manifest = json.loads(archive.read(MANIFEST_NAME).decode("utf-8"))
            for part_name, part in manifest.get("parts", {}).items():
                file_name = part.get("file")
                expected = part.get("sha256")
                if not file_name or part.get("status") != "ok":
                    continue
                if file_name not in names:
                    problems.append(f"{part_name}: file {file_name} tidak ada")
                    continue
                actual = _sha256_member(archive, file_name)
                if expected and actual != expected:
                    problems.append(f"{part_name}: sha256 tidak cocok ({file_name})")
    except (OSError, zipfile.BadZipFile, json.JSONDecodeError, UnicodeDecodeError) as exc:
        return problems + [f"bundle tidak bisa dibaca: {exc}"]

    sidecar = bundle.with_name(f"{bundle.name}.sha256")
    if sidecar.is_file():
        expected_bundle = sidecar.read_text(encoding="utf-8").split()[0].strip().lower()
        actual_bundle = sha256_file(bundle)
        if expected_bundle != actual_bundle:
            problems.append("sha256 bundle tidak cocok dengan file .sha256")
    return problems