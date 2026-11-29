"""PostgreSQL repository for ``lis.infinity_test_recap`` and ``lis.infinity_instrument_master``."""

from __future__ import annotations

import re
from collections.abc import Mapping, Sequence
from pathlib import Path

import structlog
from sqlalchemy import text
from sqlalchemy.engine import Connection, Engine

from infinity_test_recap.models import (
    InstrumentModuleRow,
    QcCalRow,
    ReagentBottleRow,
    RecapRow,
)

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")

_TEMP_TABLE = "tmp_inf_recap"
_TEMP_QC_TABLE = "tmp_inf_qc_cal_recap"
_TEMP_BOTTLE_TABLE = "tmp_inf_bottle_recap"
_CHUNK_SIZE = 25_000

_CREATE_TEMP_SQL = f"""
CREATE TEMP TABLE {_TEMP_TABLE} (
    ext_sample_id   text,
    r_orders        text NOT NULL,
    r_order_tests   text NOT NULL,
    r_tests         text NOT NULL,
    instrument_id   text NOT NULL,
    work_unit       text NOT NULL,
    instrument_name text,
    test_name       text,
    external_code   text,
    jum             integer NOT NULL,
    validated_runs  integer NOT NULL,
    has_validated   boolean,
    rerun_flag_runs integer NOT NULL,
    sample_class    varchar(20) NOT NULL,
    val_date        date,
    flag_codes      text,
    module_id       text NOT NULL,
    dilution_runs   integer NOT NULL,
    manual_runs     integer NOT NULL,
    reagent_lot     text,
    is_stat         boolean NOT NULL,
    has_patient     boolean NOT NULL,
    host_id         text NOT NULL,
    order_origin    text NOT NULL,
    register_user   text NOT NULL,
    rack_info       text NOT NULL
) ON COMMIT DROP
"""

_STAGE_SQL = f"""
INSERT INTO {_TEMP_TABLE} (
    ext_sample_id, r_orders, r_order_tests, r_tests,
    instrument_id, work_unit, instrument_name, test_name, external_code, jum,
    validated_runs, has_validated, rerun_flag_runs, sample_class, val_date, flag_codes,
    module_id, dilution_runs, manual_runs, reagent_lot, is_stat,
    has_patient, host_id, order_origin, register_user, rack_info
)
SELECT
    u.ext_sample_id,
    u.r_orders,
    u.r_order_tests,
    u.r_tests,
    u.instrument_id,
    u.work_unit,
    u.instrument_name,
    u.test_name,
    u.external_code,
    u.jum,
    u.validated_runs,
    u.has_validated,
    u.rerun_flag_runs,
    u.sample_class,
    NULLIF(BTRIM(u.val_date_str), '')::date,
    u.flag_codes,
    u.module_id,
    u.dilution_runs,
    u.manual_runs,
    u.reagent_lot,
    u.is_stat,
    u.has_patient,
    u.host_id,
    u.order_origin,
    u.register_user,
    u.rack_info
FROM UNNEST(
    CAST(:ext_sample_ids AS text[]),
    CAST(:r_orders AS text[]),
    CAST(:r_order_tests AS text[]),
    CAST(:r_tests AS text[]),
    CAST(:instrument_ids AS text[]),
    CAST(:work_units AS text[]),
    CAST(:instrument_names AS text[]),
    CAST(:test_names AS text[]),
    CAST(:external_codes AS text[]),
    CAST(:jums AS integer[]),
    CAST(:validated_runs AS integer[]),
    CAST(:has_validated AS boolean[]),
    CAST(:rerun_flag_runs AS integer[]),
    CAST(:sample_classes AS text[]),
    CAST(:val_dates AS text[]),
    CAST(:flag_codes AS text[]),
    CAST(:module_ids AS text[]),
    CAST(:dilution_runs AS integer[]),
    CAST(:manual_runs AS integer[]),
    CAST(:reagent_lots AS text[]),
    CAST(:is_stats AS boolean[]),
    CAST(:has_patients AS boolean[]),
    CAST(:host_ids AS text[]),
    CAST(:order_origins AS text[]),
    CAST(:register_users AS text[]),
    CAST(:rack_infos AS text[])
) AS u(
    ext_sample_id, r_orders, r_order_tests, r_tests,
    instrument_id, work_unit, instrument_name, test_name, external_code, jum,
    validated_runs, has_validated, rerun_flag_runs, sample_class, val_date_str, flag_codes,
    module_id, dilution_runs, manual_runs, reagent_lot, is_stat,
    has_patient, host_id, order_origin, register_user, rack_info
)
"""

_CREATE_TEMP_QC_SQL = f"""
CREATE TEMP TABLE {_TEMP_QC_TABLE} (
    instrument_id text NOT NULL,
    module_id     text NOT NULL,
    work_unit     text NOT NULL,
    r_tests       text NOT NULL,
    run_type      varchar(16) NOT NULL,
    control_name  text NOT NULL,
    run_count     integer NOT NULL,
    manual_runs   integer NOT NULL,
    alarm_runs    integer NOT NULL
) ON COMMIT DROP
"""

_STAGE_QC_SQL = f"""
INSERT INTO {_TEMP_QC_TABLE} (
    instrument_id, module_id, work_unit, r_tests,
    run_type, control_name, run_count, manual_runs, alarm_runs
)
SELECT
    u.instrument_id, u.module_id, u.work_unit, u.r_tests,
    u.run_type, u.control_name, u.run_count, u.manual_runs, u.alarm_runs
FROM UNNEST(
    CAST(:instrument_ids AS text[]),
    CAST(:module_ids AS text[]),
    CAST(:work_units AS text[]),
    CAST(:r_tests AS text[]),
    CAST(:run_types AS text[]),
    CAST(:control_names AS text[]),
    CAST(:run_counts AS integer[]),
    CAST(:manual_runs AS integer[]),
    CAST(:alarm_runs AS integer[])
) AS u(
    instrument_id, module_id, work_unit, r_tests,
    run_type, control_name, run_count, manual_runs, alarm_runs
)
"""

_CREATE_TEMP_BOTTLE_SQL = f"""
CREATE TEMP TABLE {_TEMP_BOTTLE_TABLE} (
    instrument_id     text NOT NULL,
    module_id         text NOT NULL,
    r_tests           text NOT NULL,
    bottles_loaded    integer NOT NULL,
    bottles_discarded integer NOT NULL,
    distinct_lots     integer NOT NULL,
    lot_numbers       text
) ON COMMIT DROP
"""

_STAGE_BOTTLE_SQL = f"""
INSERT INTO {_TEMP_BOTTLE_TABLE} (
    instrument_id, module_id, r_tests,
    bottles_loaded, bottles_discarded, distinct_lots, lot_numbers
)
SELECT
    u.instrument_id, u.module_id, u.r_tests,
    u.bottles_loaded, u.bottles_discarded, u.distinct_lots, u.lot_numbers
FROM UNNEST(
    CAST(:instrument_ids AS text[]),
    CAST(:module_ids AS text[]),
    CAST(:r_tests AS text[]),
    CAST(:bottles_loaded AS integer[]),
    CAST(:bottles_discarded AS integer[]),
    CAST(:distinct_lots AS integer[]),
    CAST(:lot_numbers AS text[])
) AS u(
    instrument_id, module_id, r_tests,
    bottles_loaded, bottles_discarded, distinct_lots, lot_numbers
)
"""


def dedupe_rows(rows: Sequence[RecapRow]) -> list[RecapRow]:
    """Keep the last occurrence per ``(r_order_tests, instrument_id, work_unit)`` so merge never self-conflicts."""
    deduped: dict[tuple[str, str, str], RecapRow] = {}
    for row in rows:
        deduped[(row.r_order_tests, row.instrument_id, row.work_unit)] = row
    return list(deduped.values())


def chunked(items: Sequence[RecapRow], size: int = _CHUNK_SIZE) -> list[list[RecapRow]]:
    return [list(items[i : i + size]) for i in range(0, len(items), size)]


class OpenLabRecapRepo:
    """Stage-then-merge recap rows and instrument catalog into OpenLab PostgreSQL."""

    def __init__(self, engine: Engine, *, schema: str = "lis") -> None:
        if not _VALID_SCHEMA_RE.match(schema):
            raise ValueError(f"Invalid PostgreSQL schema name: {schema!r}")
        self._engine = engine
        self._schema = schema
        self._log = structlog.get_logger("openlab_recap_repo")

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

    def upsert_instruments(
        self,
        instruments: Mapping[str, str],
        seen_ids: Sequence[str] = (),
    ) -> int:
        """Upsert Infinity instruments into ``lis.infinity_instrument_master``."""
        merged: dict[str, str | None] = {}
        for inst_id, inst_name in instruments.items():
            clean_id = (inst_id or "").strip()
            if clean_id:
                clean_name = (inst_name or "").strip() or None
                merged[clean_id] = clean_name
        for inst_id in seen_ids:
            clean_id = (inst_id or "").strip()
            if clean_id and clean_id not in merged:
                merged[clean_id] = clean_id

        if not merged:
            return 0

        tbl = self._tbl("infinity_instrument_master")
        sql = text(
            f"""
            INSERT INTO {tbl} (
                instrument_id, instrument_name, is_active, last_seen_at, updated_at
            )
            SELECT
                id_val,
                COALESCE(NULLIF(BTRIM(name_val), ''), id_val),
                true,
                CURRENT_TIMESTAMP,
                CURRENT_TIMESTAMP
            FROM UNNEST(
                CAST(:ids AS text[]),
                CAST(:names AS text[])
            ) AS u(id_val, name_val)
            ON CONFLICT (instrument_id) DO UPDATE SET
                instrument_name = COALESCE(
                    NULLIF(BTRIM(EXCLUDED.instrument_name), ''),
                    {tbl}.instrument_name
                ),
                is_active = true,
                last_seen_at = CURRENT_TIMESTAMP,
                updated_at = CURRENT_TIMESTAMP
            """
        )
        ids = sorted(merged)
        names = [merged[k] for k in ids]
        with self._engine.begin() as conn:
            result = conn.execute(sql, {"ids": ids, "names": names})
            return int(result.rowcount or len(ids))

    def upsert_instrument_test_mappings(
        self,
        mappings: Sequence[tuple[str, str]],
        test_names: Mapping[str, str] | None = None,
    ) -> int:
        """Upsert ``(instrument_id, r_tests)`` pairs into ``lis.infinity_instrument_test_map``."""
        unique_pairs: dict[tuple[str, str], None] = {}
        for inst_id, r_tests in mappings:
            clean_inst = (inst_id or "").strip()
            clean_test = (r_tests or "").strip()
            if clean_inst and clean_test:
                unique_pairs[(clean_inst, clean_test)] = None

        if not unique_pairs:
            return 0

        inst_tbl = self._tbl("infinity_instrument_master")
        test_tbl = self._tbl("infinity_test_master")
        map_tbl = self._tbl("infinity_instrument_test_map")

        with self._engine.begin() as conn:
            has_map = conn.execute(text(f"SELECT to_regclass('{map_tbl}')")).scalar()
            if has_map is None:
                return 0

            inst_ids = sorted({k[0] for k in unique_pairs})
            conn.execute(
                text(
                    f"""
                    INSERT INTO {inst_tbl} (instrument_id, instrument_name, is_active, updated_at)
                    SELECT val, val, true, CURRENT_TIMESTAMP
                    FROM UNNEST(CAST(:ids AS text[])) AS u(val)
                    ON CONFLICT (instrument_id) DO NOTHING
                    """
                ),
                {"ids": inst_ids},
            )

            r_tests_list = sorted({k[1] for k in unique_pairs})
            name_map = test_names or {}
            t_names = [((name_map.get(rt) or "").strip() or rt) for rt in r_tests_list]
            conn.execute(
                text(
                    f"""
                    INSERT INTO {test_tbl} (r_tests, test_name, source, is_active, updated_at)
                    SELECT rt_val, nm_val, 'RECAP', true, CURRENT_TIMESTAMP
                    FROM UNNEST(CAST(:rts AS text[]), CAST(:nms AS text[])) AS u(rt_val, nm_val)
                    ON CONFLICT (r_tests) DO NOTHING
                    """
                ),
                {"rts": r_tests_list, "nms": t_names},
            )

            pair_insts = [k[0] for k in unique_pairs]
            pair_tests = [k[1] for k in unique_pairs]
            res = conn.execute(
                text(
                    f"""
                    INSERT INTO {map_tbl} (instrument_id, r_tests, source, is_active)
                    SELECT p_inst, p_test, 'INFINITY', true
                    FROM UNNEST(CAST(:insts AS text[]), CAST(:tests AS text[])) AS u(p_inst, p_test)
                    ON CONFLICT (instrument_id, r_tests) DO NOTHING
                    """
                ),
                {"insts": pair_insts, "tests": pair_tests},
            )
            return int(res.rowcount or 0)

    def upsert_work_units(self, work_units: Sequence[tuple[str, str]]) -> int:
        """Upsert Infinity ``WorkUnit`` values into ``lis.infinity_workunit_master`` (preserving ``group_id``)."""
        merged: dict[str, str] = {}
        for wu, inst_id in work_units:
            clean_wu = (wu or "").strip()
            clean_inst = (inst_id or "").strip()
            if not clean_wu:
                continue
            if clean_wu not in merged or clean_inst:
                merged[clean_wu] = clean_inst

        if not merged:
            return 0

        wu_tbl = self._tbl("infinity_workunit_master")
        with self._engine.begin() as conn:
            has_wu = conn.execute(text(f"SELECT to_regclass('{wu_tbl}')")).scalar()
            if has_wu is None:
                return 0

            wus = sorted(merged)
            insts = [merged[k] for k in wus]
            res = conn.execute(
                text(
                    f"""
                    INSERT INTO {wu_tbl} (
                        work_unit, instrument_id, is_active, last_seen_at, updated_at
                    )
                    SELECT
                        wu,
                        NULLIF(BTRIM(inst), ''),
                        true,
                        CURRENT_TIMESTAMP,
                        CURRENT_TIMESTAMP
                    FROM UNNEST(CAST(:wus AS text[]), CAST(:insts AS text[])) AS u(wu, inst)
                    ON CONFLICT (work_unit) DO UPDATE SET
                        instrument_id = COALESCE(
                            NULLIF(BTRIM(EXCLUDED.instrument_id), ''),
                            {wu_tbl}.instrument_id
                        ),
                        is_active = true,
                        last_seen_at = CURRENT_TIMESTAMP,
                        updated_at = CURRENT_TIMESTAMP
                    """
                ),
                {"wus": wus, "insts": insts},
            )
            return int(res.rowcount or len(wus))

    def _stage_rows(
        self,
        conn: Connection,
        rows: Sequence[RecapRow],
    ) -> None:
        for chunk in chunked(rows):
            conn.execute(
                text(_STAGE_SQL),
                {
                    "ext_sample_ids": [r.ext_sample_id for r in chunk],
                    "r_orders": [r.r_orders for r in chunk],
                    "r_order_tests": [r.r_order_tests for r in chunk],
                    "r_tests": [r.r_tests for r in chunk],
                    "instrument_ids": [r.instrument_id for r in chunk],
                    "work_units": [r.work_unit for r in chunk],
                    "instrument_names": [r.instrument_name for r in chunk],
                    "test_names": [r.test_name for r in chunk],
                    "external_codes": [r.external_code for r in chunk],
                    "jums": [int(r.jum) for r in chunk],
                    "validated_runs": [int(r.validated_runs) for r in chunk],
                    "has_validated": [r.has_validated for r in chunk],
                    "rerun_flag_runs": [int(r.rerun_flag_runs) for r in chunk],
                    "sample_classes": [r.sample_class for r in chunk],
                    "val_dates": [r.val_date for r in chunk],
                    "flag_codes": [r.flag_codes for r in chunk],
                    "module_ids": [r.module_id for r in chunk],
                    "dilution_runs": [int(r.dilution_runs) for r in chunk],
                    "manual_runs": [int(r.manual_runs) for r in chunk],
                    "reagent_lots": [r.reagent_lot for r in chunk],
                    "is_stats": [bool(r.is_stat) for r in chunk],
                    "has_patients": [bool(r.has_patient) for r in chunk],
                    "host_ids": [r.host_id for r in chunk],
                    "order_origins": [r.order_origin for r in chunk],
                    "register_users": [r.register_user for r in chunk],
                    "rack_infos": [r.rack_info for r in chunk],
                },
            )

    def _is_period_locked(self, conn: Connection, periode: str) -> bool:
        lock_tbl = self._tbl("cprr_period_lock")
        has_tbl = conn.execute(text(f"SELECT to_regclass('{lock_tbl}')")).scalar()
        if has_tbl is None:
            return False
        hit = conn.execute(
            text(
                f"SELECT 1 FROM {lock_tbl} "
                "WHERE periode = :periode AND group_code = '' AND status = 'LOCKED' LIMIT 1"
            ),
            {"periode": periode},
        ).scalar()
        return hit is not None

    def _merge_period(self, conn: Connection, periode: str) -> tuple[int, int]:
        tbl = self._tbl("infinity_test_recap")
        sql = text(
            f"""
            WITH upserted AS (
                INSERT INTO {tbl} (
                    periode, ext_sample_id, r_orders, r_order_tests,
                    r_tests, instrument_id, work_unit, instrument_name,
                    test_name, external_code, jum,
                    validated_runs, has_validated, rerun_flag_runs,
                    sample_class, val_date, flag_codes,
                    module_id, dilution_runs, manual_runs, reagent_lot, is_stat,
                    has_patient, host_id, order_origin, register_user, rack_info,
                    refreshed_at
                )
                SELECT
                    CAST(:periode AS varchar(6)),
                    ext_sample_id, r_orders, r_order_tests,
                    r_tests, instrument_id, work_unit, instrument_name,
                    test_name, external_code, jum,
                    validated_runs, has_validated, rerun_flag_runs,
                    sample_class, val_date, flag_codes,
                    module_id, dilution_runs, manual_runs, reagent_lot, is_stat,
                    has_patient, host_id, order_origin, register_user, rack_info,
                    CURRENT_TIMESTAMP
                FROM {_TEMP_TABLE}
                ON CONFLICT (periode, r_order_tests, instrument_id, work_unit) DO UPDATE SET
                    ext_sample_id = EXCLUDED.ext_sample_id,
                    r_orders = EXCLUDED.r_orders,
                    r_tests = EXCLUDED.r_tests,
                    instrument_name = EXCLUDED.instrument_name,
                    test_name = EXCLUDED.test_name,
                    external_code = EXCLUDED.external_code,
                    jum = EXCLUDED.jum,
                    validated_runs = EXCLUDED.validated_runs,
                    has_validated = EXCLUDED.has_validated,
                    rerun_flag_runs = EXCLUDED.rerun_flag_runs,
                    sample_class = EXCLUDED.sample_class,
                    val_date = EXCLUDED.val_date,
                    flag_codes = EXCLUDED.flag_codes,
                    module_id = EXCLUDED.module_id,
                    dilution_runs = EXCLUDED.dilution_runs,
                    manual_runs = EXCLUDED.manual_runs,
                    reagent_lot = EXCLUDED.reagent_lot,
                    is_stat = EXCLUDED.is_stat,
                    has_patient = EXCLUDED.has_patient,
                    host_id = EXCLUDED.host_id,
                    order_origin = EXCLUDED.order_origin,
                    register_user = EXCLUDED.register_user,
                    rack_info = EXCLUDED.rack_info,
                    refreshed_at = CURRENT_TIMESTAMP
                WHERE {tbl}.ext_sample_id IS DISTINCT FROM EXCLUDED.ext_sample_id
                   OR {tbl}.r_orders IS DISTINCT FROM EXCLUDED.r_orders
                   OR {tbl}.r_tests IS DISTINCT FROM EXCLUDED.r_tests
                   OR {tbl}.instrument_name IS DISTINCT FROM EXCLUDED.instrument_name
                   OR {tbl}.test_name IS DISTINCT FROM EXCLUDED.test_name
                   OR {tbl}.external_code IS DISTINCT FROM EXCLUDED.external_code
                   OR {tbl}.jum IS DISTINCT FROM EXCLUDED.jum
                   OR {tbl}.validated_runs IS DISTINCT FROM EXCLUDED.validated_runs
                   OR {tbl}.has_validated IS DISTINCT FROM EXCLUDED.has_validated
                   OR {tbl}.rerun_flag_runs IS DISTINCT FROM EXCLUDED.rerun_flag_runs
                   OR {tbl}.sample_class IS DISTINCT FROM EXCLUDED.sample_class
                   OR {tbl}.val_date IS DISTINCT FROM EXCLUDED.val_date
                   OR {tbl}.flag_codes IS DISTINCT FROM EXCLUDED.flag_codes
                   OR {tbl}.module_id IS DISTINCT FROM EXCLUDED.module_id
                   OR {tbl}.dilution_runs IS DISTINCT FROM EXCLUDED.dilution_runs
                   OR {tbl}.manual_runs IS DISTINCT FROM EXCLUDED.manual_runs
                   OR {tbl}.reagent_lot IS DISTINCT FROM EXCLUDED.reagent_lot
                   OR {tbl}.is_stat IS DISTINCT FROM EXCLUDED.is_stat
                   OR {tbl}.has_patient IS DISTINCT FROM EXCLUDED.has_patient
                   OR {tbl}.host_id IS DISTINCT FROM EXCLUDED.host_id
                   OR {tbl}.order_origin IS DISTINCT FROM EXCLUDED.order_origin
                   OR {tbl}.register_user IS DISTINCT FROM EXCLUDED.register_user
                   OR {tbl}.rack_info IS DISTINCT FROM EXCLUDED.rack_info
                RETURNING (xmax = 0) AS inserted
            )
            SELECT
                COALESCE(COUNT(*) FILTER (WHERE inserted), 0)::bigint AS ins_cnt,
                COALESCE(COUNT(*) FILTER (WHERE NOT inserted), 0)::bigint AS upd_cnt
            FROM upserted
            """
        )
        row = conn.execute(sql, {"periode": periode}).one()
        return int(row[0] or 0), int(row[1] or 0)

    def _prune_period(self, conn: Connection, periode: str) -> int:
        tbl = self._tbl("infinity_test_recap")
        sql = text(
            f"""
            DELETE FROM {tbl} t
            WHERE t.periode = :periode
              AND NOT EXISTS (
                  SELECT 1 FROM {_TEMP_TABLE} s
                  WHERE s.r_order_tests = t.r_order_tests
                    AND s.instrument_id = t.instrument_id
                    AND s.work_unit = t.work_unit
              )
            """
        )
        result = conn.execute(sql, {"periode": periode})
        return int(result.rowcount or 0)

    def upsert_period(
        self,
        periode: str,
        rows: Sequence[RecapRow],
        *,
        allow_prune: bool = True,
        force_locked: bool = False,
    ) -> tuple[int, int, int]:
        """Merge one period and optionally delete rows that vanished from the source."""
        deduped = dedupe_rows(rows)
        if len(deduped) < len(rows):
            self._log.warning(
                "Duplicate (r_order_tests, instrument_id, work_unit) rows collapsed before upsert",
                periode=periode,
                raw_rows=len(rows),
                deduped_rows=len(deduped),
                dropped=len(rows) - len(deduped),
            )
        with self._engine.begin() as conn:
            if not force_locked and self._is_period_locked(conn, periode):
                self._log.warning(
                    "Period is LOCKED (BAR); skipping upsert (use --force-locked to override)",
                    periode=periode,
                )
                return 0, 0, 0
            conn.execute(text(_CREATE_TEMP_SQL))
            if deduped:
                self._stage_rows(conn, deduped)
                conn.execute(
                    text(
                        f"CREATE INDEX ix_{_TEMP_TABLE}_pk "
                        f"ON {_TEMP_TABLE} (r_order_tests, instrument_id, work_unit)"
                    )
                )
                conn.execute(text(f"ANALYZE {_TEMP_TABLE}"))
            inserted, updated = self._merge_period(conn, periode)
            deleted = self._prune_period(conn, periode) if allow_prune else 0
        return inserted, updated, deleted

    def list_periods(self) -> list[tuple[str, int, int, object]]:
        """Return ``(periode, rows, total_jum, refreshed_at)`` per stored period."""
        tbl = self._tbl("infinity_test_recap")
        sql = text(
            f"""
            SELECT
                periode,
                COUNT(*) AS rows,
                COALESCE(SUM(jum), 0)::bigint AS total_jum,
                MAX(refreshed_at) AS refreshed_at
            FROM {tbl}
            GROUP BY periode
            ORDER BY periode DESC
            """
        )
        with self._engine.connect() as conn:
            return [tuple(row) for row in conn.execute(sql).fetchall()]

    def upsert_instrument_modules(self, modules: Sequence[InstrumentModuleRow]) -> int:
        """Upsert Infinity instrument modules into ``lis.infinity_instrument_module``."""
        merged: dict[str, InstrumentModuleRow] = {}
        for m in modules:
            mid = (m.module_id or "").strip()
            if mid:
                merged[mid] = m
        if not merged:
            return 0

        mod_tbl = self._tbl("infinity_instrument_module")
        with self._engine.begin() as conn:
            if conn.execute(text(f"SELECT to_regclass('{mod_tbl}')")).scalar() is None:
                return 0
            keys = sorted(merged)
            res = conn.execute(
                text(
                    f"""
                    INSERT INTO {mod_tbl} (
                        module_id, instrument_id, module_code, description,
                        is_active, last_seen_at, updated_at
                    )
                    SELECT
                        u.module_id,
                        NULLIF(BTRIM(u.instrument_id), ''),
                        NULLIF(BTRIM(u.module_code), ''),
                        NULLIF(BTRIM(u.description), ''),
                        true,
                        CURRENT_TIMESTAMP,
                        CURRENT_TIMESTAMP
                    FROM UNNEST(
                        CAST(:module_ids AS text[]),
                        CAST(:instrument_ids AS text[]),
                        CAST(:module_codes AS text[]),
                        CAST(:descriptions AS text[])
                    ) AS u(module_id, instrument_id, module_code, description)
                    ON CONFLICT (module_id) DO UPDATE SET
                        instrument_id = COALESCE(NULLIF(BTRIM(EXCLUDED.instrument_id), ''), {mod_tbl}.instrument_id),
                        module_code = COALESCE(NULLIF(BTRIM(EXCLUDED.module_code), ''), {mod_tbl}.module_code),
                        description = COALESCE(NULLIF(BTRIM(EXCLUDED.description), ''), {mod_tbl}.description),
                        is_active = true,
                        last_seen_at = CURRENT_TIMESTAMP,
                        updated_at = CURRENT_TIMESTAMP
                    """
                ),
                {
                    "module_ids": keys,
                    "instrument_ids": [merged[k].instrument_id for k in keys],
                    "module_codes": [merged[k].module_code for k in keys],
                    "descriptions": [merged[k].description for k in keys],
                },
            )
            return int(res.rowcount or len(keys))

    def sync_test_uses(
        self,
        test_uses: Mapping[str, int],
        test_names: Mapping[str, str] | None = None,
    ) -> int:
        """Sync ``tTests.Use`` into ``lis.infinity_test_master`` and mark panel headers (Use=2) non-billable."""
        cleaned = {
            (k or "").strip(): int(v)
            for k, v in test_uses.items()
            if (k or "").strip() and v is not None
        }
        if not cleaned:
            return 0

        test_tbl = self._tbl("infinity_test_master")
        with self._engine.begin() as conn:
            has_col = conn.execute(
                text(
                    "SELECT 1 FROM information_schema.columns "
                    "WHERE table_schema = :schema AND table_name = 'infinity_test_master' "
                    "AND column_name = 'infinity_test_use' LIMIT 1"
                ),
                {"schema": self._schema},
            ).scalar()
            if has_col is None:
                return 0

            rts = sorted(cleaned)
            uses = [cleaned[k] for k in rts]
            name_map = test_names or {}
            nms = [((name_map.get(k) or "").strip() or k) for k in rts]

            conn.execute(
                text(
                    f"""
                    INSERT INTO {test_tbl} (
                        r_tests, test_name, source, is_active,
                        is_calculated, is_billable, infinity_test_use, updated_at
                    )
                    SELECT
                        u.rt, u.nm, 'RECAP', true,
                        (u.use_val = 2), (u.use_val <> 2), u.use_val, CURRENT_TIMESTAMP
                    FROM UNNEST(
                        CAST(:rts AS text[]),
                        CAST(:nms AS text[]),
                        CAST(:uses AS integer[])
                    ) AS u(rt, nm, use_val)
                    ON CONFLICT (r_tests) DO NOTHING
                    """
                ),
                {"rts": rts, "nms": nms, "uses": uses},
            )
            res = conn.execute(
                text(
                    f"""
                    UPDATE {test_tbl} m
                    SET infinity_test_use = u.use_val,
                        is_calculated = CASE
                            WHEN u.use_val = 2 AND COALESCE(m.source, '') <> 'MANUAL' THEN true
                            ELSE m.is_calculated
                        END,
                        is_billable = CASE
                            WHEN u.use_val = 2 AND COALESCE(m.source, '') <> 'MANUAL' THEN false
                            ELSE m.is_billable
                        END,
                        updated_at = CURRENT_TIMESTAMP
                    FROM UNNEST(
                        CAST(:rts AS text[]),
                        CAST(:uses AS integer[])
                    ) AS u(rt, use_val)
                    WHERE m.r_tests = u.rt
                      AND (
                        m.infinity_test_use IS DISTINCT FROM u.use_val
                        OR (
                            u.use_val = 2
                            AND COALESCE(m.source, '') <> 'MANUAL'
                            AND (NOT m.is_calculated OR m.is_billable)
                        )
                      )
                    """
                ),
                {"rts": rts, "uses": uses},
            )
            return int(res.rowcount or 0)

    def upsert_qc_cal_period(
        self,
        periode: str,
        rows: Sequence[QcCalRow],
        *,
        allow_prune: bool = True,
        force_locked: bool = False,
    ) -> tuple[int, int, int]:
        """Stage and merge native QC/Calibration counts into ``lis.infinity_qc_cal_recap``."""
        aggregated: dict[tuple[str, str, str, str, str, str], list[int]] = {}
        for r in rows:
            key = (
                r.instrument_id,
                r.module_id,
                r.work_unit,
                r.r_tests,
                r.run_type,
                r.control_name,
            )
            if key not in aggregated:
                aggregated[key] = [0, 0, 0]
            aggregated[key][0] += int(r.run_count)
            aggregated[key][1] += int(r.manual_runs)
            aggregated[key][2] += int(r.alarm_runs)

        deduped = [
            QcCalRow(
                periode=periode,
                instrument_id=k[0],
                module_id=k[1],
                work_unit=k[2],
                r_tests=k[3],
                run_type=k[4],
                control_name=k[5],
                run_count=v[0],
                manual_runs=v[1],
                alarm_runs=v[2],
            )
            for k, v in aggregated.items()
            if v[0] > 0
        ]

        tbl = self._tbl("infinity_qc_cal_recap")
        with self._engine.begin() as conn:
            if conn.execute(text(f"SELECT to_regclass('{tbl}')")).scalar() is None:
                return 0, 0, 0
            if not force_locked and self._is_period_locked(conn, periode):
                self._log.warning(
                    "Period is LOCKED (BAR); skipping QC/Cal upsert",
                    periode=periode,
                )
                return 0, 0, 0

            conn.execute(text(_CREATE_TEMP_QC_SQL))
            for i in range(0, len(deduped), _CHUNK_SIZE):
                chunk = deduped[i : i + _CHUNK_SIZE]
                conn.execute(
                    text(_STAGE_QC_SQL),
                    {
                        "instrument_ids": [r.instrument_id for r in chunk],
                        "module_ids": [r.module_id for r in chunk],
                        "work_units": [r.work_unit for r in chunk],
                        "r_tests": [r.r_tests for r in chunk],
                        "run_types": [r.run_type for r in chunk],
                        "control_names": [r.control_name for r in chunk],
                        "run_counts": [int(r.run_count) for r in chunk],
                        "manual_runs": [int(r.manual_runs) for r in chunk],
                        "alarm_runs": [int(r.alarm_runs) for r in chunk],
                    },
                )

            returned = conn.execute(
                text(
                    f"""
                    INSERT INTO {tbl} (
                        periode, instrument_id, module_id, work_unit, r_tests,
                        run_type, control_name, run_count, manual_runs, alarm_runs, refreshed_at
                    )
                    SELECT
                        CAST(:periode AS varchar(6)),
                        instrument_id, module_id, work_unit, r_tests,
                        run_type, control_name, run_count, manual_runs, alarm_runs,
                        CURRENT_TIMESTAMP
                    FROM {_TEMP_QC_TABLE}
                    ON CONFLICT (
                        periode, instrument_id, module_id, work_unit, r_tests, run_type, control_name
                    ) DO UPDATE SET
                        run_count = EXCLUDED.run_count,
                        manual_runs = EXCLUDED.manual_runs,
                        alarm_runs = EXCLUDED.alarm_runs,
                        refreshed_at = CURRENT_TIMESTAMP
                    WHERE {tbl}.run_count IS DISTINCT FROM EXCLUDED.run_count
                       OR {tbl}.manual_runs IS DISTINCT FROM EXCLUDED.manual_runs
                       OR {tbl}.alarm_runs IS DISTINCT FROM EXCLUDED.alarm_runs
                    RETURNING (xmax = 0) AS inserted
                    """
                ),
                {"periode": periode},
            ).fetchall()
            inserted = sum(1 for r in returned if bool(r[0]))
            updated = len(returned) - inserted
            deleted = 0
            if allow_prune and deduped:
                del_res = conn.execute(
                    text(
                        f"""
                        DELETE FROM {tbl} t
                        WHERE t.periode = :periode
                          AND NOT EXISTS (
                              SELECT 1 FROM {_TEMP_QC_TABLE} s
                              WHERE s.instrument_id = t.instrument_id
                                AND s.module_id = t.module_id
                                AND s.work_unit = t.work_unit
                                AND s.r_tests = t.r_tests
                                AND s.run_type = t.run_type
                                AND s.control_name = t.control_name
                          )
                        """
                    ),
                    {"periode": periode},
                )
                deleted = int(del_res.rowcount or 0)
            return inserted, updated, deleted

    def upsert_reagent_bottles_period(
        self,
        periode: str,
        rows: Sequence[ReagentBottleRow],
        *,
        allow_prune: bool = True,
        force_locked: bool = False,
    ) -> tuple[int, int, int]:
        """Stage and merge physical reagent bottle counts into ``lis.infinity_reagent_bottle_recap``."""
        deduped_map: dict[tuple[str, str, str], ReagentBottleRow] = {}
        for r in rows:
            deduped_map[(r.instrument_id, r.module_id, r.r_tests)] = r
        deduped = list(deduped_map.values())

        tbl = self._tbl("infinity_reagent_bottle_recap")
        with self._engine.begin() as conn:
            if conn.execute(text(f"SELECT to_regclass('{tbl}')")).scalar() is None:
                return 0, 0, 0
            if not force_locked and self._is_period_locked(conn, periode):
                self._log.warning(
                    "Period is LOCKED (BAR); skipping reagent bottle upsert",
                    periode=periode,
                )
                return 0, 0, 0

            conn.execute(text(_CREATE_TEMP_BOTTLE_SQL))
            for i in range(0, len(deduped), _CHUNK_SIZE):
                chunk = deduped[i : i + _CHUNK_SIZE]
                conn.execute(
                    text(_STAGE_BOTTLE_SQL),
                    {
                        "instrument_ids": [r.instrument_id for r in chunk],
                        "module_ids": [r.module_id for r in chunk],
                        "r_tests": [r.r_tests for r in chunk],
                        "bottles_loaded": [int(r.bottles_loaded) for r in chunk],
                        "bottles_discarded": [int(r.bottles_discarded) for r in chunk],
                        "distinct_lots": [int(r.distinct_lots) for r in chunk],
                        "lot_numbers": [r.lot_numbers for r in chunk],
                    },
                )

            returned = conn.execute(
                text(
                    f"""
                    INSERT INTO {tbl} (
                        periode, instrument_id, module_id, r_tests,
                        bottles_loaded, bottles_discarded, distinct_lots, lot_numbers, refreshed_at
                    )
                    SELECT
                        CAST(:periode AS varchar(6)),
                        instrument_id, module_id, r_tests,
                        bottles_loaded, bottles_discarded, distinct_lots, lot_numbers,
                        CURRENT_TIMESTAMP
                    FROM {_TEMP_BOTTLE_TABLE}
                    ON CONFLICT (periode, instrument_id, module_id, r_tests) DO UPDATE SET
                        bottles_loaded = EXCLUDED.bottles_loaded,
                        bottles_discarded = EXCLUDED.bottles_discarded,
                        distinct_lots = EXCLUDED.distinct_lots,
                        lot_numbers = EXCLUDED.lot_numbers,
                        refreshed_at = CURRENT_TIMESTAMP
                    WHERE {tbl}.bottles_loaded IS DISTINCT FROM EXCLUDED.bottles_loaded
                       OR {tbl}.bottles_discarded IS DISTINCT FROM EXCLUDED.bottles_discarded
                       OR {tbl}.distinct_lots IS DISTINCT FROM EXCLUDED.distinct_lots
                       OR {tbl}.lot_numbers IS DISTINCT FROM EXCLUDED.lot_numbers
                    RETURNING (xmax = 0) AS inserted
                    """
                ),
                {"periode": periode},
            ).fetchall()
            inserted = sum(1 for r in returned if bool(r[0]))
            updated = len(returned) - inserted
            deleted = 0
            if allow_prune and deduped:
                del_res = conn.execute(
                    text(
                        f"""
                        DELETE FROM {tbl} t
                        WHERE t.periode = :periode
                          AND NOT EXISTS (
                              SELECT 1 FROM {_TEMP_BOTTLE_TABLE} s
                              WHERE s.instrument_id = t.instrument_id
                                AND s.module_id = t.module_id
                                AND s.r_tests = t.r_tests
                          )
                        """
                    ),
                    {"periode": periode},
                )
                deleted = int(del_res.rowcount or 0)
            return inserted, updated, deleted
