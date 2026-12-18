"""Upsert recap rows into OpenLab master tables without overwriting manual names."""

from __future__ import annotations

import re

from sqlalchemy import text
from sqlalchemy.engine import Engine

from simrs_master_sync.domain.summarize import UnitMaster, WardMaster

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")

_WARD_UPSERT = """
INSERT INTO {schema}.mst_ruangan
  (kd_ruangan, nm_ruangan, nm_simrs, parent_kd_unit, aktif, sumber,
   jml_order, first_seen, last_seen, synced_at)
VALUES
  (:kd, :nm, :nm, :parent, true, 'SIMRS', :jml, :first, :last, now())
ON CONFLICT (kd_ruangan) DO UPDATE SET
  nm_simrs       = EXCLUDED.nm_simrs,
  parent_kd_unit = COALESCE({schema}.mst_ruangan.parent_kd_unit, EXCLUDED.parent_kd_unit),
  jml_order = EXCLUDED.jml_order,
  first_seen = LEAST(COALESCE({schema}.mst_ruangan.first_seen, EXCLUDED.first_seen), EXCLUDED.first_seen),
  last_seen  = GREATEST(COALESCE({schema}.mst_ruangan.last_seen, EXCLUDED.last_seen), EXCLUDED.last_seen),
  aktif     = true,
  synced_at = now()
RETURNING (xmax = 0) AS inserted
"""

_UNIT_UPSERT = """
INSERT INTO {schema}.mst_unit_lab
  (kd_unit, nm_unit, aktif, sumber, jml_order, first_seen, last_seen, synced_at)
VALUES
  (:kd, :nm, true, 'SIMRS', :jml, :first, :last, now())
ON CONFLICT (kd_unit) DO UPDATE SET
  nm_unit   = COALESCE({schema}.mst_unit_lab.nm_unit, EXCLUDED.nm_unit),
  jml_order = EXCLUDED.jml_order,
  first_seen = LEAST(COALESCE({schema}.mst_unit_lab.first_seen, EXCLUDED.first_seen), EXCLUDED.first_seen),
  last_seen  = GREATEST(COALESCE({schema}.mst_unit_lab.last_seen, EXCLUDED.last_seen), EXCLUDED.last_seen),
  aktif     = true,
  synced_at = now()
RETURNING (xmax = 0) AS inserted
"""


class MasterWriter:
    """Writes recap results into ``lis.mst_ruangan`` and ``lis.mst_unit_lab``."""

    def __init__(self, engine: Engine, *, schema: str = "lis") -> None:
        if not _VALID_SCHEMA_RE.match(schema):
            raise ValueError(f"Unsafe OpenLab schema name: {schema!r}")
        self._engine = engine
        self._schema = schema

    def tables_ready(self) -> tuple[bool, bool]:
        """Return ``(mst_ruangan_exists, mst_unit_lab_exists)``."""
        with self._engine.connect() as conn:
            row = conn.execute(
                text("SELECT to_regclass(:ward), to_regclass(:unit)"),
                {
                    "ward": f"{self._schema}.mst_ruangan",
                    "unit": f"{self._schema}.mst_unit_lab",
                },
            ).one()
        return row[0] is not None, row[1] is not None

    def migration_applied(self) -> bool:
        """True when the ward->unit hierarchy, seed unit, and seed ward are present."""
        ward_ready, unit_ready = self.tables_ready()
        if not (ward_ready and unit_ready):
            return False
        with self._engine.connect() as conn:
            has_parent = conn.execute(
                text(
                    """
                    SELECT 1 FROM information_schema.columns
                    WHERE table_schema = :schema
                      AND table_name = 'mst_ruangan'
                      AND column_name = 'parent_kd_unit'
                    """
                ),
                {"schema": self._schema},
            ).scalar()
            if not has_parent:
                return False
            seed_unit = conn.execute(
                text(f"SELECT 1 FROM {self._schema}.mst_unit_lab WHERE kd_unit = '460'")
            ).scalar()
            seed_ward = conn.execute(
                text(
                    f"SELECT 1 FROM {self._schema}.mst_ruangan "
                    "WHERE kd_ruangan = '451' AND parent_kd_unit = '460'"
                )
            ).scalar()
        return bool(seed_unit and seed_ward)

    def upsert_wards(self, rows: list[WardMaster]) -> tuple[int, int]:
        """Upsert ward rows, returning ``(inserted, updated)``."""
        sql = text(_WARD_UPSERT.format(schema=self._schema))
        inserted = updated = 0
        with self._engine.begin() as conn:
            for row in rows:
                is_new = conn.execute(
                    sql,
                    {
                        "kd": row.kode,
                        "nm": row.nama,
                        "parent": row.parent_kd_unit,
                        "jml": row.jml_order,
                        "first": row.first_seen,
                        "last": row.last_seen,
                    },
                ).scalar()
                if is_new:
                    inserted += 1
                else:
                    updated += 1
        return inserted, updated

    def upsert_units(self, rows: list[UnitMaster]) -> tuple[int, int]:
        """Upsert unit rows, returning ``(inserted, updated)``; names are never overwritten."""
        sql = text(_UNIT_UPSERT.format(schema=self._schema))
        inserted = updated = 0
        with self._engine.begin() as conn:
            for row in rows:
                is_new = conn.execute(
                    sql,
                    {
                        "kd": row.kode,
                        "nm": row.nm_unit,
                        "jml": row.jml_order,
                        "first": row.first_seen,
                        "last": row.last_seen,
                    },
                ).scalar()
                if is_new:
                    inserted += 1
                else:
                    updated += 1
        return inserted, updated

    def get_unit(self, kd_unit: str) -> dict[str, object] | None:
        """Return one master unit row, or None when the code is not stored yet."""
        with self._engine.connect() as conn:
            row = conn.execute(
                text(
                    f"""
                    SELECT kd_unit, nm_unit, jml_order, last_seen
                    FROM {self._schema}.mst_unit_lab
                    WHERE kd_unit = :kd
                    """
                ),
                {"kd": kd_unit.strip()},
            ).first()
        if row is None:
            return None
        return {
            "kd_unit": str(row[0]),
            "nm_unit": row[1],
            "jml_order": int(row[2]),
            "last_seen": row[3],
        }

    def status(self) -> dict[str, object]:
        """Return row counts, last sync time, unmapped units, and parent-child links."""
        ward_sql = text(f"SELECT COUNT(*), MAX(synced_at) FROM {self._schema}.mst_ruangan")
        unit_sql = text(f"SELECT COUNT(*), MAX(synced_at) FROM {self._schema}.mst_unit_lab")
        unknown_sql = text(
            f"""
            SELECT kd_unit, jml_order
            FROM {self._schema}.mst_unit_lab
            WHERE nm_unit IS NULL
            ORDER BY jml_order DESC, kd_unit
            LIMIT 50
            """
        )
        hierarchy_sql = text(
            f"""
            SELECT p.kd_unit, p.nm_unit, COUNT(c.kd_ruangan)::bigint
            FROM {self._schema}.mst_unit_lab p
            JOIN {self._schema}.mst_ruangan c ON c.parent_kd_unit = p.kd_unit
            GROUP BY 1, 2
            ORDER BY 3 DESC, 1
            """
        )
        orphan_sql = text(
            f"SELECT COUNT(*) FROM {self._schema}.mst_ruangan WHERE parent_kd_unit IS NULL"
        )
        with self._engine.connect() as conn:
            ward_count, ward_synced = conn.execute(ward_sql).one()
            unit_count, unit_synced = conn.execute(unit_sql).one()
            unknown = conn.execute(unknown_sql).fetchall()
            hierarchy = conn.execute(hierarchy_sql).fetchall()
            orphan_wards = conn.execute(orphan_sql).scalar()
        return {
            "ruangan": int(ward_count),
            "unit": int(unit_count),
            "last_synced": max(
                [dt for dt in (ward_synced, unit_synced) if dt is not None],
                default=None,
            ),
            "unknown_units": [(str(r[0]), int(r[1])) for r in unknown],
            "hierarchy": [
                (str(r[0]), r[1], int(r[2])) for r in hierarchy
            ],
            "orphan_wards": int(orphan_wards or 0),
        }
