"""Worker for bridging active SIMRS lab orders, OpenLab resend queue, and NW retries."""

from __future__ import annotations

import time
from collections import Counter
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone

import structlog

from hl7_bridge.config import Settings
from hl7_bridge.db.openlab_repo import NackEntry, OpenLabRepo
from hl7_bridge.db.pg_listener import PostgresNotifyListener
from hl7_bridge.db.simrs_repo import SimrsRepo
from hl7_bridge.domain.hl7_builder import build_oml_o21, build_orm_o01
from hl7_bridge.domain.models import LabOrder, ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.transport.outbox import OutboxWriter


@dataclass(slots=True)
class OrderBatchStats:
    """Counters summarizing one ``OrderWorker.run_once()`` cycle."""

    fetched: int = 0
    bridged: int = 0
    resends: int = 0
    retried_ok: int = 0
    nacked: int = 0
    skipped: int = 0
    duration_ms: float = 0.0


def _ensure_utc(dt: datetime) -> datetime:
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt


class OrderWorker:
    """Processes new SIMRS orders, OpenLab ``kirim_order`` resends, and ``NW`` retries."""

    STREAM_NAME = "order_new"

    def __init__(
        self,
        settings: Settings,
        simrs_repo: SimrsRepo,
        openlab_repo: OpenLabRepo,
        validator_router: ValidatorRouter,
        mllp_client: MLLPClient | None = None,
        *,
        outbox_writer: OutboxWriter | None = None,
        notify_listener: PostgresNotifyListener | None = None,
        utc_now: Callable[[], datetime] | None = None,
        monotonic_now: Callable[[], float] | None = None,
    ) -> None:
        if settings.mllp_active and mllp_client is None:
            raise ValueError("mllp_client is required when MLLP transport is active")
        if settings.file_outbox_enabled and outbox_writer is None:
            raise ValueError("outbox_writer is required when file outbox transport is enabled")
        self._settings = settings
        self._simrs = simrs_repo
        self._openlab = openlab_repo
        self._validator_router = validator_router
        self._mllp = mllp_client
        self._outbox = outbox_writer
        self._notify_listener = notify_listener
        self._utc_now = utc_now or (lambda: datetime.now(timezone.utc))
        self._monotonic_now = monotonic_now or time.monotonic
        self._log = structlog.get_logger("order_worker")

        # In-memory idle caches to eliminate redundant PostgreSQL round-trips.
        self._watermark_cache: tuple[datetime, str] | None = None
        self._next_retry_at: datetime | None = None
        self._retry_gate_initialized: bool = False
        self._last_retry_safety_check: float = 0.0
        self._last_resend_safety_check: float = 0.0
        self._last_lookback_check: float = 0.0
        self._lookback_seen_skipped: set[str] = set()

    def _merge_next_retry_at(self, candidate: datetime | None) -> None:
        if candidate is None:
            return
        cand_utc = _ensure_utc(candidate)
        if self._next_retry_at is None or cand_utc < self._next_retry_at:
            self._next_retry_at = cand_utc

    def _flush_batch(
        self,
        *,
        accepted_orders: Sequence[LabOrder],
        nacked_items: Sequence[NackEntry],
        validator_increments: dict[str, int],
        validator_date: date,
        stream_name: str | None,
        new_watermark: tuple[datetime, str] | None,
        clear_resend_nomors: Sequence[str],
        clear_retry_regs: Sequence[str],
    ) -> None:
        earliest_retry = self._openlab.persist_new_orders_batch(
            accepted_orders,
            nacked_items=nacked_items,
            validator_increments=validator_increments,
            validator_date=validator_date,
            max_retry_attempts=self._settings.max_retry_attempts,
            stream_name=stream_name,
            new_watermark=new_watermark,
            clear_resend_nomors=clear_resend_nomors,
            clear_retry_regs=clear_retry_regs,
        )
        if stream_name == self.STREAM_NAME and new_watermark is not None:
            self._watermark_cache = new_watermark
        self._merge_next_retry_at(earliest_retry)

    def _assign_nomor_lab(
        self,
        entries: Sequence[tuple[str, datetime | None, LabOrder | None]],
    ) -> None:
        """Attach a stable ``nomor_lab`` before writing ORM files.

        Existing ``worklist_header`` rows are reused so resends keep the same number;
        orders without a header reserve fresh numbers from the daily generator.
        """
        pending: dict[str, LabOrder] = {}
        for _, _, order in entries:
            if order is not None and not order.nomor_lab:
                pending.setdefault(order.no_pendaftaran, order)
        if not pending:
            return

        existing = self._openlab.fetch_nomor_lab(list(pending))
        missing: list[LabOrder] = []
        for reg, order in pending.items():
            nomor = existing.get(reg)
            if nomor:
                order.nomor_lab = nomor
            else:
                missing.append(order)

        if missing:
            reserved = self._openlab.reserve_nomor_lab(len(missing))
            for order, nomor in zip(missing, reserved):
                order.nomor_lab = nomor

    def _execute_batch(
        self,
        entries: Sequence[tuple[str, datetime | None, LabOrder | None]],
        *,
        source: str,
        stats: OrderBatchStats,
    ) -> None:
        """Send a batch of ``NW`` orders over MLLP and flush results in 1 DB transaction."""
        today = date.today()
        if self._settings.file_outbox_enabled:
            self._assign_nomor_lab(entries)
        accepted_orders: list[LabOrder] = []
        nacked_items: list[NackEntry] = []
        validator_increments: Counter[str] = Counter()
        clear_resend_nomors: list[str] = []
        clear_retry_regs: list[str] = []
        last_safe_watermark: tuple[datetime, str] | None = None
        is_stream = source == "stream"
        is_resend = source == "kirim_order"
        is_retry = source == "retry"

        for reg, sys_dt, order in entries:
            if order is None:
                self._log.warning(
                    "Order has no header or active items; skipping",
                    no_reg=reg,
                    source=source,
                )
                if is_stream and sys_dt is not None:
                    last_safe_watermark = (sys_dt, reg)
                    self._lookback_seen_skipped.add(reg)
                elif source == "lookback":
                    self._lookback_seen_skipped.add(reg)
                elif is_resend:
                    clear_resend_nomors.append(reg)
                elif is_retry:
                    clear_retry_regs.append(reg)
                stats.skipped += 1
                continue

            if self._settings.mllp_active or not self._settings.file_outbox_enabled:
                validator, should_inc = self._validator_router.select_validator(
                    order.kd_poli,
                    today=today,
                    mutate=True,
                )
            else:
                validator, should_inc = ValidatorDoctor.EMPTY, False

            outbox_path = None
            latency_ms = 0.0
            ack_code = "DISABLED"

            if self._settings.file_outbox_enabled:
                assert self._outbox is not None
                _, orm_msg = build_orm_o01(
                    order,
                    control_code="NW",
                    sending_app=self._settings.orm_sending_app,
                    sending_facility=self._settings.orm_sending_facility,
                    receiving_app=self._settings.orm_receiving_app,
                    receiving_facility=self._settings.orm_receiving_facility,
                    pv1_patient_class=self._settings.orm_pv1_patient_class,
                    pv1_admit_source=self._settings.orm_pv1_admit_source,
                )
                try:
                    outbox_path = self._outbox.write(
                        orm_msg,
                        order_key=order.order_number or order.no_pendaftaran,
                        control_code="NW",
                    ).path
                except Exception as exc:
                    if should_inc:
                        self._validator_router.rollback_in_memory_increment(today, validator.dokter_id)
                    self._flush_batch(
                        accepted_orders=accepted_orders,
                        nacked_items=nacked_items,
                        validator_increments=dict(validator_increments),
                        validator_date=today,
                        stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
                        new_watermark=last_safe_watermark if is_stream else None,
                        clear_resend_nomors=clear_resend_nomors,
                        clear_retry_regs=clear_retry_regs,
                    )
                    self._log.error(
                        "Outbox write error; flushed completed prefix without advancing past failed order",
                        no_reg=order.no_pendaftaran,
                        source=source,
                        flushed_accepted=len(accepted_orders),
                        error=str(exc),
                    )
                    raise
                ack_code = "FILE"

            if self._settings.mllp_active:
                assert self._mllp is not None
                cid, hl7_msg = build_oml_o21(
                    order,
                    validator,
                    control_code="NW",
                    include_cara_bayar_in_orc=self._settings.include_cara_bayar_in_orc,
                )

                t0 = self._monotonic_now()
                try:
                    ack = self._mllp.send_message(hl7_msg, expected_control_id=cid)
                except Exception as exc:
                    if should_inc:
                        self._validator_router.rollback_in_memory_increment(today, validator.dokter_id)
                    # Flush already-acknowledged orders so mid-batch transport drops never lose work.
                    self._flush_batch(
                        accepted_orders=accepted_orders,
                        nacked_items=nacked_items,
                        validator_increments=dict(validator_increments),
                        validator_date=today,
                        stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
                        new_watermark=last_safe_watermark if is_stream else None,
                        clear_resend_nomors=clear_resend_nomors,
                        clear_retry_regs=clear_retry_regs,
                    )
                    self._log.error(
                        "MLLP transport error; flushed completed prefix without advancing past failed order",
                        no_reg=order.no_pendaftaran,
                        source=source,
                        flushed_accepted=len(accepted_orders),
                        error=str(exc),
                    )
                    raise

                latency_ms = round((self._monotonic_now() - t0) * 1000.0, 1)

                if not ack.is_accepted:
                    if should_inc:
                        self._validator_router.rollback_in_memory_increment(today, validator.dokter_id)
                    reason = ack.text_message or ack.raw
                    nacked_items.append(
                        NackEntry(
                            no_pendaftaran=order.no_pendaftaran,
                            error=f"HL7 {ack.ack_code}: {reason}",
                            hl7_payload=hl7_msg,
                        )
                    )
                    if is_stream and sys_dt is not None:
                        last_safe_watermark = (sys_dt, reg)
                        self._lookback_seen_skipped.add(reg)
                    elif source == "lookback":
                        self._lookback_seen_skipped.add(reg)
                    elif is_resend:
                        clear_resend_nomors.append(reg)
                    stats.nacked += 1
                    self._log.error(
                        "HL7 NACK received; queued for retry",
                        no_reg=order.no_pendaftaran,
                        norm=order.norm,
                        source=source,
                        ack=ack.ack_code,
                        reason=ack.text_message,
                        latency_ms=latency_ms,
                    )
                    continue
                ack_code = ack.ack_code

            accepted_orders.append(order)
            if should_inc:
                validator_increments[validator.dokter_id] += 1
            if is_stream and sys_dt is not None:
                last_safe_watermark = (sys_dt, reg)
            elif is_resend:
                clear_resend_nomors.append(reg)
            elif is_retry:
                clear_retry_regs.append(reg)

            if is_resend:
                stats.resends += 1
            elif is_retry:
                stats.retried_ok += 1
            else:
                stats.bridged += 1

            self._log.info(
                "Order bridged",
                no_reg=order.no_pendaftaran,
                norm=order.norm,
                poli=order.kd_poli,
                items=len(order.items),
                validator=validator.dokter_id,
                source=source,
                ack=ack_code,
                latency_ms=latency_ms,
                transport=self._settings.transport,
                outbox_path=str(outbox_path) if outbox_path is not None else None,
                infinity_enabled=self._settings.infinity_enabled,
            )

        self._flush_batch(
            accepted_orders=accepted_orders,
            nacked_items=nacked_items,
            validator_increments=dict(validator_increments),
            validator_date=today,
            stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
            new_watermark=last_safe_watermark if is_stream else None,
            clear_resend_nomors=clear_resend_nomors,
            clear_retry_regs=clear_retry_regs,
        )

    def _process_new_stream(self, stats: OrderBatchStats) -> None:
        if self._watermark_cache is None:
            self._watermark_cache = self._openlab.get_watermark(
                self.STREAM_NAME,
                self._settings.initial_watermark,
            )
        wm_ts, wm_tie = self._watermark_cache

        refs = self._simrs.fetch_changed_order_refs(
            wm_ts,
            wm_tie,
            self._settings.batch_size,
            cancelled=False,
        )
        if not refs:
            return

        stats.fetched += len(refs)
        wm_map = {reg: sys_dt for reg, sys_dt in refs}
        orders = self._simrs.fetch_orders_by_reg_nos(
            [reg for reg, _ in refs],
            cancelled=False,
            watermark_map=wm_map,
        )
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(reg, sys_dt, orders_by_reg.get(reg)) for reg, sys_dt in refs]
        self._execute_batch(entries, source="stream", stats=stats)

    def _process_lookback_sweep(self, stats: OrderBatchStats) -> None:
        """Catch late-committed SIMRS orders whose ``sysdatetime`` fell behind ``wm_ts``."""
        lookback_sec = self._settings.watermark_lookback_sec
        if lookback_sec <= 0 or self._watermark_cache is None:
            return
        now_mono = self._monotonic_now()
        if self._last_lookback_check <= 0.0:
            self._last_lookback_check = now_mono
            return
        if (now_mono - self._last_lookback_check) < self._settings.lookback_interval_sec:
            return
        self._last_lookback_check = now_mono

        wm_ts, _ = self._watermark_cache
        lookback_start = wm_ts - timedelta(seconds=lookback_sec)
        refs = self._simrs.fetch_changed_order_refs(
            lookback_start,
            "",
            self._settings.batch_size,
            cancelled=False,
        )
        if not refs:
            return

        candidate_regs = [
            reg
            for reg, sys_dt in refs
            if sys_dt <= wm_ts and reg not in self._lookback_seen_skipped
        ]
        if not candidate_regs:
            return

        existing = self._openlab.fetch_existing_worklist_headers(candidate_regs)
        missing_regs = [reg for reg in candidate_regs if reg not in existing]
        if not missing_regs:
            return

        self._log.info(
            "Lookback sweep recovered late-committed SIMRS orders",
            count=len(missing_regs),
            sample=missing_regs[:5],
            lookback_sec=lookback_sec,
        )
        orders = self._simrs.fetch_orders_by_reg_nos(missing_regs, cancelled=False)
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(reg, None, orders_by_reg.get(reg)) for reg in missing_regs]
        self._execute_batch(entries, source="lookback", stats=stats)

    def _should_check_resend_queue(self) -> bool:
        if self._notify_listener is None:
            return True
        now_mono = self._monotonic_now()
        if self._notify_listener.consume_resend_signal():
            self._last_resend_safety_check = now_mono
            return True
        if (now_mono - self._last_resend_safety_check) >= self._settings.idle_safety_recheck_sec:
            self._last_resend_safety_check = now_mono
            return True
        return False

    def _process_resend_queue(self, stats: OrderBatchStats) -> None:
        if not self._should_check_resend_queue():
            return

        nomors = self._openlab.fetch_resend_queue(limit=50)
        if not nomors:
            return

        orders = self._simrs.fetch_orders_by_reg_nos(nomors, cancelled=False)
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(nomor, None, orders_by_reg.get(nomor)) for nomor in nomors]
        self._execute_batch(entries, source="kirim_order", stats=stats)

    def _should_check_due_retries(self) -> bool:
        now_mono = self._monotonic_now()
        if not self._retry_gate_initialized:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("NW")
            self._retry_gate_initialized = True
            self._last_retry_safety_check = now_mono

        now_utc = _ensure_utc(self._utc_now())
        if self._next_retry_at is None:
            if (now_mono - self._last_retry_safety_check) < self._settings.idle_safety_recheck_sec:
                return False
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("NW")
            self._last_retry_safety_check = now_mono
            if self._next_retry_at is None:
                return False

        return now_utc >= self._next_retry_at

    def _process_due_retries(self, stats: OrderBatchStats) -> None:
        if not self._should_check_due_retries():
            return

        due_regs = self._openlab.fetch_due_retries("NW", limit=20)
        if not due_regs:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("NW")
            return

        orders = self._simrs.fetch_orders_by_reg_nos(due_regs, cancelled=False)
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(reg, None, orders_by_reg.get(reg)) for reg in due_regs]
        try:
            self._execute_batch(entries, source="retry", stats=stats)
        finally:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("NW")
            self._last_retry_safety_check = self._monotonic_now()

    def run_once(self) -> OrderBatchStats:
        """Execute one complete cycle: new stream -> resend queue -> due retries."""
        t0 = self._monotonic_now()
        stats = OrderBatchStats()

        self._process_new_stream(stats)
        self._process_lookback_sweep(stats)
        if self._settings.bridge_active:
            self._process_resend_queue(stats)
        if self._settings.mllp_active:
            self._process_due_retries(stats)

        stats.duration_ms = round((self._monotonic_now() - t0) * 1000.0, 1)
        total_ok = stats.bridged + stats.resends + stats.retried_ok
        if total_ok > 1 or stats.nacked or stats.skipped:
            self._log.info(
                "Batch summary",
                bridged=stats.bridged,
                resends=stats.resends,
                retried_ok=stats.retried_ok,
                nacked=stats.nacked,
                skipped=stats.skipped,
                duration_ms=stats.duration_ms,
            )
        elif total_ok == 1:
            self._log.debug(
                "Single-order batch complete",
                bridged=stats.bridged,
                resends=stats.resends,
                retried_ok=stats.retried_ok,
                duration_ms=stats.duration_ms,
            )
        else:
            self._log.debug("Idle poll", duration_ms=stats.duration_ms)

        return stats
