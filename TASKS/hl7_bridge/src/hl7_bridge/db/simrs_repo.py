"""Parameterized batch repository for the SIMRS ``bridging_lis`` PostgreSQL database."""

from __future__ import annotations

import re
from collections import defaultdict
from collections.abc import Sequence
from datetime import date, datetime

from sqlalchemy import bindparam, text
from sqlalchemy.engine import Engine

from hl7_bridge.domain.models import (
    LabOrder,
    OrderItem,
    normalize_norm,
    resolve_lab_unit,
)

_EXCLUDED_SERVICE_UNITS = ("101130101", "101070201")
_VALID_IDENT_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def _parse_datetime(value: object, *, fallback: datetime | None = None) -> datetime | None:
    if value is None:
        return fallback
    if isinstance(value, datetime):
        if value.tzinfo is not None:
            return value.astimezone().replace(tzinfo=None)
        return value
    if isinstance(value, date):
        return datetime(value.year, value.month, value.day)
    raw = str(value).strip()
    if not raw or raw == "None":
        return fallback
    for fmt in (
        "%Y-%m-%d %H:%M:%S.%f",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%dT%H:%M:%S.%f",
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%d",
        "%Y%m%d%H%M%S",
        "%d/%m/%Y %H:%M:%S",
    ):
        try:
            return datetime.strptime(raw, fmt)
        except ValueError:
            continue
    raise ValueError(f"Unsupported datetime format from SIMRS: {raw!r}")


def _parse_date(value: object) -> date | None:
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    raw = str(value).strip()
    if not raw or raw in ("None", "-", "0000-00-00"):
        return None
    for fmt in ("%Y-%m-%d", "%Y%m%d", "%d/%m/%Y"):
        try:
            return datetime.strptime(raw[:10], fmt).date()
        except ValueError:
            continue
    return None


def _clean_str(value: object, default: str = "-") -> str:
    if value is None:
        return default
    text_val = str(value).strip()
    if text_val in ("", "None"):
        return default
    return text_val


class SimrsRepo:
    """Reads active and cancelled laboratory orders in batches without N+1 queries."""

    def __init__(
        self,
        engine: Engine,
        *,
        schema: str = "bridging_lis",
        cancel_table: str = "ordered_item",
    ) -> None:
        if not _VALID_IDENT_RE.match(schema):
            raise ValueError(f"Invalid SIMRS schema name: {schema!r}")
        if not _VALID_IDENT_RE.match(cancel_table):
            raise ValueError(f"Invalid SIMRS cancel table name: {cancel_table!r}")
        self._engine = engine
        self._schema = schema
        self._cancel_table = cancel_table

    def _tbl(self, name: str) -> str:
        return f"{self._schema}.{name}"

    def fetch_changed_order_refs(
        self,
        watermark_ts: datetime,
        watermark_tiebreaker: str,
        limit: int,
        *,
        cancelled: bool = False,
    ) -> list[tuple[str, datetime]]:
        """Return ordered ``(no_pendaftaran, max_sysdatetime)`` refs after the watermark."""
        item_table = self._cancel_table if cancelled else "ordered_item"
        sts_delete = "1" if cancelled else "0"

        sql = text(
            f"""
            SELECT
                rm.visite_number_reference AS no_pendaftaran,
                MAX(oi.sysdatetime) AS max_sysdatetime
            FROM {self._tbl(item_table)} oi
            INNER JOIN {self._tbl("registration_mapping")} rm
                ON rm.order_number = oi.order_number
            INNER JOIN {self._tbl("registration")} r
                ON r.order_number = oi.order_number
            WHERE oi.sts_delete = :sts_delete
              AND oi.sysdatetime >= :wm_ts
              AND rm.visite_number_reference IS NOT NULL
              AND COALESCE(CAST(r.service_unit_id AS TEXT), '') NOT IN :excluded_units
            GROUP BY rm.visite_number_reference
            HAVING MAX(oi.sysdatetime) > :wm_ts
                OR (MAX(oi.sysdatetime) = :wm_ts AND rm.visite_number_reference > :wm_tie)
            ORDER BY MAX(oi.sysdatetime) ASC, rm.visite_number_reference ASC
            LIMIT :batch_limit
            """
        ).bindparams(bindparam("excluded_units", expanding=True))

        with self._engine.connect() as conn:
            rows = conn.execute(
                sql,
                {
                    "sts_delete": sts_delete,
                    "wm_ts": watermark_ts,
                    "wm_tie": watermark_tiebreaker,
                    "excluded_units": list(_EXCLUDED_SERVICE_UNITS),
                    "batch_limit": int(limit),
                },
            ).fetchall()

        refs: list[tuple[str, datetime]] = []
        for row in rows:
            no_reg = _clean_str(row[0], default="")
            sys_dt = _parse_datetime(row[1])
            if no_reg and sys_dt is not None:
                refs.append((no_reg, sys_dt))
        return refs

    def fetch_orders_by_reg_nos(
        self,
        reg_nos: Sequence[str],
        *,
        cancelled: bool = False,
        watermark_map: dict[str, datetime] | None = None,
    ) -> list[LabOrder]:
        """Fetch full :class:`LabOrder` objects for ``reg_nos`` using exactly 2 SQL queries."""
        cleaned_regs = [str(r).strip() for r in reg_nos if str(r).strip()]
        if not cleaned_regs:
            return []

        header_sql = text(
            f"""
            SELECT
                rm.visite_number_reference AS no_pendaftaran,
                rm.patient_id_string AS patient_id,
                d.patient_name AS patient_name,
                d.gender_id AS gender_id,
                d.date_of_birth AS date_of_birth,
                d.patient_address AS patient_address,
                d.city_name AS city_name,
                d.phone_number AS phone_number,
                d.email AS email,
                rm.service_unit_id AS rm_service_unit_id,
                r.ward_id AS ward_id,
                r.ward_name AS ward_name,
                r.doctor_id AS doctor_id,
                r.doctor_name AS doctor_name,
                r.order_datetime AS order_datetime,
                r.diagnosa AS diagnosa,
                r.guarantor_name AS guarantor_name,
                r.visit_number AS visit_number,
                r.order_number AS order_number
            FROM {self._tbl("registration")} r
            LEFT JOIN {self._tbl("demographics")} d
                ON d.patient_id = r.patient_id
            LEFT JOIN {self._tbl("registration_mapping")} rm
                ON r.order_number = rm.order_number
            WHERE d.patient_name IS NOT NULL
              AND rm.visite_number_reference IN :reg_nos
            """
        ).bindparams(bindparam("reg_nos", expanding=True))

        item_table = self._cancel_table if cancelled else "ordered_item"
        sts_delete = "1" if cancelled else "0"
        item_dt_col = (
            "oi.order_item_datetime"
            if (not cancelled or self._cancel_table == "ordered_item")
            else "NULL AS order_item_datetime"
        )

        item_sql = text(
            f"""
            SELECT
                rm.visite_number_reference AS no_pendaftaran,
                oi.order_item_id AS order_item_id,
                oi.order_item_name AS order_item_name,
                {item_dt_col},
                oi.sysdatetime AS sysdatetime
            FROM {self._tbl(item_table)} oi
            INNER JOIN {self._tbl("registration_mapping")} rm
                ON rm.order_number = oi.order_number
            WHERE rm.visite_number_reference IN :reg_nos
              AND oi.sts_delete = :sts_delete
            ORDER BY oi.sysdatetime ASC, oi.order_item_id ASC
            """
        ).bindparams(bindparam("reg_nos", expanding=True))

        with self._engine.connect() as conn:
            header_rows = conn.execute(header_sql, {"reg_nos": cleaned_regs}).mappings().all()
            item_rows = (
                conn.execute(
                    item_sql,
                    {"reg_nos": cleaned_regs, "sts_delete": sts_delete},
                )
                .mappings()
                .all()
            )

        headers_by_reg: dict[str, dict[str, object]] = {}
        for row in header_rows:
            reg = _clean_str(row["no_pendaftaran"], default="")
            if reg and reg not in headers_by_reg:
                headers_by_reg[reg] = dict(row)

        items_by_reg: dict[str, list[OrderItem]] = defaultdict(list)
        seen_item_keys: set[tuple[str, str]] = set()
        max_sys_by_reg: dict[str, datetime] = {}

        for row in item_rows:
            reg = _clean_str(row["no_pendaftaran"], default="")
            kode = _clean_str(row["order_item_id"], default="")
            nama = _clean_str(row["order_item_name"], default="-")
            if not reg or not kode:
                continue

            sys_dt = _parse_datetime(row["sysdatetime"])
            if sys_dt is not None:
                prev_max = max_sys_by_reg.get(reg)
                if prev_max is None or sys_dt > prev_max:
                    max_sys_by_reg[reg] = sys_dt

            dedup_key = (reg, kode)
            if dedup_key in seen_item_keys:
                continue
            seen_item_keys.add(dedup_key)

            tgl_tind = _parse_datetime(row["order_item_datetime"])
            items_by_reg[reg].append(
                OrderItem(
                    kode_tindakan=kode,
                    nama_tindakan=nama,
                    tgl_tindakan=tgl_tind,
                    sysdatetime=sys_dt,
                )
            )

        orders: list[LabOrder] = []
        seen_order_regs: set[str] = set()
        for reg in cleaned_regs:
            if reg in seen_order_regs:
                continue
            seen_order_regs.add(reg)

            hdr = headers_by_reg.get(reg)
            items = items_by_reg.get(reg)
            if hdr is None or not items:
                continue

            kd_poli, nm_poli = resolve_lab_unit(hdr["rm_service_unit_id"])

            addr_parts = [
                part
                for part in (
                    _clean_str(hdr["patient_address"], default=""),
                    _clean_str(hdr["city_name"], default=""),
                )
                if part
            ]
            alamat = " ".join(addr_parts) if addr_parts else "-"

            order_dt = _parse_datetime(hdr["order_datetime"], fallback=datetime.now())
            assert order_dt is not None

            gender_raw = hdr["gender_id"]
            gender_id = str(gender_raw).strip() if gender_raw is not None else None

            watermark_ts = (
                watermark_map.get(reg)
                if watermark_map and reg in watermark_map
                else max_sys_by_reg.get(reg)
            )

            orders.append(
                LabOrder(
                    no_pendaftaran=reg,
                    norm=normalize_norm(hdr["patient_id"], reg),
                    nama_pasien=_clean_str(hdr["patient_name"]),
                    gender_id=gender_id,
                    tanggal_lahir=_parse_date(hdr["date_of_birth"]),
                    alamat=alamat,
                    no_hp=_clean_str(hdr["phone_number"]),
                    email=_clean_str(hdr["email"], default=""),
                    kd_poli=kd_poli,
                    nm_poli=nm_poli,
                    ward_id=_clean_str(hdr["ward_id"]),
                    ward_name=_clean_str(hdr["ward_name"]),
                    kode_dokter_pengirim=_clean_str(hdr["doctor_id"]),
                    nama_dokter_pengirim=_clean_str(hdr["doctor_name"]),
                    diagnosa=_clean_str(hdr["diagnosa"]),
                    cara_bayar=_clean_str(hdr["guarantor_name"]),
                    order_datetime=order_dt,
                    visit_number=_clean_str(hdr["visit_number"], default=""),
                    order_number=_clean_str(hdr["order_number"], default=""),
                    no_urut_lab="-",
                    max_item_sysdatetime=watermark_ts,
                    items=items,
                )
            )

        return orders
