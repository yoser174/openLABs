from __future__ import annotations

import json
import zipfile
from pathlib import Path

from openlab_backup.bundle import (
    create_bundle,
    read_manifest,
    verify_bundle,
    write_sha256_sidecar,
)
from openlab_backup.manifest import (
    MANIFEST_NAME,
    RESTORE_README_NAME,
    render_restore_readme,
    sha256_file,
    write_json,
)


def _staging(tmp_path: Path) -> tuple[Path, Path]:
    staging = tmp_path / "staging"
    staging.mkdir()
    dump = staging / "openlab.dump"
    dump.write_bytes(b"fake-dump-bytes")

    jasper = staging / "jasperserver.zip"
    with zipfile.ZipFile(jasper, "w") as archive:
        archive.writestr("index.xml", "<export/>")

    manifest = {
        "schema_version": 1,
        "application": "openlab-backup",
        "status": "ok",
        "parts": {
            "database": {
                "status": "ok",
                "file": "openlab.dump",
                "sha256": sha256_file(dump),
            },
            "jasper": {
                "status": "ok",
                "file": "jasperserver.zip",
                "sha256": sha256_file(jasper),
            },
        },
        "keystore": {"included": False, "files": []},
    }
    write_json(staging / MANIFEST_NAME, manifest)
    (staging / RESTORE_README_NAME).write_text(render_restore_readme(manifest), encoding="utf-8")
    return staging, jasper


def test_create_bundle_entries_and_compression(tmp_path: Path) -> None:
    staging, _ = _staging(tmp_path)
    entries = [
        staging / "openlab.dump",
        staging / "jasperserver.zip",
        staging / MANIFEST_NAME,
        staging / RESTORE_README_NAME,
    ]
    bundle = tmp_path / "out" / "openlab_backup_20261129_010000.zip"
    bundle.parent.mkdir()

    create_bundle(staging, bundle, entries)

    assert bundle.is_file()
    assert not (bundle.parent / f"{bundle.name}.tmp").exists()
    with zipfile.ZipFile(bundle) as archive:
        types = {info.filename: info.compress_type for info in archive.infolist()}
    assert types["openlab.dump"] == zipfile.ZIP_STORED
    assert types["jasperserver.zip"] == zipfile.ZIP_STORED
    assert types[MANIFEST_NAME] == zipfile.ZIP_DEFLATED


def test_verify_bundle_ok_with_sidecar(tmp_path: Path) -> None:
    staging, _ = _staging(tmp_path)
    bundle = tmp_path / "openlab_backup_20261129_010000.zip"
    create_bundle(
        staging,
        bundle,
        [staging / "openlab.dump", staging / "jasperserver.zip", staging / MANIFEST_NAME],
    )
    write_sha256_sidecar(bundle, sha256_file(bundle))

    assert verify_bundle(bundle) == []
    assert read_manifest(bundle)["status"] == "ok"


def test_verify_detects_tampered_member(tmp_path: Path) -> None:
    staging, _ = _staging(tmp_path)
    bundle = tmp_path / "openlab_backup_20261129_010000.zip"
    (staging / "openlab.dump").write_bytes(b"tampered")
    create_bundle(
        staging,
        bundle,
        [staging / "openlab.dump", staging / "jasperserver.zip", staging / MANIFEST_NAME],
    )

    problems = verify_bundle(bundle)

    assert any("database" in problem for problem in problems)


def test_verify_detects_bad_sidecar(tmp_path: Path) -> None:
    staging, _ = _staging(tmp_path)
    bundle = tmp_path / "openlab_backup_20261129_010000.zip"
    create_bundle(staging, bundle, [staging / MANIFEST_NAME])
    write_sha256_sidecar(bundle, "0" * 64)

    problems = verify_bundle(bundle)

    assert any("sha256 bundle" in problem for problem in problems)


def test_restore_readme_mentions_both_parts(tmp_path: Path) -> None:
    staging, _ = _staging(tmp_path)
    manifest = json.loads((staging / MANIFEST_NAME).read_text(encoding="utf-8"))

    text = render_restore_readme(manifest)

    assert "openlab.dump" in text
    assert "jasperserver.zip" in text
    assert "restore_openlab.bat" in text
    assert "ImportCommand" in text