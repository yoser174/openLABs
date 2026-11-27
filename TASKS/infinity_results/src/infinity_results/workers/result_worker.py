"""Sync worker pipeline transforming read-only Infinity deltas into OpenLab PostgreSQL."""

from __future__ import annotations

import time
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date, datetime

import structlog

from infinity_results.config import Settings
from infinity_results.db.infinity_repo import InfinityRepo
from infinity_results.db.openlab_repo import OpenLabResultRepo
from infinity_results.domain.models import (
    MasterCatalog,
    OpenLabResultRow,
    RawInfinityResult,
    WatermarkState,
)
from infinity_results.domain.rules import (
    parse_date_only,
    parse_time_only,
    time_to_seconds,
)
from infinity_results.domain.transformer import transform_raw_result


@dataclass(frozen=True, slots=True)
class SyncBatchStats:
    """Telemetry returned by one poll, sample sync, or backfill batch."""

    fetched: int = 0
    matched_catalog: int = 0
    skipped_catalog: int = 0
    skipped_demographic: int = 0
    transformed: int = 0
    inserted: int = 0
    updated: int = 0
    has_more: bool = False


def _cursor_key(state: WatermarkState, cursor_mode: str) -> tuple[object, ...]:
    if cursor_mode == "val_datetime":
        return (
            state.watermark_val_date or date.min,
            state.watermark_val_sec,
            state.watermark_id,
        )
    return (state.watermark_ts, state.watermark_id)


def _row_cursor_key(raw: RawInfinityResult, cursor_mode: str) -> tuple[object, ...] | None:
    if cursor_mode == "val_datetime":
        val_date = parse_date_only(raw.val_date)
        if val_date is None:
            return None
        return (val_date, time_to_seconds(raw.val_hour), raw.result_id)
    if raw.ts_datetime is None:
        return None
    return (raw.ts_datetime, raw.result_id)


def _compute_next_state(
    prev_state: WatermarkState,
    raw_rows: Sequence[RawInfinityResult],
    *,
    cursor_mode: str,
) -> tuple[WatermarkState, bool]:
    """Advance the checkpoint to the newest usable row; never regress.

    Returns ``(next_state, advanced)``. Using the maximum cursor value of the whole
    batch (instead of only the last row) keeps the watermark moving when the newest
    row carries an unusable ``TS_TSDateTime`` (NULL or unparsable format).
    """
    best: RawInfinityResult | None = None
    best_key: tuple[object, ...] | None = None
    max_id = prev_state.watermark_id
    for raw in raw_rows:
        max_id = max(max_id, raw.result_id)
        key = _row_cursor_key(raw, cursor_mode)
        if key is not None and (best_key is None or key > best_key):
            best, best_key = raw, key

    if best is None:
        fallback = WatermarkState(
            stream_name=prev_state.stream_name,
            watermark_ts=prev_state.watermark_ts,
            watermark_id=max_id,
            watermark_val_date=prev_state.watermark_val_date,
            watermark_val_sec=prev_state.watermark_val_sec,
            rows_synced_total=prev_state.rows_synced_total,
            last_batch_rows=0,
        )
        return fallback, False

    parsed_val_time = parse_time_only(best.val_hour)
    candidate = WatermarkState(
        stream_name=prev_state.stream_name,
        watermark_ts=best.ts_datetime or prev_state.watermark_ts,
        watermark_id=best.result_id,
        watermark_val_date=parse_date_only(best.val_date) or prev_state.watermark_val_date,
        watermark_val_sec=(
            time_to_seconds(best.val_hour)
            if parsed_val_time is not None
            else prev_state.watermark_val_sec
        ),
        rows_synced_total=prev_state.rows_synced_total,
        last_batch_rows=0,
    )
    if _cursor_key(candidate, cursor_mode) > _cursor_key(prev_state, cursor_mode):
        return candidate, True
    return prev_state, False


class ResultSyncWorker:
    """Pulls incremental validated results from Infinity (read-only) to OpenLab PostgreSQL."""

    def __init__(
        self,
        settings: Settings,
        infinity_repo: InfinityRepo,
        openlab_repo: OpenLabResultRepo,
    ) -> None:
        self._settings = settings
        self._infinity = infinity_repo
        self._openlab = openlab_repo
        self._state: WatermarkState | None = None
        self._known_missing_catalog_ts: float = -1.0
        self._known_missing_tests: set[str] = set()
        self._known_missing_instruments: set[str] = set()
        self._known_missing_doctors: set[str] = set()
        self._log = structlog.get_logger("result_worker")

    def _sync_known_missing_epoch(self, catalog: MasterCatalog) -> None:
        if catalog.loaded_at_monotonic != self._known_missing_catalog_ts:
            self._known_missing_catalog_ts = catalog.loaded_at_monotonic
            self._known_missing_tests.clear()
            self._known_missing_instruments.clear()
            self._known_missing_doctors.clear()

    @staticmethod
    def _record_missing(cache: set[str], items: set[str]) -> None:
        if items and len(cache) + len(items) <= 10_000:
            cache.update(items)

    @property
    def current_state(self) -> WatermarkState | None:
        return self._state

    def invalidate_state_cache(self) -> None:
        """Clear in-memory watermark cache so next cycle reloads from PostgreSQL."""
        self._state = None

    def _ensure_state(self) -> WatermarkState:
        if self._state is None:
            self._state = self._openlab.get_or_init_state(
                self._settings.stream_name,
                self._settings.initial_watermark,
            )
        return self._state

    def transform_batch(
        self,
        raw_rows: Sequence[RawInfinityResult],
    ) -> tuple[list[OpenLabResultRow], int, int]:
        """Filter, batch-enrich, and transform raw Infinity rows into OpenLab rows.

        Returns ``(rows, skipped_catalog, skipped_demographic)``.
        """
        if not raw_rows:
            return [], 0, 0

        catalog = self._infinity.load_master_catalog()
        self._sync_known_missing_epoch(catalog)

        missing_tests = {r.test_id for r in raw_rows if catalog.get_test(r.test_id) is None}
        missing_instruments = {
            r.instrument_id
            for r in raw_rows
            if r.instrument_id and catalog.get_instrument_name(r.instrument_id) is None
        }
        needs_refresh = bool(
            (missing_tests - self._known_missing_tests)
            or (missing_instruments - self._known_missing_instruments)
        )
        if needs_refresh:
            catalog = self._infinity.maybe_refresh_catalog(catalog)
            self._sync_known_missing_epoch(catalog)
            still_missing_tests = {t for t in missing_tests if catalog.get_test(t) is None}
            still_missing_instruments = {
                ins for ins in missing_instruments if catalog.get_instrument_name(ins) is None
            }
            self._record_missing(self._known_missing_tests, still_missing_tests)
            self._record_missing(self._known_missing_instruments, still_missing_instruments)

        matched_pairs = []
        skipped_catalog = 0
        for raw in raw_rows:
            entry = catalog.get_test(raw.test_id)
            if entry is None:
                skipped_catalog += 1
                continue
            matched_pairs.append((raw, entry))

        if not matched_pairs:
            return [], skipped_catalog, 0

        order_id1s = [raw.order_id1 for raw, _ in matched_pairs if raw.order_id1]
        demographics = self._infinity.fetch_demographics_batch(
            order_id1s,
            valid_filter_codes=catalog.valid_filter_codes,
        )

        missing_doctors = {
            demo.doctor_code
            for demo in demographics.values()
            if demo.doctor_code and not catalog.get_doctor_name(demo.doctor_code)
        }
        if missing_doctors - self._known_missing_doctors:
            catalog = self._infinity.maybe_refresh_catalog(catalog)
            self._sync_known_missing_epoch(catalog)
            still_missing_doctors = {
                doc for doc in missing_doctors if not catalog.get_doctor_name(doc)
            }
            self._record_missing(self._known_missing_doctors, still_missing_doctors)

        eligible_pairs = []
        skipped_demographic = 0
        for raw, entry in matched_pairs:
            demo = demographics.get(raw.order_id1)
            if self._settings.require_demographic_filter:
                if demo is None or not demo.has_valid_filter:
                    skipped_demographic += 1
                    continue
            eligible_pairs.append((raw, entry, demo))

        if not eligible_pairs:
            return [], skipped_catalog, skipped_demographic

        comments = self._infinity.fetch_comments_batch(
            [raw.result_id for raw, _, _ in eligible_pairs]
        )

        transformed: list[OpenLabResultRow] = []
        for raw, entry, demo in eligible_pairs:
            comment_text = comments.get((raw.result_id, raw.order_id), "")
            transformed.append(
                transform_raw_result(
                    raw,
                    test_entry=entry,
                    catalog=catalog,
                    demographics=demo,
                    comment_text=comment_text,
                    default_status_send=self._settings.default_status_send,
                )
            )

        return transformed, skipped_catalog, skipped_demographic

    def run_once(self) -> SyncBatchStats:
        """Execute one incremental poll + transform + atomic PostgreSQL upsert cycle."""
        state = self._ensure_state()

        if self._settings.cursor_mode == "val_datetime":
            val_date: date = state.watermark_val_date or state.watermark_ts.date()
            val_sec: int = state.watermark_val_sec
            raw_rows = self._infinity.fetch_delta_by_val_datetime(
                val_date,
                val_sec,
                state.watermark_id,
                self._settings.batch_size,
            )
        else:
            raw_rows = self._infinity.fetch_delta_by_ts(
                state.watermark_ts,
                state.watermark_id,
                self._settings.batch_size,
            )

        if not raw_rows:
            return SyncBatchStats()

        transformed, skipped_cat, skipped_demo = self.transform_batch(raw_rows)
        next_state, advanced = _compute_next_state(
            state,
            raw_rows,
            cursor_mode=self._settings.cursor_mode,
        )
        state_changed = next_state != state
        if transformed or advanced or state_changed:
            inserted, updated = self._openlab.upsert_results_and_advance_watermark(
                transformed,
                new_state=next_state,
            )
        else:
            inserted, updated = 0, 0
        self._state = WatermarkState(
            stream_name=next_state.stream_name,
            watermark_ts=next_state.watermark_ts,
            watermark_id=next_state.watermark_id,
            watermark_val_date=next_state.watermark_val_date,
            watermark_val_sec=next_state.watermark_val_sec,
            rows_synced_total=state.rows_synced_total + inserted + updated,
            last_batch_rows=inserted + updated,
        )

        matched_catalog = len(raw_rows) - skipped_cat
        if not advanced:
            self._log.warning(
                "Watermark did not advance; the same batch will be re-read",
                cursor_mode=self._settings.cursor_mode,
                fetched=len(raw_rows),
                watermark_ts=next_state.watermark_ts.isoformat(sep=" "),
                watermark_id=next_state.watermark_id,
                last_row_ts_raw=repr(raw_rows[-1].ts_raw),
                last_row_ts_type=type(raw_rows[-1].ts_raw).__name__,
            )
        if transformed or skipped_cat or skipped_demo:
            self._log.info(
                "Synced Infinity results batch",
                fetched=len(raw_rows),
                transformed=len(transformed),
                inserted=inserted,
                updated=updated,
                skipped_catalog=skipped_cat,
                skipped_demographic=skipped_demo,
                watermark_ts=next_state.watermark_ts.isoformat(sep=" "),
                watermark_id=next_state.watermark_id,
            )

        has_more = advanced and (
            len(raw_rows) >= self._settings.batch_size
            or bool(getattr(self._infinity, "last_fetch_hit_limit", False))
        )
        return SyncBatchStats(
            fetched=len(raw_rows),
            matched_catalog=matched_catalog,
            skipped_catalog=skipped_cat,
            skipped_demographic=skipped_demo,
            transformed=len(transformed),
            inserted=inserted,
            updated=updated,
            has_more=has_more,
        )

    def sync_sample(
        self,
        sample_id: str,
        *,
        dry_run: bool = False,
    ) -> tuple[SyncBatchStats, list[OpenLabResultRow]]:
        """Fetch and optionally upsert all validated results for one ``SampleID``."""
        raw_rows = self._infinity.fetch_results_by_sample_id(sample_id)
        if not raw_rows:
            return SyncBatchStats(), []

        transformed, skipped_cat, skipped_demo = self.transform_batch(raw_rows)
        inserted = 0
        updated = 0
        if not dry_run and transformed:
            inserted, updated = self._openlab.upsert_results_only(transformed)

        stats = SyncBatchStats(
            fetched=len(raw_rows),
            matched_catalog=len(raw_rows) - skipped_cat,
            skipped_catalog=skipped_cat,
            skipped_demographic=skipped_demo,
            transformed=len(transformed),
            inserted=inserted,
            updated=updated,
        )
        return stats, transformed

    def backfill(
        self,
        start_ts: datetime,
        end_ts: datetime | None = None,
        *,
        dry_run: bool = False,
    ) -> SyncBatchStats:
        """Sync historical results in a ``TS_TSDateTime`` window without changing live watermark."""
        cursor_ts = start_ts
        cursor_id = 0
        total_fetched = 0
        total_matched = 0
        total_skipped_cat = 0
        total_skipped_demo = 0
        total_transformed = 0
        total_inserted = 0
        total_updated = 0

        while True:
            raw_rows = self._infinity.fetch_results_window(
                start_ts,
                end_ts,
                cursor_ts,
                cursor_id,
                self._settings.batch_size,
            )
            if not raw_rows:
                break

            transformed, skipped_cat, skipped_demo = self.transform_batch(raw_rows)
            inserted = 0
            updated = 0
            if not dry_run and transformed:
                inserted, updated = self._openlab.upsert_results_only(transformed)

            total_fetched += len(raw_rows)
            total_matched += len(raw_rows) - skipped_cat
            total_skipped_cat += skipped_cat
            total_skipped_demo += skipped_demo
            total_transformed += len(transformed)
            total_inserted += inserted
            total_updated += updated

            best_key: tuple[datetime, int] | None = None
            for raw in raw_rows:
                if raw.ts_datetime is None:
                    continue
                candidate_key = (raw.ts_datetime, raw.result_id)
                if best_key is None or candidate_key > best_key:
                    best_key = candidate_key

            if best_key is None or best_key <= (cursor_ts, cursor_id):
                break
            cursor_ts, cursor_id = best_key

            self._log.info(
                "Backfill batch processed",
                batch_fetched=len(raw_rows),
                batch_transformed=len(transformed),
                inserted=inserted,
                updated=updated,
                cursor_ts=cursor_ts.isoformat(sep=" "),
                cursor_id=cursor_id,
                dry_run=dry_run,
            )

            if self._settings.backlog_pause_ms > 0:
                time.sleep(self._settings.backlog_pause_ms / 1000.0)

        return SyncBatchStats(
            fetched=total_fetched,
            matched_catalog=total_matched,
            skipped_catalog=total_skipped_cat,
            skipped_demographic=total_skipped_demo,
            transformed=total_transformed,
            inserted=total_inserted,
            updated=total_updated,
        )
