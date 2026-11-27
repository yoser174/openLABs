"""PostgreSQL repository for OpenLab ``lis.result_detail`` and ``lis.infinity_results_state``."""

from __future__ import annotations

import re
from collections.abc import Sequence
from datetime import date, datetime
from pathlib import Path

from sqlalchemy import text
from sqlalchemy.engine import Connection, Engine

from infinity_results.domain.models import OpenLabResultRow, WatermarkState

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def _deduplicate_batch(rows: Sequence[OpenLabResultRow]) -> list[OpenLabResultRow]:
    """Keep the latest occurrence per ``(id, test_cd)`` so UNNEST UPSERT never collides."""
    deduped: dict[tuple[str, str], OpenLabResultRow] = {}
    for row in rows:
        deduped[(row.id, row.test_cd)] = row
    return list(deduped.values())


class OpenLabResultRepo:
    """Single-transaction bulk PostgreSQL UPSERT repository for Infinity results."""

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

    def get_state(self, stream_name: str) -> WatermarkState | None:
        """Return current checkpoint from ``lis.infinity_results_state``, or ``None``."""
        tbl_state = self._tbl("infinity_results_state")
        sql = text(
            f"""
            SELECT
                stream_name,
                watermark_ts,
                watermark_id,
                watermark_val_date,
                watermark_val_sec,
                rows_synced_total,
                last_batch_rows,
                last_error,
                updated_at
            FROM {tbl_state}
            WHERE stream_name = :stream_name
            """
        )
        with self._engine.connect() as conn:
            row = conn.execute(sql, {"stream_name": stream_name}).first()
        if row is None:
            return None
        return WatermarkState(
            stream_name=str(row[0]),
            watermark_ts=row[1],
            watermark_id=int(row[2] or 0),
            watermark_val_date=row[3],
            watermark_val_sec=int(row[4] or 0),
            rows_synced_total=int(row[5] or 0),
            last_batch_rows=int(row[6] or 0),
            last_error=row[7],
            updated_at=row[8],
        )

    def get_or_init_state(
        self,
        stream_name: str,
        default_ts: datetime,
    ) -> WatermarkState:
        """Fetch or initialize checkpoint in ``lis.infinity_results_state``."""
        existing = self.get_state(stream_name)
        if existing is not None:
            return existing

        tbl_state = self._tbl("infinity_results_state")
        val_date = default_ts.date()
        val_sec = default_ts.hour * 3600 + default_ts.minute * 60 + default_ts.second
        insert_sql = text(
            f"""
            INSERT INTO {tbl_state} (
                stream_name, watermark_ts, watermark_id, watermark_val_date, watermark_val_sec
            ) VALUES (
                :stream_name, :watermark_ts, 0, :watermark_val_date, :watermark_val_sec
            )
            ON CONFLICT (stream_name) DO NOTHING
            """
        )
        with self._engine.begin() as conn:
            conn.execute(
                insert_sql,
                {
                    "stream_name": stream_name,
                    "watermark_ts": default_ts,
                    "watermark_val_date": val_date,
                    "watermark_val_sec": val_sec,
                },
            )
        state = self.get_state(stream_name)
        assert state is not None
        return state

    def list_states(self) -> list[WatermarkState]:
        """Return all rows in ``lis.infinity_results_state`` for status display."""
        tbl_state = self._tbl("infinity_results_state")
        sql = text(
            f"""
            SELECT
                stream_name,
                watermark_ts,
                watermark_id,
                watermark_val_date,
                watermark_val_sec,
                rows_synced_total,
                last_batch_rows,
                last_error,
                updated_at
            FROM {tbl_state}
            ORDER BY stream_name ASC
            """
        )
        with self._engine.connect() as conn:
            rows = conn.execute(sql).fetchall()
        return [
            WatermarkState(
                stream_name=str(row[0]),
                watermark_ts=row[1],
                watermark_id=int(row[2] or 0),
                watermark_val_date=row[3],
                watermark_val_sec=int(row[4] or 0),
                rows_synced_total=int(row[5] or 0),
                last_batch_rows=int(row[6] or 0),
                last_error=row[7],
                updated_at=row[8],
            )
            for row in rows
        ]

    def _upsert_rows_in_tx(
        self,
        conn: Connection,
        rows: Sequence[OpenLabResultRow],
    ) -> tuple[int, int]:
        deduped = _deduplicate_batch(rows)
        if not deduped:
            return 0, 0

        tbl_detail = self._tbl("result_detail")
        sql = text(
            f"""
            INSERT INTO {tbl_detail} (
                id,
                ono,
                seqno,
                test_cd,
                kd_tindakan,
                patient_id,
                test_nm,
                data_typ,
                result_value,
                result_ft,
                unit,
                method,
                flag,
                ref_range,
                status,
                test_comment,
                validate_by,
                validate_on,
                disp_seq,
                order_testid,
                order_testnm,
                test_group,
                item_parent,
                tgl_daftar,
                tgl_validasi,
                tgl_input,
                sts_mesin,
                id_mesin,
                visit_number_his,
                order_number,
                kode_dokter,
                nama_dokter,
                status_send
            )
            SELECT * FROM UNNEST(
                CAST(:ids AS text[]),
                CAST(:onos AS text[]),
                CAST(:seqnos AS text[]),
                CAST(:test_cds AS text[]),
                CAST(:kd_tindakans AS text[]),
                CAST(:patient_ids AS text[]),
                CAST(:test_nms AS text[]),
                CAST(:data_typs AS text[]),
                CAST(:result_values AS text[]),
                CAST(:result_fts AS text[]),
                CAST(:units AS text[]),
                CAST(:methods AS text[]),
                CAST(:flags AS text[]),
                CAST(:ref_ranges AS text[]),
                CAST(:statuses AS text[]),
                CAST(:test_comments AS text[]),
                CAST(:validate_bys AS text[]),
                CAST(:validate_ons AS text[]),
                CAST(:disp_seqs AS text[]),
                CAST(:order_testids AS text[]),
                CAST(:order_testnms AS text[]),
                CAST(:test_groups AS text[]),
                CAST(:item_parents AS text[]),
                CAST(:tgl_daftars AS timestamp[]),
                CAST(:tgl_validasis AS timestamp[]),
                CAST(:tgl_inputs AS date[]),
                CAST(:sts_mesins AS text[]),
                CAST(:id_mesins AS text[]),
                CAST(:visit_numbers AS text[]),
                CAST(:order_numbers AS text[]),
                CAST(:kode_dokters AS text[]),
                CAST(:nama_dokters AS text[]),
                CAST(:status_sends AS text[])
            )
            ON CONFLICT (id, test_cd) DO UPDATE SET
                ono = EXCLUDED.ono,
                seqno = EXCLUDED.seqno,
                kd_tindakan = EXCLUDED.kd_tindakan,
                patient_id = EXCLUDED.patient_id,
                test_nm = EXCLUDED.test_nm,
                data_typ = EXCLUDED.data_typ,
                result_value = EXCLUDED.result_value,
                result_ft = EXCLUDED.result_ft,
                unit = EXCLUDED.unit,
                method = EXCLUDED.method,
                flag = EXCLUDED.flag,
                ref_range = EXCLUDED.ref_range,
                status = EXCLUDED.status,
                test_comment = EXCLUDED.test_comment,
                validate_by = EXCLUDED.validate_by,
                validate_on = EXCLUDED.validate_on,
                disp_seq = EXCLUDED.disp_seq,
                order_testid = EXCLUDED.order_testid,
                order_testnm = EXCLUDED.order_testnm,
                test_group = EXCLUDED.test_group,
                item_parent = EXCLUDED.item_parent,
                tgl_daftar = EXCLUDED.tgl_daftar,
                tgl_validasi = EXCLUDED.tgl_validasi,
                tgl_input = EXCLUDED.tgl_input,
                sts_mesin = EXCLUDED.sts_mesin,
                id_mesin = EXCLUDED.id_mesin,
                visit_number_his = EXCLUDED.visit_number_his,
                order_number = EXCLUDED.order_number,
                kode_dokter = EXCLUDED.kode_dokter,
                nama_dokter = EXCLUDED.nama_dokter,
                status_send = CASE
                    WHEN {tbl_detail}.result_value IS DISTINCT FROM EXCLUDED.result_value
                      OR {tbl_detail}.flag IS DISTINCT FROM EXCLUDED.flag
                      OR {tbl_detail}.ref_range IS DISTINCT FROM EXCLUDED.ref_range
                      OR {tbl_detail}.unit IS DISTINCT FROM EXCLUDED.unit
                      OR {tbl_detail}.method IS DISTINCT FROM EXCLUDED.method
                      OR {tbl_detail}.test_comment IS DISTINCT FROM EXCLUDED.test_comment
                      OR {tbl_detail}.validate_on IS DISTINCT FROM EXCLUDED.validate_on
                      OR {tbl_detail}.validate_by IS DISTINCT FROM EXCLUDED.validate_by
                      OR {tbl_detail}.kode_dokter IS DISTINCT FROM EXCLUDED.kode_dokter
                      OR {tbl_detail}.nama_dokter IS DISTINCT FROM EXCLUDED.nama_dokter
                    THEN EXCLUDED.status_send
                    ELSE {tbl_detail}.status_send
                END
            WHERE
                {tbl_detail}.ono IS DISTINCT FROM EXCLUDED.ono
                OR {tbl_detail}.seqno IS DISTINCT FROM EXCLUDED.seqno
                OR {tbl_detail}.kd_tindakan IS DISTINCT FROM EXCLUDED.kd_tindakan
                OR {tbl_detail}.patient_id IS DISTINCT FROM EXCLUDED.patient_id
                OR {tbl_detail}.test_nm IS DISTINCT FROM EXCLUDED.test_nm
                OR {tbl_detail}.result_value IS DISTINCT FROM EXCLUDED.result_value
                OR {tbl_detail}.unit IS DISTINCT FROM EXCLUDED.unit
                OR {tbl_detail}.method IS DISTINCT FROM EXCLUDED.method
                OR {tbl_detail}.flag IS DISTINCT FROM EXCLUDED.flag
                OR {tbl_detail}.ref_range IS DISTINCT FROM EXCLUDED.ref_range
                OR {tbl_detail}.status IS DISTINCT FROM EXCLUDED.status
                OR {tbl_detail}.test_comment IS DISTINCT FROM EXCLUDED.test_comment
                OR {tbl_detail}.validate_by IS DISTINCT FROM EXCLUDED.validate_by
                OR {tbl_detail}.validate_on IS DISTINCT FROM EXCLUDED.validate_on
                OR {tbl_detail}.disp_seq IS DISTINCT FROM EXCLUDED.disp_seq
                OR {tbl_detail}.order_testid IS DISTINCT FROM EXCLUDED.order_testid
                OR {tbl_detail}.order_testnm IS DISTINCT FROM EXCLUDED.order_testnm
                OR {tbl_detail}.test_group IS DISTINCT FROM EXCLUDED.test_group
                OR {tbl_detail}.item_parent IS DISTINCT FROM EXCLUDED.item_parent
                OR {tbl_detail}.tgl_daftar IS DISTINCT FROM EXCLUDED.tgl_daftar
                OR {tbl_detail}.tgl_validasi IS DISTINCT FROM EXCLUDED.tgl_validasi
                OR {tbl_detail}.tgl_input IS DISTINCT FROM EXCLUDED.tgl_input
                OR {tbl_detail}.sts_mesin IS DISTINCT FROM EXCLUDED.sts_mesin
                OR {tbl_detail}.id_mesin IS DISTINCT FROM EXCLUDED.id_mesin
                OR {tbl_detail}.visit_number_his IS DISTINCT FROM EXCLUDED.visit_number_his
                OR {tbl_detail}.order_number IS DISTINCT FROM EXCLUDED.order_number
                OR {tbl_detail}.kode_dokter IS DISTINCT FROM EXCLUDED.kode_dokter
                OR {tbl_detail}.nama_dokter IS DISTINCT FROM EXCLUDED.nama_dokter
            RETURNING (xmax = 0) AS inserted
            """
        )

        params = {
            "ids": [r.id for r in deduped],
            "onos": [r.ono for r in deduped],
            "seqnos": [r.seqno for r in deduped],
            "test_cds": [r.test_cd for r in deduped],
            "kd_tindakans": [r.kd_tindakan for r in deduped],
            "patient_ids": [r.patient_id for r in deduped],
            "test_nms": [r.test_nm for r in deduped],
            "data_typs": [r.data_typ for r in deduped],
            "result_values": [r.result_value for r in deduped],
            "result_fts": [r.result_ft for r in deduped],
            "units": [r.unit for r in deduped],
            "methods": [r.method for r in deduped],
            "flags": [r.flag for r in deduped],
            "ref_ranges": [r.ref_range for r in deduped],
            "statuses": [r.status for r in deduped],
            "test_comments": [r.test_comment for r in deduped],
            "validate_bys": [r.validate_by for r in deduped],
            "validate_ons": [r.validate_on for r in deduped],
            "disp_seqs": [r.disp_seq for r in deduped],
            "order_testids": [r.order_testid for r in deduped],
            "order_testnms": [r.order_testnm for r in deduped],
            "test_groups": [r.test_group for r in deduped],
            "item_parents": [r.item_parent for r in deduped],
            "tgl_daftars": [r.tgl_daftar for r in deduped],
            "tgl_validasis": [r.tgl_validasi for r in deduped],
            "tgl_inputs": [r.tgl_input for r in deduped],
            "sts_mesins": [r.sts_mesin for r in deduped],
            "id_mesins": [r.id_mesin for r in deduped],
            "visit_numbers": [r.visit_number_his for r in deduped],
            "order_numbers": [r.order_number for r in deduped],
            "kode_dokters": [r.kode_dokter for r in deduped],
            "nama_dokters": [r.nama_dokter for r in deduped],
            "status_sends": [r.status_send for r in deduped],
        }
        returned = conn.execute(sql, params).fetchall()
        inserted_count = sum(1 for row in returned if bool(row[0]))
        updated_count = len(returned) - inserted_count
        return inserted_count, updated_count

    def _save_state_in_tx(
        self,
        conn: Connection,
        state: WatermarkState,
        *,
        batch_rows: int,
    ) -> None:
        tbl_state = self._tbl("infinity_results_state")
        sql = text(
            f"""
            INSERT INTO {tbl_state} (
                stream_name,
                watermark_ts,
                watermark_id,
                watermark_val_date,
                watermark_val_sec,
                rows_synced_total,
                last_batch_rows,
                last_error,
                updated_at
            ) VALUES (
                :stream_name,
                :watermark_ts,
                :watermark_id,
                :watermark_val_date,
                :watermark_val_sec,
                :batch_rows,
                :batch_rows,
                NULL,
                CURRENT_TIMESTAMP
            )
            ON CONFLICT (stream_name) DO UPDATE SET
                watermark_ts = EXCLUDED.watermark_ts,
                watermark_id = EXCLUDED.watermark_id,
                watermark_val_date = EXCLUDED.watermark_val_date,
                watermark_val_sec = EXCLUDED.watermark_val_sec,
                rows_synced_total = {tbl_state}.rows_synced_total + EXCLUDED.last_batch_rows,
                last_batch_rows = EXCLUDED.last_batch_rows,
                last_error = NULL,
                updated_at = CURRENT_TIMESTAMP
            """
        )
        conn.execute(
            sql,
            {
                "stream_name": state.stream_name,
                "watermark_ts": state.watermark_ts,
                "watermark_id": int(state.watermark_id),
                "watermark_val_date": state.watermark_val_date,
                "watermark_val_sec": int(state.watermark_val_sec),
                "batch_rows": int(batch_rows),
            },
        )

    def upsert_results_and_advance_watermark(
        self,
        rows: Sequence[OpenLabResultRow],
        *,
        new_state: WatermarkState,
    ) -> tuple[int, int]:
        """Bulk-upsert ``rows`` and advance watermark atomically in 1 transaction."""
        with self._engine.begin() as conn:
            inserted, updated = self._upsert_rows_in_tx(conn, rows)
            self._save_state_in_tx(
                conn,
                new_state,
                batch_rows=inserted + updated,
            )
        return inserted, updated

    def upsert_results_only(
        self,
        rows: Sequence[OpenLabResultRow],
    ) -> tuple[int, int]:
        """Bulk-upsert ``rows`` without altering streaming watermark (for backfill/sample)."""
        if not rows:
            return 0, 0
        with self._engine.begin() as conn:
            return self._upsert_rows_in_tx(conn, rows)

    def record_error(self, stream_name: str, error_msg: str) -> None:
        """Persist latest cycle error message on existing state row (best-effort)."""
        tbl_state = self._tbl("infinity_results_state")
        sql = text(
            f"""
            UPDATE {tbl_state}
            SET last_error = :last_error,
                updated_at = CURRENT_TIMESTAMP
            WHERE stream_name = :stream_name
            """
        )
        with self._engine.begin() as conn:
            conn.execute(
                sql,
                {
                    "stream_name": stream_name,
                    "last_error": error_msg[:2000],
                },
            )
