"""Daemon lifecycle runner managing order and cancel polling threads with heartbeats."""

from __future__ import annotations

import logging
import signal
import threading
import time
from typing import Literal

import structlog

from hl7_bridge.config import Settings
from hl7_bridge.db.engines import create_openlab_engine, create_simrs_engine
from hl7_bridge.db.openlab_repo import OpenLabRepo
from hl7_bridge.db.pg_listener import PostgresNotifyListener
from hl7_bridge.db.simrs_repo import SimrsRepo
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.transport.outbox import OutboxWriter
from hl7_bridge.workers.cancel_worker import CancelWorker
from hl7_bridge.workers.order_worker import OrderWorker

RunMode = Literal["all", "orders", "cancels"]


class DaemonRunner:
    """Runs order and/or cancel workers continuously with graceful shutdown and heartbeats."""

    def __init__(
        self,
        settings: Settings,
        *,
        wire_logger: logging.Logger | None = None,
    ) -> None:
        self._settings = settings
        self._wire_logger = wire_logger
        self._stop_event = threading.Event()
        self._order_wake_event = threading.Event()
        self._log = structlog.get_logger("runner")

    def request_stop(self) -> None:
        """Signal all worker loops to terminate cleanly."""
        self._stop_event.set()
        self._order_wake_event.set()

    def _install_signal_handlers(self) -> None:
        def _handle_signal(signum: int, _frame: object) -> None:
            self._log.info("Shutdown signal received", signal=signum)
            self.request_stop()

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                signal.signal(sig, _handle_signal)
            except (ValueError, OSError):
                # Non-main thread or unsupported platform signal
                pass

    def _run_order_loop(
        self,
        simrs_repo: SimrsRepo,
        openlab_repo: OpenLabRepo,
        validator_router: ValidatorRouter,
        *,
        once: bool,
    ) -> None:
        mllp: MLLPClient | None = None
        if self._settings.mllp_active:
            mllp = MLLPClient(
                self._settings.infinity_host,
                self._settings.infinity_order_port,
                timeout_sec=self._settings.mllp_timeout_seconds,
                require_ack=self._settings.mllp_require_ack,
                encoding=self._settings.mllp_encoding,
                wire_logger=self._wire_logger,
            )
        outbox: OutboxWriter | None = None
        if self._settings.file_outbox_enabled:
            outbox = OutboxWriter(
                self._settings.resolved_outbox_dir(),
                encoding=self._settings.outbox_encoding,
                filename_template=self._settings.outbox_filename_template,
            )
        notify_listener: PostgresNotifyListener | None = None
        if self._settings.bridge_active and self._settings.enable_pg_listen and not once:
            notify_listener = PostgresNotifyListener(
                self._settings,
                stop_event=self._stop_event,
                wake_event=self._order_wake_event,
            )
            notify_listener.start()

        worker = OrderWorker(
            self._settings,
            simrs_repo,
            openlab_repo,
            validator_router,
            mllp,
            outbox_writer=outbox,
            notify_listener=notify_listener,
        )
        log = structlog.get_logger("order_worker")
        started_at = time.monotonic()
        last_heartbeat = started_at
        totals = {"bridged": 0, "resends": 0, "retried_ok": 0, "nacked": 0, "errors": 0}

        try:
            while not self._stop_event.is_set():
                cycle_failed = False
                fetched_count = 0
                try:
                    stats = worker.run_once()
                    fetched_count = stats.fetched
                    totals["bridged"] += stats.bridged
                    totals["resends"] += stats.resends
                    totals["retried_ok"] += stats.retried_ok
                    totals["nacked"] += stats.nacked
                except Exception as exc:
                    cycle_failed = True
                    totals["errors"] += 1
                    if mllp is not None:
                        mllp.close()
                    log.error("Order worker cycle failed", error=str(exc))

                if once:
                    break

                now = time.monotonic()
                if (now - last_heartbeat) >= self._settings.heartbeat_interval_sec:
                    log.info(
                        "Heartbeat OK",
                        uptime_sec=int(now - started_at),
                        infinity_enabled=self._settings.infinity_enabled,
                        mllp_connected=mllp.is_connected if mllp is not None else False,
                        pg_listen=notify_listener.is_healthy if notify_listener else False,
                        **totals,
                    )
                    last_heartbeat = now

                # Zero-sleep backlog drain: keep draining immediately if batch was full.
                if not cycle_failed and fetched_count >= self._settings.batch_size:
                    continue

                self._order_wake_event.wait(timeout=self._settings.poll_interval_order_sec)
                self._order_wake_event.clear()
        finally:
            if notify_listener is not None:
                notify_listener.stop()
            if mllp is not None:
                mllp.close()

    def _run_cancel_loop(
        self,
        simrs_repo: SimrsRepo,
        openlab_repo: OpenLabRepo,
        validator_router: ValidatorRouter,
        *,
        once: bool,
    ) -> None:
        mllp: MLLPClient | None = None
        if self._settings.mllp_active:
            mllp = MLLPClient(
                self._settings.infinity_host,
                self._settings.infinity_cancel_port,
                timeout_sec=self._settings.mllp_timeout_seconds,
                require_ack=self._settings.mllp_require_ack,
                encoding=self._settings.mllp_encoding,
                wire_logger=self._wire_logger,
            )
        outbox: OutboxWriter | None = None
        if self._settings.file_outbox_enabled:
            outbox = OutboxWriter(
                self._settings.resolved_outbox_dir(),
                encoding=self._settings.outbox_encoding,
                filename_template=self._settings.outbox_filename_template,
            )
        worker = CancelWorker(
            self._settings,
            simrs_repo,
            openlab_repo,
            validator_router,
            mllp,
            outbox_writer=outbox,
        )
        log = structlog.get_logger("cancel_worker")
        started_at = time.monotonic()
        last_heartbeat = started_at
        totals = {"cancelled": 0, "retried_ok": 0, "nacked": 0, "errors": 0}

        try:
            while not self._stop_event.is_set():
                cycle_failed = False
                fetched_count = 0
                try:
                    stats = worker.run_once()
                    fetched_count = stats.fetched
                    totals["cancelled"] += stats.cancelled
                    totals["retried_ok"] += stats.retried_ok
                    totals["nacked"] += stats.nacked
                except Exception as exc:
                    cycle_failed = True
                    totals["errors"] += 1
                    if mllp is not None:
                        mllp.close()
                    log.error("Cancel worker cycle failed", error=str(exc))

                if once:
                    break

                now = time.monotonic()
                if (now - last_heartbeat) >= self._settings.heartbeat_interval_sec:
                    log.info(
                        "Heartbeat OK",
                        uptime_sec=int(now - started_at),
                        infinity_enabled=self._settings.infinity_enabled,
                        mllp_connected=mllp.is_connected if mllp is not None else False,
                        **totals,
                    )
                    last_heartbeat = now

                if not cycle_failed and fetched_count >= self._settings.batch_size:
                    continue

                if self._stop_event.wait(timeout=self._settings.poll_interval_cancel_sec):
                    break
        finally:
            if mllp is not None:
                mllp.close()

    def run(self, mode: RunMode = "all", *, once: bool = False) -> None:
        """Start the configured worker loop(s) and block until completion or shutdown."""
        self._install_signal_handlers()

        simrs_engine = create_simrs_engine(self._settings)
        openlab_engine = create_openlab_engine(self._settings)
        simrs_repo = SimrsRepo(
            simrs_engine,
            schema=self._settings.simrs_schema,
            cancel_table=self._settings.simrs_cancel_table,
        )
        openlab_repo = OpenLabRepo(openlab_engine, schema=self._settings.openlab_schema)
        validator_router = ValidatorRouter(
            openlab_repo,
            ttl_sec=self._settings.validator_cache_ttl_sec,
        )

        self._log.info(
            "Starting HL7 bridge",
            mode=mode,
            once=once,
            simrs_host=self._settings.simrs_host,
            simrs_port=self._settings.simrs_port,
            simrs_db=self._settings.simrs_db,
            simrs_schema=self._settings.simrs_schema,
            openlab_host=self._settings.openlab_host,
            openlab_port=self._settings.openlab_port,
            infinity_enabled=self._settings.infinity_enabled,
            infinity_host=self._settings.infinity_host,
            transport=self._settings.transport,
            outbox_dir=(
                str(self._settings.resolved_outbox_dir())
                if self._settings.file_outbox_enabled
                else None
            ),
            order_port=self._settings.infinity_order_port,
            cancel_port=self._settings.infinity_cancel_port,
            pg_listen=self._settings.bridge_active
            and self._settings.enable_pg_listen
            and not once,
        )

        try:
            if mode == "orders":
                self._run_order_loop(simrs_repo, openlab_repo, validator_router, once=once)
            elif mode == "cancels":
                self._run_cancel_loop(simrs_repo, openlab_repo, validator_router, once=once)
            else:
                t_orders = threading.Thread(
                    target=self._run_order_loop,
                    args=(simrs_repo, openlab_repo, validator_router),
                    kwargs={"once": once},
                    name="order-worker",
                    daemon=False,
                )
                t_cancels = threading.Thread(
                    target=self._run_cancel_loop,
                    args=(simrs_repo, openlab_repo, validator_router),
                    kwargs={"once": once},
                    name="cancel-worker",
                    daemon=False,
                )
                t_orders.start()
                t_cancels.start()
                while t_orders.is_alive() or t_cancels.is_alive():
                    t_orders.join(timeout=0.5)
                    t_cancels.join(timeout=0.5)
        finally:
            simrs_engine.dispose()
            openlab_engine.dispose()
            self._log.info("HL7 bridge stopped")
