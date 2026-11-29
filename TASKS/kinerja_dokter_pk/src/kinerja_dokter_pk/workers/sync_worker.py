"""Persistent daemon & one-shot sync worker for Kinerja Dokter PK."""

from __future__ import annotations

import signal
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import datetime, timedelta

import structlog

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.db.infinity_repo import InfinityDoctorValidationRepo
from kinerja_dokter_pk.db.openlab_repo import OpenLabKinerjaRepo
from kinerja_dokter_pk.db.simrs_repo import SimrsOrderRepo
from kinerja_dokter_pk.models import BatchSummary, DrainSummary, KinerjaDokterRow, OrderTimestamps


@dataclass(frozen=True)
class StreamSpec:
    """One independent watermark stream (PK validations, MK validations, ...)."""

    repo: InfinityDoctorValidationRepo
    stream_name: str
    initial_watermark: str


def parse_watermark_value(raw: str, *, now: datetime | None = None) -> datetime:
    """Parse ``ytd`` / ``year_start``, 14/8-digit, or ISO watermark configuration."""
    s = (raw or "").strip()
    lowered = s.lower()
    if lowered in ("ytd", "year_start"):
        ref = now or datetime.now()
        return datetime(ref.year, 1, 1, 0, 0, 0)
    if s.isdigit() and len(s) == 14:
        return datetime.strptime(s, "%Y%m%d%H%M%S")
    if s.isdigit() and len(s) == 8:
        return datetime.strptime(s, "%Y%m%d")
    return datetime.fromisoformat(s).replace(tzinfo=None)


def parse_end_bound(raw: str) -> datetime:
    """Parse ``--to`` upper bound, defaulting date-only inputs to ``23:59:59``."""
    s = (raw or "").strip()
    if s.isdigit() and len(s) == 8:
        dt = datetime.strptime(s, "%Y%m%d")
        return dt.replace(hour=23, minute=59, second=59)
    if len(s) == 10 and s[4] == "-" and s[7] == "-":
        dt = datetime.fromisoformat(s).replace(tzinfo=None)
        return dt.replace(hour=23, minute=59, second=59)
    return parse_watermark_value(s)


def compute_next_daily_run(now: datetime, hour: int, minute: int) -> datetime:
    """Compute the next wall-clock occurrence of ``HH:MM`` strictly after ``now``."""
    candidate = now.replace(hour=hour, minute=minute, second=0, microsecond=0)
    if candidate <= now:
        candidate += timedelta(days=1)
    return candidate


class KinerjaDokterSyncWorker:
    """High-performance Infinity -> OpenLab worklist (or SIMRS PG) -> OpenLab PG UPSERT worker."""

    def __init__(
        self,
        *,
        infinity_repo: InfinityDoctorValidationRepo,
        openlab_repo: OpenLabKinerjaRepo,
        settings: Settings,
        simrs_repo: SimrsOrderRepo | None = None,
        additional_streams: Sequence[tuple[InfinityDoctorValidationRepo, str, str]] = (),
    ) -> None:
        self._simrs = simrs_repo
        self._openlab = openlab_repo
        self._settings = settings
        self._log = structlog.get_logger("kinerja_worker")
        self._stop_requested = False
        self._streams: list[StreamSpec] = [
            StreamSpec(infinity_repo, settings.stream_name, settings.initial_watermark)
        ]
        for repo, stream_name, initial_watermark in additional_streams:
            self._streams.append(StreamSpec(repo, stream_name, initial_watermark))

    def request_stop(self) -> None:
        self._stop_requested = True

    def _has_hit_limit(self) -> bool:
        return any(spec.repo.last_fetch_hit_limit for spec in self._streams)

    def run_once(self, *, until_ts: datetime | None = None) -> BatchSummary:
        """Execute one incremental delta cycle for every registered stream."""
        t0 = time.perf_counter()
        summaries = [self._run_stream(spec, until_ts) for spec in self._streams]
        if len(summaries) == 1:
            return summaries[0]
        return BatchSummary(
            fetched_raw=sum(s.fetched_raw for s in summaries),
            qualified_rows=sum(s.qualified_rows for s in summaries),
            simrs_matched=sum(s.simrs_matched for s in summaries),
            simrs_skipped=sum(s.simrs_skipped for s in summaries),
            upserted_rows=sum(s.upserted_rows for s in summaries),
            next_watermark_ts=summaries[0].next_watermark_ts,
            next_watermark_id=summaries[0].next_watermark_id,
            elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
        )

    def _run_stream(self, spec: StreamSpec, until_ts: datetime | None) -> BatchSummary:
        t0 = time.perf_counter()
        initial_wm = parse_watermark_value(spec.initial_watermark)
        state = self._openlab.get_or_init_state(spec.stream_name, initial_wm)

        if until_ts is not None:
            raw_rows = spec.repo.fetch_delta(
                state.watermark_ts,
                state.watermark_id,
                self._settings.batch_size,
                until_ts=until_ts,
            )
        else:
            raw_rows = spec.repo.fetch_delta(
                state.watermark_ts,
                state.watermark_id,
                self._settings.batch_size,
            )
        if not raw_rows:
            return BatchSummary(
                fetched_raw=0,
                qualified_rows=0,
                simrs_matched=0,
                simrs_skipped=0,
                upserted_rows=0,
                next_watermark_ts=state.watermark_ts,
                next_watermark_id=state.watermark_id,
                elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
            )

        # Track maximum (ts_datetime, result_id) across ALL fetched rows so excluded/unmatched
        # rows never trap the watermark in an infinite loop.
        next_ts = state.watermark_ts
        next_id = state.watermark_id
        for row in raw_rows:
            row_ts = row.ts_datetime or next_ts
            if (row_ts, row.result_id) > (next_ts, next_id):
                next_ts = row_ts
                next_id = row.result_id

        excluded_prefixes = self._settings.parsed_excluded_prefixes()
        candidate_rows = [
            r
            for r in raw_rows
            if r.ext_sample_id
            and r.ext_test_id
            and not (excluded_prefixes and r.ext_sample_id[:4] in excluded_prefixes)
        ]

        if not candidate_rows:
            self._openlab.upsert_batch_and_advance_state(
                [],
                stream_name=spec.stream_name,
                next_ts=next_ts,
                next_id=next_id,
                skipped_simrs=0,
            )
            return BatchSummary(
                fetched_raw=len(raw_rows),
                qualified_rows=0,
                simrs_matched=0,
                simrs_skipped=0,
                upserted_rows=0,
                next_watermark_ts=next_ts,
                next_watermark_id=next_id,
                elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
            )

        doctor_names = spec.repo.get_doctor_names()
        demo_map = spec.repo.fetch_order_demographics([r.order_id for r in candidate_rows])
        req_demos = set(self._settings.parsed_required_demo_ids())

        qualified: list[tuple[str, str, str, datetime | None, str, str]] = []
        for row in candidate_rows:
            dinfo = demo_map.get(row.order_id)
            if dinfo is None or not dinfo.doctor_code:
                continue
            if not req_demos.issubset(dinfo.present_demo_ids):
                continue
            doc_name = doctor_names.get(dinfo.doctor_code, "").strip()
            if not doc_name:
                continue
            qualified.append(
                (
                    row.ext_sample_id,
                    row.ext_test_id,
                    doc_name,
                    row.val_date,
                    row.val_user,
                    row.order_id,
                )
            )

        if not qualified:
            self._openlab.upsert_batch_and_advance_state(
                [],
                stream_name=spec.stream_name,
                next_ts=next_ts,
                next_id=next_id,
                skipped_simrs=0,
            )
            return BatchSummary(
                fetched_raw=len(raw_rows),
                qualified_rows=0,
                simrs_matched=0,
                simrs_skipped=0,
                upserted_rows=0,
                next_watermark_ts=next_ts,
                next_watermark_id=next_id,
                elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
            )

        source = self._settings.effective_order_source()
        resolved_orders: dict[tuple[str, str], OrderTimestamps] = {}
        header_dts: dict[str, datetime | None] = {}

        if source in ("worklist", "worklist_then_simrs"):
            wl_items, header_dts = self._openlab.fetch_worklist_order_times(
                [item[0] for item in qualified],
                chunk_size=self._settings.worklist_chunk_size,
            )
            resolved_orders.update(wl_items)

        if (
            source in ("simrs", "worklist_then_simrs")
            and self._simrs is not None
        ):
            unmatched_regs = [
                reg for reg, kd, *_ in qualified if (reg, kd) not in resolved_orders
            ]
            if unmatched_regs:
                simrs_dts = self._simrs.fetch_order_item_datetimes(
                    unmatched_regs,
                    chunk_size=self._settings.simrs_chunk_size,
                )
                for (reg, kd), dt in simrs_dts.items():
                    if (reg, kd) not in resolved_orders and dt is not None:
                        resolved_orders[(reg, kd)] = OrderTimestamps(
                            tgl_tindakan=dt,
                            tgl_daftar=header_dts.get(reg) or dt,
                        )

        out_rows: list[KinerjaDokterRow] = []
        matched_cnt = 0
        skipped_cnt = 0
        skip_missing = self._settings.resolved_skip_missing_order()
        for reg_no, kd_tind, doc_name, tgl_hasil, val_user, _ in qualified:
            ts_info = resolved_orders.get((reg_no, kd_tind))
            if ts_info is None:
                if skip_missing:
                    skipped_cnt += 1
                    continue
                tgl_tind = tgl_hasil
                tgl_dftr = header_dts.get(reg_no) or tgl_hasil
            else:
                matched_cnt += 1
                tgl_tind = ts_info.tgl_tindakan or tgl_hasil
                tgl_dftr = ts_info.tgl_daftar or tgl_tind

            out_rows.append(
                KinerjaDokterRow(
                    no_pendaftaran=reg_no,
                    no_pendaftaran_lab=reg_no,
                    kd_tindakan_periksa=kd_tind,
                    tgl_tindakan=tgl_tind,
                    tgl_hasil=tgl_hasil,
                    userid=val_user,
                    tgl_daftar=tgl_dftr,
                    nm_pelaksana=doc_name,
                    send_status=int(self._settings.default_send_status),
                    send_status_2=int(self._settings.default_send_status_2),
                )
            )

        upserted = self._openlab.upsert_batch_and_advance_state(
            out_rows,
            stream_name=spec.stream_name,
            next_ts=next_ts,
            next_id=next_id,
            skipped_simrs=skipped_cnt,
        )

        summary = BatchSummary(
            fetched_raw=len(raw_rows),
            qualified_rows=len(qualified),
            simrs_matched=matched_cnt,
            simrs_skipped=skipped_cnt,
            upserted_rows=upserted,
            next_watermark_ts=next_ts,
            next_watermark_id=next_id,
            elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
        )
        self._log.info(
            "Synced Kinerja Dokter batch",
            stream=spec.stream_name,
            order_source=source,
            fetched=summary.fetched_raw,
            qualified=summary.qualified_rows,
            order_matched=summary.simrs_matched,
            order_skipped=summary.simrs_skipped,
            upserted=summary.upserted_rows,
            watermark_ts=summary.next_watermark_ts.isoformat(sep=" "),
            watermark_id=summary.next_watermark_id,
            elapsed_ms=summary.elapsed_ms,
        )
        return summary

    def _sleep_interruptible(self, seconds: float) -> None:
        deadline = time.monotonic() + max(0.0, seconds)
        while not self._stop_requested and time.monotonic() < deadline:
            time.sleep(min(0.5, max(0.0, deadline - time.monotonic())))

    def _sleep_until(self, target: datetime) -> None:
        while not self._stop_requested:
            remaining = (target - datetime.now()).total_seconds()
            if remaining <= 0:
                return
            time.sleep(min(1.0, remaining))

    def drain_stream(
        self,
        stream_name: str,
        *,
        until_ts: datetime | None = None,
        progress_callback: Callable[[int, BatchSummary], None] | None = None,
    ) -> DrainSummary:
        """Drain one named stream to exhaustion (or up to ``until_ts``)."""
        spec = next((s for s in self._streams if s.stream_name == stream_name), None)
        if spec is None:
            raise ValueError(f"Unknown stream '{stream_name}'")
        t0 = time.perf_counter()
        initial_wm = parse_watermark_value(spec.initial_watermark)
        state = self._openlab.get_or_init_state(spec.stream_name, initial_wm)

        batches = 0
        total_fetched = 0
        total_qualified = 0
        total_matched = 0
        total_skipped = 0
        total_upserted = 0
        last_wm_ts = state.watermark_ts
        last_wm_id = state.watermark_id

        while not self._stop_requested:
            summary = self._run_stream(spec, until_ts)
            batches += 1
            total_fetched += summary.fetched_raw
            total_qualified += summary.qualified_rows
            total_matched += summary.simrs_matched
            total_skipped += summary.simrs_skipped
            total_upserted += summary.upserted_rows
            last_wm_ts = summary.next_watermark_ts
            last_wm_id = summary.next_watermark_id

            if progress_callback is not None:
                progress_callback(batches, summary)

            if summary.fetched_raw == 0 or not spec.repo.last_fetch_hit_limit:
                break

            pause_sec = self._settings.backlog_pause_ms / 1000.0
            if pause_sec > 0:
                self._sleep_interruptible(pause_sec)

        drain_summary = DrainSummary(
            batches=batches,
            fetched_raw=total_fetched,
            qualified_rows=total_qualified,
            simrs_matched=total_matched,
            simrs_skipped=total_skipped,
            upserted_rows=total_upserted,
            next_watermark_ts=last_wm_ts,
            next_watermark_id=last_wm_id,
            elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
        )
        self._log.info(
            "Completed drain cycle",
            stream=spec.stream_name,
            batches=drain_summary.batches,
            fetched=drain_summary.fetched_raw,
            qualified=drain_summary.qualified_rows,
            order_matched=drain_summary.simrs_matched,
            order_skipped=drain_summary.simrs_skipped,
            upserted=drain_summary.upserted_rows,
            watermark_ts=drain_summary.next_watermark_ts.isoformat(sep=" "),
            watermark_id=drain_summary.next_watermark_id,
            elapsed_ms=drain_summary.elapsed_ms,
        )
        return drain_summary

    def drain(
        self,
        *,
        until_ts: datetime | None = None,
        progress_callback: Callable[[int, BatchSummary], None] | None = None,
    ) -> DrainSummary:
        """Drain every registered stream sequentially."""
        t0 = time.perf_counter()
        batches = 0
        fetched = 0
        qualified = 0
        matched = 0
        skipped = 0
        upserted = 0
        last_ts = datetime.min
        last_id = 0
        for spec in self._streams:
            ds = self.drain_stream(
                spec.stream_name,
                until_ts=until_ts,
                progress_callback=progress_callback,
            )
            batches += ds.batches
            fetched += ds.fetched_raw
            qualified += ds.qualified_rows
            matched += ds.simrs_matched
            skipped += ds.simrs_skipped
            upserted += ds.upserted_rows
            last_ts, last_id = ds.next_watermark_ts, ds.next_watermark_id

        aggregate = DrainSummary(
            batches=batches,
            fetched_raw=fetched,
            qualified_rows=qualified,
            simrs_matched=matched,
            simrs_skipped=skipped,
            upserted_rows=upserted,
            next_watermark_ts=last_ts,
            next_watermark_id=last_id,
            elapsed_ms=round((time.perf_counter() - t0) * 1000.0, 2),
        )
        self._log.info(
            "Completed drain for all streams",
            batches=aggregate.batches,
            fetched=aggregate.fetched_raw,
            qualified=aggregate.qualified_rows,
            order_matched=aggregate.simrs_matched,
            order_skipped=aggregate.simrs_skipped,
            upserted=aggregate.upserted_rows,
            elapsed_ms=aggregate.elapsed_ms,
        )
        return aggregate

    def _run_daily_cycle(self) -> None:
        max_attempts = int(self._settings.daily_max_retries)
        for attempt in range(1, max_attempts + 1):
            if self._stop_requested:
                return
            try:
                self.drain()
                return
            except Exception as exc:
                backoff = min(
                    self._settings.error_backoff_base_sec * (2 ** (attempt - 1)),
                    self._settings.error_backoff_max_sec,
                )
                self._log.exception(
                    "Daily scheduled sync failed",
                    attempt=attempt,
                    max_attempts=max_attempts,
                    backoff_sec=backoff,
                    error=str(exc),
                )
                try:
                    self._openlab.record_error(self._settings.stream_name, str(exc))
                except Exception:
                    pass
                if attempt < max_attempts and not self._stop_requested:
                    self._sleep_interruptible(backoff)

    def run_forever(self) -> int:
        """Run persistent daemon sync (daily midnight schedule or interval polling)."""

        def _handle_signal(signum: int, _frame: object) -> None:
            self._log.info("Shutdown signal received", signal=signum)
            self._stop_requested = True

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                signal.signal(sig, _handle_signal)
            except ValueError:
                pass

        self._log.info(
            "Starting Kinerja Dokter PK daemon",
            stream=self._settings.stream_name,
            schedule_mode=self._settings.schedule_mode,
            schedule_time=self._settings.schedule_time,
            run_on_start=self._settings.run_on_start,
            order_source=self._settings.effective_order_source(),
            simrs_enabled=self._settings.simrs_enabled,
            poll_sec=self._settings.poll_interval_sec,
            batch_size=self._settings.batch_size,
        )

        if self._settings.schedule_mode == "daily":
            if self._settings.run_on_start and not self._stop_requested:
                self._run_daily_cycle()

            while not self._stop_requested:
                hour, minute = self._settings.parsed_schedule_time()
                now = datetime.now()
                next_run = compute_next_daily_run(now, hour, minute)
                wait_sec = round(max(0.0, (next_run - now).total_seconds()), 1)
                self._log.info(
                    "Waiting for next scheduled sync",
                    next_run_at=next_run.isoformat(sep=" "),
                    wait_sec=wait_sec,
                )
                self._sleep_until(next_run)
                if self._stop_requested:
                    break
                self._run_daily_cycle()

            self._log.info("Kinerja Dokter PK daemon stopped cleanly")
            return 0

        consecutive_errors = 0
        last_heartbeat = time.monotonic()

        while not self._stop_requested:
            try:
                summary = self.run_once()
                consecutive_errors = 0
                if self._has_hit_limit() and not self._stop_requested:
                    pause_sec = self._settings.backlog_pause_ms / 1000.0
                    if pause_sec > 0:
                        self._sleep_interruptible(pause_sec)
                    continue
                now = time.monotonic()
                if (now - last_heartbeat) >= self._settings.heartbeat_interval_sec:
                    self._log.info(
                        "Daemon heartbeat",
                        watermark_ts=summary.next_watermark_ts.isoformat(sep=" "),
                        watermark_id=summary.next_watermark_id,
                    )
                    last_heartbeat = now
                sleep_sec = self._settings.poll_interval_sec
            except Exception as exc:
                consecutive_errors += 1
                backoff = min(
                    self._settings.error_backoff_base_sec * (2 ** (consecutive_errors - 1)),
                    self._settings.error_backoff_max_sec,
                )
                self._log.exception(
                    "Sync cycle failed; backing off",
                    attempt=consecutive_errors,
                    backoff_sec=backoff,
                    error=str(exc),
                )
                try:
                    self._openlab.record_error(self._settings.stream_name, str(exc))
                except Exception:
                    pass
                sleep_sec = backoff

            self._sleep_interruptible(sleep_sec)

        self._log.info("Kinerja Dokter PK daemon stopped cleanly")
        return 0
