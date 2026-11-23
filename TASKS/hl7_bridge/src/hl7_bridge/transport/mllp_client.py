"""Persistent TCP MLLP client with automatic reconnect and HL7 MSA ACK verification."""

from __future__ import annotations

import logging
import socket
from dataclasses import dataclass

VT = b"\x0b"
FS = b"\x1c"
CR = b"\x0d"
MAX_ACK_BYTES = 65536

_RETRYABLE_SEND_ERRORS = (
    BrokenPipeError,
    ConnectionResetError,
    ConnectionAbortedError,
    TimeoutError,
    OSError,
)


@dataclass(frozen=True, slots=True)
class MLLPAck:
    """Parsed HL7 acknowledgment response from MLLP peer."""

    raw: str
    ack_code: str
    control_id: str
    text_message: str

    @property
    def is_accepted(self) -> bool:
        """True when Cobas Infinity accepts the message (AA or CA)."""
        return self.ack_code in ("AA", "CA")


def parse_mllp_ack(raw_payload: str) -> MLLPAck:
    """Extract ``MSA`` (and fallback ``ERR``) fields from a raw HL7 ACK payload."""
    normalized = raw_payload.strip("\x0b\x1c\r\n")
    ack_code = "UNKNOWN"
    control_id = ""
    text_message = ""
    err_details: list[str] = []

    for segment in normalized.split("\r"):
        if not segment:
            continue
        fields = segment.split("|")
        seg_name = fields[0].strip()
        if seg_name == "MSA":
            if len(fields) > 1 and fields[1].strip():
                ack_code = fields[1].strip()
            if len(fields) > 2:
                control_id = fields[2].strip()
            if len(fields) > 3 and fields[3].strip():
                text_message = fields[3].strip()
        elif seg_name == "ERR":
            detail = "|".join(f for f in fields[1:] if f.strip()).strip()
            if detail:
                err_details.append(detail)

    if not text_message and err_details:
        text_message = "; ".join(err_details)

    return MLLPAck(
        raw=normalized,
        ack_code=ack_code,
        control_id=control_id,
        text_message=text_message,
    )


class MLLPClient:
    """Persistent MLLP TCP client with transparent one-shot reconnect on stale connections."""

    def __init__(
        self,
        host: str,
        port: int,
        *,
        timeout_sec: float = 10.0,
        require_ack: bool = True,
        encoding: str = "utf-8",
        wire_logger: logging.Logger | None = None,
    ) -> None:
        self.host = host
        self.port = port
        self.timeout_sec = timeout_sec
        self.require_ack = require_ack
        self.encoding = encoding
        self._wire_logger = wire_logger
        self._sock: socket.socket | None = None
        self._recv_scratch = bytearray(4096)
        self._recv_view = memoryview(self._recv_scratch)

    @property
    def is_connected(self) -> bool:
        return self._sock is not None

    def connect(self) -> None:
        """Establish a fresh TCP connection if not already connected."""
        if self._sock is not None:
            return
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(self.timeout_sec)
        try:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            sock.connect((self.host, self.port))
        except Exception:
            sock.close()
            raise
        self._sock = sock

    def close(self) -> None:
        """Close the active socket cleanly."""
        if self._sock is not None:
            try:
                self._sock.close()
            finally:
                self._sock = None

    def __enter__(self) -> MLLPClient:
        self.connect()
        return self

    def __exit__(self, exc_type: object, exc_val: object, exc_tb: object) -> None:
        self.close()

    def _receive_ack_frame(self, sock: socket.socket) -> str:
        buf = bytearray()
        while True:
            nbytes = sock.recv_into(self._recv_scratch)
            if nbytes == 0:
                raise ConnectionResetError("Remote MLLP peer closed connection before ACK")
            buf.extend(self._recv_view[:nbytes])
            fs_idx = buf.find(FS)
            if fs_idx != -1:
                # Consume trailing CR if present in the same read or discard frame suffix.
                payload = bytes(buf[:fs_idx])
                if payload.startswith(VT):
                    payload = payload[1:]
                return payload.decode(self.encoding, errors="replace")
            if len(buf) > MAX_ACK_BYTES:
                raise ValueError(f"MLLP ACK exceeded maximum allowed size ({MAX_ACK_BYTES} bytes)")

    def _transmit_once(self, frame: bytes, expected_control_id: str) -> MLLPAck:
        self.connect()
        assert self._sock is not None
        self._sock.sendall(frame)

        if not self.require_ack:
            return MLLPAck(
                raw="",
                ack_code="AA",
                control_id=expected_control_id,
                text_message="ACK check disabled",
            )

        raw_ack = self._receive_ack_frame(self._sock)
        if self._wire_logger is not None:
            self._wire_logger.debug("IN  [%s:%s] %s", self.host, self.port, raw_ack.replace("\r", "\\r"))
        return parse_mllp_ack(raw_ack)

    def send_message(self, hl7_message: str, expected_control_id: str = "") -> MLLPAck:
        """Send an HL7 message framed with MLLP and return the parsed :class:`MLLPAck`."""
        payload = hl7_message.encode(self.encoding, errors="replace")
        frame = VT + payload + FS + CR

        if self._wire_logger is not None:
            self._wire_logger.debug("OUT [%s:%s] %s", self.host, self.port, hl7_message.replace("\r", "\\r"))

        was_open = self._sock is not None
        try:
            return self._transmit_once(frame, expected_control_id)
        except _RETRYABLE_SEND_ERRORS:
            self.close()
            if not was_open:
                raise
            # Socket had been open previously and likely went stale; reconnect once and retry.
            try:
                return self._transmit_once(frame, expected_control_id)
            except Exception:
                self.close()
                raise
        except Exception:
            self.close()
            raise
