"""Read-only recap queries against SIMRS ``bridging_lis``."""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import text
from sqlalchemy.engine import Engine

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


@dataclass(frozen=True, slots=True)
class RecapRow:
    """One ``(kode, nama)`` aggregate row returned by a recap query."""

    kode: str
    nama: str
    jml_order: int
    first_seen: datetime | None
    last_seen: datetime | None


@dataclass(frozen=True, slots=True)
class WardUnitRow:
    """Orders of one ward handled by one lab unit (used to derive the parent)."""

    ward_kode: str
    unit_kode: str
    jml_order: int


@dataclass(frozen=True, slots=True)
class UnitContextRow:
    """Order distribution of one unit code per registration unit + ward."""

    reg_unit: str
    ward_id: str
    ward_name: str
    jml_order: int
    first_seen: datetime | None
    last_seen: datetime | None


@dataclass(frozen=True, slots=True)
class UnitContext:
    """Total orders and breakdown used to identify an unmapped unit code."""

    kd_unit: str
    total_orders: int
    rows: list[UnitContextRow]


@dataclass(frozen=True, slots=True)
class CountRow:
    """A label and its order count used in unit-identification breakdowns."""

    label: str
    jml_order: int


def _validated(schema: str) -> str:
    if not _VALID_SCHEMA_RE.match(schema):
        raise ValueError(f"Unsafe SIMRS schema name: {schema!r}")
    return schema


def fetch_ward_rows(
    engine: Engine,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
) -> list[RecapRow]:
    """Recap ``registration.ward_id`` + ``ward_name`` with usage statistics."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT
            BTRIM(r.ward_id::text) AS kode,
            BTRIM(r.ward_name)     AS nama,
            COUNT(*)::bigint       AS jml_order,
            MIN(r.order_datetime)  AS first_seen,
            MAX(r.order_datetime)  AS last_seen
        FROM {schema}.registration r
        WHERE r.ward_id IS NOT NULL
          AND BTRIM(COALESCE(r.ward_name, '')) <> ''
          {since_sql}
        GROUP BY 1, 2
        """
    )
    params = {"since": since} if since is not None else {}
    with engine.connect() as conn:
        rows = conn.execute(sql, params).fetchall()
    return [
        RecapRow(
            kode=str(row[0]),
            nama=str(row[1]),
            jml_order=int(row[2]),
            first_seen=row[3],
            last_seen=row[4],
        )
        for row in rows
    ]


def fetch_ward_unit_pairs(
    engine: Engine,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
) -> list[WardUnitRow]:
    """Recap ward x lab-unit order counts to derive ``mst_ruangan.parent_kd_unit``."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT
            BTRIM(r.ward_id::text)          AS ward_kode,
            BTRIM(rm.service_unit_id::text) AS unit_kode,
            COUNT(*)::bigint                AS jml_order
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE r.ward_id IS NOT NULL
          AND BTRIM(r.ward_id::text) <> ''
          AND rm.service_unit_id IS NOT NULL
          AND BTRIM(rm.service_unit_id::text) <> ''
          {since_sql}
        GROUP BY 1, 2
        """
    )
    params = {"since": since} if since is not None else {}
    with engine.connect() as conn:
        rows = conn.execute(sql, params).fetchall()
    return [
        WardUnitRow(
            ward_kode=str(row[0]),
            unit_kode=str(row[1]),
            jml_order=int(row[2]),
        )
        for row in rows
    ]


def fetch_unit_rows(
    engine: Engine,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
) -> list[RecapRow]:
    """Recap ``registration_mapping.service_unit_id`` with usage statistics (no name in SIMRS)."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT
            BTRIM(rm.service_unit_id::text) AS kode,
            ''::text                       AS nama,
            COUNT(*)::bigint               AS jml_order,
            MIN(r.order_datetime)          AS first_seen,
            MAX(r.order_datetime)          AS last_seen
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id IS NOT NULL
          AND BTRIM(rm.service_unit_id::text) <> ''
          {since_sql}
        GROUP BY 1
        """
    )
    params = {"since": since} if since is not None else {}
    with engine.connect() as conn:
        rows = conn.execute(sql, params).fetchall()
    return [
        RecapRow(
            kode=str(row[0]),
            nama=str(row[1]),
            jml_order=int(row[2]),
            first_seen=row[3],
            last_seen=row[4],
        )
        for row in rows
    ]


def fetch_unit_context(
    engine: Engine,
    kd_unit: str,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
    limit: int = 25,
) -> UnitContext:
    """Recap where one ``service_unit_id`` is used (registration unit + ward)."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    total_sql = text(
        f"""
        SELECT COUNT(*)::bigint
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          {since_sql}
        """
    )
    detail_sql = text(
        f"""
        SELECT
            COALESCE(BTRIM(r.service_unit_id::text), '') AS reg_unit,
            COALESCE(BTRIM(r.ward_id::text), '')         AS ward_id,
            COALESCE(BTRIM(r.ward_name), '')             AS ward_name,
            COUNT(*)::bigint                             AS jml_order,
            MIN(r.order_datetime)                        AS first_seen,
            MAX(r.order_datetime)                        AS last_seen
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          {since_sql}
        GROUP BY 1, 2, 3
        ORDER BY 4 DESC, 1, 2, 3
        LIMIT :limit
        """
    )
    params: dict[str, object] = {"kd": str(kd_unit).strip()}
    if since is not None:
        params["since"] = since
    with engine.connect() as conn:
        total = int(conn.execute(total_sql, params).scalar() or 0)
        rows = conn.execute(detail_sql, {**params, "limit": max(int(limit), 1)}).fetchall()
    return UnitContext(
        kd_unit=str(kd_unit).strip(),
        total_orders=total,
        rows=[
            UnitContextRow(
                reg_unit=str(row[0]),
                ward_id=str(row[1]),
                ward_name=str(row[2]),
                jml_order=int(row[3]),
                first_seen=row[4],
                last_seen=row[5],
            )
            for row in rows
        ],
    )


def _count_rows(rows) -> list[CountRow]:
    return [CountRow(label=str(row[0]), jml_order=int(row[1])) for row in rows]


def fetch_unit_top_items(
    engine: Engine,
    kd_unit: str,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
    limit: int = 10,
) -> list[CountRow]:
    """Top non-deleted ordered items for one unit code."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT BTRIM(oi.order_item_name) AS label, COUNT(*)::bigint AS jml
        FROM {schema}.ordered_item oi
        JOIN {schema}.registration_mapping rm ON rm.order_number = oi.order_number
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          AND oi.sts_delete = :sts_delete
          AND BTRIM(COALESCE(oi.order_item_name, '')) <> ''
          {since_sql}
        GROUP BY 1
        ORDER BY 2 DESC, 1
        LIMIT :limit
        """
    )
    params: dict[str, object] = {
        "kd": str(kd_unit).strip(),
        "sts_delete": "0",
        "limit": max(int(limit), 1),
    }
    if since is not None:
        params["since"] = since
    with engine.connect() as conn:
        return _count_rows(conn.execute(sql, params).fetchall())


def fetch_unit_top_doctors(
    engine: Engine,
    kd_unit: str,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
    limit: int = 10,
) -> list[CountRow]:
    """Top ordering doctors for one unit code."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT BTRIM(COALESCE(r.doctor_id::text, '') || ' ' || COALESCE(r.doctor_name, '')) AS label,
               COUNT(*)::bigint AS jml
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          AND BTRIM(COALESCE(r.doctor_id::text, '') || ' ' || COALESCE(r.doctor_name, '')) <> ''
          {since_sql}
        GROUP BY 1
        ORDER BY 2 DESC, 1
        LIMIT :limit
        """
    )
    params: dict[str, object] = {"kd": str(kd_unit).strip(), "limit": max(int(limit), 1)}
    if since is not None:
        params["since"] = since
    with engine.connect() as conn:
        return _count_rows(conn.execute(sql, params).fetchall())


def fetch_unit_top_guarantors(
    engine: Engine,
    kd_unit: str,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
    limit: int = 5,
) -> list[CountRow]:
    """Top guarantors (BPJS/umum/etc.) for one unit code."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT COALESCE(NULLIF(BTRIM(r.guarantor_name), ''), '(kosong)') AS label,
               COUNT(*)::bigint AS jml
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          {since_sql}
        GROUP BY 1
        ORDER BY 2 DESC, 1
        LIMIT :limit
        """
    )
    params: dict[str, object] = {"kd": str(kd_unit).strip(), "limit": max(int(limit), 1)}
    if since is not None:
        params["since"] = since
    with engine.connect() as conn:
        return _count_rows(conn.execute(sql, params).fetchall())


def fetch_unit_monthly(
    engine: Engine,
    kd_unit: str,
    *,
    schema: str = "bridging_lis",
    since: datetime | None = None,
) -> list[CountRow]:
    """Order count per month (``YYYY-MM``) for one unit code."""
    schema = _validated(schema)
    since_sql = "AND r.order_datetime >= :since" if since is not None else ""
    sql = text(
        f"""
        SELECT to_char(date_trunc('month', r.order_datetime), 'YYYY-MM') AS label,
               COUNT(*)::bigint AS jml
        FROM {schema}.registration_mapping rm
        JOIN {schema}.registration r ON r.order_number = rm.order_number
        WHERE rm.service_unit_id::text = :kd
          {since_sql}
        GROUP BY 1
        ORDER BY 1
        """
    )
    params: dict[str, object] = {"kd": str(kd_unit).strip()}
    if since is not None:
        params["since"] = since
    with engine.connect() as conn:
        return _count_rows(conn.execute(sql, params).fetchall())
