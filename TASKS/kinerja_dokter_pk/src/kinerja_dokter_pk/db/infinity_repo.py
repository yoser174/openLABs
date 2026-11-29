"""Strictly read-only Cobas Infinity query repository for doctor validation sync."""

from __future__ import annotations

import time
from collections.abc import Sequence
from datetime import date, datetime, time as dt_time, timedelta
from typing import Any

import structlog

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.db.infinity_client import InfinityReadOnlyClient
from kinerja_dokter_pk.models import OrderDemoInfo, RawDoctorValidationRow


def clean_str(value: object) -> str:
    if value is None:
        return ""
    return str(value).strip()


def _clean_opt(value: object) -> str | None:
    s = clean_str(value)
    return s or None


def _to_int(value: object, default: int = 0) -> int:
    if value is None or isinstance(value, bool):
        return default
    if isinstance(value, int):
        return value
    s = str(value).strip()
    if not s:
        return default
    try:
        return int(float(s))
    except ValueError:
        return default


def parse_ts_datetime(value: object) -> datetime | None:
    """Parse Infinity ``TS_TSDateTime`` (14-digit compact or ISO) into naive datetime."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.replace(tzinfo=None)
    if isinstance(value, date):
        return datetime(value.year, value.month, value.day)

    text_val = str(value).strip()
    if not text_val:
        return None
    if text_val.isdigit() and len(text_val) == 14:
        return datetime.strptime(text_val, "%Y%m%d%H%M%S")
    if text_val.isdigit() and len(text_val) == 8:
        return datetime.strptime(text_val, "%Y%m%d")

    for fmt in (
        "%Y-%m-%d %H:%M:%S.%f",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%dT%H:%M:%S.%f",
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%d",
    ):
        try:
            return datetime.strptime(text_val, fmt)
        except ValueError:
            continue
    return None


def combine_val_datetime(val_date: object, val_hour: object) -> datetime | None:
    """Combine Infinity ``ValDate`` + ``ValHour`` into a naive ``datetime``."""
    if val_date is None:
        return None
    if isinstance(val_date, datetime):
        d = val_date.date()
    elif isinstance(val_date, date):
        d = val_date
    else:
        parsed = parse_ts_datetime(val_date)
        if parsed is None:
            return None
        d = parsed.date()

    t = dt_time(0, 0, 0)
    if val_hour is None:
        pass
    elif isinstance(val_hour, dt_time):
        t = val_hour.replace(tzinfo=None, microsecond=0)
    elif isinstance(val_hour, datetime):
        t = val_hour.time().replace(tzinfo=None, microsecond=0)
    elif isinstance(val_hour, timedelta):
        secs = max(0, min(86399, int(val_hour.total_seconds())))
        h, rem = divmod(secs, 3600)
        m, s = divmod(rem, 60)
        t = dt_time(h, m, s)
    elif isinstance(val_hour, int) and not isinstance(val_hour, bool):
        secs = max(0, min(86399, val_hour))
        h, rem = divmod(secs, 3600)
        m, s = divmod(rem, 60)
        t = dt_time(h, m, s)
    else:
        hour_str = str(val_hour).strip()
        if hour_str:
            for fmt in ("%H:%M:%S.%f", "%H:%M:%S", "%H:%M"):
                try:
                    t = datetime.strptime(hour_str, fmt).time().replace(microsecond=0)
                    break
                except ValueError:
                    continue
            else:
                if hour_str.isdigit():
                    secs = max(0, min(86399, int(hour_str)))
                    h, rem = divmod(secs, 3600)
                    m, s = divmod(rem, 60)
                    t = dt_time(h, m, s)

    return datetime.combine(d, t)


def _format_ts_param(dt: datetime, *, compact: bool) -> str:
    if compact:
        return dt.strftime("%Y%m%d%H%M%S")
    if dt.microsecond:
        return dt.strftime("%Y-%m-%d %H:%M:%S.%f").rstrip("0").rstrip(".")
    return dt.strftime("%Y-%m-%d %H:%M:%S")


def _is_compact_ts_value(value: object) -> bool:
    if not isinstance(value, str):
        return False
    s = value.strip()
    return len(s) == 14 and s.isdigit()


def _quote_in_item(val: str) -> str:
    cleaned = val.strip()
    if cleaned.isdigit():
        return cleaned
    return "'" + cleaned.replace("'", "''") + "'"


def _chunked(items: Sequence[str], size: int) -> list[list[str]]:
    step = max(int(size), 1)
    return [list(items[i : i + step]) for i in range(0, len(items), step)]


class InfinityDoctorValidationRepo:
    """High-speed read-only repository for Cobas Infinity doctor validation deltas."""

    # Source wiring overridable by subclasses (e.g. microbiology validations).
    _ts_probe_table: str = "SQLUser.tResults"
    _source_from: str = "SQLUser.tResults r"
    _source_join: str = "INNER JOIN SQLUser.tOrderTests ot ON ot.ID = r.rOrderTests"
    _val_date_col: str = "r.ValDate"
    _val_hour_col: str = "r.ValHour"
    _val_user_col: str = "r.ValUser"
    _register_floor_col: str | None = "r.RegisterDate"

    def __init__(self, client: InfinityReadOnlyClient, settings: Settings) -> None:
        self._client = client
        self._settings = settings
        self._log = structlog.get_logger("infinity_repo")
        self._doctor_catalog: dict[str, str] = {}
        self._doctor_catalog_loaded_at: float = 0.0
        self.last_fetch_hit_limit: bool = False
        if settings.infinity_ts_format == "compact":
            self._compact_ts_literals: bool | None = True
        elif settings.infinity_ts_format == "iso":
            self._compact_ts_literals = False
        else:
            self._compact_ts_literals = None

    def _nolock(self) -> str:
        return "%NOLOCK " if self._settings.infinity_nolock else ""

    def _noindex(self) -> str:
        return "%NOINDEX " if self._settings.infinity_noindex_hints else ""

    def _ensure_ts_format_detected(self) -> bool:
        if self._compact_ts_literals is not None:
            return self._compact_ts_literals
        sql = (
            f"SELECT {self._nolock()}TOP 1 TS_TSDateTime "
            f"FROM {self._ts_probe_table} "
            "WHERE TS_TSDateTime IS NOT NULL"
        )
        rows = self._client.fetch_all(sql)
        if rows and rows[0] and rows[0][0] is not None:
            compact = _is_compact_ts_value(rows[0][0])
            self._compact_ts_literals = compact
            self._log.info(
                "Detected Infinity TS_TSDateTime format",
                compact=compact,
                sample=str(rows[0][0]),
            )
            return compact
        self._compact_ts_literals = False
        return False

    def get_doctor_names(self, *, force_refresh: bool = False) -> dict[str, str]:
        """Load cached ``ValueCode -> Description`` for ``rDemographics = 115``."""
        now = time.monotonic()
        if (
            not force_refresh
            and self._doctor_catalog
            and (now - self._doctor_catalog_loaded_at) < self._settings.catalog_cache_ttl_sec
        ):
            return self._doctor_catalog

        sql = (
            f"SELECT {self._nolock()}ValueCode, Description "
            "FROM SQLUser.tDemographicValues "
            "WHERE rDemographics = ?"
        )
        rows = self._client.fetch_all(sql, (self._settings.demographic_doctor_id,))
        catalog: dict[str, str] = {}
        for row in rows:
            code = clean_str(row[0])
            desc = clean_str(row[1])
            if code and desc:
                catalog[code] = desc
        self._doctor_catalog = catalog
        self._doctor_catalog_loaded_at = now
        return self._doctor_catalog

    def build_delta_query(
        self,
        *,
        limit: int,
        register_floor: date | None,
        extra_clauses: Sequence[str],
        order_by: str,
        register_ceiling: date | None = None,
    ) -> str:
        noindex = self._noindex()
        top_n = max(int(limit), 1)
        clauses: list[str] = []
        floor_col = self._register_floor_col
        if floor_col is not None:
            if register_floor is not None:
                clauses.append(f"{floor_col} >= ?")
            if register_ceiling is not None:
                clauses.append(f"{floor_col} <= ?")
        clauses.extend(extra_clauses)
        clauses.extend(
            [
                f"{noindex}{self._val_date_col} IS NOT NULL",
                f"{noindex}ot.ExtTestID IS NOT NULL",
                f"{noindex}o.ExtSampleID IS NOT NULL",
            ]
        )
        where_sql = " AND ".join(clauses)
        return (
            f"SELECT {self._nolock()}TOP {top_n} "
            "r.ID, "
            "o.ID1, "
            "o.ExtSampleID, "
            "ot.ExtTestID, "
            f"{self._val_date_col}, "
            f"{self._val_hour_col}, "
            f"{self._val_user_col}, "
            "r.TS_TSDateTime "
            f"FROM {self._source_from} "
            f"{self._source_join} "
            "INNER JOIN SQLUser.tOrders o      ON o.ID = ot.rOrders "
            f"WHERE {where_sql} "
            f"ORDER BY {order_by}"
        )

    def _run_delta_query(
        self,
        *,
        limit: int,
        register_floor: date | None,
        extra_clauses: Sequence[str],
        extra_params: Sequence[object],
        order_by: str,
        register_ceiling: date | None = None,
    ) -> list[RawDoctorValidationRow]:
        sql = self.build_delta_query(
            limit=limit,
            register_floor=register_floor,
            register_ceiling=register_ceiling,
            extra_clauses=extra_clauses,
            order_by=order_by,
        )
        params: list[object] = []
        if self._register_floor_col is not None:
            if register_floor is not None:
                params.append(register_floor.strftime("%Y-%m-%d"))
            if register_ceiling is not None:
                params.append(register_ceiling.strftime("%Y-%m-%d"))
        params.extend(extra_params)

        raw_rows = self._client.fetch_all(sql, params)
        out: list[RawDoctorValidationRow] = []
        for row in raw_rows:
            ts_val = parse_ts_datetime(row[7]) if len(row) > 7 else None
            out.append(
                RawDoctorValidationRow(
                    result_id=_to_int(row[0], 0),
                    order_id=clean_str(row[1]),
                    ext_sample_id=clean_str(row[2]),
                    ext_test_id=clean_str(row[3]),
                    val_date=combine_val_datetime(row[4], row[5]),
                    val_hour=row[5],
                    val_user=clean_str(row[6]),
                    ts_datetime=ts_val,
                )
            )
        return out

    def fetch_delta(
        self,
        watermark_ts: datetime,
        watermark_id: int,
        limit: int,
        *,
        until_ts: datetime | None = None,
        today: date | None = None,
    ) -> list[RawDoctorValidationRow]:
        """Fetch validated Infinity results ordered monotonically by ``(TS_TSDateTime, ID)``.

        When catching up over a multi-week backlog (such as Jan 1 YTD backfill),
        ``index_window_days`` splits the ``IdxRegisterDate`` scan into bounded
        ``[floor, ceiling]`` date slices paired with matching ``TS_TSDateTime <= ceiling``
        bounds so Caché stays fast and never skips late-validated samples.
        """
        self.last_fetch_hit_limit = False
        if until_ts is not None and watermark_ts > until_ts:
            return []

        compact = self._ensure_ts_format_detected()
        lookback = int(self._settings.index_lookback_days)
        window_days = int(self._settings.index_window_days)
        horizon_date = until_ts.date() if until_ts is not None else (today or date.today())

        def _is_after(r: RawDoctorValidationRow, floor_ts: datetime, floor_id: int) -> bool:
            if r.ts_datetime is None:
                return True
            if r.ts_datetime > floor_ts:
                return True
            return r.ts_datetime == floor_ts and r.result_id > floor_id

        cur_ts_floor = watermark_ts
        cur_id_floor = watermark_id
        cur_floor = watermark_ts.date() - timedelta(days=lookback) if lookback > 0 else None
        cur_ceiling = watermark_ts.date() + timedelta(days=window_days) if window_days > 0 else None

        while True:
            if until_ts is not None and cur_ts_floor > until_ts:
                self.last_fetch_hit_limit = False
                return []

            bounded = bool(cur_ceiling is not None and cur_ceiling < horizon_date)
            if bounded and cur_ceiling is not None:
                query_reg_ceiling: date | None = cur_ceiling
                window_ts_ceiling: datetime | None = datetime.combine(cur_ceiling, dt_time(23, 59, 59))
                if until_ts is not None and until_ts < window_ts_ceiling:
                    window_ts_ceiling = until_ts
            else:
                query_reg_ceiling = until_ts.date() if until_ts is not None else None
                window_ts_ceiling = until_ts

            ts_floor_lit = _format_ts_param(cur_ts_floor, compact=compact)
            extra_clauses = ["r.TS_TSDateTime >= ?"]
            extra_params: list[object] = [ts_floor_lit]
            if window_ts_ceiling is not None:
                extra_clauses.append("r.TS_TSDateTime <= ?")
                extra_params.append(_format_ts_param(window_ts_ceiling, compact=compact))

            rows = self._run_delta_query(
                limit=limit,
                register_floor=cur_floor,
                register_ceiling=query_reg_ceiling,
                extra_clauses=extra_clauses,
                extra_params=extra_params,
                order_by="r.TS_TSDateTime ASC, r.ID ASC",
            )

            filtered = [
                r
                for r in rows
                if _is_after(r, cur_ts_floor, cur_id_floor)
                and (
                    window_ts_ceiling is None
                    or r.ts_datetime is None
                    or r.ts_datetime <= window_ts_ceiling
                )
            ]
            if filtered:
                self.last_fetch_hit_limit = (len(rows) >= limit) or bounded
                return filtered

            # Tiebreaker when more than `limit` rows share the exact same watermark second
            if len(rows) >= limit:
                tie_rows = self._run_delta_query(
                    limit=limit,
                    register_floor=cur_floor,
                    register_ceiling=query_reg_ceiling,
                    extra_clauses=["r.TS_TSDateTime = ?", "r.ID > ?"],
                    extra_params=[ts_floor_lit, cur_id_floor],
                    order_by="r.ID ASC",
                )
                hit_limit = len(tie_rows) >= limit
                remaining = limit - len(tie_rows)
                if remaining > 0:
                    next_clauses = ["r.TS_TSDateTime > ?"]
                    next_params: list[object] = [ts_floor_lit]
                    if window_ts_ceiling is not None:
                        next_clauses.append("r.TS_TSDateTime <= ?")
                        next_params.append(_format_ts_param(window_ts_ceiling, compact=compact))
                    next_rows = self._run_delta_query(
                        limit=remaining,
                        register_floor=cur_floor,
                        register_ceiling=query_reg_ceiling,
                        extra_clauses=next_clauses,
                        extra_params=next_params,
                        order_by="r.TS_TSDateTime ASC, r.ID ASC",
                    )
                    hit_limit = hit_limit or len(next_rows) >= remaining
                    tie_rows.extend(
                        r
                        for r in next_rows
                        if _is_after(r, cur_ts_floor, cur_id_floor)
                        and (
                            window_ts_ceiling is None
                            or r.ts_datetime is None
                            or r.ts_datetime <= window_ts_ceiling
                        )
                    )
                if tie_rows:
                    self.last_fetch_hit_limit = hit_limit or bounded
                    return tie_rows

            if not bounded or cur_ceiling is None:
                self.last_fetch_hit_limit = False
                return []

            # Quiet window with 0 new rows before `horizon_date`: advance directly to next slice
            next_day = cur_ceiling + timedelta(days=1)
            cur_ts_floor = datetime.combine(next_day, dt_time(0, 0, 0))
            cur_id_floor = 0
            cur_floor = next_day - timedelta(days=lookback) if lookback > 0 else None
            cur_ceiling = cur_ceiling + timedelta(days=window_days)

    def fetch_order_demographics(
        self,
        order_ids: Sequence[str],
    ) -> dict[str, OrderDemoInfo]:
        """Batch fetch ``tOrderDemographics`` (doctor ID 115 & required IDs 123/124) without correlated subqueries."""
        unique_orders = sorted({clean_str(oid) for oid in order_ids if clean_str(oid)})
        if not unique_orders:
            return {}

        doc_id = self._settings.demographic_doctor_id.strip()
        req_ids = set(self._settings.parsed_required_demo_ids())
        all_demo_ids = sorted({doc_id, *req_ids} - {""})
        if not all_demo_ids:
            return {}

        demo_in = ", ".join(_quote_in_item(d) for d in all_demo_ids)
        doc_codes: dict[str, str] = {}
        present_map: dict[str, set[str]] = {}

        for chunk in _chunked(unique_orders, self._settings.demo_chunk_size):
            ord_in = ", ".join(_quote_in_item(o) for o in chunk)
            sql = (
                f"SELECT {self._nolock()}rOrders, rDemographics, CodifiedCode, FreeText "
                "FROM SQLUser.tOrderDemographics "
                f"WHERE rOrders IN ({ord_in}) "
                f"AND rDemographics IN ({demo_in})"
            )
            for row in self._client.fetch_all(sql):
                oid = clean_str(row[0])
                did = clean_str(row[1])
                codified = _clean_opt(row[2])
                free_text = _clean_opt(row[3])
                if not oid or not did:
                    continue
                if did == doc_id:
                    code_val = codified or free_text
                    if code_val and oid not in doc_codes:
                        doc_codes[oid] = code_val
                if did in req_ids and (free_text is not None or codified is not None):
                    present_map.setdefault(oid, set()).add(did)

        out: dict[str, OrderDemoInfo] = {}
        for oid in unique_orders:
            out[oid] = OrderDemoInfo(
                doctor_code=doc_codes.get(oid),
                present_demo_ids=frozenset(present_map.get(oid, ())),
            )
        return out


class InfinityMicroValidationRepo(InfinityDoctorValidationRepo):
    """Microbiology validations from ``tmicOrderTestsTS``.

    The MK validation table hangs off ``tOrderTests.ID1`` (not ``ID``) and stores
    ``ValDDate/ValDHour/ValDUser`` plus its own ``TS_TSDateTime``. There is no
    ``RegisterDate`` column, so the delta cursor relies solely on bounded
    ``TS_TSDateTime`` windows instead of the ``IdxRegisterDate`` slices.
    """

    _ts_probe_table = "SQLUser.tmicOrderTestsTS"
    _source_from = "SQLUser.tmicOrderTestsTS r"
    _source_join = "INNER JOIN SQLUser.tOrderTests ot ON ot.ID1 = r.rOrderTests"
    _val_date_col = "r.ValDDate"
    _val_hour_col = "r.ValDHour"
    _val_user_col = "r.ValDUser"
    _register_floor_col = None
