"""Unit tests for the recap worker orchestration."""

from __future__ import annotations

from infinity_test_recap.config import Settings
from infinity_test_recap.models import InstrumentModuleRow, QcCalRow, ReagentBottleRow, RecapRow
from infinity_test_recap.workers.recap_worker import RecapWorker


class FakeInfinityRepo:
    def __init__(self, rows: list[RecapRow], skipped: int = 0) -> None:
        self.rows = rows
        self.last_skipped = skipped
        self.calls: list[str] = []
        self.instrument_catalog = {"572||1": "Cobas 1"}
        self.test_catalog = {"260107": "Glukosa"}
        self.test_use_catalog = {"260107": 1}
        self.qc_cal_rows: list[QcCalRow] = []
        self.bottle_rows: list[ReagentBottleRow] = []
        self.module_rows: list[InstrumentModuleRow] = []

    def fetch_period_counts(self, periode: str) -> list[RecapRow]:
        self.calls.append(periode)
        return self.rows

    def fetch_period_qc_cal(self, periode: str) -> list[QcCalRow]:
        return list(self.qc_cal_rows)

    def fetch_period_reagent_bottles(self, periode: str) -> list[ReagentBottleRow]:
        return list(self.bottle_rows)

    def fetch_instrument_modules(self) -> list[InstrumentModuleRow]:
        return list(self.module_rows)


class FakeOpenLabRepo:
    def __init__(self) -> None:
        self.calls: list[tuple[str, int, bool]] = []
        self.instrument_calls: list[tuple[dict[str, str], list[str]]] = []
        self.workunit_calls: list[list[tuple[str, str]]] = []
        self.qc_cal_calls: list[tuple[str, int]] = []
        self.bottle_calls: list[tuple[str, int]] = []
        self.module_calls: list[int] = []
        self.test_use_calls: list[dict[str, int]] = []

    def upsert_instruments(self, instruments: dict[str, str], seen_ids: list[str] = ()) -> int:
        self.instrument_calls.append((dict(instruments), list(seen_ids)))
        return len(instruments)

    def upsert_instrument_modules(self, modules: list[InstrumentModuleRow]) -> int:
        self.module_calls.append(len(modules))
        return len(modules)

    def sync_test_uses(self, test_uses: dict[str, int], test_names: dict[str, str] = ()) -> int:
        self.test_use_calls.append(dict(test_uses))
        return len(test_uses)

    def upsert_work_units(self, work_units: list[tuple[str, str]]) -> int:
        pairs = list(work_units)
        self.workunit_calls.append(pairs)
        return len(pairs)

    def upsert_qc_cal_period(self, periode: str, rows: list[QcCalRow], **kwargs) -> tuple[int, int, int]:
        self.qc_cal_calls.append((periode, len(rows)))
        return len(rows), 0, 0

    def upsert_reagent_bottles_period(self, periode: str, rows: list[ReagentBottleRow], **kwargs) -> tuple[int, int, int]:
        self.bottle_calls.append((periode, len(rows)))
        return len(rows), 0, 0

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


def test_worker_syncs_native_qc_cal_bottles_and_modules() -> None:
    infinity = FakeInfinityRepo([_row()])
    infinity.module_rows = [InstrumentModuleRow("572||1||c502-1-1", "572||1", "c502-1-1", "c502")]
    infinity.qc_cal_rows = [
        QcCalRow("202611", "572||1", "572||1||c502-1-1", "", "260107", "QC", "PCCC1", 5),
        QcCalRow("202611", "572||1", "572||1||c502-1-1", "", "260107", "CALIBRATOR", "CFAS", 2),
    ]
    infinity.bottle_rows = [
        ReagentBottleRow("202611", "572||1", "572||1||c502-1-1", "260107", 2, 1, 1, "LOT-A")
    ]
    openlab = FakeOpenLabRepo()
    worker = RecapWorker(_settings(), infinity, openlab)

    stats = worker.run_period("202611", dry_run=False)

    assert stats.qc_cal_fetched == 2
    assert stats.qc_runs_total == 5
    assert stats.cal_runs_total == 2
    assert stats.bottles_fetched == 1
    assert openlab.module_calls == [1]
    assert openlab.test_use_calls == [{"260107": 1}]
    assert openlab.qc_cal_calls == [("202611", 2)]
    assert openlab.bottle_calls == [("202611", 1)]
