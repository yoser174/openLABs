"""Read-only aggregate query against Cobas Infinity for per-period test counts."""

from __future__ import annotations

import re
import time
from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta

import structlog

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import (
    InfinityReadOnlyClient,
    render_readonly_inline_sql,
)
from infinity_test_recap.models import RecapRow
from infinity_test_recap.periods import parse_period, split_date_range

_MAX_INLINE_VERSION_IDS = 500
_CAL_KEYWORDS = {"CAL", "CALIB", "CALIBRATOR", "STD"}
_QC_KEYWORDS = {"QC", "CTRL", "CONTROL"}


@dataclass(frozen=True, slots=True)
class IndexInfo:
    """Index metadata entry discovered from Cobas Infinity catalog."""

    table_name: str
    index_name: str
    columns: str
    is_unique: bool | None


@dataclass(frozen=True, slots=True)
class ExplainResult:
    """Query plan or timed read-only probe result for the ``explain`` command."""

    select_sql: str
    plan_text: str | None = None
    explain_error: str | None = None
    probe_elapsed_ms: float | None = None
    probe_rows: int | None = None


def _clean(value: object) -> str | None:
    if value is None:
        return None
    text_value = str(value).strip()
    return text_value or None


def _quote_sql_literal(value: str) -> str:
    if "\x00" in value:
        raise ValueError("NUL byte in SQL literal is not permitted.")
    return "'" + value.replace("'", "''") + "'"


def _format_date_param(d: date) -> str:
    return d.strftime("%Y-%m-%d")


def _normalize_date_str(value: object) -> str | None:
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.date().isoformat()
    if isinstance(value, date):
        return value.isoformat()
    s = str(value).strip()
    if not s:
        return None
    if len(s) >= 10 and s[4] == "-" and s[7] == "-":
        return s[:10]
    if len(s) >= 8 and s[:8].isdigit():
        return f"{s[:4]}-{s[4:6]}-{s[6:8]}"
    return None


def classify_sample(
    ext_sample_id: str | None,
    sample_id: str | None,
    *,
    patient_prefixes: Sequence[str] = (),
    qc_patterns: Sequence[str] = (
        "QC",
        "CTRL",
        "CONTROL",
        "CAL",
        "CALIB",
        "CALIBRATOR",
        "BLANK",
        "STD",
        "PME",
        "EQA",
        "DEMO",
    ),
) -> str:
    """Classify sample as ``CALIBRATOR``, ``QC``, ``NON_PATIENT``, or ``PATIENT``."""
    candidates = [
        v.strip().upper()
        for v in (ext_sample_id, sample_id)
        if v is not None and v.strip()
    ]
    clean_patterns = [p.strip().upper() for p in qc_patterns if p and p.strip()]
    if candidates and clean_patterns:
        pattern_re = re.compile(
            r"(?:^|[^A-Z0-9])("
            + "|".join(re.escape(p) for p in clean_patterns)
            + r")(?:$|[^A-Z0-9]|\d)"
        )
        for cand in candidates:
            match = pattern_re.search(cand)
            if match:
                tok = match.group(1)
                if tok in _CAL_KEYWORDS:
                    return "CALIBRATOR"
                if tok in _QC_KEYWORDS:
                    return "QC"
                return "NON_PATIENT"

    prefixes = tuple(p.strip().upper() for p in patient_prefixes if p and p.strip())
    if prefixes and candidates:
        if not any(cand.startswith(prefixes) for cand in candidates):
            return "NON_PATIENT"

    return "PATIENT"


class InfinityRecapRepo:
    """Fetch aggregated period test counts using index-friendly chunked 1-table aggregation.

    ``tTests``, ``tInstruments``, ``thcaExportIETestMapping``, and active ``tTestVersions``
    (optionally filtered by ``tconTestMapping.rInstruments`` when ``RCP_RECAP_INSTRUMENT_IDS``
    is set; otherwise ALL instruments) are pre-fetched once per process into Python catalogs.
    The transactional query aggregates ``SQLUser.tResults`` first via ``IdxRegisterDate``
    (with optional ``%NOINDEX`` hints on non-driving predicates), then joins ``tOrderTests``
    and ``tOrders`` only on the reduced grouped rows.
    """

    def __init__(self, client: InfinityReadOnlyClient, settings: Settings) -> None:
        self._client = client
        self._settings = settings
        self._log = structlog.get_logger("infinity_recap_repo")
        self.last_skipped: int = 0
        self._catalogs_loaded = False
        self._test_names: dict[str, str] = {}
        self._external_codes: dict[str, str] = {}
        self._version_to_test: dict[str, str] = {}
        self._instrument_names: dict[str, str] = {}
        self._instrument_tests: list[tuple[str, str]] = []

    @property
    def instrument_catalog(self) -> dict[str, str]:
        """Cached ``tInstruments.ID -> Name`` catalog loaded from Cobas Infinity."""
        return dict(self._instrument_names)

    @property
    def test_catalog(self) -> dict[str, str]:
        """Cached ``tTests.TestID -> TestName`` catalog loaded from Cobas Infinity."""
        return dict(self._test_names)

    @property
    def instrument_test_mappings(self) -> list[tuple[str, str]]:
        """Cached ``(rInstruments, Test)`` mappings loaded from ``tconTestMapping``."""
        return list(self._instrument_tests)

    def _nolock(self) -> str:
        return "%NOLOCK " if self._settings.infinity_nolock else ""

    def test_name_query(self) -> str:
        """Small catalog query: ``tTests.TestID -> TestName`` (deduped in Python)."""
        return f"SELECT {self._nolock()}t.TestID, t.TestName FROM SQLUser.tTests t"

    def instrument_catalog_query(self) -> str:
        """Small catalog query: ``tInstruments.ID -> Name``."""
        return f"SELECT {self._nolock()}ID, Name FROM SQLUser.tInstruments"

    def instrument_test_mapping_query(self) -> str:
        """Small catalog query: ``tconTestMapping.(rInstruments, Test)``."""
        instruments = self._settings.parsed_instrument_ids()
        where_parts = ["rInstruments IS NOT NULL", "Test IS NOT NULL"]
        if instruments:
            instrument_literals = ", ".join(_quote_sql_literal(inst) for inst in instruments)
            where_parts.append(f"rInstruments IN ({instrument_literals})")
        return (
            f"SELECT {self._nolock()}DISTINCT rInstruments, Test "
            "FROM SQLUser.tconTestMapping "
            "WHERE " + " AND ".join(where_parts)
        )

    def external_code_query(self) -> str:
        """Small catalog query: mapping for the configured export host config."""
        host_id = int(self._settings.recap_export_host_config_id)
        return (
            f"SELECT {self._nolock()}InternalCode, ExternalCode "
            "FROM SQLUser.thcaExportIETestMapping "
            f"WHERE rhcaExportIEHostConfig = {host_id}"
        )

    def active_test_version_query(self) -> str:
        """Small catalog query: ``tTestVersions.ID -> rTests`` (all or filtered instruments)."""
        instruments = self._settings.parsed_instrument_ids()
        if not instruments:
            return (
                f"SELECT {self._nolock()}tv.ID, tv.rTests "
                "FROM SQLUser.tTestVersions tv"
            )
        instrument_literals = ", ".join(_quote_sql_literal(inst) for inst in instruments)
        return (
            f"SELECT {self._nolock()}tv.ID, tv.rTests "
            "FROM SQLUser.tTestVersions tv "
            "WHERE tv.rTests IN ("
            "SELECT DISTINCT Test "
            "FROM SQLUser.tconTestMapping "
            f"WHERE rInstruments IN ({instrument_literals})"
            ")"
        )

    def build_window_query(
        self,
        start_date: date,
        end_date: date,
        *,
        version_ids: Sequence[str] | None = None,
    ) -> tuple[str, list[object]]:
        """Build a chunked 1-table ``tResults`` aggregate query joined afterwards to orders."""
        noindex = "%NOINDEX " if self._settings.infinity_noindex_hints else ""

        version_clause = ""
        if version_ids is not None:
            unique_versions = sorted(dict.fromkeys(v for v in version_ids if v))
            if unique_versions and len(unique_versions) <= _MAX_INLINE_VERSION_IDS:
                version_literals = ", ".join(_quote_sql_literal(v) for v in unique_versions)
                version_clause = f"      AND {noindex}r.rTestVersions IN ({version_literals})\n"

        instrument_clause = ""
        instruments = self._settings.parsed_instrument_ids()
        if instruments:
            inst_literals = ", ".join(_quote_sql_literal(inst) for inst in instruments)
            instrument_clause = f"      AND {noindex}r.rInstruments IN ({inst_literals})\n"

        validated_clause = ""
        if self._settings.recap_count_validated_only:
            validated_clause = (
                f"      AND {noindex}r.Rerun = '0'\n"
                f"      AND {noindex}r.ValStatus = '1'\n"
            )

        sql = f"""
SELECT
    {self._nolock()}o.ExtSampleID AS ext_sample_id,
    ot.rOrders            AS r_orders,
    ot.rTests             AS ot_r_tests,
    agg.r_test_versions   AS r_test_versions,
    agg.r_order_tests     AS r_order_tests,
    agg.r_instruments     AS r_instruments,
    agg.work_unit         AS work_unit,
    agg.jum               AS jum,
    agg.validated_runs    AS validated_runs,
    agg.rerun_flag_runs   AS rerun_flag_runs,
    agg.val_date          AS val_date,
    agg.sample_flag       AS sample_flag,
    o.SampleID            AS sample_id
FROM (
    SELECT
        r.rOrderTests   AS r_order_tests,
        r.rTestVersions AS r_test_versions,
        r.rInstruments  AS r_instruments,
        r.WorkUnit      AS work_unit,
        COUNT(*)        AS jum,
        SUM(CASE WHEN r.ValStatus = '1' AND r.ValueResult IS NOT NULL AND r.ValueResult <> '' THEN 1 ELSE 0 END) AS validated_runs,
        SUM(CASE WHEN r.Rerun <> '0' AND r.Rerun IS NOT NULL THEN 1 ELSE 0 END) AS rerun_flag_runs,
        MAX(CASE WHEN r.ValStatus = '1' THEN r.ValDate ELSE NULL END) AS val_date,
        MAX(r.FlagStatus) AS sample_flag
    FROM SQLUser.tResults r
    WHERE r.RegisterDate >= ?
      AND r.RegisterDate <  ?
{version_clause}{instrument_clause}{validated_clause}    GROUP BY r.rOrderTests, r.rTestVersions, r.rInstruments, r.WorkUnit
) agg
INNER JOIN SQLUser.tOrderTests ot ON ot.ID = agg.r_order_tests
INNER JOIN SQLUser.tOrders o      ON o.ID = ot.rOrders
"""
        return sql, [_format_date_param(start_date), _format_date_param(end_date)]

    def build_period_query(
        self,
        periode: str,
        *,
        version_ids: Sequence[str] | None = None,
    ) -> tuple[str, list[object]]:
        """Build a full-period aggregate query using cached/supplied version IDs."""
        start_date, end_date = parse_period(periode)
        instruments = self._settings.parsed_instrument_ids()
        resolved_versions = (
            version_ids
            if version_ids is not None
            else (sorted(self._version_to_test) if (instruments and self._version_to_test) else None)
        )
        return self.build_window_query(
            start_date,
            end_date,
            version_ids=resolved_versions,
        )

    def _ensure_catalogs(self) -> None:
        if self._catalogs_loaded:
            return

        names: dict[str, str] = {}
        for row in self._client.fetch_all(self.test_name_query()):
            test_id = _clean(row[0])
            test_name = _clean(row[1])
            if test_id and test_name and test_id not in names:
                names[test_id] = test_name

        instruments: dict[str, str] = {}
        for row in self._client.fetch_all(self.instrument_catalog_query()):
            inst_id = _clean(row[0])
            inst_name = _clean(row[1])
            if inst_id and inst_name and inst_id not in instruments:
                instruments[inst_id] = inst_name

        codes: dict[str, str] = {}
        for row in self._client.fetch_all(self.external_code_query()):
            internal_code = _clean(row[0])
            external_code = _clean(row[1])
            if not internal_code or not external_code:
                continue
            previous = codes.get(internal_code)
            if previous is None or (external_code.upper(), external_code) > (
                previous.upper(),
                previous,
            ):
                codes[internal_code] = external_code

        versions: dict[str, str] = {}
        for row in self._client.fetch_all(self.active_test_version_query()):
            version_id = _clean(row[0])
            test_id = _clean(row[1])
            if version_id and test_id:
                versions[version_id] = test_id

        inst_tests: list[tuple[str, str]] = []
        seen_inst_tests: set[tuple[str, str]] = set()
        try:
            for row in self._client.fetch_all(self.instrument_test_mapping_query()):
                inst_id = _clean(row[0])
                test_id = _clean(row[1])
                if inst_id and test_id and (inst_id, test_id) not in seen_inst_tests:
                    seen_inst_tests.add((inst_id, test_id))
                    inst_tests.append((inst_id, test_id))
        except Exception as exc:
            self._log.warning("Could not load tconTestMapping catalog", error=str(exc))

        self._test_names = names
        self._instrument_names = instruments
        self._external_codes = codes
        self._version_to_test = versions
        self._instrument_tests = inst_tests
        self._catalogs_loaded = True

    def fetch_period_counts(self, periode: str) -> list[RecapRow]:
        """Run chunked period aggregates and enrich rows from cached catalogs."""
        self._ensure_catalogs()
        instruments = self._settings.parsed_instrument_ids()
        if instruments and not self._version_to_test:
            self._log.warning(
                "No test versions matched configured instruments",
                periode=periode,
                instruments=instruments,
            )
            self.last_skipped = 0
            return []

        start_date, end_date = parse_period(periode)
        windows = split_date_range(start_date, end_date, self._settings.recap_chunk_days)
        sql_version_ids = (
            sorted(self._version_to_test)
            if (instruments and len(self._version_to_test) <= _MAX_INLINE_VERSION_IDS)
            else None
        )
        allowed_tests = set(self._version_to_test.values()) if (instruments and self._version_to_test) else None

        totals: dict[tuple[str | None, str, str, str, str, str], int] = defaultdict(int)
        val_totals: dict[tuple[str | None, str, str, str, str, str], int] = defaultdict(int)
        rerun_flag_totals: dict[tuple[str | None, str, str, str, str, str], int] = defaultdict(int)
        max_val_dates: dict[tuple[str | None, str, str, str, str, str], str] = {}
        flag_sets: dict[tuple[str | None, str, str, str, str, str], set[str]] = defaultdict(set)
        sample_classes: dict[tuple[str | None, str, str, str, str, str], str] = {}
        patient_prefixes = self._settings.parsed_patient_sample_prefixes()
        qc_patterns = self._settings.parsed_qc_sample_patterns()
        skipped = 0
        for chunk_start, chunk_end in windows:
            sql, params = self.build_window_query(
                chunk_start,
                chunk_end,
                version_ids=sql_version_ids,
            )
            t0 = time.perf_counter()
            raw_rows = self._client.fetch_all(sql, params)
            chunk_ms = (time.perf_counter() - t0) * 1000.0
            self._log.info(
                "Fetched recap window chunk",
                periode=periode,
                chunk_start=chunk_start.isoformat(),
                chunk_end=chunk_end.isoformat(),
                raw_rows=len(raw_rows),
                elapsed_ms=round(chunk_ms, 1),
            )
            for raw in raw_rows:
                ot_r_tests = _clean(raw[2])
                r_test_versions = _clean(raw[3])
                if allowed_tests is not None:
                    r_tests = self._version_to_test.get(r_test_versions or "")
                    if r_tests is None:
                        if ot_r_tests and ot_r_tests in allowed_tests:
                            r_tests = ot_r_tests
                        else:
                            continue
                else:
                    r_tests = ot_r_tests or self._version_to_test.get(r_test_versions or "")

                r_order_tests = _clean(raw[4])
                if not r_order_tests or not r_tests:
                    skipped += 1
                    continue

                ext_sample_id = _clean(raw[0])
                r_orders = _clean(raw[1]) or ""
                instrument_id = _clean(raw[5]) or ""
                work_unit = _clean(raw[6]) or ""
                jum = int(raw[7] or 0)
                if len(raw) >= 13:
                    val_runs = int(raw[8] or 0)
                    rr_flags = int(raw[9] or 0)
                    val_dt = _normalize_date_str(raw[10])
                    s_flag = _clean(raw[11])
                    sample_id = _clean(raw[12])
                else:
                    val_runs = jum
                    rr_flags = 0
                    val_dt = None
                    s_flag = None
                    sample_id = None

                key = (ext_sample_id, r_orders, r_tests, r_order_tests, instrument_id, work_unit)
                totals[key] += jum
                val_totals[key] += val_runs
                rerun_flag_totals[key] += rr_flags
                if val_dt and (key not in max_val_dates or val_dt > max_val_dates[key]):
                    max_val_dates[key] = val_dt
                if s_flag:
                    flag_sets[key].add(s_flag)
                if key not in sample_classes:
                    sample_classes[key] = classify_sample(
                        ext_sample_id,
                        sample_id,
                        patient_prefixes=patient_prefixes,
                        qc_patterns=qc_patterns,
                    )

        seen_keys: set[tuple[str, str, str]] = set()
        collisions: set[tuple[str, str, str]] = set()
        rows: list[RecapRow] = []
        for key, jum in totals.items():
            ext_sample_id, r_orders, r_tests, r_order_tests, instrument_id, work_unit = key
            row_key = (r_order_tests, instrument_id, work_unit)
            if row_key in seen_keys:
                collisions.add(row_key)
            else:
                seen_keys.add(row_key)
            instrument_name = (
                (self._instrument_names.get(instrument_id) or instrument_id)
                if instrument_id
                else "Manual / Tanpa Alat"
            )
            val_runs = val_totals[key]
            flags = ",".join(sorted(flag_sets[key])) if flag_sets[key] else None
            rows.append(
                RecapRow(
                    periode=periode,
                    ext_sample_id=ext_sample_id,
                    r_orders=r_orders,
                    r_order_tests=r_order_tests,
                    r_tests=r_tests,
                    test_name=self._test_names.get(r_tests),
                    external_code=self._external_codes.get(r_tests),
                    jum=jum,
                    instrument_id=instrument_id,
                    instrument_name=instrument_name,
                    work_unit=work_unit,
                    validated_runs=val_runs,
                    has_validated=(val_runs > 0),
                    rerun_flag_runs=rerun_flag_totals[key],
                    sample_class=sample_classes.get(key, "PATIENT"),
                    val_date=max_val_dates.get(key),
                    flag_codes=flags,
                )
            )

        if collisions:
            self._log.warning(
                "Multiple aggregate keys share the same (r_order_tests, instrument_id, work_unit)",
                periode=periode,
                colliding_keys=len(collisions),
            )

        self.last_skipped = skipped
        if skipped:
            self._log.warning(
                "Skipped aggregate rows without order-test id",
                periode=periode,
                skipped=skipped,
            )
        self._log.info(
            "Aggregated period counts",
            periode=periode,
            rows=len(rows),
            distinct_instruments=len({r.instrument_id for r in rows}),
        )
        return rows

    def explain_period_query(self, periode: str) -> ExplainResult:
        """Run read-only ``EXPLAIN SELECT ...`` on the first chunk or fallback to a 1-day probe."""
        self._ensure_catalogs()
        instruments = self._settings.parsed_instrument_ids()
        start_date, end_date = parse_period(periode)
        windows = split_date_range(start_date, end_date, self._settings.recap_chunk_days)
        chunk_start, chunk_end = windows[0]
        sql_version_ids = (
            sorted(self._version_to_test)
            if (instruments and self._version_to_test and len(self._version_to_test) <= _MAX_INLINE_VERSION_IDS)
            else None
        )
        sql_template, params = self.build_window_query(
            chunk_start,
            chunk_end,
            version_ids=sql_version_ids,
        )
        select_sql = render_readonly_inline_sql(sql_template, params)

        try:
            rows = self._client.fetch_all(f"EXPLAIN {select_sql}")
            plan_text = "\n".join(str(r[0]) for r in rows if r and r[0] is not None)
            return ExplainResult(select_sql=select_sql, plan_text=plan_text)
        except Exception as exc:
            probe_end = min(start_date + timedelta(days=1), end_date)
            probe_sql, probe_params = self.build_window_query(
                start_date,
                probe_end,
                version_ids=sql_version_ids,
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

    def inspect_indexes(self) -> list[IndexInfo]:
        """Inspect read-only index definitions on Cobas Infinity recap source tables."""
        nolock = self._nolock()
        sql_info_schema = (
            f"SELECT {nolock}"
            "TABLE_NAME, INDEX_NAME, COLUMN_NAME, ORDINAL_POSITION, NON_UNIQUE "
            "FROM INFORMATION_SCHEMA.INDEXES "
            "WHERE TABLE_NAME IN ("
            "'tResults', 'tOrders', 'tOrderTests', "
            "'tTestVersions', 'tconTestMapping', 'thcaExportIETestMapping', 'tInstruments'"
            ") "
            "ORDER BY TABLE_NAME ASC, INDEX_NAME ASC, ORDINAL_POSITION ASC"
        )
        try:
            rows = self._client.fetch_all(sql_info_schema)
            grouped: dict[tuple[str, str], tuple[list[str], bool | None]] = {}
            for row in rows:
                tbl = _clean(row[0]) or ""
                idx_name = _clean(row[1]) or ""
                col_name = _clean(row[2])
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
            "'SQLUser.tTestVersions', 'SQLUser.tconTestMapping', "
            "'SQLUser.thcaExportIETestMapping', 'SQLUser.tInstruments'"
            ") "
            "ORDER BY parent ASC, Name ASC"
        )
        rows = self._client.fetch_all(sql_dict)
        return [
            IndexInfo(
                table_name=(_clean(r[0]) or "").replace("SQLUser.", ""),
                index_name=_clean(r[1]) or "",
                columns=_clean(r[2]) or "",
                is_unique=None if r[3] is None else bool(r[3]),
            )
            for r in rows
        ]
