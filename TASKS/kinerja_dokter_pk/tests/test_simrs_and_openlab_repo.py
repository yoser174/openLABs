"""Unit tests for SIMRS PostgreSQL batch lookup & OpenLab PostgreSQL atomic UPSERT."""

from __future__ import annotations

from datetime import datetime

import pytest

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.db.openlab_repo import (
    OpenLabKinerjaRepo,
    dedupe_kinerja_rows,
    parse_worklist_timestamp,
)
from kinerja_dokter_pk.db.simrs_repo import SimrsOrderRepo
from kinerja_dokter_pk.models import KinerjaDokterRow, OrderTimestamps


def _krow(
    lab_no: str,
    kd: str,
    tgl_hasil: datetime,
    dokter: str = "Dr. Lidya Utami, SpPK(K)",
) -> KinerjaDokterRow:
    return KinerjaDokterRow(
        no_pendaftaran=lab_no,
        no_pendaftaran_lab=lab_no,
        kd_tindakan_periksa=kd,
        tgl_tindakan=datetime(2026, 11, 29, 8, 0, 0),
        tgl_hasil=tgl_hasil,
        userid="ADMIN",
        tgl_daftar=datetime(2026, 11, 29, 8, 0, 0),
        nm_pelaksana=dokter,
    )


def test_mysql_url_rejected_and_postgresql_psycopg_enforced() -> None:
    with pytest.raises(ValueError):
        Settings(_env_file=None, openlab_db_url="mysql+pymysql://lab:pass@localhost/openlab")
    s = Settings(
        _env_file=None,
        openlab_db_url="postgresql://lis_app:secret@127.0.0.1:5433/openlab",
        simrs_db_url="postgresql://user_lis:secret@127.0.0.1:5432/bridging_lis",
    )
    assert str(s.resolved_openlab_db_url()).startswith("postgresql+psycopg://")
    assert str(s.resolved_simrs_db_url()).startswith("postgresql+psycopg://")


def test_settings_order_source_and_simrs_kill_switch() -> None:
    default_s = Settings(_env_file=None)
    assert default_s.simrs_enabled is False
    assert default_s.order_source == "worklist"
    assert default_s.effective_order_source() == "worklist"
    assert default_s.uses_simrs_db() is False

    # simrs_enabled=False must override order_source="simrs" or "worklist_then_simrs"
    disabled_s = Settings(_env_file=None, simrs_enabled=False, order_source="simrs")
    assert disabled_s.effective_order_source() == "worklist"
    assert disabled_s.uses_simrs_db() is False

    enabled_s = Settings(_env_file=None, simrs_enabled=True, order_source="worklist_then_simrs")
    assert enabled_s.effective_order_source() == "worklist_then_simrs"
    assert enabled_s.uses_simrs_db() is True


def test_parse_worklist_timestamp_formats() -> None:
    assert parse_worklist_timestamp("29/11/2026 10:23:43") == datetime(2026, 11, 29, 10, 23, 43)
    assert parse_worklist_timestamp("2026-11-29 10:23:43") == datetime(2026, 11, 29, 10, 23, 43)
    assert parse_worklist_timestamp(datetime(2026, 11, 29, 9, 0, 0)) == datetime(2026, 11, 29, 9, 0, 0)
    assert parse_worklist_timestamp("-") is None
    assert parse_worklist_timestamp("") is None
    assert parse_worklist_timestamp("not-a-date") is None


def test_fetch_worklist_order_times_uses_any_array() -> None:
    calls: list[tuple[str, dict[str, object]]] = []

    class _Res:
        def fetchall(self):
            return [
                (
                    "332611290185",
                    "1901",
                    datetime(2026, 11, 29, 10, 23, 59),
                    "29/11/2026 10:20:00",
                ),
                (
                    "362611290176",
                    "1997",
                    None,
                    "29/11/2026 10:23:43",
                ),
            ]

    class _Conn:
        def execute(self, stmt, params=None):
            calls.append((str(stmt), dict(params or {})))
            return _Res()

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

    class _Engine:
        def connect(self):
            return _Conn()

    repo = OpenLabKinerjaRepo(_Engine(), schema="lis")  # type: ignore[arg-type]
    item_map, header_map = repo.fetch_worklist_order_times(
        ["332611290185", "332611290185", "362611290176"]
    )

    assert len(calls) == 1
    sql_text, params = calls[0]
    assert "lis.worklist_tindakan" in sql_text
    assert "lis.worklist_header" in sql_text
    assert "ANY(:reg_nos)" in sql_text
    assert params["reg_nos"] == ["332611290185", "362611290176"]
    assert item_map[("332611290185", "1901")] == OrderTimestamps(
        tgl_tindakan=datetime(2026, 11, 29, 10, 23, 59),
        tgl_daftar=datetime(2026, 11, 29, 10, 20, 0),
    )
    assert item_map[("362611290176", "1997")] == OrderTimestamps(
        tgl_tindakan=datetime(2026, 11, 29, 10, 23, 43),
        tgl_daftar=datetime(2026, 11, 29, 10, 23, 43),
    )
    assert header_map["332611290185"] == datetime(2026, 11, 29, 10, 20, 0)


def test_simrs_batch_lookup_uses_any_array() -> None:
    calls: list[tuple[str, dict[str, object]]] = []

    class _Res:
        def fetchall(self):
            return [
                ("312611290001", "0403000007", datetime(2026, 11, 29, 9, 15, 0)),
                ("312611290002", "0402020017", datetime(2026, 11, 29, 9, 20, 0)),
            ]

    class _Conn:
        def execute(self, stmt, params=None):
            calls.append((str(stmt), dict(params or {})))
            return _Res()

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

    class _Engine:
        def connect(self):
            return _Conn()

    repo = SimrsOrderRepo(_Engine(), schema="bridging_lis")  # type: ignore[arg-type]
    dts = repo.fetch_order_item_datetimes(["312611290001", "312611290001", "312611290002"])

    assert len(calls) == 1
    assert "ANY(:reg_nos)" in calls[0][0]
    assert calls[0][1]["reg_nos"] == ["312611290001", "312611290002"]
    assert dts[("312611290001", "0403000007")] == datetime(2026, 11, 29, 9, 15, 0)


def test_dedupe_and_atomic_openlab_upsert() -> None:
    r1 = _krow("LAB-1", "KD-1", datetime(2026, 11, 29, 9, 0, 0), "Old Name")
    r2 = _krow("LAB-1", "KD-1", datetime(2026, 11, 29, 9, 30, 0), "Dr. Ma'ruf, SpPK")
    deduped = dedupe_kinerja_rows([r1, r2])
    assert len(deduped) == 1
    assert deduped[0].nm_pelaksana == "Dr. Ma'ruf, SpPK"

    executed: list[tuple[str, dict[str, object]]] = []

    class _Res:
        def scalar(self):
            return 1

    class _Conn:
        def execute(self, stmt, params=None):
            executed.append((str(stmt), dict(params or {})))
            return _Res()

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

    class _Engine:
        def begin(self):
            return _Conn()

    repo = OpenLabKinerjaRepo(_Engine(), schema="lis")  # type: ignore[arg-type]
    affected = repo.upsert_batch_and_advance_state(
        [r1, r2],
        stream_name="kinerja_dokter_pk",
        next_ts=datetime(2026, 11, 29, 9, 30, 0),
        next_id=555,
        skipped_simrs=0,
    )
    assert affected == 1
    assert len(executed) == 2
    upsert_sql, upsert_params = executed[0]
    state_sql, state_params = executed[1]
    assert "ON CONFLICT (no_pendaftaran_lab, kd_tindakan_periksa) DO UPDATE" in upsert_sql
    assert upsert_params["nm_pelaksanas"] == ["Dr. Ma'ruf, SpPK"]
    assert "lis.kinerja_dokter_pk_state" in state_sql
    assert state_params["next_id"] == 555


def test_openlab_upsert_keeps_full_name_and_clips_at_150() -> None:
    full_name = "dr. Lidya Utami, Sp.PK, Subsp. H.K. (Konsultan Patologi Klinik)"
    assert 35 < len(full_name) <= 150
    oversized = "dr. " + ("Nama Panjang " * 14)  # > 150 karakter
    assert len(oversized) > 150

    executed: list[dict[str, object]] = []

    class _Res:
        def scalar(self):
            return 1

    class _Conn:
        def execute(self, stmt, params=None):
            executed.append(dict(params or {}))
            return _Res()

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

    class _Engine:
        def begin(self):
            return _Conn()

    row = KinerjaDokterRow(
        no_pendaftaran="332601010006",
        no_pendaftaran_lab="332601010006",
        kd_tindakan_periksa="9044",
        tgl_tindakan=datetime(2026, 1, 1, 0, 41, 51),
        tgl_hasil=datetime(2026, 1, 1, 1, 6, 3),
        userid="ERMA",
        tgl_daftar=datetime(2026, 1, 1, 0, 41, 51),
        nm_pelaksana=full_name,
    )
    row_over = KinerjaDokterRow(
        no_pendaftaran="332601010007",
        no_pendaftaran_lab="332601010007",
        kd_tindakan_periksa="9044",
        tgl_tindakan=datetime(2026, 1, 1, 0, 41, 51),
        tgl_hasil=datetime(2026, 1, 1, 1, 6, 3),
        userid="ERMA",
        tgl_daftar=datetime(2026, 1, 1, 0, 41, 51),
        nm_pelaksana=oversized,
    )
    repo = OpenLabKinerjaRepo(_Engine(), schema="lis")  # type: ignore[arg-type]
    repo.upsert_batch_and_advance_state(
        [row, row_over],
        stream_name="kinerja_dokter_pk",
        next_ts=datetime(2026, 1, 1, 1, 6, 3),
        next_id=1,
    )

    assert executed[0]["nm_pelaksanas"] == [full_name, oversized[:150]]
    assert len(executed[0]["nm_pelaksanas"][0]) == len(full_name)
    assert len(executed[0]["nm_pelaksanas"][1]) == 150
    assert executed[0]["no_pendaftarans"] == ["332601010006", "332601010007"]
