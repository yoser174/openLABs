"""Tests verifying v0.2.0 Turbo Mode batching, partial-flush safety, idle zero-DB, and NOTIFY wakeup."""

from __future__ import annotations

from datetime import date, datetime, timedelta

import pytest

from hl7_bridge.domain.models import ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.workers.order_worker import OrderWorker
from tests.conftest import (
    FakeOpenLabRepo,
    FakeSimrsRepo,
    LoopbackMLLPServer,
    make_sample_order,
    make_test_settings,
)


class _FakeNotifyListener:
    def __init__(self) -> None:
        self._pending = False
        self.healthy = True

    def signal(self) -> None:
        self._pending = True

    def consume_resend_signal(self) -> bool:
        if self._pending:
            self._pending = False
            return True
        return not self.healthy


def test_batch_commit_aggregates_50_orders_into_single_persist_call(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]

    base_dt = datetime(2026, 11, 18, 8, 0, 0)
    for i in range(50):
        reg = f"REG{i + 1:04d}"
        simrs.active_orders[reg] = make_sample_order(
            reg,
            sysdatetime=base_dt + timedelta(seconds=i),
        )

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(settings, simrs, openlab, router, mllp)
            stats = worker.run_once()

    assert stats.fetched == 50
    assert stats.bridged == 50
    assert stats.nacked == 0
    assert openlab.persist_batch_calls == 1
    assert len(openlab.worklist_headers) == 50
    assert len(openlab.worklist_tindakan) == 100
    assert openlab.watermarks["order_new"] == (
        base_dt + timedelta(seconds=49),
        "REG0050",
    )

    today = date.today()
    assert openlab.validator_counts[(today, "ATD")] == 25
    assert openlab.validator_counts[(today, "EWT")] == 25


def test_partial_batch_flush_on_mid_batch_mllp_disconnect(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]

    t1 = datetime(2026, 11, 18, 9, 0, 1)
    t2 = datetime(2026, 11, 18, 9, 0, 2)
    t3 = datetime(2026, 11, 18, 9, 0, 3)
    t4 = datetime(2026, 11, 18, 9, 0, 4)
    simrs.active_orders["REG001"] = make_sample_order("REG001", sysdatetime=t1)
    simrs.active_orders["REG002"] = make_sample_order("REG002", sysdatetime=t2)
    simrs.active_orders["REG003"] = make_sample_order("REG003", sysdatetime=t3)
    simrs.active_orders["REG004"] = make_sample_order("REG004", sysdatetime=t4)

    srv_ref: list[LoopbackMLLPServer] = []

    def responder(msg: str, idx: int) -> str | None:
        if idx <= 2:
            return "MSH|^~\\&|INF|LAB\rMSA|AA|1|OK\r"
        # Accept nothing on #3 and shut down the server so reconnect also fails
        srv_ref[0].stop()
        return None

    srv = LoopbackMLLPServer(responder=responder)
    srv_ref.append(srv)
    srv.start()
    try:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port, timeout_sec=0.5) as mllp:
            worker = OrderWorker(settings, simrs, openlab, router, mllp)
            with pytest.raises(OSError):
                worker.run_once()
    finally:
        srv.stop()

    # Orders #1 and #2 were ACKed and MUST be flushed safely up to (t2, REG002)
    assert set(openlab.worklist_headers.keys()) == {"REG001", "REG002"}
    assert openlab.watermarks["order_new"] == (t2, "REG002")

    # Order #3 failed -> its validator increment was rolled back, leaving total == 2
    today = date.today()
    assert openlab.validator_counts[(today, "ATD")] + openlab.validator_counts[(today, "EWT")] == 2


def test_zero_openlab_queries_during_idle_cycles(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    listener = _FakeNotifyListener()
    mono = [1000.0]

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        settings.idle_safety_recheck_sec = 60.0
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(
                settings,
                simrs,
                openlab,
                router,
                mllp,
                notify_listener=listener,  # type: ignore[arg-type]
                monotonic_now=lambda: mono[0],
            )
            # First startup cycle initializes watermark & retry gate
            worker.run_once()
            openlab.reset_counters()

            # 10 consecutive idle cycles within safety window -> 0 PostgreSQL queries!
            for _ in range(10):
                mono[0] += 1.0
                worker.run_once()

            assert openlab.get_watermark_calls == 0
            assert openlab.fetch_due_retries_calls == 0
            assert openlab.fetch_resend_calls == 0
            assert openlab.earliest_retry_calls == 0
            assert openlab.persist_batch_calls == 0


def test_notify_signal_triggers_immediate_resend_fetch(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    listener = _FakeNotifyListener()
    mono = [1000.0]

    simrs.active_orders["REG_FAST"] = make_sample_order(
        "REG_FAST",
        sysdatetime=datetime(2025, 1, 1, 8, 0, 0),  # Behind watermark
    )

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        settings.idle_safety_recheck_sec = 300.0
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(
                settings,
                simrs,
                openlab,
                router,
                mllp,
                notify_listener=listener,  # type: ignore[arg-type]
                monotonic_now=lambda: mono[0],
            )
            worker.run_once()
            openlab.reset_counters()

            # Without notify signal -> skipped
            mono[0] += 2.0
            openlab.resend_queue.append("REG_FAST")
            stats_before = worker.run_once()
            assert stats_before.resends == 0
            assert openlab.fetch_resend_calls == 0

            # With notify signal -> immediately fetched & bridged!
            listener.signal()
            stats_after = worker.run_once()
            assert stats_after.resends == 1
            assert openlab.fetch_resend_calls == 1
            assert openlab.resend_queue == []
            assert "REG_FAST" in openlab.worklist_headers
            assert "ORC|NW|REG_FAST|" in srv.received_messages[0]
