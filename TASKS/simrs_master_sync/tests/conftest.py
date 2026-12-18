"""Shared test helpers for simrs_master_sync."""

from __future__ import annotations

from datetime import datetime
from pathlib import Path


def make_settings(tmp_path: Path):
    from simrs_master_sync.config import Settings

    return Settings(
        _env_file=None,
        simrs_password="simrs-pw",
        openlab_password="openlab-pw",
        log_dir=tmp_path / "logs",
    )


def make_recap_row(
    kode: str,
    nama: str,
    jml: int,
    first_seen: datetime | None = None,
    last_seen: datetime | None = None,
):
    from simrs_master_sync.db.simrs_reader import RecapRow

    return RecapRow(
        kode=kode,
        nama=nama,
        jml_order=jml,
        first_seen=first_seen,
        last_seen=last_seen,
    )
