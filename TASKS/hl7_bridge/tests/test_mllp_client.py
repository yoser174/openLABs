"""Loopback TCP integration tests for MLLPClient framing, ACK parsing, reconnect, and timeouts."""

from __future__ import annotations

import pytest

from hl7_bridge.transport.mllp_client import MLLPClient, parse_mllp_ack
from tests.conftest import LoopbackMLLPServer


def test_parse_mllp_ack_aa_and_err_fallback():
    aa = parse_mllp_ack("MSH|^~\\&|INF|LAB|BIL|RS|2026||ACK^O21|123|P|2.5\rMSA|AA|123|\r")
    assert aa.is_accepted is True
    assert aa.ack_code == "AA"
    assert aa.control_id == "123"

    ae = parse_mllp_ack("MSH|^~\\&|INF|LAB|BIL|RS|2026||ACK^O21|123|P|2.5\rMSA|AE|123|\rERR|||207^Bad test\r")
    assert ae.is_accepted is False
    assert ae.ack_code == "AE"
    assert "207^Bad test" in ae.text_message


def test_mllp_client_persistent_send_and_ack():
    with LoopbackMLLPServer() as srv:
        with MLLPClient(srv.host, srv.port, timeout_sec=2.0) as client:
            ack1 = client.send_message(
                "MSH|^~\\&|BIL|RSUPFATMAWATI|INFINITY|Laboratory|20261118||OML^O21|CID1|P|2.5\r",
                expected_control_id="CID1",
            )
            ack2 = client.send_message(
                "MSH|^~\\&|BIL|RSUPFATMAWATI|INFINITY|Laboratory|20261118||OML^O21|CID2|P|2.5\r",
                expected_control_id="CID2",
            )

        assert ack1.is_accepted is True
        assert ack1.control_id == "CID1"
        assert ack2.is_accepted is True
        assert ack2.control_id == "CID2"
        assert len(srv.received_raw_frames) == 2
        assert srv.received_raw_frames[0].startswith(b"\x0b")
        assert srv.received_raw_frames[0].endswith(b"\x1c\x0d")


def test_mllp_client_rejects_nack_and_reconnects_after_drop():
    def responder(msg: str, idx: int) -> str | None:
        if idx == 1:
            return "MSH|^~\\&|INF|LAB\rMSA|AA|1|OK\r"
        if idx == 2:
            # Drop connection abruptly before ACK -> client reconnects once and sends idx 3
            return None
        return "MSH|^~\\&|INF|LAB\rMSA|AR|3|Unknown code\r"

    with LoopbackMLLPServer(responder=responder) as srv:
        with MLLPClient(srv.host, srv.port, timeout_sec=1.5) as client:
            ack1 = client.send_message("MSH|1\r")
            assert ack1.is_accepted is True

            # Send #2 triggers server close before ACK -> client auto-reconnects and retries once (msg #3)
            ack_retried = client.send_message("MSH|2\r")
            assert ack_retried.is_accepted is False
            assert ack_retried.ack_code == "AR"
            assert ack_retried.text_message == "Unknown code"
            assert len(srv.received_messages) == 3


def test_mllp_client_timeout_when_server_silent():
    def silent_responder(_msg: str, _idx: int) -> str | None:
        import time

        time.sleep(0.5)
        return "MSH|1\rMSA|AA|1|LATE\r"

    with LoopbackMLLPServer(responder=silent_responder) as srv:
        with MLLPClient(srv.host, srv.port, timeout_sec=0.1) as client:
            with pytest.raises(TimeoutError):
                client.send_message("MSH|1\r")
