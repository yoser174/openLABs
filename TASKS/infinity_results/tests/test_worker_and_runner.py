"""Unit tests for ResultSyncWorker and DaemonRunner."""

from __future__ import annotations

from dataclasses import replace
from datetime import date, datetime, time

from infinity_results.config import Settings
from infinity_results.domain.models import (
    MasterCatalog,
    OrderDemographics,
    RawInfinityResult,
    TestCatalogEntry,
    WatermarkState,
)
from infinity_results.workers.result_worker import ResultSyncWorker
from infinity_results.workers.runner import DaemonRunner


def _sample_catalog() -> MasterCatalog:
    return MasterCatalog(
        tests_by_test_id={
            "TST_HB": TestCatalogEntry(
                test_id="TST_HB",
                test_code="1101",
                test_name="Hemoglobin",
                show_order="1",
                primary_unit="g/dL",
                dec_primary_unit=1,
                group_name="DL",
                grouping_id="1",
                grouping_name="HEMATOLOGI",
                supergrouping_name="PK",
            )
        },
        instruments_by_id={"INS1": "XN-1000"},
        doctors_by_code={"DR1": "dr. Sari"},
        valid_filter_codes=frozenset({"RJ"}),
        loaded_at_monotonic=999999999.0,
    )


def _raw(result_id: int, ts: datetime, test_id: str = "TST_HB", order_id1: str = "1001") -> RawInfinityResult:
    return RawInfinityResult(
        result_id=result_id,
        ts_datetime=ts,
        value_result="13.2",
        flag_status="",
        val_user="OP1",
        val_date=ts.date(),
        val_hour=ts.time(),
        value_result_date=ts.date(),
        instrument_id="INS1",
        test_id=test_id,
        ext_test_id="EX1",
        order_id=f"ORD_{result_id}",
        order_id1=order_id1,
        sample_id=f"31261124{result_id:04d}",
        ext_patient_id="RM1",
        register_date=ts.date(),
        register_hour=time(8, 0, 0),
        ref_method="SLS",
        ref_literal=None,
        ref_low=12,
        ref_high=16,
    )


class _FakeInfinityRepo:
    def __init__(self, *, batches=None, sample_rows=None, window_batches=None, hit_limit=False) -> None:
        self._batches = list(batches or [])
        self._sample_rows = list(sample_rows or [])
        self._window_batches = list(window_batches or [])
        self.catalog = _sample_catalog()
        self.demo_calls = 0
        self.comment_calls = 0
        self.refresh_calls = 0
        self.last_fetch_hit_limit = hit_limit

    def load_master_catalog(self, *, force: bool = False) -> MasterCatalog:
        return self.catalog

    def maybe_refresh_catalog(self, catalog: MasterCatalog) -> MasterCatalog:
        self.refresh_calls += 1
        return catalog

    def fetch_delta_by_ts(self, watermark_ts, watermark_id, limit):
        if not self._batches:
            return []
        return self._batches.pop(0)

    def fetch_delta_by_val_datetime(self, val_date, val_sec, watermark_id, limit):
        if not self._batches:
            return []
        return self._batches.pop(0)

    def fetch_results_by_sample_id(self, sample_id: str):
        return self._sample_rows

    def fetch_results_window(self, start_ts, end_ts, cursor_ts, cursor_id, limit):
        if not self._window_batches:
            return []
        return self._window_batches.pop(0)

    def fetch_demographics_batch(self, order_id1s, *, valid_filter_codes):
        self.demo_calls += 1
        return {
            "1001": OrderDemographics(
                visit_number="VN1",
                order_number="ON1",
                doctor_code="DR1",
                has_valid_filter=True,
            ),
            "1002": OrderDemographics(
                visit_number="VN2",
                order_number="ON2",
                doctor_code="DR1",
                has_valid_filter=False,
            ),
        }

    def fetch_comments_batch(self, result_ids):
        self.comment_calls += 1
        return {(r_id, f"ORD_{r_id}"): "Normal" for r_id in result_ids}


class _FakeOpenLabRepo:
    def __init__(self) -> None:
        self.state = WatermarkState(
            stream_name="infinity_results",
            watermark_ts=datetime(2026, 11, 24, 9, 0, 0),
            watermark_id=0,
            watermark_val_date=date(2026, 11, 24),
            watermark_val_sec=9 * 3600,
        )
        self.upserted_batches = []
        self.state_updates = 0
        self.only_upserts = []

    def get_or_init_state(self, stream_name: str, default_ts: datetime) -> WatermarkState:
        return self.state

    def upsert_results_and_advance_watermark(self, rows, *, new_state: WatermarkState):
        self.state_updates += 1
        self.upserted_batches.append(list(rows))
        self.state = new_state
        return len(rows), 0

    def upsert_results_only(self, rows):
        self.only_upserts.append(list(rows))
        return len(rows), 0


def test_worker_idle_does_zero_enrichment_and_zero_pg_writes() -> None:
    inf_repo = _FakeInfinityRepo(batches=[[]])
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    stats = worker.run_once()
    assert stats.fetched == 0
    assert inf_repo.demo_calls == 0
    assert inf_repo.comment_calls == 0
    assert ol_repo.state_updates == 0


def test_worker_filters_and_advances_watermark_even_when_rows_skipped() -> None:
    ts1 = datetime(2026, 11, 24, 10, 0, 0)
    ts2 = datetime(2026, 11, 24, 10, 1, 0)
    batch1 = [
        _raw(1, ts1, test_id="TST_HB", order_id1="1001"),  # kept
        _raw(2, ts1, test_id="NOT_IN_REPORT10", order_id1="1001"),  # skipped catalog
        _raw(3, ts2, test_id="TST_HB", order_id1="1002"),  # skipped demo 116
    ]
    batch2 = [
        _raw(4, ts2, test_id="NOT_IN_REPORT10", order_id1="1001"),  # all skipped
    ]
    inf_repo = _FakeInfinityRepo(batches=[batch1, batch2])
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    s1 = worker.run_once()
    assert s1.fetched == 3
    assert s1.transformed == 1
    assert s1.skipped_catalog == 1
    assert s1.skipped_demographic == 1
    assert s1.inserted == 1
    assert ol_repo.state.watermark_id == 3
    assert ol_repo.state.watermark_ts == ts2

    # Batch 2 has 0 surviving rows, yet watermark must still advance to ID 4!
    s2 = worker.run_once()
    assert s2.fetched == 1
    assert s2.transformed == 0
    assert s2.skipped_catalog == 1
    assert ol_repo.state.watermark_id == 4


def test_worker_sync_sample_and_backfill_do_not_touch_live_watermark() -> None:
    ts1 = datetime(2026, 11, 24, 8, 0, 0)
    ts2 = datetime(2026, 11, 24, 8, 5, 0)
    inf_repo = _FakeInfinityRepo(
        sample_rows=[_raw(50, ts1)],
        window_batches=[[_raw(51, ts1)], [_raw(52, ts2)]],
    )
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(
        Settings(_env_file=None, batch_size=1, backlog_pause_ms=0),
        inf_repo,  # type: ignore[arg-type]
        ol_repo,  # type: ignore[arg-type]
    )

    stats_dry, rows_dry = worker.sync_sample("312611240050", dry_run=True)
    assert stats_dry.transformed == 1
    assert len(rows_dry) == 1
    assert ol_repo.only_upserts == []

    stats_live, _ = worker.sync_sample("312611240050", dry_run=False)
    assert stats_live.inserted == 1
    assert ol_repo.state_updates == 0

    bf_stats = worker.backfill(ts1, ts2, dry_run=False)
    assert bf_stats.fetched == 2
    assert bf_stats.inserted == 2
    assert ol_repo.state_updates == 0


def test_watermark_uses_max_ts_when_newest_row_has_no_timestamp() -> None:
    ts1 = datetime(2026, 11, 24, 10, 0, 0)
    ts2 = datetime(2026, 11, 24, 10, 5, 0)
    batch = [
        _raw(1, ts1, order_id1="1001"),
        _raw(2, ts2, order_id1="1001"),
        replace(_raw(3, ts2, order_id1="1001"), ts_datetime=None),
    ]
    inf_repo = _FakeInfinityRepo(batches=[batch])
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    stats = worker.run_once()

    assert stats.fetched == 3
    assert stats.transformed == 3
    assert ol_repo.state.watermark_ts == ts2
    assert ol_repo.state.watermark_id == 2


def test_watermark_does_not_regress_on_stale_batch() -> None:
    prev_ts = datetime(2026, 11, 24, 10, 0, 0)
    stale_batch = [_raw(7, datetime(2026, 11, 24, 9, 0, 0), order_id1="1001")]
    inf_repo = _FakeInfinityRepo(batches=[stale_batch])
    ol_repo = _FakeOpenLabRepo()
    ol_repo.state = WatermarkState(
        stream_name="infinity_results",
        watermark_ts=prev_ts,
        watermark_id=10,
        watermark_val_date=date(2026, 11, 24),
        watermark_val_sec=10 * 3600,
    )
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    worker.run_once()

    assert ol_repo.state.watermark_ts == prev_ts
    assert ol_repo.state.watermark_id == 10


def test_watermark_stays_put_when_no_row_has_usable_timestamp() -> None:
    prev_ts = datetime(2026, 11, 24, 9, 0, 0)
    batch = [
        replace(_raw(5, prev_ts, order_id1="1001"), ts_datetime=None),
        replace(_raw(6, prev_ts, order_id1="1001"), ts_datetime=None),
    ]
    inf_repo = _FakeInfinityRepo(batches=[batch])
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    stats = worker.run_once()

    assert stats.fetched == 2
    assert ol_repo.state.watermark_ts == prev_ts
    assert ol_repo.state.watermark_id == 6


def test_runner_error_backoff_calculation() -> None:
    runner = DaemonRunner(
        Settings(_env_file=None, error_backoff_base_sec=5.0, error_backoff_max_sec=30.0)
    )
    assert runner._compute_error_backoff(1) == 5.0
    assert runner._compute_error_backoff(2) == 10.0
    assert runner._compute_error_backoff(3) == 20.0
    assert runner._compute_error_backoff(4) == 30.0
    assert runner._compute_error_backoff(10) == 30.0


def test_worker_has_more_and_skips_redundant_pg_write_on_stale_batch() -> None:
    ts1 = datetime(2026, 11, 24, 10, 0, 0)
    inf_repo = _FakeInfinityRepo(
        batches=[[_raw(11, ts1, order_id1="1001")]],
        hit_limit=True,
    )
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None, batch_size=500), inf_repo, ol_repo)  # type: ignore[arg-type]

    stats = worker.run_once()
    assert stats.fetched == 1
    assert stats.has_more is True

    # Stale batch with only non-catalog row: no transformed rows, no state change -> skip PG write
    stale_row = _raw(5, datetime(2026, 11, 24, 9, 0, 0), test_id="NOT_IN_REPORT10", order_id1="1001")
    inf_stale = _FakeInfinityRepo(batches=[[stale_row]], hit_limit=True)
    ol_stale = _FakeOpenLabRepo()
    ol_stale.state = WatermarkState(
        stream_name="infinity_results",
        watermark_ts=ts1,
        watermark_id=10,
        watermark_val_date=date(2026, 11, 24),
        watermark_val_sec=10 * 3600,
    )
    worker_stale = ResultSyncWorker(Settings(_env_file=None), inf_stale, ol_stale)  # type: ignore[arg-type]
    stale_stats = worker_stale.run_once()
    assert stale_stats.has_more is False
    assert ol_stale.state_updates == 0


def test_worker_does_not_repeat_catalog_refresh_for_known_unknown_test_ids() -> None:
    ts1 = datetime(2026, 11, 24, 10, 0, 0)
    ts2 = datetime(2026, 11, 24, 10, 1, 0)
    b1 = [_raw(1, ts1, test_id="NOT_IN_REPORT10", order_id1="1001")]
    b2 = [_raw(2, ts2, test_id="NOT_IN_REPORT10", order_id1="1001")]
    b3 = [_raw(3, ts2, test_id="NOT_IN_REPORT10", order_id1="1001")]

    inf_repo = _FakeInfinityRepo(batches=[b1, b2, b3])
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(Settings(_env_file=None), inf_repo, ol_repo)  # type: ignore[arg-type]

    worker.run_once()
    worker.run_once()
    assert inf_repo.refresh_calls == 1

    # Simulate catalog reload changing epoch -> known-missing cache resets
    inf_repo.catalog = replace(inf_repo.catalog, loaded_at_monotonic=1000000100.0)
    worker.run_once()
    assert inf_repo.refresh_calls == 2


def test_backfill_uses_max_cursor_key_when_last_row_has_null_ts() -> None:
    ts1 = datetime(2026, 11, 24, 8, 0, 0)
    ts2 = datetime(2026, 11, 24, 8, 5, 0)
    seen_cursors: list[tuple[datetime, int]] = []

    class _WindowRepo(_FakeInfinityRepo):
        def fetch_results_window(self, start_ts, end_ts, cursor_ts, cursor_id, limit):
            seen_cursors.append((cursor_ts, cursor_id))
            return super().fetch_results_window(start_ts, end_ts, cursor_ts, cursor_id, limit)

    inf_repo = _WindowRepo(
        window_batches=[
            [_raw(51, ts2), replace(_raw(52, ts2), ts_datetime=None)],
            [_raw(53, datetime(2026, 11, 24, 8, 10, 0))],
        ]
    )
    ol_repo = _FakeOpenLabRepo()
    worker = ResultSyncWorker(
        Settings(_env_file=None, batch_size=2, backlog_pause_ms=0),
        inf_repo,  # type: ignore[arg-type]
        ol_repo,  # type: ignore[arg-type]
    )
    bf = worker.backfill(ts1, datetime(2026, 11, 24, 9, 0, 0), dry_run=True)
    assert bf.fetched == 3
    assert seen_cursors[0] == (ts1, 0)
    assert seen_cursors[1] == (ts2, 51)
