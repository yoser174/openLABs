"""Orchestrates one Infinity aggregate + native QC/Cal + bottle fetch and PostgreSQL merge per period."""

from __future__ import annotations

import time
from dataclasses import dataclass

import structlog

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_recap_repo import InfinityRecapRepo
from infinity_test_recap.db.openlab_recap_repo import OpenLabRecapRepo
from infinity_test_recap.models import QcCalRow, ReagentBottleRow, RecapRow


@dataclass(frozen=True, slots=True)
class RecapPeriodStats:
    """Outcome of one period run."""

    periode: str
    fetched: int
    skipped: int
    inserted: int
    updated: int
    deleted: int
    elapsed_ms: float
    qc_cal_fetched: int = 0
    qc_runs_total: int = 0
    cal_runs_total: int = 0
    bottles_fetched: int = 0


class RecapWorker:
    """Runs the read-only Infinity aggregate and merges the result into OpenLab PostgreSQL."""

    def __init__(
        self,
        settings: Settings,
        infinity_repo: InfinityRecapRepo,
        openlab_repo: OpenLabRecapRepo | None = None,
    ) -> None:
        self._settings = settings
        self._infinity = infinity_repo
        self._openlab = openlab_repo
        self._log = structlog.get_logger("recap_worker")
        self.last_rows: list[RecapRow] = []
        self.last_qc_cal_rows: list[QcCalRow] = []
        self.last_bottle_rows: list[ReagentBottleRow] = []
        self._modules_synced = False

    def run_period(self, periode: str, *, dry_run: bool = False) -> RecapPeriodStats:
        """Fetch one period and (unless ``dry_run``) upsert + prune it atomically."""
        started_at = time.perf_counter()
        rows = self._infinity.fetch_period_counts(periode)
        skipped = self._infinity.last_skipped
        self.last_rows = rows

        qc_cal_rows: list[QcCalRow] = []
        if getattr(self._settings, "recap_sync_qc_cal", True) and hasattr(
            self._infinity, "fetch_period_qc_cal"
        ):
            try:
                qc_cal_rows = self._infinity.fetch_period_qc_cal(periode)
            except Exception as exc:
                self._log.warning(
                    "Native QC/Calibration sync failed; continuing patient recap",
                    periode=periode,
                    error=str(exc),
                )
        self.last_qc_cal_rows = qc_cal_rows

        bottle_rows: list[ReagentBottleRow] = []
        if getattr(self._settings, "recap_sync_bottles", True) and hasattr(
            self._infinity, "fetch_period_reagent_bottles"
        ):
            try:
                bottle_rows = self._infinity.fetch_period_reagent_bottles(periode)
            except Exception as exc:
                self._log.warning(
                    "Reagent bottle tracking sync failed; continuing recap",
                    periode=periode,
                    error=str(exc),
                )
        self.last_bottle_rows = bottle_rows

        inserted = updated = deleted = 0
        if not dry_run:
            if self._openlab is None:
                raise RuntimeError("OpenLab repository is required when dry_run=False")
            allow_prune = bool(rows)
            if not rows:
                self._log.warning(
                    "Infinity returned zero rows; previous recap rows are kept (prune skipped)",
                    periode=periode,
                )
            if hasattr(self._openlab, "upsert_instruments"):
                inst_catalog = getattr(self._infinity, "instrument_catalog", {})
                seen_inst_ids = [r.instrument_id for r in rows if r.instrument_id]
                if inst_catalog or seen_inst_ids:
                    self._openlab.upsert_instruments(inst_catalog, seen_inst_ids)

            if (
                not self._modules_synced
                and hasattr(self._infinity, "fetch_instrument_modules")
                and hasattr(self._openlab, "upsert_instrument_modules")
            ):
                try:
                    modules = self._infinity.fetch_instrument_modules()
                    if modules:
                        self._openlab.upsert_instrument_modules(modules)
                    self._modules_synced = True
                except Exception as exc:
                    self._log.warning("Could not sync instrument modules", error=str(exc))

            if hasattr(self._openlab, "upsert_instrument_test_mappings"):
                inst_test_pairs = list(getattr(self._infinity, "instrument_test_mappings", ()))
                inst_test_pairs.extend(
                    (r.instrument_id, r.r_tests) for r in rows if r.instrument_id and r.r_tests
                )
                if inst_test_pairs:
                    self._openlab.upsert_instrument_test_mappings(
                        inst_test_pairs,
                        getattr(self._infinity, "test_catalog", {}),
                    )

            if hasattr(self._openlab, "sync_test_uses"):
                use_catalog = getattr(self._infinity, "test_use_catalog", {})
                if use_catalog:
                    try:
                        self._openlab.sync_test_uses(
                            use_catalog,
                            getattr(self._infinity, "test_catalog", {}),
                        )
                    except Exception as exc:
                        self._log.warning("Could not sync tTests.Use metadata", error=str(exc))

            if hasattr(self._openlab, "upsert_work_units"):
                wu_pairs = [(r.work_unit, r.instrument_id) for r in rows if r.work_unit]
                if wu_pairs:
                    self._openlab.upsert_work_units(wu_pairs)

            inserted, updated, deleted = self._openlab.upsert_period(
                periode,
                rows,
                allow_prune=allow_prune,
                force_locked=self._settings.recap_force_locked,
            )

            if qc_cal_rows and hasattr(self._openlab, "upsert_qc_cal_period"):
                self._openlab.upsert_qc_cal_period(
                    periode,
                    qc_cal_rows,
                    allow_prune=True,
                    force_locked=self._settings.recap_force_locked,
                )

            if bottle_rows and hasattr(self._openlab, "upsert_reagent_bottles_period"):
                self._openlab.upsert_reagent_bottles_period(
                    periode,
                    bottle_rows,
                    allow_prune=True,
                    force_locked=self._settings.recap_force_locked,
                )

        qc_runs_total = sum(r.run_count for r in qc_cal_rows if r.run_type == "QC")
        cal_runs_total = sum(r.run_count for r in qc_cal_rows if r.run_type == "CALIBRATOR")
        elapsed_ms = (time.perf_counter() - started_at) * 1000.0
        stats = RecapPeriodStats(
            periode=periode,
            fetched=len(rows),
            skipped=skipped,
            inserted=inserted,
            updated=updated,
            deleted=deleted,
            elapsed_ms=elapsed_ms,
            qc_cal_fetched=len(qc_cal_rows),
            qc_runs_total=qc_runs_total,
            cal_runs_total=cal_runs_total,
            bottles_fetched=len(bottle_rows),
        )
        self._log.info(
            "Recap period completed",
            periode=periode,
            fetched=stats.fetched,
            skipped=stats.skipped,
            inserted=stats.inserted,
            updated=stats.updated,
            deleted=stats.deleted,
            qc_cal_fetched=stats.qc_cal_fetched,
            qc_runs=stats.qc_runs_total,
            cal_runs=stats.cal_runs_total,
            bottles_fetched=stats.bottles_fetched,
            elapsed_ms=round(elapsed_ms, 1),
            dry_run=dry_run,
        )
        return stats

    def run(self, periods: list[str], *, dry_run: bool = False) -> list[RecapPeriodStats]:
        """Run every requested period sequentially (one Infinity query per period)."""
        return [self.run_period(periode, dry_run=dry_run) for periode in periods]
