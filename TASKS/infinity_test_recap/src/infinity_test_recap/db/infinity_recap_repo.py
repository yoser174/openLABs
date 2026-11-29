"""Read-only aggregate query against Cobas Infinity for per-period test counts."""

from __future__ import annotations

import re
import time
from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

import structlog

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import (
    InfinityReadOnlyClient,
    render_readonly_inline_sql,
)
from infinity_test_recap.models import (
    InstrumentModuleRow,
    QcCalRow,
    ReagentBottleRow,
    RecapRow,
)
from infinity_test_recap.periods import parse_period, split_date_range

_MAX_INLINE_VERSION_IDS = 500
_QC_TEST_BATCH_SIZE = 100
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


def _parse_datetime(value: object) -> datetime | None:
    if value is None:
        return None
    if isinstance(value, datetime):
        return value
    if isinstance(value, date):
        return datetime(value.year, value.month, value.day)
    s = str(value).strip()
    if not s:
        return None
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d"):
        try:
            return datetime.strptime(s[:19], fmt)
        except ValueError:
            continue
    return None


def _is_truthy_bit(value: object) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)):
        return int(value) != 0
    s = str(value or "").strip().lower()
    return s in {"1", "true", "t", "y", "yes"}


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


@dataclass(slots=True)
class _RecapAcc:
    jum: int = 0
    validated_runs: int = 0
    rerun_flag_runs: int = 0
    dilution_runs: int = 0
    manual_runs: int = 0
    module_id: str = ""
    reagent_lot: str | None = None
    is_stat: bool = False
    max_val_date: str | None = None
    flag_codes: set[str] = field(default_factory=set)
    sample_class: str = "PATIENT"
    has_patient: bool = True
    host_id: str = ""
    order_origin: str = ""
    register_user: str = ""
    rack_info: str = ""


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
        self._test_uses: dict[str, int] = {}
        self._external_codes: dict[str, str] = {}
        self._version_to_test: dict[str, str] = {}
        self._instrument_names: dict[str, str] = {}
        self._instrument_tests: list[tuple[str, str]] = []
        self._qc_controls_loaded = False
        self._qc_controls: dict[str, str] = {}
        self._qc_lots_loaded = False
        self._qc_lots: dict[str, str] = {}

    @property
    def test_use_catalog(self) -> dict[str, int]:
        """Cached ``tTests.TestID -> Use`` catalog (``Use = 2`` marks panel headers)."""
        return dict(self._test_uses)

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
        """Small catalog query: ``tTests.(TestID, TestName, Use)`` (deduped in Python)."""
        return f"SELECT {self._nolock()}t.TestID, t.TestName, t.Use FROM SQLUser.tTests t"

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
    o.SampleID            AS sample_id,
    agg.module_id         AS module_id,
    agg.dilution_runs     AS dilution_runs,
    agg.manual_runs       AS manual_runs,
    agg.reagent_lot       AS reagent_lot,
    agg.is_stat           AS is_stat,
    CASE WHEN o.rPatients IS NOT NULL THEN 1 ELSE 0 END AS has_patient,
    o.HostID              AS host_id,
    o.Origin              AS order_origin,
    agg.register_user     AS register_user,
    agg.rack_number       AS rack_number,
    agg.rack_position     AS rack_position
FROM (
    SELECT
        r.rOrderTests   AS r_order_tests,
        r.rTestVersions AS r_test_versions,
        r.rInstruments  AS r_instruments,
        r.WorkUnit      AS work_unit,
        COUNT(*)        AS jum,
        SUM(
            CASE
                WHEN r.ValStatus = '1'
                 AND r.ValueResult IS NOT NULL
                 AND r.ValueResult <> ''
                 AND r.ValueResult <> '.'
                 AND r.ValueResult <> '-'
                THEN 1 ELSE 0
            END
        ) AS validated_runs,
        SUM(CASE WHEN r.Rerun <> '0' AND r.Rerun IS NOT NULL THEN 1 ELSE 0 END) AS rerun_flag_runs,
        MAX(CASE WHEN r.ValStatus = '1' THEN r.ValDate ELSE NULL END) AS val_date,
        MAX(r.FlagStatus) AS sample_flag,
        MAX(r.InstrumentModuleID) AS module_id,
        SUM(
            CASE
                WHEN (r.DilutionFactor IS NOT NULL AND r.DilutionFactor <> '')
                  OR (r.InstrumentDilutionInfo IS NOT NULL AND r.InstrumentDilutionInfo <> '')
                THEN 1 ELSE 0
            END
        ) AS dilution_runs,
        SUM(CASE WHEN r.ManualResultUser IS NOT NULL AND r.ManualResultUser <> '' THEN 1 ELSE 0 END) AS manual_runs,
        MAX(r.ReagentLot1) AS reagent_lot,
        MAX(CASE WHEN r.TestMadeStat > 0 THEN 1 ELSE 0 END) AS is_stat,
        MAX(r.RegisterUser) AS register_user,
        MAX(r.RackNumber)   AS rack_number,
        MAX(r.RackPosition) AS rack_position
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

    def build_carryover_query(
        self,
        carry_start: date,
        period_start: date,
        period_end: date,
        *,
        version_ids: Sequence[str] | None = None,
    ) -> tuple[str, list[object]]:
        """Build index-friendly query for late-month orders validated inside ``[period_start, period_end)``."""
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
    o.SampleID            AS sample_id,
    agg.module_id         AS module_id,
    agg.dilution_runs     AS dilution_runs,
    agg.manual_runs       AS manual_runs,
    agg.reagent_lot       AS reagent_lot,
    agg.is_stat           AS is_stat,
    CASE WHEN o.rPatients IS NOT NULL THEN 1 ELSE 0 END AS has_patient,
    o.HostID              AS host_id,
    o.Origin              AS order_origin,
    agg.register_user     AS register_user,
    agg.rack_number       AS rack_number,
    agg.rack_position     AS rack_position
FROM (
    SELECT
        r.rOrderTests   AS r_order_tests,
        r.rTestVersions AS r_test_versions,
        r.rInstruments  AS r_instruments,
        r.WorkUnit      AS work_unit,
        COUNT(*)        AS jum,
        SUM(
            CASE
                WHEN r.ValStatus = '1'
                 AND r.ValueResult IS NOT NULL
                 AND r.ValueResult <> ''
                 AND r.ValueResult <> '.'
                 AND r.ValueResult <> '-'
                THEN 1 ELSE 0
            END
        ) AS validated_runs,
        SUM(CASE WHEN r.Rerun <> '0' AND r.Rerun IS NOT NULL THEN 1 ELSE 0 END) AS rerun_flag_runs,
        MAX(CASE WHEN r.ValStatus = '1' THEN r.ValDate ELSE NULL END) AS val_date,
        MAX(r.FlagStatus) AS sample_flag,
        MAX(r.InstrumentModuleID) AS module_id,
        SUM(
            CASE
                WHEN (r.DilutionFactor IS NOT NULL AND r.DilutionFactor <> '')
                  OR (r.InstrumentDilutionInfo IS NOT NULL AND r.InstrumentDilutionInfo <> '')
                THEN 1 ELSE 0
            END
        ) AS dilution_runs,
        SUM(CASE WHEN r.ManualResultUser IS NOT NULL AND r.ManualResultUser <> '' THEN 1 ELSE 0 END) AS manual_runs,
        MAX(r.ReagentLot1) AS reagent_lot,
        MAX(CASE WHEN r.TestMadeStat > 0 THEN 1 ELSE 0 END) AS is_stat,
        MAX(r.RegisterUser) AS register_user,
        MAX(r.RackNumber)   AS rack_number,
        MAX(r.RackPosition) AS rack_position
    FROM SQLUser.tResults r
    WHERE r.RegisterDate >= ?
      AND r.RegisterDate <  ?
      AND {noindex}r.ValStatus = '1'
      AND {noindex}r.ValDate >= ?
      AND {noindex}r.ValDate <  ?
{version_clause}{instrument_clause}    GROUP BY r.rOrderTests, r.rTestVersions, r.rInstruments, r.WorkUnit
) agg
INNER JOIN SQLUser.tOrderTests ot ON ot.ID = agg.r_order_tests
INNER JOIN SQLUser.tOrders o      ON o.ID = ot.rOrders
"""
        return sql, [
            _format_date_param(carry_start),
            _format_date_param(period_start),
            _format_date_param(period_start),
            _format_date_param(period_end),
        ]

    def _ensure_catalogs(self) -> None:
        if self._catalogs_loaded:
            return

        names: dict[str, str] = {}
        uses: dict[str, int] = {}
        for row in self._client.fetch_all(self.test_name_query()):
            test_id = _clean(row[0])
            test_name = _clean(row[1])
            if test_id and test_name and test_id not in names:
                names[test_id] = test_name
            if test_id and len(row) >= 3 and row[2] is not None and test_id not in uses:
                try:
                    uses[test_id] = int(row[2])
                except (TypeError, ValueError):
                    pass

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
        self._test_uses = uses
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

        acc_map: dict[tuple[str | None, str, str, str, str, str], _RecapAcc] = {}
        patient_prefixes = self._settings.parsed_patient_sample_prefixes()
        qc_patterns = self._settings.parsed_qc_sample_patterns()
        skipped = 0

        def _consume_raw_rows(raw_rows: Sequence[tuple[object, ...]]) -> None:
            nonlocal skipped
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
                n_cols = len(raw)
                if n_cols >= 13:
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

                if n_cols >= 18:
                    mod_id = _clean(raw[13]) or ""
                    dil_runs = int(raw[14] or 0)
                    man_runs = int(raw[15] or 0)
                    rlot = _clean(raw[16])
                    stat_row = _is_truthy_bit(raw[17])
                else:
                    mod_id = ""
                    dil_runs = 0
                    man_runs = 0
                    rlot = None
                    stat_row = False

                if n_cols >= 24:
                    has_pat = _is_truthy_bit(raw[18])
                    h_id = (_clean(raw[19]) or "")[:40]
                    orig = (_clean(raw[20]) or "")[:40]
                    reg_user = (_clean(raw[21]) or "")[:80]
                    r_num = _clean(raw[22]) or ""
                    r_pos = _clean(raw[23]) or ""
                    if r_num and r_pos:
                        r_info = f"{r_num}:{r_pos}"[:60]
                    else:
                        r_info = (r_num or r_pos)[:60]
                else:
                    has_pat = True
                    h_id = ""
                    orig = ""
                    reg_user = ""
                    r_info = ""

                key = (ext_sample_id, r_orders, r_tests, r_order_tests, instrument_id, work_unit)
                acc = acc_map.get(key)
                if acc is None:
                    acc = _RecapAcc(
                        sample_class=classify_sample(
                            ext_sample_id,
                            sample_id,
                            patient_prefixes=patient_prefixes,
                            qc_patterns=qc_patterns,
                        ),
                        has_patient=has_pat,
                        host_id=h_id,
                        order_origin=orig,
                        register_user=reg_user,
                        rack_info=r_info,
                    )
                    acc_map[key] = acc
                else:
                    if not has_pat:
                        acc.has_patient = False
                    if h_id and not acc.host_id:
                        acc.host_id = h_id
                    if orig and not acc.order_origin:
                        acc.order_origin = orig
                    if reg_user and not acc.register_user:
                        acc.register_user = reg_user
                    if r_info and not acc.rack_info:
                        acc.rack_info = r_info

                acc.jum += jum
                acc.validated_runs += val_runs
                acc.rerun_flag_runs += rr_flags
                acc.dilution_runs += dil_runs
                acc.manual_runs += man_runs
                if mod_id and not acc.module_id:
                    acc.module_id = mod_id
                if rlot and not acc.reagent_lot:
                    acc.reagent_lot = rlot
                if stat_row:
                    acc.is_stat = True
                if val_dt and (not acc.max_val_date or val_dt > acc.max_val_date):
                    acc.max_val_date = val_dt
                if s_flag:
                    acc.flag_codes.add(s_flag)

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
            _consume_raw_rows(raw_rows)

        carry_days = int(getattr(self._settings, "recap_carryover_days", 0) or 0)
        if carry_days > 0:
            carry_start = start_date - timedelta(days=carry_days)
            carry_sql, carry_params = self.build_carryover_query(
                carry_start,
                start_date,
                end_date,
                version_ids=sql_version_ids,
            )
            try:
                t0 = time.perf_counter()
                carry_rows = self._client.fetch_all(carry_sql, carry_params)
                carry_ms = (time.perf_counter() - t0) * 1000.0
                if carry_rows:
                    self._log.info(
                        "Fetched midnight-cutoff carryover orders",
                        periode=periode,
                        carry_start=carry_start.isoformat(),
                        period_start=start_date.isoformat(),
                        raw_rows=len(carry_rows),
                        elapsed_ms=round(carry_ms, 1),
                    )
                    _consume_raw_rows(carry_rows)
            except Exception as exc:
                self._log.warning(
                    "Carryover cutoff query failed; continuing regular window recap",
                    periode=periode,
                    error=str(exc),
                )

        seen_keys: set[tuple[str, str, str]] = set()
        collisions: set[tuple[str, str, str]] = set()
        rows: list[RecapRow] = []
        for key, acc in acc_map.items():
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
            flags = ",".join(sorted(acc.flag_codes)) if acc.flag_codes else None
            rows.append(
                RecapRow(
                    periode=periode,
                    ext_sample_id=ext_sample_id,
                    r_orders=r_orders,
                    r_order_tests=r_order_tests,
                    r_tests=r_tests,
                    test_name=self._test_names.get(r_tests),
                    external_code=self._external_codes.get(r_tests),
                    jum=acc.jum,
                    instrument_id=instrument_id,
                    instrument_name=instrument_name,
                    work_unit=work_unit,
                    validated_runs=acc.validated_runs,
                    has_validated=(acc.validated_runs > 0),
                    rerun_flag_runs=acc.rerun_flag_runs,
                    sample_class=acc.sample_class,
                    val_date=acc.max_val_date,
                    flag_codes=flags,
                    module_id=acc.module_id,
                    dilution_runs=acc.dilution_runs,
                    manual_runs=acc.manual_runs,
                    reagent_lot=acc.reagent_lot,
                    is_stat=acc.is_stat,
                    has_patient=acc.has_patient,
                    host_id=acc.host_id,
                    order_origin=acc.order_origin,
                    register_user=acc.register_user,
                    rack_info=acc.rack_info,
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

    def _ensure_qc_catalogs(self) -> None:
        """Lazy-load small ``tqcControls`` and ``tqcLots`` lookups once per repo."""
        if not self._qc_controls_loaded:
            ctrls: dict[str, str] = {}
            try:
                sql = f"SELECT {self._nolock()}ID, Name, LongName FROM SQLUser.tqcControls"
                for row in self._client.fetch_all(sql):
                    cid = _clean(row[0])
                    name = _clean(row[1])
                    long_name = _clean(row[2]) if len(row) >= 3 else None
                    if cid:
                        ctrls[cid] = long_name or name or cid
            except Exception as exc:
                self._log.warning("Could not load tqcControls catalog", error=str(exc))
            self._qc_controls = ctrls
            self._qc_controls_loaded = True

        if not self._qc_lots_loaded:
            lots: dict[str, str] = {}
            try:
                sql = f"SELECT {self._nolock()}ID, LotNum FROM SQLUser.tqcLots"
                for row in self._client.fetch_all(sql):
                    lid = _clean(row[0])
                    lnum = _clean(row[1])
                    if lid and lnum:
                        lots[lid] = lnum
            except Exception as exc:
                self._log.warning("Could not load tqcLots catalog", error=str(exc))
            self._qc_lots = lots
            self._qc_lots_loaded = True

    def fetch_instrument_modules(self) -> list[InstrumentModuleRow]:
        """Fetch instrument modules from ``SQLUser.tInstrumentModules``."""
        nolock = self._nolock()
        sql = (
            f"SELECT {nolock}ID, rInstruments, ModuleCode, Description, AnalyserCode, AnalyserNumber "
            "FROM SQLUser.tInstrumentModules"
        )
        modules: list[InstrumentModuleRow] = []
        seen: set[str] = set()
        for row in self._client.fetch_all(sql):
            mod_id = _clean(row[0])
            if not mod_id or mod_id in seen:
                continue
            seen.add(mod_id)
            inst_id = _clean(row[1]) if len(row) >= 2 else None
            mod_code = _clean(row[2]) if len(row) >= 3 else None
            desc = _clean(row[3]) if len(row) >= 4 else None
            if not inst_id and len(row) >= 6:
                ac = _clean(row[4])
                an = _clean(row[5])
                if ac and an:
                    inst_id = f"{ac}||{an}"
            modules.append(
                InstrumentModuleRow(
                    module_id=mod_id,
                    instrument_id=inst_id,
                    module_code=mod_code,
                    description=desc,
                )
            )
        return modules

    def build_qc_cal_query(
        self,
        start_ts: str,
        end_ts: str,
        *,
        test_ids: Sequence[int] | None = None,
    ) -> tuple[str, list[object]]:
        """Build read-only ``tqcResults`` aggregate query using ``rTestDateOrderIndex``."""
        noindex = "%NOINDEX " if self._settings.infinity_noindex_hints else ""
        test_clause = ""
        if test_ids:
            test_literals = ", ".join(str(int(t)) for t in test_ids)
            test_clause = f"      AND q.rTest IN ({test_literals})\n"

        inst_clause = ""
        instruments = self._settings.parsed_instrument_ids()
        if instruments:
            inst_literals = ", ".join(_quote_sql_literal(inst) for inst in instruments)
            inst_clause = f"      AND {noindex}q.rInstrument IN ({inst_literals})\n"

        sql = f"""
SELECT
    {self._nolock()}q.rInstrument AS instrument_id,
    q.rModule AS module_id,
    q.WorkUnits AS work_unit,
    q.rTest AS r_tests,
    q.Calibrator AS is_calibrator,
    q.rControl AS r_control,
    COUNT(*) AS run_count,
    SUM(CASE WHEN q.ManualResult IS NOT NULL AND q.ManualResult > 0 THEN 1 ELSE 0 END) AS manual_runs,
    SUM(CASE WHEN q.Alarms IS NOT NULL AND q.Alarms <> '' THEN 1 ELSE 0 END) AS alarm_runs
FROM SQLUser.tqcResults q
WHERE q.ResultDateTime >= ?
  AND q.ResultDateTime < ?
{test_clause}{inst_clause}GROUP BY q.rInstrument, q.rModule, q.WorkUnits, q.rTest, q.Calibrator, q.rControl
"""
        return sql, [start_ts, end_ts]

    def fetch_period_qc_cal(self, periode: str) -> list[QcCalRow]:
        """Fetch native QC and calibration counts from ``SQLUser.tqcResults`` for ``periode``."""
        self._ensure_catalogs()
        self._ensure_qc_catalogs()

        start_date, end_date = parse_period(periode)
        start_ts = f"{start_date:%Y%m%d}000000"
        end_ts = f"{end_date:%Y%m%d}000000"

        candidate_test_strs: set[str] = set()
        if self._settings.parsed_instrument_ids():
            candidate_test_strs.update(self._version_to_test.values())
            candidate_test_strs.update(t for _, t in self._instrument_tests)
        else:
            candidate_test_strs.update(self._test_names.keys())
            candidate_test_strs.update(self._version_to_test.values())

        numeric_tests = sorted(int(t) for t in candidate_test_strs if t and t.isdigit())
        batches: list[list[int] | None] = (
            [
                numeric_tests[i : i + _QC_TEST_BATCH_SIZE]
                for i in range(0, len(numeric_tests), _QC_TEST_BATCH_SIZE)
            ]
            if numeric_tests
            else [None]
        )

        # (instrument_id, module_id, work_unit, r_tests, run_type, control_name) -> [run, manual, alarm]
        grouped: dict[tuple[str, str, str, str, str, str], list[int]] = defaultdict(
            lambda: [0, 0, 0]
        )
        for batch in batches:
            sql, params = self.build_qc_cal_query(start_ts, end_ts, test_ids=batch)
            for raw in self._client.fetch_all(sql, params):
                inst_id = _clean(raw[0]) or ""
                mod_id = _clean(raw[1]) or ""
                work_unit = _clean(raw[2]) or ""
                r_tests = _clean(raw[3])
                if not r_tests:
                    continue
                run_type = "CALIBRATOR" if _is_truthy_bit(raw[4]) else "QC"
                ctrl_id = _clean(raw[5])
                if ctrl_id:
                    ctrl_name = self._qc_controls.get(ctrl_id) or ctrl_id
                else:
                    ctrl_name = "Calibrator" if run_type == "CALIBRATOR" else ""

                key = (inst_id, mod_id, work_unit, r_tests, run_type, ctrl_name)
                bucket = grouped[key]
                bucket[0] += int(raw[6] or 0)
                bucket[1] += int(raw[7] or 0)
                bucket[2] += int(raw[8] or 0)

        rows = [
            QcCalRow(
                periode=periode,
                instrument_id=k[0],
                module_id=k[1],
                work_unit=k[2],
                r_tests=k[3],
                run_type=k[4],
                control_name=k[5],
                run_count=vals[0],
                manual_runs=vals[1],
                alarm_runs=vals[2],
            )
            for k, vals in grouped.items()
            if vals[0] > 0
        ]
        self._log.info(
            "Fetched native QC/Cal counts",
            periode=periode,
            rows=len(rows),
            qc_runs=sum(r.run_count for r in rows if r.run_type == "QC"),
            cal_runs=sum(r.run_count for r in rows if r.run_type == "CALIBRATOR"),
        )
        return rows

    def fetch_period_reagent_bottles(self, periode: str) -> list[ReagentBottleRow]:
        """Fetch physical reagent cassette/bottle loads and discards from ``SQLUser.tqcBottles``."""
        self._ensure_qc_catalogs()
        start_date, end_date = parse_period(periode)
        start_dt = datetime(start_date.year, start_date.month, start_date.day)
        end_dt = datetime(end_date.year, end_date.month, end_date.day)
        start_param = start_dt.strftime("%Y-%m-%d 00:00:00")
        end_param = end_dt.strftime("%Y-%m-%d 00:00:00")

        inst_clause = ""
        instruments = self._settings.parsed_instrument_ids()
        if instruments:
            inst_literals = ", ".join(_quote_sql_literal(inst) for inst in instruments)
            inst_clause = f"  AND b.rInstruments IN ({inst_literals})\n"

        sql = f"""
SELECT
    {self._nolock()}b.rInstruments,
    b.rModules,
    b.rTests,
    b.ChangeDateTime,
    b.DiscardedDateTime,
    b.rLotR1,
    b.rLotR2
FROM SQLUser.tqcBottles b
WHERE (
    (b.ChangeDateTime >= ? AND b.ChangeDateTime < ?)
    OR (b.DiscardedDateTime >= ? AND b.DiscardedDateTime < ?)
)
{inst_clause}"""
        raw_rows = self._client.fetch_all(sql, [start_param, end_param, start_param, end_param])

        loaded_cnt: dict[tuple[str, str, str], int] = defaultdict(int)
        discarded_cnt: dict[tuple[str, str, str], int] = defaultdict(int)
        lot_sets: dict[tuple[str, str, str], set[str]] = defaultdict(set)

        for raw in raw_rows:
            inst_id = _clean(raw[0]) or ""
            mod_id = _clean(raw[1]) or ""
            r_tests = _clean(raw[2])
            if not r_tests:
                continue
            chg_dt = _parse_datetime(raw[3])
            dis_dt = _parse_datetime(raw[4])
            key = (inst_id, mod_id, r_tests)

            in_range = False
            if chg_dt is not None and start_dt <= chg_dt < end_dt:
                loaded_cnt[key] += 1
                in_range = True
            if dis_dt is not None and start_dt <= dis_dt < end_dt:
                discarded_cnt[key] += 1
                in_range = True
            if not in_range:
                continue

            for lot_col in (raw[5] if len(raw) > 5 else None, raw[6] if len(raw) > 6 else None):
                lot_id = _clean(lot_col)
                if lot_id:
                    lot_sets[key].add(self._qc_lots.get(lot_id) or lot_id)

        all_keys = sorted(set(loaded_cnt.keys()) | set(discarded_cnt.keys()))
        rows: list[ReagentBottleRow] = []
        for k in all_keys:
            lots_sorted = sorted(lot_sets.get(k, set()))
            rows.append(
                ReagentBottleRow(
                    periode=periode,
                    instrument_id=k[0],
                    module_id=k[1],
                    r_tests=k[2],
                    bottles_loaded=loaded_cnt.get(k, 0),
                    bottles_discarded=discarded_cnt.get(k, 0),
                    distinct_lots=len(lots_sorted),
                    lot_numbers=", ".join(lots_sorted) if lots_sorted else None,
                )
            )
        self._log.info(
            "Fetched reagent bottle tracking",
            periode=periode,
            rows=len(rows),
            bottles_loaded=sum(r.bottles_loaded for r in rows),
            bottles_discarded=sum(r.bottles_discarded for r in rows),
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
