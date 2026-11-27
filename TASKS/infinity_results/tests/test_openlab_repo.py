"""Unit tests for OpenLabResultRepo UNNEST upsert SQL, critical preservation, and state."""

from __future__ import annotations

from datetime import date, datetime

from infinity_results.db.openlab_repo import OpenLabResultRepo, _deduplicate_batch
from infinity_results.domain.models import OpenLabResultRow, WatermarkState


def _make_row(sample_id: str, test_cd: str, val: str) -> OpenLabResultRow:
    return OpenLabResultRow(
        id=sample_id,
        ono=sample_id,
        seqno=test_cd[:6],
        test_cd=test_cd,
        kd_tindakan="K1",
        patient_id="RM01",
        test_nm="Hemoglobin",
        data_typ="",
        result_value=val,
        result_ft="",
        unit="g/dL",
        method="SLS",
        flag="",
        ref_range="12.0 - 16.0",
        status="F",
        test_comment="",
        validate_by="ADMIN",
        validate_on="20261124100000",
        disp_seq="20261124100000",
        order_testid=test_cd,
        order_testnm="Hemoglobin",
        test_group="HEMATOLOGI",
        item_parent="1",
        tgl_daftar=datetime(2026, 11, 24, 9, 0, 0),
        tgl_validasi=datetime(2026, 11, 24, 10, 0, 0),
        tgl_input=date(2026, 11, 24),
        sts_mesin="0",
        id_mesin="XN1000",
        visit_number_his="VN1",
        order_number="ON1",
        kode_dokter="DR1",
        nama_dokter="dr. Budi",
        status_send="0",
    )


class _FakeResult:
    def __init__(self, rows) -> None:
        self._rows = rows

    def fetchall(self):
        return self._rows


class _FakeConn:
    def __init__(self, executed: list[tuple[str, dict]], returned_rows) -> None:
        self._executed = executed
        self._returned_rows = returned_rows

    def execute(self, statement, params=None):
        sql = str(statement)
        self._executed.append((sql, dict(params or {})))
        if "RETURNING (xmax = 0)" in sql:
            return _FakeResult(self._returned_rows)
        return _FakeResult([])


class _FakeBeginCtx:
    def __init__(self, conn: _FakeConn) -> None:
        self._conn = conn

    def __enter__(self) -> _FakeConn:
        return self._conn

    def __exit__(self, exc_type, exc, tb) -> None:
        return None


class _FakeEngine:
    def __init__(self, returned_rows) -> None:
        self.executed: list[tuple[str, dict]] = []
        self._returned_rows = returned_rows

    def begin(self) -> _FakeBeginCtx:
        return _FakeBeginCtx(_FakeConn(self.executed, self._returned_rows))


def test_deduplicate_batch_keeps_latest_row() -> None:
    r1 = _make_row("31001", "1101", "12.0")
    r2 = _make_row("31001", "1101", "13.5")
    r3 = _make_row("31001", "1102", "45.0")

    deduped = _deduplicate_batch([r1, r2, r3])
    assert len(deduped) == 2
    assert deduped[0].result_value == "13.5"
    assert deduped[1].test_cd == "1102"


def test_upsert_results_and_advance_watermark_preserves_lapor_and_uses_single_txn() -> None:
    engine = _FakeEngine(returned_rows=[(True,), (False,)])
    repo = OpenLabResultRepo(engine, schema="lis")

    rows = [_make_row("31001", "1101", "14.0"), _make_row("31001", "1102", "42.0")]
    new_state = WatermarkState(
        stream_name="infinity_results",
        watermark_ts=datetime(2026, 11, 24, 10, 5, 0),
        watermark_id=777,
        watermark_val_date=date(2026, 11, 24),
        watermark_val_sec=36300,
    )

    inserted, updated = repo.upsert_results_and_advance_watermark(rows, new_state=new_state)
    assert inserted == 1
    assert updated == 1
    assert len(engine.executed) == 2

    upsert_sql, upsert_params = engine.executed[0]
    assert "FROM UNNEST(" in upsert_sql
    assert "CAST(:ids AS text[])" in upsert_sql
    assert "CAST(:tgl_daftars AS timestamp[])" in upsert_sql
    assert "CAST(:tgl_inputs AS date[])" in upsert_sql
    assert "ON CONFLICT (id, test_cd) DO UPDATE SET" in upsert_sql
    assert "IS DISTINCT FROM EXCLUDED.result_value" in upsert_sql
    for forbidden_touch in (
        "lapor_waktu =",
        "lapor_user =",
        "lapor_penerima =",
        "lapor_catatan =",
        "lapor_oleh =",
    ):
        assert forbidden_touch not in upsert_sql
    assert upsert_params["ids"] == ["31001", "31001"]

    state_sql, state_params = engine.executed[1]
    assert "INSERT INTO lis.infinity_results_state" in state_sql
    assert state_params["batch_rows"] == 2
    assert state_params["watermark_id"] == 777


def test_upsert_results_only_skips_db_when_empty() -> None:
    engine = _FakeEngine(returned_rows=[])
    repo = OpenLabResultRepo(engine, schema="lis")
    assert repo.upsert_results_only([]) == (0, 0)
    assert engine.executed == []
