"""Atomic batch PostgreSQL repository for ``lis.tlyn_hsl_lab`` and sync checkpoint."""

from __future__ import annotations

import re
from collections.abc import Sequence
from datetime import datetime
from pathlib import Path

import structlog
from sqlalchemy import text
from sqlalchemy.engine import Engine

from kinerja_dokter_pk.models import KinerjaDokterRow, OrderTimestamps, SyncState

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")
# Physical widths of lis.tlyn_hsl_lab text columns; legacy MySQL truncated silently.
_TEXT_COLUMN_WIDTHS: dict[str, int] = {
    "no_pendaftaran": 12,
    "no_pendaftaran_lab": 12,
    "kd_tindakan_periksa": 10,
    "userid": 100,
    "nm_pelaksana": 150,
}
_WORKLIST_DT_FORMATS = (
    "%d/%m/%Y %H:%M:%S",
    "%Y-%m-%d %H:%M:%S",
    "%d-%m-%Y %H:%M:%S",
    "%d/%m/%Y",
    "%Y-%m-%d",
)


def clip_text(value: str, column: str, clipped: dict[str, int] | None = None) -> str:
    """Clip ``value`` to the physical width of ``column`` (legacy MySQL behaviour)."""
    width = _TEXT_COLUMN_WIDTHS[column]
    if len(value) <= width:
        return value
    if clipped is not None:
        clipped[column] = clipped.get(column, 0) + 1
    return value[:width]


def _chunked(items: Sequence[str], size: int) -> list[list[str]]:
    step = max(int(size), 1)
    return [list(items[i : i + step]) for i in range(0, len(items), step)]


def parse_worklist_timestamp(raw: object) -> datetime | None:
    """Parse ``worklist_header.tanggal_terima`` or ``worklist_tindakan.tgl_tindakan``."""
    if raw is None:
        return None
    if isinstance(raw, datetime):
        return raw.replace(tzinfo=None)
    s = str(raw).strip()
    if not s or s == "-":
        return None
    for fmt in _WORKLIST_DT_FORMATS:
        try:
            return datetime.strptime(s, fmt)
        except ValueError:
            continue
    try:
        return datetime.fromisoformat(s).replace(tzinfo=None)
    except ValueError:
        return None


def dedupe_kinerja_rows(rows: Sequence[KinerjaDokterRow]) -> list[KinerjaDokterRow]:
    """Keep the latest occurrence per ``(no_pendaftaran_lab, kd_tindakan_periksa)``."""
    deduped: dict[tuple[str, str], KinerjaDokterRow] = {}
    for row in rows:
        key = (row.no_pendaftaran_lab, row.kd_tindakan_periksa)
        prev = deduped.get(key)
        if prev is None:
            deduped[key] = row
        else:
            prev_ts = prev.tgl_hasil or datetime.min
            cur_ts = row.tgl_hasil or datetime.min
            if cur_ts >= prev_ts:
                deduped[key] = row
    return list(deduped.values())


class OpenLabKinerjaRepo:
    """Transactional batch UPSERT + checkpoint manager on OpenLab PostgreSQL."""

    def __init__(self, engine: Engine, *, schema: str = "lis") -> None:
        if not _VALID_SCHEMA_RE.match(schema):
            raise ValueError(f"Unsafe OpenLab schema name: {schema!r}")
        self._engine = engine
        self._schema = schema
        self._log = structlog.get_logger("openlab_repo")

    def _tbl(self, name: str) -> str:
        return f"{self._schema}.{name}"

    def init_schema(self, migration_sql_path: Path) -> None:
        """Apply idempotent DDL from ``migration_sql_path``."""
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

    def ping(self) -> bool:
        with self._engine.connect() as conn:
            return bool(conn.execute(text("SELECT 1")).scalar())

    def check_worklist_tables(self) -> bool:
        """Verify ``worklist_header`` and ``worklist_tindakan`` are queryable."""
        wh_tbl = self._tbl("worklist_header")
        wt_tbl = self._tbl("worklist_tindakan")
        with self._engine.connect() as conn:
            conn.execute(text(f"SELECT 1 FROM {wh_tbl} LIMIT 1")).fetchone()
            conn.execute(text(f"SELECT 1 FROM {wt_tbl} LIMIT 1")).fetchone()
        return True

    def fetch_worklist_order_times(
        self,
        reg_nos: Sequence[str],
        *,
        chunk_size: int = 1000,
    ) -> tuple[dict[tuple[str, str], OrderTimestamps], dict[str, datetime | None]]:
        """Batch lookup order timestamps from OpenLab ``worklist_tindakan`` + ``worklist_header``."""
        unique_regs = sorted({str(r).strip() for r in reg_nos if str(r or "").strip()})
        if not unique_regs:
            return {}, {}

        wt_tbl = self._tbl("worklist_tindakan")
        wh_tbl = self._tbl("worklist_header")
        sql = text(
            f"""
            SELECT
                BTRIM(wt.no_pendaftaran::text) AS reg_no,
                BTRIM(wt.kd_tindakan::text)    AS kd_tindakan,
                wt.tgl_tindakan                AS tgl_tindakan,
                wh.tanggal_terima              AS tanggal_terima
            FROM {wt_tbl} wt
            LEFT JOIN {wh_tbl} wh
                ON wh.no_pendaftaran = wt.no_pendaftaran
            WHERE wt.no_pendaftaran = ANY(:reg_nos)
            """
        )

        item_map: dict[tuple[str, str], OrderTimestamps] = {}
        header_map: dict[str, datetime | None] = {}
        with self._engine.connect() as conn:
            for chunk in _chunked(unique_regs, chunk_size):
                rows = conn.execute(sql, {"reg_nos": chunk}).fetchall()
                for row in rows:
                    reg = str(row[0] or "").strip()
                    kd = str(row[1] or "").strip()
                    if not reg or not kd:
                        continue
                    item_dt = parse_worklist_timestamp(row[2])
                    header_dt = parse_worklist_timestamp(row[3])
                    item_map[(reg, kd)] = OrderTimestamps(
                        tgl_tindakan=item_dt or header_dt,
                        tgl_daftar=header_dt or item_dt,
                    )
                    if header_dt is not None and reg not in header_map:
                        header_map[reg] = header_dt
        return item_map, header_map

    def get_or_init_state(
        self,
        stream_name: str,
        initial_watermark: datetime,
    ) -> SyncState:
        """Read current sync checkpoint or insert initial state if missing."""
        tbl = self._tbl("kinerja_dokter_pk_state")
        with self._engine.begin() as conn:
            conn.execute(
                text(
                    f"""
                    INSERT INTO {tbl} (stream_name, watermark_ts, watermark_id)
                    VALUES (:stream_name, :watermark_ts, 0)
                    ON CONFLICT (stream_name) DO NOTHING
                    """
                ),
                {"stream_name": stream_name, "watermark_ts": initial_watermark},
            )
            row = conn.execute(
                text(
                    f"""
                    SELECT stream_name, watermark_ts, watermark_id,
                           rows_synced_total, last_batch_rows, last_skipped_simrs, last_error
                    FROM {tbl}
                    WHERE stream_name = :stream_name
                    """
                ),
                {"stream_name": stream_name},
            ).one()
        return SyncState(
            stream_name=str(row[0]),
            watermark_ts=row[1],
            watermark_id=int(row[2] or 0),
            rows_synced_total=int(row[3] or 0),
            last_batch_rows=int(row[4] or 0),
            last_skipped_simrs=int(row[5] or 0),
            last_error=row[6],
        )

    def get_state(self, stream_name: str) -> SyncState | None:
        tbl = self._tbl("kinerja_dokter_pk_state")
        with self._engine.connect() as conn:
            row = conn.execute(
                text(
                    f"""
                    SELECT stream_name, watermark_ts, watermark_id,
                           rows_synced_total, last_batch_rows, last_skipped_simrs, last_error
                    FROM {tbl}
                    WHERE stream_name = :stream_name
                    """
                ),
                {"stream_name": stream_name},
            ).fetchone()
        if row is None:
            return None
        return SyncState(
            stream_name=str(row[0]),
            watermark_ts=row[1],
            watermark_id=int(row[2] or 0),
            rows_synced_total=int(row[3] or 0),
            last_batch_rows=int(row[4] or 0),
            last_skipped_simrs=int(row[5] or 0),
            last_error=row[6],
        )

    def set_watermark(
        self,
        stream_name: str,
        watermark_ts: datetime,
        watermark_id: int = 0,
    ) -> None:
        """Explicitly set watermark (e.g., when migrating from legacy ``.ini``)."""
        tbl = self._tbl("kinerja_dokter_pk_state")
        with self._engine.begin() as conn:
            conn.execute(
                text(
                    f"""
                    INSERT INTO {tbl} (stream_name, watermark_ts, watermark_id, updated_at)
                    VALUES (:stream_name, :watermark_ts, :watermark_id, CURRENT_TIMESTAMP)
                    ON CONFLICT (stream_name) DO UPDATE SET
                        watermark_ts = EXCLUDED.watermark_ts,
                        watermark_id = EXCLUDED.watermark_id,
                        last_error   = NULL,
                        updated_at   = CURRENT_TIMESTAMP
                    """
                ),
                {
                    "stream_name": stream_name,
                    "watermark_ts": watermark_ts,
                    "watermark_id": int(watermark_id),
                },
            )

    def upsert_batch_and_advance_state(
        self,
        rows: Sequence[KinerjaDokterRow],
        *,
        stream_name: str,
        next_ts: datetime,
        next_id: int,
        skipped_simrs: int = 0,
    ) -> int:
        """Atomically upsert ``lis.tlyn_hsl_lab`` batch and advance monotonic watermark."""
        deduped = dedupe_kinerja_rows(rows)
        lab_tbl = self._tbl("tlyn_hsl_lab")
        state_tbl = self._tbl("kinerja_dokter_pk_state")
        affected = 0

        upsert_sql = text(
            f"""
            WITH upserted AS (
                INSERT INTO {lab_tbl} (
                    no_pendaftaran,
                    no_pendaftaran_lab,
                    kd_tindakan_periksa,
                    tgl_tindakan,
                    tgl_hasil,
                    userid,
                    tgl_daftar,
                    nm_pelaksana,
                    send_status,
                    send_status_2
                )
                SELECT
                    u.no_pendaftaran,
                    u.no_pendaftaran_lab,
                    u.kd_tindakan_periksa,
                    u.tgl_tindakan,
                    u.tgl_hasil,
                    u.userid,
                    u.tgl_daftar,
                    u.nm_pelaksana,
                    u.send_status,
                    u.send_status_2
                FROM UNNEST(
                    CAST(:no_pendaftarans AS text[]),
                    CAST(:no_pendaftaran_labs AS text[]),
                    CAST(:kd_tindakans AS text[]),
                    CAST(:tgl_tindakans AS timestamp[]),
                    CAST(:tgl_hasils AS timestamp[]),
                    CAST(:userids AS text[]),
                    CAST(:tgl_daftars AS timestamp[]),
                    CAST(:nm_pelaksanas AS text[]),
                    CAST(:send_statuses AS integer[]),
                    CAST(:send_statuses_2 AS integer[])
                ) AS u(
                    no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
                    tgl_tindakan, tgl_hasil, userid, tgl_daftar,
                    nm_pelaksana, send_status, send_status_2
                )
                ON CONFLICT (no_pendaftaran_lab, kd_tindakan_periksa) DO UPDATE SET
                    no_pendaftaran = EXCLUDED.no_pendaftaran,
                    tgl_tindakan   = EXCLUDED.tgl_tindakan,
                    tgl_hasil      = EXCLUDED.tgl_hasil,
                    userid         = EXCLUDED.userid,
                    tgl_daftar     = EXCLUDED.tgl_daftar,
                    nm_pelaksana   = EXCLUDED.nm_pelaksana,
                    send_status    = EXCLUDED.send_status,
                    send_status_2  = EXCLUDED.send_status_2
                WHERE {lab_tbl}.no_pendaftaran IS DISTINCT FROM EXCLUDED.no_pendaftaran
                   OR {lab_tbl}.tgl_tindakan   IS DISTINCT FROM EXCLUDED.tgl_tindakan
                   OR {lab_tbl}.tgl_hasil      IS DISTINCT FROM EXCLUDED.tgl_hasil
                   OR {lab_tbl}.userid         IS DISTINCT FROM EXCLUDED.userid
                   OR {lab_tbl}.tgl_daftar     IS DISTINCT FROM EXCLUDED.tgl_daftar
                   OR {lab_tbl}.nm_pelaksana   IS DISTINCT FROM EXCLUDED.nm_pelaksana
                   OR {lab_tbl}.send_status    IS DISTINCT FROM EXCLUDED.send_status
                   OR {lab_tbl}.send_status_2  IS DISTINCT FROM EXCLUDED.send_status_2
                RETURNING 1
            )
            SELECT COUNT(*)::bigint FROM upserted
            """
        )

        state_sql = text(
            f"""
            INSERT INTO {state_tbl} (
                stream_name, watermark_ts, watermark_id,
                rows_synced_total, last_batch_rows, last_skipped_simrs,
                last_error, updated_at
            )
            VALUES (
                :stream_name, :next_ts, :next_id,
                :affected, :affected, :skipped_simrs,
                NULL, CURRENT_TIMESTAMP
            )
            ON CONFLICT (stream_name) DO UPDATE SET
                watermark_ts = CASE
                    WHEN (EXCLUDED.watermark_ts, EXCLUDED.watermark_id)
                       > ({state_tbl}.watermark_ts, {state_tbl}.watermark_id)
                    THEN EXCLUDED.watermark_ts
                    ELSE {state_tbl}.watermark_ts
                END,
                watermark_id = CASE
                    WHEN (EXCLUDED.watermark_ts, EXCLUDED.watermark_id)
                       > ({state_tbl}.watermark_ts, {state_tbl}.watermark_id)
                    THEN EXCLUDED.watermark_id
                    ELSE {state_tbl}.watermark_id
                END,
                rows_synced_total  = {state_tbl}.rows_synced_total + EXCLUDED.last_batch_rows,
                last_batch_rows    = EXCLUDED.last_batch_rows,
                last_skipped_simrs = EXCLUDED.last_skipped_simrs,
                last_error         = NULL,
                updated_at         = CURRENT_TIMESTAMP
            """
        )

        with self._engine.begin() as conn:
            if deduped:
                clipped: dict[str, int] = {}
                affected = int(
                    conn.execute(
                        upsert_sql,
                        {
                            "no_pendaftarans": [
                                clip_text(r.no_pendaftaran, "no_pendaftaran", clipped) for r in deduped
                            ],
                            "no_pendaftaran_labs": [
                                clip_text(r.no_pendaftaran_lab, "no_pendaftaran_lab", clipped)
                                for r in deduped
                            ],
                            "kd_tindakans": [
                                clip_text(r.kd_tindakan_periksa, "kd_tindakan_periksa", clipped)
                                for r in deduped
                            ],
                            "tgl_tindakans": [r.tgl_tindakan for r in deduped],
                            "tgl_hasils": [r.tgl_hasil for r in deduped],
                            "userids": [clip_text(r.userid, "userid", clipped) for r in deduped],
                            "tgl_daftars": [r.tgl_daftar for r in deduped],
                            "nm_pelaksanas": [
                                clip_text(r.nm_pelaksana, "nm_pelaksana", clipped) for r in deduped
                            ],
                            "send_statuses": [int(r.send_status) for r in deduped],
                            "send_statuses_2": [int(r.send_status_2) for r in deduped],
                        },
                    ).scalar()
                    or 0
                )
                if clipped:
                    self._log.warning(
                        "Clipped values to tlyn_hsl_lab column widths",
                        stream=stream_name,
                        clipped=clipped,
                    )
            conn.execute(
                state_sql,
                {
                    "stream_name": stream_name,
                    "next_ts": next_ts,
                    "next_id": int(next_id),
                    "affected": affected,
                    "skipped_simrs": int(skipped_simrs),
                },
            )
        return affected

    def record_error(self, stream_name: str, error_msg: str) -> None:
        tbl = self._tbl("kinerja_dokter_pk_state")
        with self._engine.begin() as conn:
            conn.execute(
                text(
                    f"""
                    UPDATE {tbl}
                    SET last_error = :err, updated_at = CURRENT_TIMESTAMP
                    WHERE stream_name = :stream_name
                    """
                ),
                {"stream_name": stream_name, "err": (error_msg or "")[:1000]},
            )
