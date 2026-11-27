"""Unit tests for the recap worker orchestration."""

from __future__ import annotations

from infinity_test_recap.config import Settings
from infinity_test_recap.models import RecapRow
from infinity_test_recap.workers.recap_worker import RecapWorker


class FakeInfinityRepo:
    def __init__(self, rows: list[RecapRow], skipped: int = 0) -> None:
        self.rows = rows
        self.last_skipped = skipped
        self.calls: list[str] = []
        self.instrument_catalog = {"572||1": "Cobas 1"}

    def fetch_period_counts(self, periode: str) -> list[RecapRow]:
        self.calls.append(periode)
        return self.rows


class FakeOpenLabRepo:
    def __init__(self) -> None:
        self.calls: list[tuple[str, int, bool]] = []
        self.instrument_calls: list[tuple[dict[str, str], list[str]]] = []
        self.workunit_calls: list[list[tuple[str, str]]] = []

    def upsert_instruments(self, instruments: dict[str, str], seen_ids: list[str] = ()) -> int:
        self.instrument_calls.append((dict(instruments), list(seen_ids)))
        return len(instruments)

    def upsert_work_units(self, work_units: list[tuple[str, str]]) -> int:
        pairs = list(work_units)
        self.workunit_calls.append(pairs)
        return len(pairs)

    def upsert_period(
        self,
        periode: str,
        rows: list[RecapRow],
        *,
        allow_prune: bool = True,
        force_locked: bool = False,
    ) -> tuple[int, int, int]:
        self.calls.append((periode, len(rows), allow_prune))
        return 2, 1, 0


def _row(order_test: str = "OT-1", instrument_id: str = "", work_unit: str = "") -> RecapRow:
    return RecapRow(
        periode="202611",
        ext_sample_id="ORD-1",
        r_orders="100",
        r_order_tests=order_test,
        r_tests="260107",
        test_name="Glukosa",
        external_code="GLU",
        jum=2,
        instrument_id=instrument_id,
        work_unit=work_unit,
    )


def _settings() -> Settings:
    return Settings(_env_file=None)


def test_dry_run_only_queries_infinity() -> None:
    infinity = FakeInfinityRepo([_row()])
    openlab = FakeOpenLabRepo()
    worker = RecapWorker(_settings(), infinity, openlab)

    stats = worker.run_period("202611", dry_run=True)

    assert infinity.calls == ["202611"]
    assert openlab.calls == []
    assert stats.fetched == 1
    assert stats.inserted == stats.updated == stats.deleted == 0
    assert worker.last_rows == [_row()]


def test_write_merges_and_skips_prune_on_empty_source() -> None:
    infinity = FakeInfinityRepo([])
    openlab = FakeOpenLabRepo()
    worker = RecapWorker(_settings(), infinity, openlab)

    stats = worker.run_period("202611", dry_run=False)

    assert openlab.calls == [("202611", 0, False)]
    assert stats.fetched == 0
    assert stats.deleted == 0


def test_run_processes_periods_sequentially() -> None:
    infinity = FakeInfinityRepo([_row()])
    openlab = FakeOpenLabRepo()
    worker = RecapWorker(_settings(), infinity, openlab)

    stats = worker.run(["202610", "202611"])

    assert [s.periode for s in stats] == ["202610", "202611"]
    assert infinity.calls == ["202610", "202611"]
    assert openlab.calls == [("202610", 1, True), ("202611", 1, True)]


def test_write_syncs_work_units_when_present() -> None:
    rows = [
        _row("OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1"),
        _row("OT-2", "572||1", ""),
    ]
    infinity = FakeInfinityRepo(rows)
    openlab = FakeOpenLabRepo()
    worker = RecapWorker(_settings(), infinity, openlab)

    worker.run_period("202611", dry_run=False)

    assert openlab.workunit_calls == [
        [("Instr.: 6 N. Serie.: MU1#c502#1#1", "572||1")]
    ]
