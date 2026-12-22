"""End-to-end worker tests using in-memory repos and real loopback TCP MLLP server."""

from __future__ import annotations

from datetime import date, datetime, timedelta, timezone

import pytest

from hl7_bridge.domain.models import ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.transport.outbox import OutboxWriter
from hl7_bridge.workers.cancel_worker import CancelWorker
from hl7_bridge.workers.order_worker import OrderWorker
from tests.conftest import (
    FakeOpenLabRepo,
    FakeSimrsRepo,
    LoopbackMLLPServer,
    make_sample_order,
    make_test_settings,
)


def test_order_worker_bridges_stream_and_kirim_order_resend(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]

    t1 = datetime(2026, 11, 18, 10, 0, 0)
    t2 = datetime(2026, 11, 18, 10, 1, 0)
    t_old = datetime(2025, 5, 1, 8, 0, 0)  # Older than initial_watermark -> only reachable via kirim_order!

    simrs.active_orders["REG001"] = make_sample_order("REG001", sysdatetime=t1)
    simrs.active_orders["REG002"] = make_sample_order("REG002", sysdatetime=t2)
    simrs.active_orders["REG_RESEND"] = make_sample_order("REG_RESEND", sysdatetime=t_old)
    openlab.resend_queue.append("REG_RESEND")
    openlab.resend_queue.append("REG_MISSING")

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(settings, simrs, openlab, router, mllp)
            stats = worker.run_once()

    assert stats.bridged == 2
    assert stats.resends == 1
    assert stats.skipped == 1
    assert stats.nacked == 0
    assert len(srv.received_messages) == 3

    # Verify resend sent REG_RESEND itself (regression check against legacy RS_LAST_REGNO bug)
    assert "ORC|NW|REG_RESEND|" in srv.received_messages[2]
    assert openlab.resend_queue == []

    # Verify worklist_header + worklist_tindakan + watermark + validator counter persisted
    assert set(openlab.worklist_headers.keys()) == {"REG001", "REG002", "REG_RESEND"}
    assert ("REG001", "9043") in openlab.worklist_tindakan
    assert ("REG001", "1901") in openlab.worklist_tindakan
    assert openlab.watermarks["order_new"] == (t2, "REG002")

    today = date.today()
    assert openlab.validator_counts[(today, "ATD")] + openlab.validator_counts[(today, "EWT")] == 3


def test_order_worker_advances_watermark_on_itemless_ref(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    t1 = datetime(2026, 11, 18, 10, 0, 0)
    simrs.extra_active_refs.append(("REG_NO_ITEMS", t1))

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(settings, simrs, openlab, router, mllp)
            stats = worker.run_once()

    assert stats.skipped == 1
    assert stats.bridged == 0
    assert openlab.watermarks["order_new"] == (t1, "REG_NO_ITEMS")


def test_order_worker_aborts_without_advancing_watermark_on_mllp_down(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]
    t1 = datetime(2026, 11, 18, 10, 0, 0)
    simrs.active_orders["REG_DOWN"] = make_sample_order("REG_DOWN", sysdatetime=t1)

    # Bind and immediately close to get a guaranteed refused port
    with LoopbackMLLPServer() as srv:
        closed_port = srv.port

    settings = make_test_settings(tmp_path, order_port=closed_port)
    initial_wm = settings.initial_watermark
    router = ValidatorRouter(openlab)
    mllp = MLLPClient("127.0.0.1", closed_port, timeout_sec=0.5)
    worker = OrderWorker(settings, simrs, openlab, router, mllp)

    with pytest.raises(OSError):
        worker.run_once()

    assert openlab.watermarks["order_new"] == (initial_wm, "")
    assert "REG_DOWN" not in openlab.worklist_headers
    assert openlab.get_validator_counts(date.today()) == {}


def test_order_worker_queues_nack_and_retries_later(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    t1 = datetime(2026, 11, 18, 10, 0, 0)
    t2 = datetime(2026, 11, 18, 10, 1, 0)
    simrs.active_orders["REG_NACK"] = make_sample_order("REG_NACK", sysdatetime=t1)
    simrs.active_orders["REG_OK"] = make_sample_order("REG_OK", sysdatetime=t2)

    def responder(msg: str, idx: int) -> str:
        # Reject first attempt of REG_NACK, accept REG_OK and retry attempt of REG_NACK
        if "ORC|NW|REG_NACK|" in msg and idx == 1:
            return "MSH|^~\\&|INF|LAB\rMSA|AE|1|Temporary error\r"
        return "MSH|^~\\&|INF|LAB\rMSA|AA|2|OK\r"

    now_utc = [datetime.now(timezone.utc)]
    with LoopbackMLLPServer(responder=responder) as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(
                settings,
                simrs,
                openlab,
                router,
                mllp,
                utc_now=lambda: now_utc[0],
            )
            stats1 = worker.run_once()

            assert stats1.nacked == 1
            assert stats1.bridged == 1
            assert ("REG_NACK", "NW") in openlab.retry_queue
            assert "REG_OK" in openlab.worklist_headers
            assert openlab.watermarks["order_new"] == (t2, "REG_OK")

            # Advance clock past backoff & mark retry as due, then run second cycle
            now_utc[0] += timedelta(seconds=60)
            openlab.due_retries_override.add(("REG_NACK", "NW"))
            stats2 = worker.run_once()
            assert stats2.retried_ok == 1
            assert ("REG_NACK", "NW") not in openlab.retry_queue
            assert "REG_NACK" in openlab.worklist_headers


def test_cancel_worker_sends_xo_and_deletes_tindakan(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]
    openlab.worklist_tindakan[("REG010", "9043")] = {"no_pendaftaran": "REG010", "kd_tindakan": "9043"}
    openlab.worklist_tindakan[("REG010", "1901")] = {"no_pendaftaran": "REG010", "kd_tindakan": "1901"}

    cancel_order = make_sample_order("REG010", sysdatetime=datetime(2026, 11, 18, 11, 0, 0))
    cancel_order.items = [cancel_order.items[0]]  # Cancel only 9043
    simrs.cancelled_orders["REG010"] = cancel_order

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, cancel_port=srv.port)
        router = ValidatorRouter(openlab)
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = CancelWorker(settings, simrs, openlab, router, mllp)
            stats = worker.run_once()

    assert stats.cancelled == 1
    assert "ORC|XO|REG010|" in srv.received_messages[0]
    assert ("REG010", "9043") not in openlab.worklist_tindakan
    assert ("REG010", "1901") in openlab.worklist_tindakan
    assert openlab.watermarks["order_cancel"] == (datetime(2026, 11, 18, 11, 0, 0), "REG010")
    # Cancellations must not skew validator assignment workload counts
    assert openlab.get_validator_counts(date.today()) == {}


def test_order_worker_infinity_disabled_persists_openlab_and_pauses_queues(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [
        ValidatorDoctor("ATD", "dr. A", "SIP1", "K1"),
        ValidatorDoctor("EWT", "dr. B", "SIP2", "K2"),
    ]

    t1 = datetime(2026, 11, 18, 12, 0, 0)
    t_old = datetime(2025, 5, 1, 8, 0, 0)
    simrs.active_orders["REG_OFF_1"] = make_sample_order("REG_OFF_1", sysdatetime=t1)
    simrs.active_orders["REG_RESEND"] = make_sample_order("REG_RESEND", sysdatetime=t_old)
    simrs.active_orders["REG_RETRY"] = make_sample_order("REG_RETRY", sysdatetime=t_old)
    openlab.resend_queue.append("REG_RESEND")
    openlab.enqueue_retry(
        "REG_RETRY",
        "NW",
        error="prior NACK",
        hl7_payload="MSH|...",
        max_attempts=3,
    )
    openlab.due_retries_override.add(("REG_RETRY", "NW"))

    settings = make_test_settings(tmp_path, infinity_enabled=False)
    router = ValidatorRouter(openlab)
    worker = OrderWorker(settings, simrs, openlab, router, mllp_client=None)
    stats = worker.run_once()

    assert stats.fetched == 1
    assert stats.bridged == 1
    assert stats.resends == 0
    assert stats.retried_ok == 0
    assert stats.nacked == 0

    assert "REG_OFF_1" in openlab.worklist_headers
    assert ("REG_OFF_1", "9043") in openlab.worklist_tindakan
    assert ("REG_OFF_1", "1901") in openlab.worklist_tindakan
    assert openlab.watermarks["order_new"] == (t1, "REG_OFF_1")
    assert openlab.validator_counts[(date.today(), "ATD")] == 1

    # Infinity-specific queues remain paused and untouched.
    assert openlab.fetch_resend_calls == 0
    assert openlab.fetch_due_retries_calls == 0
    assert openlab.resend_queue == ["REG_RESEND"]
    assert ("REG_RETRY", "NW") in openlab.retry_queue


def test_cancel_worker_infinity_disabled_deletes_openlab_and_pauses_retries(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.worklist_tindakan[("REG_OFF_C", "9043")] = {"no_pendaftaran": "REG_OFF_C", "kd_tindakan": "9043"}
    openlab.worklist_tindakan[("REG_OFF_C", "1901")] = {"no_pendaftaran": "REG_OFF_C", "kd_tindakan": "1901"}

    t1 = datetime(2026, 11, 18, 12, 30, 0)
    cancel_order = make_sample_order("REG_OFF_C", sysdatetime=t1)
    cancel_order.items = [cancel_order.items[0]]
    simrs.cancelled_orders["REG_OFF_C"] = cancel_order

    simrs.cancelled_orders["REG_XO_RETRY"] = make_sample_order(
        "REG_XO_RETRY",
        sysdatetime=datetime(2025, 5, 1, 8, 0, 0),
    )
    openlab.enqueue_retry(
        "REG_XO_RETRY",
        "XO",
        error="prior XO NACK",
        hl7_payload="MSH|...",
        max_attempts=3,
    )
    openlab.due_retries_override.add(("REG_XO_RETRY", "XO"))

    settings = make_test_settings(tmp_path, infinity_enabled=False)
    router = ValidatorRouter(openlab)
    worker = CancelWorker(settings, simrs, openlab, router, mllp_client=None)
    stats = worker.run_once()

    assert stats.fetched == 1
    assert stats.cancelled == 1
    assert stats.retried_ok == 0
    assert stats.nacked == 0
    assert ("REG_OFF_C", "9043") not in openlab.worklist_tindakan
    assert ("REG_OFF_C", "1901") in openlab.worklist_tindakan
    assert openlab.watermarks["order_cancel"] == (t1, "REG_OFF_C")
    assert openlab.fetch_due_retries_calls == 0
    assert ("REG_XO_RETRY", "XO") in openlab.retry_queue


def test_workers_require_mllp_when_infinity_enabled(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    router = ValidatorRouter(openlab)
    settings = make_test_settings(tmp_path, infinity_enabled=True)

    with pytest.raises(ValueError, match="mllp_client is required"):
        OrderWorker(settings, simrs, openlab, router, mllp_client=None)

    with pytest.raises(ValueError, match="mllp_client is required"):
        CancelWorker(settings, simrs, openlab, router, mllp_client=None)


def test_workers_require_outbox_when_file_transport_enabled(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    router = ValidatorRouter(openlab)
    settings = make_test_settings(tmp_path, transport="file")

    with pytest.raises(ValueError, match="outbox_writer is required"):
        OrderWorker(settings, simrs, openlab, router, mllp_client=None)

    with pytest.raises(ValueError, match="outbox_writer is required"):
        CancelWorker(settings, simrs, openlab, router, mllp_client=None)


def test_order_worker_file_transport_writes_orm_without_mllp(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [ValidatorDoctor("ATD", "dr. A", "SIP1", "K1")]
    t1 = datetime(2026, 11, 18, 10, 0, 0)
    t_old = datetime(2025, 5, 1, 8, 0, 0)
    simrs.active_orders["REG_FILE"] = make_sample_order("REG_FILE", sysdatetime=t1)
    resend_order = make_sample_order("REG_RESEND", sysdatetime=t_old)
    resend_order.order_number = "ON2625000001"
    simrs.active_orders["REG_RESEND"] = resend_order
    openlab.resend_queue.append("REG_RESEND")

    settings = make_test_settings(tmp_path, transport="file")
    outbox = OutboxWriter(settings.resolved_outbox_dir(tmp_path))
    worker = OrderWorker(
        settings,
        simrs,
        openlab,
        ValidatorRouter(openlab),
        mllp_client=None,
        outbox_writer=outbox,
    )
    stats = worker.run_once()

    assert stats.bridged == 1
    assert stats.resends == 1
    outbox_dir = tmp_path / "hl7_outbox"
    data = (outbox_dir / "ON2611180001_NW.hl7").read_bytes()
    assert data.startswith(b"MSH|^~\\&|SIMRS|FATMAWATI|LAB|LAB|")
    assert b"ORM^O01" in data
    assert b"OBR|1|0000000001|ON2611180001|9043^Hematologi Lengkap|" in data
    assert not data.endswith(b"\n")
    assert (outbox_dir / "ON2625000001_NW.hl7").is_file()
    assert "REG_FILE" in openlab.worklist_headers
    assert openlab.resend_queue == []
    # File mode does not consume Infinity validators.
    assert openlab.get_validator_counts(date.today()) == {}


def test_order_worker_both_transport_writes_orm_file_and_sends_oml(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [ValidatorDoctor("ATD", "dr. A", "SIP1", "K1")]
    simrs.active_orders["REG_BOTH"] = make_sample_order(
        "REG_BOTH", sysdatetime=datetime(2026, 11, 18, 10, 0, 0)
    )

    with LoopbackMLLPServer() as srv:
        settings = make_test_settings(tmp_path, order_port=srv.port, transport="both")
        outbox = OutboxWriter(settings.resolved_outbox_dir(tmp_path))
        with MLLPClient(srv.host, srv.port) as mllp:
            worker = OrderWorker(
                settings,
                simrs,
                openlab,
                ValidatorRouter(openlab),
                mllp,
                outbox_writer=outbox,
            )
            stats = worker.run_once()

    assert stats.bridged == 1
    data = (tmp_path / "hl7_outbox" / "ON2611180001_NW.hl7").read_bytes()
    assert b"ORM^O01" in data
    assert "OML^O21" in srv.received_messages[0]


def test_order_worker_file_write_failure_flushes_prefix(tmp_path, monkeypatch):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    t1 = datetime(2026, 11, 18, 10, 0, 0)
    t2 = datetime(2026, 11, 18, 10, 1, 0)
    simrs.active_orders["REG_A1"] = make_sample_order("REG_A1", sysdatetime=t1)
    simrs.active_orders["REG_A2"] = make_sample_order("REG_A2", sysdatetime=t2)

    settings = make_test_settings(tmp_path, transport="file")
    outbox = OutboxWriter(settings.resolved_outbox_dir(tmp_path))
    real_write = outbox.write
    calls: list[str] = []

    def flaky(message, *, order_key, control_code):
        calls.append(order_key)
        if len(calls) == 2:
            raise OSError("disk full")
        return real_write(message, order_key=order_key, control_code=control_code)

    monkeypatch.setattr(outbox, "write", flaky)
    worker = OrderWorker(
        settings,
        simrs,
        openlab,
        ValidatorRouter(openlab),
        mllp_client=None,
        outbox_writer=outbox,
    )

    with pytest.raises(OSError):
        worker.run_once()

    assert openlab.persist_batch_calls == 1
    assert openlab.watermarks["order_new"] == (t1, "REG_A1")
    assert "REG_A1" in openlab.worklist_headers
    assert "REG_A2" not in openlab.worklist_headers


def test_cancel_worker_file_transport_writes_xo_file(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    cancel_order = make_sample_order("REG_XO_FILE", sysdatetime=datetime(2026, 11, 18, 11, 0, 0))
    cancel_order.items = [cancel_order.items[0]]
    simrs.cancelled_orders["REG_XO_FILE"] = cancel_order

    settings = make_test_settings(tmp_path, transport="file")
    outbox = OutboxWriter(settings.resolved_outbox_dir(tmp_path))
    worker = CancelWorker(
        settings,
        simrs,
        openlab,
        ValidatorRouter(openlab),
        mllp_client=None,
        outbox_writer=outbox,
    )
    stats = worker.run_once()

    assert stats.cancelled == 1
    data = (tmp_path / "hl7_outbox" / "ON2611180001_XO.hl7").read_bytes()
    assert b"ORM^O01" in data
    assert b"ORC|XO|REG_XO_FILE|" in data


def test_order_worker_lookback_recovers_late_committed_order(tmp_path):
    simrs = FakeSimrsRepo()
    openlab = FakeOpenLabRepo()
    openlab.schedules["dpjp"] = [ValidatorDoctor("ATD", "dr. A", "SIP1", "K1")]
    t1 = datetime(2026, 12, 21, 10, 45, 18)
    t_late = datetime(2026, 12, 21, 10, 44, 7)

    # First order advances watermark to t1.
    simrs.active_orders["312612210261"] = make_sample_order("312612210261", sysdatetime=t1)

    settings = make_test_settings(tmp_path, transport="file").model_copy(
        update={
            "watermark_lookback_sec": 300,
            "lookback_interval_sec": 1.0,
        }
    )
    outbox = OutboxWriter(settings.resolved_outbox_dir(tmp_path))
    clock = [100.0]
    worker = OrderWorker(
        settings,
        simrs,
        openlab,
        ValidatorRouter(openlab),
        mllp_client=None,
        outbox_writer=outbox,
        monotonic_now=lambda: clock[0],
    )

    stats1 = worker.run_once()
    assert stats1.bridged == 1
    assert openlab.watermarks["order_new"] == (t1, "312612210261")

    # Late-committed order appears behind wm_ts (10:44:07 < 10:45:18).
    simrs.active_orders["312612210260"] = make_sample_order("312612210260", sysdatetime=t_late)
    clock[0] = 102.0  # past lookback_interval_sec

    stats2 = worker.run_once()
    assert stats2.bridged == 1
    assert "312612210260" in openlab.worklist_headers
    # Watermark must NOT move backwards.
    assert openlab.watermarks["order_new"] == (t1, "312612210261")

    # Subsequent sweep must not re-bridge already-existing orders.
    clock[0] = 105.0
    stats3 = worker.run_once()
    assert stats3.bridged == 0
