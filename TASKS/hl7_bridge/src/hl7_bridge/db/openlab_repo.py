"""PostgreSQL repository for OpenLab ``lis`` worklist, state, validator counters, and retries."""

from __future__ import annotations

import re
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Literal

from sqlalchemy import bindparam, text
from sqlalchemy.engine import Connection, Engine

from hl7_bridge.domain.models import LabOrder, ValidatorDoctor

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")
ActionType = Literal["NW", "XO"]
PoolType = Literal["jaga", "dpjp"]


@dataclass(frozen=True, slots=True)
class NackEntry:
    """Failed HL7 order/cancel entry queued for backoff retry."""

    no_pendaftaran: str
    error: str
    hl7_payload: str


@dataclass(frozen=True, slots=True)
class RetryRecord:
    """Row from ``lis.hl7_retry_queue``."""

    id: int
    no_pendaftaran: str
    action_type: str
    attempts: int
    next_retry_at: datetime
    status: str
    last_error: str | None
    updated_at: datetime


@dataclass(frozen=True, slots=True)
class BridgeStateRecord:
    """Row from ``lis.hl7_bridge_state``."""

    stream_name: str
    watermark_ts: datetime
    watermark_tiebreaker: str
    updated_at: datetime


def _ensure_utc(dt: datetime) -> datetime:
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt


class OpenLabRepo:
    """Transactional PostgreSQL persistence for worklists, state checkpoints, and retries."""

    def __init__(self, engine: Engine, *, schema: str = "lis") -> None:
        if not _VALID_SCHEMA_RE.match(schema):
            raise ValueError(f"Invalid PostgreSQL schema name: {schema!r}")
        self._engine = engine
        self._schema = schema

    def _tbl(self, name: str) -> str:
        return f"{self._schema}.{name}"

    def init_schema(self, migration_sql_path: Path) -> None:
        """Apply idempotent DDL from ``migration_sql_path`` using raw connection."""
        sql_script = migration_sql_path.read_text(encoding="utf-8")
        raw_conn = self._engine.raw_connection()
        try:
            raw_conn.autocommit = True
            with raw_conn.cursor() as cur:
                try:
                    cur.execute(sql_script, prepare=False)
                except TypeError:
                    cur.execute(sql_script)
        finally:
            raw_conn.close()

    def get_watermark(self, stream_name: str, default_ts: datetime) -> tuple[datetime, str]:
        """Fetch or initialize checkpoint ``(watermark_ts, tiebreaker)`` for ``stream_name``."""
        tbl_state = self._tbl("hl7_bridge_state")
        select_sql = text(
            f"""
            SELECT watermark_ts, watermark_tiebreaker
            FROM {tbl_state}
            WHERE stream_name = :stream_name
            """
        )
        with self._engine.connect() as conn:
            row = conn.execute(select_sql, {"stream_name": stream_name}).first()
            if row is not None:
                return row[0], str(row[1] or "")

        insert_sql = text(
            f"""
            INSERT INTO {tbl_state} (stream_name, watermark_ts, watermark_tiebreaker)
            VALUES (:stream_name, :watermark_ts, '')
            ON CONFLICT (stream_name) DO NOTHING
            """
        )
        with self._engine.begin() as conn:
            conn.execute(
                insert_sql,
                {"stream_name": stream_name, "watermark_ts": default_ts},
            )
            row = conn.execute(select_sql, {"stream_name": stream_name}).first()
            assert row is not None
            return row[0], str(row[1] or "")

    def _save_watermark(
        self,
        conn: Connection,
        stream_name: str,
        watermark_ts: datetime,
        tiebreaker: str,
    ) -> None:
        tbl_state = self._tbl("hl7_bridge_state")
        sql = text(
            f"""
            INSERT INTO {tbl_state} (stream_name, watermark_ts, watermark_tiebreaker, updated_at)
            VALUES (:stream_name, :watermark_ts, :tiebreaker, CURRENT_TIMESTAMP)
            ON CONFLICT (stream_name) DO UPDATE SET
                watermark_ts = EXCLUDED.watermark_ts,
                watermark_tiebreaker = EXCLUDED.watermark_tiebreaker,
                updated_at = CURRENT_TIMESTAMP
            """
        )
        conn.execute(
            sql,
            {
                "stream_name": stream_name,
                "watermark_ts": watermark_ts,
                "tiebreaker": tiebreaker[:64],
            },
        )

    def advance_watermark(
        self,
        stream_name: str,
        watermark_ts: datetime,
        tiebreaker: str,
    ) -> None:
        """Persist watermark progress outside an order transaction (e.g. itemless skip)."""
        with self._engine.begin() as conn:
            self._save_watermark(conn, stream_name, watermark_ts, tiebreaker)

    def get_scheduled_validators(self, tanggal: date, pool_type: PoolType) -> list[ValidatorDoctor]:
        """Return clinical pathologists scheduled on ``tanggal`` for ``pool_type``."""
        schedule_tbl = self._tbl("dokter_jaga" if pool_type == "jaga" else "dokter_dpjp")
        list_tbl = self._tbl("list_dokter")
        sql = text(
            f"""
            SELECT
                s.dokter_id,
                d.dokter_name,
                d.sip_dokter,
                d.kd_dokter
            FROM {schedule_tbl} s
            INNER JOIN {list_tbl} d ON s.dokter_id = d.dokter_id
            WHERE s.tanggal_jaga = :tanggal
            ORDER BY s.dokter_id ASC
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"tanggal": tanggal}).fetchall()

        return [
            ValidatorDoctor(
                dokter_id=str(r[0]).strip(),
                nama_dokter=str(r[1]).strip(),
                sip_dokter=str(r[2]).strip(),
                kd_dokter=str(r[3]).strip(),
            )
            for r in rows
        ]

    def get_validator_counts(self, tanggal: date) -> dict[str, int]:
        """Return per-doctor assignment counts on ``tanggal``."""
        tbl_counter = self._tbl("hl7_validator_counter")
        sql = text(
            f"""
            SELECT dokter_id, assigned_count
            FROM {tbl_counter}
            WHERE tanggal_jaga = :tanggal
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"tanggal": tanggal}).fetchall()
        return {str(r[0]).strip(): int(r[1]) for r in rows}

    def fetch_existing_worklist_headers(self, reg_nos: Sequence[str]) -> set[str]:
        """Return the subset of ``reg_nos`` that already exist in ``worklist_header``."""
        cleaned = [str(r).strip() for r in reg_nos if str(r).strip()]
        if not cleaned:
            return set()
        tbl_header = self._tbl("worklist_header")
        sql = text(
            f"""
            SELECT no_pendaftaran
            FROM {tbl_header}
            WHERE no_pendaftaran IN :reg_nos
            """
        ).bindparams(bindparam("reg_nos", expanding=True))
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"reg_nos": cleaned}).fetchall()
        return {str(r[0]).strip() for r in rows}

    def get_earliest_pending_retry_at(self, action_type: ActionType) -> datetime | None:
        """Return earliest ``next_retry_at`` (UTC) for ``PENDING`` retries, or ``None``."""
        tbl_retry = self._tbl("hl7_retry_queue")
        sql = text(
            f"""
            SELECT MIN(next_retry_at)
            FROM {tbl_retry}
            WHERE action_type = :action_type AND status = 'PENDING'
            """
        )
        with self._engine.connect() as conn:
            val = conn.execute(sql, {"action_type": action_type}).scalar()
        if val is None:
            return None
        return _ensure_utc(val)

    def _upsert_nacks_in_tx(
        self,
        conn: Connection,
        nacked_items: Sequence[NackEntry],
        *,
        action_type: ActionType,
        max_attempts: int,
    ) -> datetime | None:
        if not nacked_items:
            return None

        deduped: dict[str, NackEntry] = {}
        for item in nacked_items:
            deduped[item.no_pendaftaran[:50]] = item

        tbl_retry = self._tbl("hl7_retry_queue")
        regs = list(deduped.keys())
        select_sql = text(
            f"""
            SELECT no_pendaftaran, attempts
            FROM {tbl_retry}
            WHERE action_type = :action_type AND no_pendaftaran IN :regs
            """
        ).bindparams(bindparam("regs", expanding=True))
        existing_rows = conn.execute(
            select_sql,
            {"action_type": action_type, "regs": regs},
        ).fetchall()
        existing_attempts = {str(r[0]): int(r[1]) for r in existing_rows}

        now_utc = datetime.now(timezone.utc)
        earliest_pending: datetime | None = None
        params_list: list[dict[str, object]] = []
        for reg, entry in deduped.items():
            new_attempts = existing_attempts.get(reg, 0) + 1
            new_status = "DEAD" if new_attempts >= max_attempts else "PENDING"
            backoff_sec = min(3600, 15 * (2 ** (new_attempts - 1)))
            next_retry_at = now_utc + timedelta(seconds=backoff_sec)
            if new_status == "PENDING" and (
                earliest_pending is None or next_retry_at < earliest_pending
            ):
                earliest_pending = next_retry_at
            params_list.append(
                {
                    "no_pendaftaran": reg,
                    "action_type": action_type,
                    "attempts": new_attempts,
                    "next_retry_at": next_retry_at,
                    "status": new_status,
                    "last_error": entry.error[:2000],
                    "hl7_payload": entry.hl7_payload,
                }
            )

        upsert_sql = text(
            f"""
            INSERT INTO {tbl_retry} (
                no_pendaftaran, action_type, attempts, next_retry_at,
                status, last_error, hl7_payload, updated_at
            ) VALUES (
                :no_pendaftaran, :action_type, :attempts, :next_retry_at,
                :status, :last_error, :hl7_payload, CURRENT_TIMESTAMP
            )
            ON CONFLICT (no_pendaftaran, action_type) DO UPDATE SET
                attempts = EXCLUDED.attempts,
                next_retry_at = EXCLUDED.next_retry_at,
                status = EXCLUDED.status,
                last_error = EXCLUDED.last_error,
                hl7_payload = EXCLUDED.hl7_payload,
                updated_at = CURRENT_TIMESTAMP
            """
        )
        conn.execute(upsert_sql, params_list)
        return earliest_pending

    def _clear_retries_in_tx(
        self,
        conn: Connection,
        action_type: ActionType,
        regs: Sequence[str],
    ) -> None:
        cleaned = list(dict.fromkeys(r[:50] for r in regs if r))
        if not cleaned:
            return
        tbl_retry = self._tbl("hl7_retry_queue")
        del_sql = text(
            f"""
            DELETE FROM {tbl_retry}
            WHERE action_type = :action_type AND no_pendaftaran IN :regs
            """
        ).bindparams(bindparam("regs", expanding=True))
        conn.execute(del_sql, {"action_type": action_type, "regs": cleaned})

    def _delete_cancelled_pairs_in_tx(
        self,
        conn: Connection,
        pairs: Sequence[tuple[str, str]],
    ) -> None:
        unique_pairs: dict[tuple[str, str], dict[str, str]] = {}
        for no_reg, kd in pairs:
            reg_clean = no_reg[:12]
            kd_clean = kd[:10]
            if reg_clean and kd_clean:
                unique_pairs[(reg_clean, kd_clean)] = {
                    "no_pendaftaran": reg_clean,
                    "kd_tindakan": kd_clean,
                }
        if not unique_pairs:
            return
        tbl_tindakan = self._tbl("worklist_tindakan")
        conn.execute(
            text(
                f"""
                DELETE FROM {tbl_tindakan}
                WHERE no_pendaftaran = :no_pendaftaran AND kd_tindakan = :kd_tindakan
                """
            ),
            list(unique_pairs.values()),
        )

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
        """Persist an entire batch of accepted/NACKed orders in one PostgreSQL transaction."""
        inc_filtered = (
            {k[:10]: int(v) for k, v in validator_increments.items() if v > 0}
            if validator_increments
            else {}
        )
        resend_list = list(dict.fromkeys(n for n in clear_resend_nomors if n))
        retry_clear_list = list(dict.fromkeys(r[:50] for r in clear_retry_regs if r))

        if (
            not accepted_orders
            and not nacked_items
            and not inc_filtered
            and not resend_list
            and not retry_clear_list
            and (stream_name is None or new_watermark is None)
        ):
            return None

        tbl_header = self._tbl("worklist_header")
        tbl_tindakan = self._tbl("worklist_tindakan")
        tbl_counter = self._tbl("hl7_validator_counter")
        tbl_kirim = self._tbl("kirim_order")

        upsert_header_sql = text(
            f"""
            INSERT INTO {tbl_header} (
                no_pendaftaran, norm, nama, tanggal_lahir, ruangan, poli_asal,
                tanggal_terima, cara_bayar, diagnosa, kd_jenis_kelamin,
                no_urutlab, rujukan, alamat, visit_number, nomor_lab
            ) VALUES (
                :no_pendaftaran, :norm, :nama, :tanggal_lahir, :ruangan, :poli_asal,
                :tanggal_terima, :cara_bayar, :diagnosa, :kd_jenis_kelamin,
                :no_urutlab, :rujukan, :alamat, :visit_number, :nomor_lab
            )
            ON CONFLICT (no_pendaftaran) DO UPDATE SET
                norm = EXCLUDED.norm,
                nama = EXCLUDED.nama,
                tanggal_lahir = EXCLUDED.tanggal_lahir,
                ruangan = EXCLUDED.ruangan,
                poli_asal = EXCLUDED.poli_asal,
                tanggal_terima = EXCLUDED.tanggal_terima,
                cara_bayar = EXCLUDED.cara_bayar,
                diagnosa = EXCLUDED.diagnosa,
                kd_jenis_kelamin = EXCLUDED.kd_jenis_kelamin,
                no_urutlab = EXCLUDED.no_urutlab,
                rujukan = EXCLUDED.rujukan,
                alamat = EXCLUDED.alamat,
                visit_number = EXCLUDED.visit_number,
                nomor_lab = COALESCE({tbl_header}.nomor_lab, EXCLUDED.nomor_lab)
            """
        )

        upsert_tindakan_sql = text(
            f"""
            INSERT INTO {tbl_tindakan} (
                no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan
            ) VALUES (
                :no_pendaftaran, :kd_tindakan, :nm_tindakan, :tgl_tindakan
            )
            ON CONFLICT (no_pendaftaran, kd_tindakan) DO UPDATE SET
                nm_tindakan = EXCLUDED.nm_tindakan,
                tgl_tindakan = COALESCE(EXCLUDED.tgl_tindakan, {tbl_tindakan}.tgl_tindakan)
            """
        )

        earliest_retry: datetime | None = None
        with self._engine.begin() as conn:
            if accepted_orders:
                headers_by_pk: dict[str, dict[str, object]] = {}
                tindakan_by_pk: dict[tuple[str, str], dict[str, object]] = {}
                for order in accepted_orders:
                    hdr = order.to_worklist_header_params()
                    headers_by_pk[str(hdr["no_pendaftaran"])] = hdr
                    for t_row in order.to_worklist_tindakan_params():
                        tindakan_by_pk[
                            (str(t_row["no_pendaftaran"]), str(t_row["kd_tindakan"]))
                        ] = t_row

                if headers_by_pk:
                    conn.execute(upsert_header_sql, list(headers_by_pk.values()))
                if tindakan_by_pk:
                    conn.execute(upsert_tindakan_sql, list(tindakan_by_pk.values()))

            if inc_filtered:
                target_day = validator_date or date.today()
                counter_rows = [
                    {
                        "tanggal_jaga": target_day,
                        "dokter_id": doc_id,
                        "delta": delta,
                    }
                    for doc_id, delta in inc_filtered.items()
                ]
                conn.execute(
                    text(
                        f"""
                        INSERT INTO {tbl_counter} (tanggal_jaga, dokter_id, assigned_count, updated_at)
                        VALUES (:tanggal_jaga, :dokter_id, :delta, CURRENT_TIMESTAMP)
                        ON CONFLICT (tanggal_jaga, dokter_id) DO UPDATE SET
                            assigned_count = {tbl_counter}.assigned_count + EXCLUDED.assigned_count,
                            updated_at = CURRENT_TIMESTAMP
                        """
                    ),
                    counter_rows,
                )

            if nacked_items:
                earliest_retry = self._upsert_nacks_in_tx(
                    conn,
                    nacked_items,
                    action_type="NW",
                    max_attempts=max_retry_attempts,
                )

            if resend_list:
                del_kirim_sql = text(
                    f"DELETE FROM {tbl_kirim} WHERE nomor IN :nomors"
                ).bindparams(bindparam("nomors", expanding=True))
                conn.execute(del_kirim_sql, {"nomors": resend_list})

            if retry_clear_list:
                self._clear_retries_in_tx(conn, "NW", retry_clear_list)

            if stream_name and new_watermark is not None:
                self._save_watermark(conn, stream_name, new_watermark[0], new_watermark[1])

        return earliest_retry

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
        """Persist a batch of cancelled test deletions, NACKs, and watermark in 1 txn."""
        pairs = [
            (order.no_pendaftaran, item.kode_tindakan)
            for order in cancelled_orders
            for item in order.items
        ]
        retry_clear_list = list(dict.fromkeys(r[:50] for r in clear_retry_regs if r))

        if (
            not pairs
            and not nacked_items
            and not retry_clear_list
            and (stream_name is None or new_watermark is None)
        ):
            return None

        earliest_retry: datetime | None = None
        with self._engine.begin() as conn:
            if pairs:
                self._delete_cancelled_pairs_in_tx(conn, pairs)

            if nacked_items:
                earliest_retry = self._upsert_nacks_in_tx(
                    conn,
                    nacked_items,
                    action_type="XO",
                    max_attempts=max_retry_attempts,
                )

            if retry_clear_list:
                self._clear_retries_in_tx(conn, "XO", retry_clear_list)

            if stream_name and new_watermark is not None:
                self._save_watermark(conn, stream_name, new_watermark[0], new_watermark[1])

        return earliest_retry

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
        """Upsert worklist_header + bulk worklist_tindakan + counter + watermark in 1 txn."""
        increments = {increment_validator_id: 1} if increment_validator_id else None
        clear_resends = [clear_resend_nomor] if clear_resend_nomor is not None else ()
        self.persist_new_orders_batch(
            [order],
            validator_increments=increments,
            validator_date=validator_date,
            stream_name=stream_name,
            new_watermark=new_watermark,
            clear_resend_nomors=clear_resends,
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
        """Delete cancelled test rows from ``worklist_tindakan`` and advance state in 1 txn."""
        pairs = [(no_pendaftaran, code) for code in cancelled_item_codes if code]
        with self._engine.begin() as conn:
            if pairs:
                self._delete_cancelled_pairs_in_tx(conn, pairs)
            if stream_name and new_watermark is not None:
                self._save_watermark(conn, stream_name, new_watermark[0], new_watermark[1])
            self._clear_retries_in_tx(conn, "XO", [no_pendaftaran])

    def fetch_resend_queue(self, limit: int = 50) -> list[str]:
        """Return distinct pending ``nomor`` values from ``lis.kirim_order``."""
        tbl_kirim = self._tbl("kirim_order")
        sql = text(
            f"""
            SELECT DISTINCT nomor
            FROM {tbl_kirim}
            WHERE nomor IS NOT NULL AND TRIM(nomor) <> ''
            ORDER BY nomor ASC
            LIMIT :batch_limit
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"batch_limit": int(limit)}).fetchall()
        return [str(r[0]).strip() for r in rows if str(r[0]).strip()]

    def delete_from_resend_queue(self, nomor: str) -> None:
        """Remove a processed or invalid ``nomor`` from ``lis.kirim_order``."""
        tbl_kirim = self._tbl("kirim_order")
        with self._engine.begin() as conn:
            conn.execute(
                text(f"DELETE FROM {tbl_kirim} WHERE nomor = :nomor"),
                {"nomor": nomor},
            )

    def fetch_nomor_lab(self, reg_nos: Sequence[str]) -> dict[str, str]:
        """Return existing ``worklist_header.nomor_lab`` values keyed by ``no_pendaftaran``."""
        cleaned = [str(r).strip()[:12] for r in reg_nos if str(r).strip()]
        if not cleaned:
            return {}
        tbl_header = self._tbl("worklist_header")
        sql = text(
            f"""
            SELECT no_pendaftaran, nomor_lab
            FROM {tbl_header}
            WHERE no_pendaftaran IN :regs
              AND nomor_lab IS NOT NULL
            """
        ).bindparams(bindparam("regs", expanding=True))
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"regs": cleaned}).fetchall()
        return {
            str(r[0]).strip(): str(r[1]).strip()
            for r in rows
            if r[0] is not None and r[1] is not None and str(r[1]).strip()
        }

    def reserve_nomor_lab(self, count: int) -> list[str]:
        """Reserve ``count`` sequential daily lab numbers from the OpenLab generator."""
        n = int(count)
        if n <= 0:
            return []
        sql = text(
            f"SELECT {self._schema}.fn_next_nomor_lab((now() AT TIME ZONE 'Asia/Jakarta')::date)"
            " FROM generate_series(1, :n)"
        )
        with self._engine.begin() as conn:
            rows = conn.execute(sql, {"n": n}).fetchall()
        return [str(r[0]) for r in rows if r[0] is not None]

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
        """Insert or update retry record with exponential backoff; returns ``(attempts, status)``."""
        tbl_retry = self._tbl("hl7_retry_queue")
        tbl_kirim = self._tbl("kirim_order")

        with self._engine.begin() as conn:
            existing = conn.execute(
                text(
                    f"""
                    SELECT attempts
                    FROM {tbl_retry}
                    WHERE no_pendaftaran = :no_pendaftaran AND action_type = :action_type
                    """
                ),
                {"no_pendaftaran": no_pendaftaran, "action_type": action_type},
            ).first()

            new_attempts = (int(existing[0]) if existing is not None else 0) + 1
            new_status = "DEAD" if new_attempts >= max_attempts else "PENDING"
            backoff_sec = min(3600, 15 * (2 ** (new_attempts - 1)))
            next_retry_at = datetime.now(timezone.utc) + timedelta(seconds=backoff_sec)

            conn.execute(
                text(
                    f"""
                    INSERT INTO {tbl_retry} (
                        no_pendaftaran, action_type, attempts, next_retry_at,
                        status, last_error, hl7_payload, updated_at
                    ) VALUES (
                        :no_pendaftaran, :action_type, :attempts, :next_retry_at,
                        :status, :last_error, :hl7_payload, CURRENT_TIMESTAMP
                    )
                    ON CONFLICT (no_pendaftaran, action_type) DO UPDATE SET
                        attempts = EXCLUDED.attempts,
                        next_retry_at = EXCLUDED.next_retry_at,
                        status = EXCLUDED.status,
                        last_error = EXCLUDED.last_error,
                        hl7_payload = EXCLUDED.hl7_payload,
                        updated_at = CURRENT_TIMESTAMP
                    """
                ),
                {
                    "no_pendaftaran": no_pendaftaran[:50],
                    "action_type": action_type,
                    "attempts": new_attempts,
                    "next_retry_at": next_retry_at,
                    "status": new_status,
                    "last_error": error[:2000],
                    "hl7_payload": hl7_payload,
                },
            )

            if stream_name and new_watermark is not None:
                self._save_watermark(conn, stream_name, new_watermark[0], new_watermark[1])

            if clear_resend_nomor is not None:
                conn.execute(
                    text(f"DELETE FROM {tbl_kirim} WHERE nomor = :nomor"),
                    {"nomor": clear_resend_nomor},
                )

        return new_attempts, new_status

    def fetch_due_retries(self, action_type: ActionType, limit: int = 20) -> list[str]:
        """Fetch due ``no_pendaftaran`` entries ready to retry."""
        tbl_retry = self._tbl("hl7_retry_queue")
        sql = text(
            f"""
            SELECT no_pendaftaran
            FROM {tbl_retry}
            WHERE action_type = :action_type
              AND status = 'PENDING'
              AND next_retry_at <= CURRENT_TIMESTAMP
            ORDER BY next_retry_at ASC
            LIMIT :batch_limit
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(
                sql,
                {"action_type": action_type, "batch_limit": int(limit)},
            ).fetchall()
        return [str(r[0]).strip() for r in rows]

    def delete_retry(self, no_pendaftaran: str, action_type: ActionType) -> None:
        """Delete a retry record once successfully resolved or invalid."""
        tbl_retry = self._tbl("hl7_retry_queue")
        with self._engine.begin() as conn:
            conn.execute(
                text(
                    f"""
                    DELETE FROM {tbl_retry}
                    WHERE no_pendaftaran = :no_pendaftaran AND action_type = :action_type
                    """
                ),
                {"no_pendaftaran": no_pendaftaran, "action_type": action_type},
            )

    def list_states(self) -> list[BridgeStateRecord]:
        """Return all rows in ``lis.hl7_bridge_state`` for status reporting."""
        tbl_state = self._tbl("hl7_bridge_state")
        sql = text(
            f"""
            SELECT stream_name, watermark_ts, watermark_tiebreaker, updated_at
            FROM {tbl_state}
            ORDER BY stream_name ASC
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql).fetchall()
        return [
            BridgeStateRecord(
                stream_name=str(r[0]),
                watermark_ts=r[1],
                watermark_tiebreaker=str(r[2] or ""),
                updated_at=r[3],
            )
            for r in rows
        ]

    def list_retries(self, limit: int = 100) -> list[RetryRecord]:
        """Return pending and dead-letter rows from ``lis.hl7_retry_queue``."""
        tbl_retry = self._tbl("hl7_retry_queue")
        sql = text(
            f"""
            SELECT id, no_pendaftaran, action_type, attempts, next_retry_at, status, last_error, updated_at
            FROM {tbl_retry}
            ORDER BY status ASC, updated_at DESC
            LIMIT :batch_limit
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql, {"batch_limit": int(limit)}).fetchall()
        return [
            RetryRecord(
                id=int(r[0]),
                no_pendaftaran=str(r[1]),
                action_type=str(r[2]),
                attempts=int(r[3]),
                next_retry_at=r[4],
                status=str(r[5]),
                last_error=r[6],
                updated_at=r[7],
            )
            for r in rows
        ]

    def requeue_dead_retries(self) -> int:
        """Reset all ``DEAD`` rows in ``lis.hl7_retry_queue`` back to ``PENDING``."""
        tbl_retry = self._tbl("hl7_retry_queue")
        with self._engine.begin() as conn:
            result = conn.execute(
                text(
                    f"""
                    UPDATE {tbl_retry}
                    SET status = 'PENDING',
                        attempts = 0,
                        next_retry_at = CURRENT_TIMESTAMP,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE status = 'DEAD'
                    """
                )
            )
        return int(result.rowcount or 0)
