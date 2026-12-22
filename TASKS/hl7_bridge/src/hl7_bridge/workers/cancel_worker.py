"""Worker for bridging cancelled SIMRS test items (``ORC|XO``) and ``XO`` retries."""

from __future__ import annotations

import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timezone

import structlog

from hl7_bridge.config import Settings
from hl7_bridge.db.openlab_repo import NackEntry, OpenLabRepo
from hl7_bridge.db.simrs_repo import SimrsRepo
from hl7_bridge.domain.hl7_builder import build_oml_o21, build_orm_o01
from hl7_bridge.domain.models import LabOrder, ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.transport.outbox import OutboxWriter


@dataclass(slots=True)
class CancelBatchStats:
    """Counters summarizing one ``CancelWorker.run_once()`` cycle."""

    fetched: int = 0
    cancelled: int = 0
    retried_ok: int = 0
    nacked: int = 0
    skipped: int = 0
    duration_ms: float = 0.0


def _ensure_utc(dt: datetime) -> datetime:
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt


class CancelWorker:
    """Processes cancelled SIMRS items (``sts_delete='1'``) and ``XO`` retries."""

    STREAM_NAME = "order_cancel"

    def __init__(
        self,
        settings: Settings,
        simrs_repo: SimrsRepo,
        openlab_repo: OpenLabRepo,
        validator_router: ValidatorRouter,
        mllp_client: MLLPClient | None = None,
        *,
        outbox_writer: OutboxWriter | None = None,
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
        self._utc_now = utc_now or (lambda: datetime.now(timezone.utc))
        self._monotonic_now = monotonic_now or time.monotonic
        self._log = structlog.get_logger("cancel_worker")

        self._watermark_cache: tuple[datetime, str] | None = None
        self._next_retry_at: datetime | None = None
        self._retry_gate_initialized: bool = False
        self._last_retry_safety_check: float = 0.0

    def _merge_next_retry_at(self, candidate: datetime | None) -> None:
        if candidate is None:
            return
        cand_utc = _ensure_utc(candidate)
        if self._next_retry_at is None or cand_utc < self._next_retry_at:
            self._next_retry_at = cand_utc

    def _flush_batch(
        self,
        *,
        cancelled_orders: Sequence[LabOrder],
        nacked_items: Sequence[NackEntry],
        stream_name: str | None,
        new_watermark: tuple[datetime, str] | None,
        clear_retry_regs: Sequence[str],
    ) -> None:
        earliest_retry = self._openlab.persist_cancel_orders_batch(
            cancelled_orders,
            nacked_items=nacked_items,
            max_retry_attempts=self._settings.max_retry_attempts,
            stream_name=stream_name,
            new_watermark=new_watermark,
            clear_retry_regs=clear_retry_regs,
        )
        if stream_name == self.STREAM_NAME and new_watermark is not None:
            self._watermark_cache = new_watermark
        self._merge_next_retry_at(earliest_retry)

    def _assign_nomor_lab(
        self,
        entries: Sequence[tuple[str, datetime | None, LabOrder | None]],
    ) -> None:
        """Attach the stored ``nomor_lab`` for ORM cancel files (never reserves new ones)."""
        pending: dict[str, LabOrder] = {}
        for _, _, order in entries:
            if order is not None and not order.nomor_lab:
                pending.setdefault(order.no_pendaftaran, order)
        if not pending:
            return

        existing = self._openlab.fetch_nomor_lab(list(pending))
        for reg, order in pending.items():
            order.nomor_lab = existing.get(reg, "")

    def _execute_batch(
        self,
        entries: Sequence[tuple[str, datetime | None, LabOrder | None]],
        *,
        source: str,
        stats: CancelBatchStats,
    ) -> None:
        today = date.today()
        if self._settings.file_outbox_enabled:
            self._assign_nomor_lab(entries)
        cancelled_orders: list[LabOrder] = []
        nacked_items: list[NackEntry] = []
        clear_retry_regs: list[str] = []
        last_safe_watermark: tuple[datetime, str] | None = None
        is_stream = source == "stream"
        is_retry = source == "retry"

        for reg, sys_dt, order in entries:
            if order is None:
                self._log.warning(
                    "Cancel ref has no header or cancelled items; skipping",
                    no_reg=reg,
                    source=source,
                )
                if is_stream and sys_dt is not None:
                    last_safe_watermark = (sys_dt, reg)
                elif is_retry:
                    clear_retry_regs.append(reg)
                stats.skipped += 1
                continue

            if self._settings.mllp_active or not self._settings.file_outbox_enabled:
                validator, _ = self._validator_router.select_validator(
                    order.kd_poli,
                    today=today,
                    mutate=False,
                )
            else:
                validator = ValidatorDoctor.EMPTY

            outbox_path = None
            latency_ms = 0.0
            ack_code = "DISABLED"

            if self._settings.file_outbox_enabled:
                assert self._outbox is not None
                _, orm_msg = build_orm_o01(
                    order,
                    control_code="XO",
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
                        control_code="XO",
                    ).path
                except Exception as exc:
                    self._flush_batch(
                        cancelled_orders=cancelled_orders,
                        nacked_items=nacked_items,
                        stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
                        new_watermark=last_safe_watermark if is_stream else None,
                        clear_retry_regs=clear_retry_regs,
                    )
                    self._log.error(
                        "Outbox write error during cancel; flushed completed prefix without advancing past failed order",
                        no_reg=order.no_pendaftaran,
                        source=source,
                        flushed_cancelled=len(cancelled_orders),
                        error=str(exc),
                    )
                    raise
                ack_code = "FILE"

            if self._settings.mllp_active:
                assert self._mllp is not None
                cid, hl7_msg = build_oml_o21(
                    order,
                    validator,
                    control_code="XO",
                    include_cara_bayar_in_orc=False,
                )

                t0 = self._monotonic_now()
                try:
                    ack = self._mllp.send_message(hl7_msg, expected_control_id=cid)
                except Exception as exc:
                    self._flush_batch(
                        cancelled_orders=cancelled_orders,
                        nacked_items=nacked_items,
                        stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
                        new_watermark=last_safe_watermark if is_stream else None,
                        clear_retry_regs=clear_retry_regs,
                    )
                    self._log.error(
                        "MLLP transport error during cancel; flushed completed prefix without advancing past failed order",
                        no_reg=order.no_pendaftaran,
                        source=source,
                        flushed_cancelled=len(cancelled_orders),
                        error=str(exc),
                    )
                    raise

                latency_ms = round((self._monotonic_now() - t0) * 1000.0, 1)

                if not ack.is_accepted:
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
                    stats.nacked += 1
                    self._log.error(
                        "Cancel HL7 NACK received; queued for retry",
                        no_reg=order.no_pendaftaran,
                        norm=order.norm,
                        source=source,
                        ack=ack.ack_code,
                        reason=ack.text_message,
                        latency_ms=latency_ms,
                    )
                    continue
                ack_code = ack.ack_code

            cancelled_orders.append(order)
            if is_stream and sys_dt is not None:
                last_safe_watermark = (sys_dt, reg)
            elif is_retry:
                clear_retry_regs.append(reg)

            if is_retry:
                stats.retried_ok += 1
            else:
                stats.cancelled += 1

            self._log.info(
                "Cancel bridged",
                no_reg=order.no_pendaftaran,
                norm=order.norm,
                poli=order.kd_poli,
                cancelled_items=len(order.items),
                source=source,
                ack=ack_code,
                latency_ms=latency_ms,
                transport=self._settings.transport,
                outbox_path=str(outbox_path) if outbox_path is not None else None,
                infinity_enabled=self._settings.infinity_enabled,
            )

        self._flush_batch(
            cancelled_orders=cancelled_orders,
            nacked_items=nacked_items,
            stream_name=self.STREAM_NAME if is_stream and last_safe_watermark else None,
            new_watermark=last_safe_watermark if is_stream else None,
            clear_retry_regs=clear_retry_regs,
        )

    def _process_cancel_stream(self, stats: CancelBatchStats) -> None:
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
            cancelled=True,
        )
        if not refs:
            return

        stats.fetched += len(refs)
        wm_map = {reg: sys_dt for reg, sys_dt in refs}
        orders = self._simrs.fetch_orders_by_reg_nos(
            [reg for reg, _ in refs],
            cancelled=True,
            watermark_map=wm_map,
        )
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(reg, sys_dt, orders_by_reg.get(reg)) for reg, sys_dt in refs]
        self._execute_batch(entries, source="stream", stats=stats)

    def _should_check_due_retries(self) -> bool:
        now_mono = self._monotonic_now()
        if not self._retry_gate_initialized:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("XO")
            self._retry_gate_initialized = True
            self._last_retry_safety_check = now_mono

        now_utc = _ensure_utc(self._utc_now())
        if self._next_retry_at is None:
            if (now_mono - self._last_retry_safety_check) < self._settings.idle_safety_recheck_sec:
                return False
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("XO")
            self._last_retry_safety_check = now_mono
            if self._next_retry_at is None:
                return False

        return now_utc >= self._next_retry_at

    def _process_due_retries(self, stats: CancelBatchStats) -> None:
        if not self._should_check_due_retries():
            return

        due_regs = self._openlab.fetch_due_retries("XO", limit=20)
        if not due_regs:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("XO")
            return

        orders = self._simrs.fetch_orders_by_reg_nos(due_regs, cancelled=True)
        orders_by_reg = {o.no_pendaftaran: o for o in orders}
        entries = [(reg, None, orders_by_reg.get(reg)) for reg in due_regs]
        try:
            self._execute_batch(entries, source="retry", stats=stats)
        finally:
            self._next_retry_at = self._openlab.get_earliest_pending_retry_at("XO")
            self._last_retry_safety_check = self._monotonic_now()

    def run_once(self) -> CancelBatchStats:
        """Execute one complete cancellation cycle: stream + due ``XO`` retries."""
        t0 = self._monotonic_now()
        stats = CancelBatchStats()

        self._process_cancel_stream(stats)
        if self._settings.mllp_active:
            self._process_due_retries(stats)

        stats.duration_ms = round((self._monotonic_now() - t0) * 1000.0, 1)
        total_ok = stats.cancelled + stats.retried_ok
        if total_ok > 1 or stats.nacked or stats.skipped:
            self._log.info(
                "Cancel batch summary",
                cancelled=stats.cancelled,
                retried_ok=stats.retried_ok,
                nacked=stats.nacked,
                skipped=stats.skipped,
                duration_ms=stats.duration_ms,
            )
        elif total_ok == 1:
            self._log.debug(
                "Single-cancel batch complete",
                cancelled=stats.cancelled,
                retried_ok=stats.retried_ok,
                duration_ms=stats.duration_ms,
            )
        else:
            self._log.debug("Idle cancel poll", duration_ms=stats.duration_ms)

        return stats
