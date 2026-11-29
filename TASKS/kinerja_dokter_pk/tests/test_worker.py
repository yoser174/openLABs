"""Unit tests for KinerjaDokterSyncWorker filtering, MCU fallback, and monotonic state."""

from __future__ import annotations

from datetime import datetime

import pytest

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.models import OrderDemoInfo, OrderTimestamps, RawDoctorValidationRow, SyncState
from kinerja_dokter_pk.workers.sync_worker import (
    KinerjaDokterSyncWorker,
    compute_next_daily_run,
    parse_end_bound,
    parse_watermark_value,
)


class _FakeInfRepo:
    def __init__(self, rows: list[RawDoctorValidationRow]) -> None:
        self._rows = rows
        self.last_fetch_hit_limit = False

    def fetch_delta(self, watermark_ts, watermark_id, limit):
        return list(self._rows)

    def get_doctor_names(self):
        return {"MRF": "Dr. Ma'ruf, SpPK", "LID": "Dr. Lidya Utami, SpPK(K)"}

    def fetch_order_demographics(self, order_ids):
        return {
            "ORD-OK": OrderDemoInfo("MRF", frozenset({"123", "124"})),
            "ORD-MISSING-124": OrderDemoInfo("LID", frozenset({"123"})),
            "ORD-MCU": OrderDemoInfo("LID", frozenset({"123", "124"})),
        }


class _FakeSimrsRepo:
    def __init__(self, mapping: dict[tuple[str, str], datetime]) -> None:
        self._mapping = mapping
        self.calls: list[list[str]] = []

    def fetch_order_item_datetimes(self, reg_nos, *, chunk_size=1000):
        self.calls.append(list(reg_nos))
        return dict(self._mapping)


class _FakeOpenLabRepo:
    def __init__(
        self,
        wm_ts: datetime,
        wm_id: int = 0,
        *,
        worklist_items: dict[tuple[str, str], OrderTimestamps] | None = None,
        worklist_headers: dict[str, datetime | None] | None = None,
    ) -> None:
        self.state = SyncState("kinerja_dokter_pk", wm_ts, wm_id, 0, 0, 0, None)
        self.worklist_items = dict(worklist_items or {})
        self.worklist_headers = dict(worklist_headers or {})
        self.saved_batches = []
        self.saved_checkpoints = []

    def get_or_init_state(self, stream_name, initial_watermark):
        return self.state

    def fetch_worklist_order_times(self, reg_nos, *, chunk_size=1000):
        return dict(self.worklist_items), dict(self.worklist_headers)

    def upsert_batch_and_advance_state(
        self, rows, *, stream_name, next_ts, next_id, skipped_simrs=0
    ) -> int:
        self.saved_batches.append(list(rows))
        self.saved_checkpoints.append((next_ts, next_id, skipped_simrs))
        self.state = SyncState(stream_name, next_ts, next_id, len(rows), len(rows), skipped_simrs, None)
        return len(rows)


def test_worker_worklist_default_without_simrs() -> None:
    t0 = datetime(2026, 11, 29, 8, 0, 0)
    t1 = datetime(2026, 11, 29, 8, 5, 0)
    t2 = datetime(2026, 11, 29, 8, 10, 0)
    raw = [
        RawDoctorValidationRow(10, "ORD-OK", "052211290001", "0403000001", t0, None, "U1", t0),
        RawDoctorValidationRow(11, "ORD-MISSING-124", "312611290002", "0403000002", t0, None, "U1", t0),
        RawDoctorValidationRow(12, "ORD-OK", "312611290003", "0403000007", t1, None, "ADMIN", t1),
        RawDoctorValidationRow(13, "ORD-MCU", "312611290004", "0403000009", t2, None, "ADMIN", t2),
    ]

    ol = _FakeOpenLabRepo(
        datetime(2026, 11, 29, 7, 59, 0),
        0,
        worklist_items={
            ("312611290003", "0403000007"): OrderTimestamps(
                tgl_tindakan=datetime(2026, 11, 29, 7, 45, 0),
                tgl_daftar=datetime(2026, 11, 29, 7, 40, 0),
            )
        },
        worklist_headers={"312611290003": datetime(2026, 11, 29, 7, 40, 0)},
    )
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(raw),  # type: ignore[arg-type]
        simrs_repo=None,
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, skip_missing_order=True),
    )

    summary = worker.run_once()
    assert summary.fetched_raw == 4
    assert summary.qualified_rows == 2  # row 12 (ORD-OK) + row 13 (ORD-MCU)
    assert summary.simrs_matched == 1
    assert summary.simrs_skipped == 1
    assert summary.upserted_rows == 1
    assert summary.next_watermark_ts == t2
    assert summary.next_watermark_id == 13
    saved = ol.saved_batches[0][0]
    assert saved.nm_pelaksana == "Dr. Ma'ruf, SpPK"
    assert saved.tgl_tindakan == datetime(2026, 11, 29, 7, 45, 0)
    assert saved.tgl_daftar == datetime(2026, 11, 29, 7, 40, 0)


def test_worker_worklist_fallback_when_skip_missing_false() -> None:
    t2 = datetime(2026, 11, 29, 8, 10, 0)
    hdr_dt = datetime(2026, 11, 29, 7, 30, 0)
    raw = [RawDoctorValidationRow(13, "ORD-MCU", "312611290004", "0403000009", t2, None, "ADMIN", t2)]
    ol = _FakeOpenLabRepo(
        datetime(2026, 11, 29, 7, 59, 0),
        0,
        worklist_headers={"312611290004": hdr_dt},
    )
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(raw),  # type: ignore[arg-type]
        simrs_repo=None,
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, skip_missing_order=False),
    )
    summary = worker.run_once()
    assert summary.upserted_rows == 1
    saved = ol.saved_batches[0][0]
    assert saved.tgl_tindakan == t2
    assert saved.tgl_daftar == hdr_dt
    assert saved.nm_pelaksana == "Dr. Lidya Utami, SpPK(K)"


def test_worker_worklist_then_simrs_mode_queries_simrs_only_for_unmatched() -> None:
    t1 = datetime(2026, 11, 29, 8, 5, 0)
    t2 = datetime(2026, 11, 29, 8, 10, 0)
    raw = [
        RawDoctorValidationRow(12, "ORD-OK", "312611290003", "0403000007", t1, None, "ADMIN", t1),
        RawDoctorValidationRow(13, "ORD-MCU", "312611290004", "0403000009", t2, None, "ADMIN", t2),
    ]
    ol = _FakeOpenLabRepo(
        datetime(2026, 11, 29, 7, 59, 0),
        0,
        worklist_items={
            ("312611290003", "0403000007"): OrderTimestamps(
                tgl_tindakan=datetime(2026, 11, 29, 7, 45, 0),
                tgl_daftar=datetime(2026, 11, 29, 7, 40, 0),
            )
        },
        worklist_headers={"312611290003": datetime(2026, 11, 29, 7, 40, 0)},
    )
    simrs = _FakeSimrsRepo({("312611290004", "0403000009"): datetime(2026, 11, 29, 7, 50, 0)})
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(raw),  # type: ignore[arg-type]
        simrs_repo=simrs,  # type: ignore[arg-type]
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, simrs_enabled=True, order_source="worklist_then_simrs"),
    )
    summary = worker.run_once()
    assert summary.simrs_matched == 2
    assert summary.upserted_rows == 2
    assert simrs.calls == [["312611290004"]]


def test_worker_filters_excluded_prefixes_and_advances_watermark_even_when_skipped() -> None:
    t0 = datetime(2026, 11, 29, 8, 0, 0)
    t1 = datetime(2026, 11, 29, 8, 5, 0)
    t2 = datetime(2026, 11, 29, 8, 10, 0)
    raw = [
        RawDoctorValidationRow(10, "ORD-OK", "052211290001", "0403000001", t0, None, "U1", t0),
        RawDoctorValidationRow(11, "ORD-MISSING-124", "312611290002", "0403000002", t0, None, "U1", t0),
        RawDoctorValidationRow(12, "ORD-OK", "312611290003", "0403000007", t1, None, "ADMIN", t1),
        RawDoctorValidationRow(13, "ORD-MCU", "312611290004", "0403000009", t2, None, "ADMIN", t2),
    ]

    simrs = _FakeSimrsRepo({("312611290003", "0403000007"): datetime(2026, 11, 29, 7, 45, 0)})
    ol = _FakeOpenLabRepo(datetime(2026, 11, 29, 7, 59, 0), 0)
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(raw),  # type: ignore[arg-type]
        simrs_repo=simrs,  # type: ignore[arg-type]
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(
            _env_file=None,
            simrs_enabled=True,
            order_source="simrs",
            skip_missing_simrs=True,
        ),
    )

    summary = worker.run_once()
    assert summary.fetched_raw == 4
    assert summary.qualified_rows == 2  # row 12 (ORD-OK) + row 13 (ORD-MCU)
    assert summary.simrs_matched == 1
    assert summary.simrs_skipped == 1
    assert summary.upserted_rows == 1
    # Watermark advances to row 13 (t2, 13) even though row 13 was skipped by SIMRS!
    assert summary.next_watermark_ts == t2
    assert summary.next_watermark_id == 13
    saved = ol.saved_batches[0][0]
    assert saved.nm_pelaksana == "Dr. Ma'ruf, SpPK"
    assert saved.tgl_tindakan == datetime(2026, 11, 29, 7, 45, 0)


def test_worker_fallback_when_skip_missing_simrs_false() -> None:
    t2 = datetime(2026, 11, 29, 8, 10, 0)
    raw = [RawDoctorValidationRow(13, "ORD-MCU", "312611290004", "0403000009", t2, None, "ADMIN", t2)]
    ol = _FakeOpenLabRepo(datetime(2026, 11, 29, 7, 59, 0), 0)
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(raw),  # type: ignore[arg-type]
        simrs_repo=_FakeSimrsRepo({}),  # type: ignore[arg-type]
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, skip_missing_simrs=False),
    )
    summary = worker.run_once()
    assert summary.upserted_rows == 1
    assert ol.saved_batches[0][0].tgl_tindakan == t2
    assert ol.saved_batches[0][0].nm_pelaksana == "Dr. Lidya Utami, SpPK(K)"


def test_parse_watermark_ytd_end_bound_and_schedule_validation() -> None:
    ref = datetime(2026, 11, 29, 11, 15, 0)
    assert parse_watermark_value("ytd", now=ref) == datetime(2026, 1, 1, 0, 0, 0)
    assert parse_watermark_value("year_start", now=ref) == datetime(2026, 1, 1, 0, 0, 0)
    assert parse_end_bound("2026-11-29") == datetime(2026, 11, 29, 23, 59, 59)
    assert parse_end_bound("20261129") == datetime(2026, 11, 29, 23, 59, 59)

    # Before 00:00 (23:50) -> today/next day 00:00 (2026-11-30 00:00)
    assert compute_next_daily_run(datetime(2026, 11, 29, 23, 50, 0), 0, 0) == datetime(
        2026, 11, 30, 0, 0, 0
    )
    # Before 15:00 on same day -> same day 15:00
    assert compute_next_daily_run(datetime(2026, 11, 29, 14, 0, 0), 15, 0) == datetime(
        2026, 11, 29, 15, 0, 0
    )
    # Exact target time -> next day
    assert compute_next_daily_run(datetime(2026, 11, 29, 0, 0, 0), 0, 0) == datetime(
        2026, 11, 30, 0, 0, 0
    )
    # After target time -> next day
    assert compute_next_daily_run(datetime(2026, 11, 29, 0, 5, 0), 0, 0) == datetime(
        2026, 11, 30, 0, 0, 0
    )

    s = Settings(_env_file=None, schedule_time="0:0")
    assert s.schedule_mode == "daily"
    assert s.schedule_time == "00:00"
    assert s.parsed_schedule_time() == (0, 0)
    with pytest.raises(ValueError):
        Settings(_env_file=None, schedule_time="25:99")


def test_worker_drain_accumulates_multiple_batches() -> None:
    t1 = datetime(2026, 1, 2, 9, 0, 0)
    t2 = datetime(2026, 1, 15, 10, 0, 0)

    class _PagedInfRepo:
        def __init__(self) -> None:
            self._call = 0
            self.last_fetch_hit_limit = False

        def fetch_delta(self, watermark_ts, watermark_id, limit, *, until_ts=None):
            self._call += 1
            if self._call == 1:
                self.last_fetch_hit_limit = True
                return [RawDoctorValidationRow(1, "ORD-OK", "312601020001", "0403000007", t1, None, "U1", t1)]
            if self._call == 2:
                self.last_fetch_hit_limit = False
                return [RawDoctorValidationRow(2, "ORD-OK", "312601150002", "0403000009", t2, None, "U2", t2)]
            self.last_fetch_hit_limit = False
            return []

        def get_doctor_names(self):
            return {"MRF": "Dr. Ma'ruf, SpPK"}

        def fetch_order_demographics(self, order_ids):
            return {"ORD-OK": OrderDemoInfo("MRF", frozenset({"123", "124"}))}

    ol = _FakeOpenLabRepo(
        datetime(2026, 1, 1, 0, 0, 0),
        0,
        worklist_items={
            ("312601020001", "0403000007"): OrderTimestamps(t1, t1),
            ("312601150002", "0403000009"): OrderTimestamps(t2, t2),
        },
    )
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_PagedInfRepo(),  # type: ignore[arg-type]
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, backlog_pause_ms=0),
    )

    seen_batches: list[int] = []
    dsum = worker.drain(
        until_ts=datetime(2026, 11, 29, 23, 59, 59),
        progress_callback=lambda b, _s: seen_batches.append(b),
    )
    assert seen_batches == [1, 2]
    assert dsum.batches == 2
    assert dsum.fetched_raw == 2
    assert dsum.qualified_rows == 2
    assert dsum.simrs_matched == 2
    assert dsum.upserted_rows == 2
    assert dsum.next_watermark_ts == t2
    assert dsum.next_watermark_id == 2


class _MultiStreamOpenLabRepo:
    def __init__(self, states: dict[str, SyncState]) -> None:
        self.states = dict(states)
        self.upserts: list[tuple[str, list]] = []

    def get_or_init_state(self, stream_name, initial_watermark):
        return self.states.setdefault(
            stream_name, SyncState(stream_name, initial_watermark, 0, 0, 0, 0, None)
        )

    def fetch_worklist_order_times(self, reg_nos, *, chunk_size=1000):
        return {}, {}

    def upsert_batch_and_advance_state(
        self, rows, *, stream_name, next_ts, next_id, skipped_simrs=0
    ) -> int:
        self.upserts.append((stream_name, list(rows)))
        self.states[stream_name] = SyncState(
            stream_name, next_ts, next_id, len(rows), len(rows), skipped_simrs, None
        )
        return len(rows)


def test_worker_runs_micro_stream_with_separate_watermark() -> None:
    t_pk = datetime(2026, 11, 29, 8, 5, 0)
    t_mk = datetime(2026, 11, 29, 9, 30, 0)
    pk_rows = [RawDoctorValidationRow(12, "ORD-OK", "312611290003", "0403000007", t_pk, None, "ADMIN", t_pk)]
    mk_rows = [RawDoctorValidationRow(301, "ORD-MCU", "312611290009", "0501000001", t_mk, None, "MKUSER", t_mk)]

    ol = _MultiStreamOpenLabRepo(
        {"kinerja_dokter_pk": SyncState("kinerja_dokter_pk", datetime(2026, 11, 29, 7, 59, 0), 0, 0, 0, 0, None)}
    )
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(pk_rows),  # type: ignore[arg-type]
        simrs_repo=None,
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, skip_missing_order=False),
        additional_streams=[(_FakeInfRepo(mk_rows), "kinerja_dokter_mk", "ytd")],  # type: ignore[list-item]
    )

    summary = worker.run_once()
    assert summary.fetched_raw == 2
    assert summary.upserted_rows == 2
    assert [name for name, _ in ol.upserts] == ["kinerja_dokter_pk", "kinerja_dokter_mk"]
    assert ol.states["kinerja_dokter_pk"].watermark_id == 12
    assert ol.states["kinerja_dokter_mk"].watermark_ts == t_mk
    assert ol.states["kinerja_dokter_mk"].watermark_id == 301


def test_worker_drain_covers_all_streams_and_rejects_unknown() -> None:
    t_pk = datetime(2026, 11, 29, 8, 5, 0)
    t_mk = datetime(2026, 11, 29, 9, 30, 0)
    pk_rows = [RawDoctorValidationRow(12, "ORD-OK", "312611290003", "0403000007", t_pk, None, "ADMIN", t_pk)]
    mk_rows = [RawDoctorValidationRow(301, "ORD-MCU", "312611290009", "0501000001", t_mk, None, "MKUSER", t_mk)]

    ol = _MultiStreamOpenLabRepo(
        {"kinerja_dokter_pk": SyncState("kinerja_dokter_pk", datetime(2026, 11, 29, 7, 59, 0), 0, 0, 0, 0, None)}
    )
    worker = KinerjaDokterSyncWorker(
        infinity_repo=_FakeInfRepo(pk_rows),  # type: ignore[arg-type]
        simrs_repo=None,
        openlab_repo=ol,  # type: ignore[arg-type]
        settings=Settings(_env_file=None, skip_missing_order=False),
        additional_streams=[(_FakeInfRepo(mk_rows), "kinerja_dokter_mk", "ytd")],  # type: ignore[list-item]
    )

    seen: list[str] = []
    dsum = worker.drain(progress_callback=lambda n, s: seen.append(f"batch{n}"))
    assert dsum.batches == 2
    assert dsum.fetched_raw == 2
    assert dsum.upserted_rows == 2
    assert [name for name, _ in ol.upserts] == ["kinerja_dokter_pk", "kinerja_dokter_mk"]
    assert seen == ["batch1", "batch1"]  # numbering restarts per stream

    try:
        worker.drain_stream("does_not_exist")
    except ValueError as exc:
        assert "does_not_exist" in str(exc)
    else:
        raise AssertionError("drain_stream should reject unknown stream names")
