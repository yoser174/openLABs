"""Lightweight read-only query repository for Roche Cobas Infinity."""

from __future__ import annotations

import time
from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date, datetime, time as dt_time, timedelta
from typing import Any

import structlog

from infinity_results.config import Settings
from infinity_results.db.infinity_client import InfinityReadOnlyClient
from infinity_results.domain.models import (
    MasterCatalog,
    OrderDemographics,
    RawInfinityResult,
    TestCatalogEntry,
)
from infinity_results.domain.rules import (
    clean_optional_str,
    clean_str,
    parse_timestamp,
    seconds_to_time_str,
    time_to_seconds,
)


@dataclass(frozen=True, slots=True)
class IndexInfo:
    """Index metadata entry discovered from Cobas Infinity catalog."""

    table_name: str
    index_name: str
    columns: str
    is_unique: bool | None


@dataclass(frozen=True, slots=True)
class ExplainResult:
    """Query plan or timed read-only probe result for ``explain`` command."""

    select_sql: str
    plan_text: str | None = None
    explain_error: str | None = None
    probe_elapsed_ms: float | None = None
    probe_rows: int | None = None


def _to_int_or_none(value: object) -> int | None:
    if value is None:
        return None
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    text_val = str(value).strip()
    if not text_val:
        return None
    try:
        return int(float(text_val))
    except ValueError:
        return None


def _format_ts_param(dt: datetime, *, compact: bool = False) -> str:
    if compact:
        return dt.strftime("%Y%m%d%H%M%S")
    if dt.microsecond:
        return dt.strftime("%Y-%m-%d %H:%M:%S.%f").rstrip("0").rstrip(".")
    return dt.strftime("%Y-%m-%d %H:%M:%S")


def _is_compact_ts_value(value: object) -> bool:
    """True when the column hands back ``YYYYMMDDHHMMSS`` as text.

    InterSystems IRIS serves ``tResults.TS_TSDateTime`` as a 14-digit string here.
    String comparison against a dashed literal would then match every row
    (``'20260102...' > '2026-01-...'``), so cursor literals must use the same
    compact form.
    """
    if not isinstance(value, str):
        return False
    text_val = value.strip()
    return len(text_val) == 14 and text_val.isdigit()


def _format_date_param(d: date) -> str:
    return d.strftime("%Y-%m-%d")


def _chunked(items: Sequence[Any], chunk_size: int) -> list[list[Any]]:
    return [list(items[i : i + chunk_size]) for i in range(0, len(items), chunk_size)]


def _inline_safe_literals(sql: str, params: Sequence[object]) -> str:
    """Substitute SQL parameters as quoted literals for ``EXPLAIN`` inspection."""
    placeholder_count = sql.count("?")
    if placeholder_count != len(params):
        raise ValueError(
            f"Parameter count mismatch: {placeholder_count} placeholders vs {len(params)} params"
        )
    parts = sql.split("?")
    out: list[str] = [parts[0]]
    for idx, val in enumerate(params):
        if isinstance(val, bool):
            lit = "1" if val else "0"
        elif isinstance(val, int):
            lit = str(val)
        else:
            escaped = str(val).replace("'", "''")
            lit = f"'{escaped}'"
        out.append(lit)
        out.append(parts[idx + 1])
    return "".join(out)


class InfinityRepo:
    """Read-only repository fetching Infinity catalog, delta results, and batch enrichment."""

    def __init__(self, client: InfinityReadOnlyClient, settings: Settings) -> None:
        self._client = client
        self._settings = settings
        self._catalog_cache: MasterCatalog | None = None
        if settings.infinity_ts_format == "compact":
            self._compact_ts_literals: bool | None = True
        elif settings.infinity_ts_format == "iso":
            self._compact_ts_literals = False
        else:
            self._compact_ts_literals = None
        self.last_fetch_hit_limit: bool = False
        self._log = structlog.get_logger("infinity_repo")

    def _today(self) -> date:
        return date.today()

    def _format_ts(self, dt: datetime) -> str:
        return _format_ts_param(dt, compact=bool(self._compact_ts_literals))

    def _ensure_ts_format_detected(self) -> bool:
        """Probe 1 row once in ``auto`` mode so Cycle-1 SQL uses the right TS literal format."""
        if self._compact_ts_literals is not None:
            return self._compact_ts_literals

        sql = (
            f"SELECT {self._nolock()}TOP 1 TS_TSDateTime "
            "FROM SQLUser.tResults "
            "WHERE TS_TSDateTime IS NOT NULL"
        )
        rows = self._client.fetch_all(sql)
        if rows and rows[0] and rows[0][0] is not None:
            is_compact = _is_compact_ts_value(rows[0][0])
            self._compact_ts_literals = is_compact
            if is_compact:
                self._log.info(
                    "Detected compact TS_TSDateTime strings; using YYYYMMDDHHMMSS cursor literals",
                    sample_value=str(rows[0][0]),
                )
            return is_compact

        self._compact_ts_literals = False
        return False

    @property
    def client(self) -> InfinityReadOnlyClient:
        return self._client

    def _nolock(self) -> str:
        return "%NOLOCK " if self._settings.infinity_nolock else ""

    def load_master_catalog(self, *, force: bool = False) -> MasterCatalog:
        """Load or return cached Infinity master catalog (tests, instruments, demographics)."""
        now = time.monotonic()
        if (
            not force
            and self._catalog_cache is not None
            and (now - self._catalog_cache.loaded_at_monotonic)
            < self._settings.catalog_cache_ttl_sec
        ):
            return self._catalog_cache

        nolock = self._nolock()
        sql_tests = (
            f"SELECT {nolock}"
            "t.TestID, "
            "t.ID, "
            "t.TestName, "
            "t.ShowOrder, "
            "tv.PrimaryUnit, "
            "tv.DecPrimaryUnit, "
            "g.GroupName, "
            "grp.ID, "
            "grp.GroupingName, "
            "sg.SupergroupingName, "
            "sg.Sorting, "
            "grp.Sorting, "
            "gg.Sorting, "
            "gt.Sorting "
            "FROM SQLUser.trrpSupergroupings sg "
            "INNER JOIN SQLUser.trrpGroupings grp "
            "  ON grp.rrrpSupergrouping = sg.ID "
            "INNER JOIN SQLUser.trrpGroupingGroups gg "
            "  ON gg.rrrpGrouping = grp.ID "
            "INNER JOIN SQLUser.trrpGroupTests gt "
            "  ON gt.rrrpGroupingGroups = gg.ID "
            "INNER JOIN SQLUser.tTests t "
            "  ON t.TestID = gt.rTest "
            "LEFT JOIN SQLUser.tGroups g "
            "  ON g.ID = gg.rGroup "
            "LEFT JOIN SQLUser.tTestVersions tv "
            "  ON tv.rTests = t.TestID "
            " AND tv.Status = 1 "
            "WHERE sg.rrrpReport = ? "
            "ORDER BY sg.Sorting ASC, grp.Sorting ASC, gg.Sorting ASC, gt.Sorting ASC"
        )
        test_rows = self._client.fetch_all(sql_tests, (self._settings.report_id,))
        tests_by_test_id: dict[str, TestCatalogEntry] = {}
        for row in test_rows:
            test_id = clean_str(row[0])
            if not test_id or test_id in tests_by_test_id:
                continue
            sort_key = (
                _to_int_or_none(row[10]) or 0,
                _to_int_or_none(row[11]) or 0,
                _to_int_or_none(row[12]) or 0,
                _to_int_or_none(row[13]) or 0,
            )
            tests_by_test_id[test_id] = TestCatalogEntry(
                test_id=test_id,
                test_code=clean_str(row[1]),
                test_name=clean_str(row[2]),
                show_order=clean_str(row[3]),
                primary_unit=clean_str(row[4]) or "-",
                dec_primary_unit=_to_int_or_none(row[5]),
                group_name=clean_str(row[6]),
                grouping_id=clean_str(row[7]),
                grouping_name=clean_str(row[8]),
                supergrouping_name=clean_str(row[9]),
                sort_key=sort_key,
            )

        sql_instruments = f"SELECT {nolock}ID, Name FROM SQLUser.tInstruments"
        inst_rows = self._client.fetch_all(sql_instruments)
        instruments_by_id: dict[str, str] = {}
        for row in inst_rows:
            inst_id = clean_str(row[0])
            inst_name = clean_str(row[1])
            if inst_id and inst_name:
                instruments_by_id[inst_id] = inst_name

        sql_demo_vals = (
            f"SELECT {nolock}rDemographics, ValueCode, Description "
            "FROM SQLUser.tDemographicValues "
            "WHERE rDemographics IN (?, ?)"
        )
        demo_rows = self._client.fetch_all(
            sql_demo_vals,
            (
                self._settings.demographic_doctor_id,
                self._settings.demographic_filter_id,
            ),
        )
        doctors_by_code: dict[str, str] = {}
        valid_filter_codes: set[str] = set()
        doc_demo_id = self._settings.demographic_doctor_id
        flt_demo_id = self._settings.demographic_filter_id
        for row in demo_rows:
            r_demo = clean_str(row[0])
            val_code = clean_str(row[1])
            desc = clean_str(row[2])
            if not val_code:
                continue
            if r_demo == doc_demo_id:
                doctors_by_code[val_code] = desc
            elif r_demo == flt_demo_id:
                valid_filter_codes.add(val_code)

        catalog = MasterCatalog(
            tests_by_test_id=tests_by_test_id,
            instruments_by_id=instruments_by_id,
            doctors_by_code=doctors_by_code,
            valid_filter_codes=frozenset(valid_filter_codes),
            loaded_at_monotonic=now,
        )
        self._catalog_cache = catalog
        return catalog

    def maybe_refresh_catalog(self, catalog: MasterCatalog) -> MasterCatalog:
        """Refresh catalog once if cooldown elapsed since last refresh."""
        elapsed = time.monotonic() - catalog.loaded_at_monotonic
        if elapsed >= self._settings.catalog_refresh_cooldown_sec:
            return self.load_master_catalog(force=True)
        return catalog

    def _base_hot_select(self, limit: int | None) -> str:
        nolock = self._nolock()
        top_clause = ""
        if limit is not None:
            safe_limit = int(limit)
            if not (1 <= safe_limit <= 5000):
                raise ValueError(f"TOP limit out of range [1, 5000]: {limit}")
            top_clause = f"TOP {safe_limit} "

        return (
            f"SELECT {nolock}{top_clause}"
            "r.ID, "
            "r.TS_TSDateTime, "
            "r.ValueResult, "
            "r.FlagStatus, "
            "r.ValUser, "
            "r.ValDate, "
            "r.ValHour, "
            "r.ValueResultDate, "
            "r.rInstruments, "
            "ot.rTests, "
            "ot.ExtTestID, "
            "o.ID, "
            "o.ID1, "
            "o.SampleID, "
            "o.ExtPatientID, "
            "o.RegisterDate, "
            "o.RegisterHour, "
            'tr."Method", '
            "tr.Literal, "
            "tr.Low, "
            "tr.High "
            "FROM SQLUser.tResults r "
            "INNER JOIN SQLUser.tOrderTests ot "
            "  ON r.rOrderTests = ot.ID "
            "INNER JOIN SQLUser.tOrders o "
            "  ON ot.rOrders = o.ID "
            "LEFT JOIN SQLUser.tTestReferences tr "
            "  ON r.rTestReferences = tr.ID "
        )

    def _index_date_floor_clause(self, anchor_date: date) -> tuple[str | None, str | None]:
        col = self._settings.index_date_column
        if col == "none":
            return None, None
        floor_date = anchor_date - timedelta(days=self._settings.index_lookback_days)
        return f"r.{col} >= ?", _format_date_param(floor_date)

    def _static_filter_clauses(
        self,
        *,
        apply_noindex_hints: bool = False,
    ) -> tuple[list[str], list[object]]:
        use_noindex = (
            apply_noindex_hints
            and self._settings.infinity_noindex_hints
            and self._settings.index_date_column != "none"
        )
        val_status_clause = "%NOINDEX r.ValStatus = '1'" if use_noindex else "r.ValStatus = '1'"
        clauses: list[str] = ["r.Rerun = '0'", val_status_clause]
        params: list[object] = []

        like_expr = "%NOINDEX o.SampleID LIKE ?" if use_noindex else "o.SampleID LIKE ?"
        prefixes = self._settings.parsed_sample_id_prefixes()
        if len(prefixes) == 1:
            clauses.append(like_expr)
            params.append(f"{prefixes[0]}%")
        elif len(prefixes) > 1:
            or_parts = " OR ".join(like_expr for _ in prefixes)
            clauses.append(f"({or_parts})")
            params.extend(f"{p}%" for p in prefixes)

        excluded = self._settings.parsed_excluded_sample_ids()
        if len(excluded) == 1:
            clauses.append("o.SampleID <> ?")
            params.append(excluded[0])
        elif len(excluded) > 1:
            placeholders = ", ".join("?" for _ in excluded)
            clauses.append(f"o.SampleID NOT IN ({placeholders})")
            params.extend(excluded)

        return clauses, params

    def _row_to_raw(self, row: tuple[Any, ...]) -> RawInfinityResult:
        if (
            self._settings.infinity_ts_format != "iso"
            and self._compact_ts_literals is not True
            and _is_compact_ts_value(row[1])
        ):
            self._compact_ts_literals = True
            self._log.info(
                "Detected compact TS_TSDateTime strings; using YYYYMMDDHHMMSS cursor literals",
                sample_value=str(row[1]),
            )
        return RawInfinityResult(
            result_id=int(row[0]),
            ts_datetime=parse_timestamp(row[1]),
            value_result=row[2],
            flag_status=clean_optional_str(row[3]),
            val_user=clean_optional_str(row[4]),
            val_date=row[5],
            val_hour=row[6],
            value_result_date=row[7],
            instrument_id=clean_optional_str(row[8]),
            test_id=clean_str(row[9]),
            ext_test_id=clean_optional_str(row[10]),
            order_id=clean_str(row[11]),
            order_id1=clean_str(row[12]),
            sample_id=clean_str(row[13]),
            ext_patient_id=clean_optional_str(row[14]),
            register_date=row[15],
            register_hour=row[16],
            ref_method=clean_optional_str(row[17]),
            ref_literal=clean_optional_str(row[18]),
            ref_low=row[19],
            ref_high=row[20],
            ts_raw=row[1],
        )

    def _build_hot_query(
        self,
        *,
        limit: int | None,
        extra_clauses: Sequence[str],
        extra_params: Sequence[object],
        order_by: str,
        apply_noindex_hints: bool = False,
    ) -> tuple[str, list[object]]:
        clauses, params = self._static_filter_clauses(
            apply_noindex_hints=apply_noindex_hints,
        )
        clauses.extend(extra_clauses)
        params.extend(extra_params)
        where_sql = " WHERE " + " AND ".join(clauses)
        sql = self._base_hot_select(limit) + where_sql + f" ORDER BY {order_by}"
        return sql, params

    def _run_hot_query(
        self,
        *,
        limit: int | None,
        extra_clauses: Sequence[str],
        extra_params: Sequence[object],
        order_by: str,
        apply_noindex_hints: bool = False,
    ) -> list[RawInfinityResult]:
        sql, params = self._build_hot_query(
            limit=limit,
            extra_clauses=extra_clauses,
            extra_params=extra_params,
            order_by=order_by,
            apply_noindex_hints=apply_noindex_hints,
        )
        rows = self._client.fetch_all(sql, params)
        return [self._row_to_raw(r) for r in rows]

    def fetch_delta_by_ts(
        self,
        watermark_ts: datetime,
        watermark_id: int,
        limit: int,
    ) -> list[RawInfinityResult]:
        """Fetch verified results using indexed date floor + ``TS_TSDateTime >= ?`` seek."""
        self.last_fetch_hit_limit = False
        self._ensure_ts_format_detected()
        floor_clause, floor_param = self._index_date_floor_clause(watermark_ts.date())

        ceiling_date: date | None = None
        ceiling_end_ts: datetime | None = None
        if self._settings.index_date_column != "none" and self._settings.index_window_days > 0:
            candidate_ceiling = watermark_ts.date() + timedelta(days=self._settings.index_window_days)
            if candidate_ceiling < self._today():
                ceiling_date = candidate_ceiling
                ceiling_end_ts = datetime.combine(ceiling_date, dt_time(23, 59, 59))

        def _is_after_watermark(r: RawInfinityResult) -> bool:
            return (
                r.ts_datetime is None
                or r.ts_datetime > watermark_ts
                or (r.ts_datetime == watermark_ts and r.result_id > watermark_id)
            )

        def _run_delta_pass(
            cap_date: date | None,
            cap_end_ts: datetime | None,
        ) -> tuple[list[RawInfinityResult], bool]:
            def _with_bounds(
                base_clauses: list[str],
                base_params: list[object],
                *,
                include_ts_cap: bool,
            ) -> tuple[list[str], list[object]]:
                out_clauses: list[str] = []
                out_params: list[object] = []
                if floor_clause is not None and floor_param is not None:
                    out_clauses.append(floor_clause)
                    out_params.append(floor_param)
                if cap_date is not None and self._settings.index_date_column != "none":
                    out_clauses.append(f"r.{self._settings.index_date_column} <= ?")
                    out_params.append(_format_date_param(cap_date))
                out_clauses.extend(base_clauses)
                out_params.extend(base_params)
                if include_ts_cap and cap_end_ts is not None:
                    out_clauses.append("r.TS_TSDateTime <= ?")
                    out_params.append(self._format_ts(cap_end_ts))
                return out_clauses, out_params

            was_compact = bool(self._compact_ts_literals)
            main_clauses, main_params = _with_bounds(
                ["r.TS_TSDateTime >= ?"],
                [self._format_ts(watermark_ts)],
                include_ts_cap=True,
            )
            raw_rows = self._run_hot_query(
                limit=limit,
                extra_clauses=main_clauses,
                extra_params=main_params,
                order_by="r.TS_TSDateTime ASC, r.ID ASC",
                apply_noindex_hints=True,
            )
            if not was_compact and self._compact_ts_literals:
                main_clauses, main_params = _with_bounds(
                    ["r.TS_TSDateTime >= ?"],
                    [self._format_ts(watermark_ts)],
                    include_ts_cap=True,
                )
                raw_rows = self._run_hot_query(
                    limit=limit,
                    extra_clauses=main_clauses,
                    extra_params=main_params,
                    order_by="r.TS_TSDateTime ASC, r.ID ASC",
                    apply_noindex_hints=True,
                )

            if not raw_rows:
                return [], False

            filtered = [r for r in raw_rows if _is_after_watermark(r)]
            hit_limit = len(raw_rows) >= limit

            # Same-timestamp burst > limit fallback: advance cleanly by r.ID, then > cur_ts_str
            if not filtered and len(raw_rows) >= limit:
                cur_ts_str = self._format_ts(watermark_ts)
                tie_clauses, tie_params = _with_bounds(
                    ["r.TS_TSDateTime = ?", "r.ID > ?"],
                    [cur_ts_str, watermark_id],
                    include_ts_cap=False,
                )
                tie_rows = self._run_hot_query(
                    limit=limit,
                    extra_clauses=tie_clauses,
                    extra_params=tie_params,
                    order_by="r.ID ASC",
                    apply_noindex_hints=True,
                )
                remaining = limit - len(tie_rows)
                tie_hit_limit = len(tie_rows) >= limit
                if remaining > 0:
                    next_clauses, next_params = _with_bounds(
                        ["r.TS_TSDateTime > ?"],
                        [cur_ts_str],
                        include_ts_cap=True,
                    )
                    next_rows = self._run_hot_query(
                        limit=remaining,
                        extra_clauses=next_clauses,
                        extra_params=next_params,
                        order_by="r.TS_TSDateTime ASC, r.ID ASC",
                        apply_noindex_hints=True,
                    )
                    tie_hit_limit = tie_hit_limit or len(next_rows) >= remaining
                    tie_rows.extend(r for r in next_rows if _is_after_watermark(r))
                return tie_rows, tie_hit_limit

            return filtered, hit_limit

        if ceiling_date is not None:
            rows, _ = _run_delta_pass(ceiling_date, ceiling_end_ts)
            if rows:
                self.last_fetch_hit_limit = True
                return rows
            rows, hit_limit = _run_delta_pass(None, None)
            self.last_fetch_hit_limit = hit_limit
            return rows

        rows, hit_limit = _run_delta_pass(None, None)
        self.last_fetch_hit_limit = hit_limit
        return rows

    def fetch_delta_by_val_datetime(
        self,
        val_date: date,
        val_sec: int,
        watermark_id: int,
        limit: int,
    ) -> list[RawInfinityResult]:
        """Fetch verified results via indexed date floor + 2-step ``(ValDate, ValHour)`` seek."""
        self.last_fetch_hit_limit = False
        date_str = _format_date_param(val_date)
        time_str = seconds_to_time_str(val_sec)
        floor_clause, floor_param = self._index_date_floor_clause(val_date)

        def _with_floor(base_clauses: list[str], base_params: list[object]) -> tuple[list[str], list[object]]:
            if floor_clause is not None and floor_param is not None:
                return [floor_clause, *base_clauses], [floor_param, *base_params]
            return base_clauses, base_params

        same_clauses, same_params = _with_floor(
            ["r.ValDate = ?", "r.ValHour >= ?"],
            [date_str, time_str],
        )
        same_day_rows = self._run_hot_query(
            limit=limit,
            extra_clauses=same_clauses,
            extra_params=same_params,
            order_by="r.ValHour ASC, r.ID ASC",
            apply_noindex_hints=True,
        )
        filtered: list[RawInfinityResult] = []
        for r in same_day_rows:
            r_sec = time_to_seconds(r.val_hour)
            if r_sec > val_sec or (r_sec == val_sec and r.result_id > watermark_id):
                filtered.append(r)

        if not filtered and len(same_day_rows) >= limit:
            tie_clauses, tie_params = _with_floor(
                ["r.ValDate = ?", "r.ValHour = ?", "r.ID > ?"],
                [date_str, time_str, watermark_id],
            )
            tie_rows = self._run_hot_query(
                limit=limit,
                extra_clauses=tie_clauses,
                extra_params=tie_params,
                order_by="r.ID ASC",
                apply_noindex_hints=True,
            )
            remaining = limit - len(tie_rows)
            if remaining > 0:
                later_clauses, later_params = _with_floor(
                    ["r.ValDate = ?", "r.ValHour > ?"],
                    [date_str, time_str],
                )
                later_today = self._run_hot_query(
                    limit=remaining,
                    extra_clauses=later_clauses,
                    extra_params=later_params,
                    order_by="r.ValHour ASC, r.ID ASC",
                    apply_noindex_hints=True,
                )
                tie_rows.extend(later_today)
                remaining = limit - len(tie_rows)
            if remaining > 0:
                next_clauses, next_params = _with_floor(["r.ValDate > ?"], [date_str])
                next_days = self._run_hot_query(
                    limit=remaining,
                    extra_clauses=next_clauses,
                    extra_params=next_params,
                    order_by="r.ValDate ASC, r.ValHour ASC, r.ID ASC",
                    apply_noindex_hints=True,
                )
                tie_rows.extend(next_days)
            self.last_fetch_hit_limit = len(tie_rows) >= limit
            return tie_rows

        remaining = limit - len(filtered)
        next_day_rows: list[RawInfinityResult] = []
        if remaining > 0 and len(same_day_rows) < limit:
            next_clauses, next_params = _with_floor(["r.ValDate > ?"], [date_str])
            next_day_rows = self._run_hot_query(
                limit=remaining,
                extra_clauses=next_clauses,
                extra_params=next_params,
                order_by="r.ValDate ASC, r.ValHour ASC, r.ID ASC",
                apply_noindex_hints=True,
            )
            filtered.extend(next_day_rows)

        self.last_fetch_hit_limit = len(same_day_rows) >= limit or (
            remaining > 0 and len(same_day_rows) < limit and len(next_day_rows) >= remaining
        )
        return filtered

    def fetch_results_by_sample_id(self, sample_id: str) -> list[RawInfinityResult]:
        """Fetch all verified non-rerun results for a single ``SampleID``."""
        nolock = self._nolock()
        sql = (
            f"SELECT {nolock}"
            "r.ID, r.TS_TSDateTime, r.ValueResult, r.FlagStatus, r.ValUser, "
            "r.ValDate, r.ValHour, r.ValueResultDate, r.rInstruments, ot.rTests, "
            "ot.ExtTestID, o.ID, o.ID1, o.SampleID, o.ExtPatientID, "
            'o.RegisterDate, o.RegisterHour, tr."Method", tr.Literal, tr.Low, tr.High '
            "FROM SQLUser.tResults r "
            "INNER JOIN SQLUser.tOrderTests ot ON r.rOrderTests = ot.ID "
            "INNER JOIN SQLUser.tOrders o ON ot.rOrders = o.ID "
            "LEFT JOIN SQLUser.tTestReferences tr ON r.rTestReferences = tr.ID "
            "WHERE o.SampleID = ? AND r.Rerun = '0' AND r.ValStatus = '1' "
            "ORDER BY r.ID ASC"
        )
        rows = self._client.fetch_all(sql, (sample_id.strip(),))
        return [self._row_to_raw(r) for r in rows]

    def fetch_results_window(
        self,
        start_ts: datetime,
        end_ts: datetime | None,
        cursor_ts: datetime,
        cursor_id: int,
        limit: int,
    ) -> list[RawInfinityResult]:
        """Fetch results in a bounded ``TS_TSDateTime`` window for manual backfill."""
        self._ensure_ts_format_detected()
        effective_start = max(start_ts, cursor_ts)
        floor_clause, floor_param = self._index_date_floor_clause(effective_start.date())
        upper_col = self._settings.index_date_column

        def _is_after_cursor(r: RawInfinityResult) -> bool:
            return (
                r.ts_datetime is None
                or r.ts_datetime > cursor_ts
                or (r.ts_datetime == cursor_ts and r.result_id > cursor_id)
            )

        def _run_window_pass(pass_end_ts: datetime | None) -> list[RawInfinityResult]:
            def _bounds(base_clauses: list[str], base_params: list[object]) -> tuple[list[str], list[object]]:
                out_clauses: list[str] = []
                out_params: list[object] = []
                if floor_clause is not None and floor_param is not None:
                    out_clauses.append(floor_clause)
                    out_params.append(floor_param)
                if pass_end_ts is not None and upper_col != "none":
                    out_clauses.append(f"r.{upper_col} <= ?")
                    out_params.append(_format_date_param(pass_end_ts.date()))
                out_clauses.extend(base_clauses)
                out_params.extend(base_params)
                return out_clauses, out_params

            def _build_main_clauses() -> tuple[list[str], list[object]]:
                main_base_clauses: list[str] = ["r.TS_TSDateTime >= ?"]
                main_base_params: list[object] = [self._format_ts(effective_start)]
                if pass_end_ts is not None:
                    main_base_clauses.append("r.TS_TSDateTime <= ?")
                    main_base_params.append(self._format_ts(pass_end_ts))
                return _bounds(main_base_clauses, main_base_params)

            was_compact = bool(self._compact_ts_literals)
            clauses, params = _build_main_clauses()
            raw_rows = self._run_hot_query(
                limit=limit,
                extra_clauses=clauses,
                extra_params=params,
                order_by="r.TS_TSDateTime ASC, r.ID ASC",
                apply_noindex_hints=True,
            )
            if not was_compact and self._compact_ts_literals:
                clauses, params = _build_main_clauses()
                raw_rows = self._run_hot_query(
                    limit=limit,
                    extra_clauses=clauses,
                    extra_params=params,
                    order_by="r.TS_TSDateTime ASC, r.ID ASC",
                    apply_noindex_hints=True,
                )

            filtered = [r for r in raw_rows if _is_after_cursor(r)]
            if not filtered and len(raw_rows) >= limit:
                cur_ts_str = self._format_ts(cursor_ts)
                tie_clauses, tie_params = _bounds(
                    ["r.TS_TSDateTime = ?", "r.ID > ?"],
                    [cur_ts_str, cursor_id],
                )
                tie_rows = self._run_hot_query(
                    limit=limit,
                    extra_clauses=tie_clauses,
                    extra_params=tie_params,
                    order_by="r.ID ASC",
                    apply_noindex_hints=True,
                )
                remaining = limit - len(tie_rows)
                if remaining > 0:
                    next_base_clauses = ["r.TS_TSDateTime > ?"]
                    next_base_params: list[object] = [cur_ts_str]
                    if pass_end_ts is not None:
                        next_base_clauses.append("r.TS_TSDateTime <= ?")
                        next_base_params.append(self._format_ts(pass_end_ts))
                    next_clauses, next_params = _bounds(next_base_clauses, next_base_params)
                    next_rows = self._run_hot_query(
                        limit=remaining,
                        extra_clauses=next_clauses,
                        extra_params=next_params,
                        order_by="r.TS_TSDateTime ASC, r.ID ASC",
                        apply_noindex_hints=True,
                    )
                    tie_rows.extend(r for r in next_rows if _is_after_cursor(r))
                return tie_rows
            return filtered

        if upper_col != "none" and self._settings.index_window_days > 0:
            window_cap_ts = datetime.combine(
                effective_start.date() + timedelta(days=self._settings.index_window_days),
                dt_time(23, 59, 59),
            )
            if end_ts is None or end_ts > window_cap_ts:
                rows = _run_window_pass(window_cap_ts)
                if rows:
                    return rows
                return _run_window_pass(end_ts)

        return _run_window_pass(end_ts)

    def explain_hot_query(self, anchor_ts: datetime) -> ExplainResult:
        """Execute read-only ``EXPLAIN SELECT ...`` or fallback to a timed ``TOP 5`` probe."""
        self._ensure_ts_format_detected()
        extra_clauses: list[str] = []
        extra_params: list[object] = []

        floor_clause, floor_param = self._index_date_floor_clause(anchor_ts.date())
        if floor_clause is not None and floor_param is not None:
            extra_clauses.append(floor_clause)
            extra_params.append(floor_param)

        if self._settings.cursor_mode == "val_datetime":
            extra_clauses.extend(["r.ValDate = ?", "r.ValHour >= ?"])
            extra_params.extend(
                [
                    _format_date_param(anchor_ts.date()),
                    anchor_ts.strftime("%H:%M:%S"),
                ]
            )
            order_by = "r.ValHour ASC, r.ID ASC"
        else:
            ceiling_date: date | None = None
            if self._settings.index_date_column != "none" and self._settings.index_window_days > 0:
                candidate = anchor_ts.date() + timedelta(days=self._settings.index_window_days)
                if candidate < self._today():
                    ceiling_date = candidate
            if ceiling_date is not None:
                ceiling_end_ts = datetime.combine(ceiling_date, dt_time(23, 59, 59))
                extra_clauses.extend(
                    [
                        f"r.{self._settings.index_date_column} <= ?",
                        "r.TS_TSDateTime >= ?",
                        "r.TS_TSDateTime <= ?",
                    ]
                )
                extra_params.extend(
                    [
                        _format_date_param(ceiling_date),
                        self._format_ts(anchor_ts),
                        self._format_ts(ceiling_end_ts),
                    ]
                )
            else:
                extra_clauses.append("r.TS_TSDateTime >= ?")
                extra_params.append(self._format_ts(anchor_ts))
            order_by = "r.TS_TSDateTime ASC, r.ID ASC"

        sql_template, params = self._build_hot_query(
            limit=self._settings.batch_size,
            extra_clauses=extra_clauses,
            extra_params=extra_params,
            order_by=order_by,
            apply_noindex_hints=True,
        )
        select_sql = _inline_safe_literals(sql_template, params)

        try:
            rows = self._client.fetch_all(f"EXPLAIN {select_sql}")
            plan_text = "\n".join(str(r[0]) for r in rows if r and r[0] is not None)
            return ExplainResult(select_sql=select_sql, plan_text=plan_text)
        except Exception as exc:
            probe_limit = min(5, self._settings.batch_size)
            probe_sql, probe_params = self._build_hot_query(
                limit=probe_limit,
                extra_clauses=extra_clauses,
                extra_params=extra_params,
                order_by=order_by,
                apply_noindex_hints=True,
            )
            t0 = time.perf_counter()
            probe_rows = self._client.fetch_all(probe_sql, probe_params)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            return ExplainResult(
                select_sql=select_sql,
                plan_text=None,
                explain_error=str(exc),
                probe_elapsed_ms=elapsed_ms,
                probe_rows=len(probe_rows),
            )

    def fetch_demographics_batch(
        self,
        order_id1s: Sequence[str],
        *,
        valid_filter_codes: frozenset[str],
    ) -> dict[str, OrderDemographics]:
        """Batch-fetch order demographics (115, 116, 123, 124) for matched orders."""
        unique_ids = list(dict.fromkeys(oid for oid in order_id1s if oid))
        if not unique_ids:
            return {}

        nolock = self._nolock()
        doc_id = self._settings.demographic_doctor_id
        flt_id = self._settings.demographic_filter_id
        ord_id = self._settings.demographic_order_number_id
        vis_id = self._settings.demographic_visit_number_id
        demo_codes = (doc_id, flt_id, ord_id, vis_id)

        result: dict[str, OrderDemographics] = {}
        for chunk in _chunked(unique_ids, self._settings.enrichment_chunk_size):
            placeholders = ", ".join("?" for _ in chunk)
            sql = (
                f"SELECT {nolock}rOrders, rDemographics, FreeText, CodifiedCode "
                "FROM SQLUser.tOrderDemographics "
                f"WHERE rOrders IN ({placeholders}) "
                "AND rDemographics IN (?, ?, ?, ?)"
            )
            rows = self._client.fetch_all(sql, [*chunk, *demo_codes])
            for row in rows:
                order_key = clean_str(row[0])
                if not order_key:
                    continue
                demo_type = clean_str(row[1])
                free_text = clean_str(row[2])
                codified_code = clean_str(row[3])
                agg = result.setdefault(order_key, OrderDemographics())
                if demo_type == vis_id and free_text and not agg.visit_number:
                    agg.visit_number = free_text
                elif demo_type == ord_id and free_text and not agg.order_number:
                    agg.order_number = free_text
                elif demo_type == doc_id and codified_code and not agg.doctor_code:
                    agg.doctor_code = codified_code
                elif demo_type == flt_id:
                    if not valid_filter_codes or codified_code in valid_filter_codes:
                        agg.has_valid_filter = True
        return result

    def fetch_comments_batch(
        self,
        result_ids: Sequence[int],
    ) -> dict[tuple[int, str], str]:
        """Batch-fetch ``tComments`` keyed by ``(rResult, rOrder)``."""
        unique_ids = list(dict.fromkeys(result_ids))
        if not unique_ids:
            return {}

        nolock = self._nolock()
        collected: dict[tuple[int, str], list[str]] = defaultdict(list)
        for chunk in _chunked(unique_ids, self._settings.enrichment_chunk_size):
            placeholders = ", ".join("?" for _ in chunk)
            sql = (
                f"SELECT {nolock}rResult, rOrder, TextComment "
                "FROM SQLUser.tComments "
                f"WHERE rResult IN ({placeholders})"
            )
            rows = self._client.fetch_all(sql, chunk)
            for row in rows:
                res_id = _to_int_or_none(row[0])
                order_id = clean_str(row[1])
                text_comment = clean_str(row[2])
                if res_id is None or not text_comment:
                    continue
                key = (res_id, order_id)
                if text_comment not in collected[key]:
                    collected[key].append(text_comment)

        return {key: "; ".join(parts) for key, parts in collected.items()}

    def inspect_indexes(self) -> list[IndexInfo]:
        """Inspect read-only index definitions on key Infinity tables."""
        nolock = self._nolock()
        sql_info_schema = (
            f"SELECT {nolock}"
            "TABLE_NAME, INDEX_NAME, COLUMN_NAME, ORDINAL_POSITION, NON_UNIQUE "
            "FROM INFORMATION_SCHEMA.INDEXES "
            "WHERE TABLE_NAME IN ('tResults', 'tOrders', 'tOrderTests', 'tOrderDemographics', 'tComments') "
            "ORDER BY TABLE_NAME ASC, INDEX_NAME ASC, ORDINAL_POSITION ASC"
        )
        try:
            rows = self._client.fetch_all(sql_info_schema)
            grouped: dict[tuple[str, str], tuple[list[str], bool | None]] = {}
            for row in rows:
                tbl = clean_str(row[0])
                idx_name = clean_str(row[1])
                col_name = clean_str(row[2])
                non_unique = row[4]
                is_unique = None if non_unique is None else (int(non_unique) == 0)
                if (tbl, idx_name) not in grouped:
                    grouped[(tbl, idx_name)] = ([], is_unique)
                if col_name:
                    grouped[(tbl, idx_name)][0].append(col_name)
            if grouped:
                return [
                    IndexInfo(
                        table_name=tbl,
                        index_name=idx_name,
                        columns=", ".join(cols),
                        is_unique=is_uniq,
                    )
                    for (tbl, idx_name), (cols, is_uniq) in grouped.items()
                ]
        except Exception:
            pass

        sql_dict = (
            f"SELECT {nolock}"
            'parent, Name, Properties, "Unique" '
            "FROM %Dictionary.CompiledIndex "
            "WHERE parent IN ("
            "'SQLUser.tResults', 'SQLUser.tOrders', 'SQLUser.tOrderTests', "
            "'SQLUser.tOrderDemographics', 'SQLUser.tComments'"
            ") "
            "ORDER BY parent ASC, Name ASC"
        )
        rows = self._client.fetch_all(sql_dict)
        return [
            IndexInfo(
                table_name=clean_str(r[0]).replace("SQLUser.", ""),
                index_name=clean_str(r[1]),
                columns=clean_str(r[2]),
                is_unique=None if r[3] is None else bool(r[3]),
            )
            for r in rows
        ]
