"""Shared fixtures, TCP loopback MLLP mock server, and in-memory repository fakes."""

from __future__ import annotations

import socket
import threading
from collections import defaultdict
from collections.abc import Callable, Mapping, Sequence
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Literal

import pytest

from hl7_bridge.config import Settings
from hl7_bridge.db.openlab_repo import ActionType, NackEntry, PoolType
from hl7_bridge.domain.models import LabOrder, OrderItem, ValidatorDoctor


def make_test_settings(
    tmp_path: Path,
    *,
    order_port: int = 5601,
    cancel_port: int = 5603,
    infinity_enabled: bool = True,
    transport: Literal["mllp", "file", "both"] = "mllp",
    outbox_dir: Path | None = None,
) -> Settings:
    return Settings(
        simrs_password="test",
        openlab_password="test",
        infinity_enabled=infinity_enabled,
        infinity_host="127.0.0.1",
        infinity_order_port=order_port,
        infinity_cancel_port=cancel_port,
        mllp_timeout_seconds=1.5,
        log_dir=tmp_path / "logs",
        max_retry_attempts=3,
        transport=transport,
        outbox_dir=outbox_dir or (tmp_path / "hl7_outbox"),
    )


def make_sample_order(
    no_pendaftaran: str = "012611180001",
    *,
    norm: str = "00123456",
    nama_pasien: str = "BUDI SANTOSO",
    kd_poli: str = "456",
    nm_poli: str = "Lab Induk IRJ",
    items: list[OrderItem] | None = None,
    sysdatetime: datetime | None = None,
) -> LabOrder:
    order_dt = datetime(2026, 11, 18, 9, 30, 15)
    sys_dt = sysdatetime or datetime(2026, 11, 18, 9, 31, 0)
    default_items = [
        OrderItem(
            kode_tindakan="9043",
            nama_tindakan="Hematologi Lengkap",
            tgl_tindakan=order_dt,
            sysdatetime=sys_dt,
        ),
        OrderItem(
            kode_tindakan="1901",
            nama_tindakan="Glukosa Puasa",
            tgl_tindakan=order_dt,
            sysdatetime=sys_dt,
        ),
    ]
    return LabOrder(
        no_pendaftaran=no_pendaftaran,
        norm=norm,
        nama_pasien=nama_pasien,
        gender_id="1",
        tanggal_lahir=date(1990, 5, 14),
        alamat="Jl. RS Fatmawati No. 10 Jakarta Selatan",
        no_hp="08123456789",
        email="budi@example.com",
        kd_poli=kd_poli,
        nm_poli=nm_poli,
        ward_id="PL01",
        ward_name="Poli Penyakit Dalam",
        kode_dokter_pengirim="DR001",
        nama_dokter_pengirim="dr. Andi",
        diagnosa="Susp. DM",
        cara_bayar="BPJS",
        order_datetime=order_dt,
        visit_number="VN2611180001",
        order_number="ON2611180001",
        no_urut_lab="-",
        max_item_sysdatetime=sys_dt,
        items=items if items is not None else default_items,
    )


class LoopbackMLLPServer:
    """Lightweight TCP MLLP mock server on ``127.0.0.1:0`` for offline integration tests."""

    def __init__(
        self,
        responder: Callable[[str, int], str | None] | None = None,
    ) -> None:
        self._responder = responder or self._default_aa_responder
        self._server_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._server_sock.bind(("127.0.0.1", 0))
        self._server_sock.listen(8)
        self._server_sock.settimeout(0.1)
        self.host, self.port = self._server_sock.getsockname()
        self.received_messages: list[str] = []
        self.received_raw_frames: list[bytes] = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._client_threads: list[threading.Thread] = []
        self._msg_count = 0
        self._lock = threading.Lock()

    @staticmethod
    def _default_aa_responder(message: str, _index: int) -> str:
        ctrl_id = ""
        for seg in message.split("\r"):
            if seg.startswith("MSH|"):
                parts = seg.split("|")
                if len(parts) > 9:
                    ctrl_id = parts[9]
                break
        return f"MSH|^~\\&|INFINITY|LAB|BIL|RSUPFATMAWATI|20261118093000||ACK^O21|{ctrl_id}|P|2.5\rMSA|AA|{ctrl_id}|OK\r"

    def start(self) -> LoopbackMLLPServer:
        self._thread.start()
        return self

    def stop(self) -> None:
        self._stop.set()
        try:
            self._server_sock.close()
        except OSError:
            pass
        current = threading.current_thread()
        if self._thread is not current:
            self._thread.join(timeout=2.0)
        for t in self._client_threads:
            if t is not current:
                t.join(timeout=1.0)

    def __enter__(self) -> LoopbackMLLPServer:
        return self.start()

    def __exit__(self, exc_type: object, exc_val: object, exc_tb: object) -> None:
        self.stop()

    def _serve(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self._server_sock.accept()
            except TimeoutError:
                continue
            except OSError:
                break
            t = threading.Thread(target=self._handle_client, args=(conn,), daemon=True)
            self._client_threads.append(t)
            t.start()

    def _handle_client(self, conn: socket.socket) -> None:
        conn.settimeout(0.2)
        buf = bytearray()
        with conn:
            while not self._stop.is_set():
                try:
                    chunk = conn.recv(4096)
                except TimeoutError:
                    continue
                except OSError:
                    break
                if not chunk:
                    break
                buf.extend(chunk)
                while True:
                    fs_idx = buf.find(b"\x1c")
                    if fs_idx == -1:
                        break
                    end_idx = fs_idx + 2 if len(buf) > fs_idx + 1 and buf[fs_idx + 1 : fs_idx + 2] == b"\x0d" else fs_idx + 1
                    raw_frame = bytes(buf[:end_idx])
                    del buf[:end_idx]

                    payload = raw_frame.split(b"\x1c", 1)[0]
                    if payload.startswith(b"\x0b"):
                        payload = payload[1:]
                    text_msg = payload.decode("utf-8", errors="replace")

                    with self._lock:
                        self._msg_count += 1
                        idx = self._msg_count
                        self.received_raw_frames.append(raw_frame)
                        self.received_messages.append(text_msg)

                    ack_text = self._responder(text_msg, idx)
                    if ack_text is None:
                        # Simulate peer abrupt drop / no ACK
                        return
                    ack_frame = b"\x0b" + ack_text.encode("utf-8") + b"\x1c\x0d"
                    conn.sendall(ack_frame)


class FakeSimrsRepo:
    """In-memory SIMRS repository stub for worker unit/integration tests."""

    def __init__(self) -> None:
        self.active_orders: dict[str, LabOrder] = {}
        self.cancelled_orders: dict[str, LabOrder] = {}
        self.extra_active_refs: list[tuple[str, datetime]] = []

    def fetch_changed_order_refs(
        self,
        watermark_ts: datetime,
        watermark_tiebreaker: str,
        limit: int,
        *,
        cancelled: bool = False,
    ) -> list[tuple[str, datetime]]:
        source = self.cancelled_orders if cancelled else self.active_orders
        candidates: list[tuple[str, datetime]] = []
        for reg, order in source.items():
            sys_dt = order.max_item_sysdatetime or order.order_datetime
            if sys_dt > watermark_ts or (sys_dt == watermark_ts and reg > watermark_tiebreaker):
                candidates.append((reg, sys_dt))
        if not cancelled:
            for reg, sys_dt in self.extra_active_refs:
                if sys_dt > watermark_ts or (sys_dt == watermark_ts and reg > watermark_tiebreaker):
                    candidates.append((reg, sys_dt))
        candidates.sort(key=lambda pair: (pair[1], pair[0]))
        return candidates[:limit]

    def fetch_orders_by_reg_nos(
        self,
        reg_nos: Sequence[str],
        *,
        cancelled: bool = False,
        watermark_map: dict[str, datetime] | None = None,
    ) -> list[LabOrder]:
        source = self.cancelled_orders if cancelled else self.active_orders
        result: list[LabOrder] = []
        for reg in reg_nos:
            if reg in source:
                result.append(source[reg])
        return result


class FakeOpenLabRepo:
    """In-memory OpenLab repository stub tracking watermarks, worklists, retries, and DB call counts."""

    def __init__(self) -> None:
        self.watermarks: dict[str, tuple[datetime, str]] = {}
        self.schedules: dict[PoolType, list[ValidatorDoctor]] = {"jaga": [], "dpjp": []}
        self.validator_counts: dict[tuple[date, str], int] = defaultdict(int)
        self.worklist_headers: dict[str, dict[str, object]] = {}
        self.worklist_tindakan: dict[tuple[str, str], dict[str, object]] = {}
        self.nomor_lab_by_reg: dict[str, str] = {}
        self._nomor_lab_seq: int = 0
        self.resend_queue: list[str] = []
        self.retry_queue: dict[tuple[str, ActionType], dict[str, object]] = {}
        self.due_retries_override: set[tuple[str, ActionType]] = set()
        self.get_watermark_calls: int = 0
        self.persist_batch_calls: int = 0
        self.fetch_due_retries_calls: int = 0
        self.fetch_resend_calls: int = 0
        self.earliest_retry_calls: int = 0

    def reset_counters(self) -> None:
        self.get_watermark_calls = 0
        self.persist_batch_calls = 0
        self.fetch_due_retries_calls = 0
        self.fetch_resend_calls = 0
        self.earliest_retry_calls = 0

    def get_watermark(self, stream_name: str, default_ts: datetime) -> tuple[datetime, str]:
        self.get_watermark_calls += 1
        if stream_name not in self.watermarks:
            self.watermarks[stream_name] = (default_ts, "")
        return self.watermarks[stream_name]

    def advance_watermark(self, stream_name: str, watermark_ts: datetime, tiebreaker: str) -> None:
        self.watermarks[stream_name] = (watermark_ts, tiebreaker)

    def get_scheduled_validators(self, tanggal: date, pool_type: PoolType) -> list[ValidatorDoctor]:
        return list(self.schedules.get(pool_type, []))

    def get_validator_counts(self, tanggal: date) -> dict[str, int]:
        return {
            doc_id: count
            for (d, doc_id), count in self.validator_counts.items()
            if d == tanggal
        }

    def get_earliest_pending_retry_at(self, action_type: ActionType) -> datetime | None:
        self.earliest_retry_calls += 1
        pending_times: list[datetime] = []
        for (reg, act), rec in self.retry_queue.items():
            if act == action_type and rec["status"] == "PENDING":
                if (reg, act) in self.due_retries_override:
                    pending_times.append(datetime(1970, 1, 1, tzinfo=timezone.utc))
                else:
                    pending_times.append(rec["next_retry_at"])  # type: ignore[arg-type]
        return min(pending_times) if pending_times else None

    def _apply_nacks(
        self,
        nacked_items: Sequence[NackEntry],
        *,
        action_type: ActionType,
        max_attempts: int,
    ) -> datetime | None:
        now_utc = datetime.now(timezone.utc)
        earliest: datetime | None = None
        for entry in nacked_items:
            key = (entry.no_pendaftaran, action_type)
            prev = self.retry_queue.get(key)
            attempts = (int(prev["attempts"]) if prev else 0) + 1
            status = "DEAD" if attempts >= max_attempts else "PENDING"
            backoff_sec = min(3600, 15 * (2 ** (attempts - 1)))
            next_retry_at = now_utc + timedelta(seconds=backoff_sec)
            self.retry_queue[key] = {
                "attempts": attempts,
                "status": status,
                "error": entry.error,
                "hl7_payload": entry.hl7_payload,
                "next_retry_at": next_retry_at,
            }
            if status == "PENDING" and (earliest is None or next_retry_at < earliest):
                earliest = next_retry_at
        return earliest

    def persist_new_orders_batch(
        self,
        accepted_orders: Sequence[LabOrder],
        *,
        nacked_items: Sequence[NackEntry] = (),
        validator_increments: Mapping[str, int] | None = None,
        validator_date: date | None = None,
        max_retry_attempts: int = 5,
        stream_name: str | None = None,
        new_watermark: tuple[datetime, str] | None = None,
        clear_resend_nomors: Sequence[str] = (),
        clear_retry_regs: Sequence[str] = (),
    ) -> datetime | None:
        inc_filtered = {k: v for k, v in (validator_increments or {}).items() if v > 0}
        if (
            not accepted_orders
            and not nacked_items
            and not inc_filtered
            and not clear_resend_nomors
            and not clear_retry_regs
            and (stream_name is None or new_watermark is None)
        ):
            return None

        self.persist_batch_calls += 1
        for order in accepted_orders:
            self.worklist_headers[order.no_pendaftaran] = order.to_worklist_header_params()
            if order.nomor_lab:
                self.nomor_lab_by_reg[order.no_pendaftaran] = order.nomor_lab
            for row in order.to_worklist_tindakan_params():
                key = (str(row["no_pendaftaran"]), str(row["kd_tindakan"]))
                self.worklist_tindakan[key] = row

        if inc_filtered:
            day = validator_date or date.today()
            for doc_id, delta in inc_filtered.items():
                self.validator_counts[(day, doc_id)] += delta

        earliest = self._apply_nacks(
            nacked_items,
            action_type="NW",
            max_attempts=max_retry_attempts,
        )

        for nomor in clear_resend_nomors:
            if nomor in self.resend_queue:
                self.resend_queue.remove(nomor)

        for reg in clear_retry_regs:
            self.retry_queue.pop((reg, "NW"), None)
            self.due_retries_override.discard((reg, "NW"))

        if stream_name and new_watermark is not None:
            self.watermarks[stream_name] = new_watermark

        return earliest

    def persist_cancel_orders_batch(
        self,
        cancelled_orders: Sequence[LabOrder],
        *,
        nacked_items: Sequence[NackEntry] = (),
        max_retry_attempts: int = 5,
        stream_name: str | None = None,
        new_watermark: tuple[datetime, str] | None = None,
        clear_retry_regs: Sequence[str] = (),
    ) -> datetime | None:
        pairs = [
            (order.no_pendaftaran[:12], item.kode_tindakan[:10])
            for order in cancelled_orders
            for item in order.items
        ]
        if (
            not pairs
            and not nacked_items
            and not clear_retry_regs
            and (stream_name is None or new_watermark is None)
        ):
            return None

        self.persist_batch_calls += 1
        for reg, code in pairs:
            self.worklist_tindakan.pop((reg, code), None)

        earliest = self._apply_nacks(
            nacked_items,
            action_type="XO",
            max_attempts=max_retry_attempts,
        )

        for reg in clear_retry_regs:
            self.retry_queue.pop((reg, "XO"), None)
            self.due_retries_override.discard((reg, "XO"))

        if stream_name and new_watermark is not None:
            self.watermarks[stream_name] = new_watermark

        return earliest

    def persist_new_order_atomic(
        self,
        order: LabOrder,
        *,
        increment_validator_id: str | None = None,
        validator_date: date | None = None,
        stream_name: str | None = None,
        new_watermark: tuple[datetime, str] | None = None,
        clear_resend_nomor: str | None = None,
    ) -> None:
        self.persist_new_orders_batch(
            [order],
            validator_increments={increment_validator_id: 1} if increment_validator_id else None,
            validator_date=validator_date,
            stream_name=stream_name,
            new_watermark=new_watermark,
            clear_resend_nomors=[clear_resend_nomor] if clear_resend_nomor else (),
            clear_retry_regs=[order.no_pendaftaran],
        )

    def persist_cancel_order_atomic(
        self,
        no_pendaftaran: str,
        cancelled_item_codes: Sequence[str],
        *,
        stream_name: str | None = None,
        new_watermark: tuple[datetime, str] | None = None,
    ) -> None:
        for code in cancelled_item_codes:
            self.worklist_tindakan.pop((no_pendaftaran[:12], code[:10]), None)
        if stream_name and new_watermark is not None:
            self.watermarks[stream_name] = new_watermark
        self.retry_queue.pop((no_pendaftaran, "XO"), None)
        self.due_retries_override.discard((no_pendaftaran, "XO"))

    def fetch_resend_queue(self, limit: int = 50) -> list[str]:
        self.fetch_resend_calls += 1
        return list(self.resend_queue[:limit])

    def fetch_existing_worklist_headers(self, reg_nos: Sequence[str]) -> set[str]:
        return {str(r).strip() for r in reg_nos if str(r).strip() in self.worklist_headers}

    def fetch_nomor_lab(self, reg_nos: Sequence[str]) -> dict[str, str]:
        return {
            reg: self.nomor_lab_by_reg[reg]
            for reg in reg_nos
            if reg in self.nomor_lab_by_reg
        }

    def reserve_nomor_lab(self, count: int) -> list[str]:
        numbers: list[str] = []
        for _ in range(int(count)):
            self._nomor_lab_seq += 1
            numbers.append(f"{self._nomor_lab_seq:010d}")
        return numbers

    def delete_from_resend_queue(self, nomor: str) -> None:
        if nomor in self.resend_queue:
            self.resend_queue.remove(nomor)

    def enqueue_retry(
        self,
        no_pendaftaran: str,
        action_type: ActionType,
        *,
        error: str,
        hl7_payload: str,
        max_attempts: int,
        stream_name: str | None = None,
        new_watermark: tuple[datetime, str] | None = None,
        clear_resend_nomor: str | None = None,
    ) -> tuple[int, str]:
        self._apply_nacks(
            [NackEntry(no_pendaftaran, error, hl7_payload)],
            action_type=action_type,
            max_attempts=max_attempts,
        )
        if stream_name and new_watermark is not None:
            self.watermarks[stream_name] = new_watermark
        if clear_resend_nomor is not None and clear_resend_nomor in self.resend_queue:
            self.resend_queue.remove(clear_resend_nomor)
        rec = self.retry_queue[(no_pendaftaran, action_type)]
        return int(rec["attempts"]), str(rec["status"])

    def fetch_due_retries(self, action_type: ActionType, limit: int = 20) -> list[str]:
        self.fetch_due_retries_calls += 1
        due = [
            reg
            for (reg, act), rec in self.retry_queue.items()
            if act == action_type
            and rec["status"] == "PENDING"
            and (reg, act) in self.due_retries_override
        ]
        return due[:limit]

    def delete_retry(self, no_pendaftaran: str, action_type: ActionType) -> None:
        self.retry_queue.pop((no_pendaftaran, action_type), None)
        self.due_retries_override.discard((no_pendaftaran, action_type))


@pytest.fixture
def sample_order() -> LabOrder:
    return make_sample_order()
