from __future__ import annotations

from datetime import datetime
from pathlib import Path

from openlab_backup.retention import (
    cleanup,
    list_bundles,
    parse_bundle_time,
    select_expired,
)

NOW = datetime(2026, 12, 1, 12, 0, 0)


def _bundle(directory: Path, name: str) -> Path:
    path = directory / name
    path.write_bytes(b"bundle")
    return path


def test_parse_bundle_time() -> None:
    assert parse_bundle_time(Path("openlab_backup_20261129_010000.zip")) == datetime(
        2026, 11, 29, 1, 0, 0
    )
    assert parse_bundle_time(Path("openlab_backup_20261129_010000_PARTIAL.zip")) == datetime(
        2026, 11, 29, 1, 0, 0
    )
    assert parse_bundle_time(Path("notes.zip")) is None


def test_select_expired_deletes_only_old_bundles(tmp_path: Path) -> None:
    old = _bundle(tmp_path, "openlab_backup_20261101_010000.zip")
    recent = _bundle(tmp_path, "openlab_backup_20261130_010000.zip")
    unrelated = _bundle(tmp_path, "notes.zip")

    expired = select_expired(
        list_bundles(tmp_path), now=NOW, retention_days=14, keep_min=1
    )

    assert expired == [old]
    assert recent.exists()
    assert unrelated.exists()


def test_keep_min_always_protects_newest(tmp_path: Path) -> None:
    _bundle(tmp_path, "openlab_backup_20261001_010000.zip")
    _bundle(tmp_path, "openlab_backup_20261002_010000.zip")

    expired = select_expired(
        list_bundles(tmp_path), now=NOW, retention_days=14, keep_min=2
    )

    assert expired == []


def test_partial_bundles_are_matched(tmp_path: Path) -> None:
    partial = _bundle(tmp_path, "openlab_backup_20261101_010000_PARTIAL.zip")
    _bundle(tmp_path, "openlab_backup_20261130_010000.zip")

    expired = select_expired(
        list_bundles(tmp_path), now=NOW, retention_days=14, keep_min=1
    )

    assert expired == [partial]


def test_cleanup_removes_sidecar(tmp_path: Path) -> None:
    old = _bundle(tmp_path, "openlab_backup_20261101_010000.zip")
    sidecar = tmp_path / f"{old.name}.sha256"
    sidecar.write_text("deadbeef  " + old.name, encoding="utf-8")
    _bundle(tmp_path, "openlab_backup_20261130_010000.zip")

    deleted = cleanup(tmp_path, now=NOW, retention_days=14, keep_min=1)

    assert deleted == [old]
    assert not sidecar.exists()