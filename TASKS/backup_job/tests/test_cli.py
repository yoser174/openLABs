from __future__ import annotations

from datetime import datetime
from pathlib import Path

from openlab_backup import cli
from openlab_backup.manifest import (
    MANIFEST_NAME,
    RESTORE_README_NAME,
    build_manifest,
    sha256_file,
    write_json,
)
from openlab_backup.bundle import create_bundle, write_sha256_sidecar


def test_missing_env_file_returns_error(tmp_path: Path) -> None:
    missing = tmp_path / "nope.env"

    assert cli.main(["--env-file", str(missing), "list"]) == 1


def test_verify_missing_bundle_returns_error(tmp_path: Path) -> None:
    assert cli.main(["verify", str(tmp_path / "missing.zip")]) == 1


def test_list_reads_bundle_manifests(tmp_path: Path, monkeypatch, capsys) -> None:
    monkeypatch.setenv("BAK_OUTPUT_DIR", str(tmp_path))
    staging = tmp_path / "staging"
    staging.mkdir()
    (staging / "openlab.dump").write_bytes(b"dump")
    manifest = build_manifest(
        app_version="0.1.0",
        started_at=datetime(2026, 11, 29, 1, 0, 0),
        finished_at=datetime(2026, 11, 29, 1, 0, 30),
        status="ok",
        parts={
            "database": {
                "status": "ok",
                "file": "openlab.dump",
                "sha256": sha256_file(staging / "openlab.dump"),
            }
        },
        keystore_files=[],
    )
    write_json(staging / MANIFEST_NAME, manifest)
    (staging / RESTORE_README_NAME).write_text("x", encoding="utf-8")
    bundle = tmp_path / "openlab_backup_20261129_010000.zip"
    create_bundle(staging, bundle, [staging / "openlab.dump", staging / MANIFEST_NAME])
    write_sha256_sidecar(bundle, sha256_file(bundle))

    exit_code = cli.main(["list"])

    output = capsys.readouterr().out
    assert exit_code == 0
    assert "openlab_backup_20261129_010000.zip" in output
    assert "database=ok" in output


def test_dry_run_does_not_write(tmp_path: Path, monkeypatch, capsys) -> None:
    monkeypatch.setenv("BAK_OUTPUT_DIR", str(tmp_path))

    exit_code = cli.main(["run", "--dry-run"])

    output = capsys.readouterr().out
    assert exit_code == 0
    assert "dry run" in output
    assert not list(tmp_path.glob("openlab_backup_*.zip"))
    assert not list(tmp_path.glob(".staging_*"))


def test_db_only_conflicts_with_jasper_only() -> None:
    assert cli.main(["run", "--db-only", "--jasper-only"]) == 2