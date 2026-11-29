"""Strictly read-only diagnostic analyzer for unregistered Cobas Infinity runs.

Investigates two technical pathways where analyzer tests run without a registered
SIMRS order/Sample ID can appear in Cobas Infinity:
- Jalur A: ``tOrders`` / ``tOrderTests`` / ``tResults`` without ``ExtSampleID``,
  ``HostID``, ``WithDemographics``, or ``rPatients``.
- Jalur B: ``tconIncidences``, bounded ``tconTraces`` per instrument, and
  ``tconWorkingConditions``.
"""

from __future__ import annotations

from dataclasses import asdict, dataclass
from datetime import date, datetime, timedelta, timezone
from typing import Any

import structlog

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import InfinityReadOnlyClient
from infinity_test_recap.db.schema_inspector import validate_identifier
from infinity_test_recap.periods import split_date_range

_HOROLOG_EPOCH = date(1840, 12, 31)
_MAX_TRACE_INSTRUMENTS = 25


def date_to_horolog(value: date) -> int:
    """Convert a calendar date into InterSystems Cache ``$HOROLOG`` day integer."""
    return (value - _HOROLOG_EPOCH).days


def horolog_to_iso(value: object) -> str:
    """Convert a ``$HOROLOG`` day value into ISO ``YYYY-MM-DD`` when valid."""
    if value is None:
        return ""
    text_val = str(value).strip()
    if not text_val:
        return ""
    if text_val.isdigit() or (text_val.startswith("-") and text_val[1:].isdigit()):
        try:
            day_num = int(text_val)
            return (_HOROLOG_EPOCH + timedelta(days=day_num)).isoformat()
        except (OverflowError, ValueError):
            return text_val
    return text_val


def _clean_str(value: object, max_len: int = 120) -> str:
    if value is None:
        return ""
    cleaned = " ".join(str(value).replace("\r", " ").replace("\n", " ").replace("\t", " ").split())
    if max_len > 3 and len(cleaned) > max_len:
        return cleaned[: max_len - 3] + "..."
    return cleaned[:max_len]


def _to_int(value: object, default: int = 0) -> int:
    if value is None:
        return default
    if isinstance(value, bool):
        return 1 if value else 0
    try:
        return int(float(str(value).strip()))
    except (TypeError, ValueError):
        return default


def _to_bool(value: object) -> bool:
    if value is None:
        return False
    if isinstance(value, bool):
        return value
    s = str(value).strip().upper()
    return s in {"1", "TRUE", "T", "Y", "YES"}


def _format_iso(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, datetime):
        return value.date().isoformat()
    if isinstance(value, date):
        return value.isoformat()
    return _clean_str(value, 32)


def _parse_analyser_pairs(
    instrument_names: dict[str, str],
) -> list[tuple[int, int, str, str]]:
    """Extract unique ``(AnalyserCode, AnalyserNumber, inst_id, inst_name)`` pairs."""
    pairs: list[tuple[int, int, str, str]] = []
    seen: set[tuple[int, int]] = set()
    for inst_id, inst_name in sorted(instrument_names.items()):
        if "||" not in inst_id:
            continue
        left, right = inst_id.split("||", 1)
        left_s = left.strip()
        right_s = right.strip()
        if not (left_s.isdigit() and right_s.isdigit()):
            continue
        key = (int(left_s), int(right_s))
        if key in seen:
            continue
        seen.add(key)
        pairs.append((key[0], key[1], inst_id, inst_name or inst_id))
        if len(pairs) >= _MAX_TRACE_INSTRUMENTS:
            break
    return pairs


@dataclass(frozen=True, slots=True)
class OrderRunBreakdownRow:
    """Aggregated breakdown of ``tResults`` joined to ``tOrderTests`` & ``tOrders``."""

    instrument_id: str
    instrument_name: str
    has_ext_sample_id: bool
    has_host_id: bool
    with_demographics: bool
    has_patient: bool
    has_validated: bool
    order_use: str
    order_origin: str
    sent_to_analyser: bool
    order_test_cnt: int
    total_runs: int


@dataclass(frozen=True, slots=True)
class UnregisteredSampleRow:
    """Sanitized operational row for an order/run missing SIMRS link or demographics."""

    register_date: str
    instrument_id: str
    instrument_name: str
    sample_id: str
    ext_sample_id: str
    instrument_sample_id: str
    with_demographics: bool
    has_patient: bool
    host_id: str
    origin: str
    order_use: str
    rack_number: str
    rack_position: str
    sequence_number: str
    val_status: str
    r_tests: str
    test_name: str
    register_user: str
    run_count: int


@dataclass(frozen=True, slots=True)
class IncidenceSummaryRow:
    """Grouped count of ``tconIncidences`` entries per analyzer, level, and code."""

    analyser_code: int
    analyser_number: int
    instrument_name: str
    level: str
    code: str
    row_count: int
    min_day: str
    max_day: str
    min_day_iso: str
    max_day_iso: str
    sample_val_min: str
    sample_val_max: str


@dataclass(frozen=True, slots=True)
class IncidenceSampleRow:
    """Sample row from ``tconIncidences`` matching errors or sample/order keywords."""

    analyser_code: int
    analyser_number: int
    instrument_name: str
    horolog_day: str
    day_iso: str
    seq: str
    level: str
    code: str
    valores: str


@dataclass(frozen=True, slots=True)
class TraceTypeSummaryRow:
    """Grouped summary from bounded per-instrument ``tconTraces`` probes."""

    analyser_code: int
    analyser_number: int
    instrument_name: str
    index6: str
    index7: str
    sampled_rows: int
    max_day_iso: str
    sample_valores: str


@dataclass(frozen=True, slots=True)
class UnregisteredDiagnosticReport:
    """Complete read-only diagnostic report for unregistered analyzer runs."""

    generated_at: str
    schema: str
    start_date: str
    end_date: str
    horolog_start: int
    horolog_end: int
    order_breakdown: list[OrderRunBreakdownRow]
    unregistered_samples: list[UnregisteredSampleRow]
    incidence_summary: list[IncidenceSummaryRow]
    incidence_samples: list[IncidenceSampleRow]
    trace_summary: list[TraceTypeSummaryRow]
    working_conditions_columns: list[str]
    working_conditions_rows: list[list[str]]
    warnings: list[str]

    def to_dict(self) -> dict[str, Any]:
        """Serialize diagnostic report into JSON-safe dictionary."""
        return {
            "generated_at": self.generated_at,
            "schema": self.schema,
            "start_date": self.start_date,
            "end_date": self.end_date,
            "horolog_start": self.horolog_start,
            "horolog_end": self.horolog_end,
            "order_breakdown": [asdict(r) for r in self.order_breakdown],
            "unregistered_samples": [asdict(r) for r in self.unregistered_samples],
            "incidence_summary": [asdict(r) for r in self.incidence_summary],
            "incidence_samples": [asdict(r) for r in self.incidence_samples],
            "trace_summary": [asdict(r) for r in self.trace_summary],
            "working_conditions_columns": list(self.working_conditions_columns),
            "working_conditions_rows": [list(row) for row in self.working_conditions_rows],
            "warnings": list(self.warnings),
        }


class InfinityUnregisteredInspector:
    """Read-only diagnostic inspector for unregistered Cobas Infinity runs."""

    def __init__(self, client: InfinityReadOnlyClient, settings: Settings) -> None:
        self._client = client
        self._settings = settings
        self._log = structlog.get_logger("unregistered_inspector")

    def _nolock(self) -> str:
        return "%NOLOCK " if self._settings.infinity_nolock else ""

    def _load_catalogs(
        self, schema_ident: str, warnings: list[str]
    ) -> tuple[dict[str, str], dict[str, str]]:
        instruments: dict[str, str] = {}
        tests: dict[str, str] = {}
        nolock = self._nolock()

        try:
            rows = self._client.fetch_all(
                f"SELECT {nolock}ID, Name FROM {schema_ident}.tInstruments"
            )
            for row in rows:
                inst_id = _clean_str(row[0], 80)
                if inst_id:
                    instruments[inst_id] = _clean_str(row[1], 120) or inst_id
        except Exception as exc:
            warnings.append(f"tInstruments catalog failed: {exc}")

        try:
            rows = self._client.fetch_all(
                f"SELECT {nolock}TestID, TestName FROM {schema_ident}.tTests"
            )
            for row in rows:
                test_id = _clean_str(row[0], 80)
                if test_id:
                    tests[test_id] = _clean_str(row[1], 120) or test_id
        except Exception as exc:
            warnings.append(f"tTests catalog failed: {exc}")

        return instruments, tests

    def _resolve_instrument_name(
        self,
        instruments: dict[str, str],
        inst_id: str,
    ) -> str:
        if not inst_id:
            return "Manual / Tanpa Alat"
        return instruments.get(inst_id, inst_id)

    def _fetch_order_breakdown(
        self,
        schema_ident: str,
        start_date: date,
        end_date: date,
        instruments: dict[str, str],
        warnings: list[str],
    ) -> list[OrderRunBreakdownRow]:
        nolock = self._nolock()
        merged: dict[
            tuple[str, bool, bool, bool, bool, bool, str, str, bool],
            list[int],
        ] = {}

        sql = (
            f"SELECT {nolock}"
            "  COALESCE(agg.r_instruments, '') AS instrument_id,"
            "  CASE WHEN o.ExtSampleID IS NOT NULL AND o.ExtSampleID <> '' THEN 1 ELSE 0 END AS has_ext_sample_id,"
            "  CASE WHEN o.HostID IS NOT NULL THEN 1 ELSE 0 END AS has_host_id,"
            "  CASE WHEN o.WithDemographics = 1 THEN 1 ELSE 0 END AS with_demographics,"
            "  CASE WHEN o.rPatients IS NOT NULL THEN 1 ELSE 0 END AS has_patient,"
            "  agg.has_val AS has_validated,"
            "  COALESCE(o.\"Use\", '') AS order_use,"
            "  COALESCE(o.Origin, '') AS order_origin,"
            "  CASE WHEN ot.SentToAnalyser IS NOT NULL AND ot.SentToAnalyser <> '' THEN 1 ELSE 0 END AS sent_to_analyser,"
            "  COUNT(*) AS order_test_cnt,"
            "  SUM(agg.jum) AS total_runs "
            "FROM ("
            "  SELECT"
            "    r.rOrderTests AS r_order_tests,"
            "    r.rInstruments AS r_instruments,"
            "    COUNT(*) AS jum,"
            "    MAX(CASE WHEN r.ValStatus = '1' THEN 1 ELSE 0 END) AS has_val"
            f"  FROM {schema_ident}.tResults r"
            "  WHERE r.RegisterDate >= ? AND r.RegisterDate < ?"
            "  GROUP BY r.rOrderTests, r.rInstruments"
            ") agg "
            f"INNER JOIN {schema_ident}.tOrderTests ot ON ot.ID = agg.r_order_tests "
            f"INNER JOIN {schema_ident}.tOrders o ON o.ID = ot.rOrders "
            "GROUP BY"
            "  COALESCE(agg.r_instruments, ''),"
            "  CASE WHEN o.ExtSampleID IS NOT NULL AND o.ExtSampleID <> '' THEN 1 ELSE 0 END,"
            "  CASE WHEN o.HostID IS NOT NULL THEN 1 ELSE 0 END,"
            "  CASE WHEN o.WithDemographics = 1 THEN 1 ELSE 0 END,"
            "  CASE WHEN o.rPatients IS NOT NULL THEN 1 ELSE 0 END,"
            "  agg.has_val,"
            "  COALESCE(o.\"Use\", ''),"
            "  COALESCE(o.Origin, ''),"
            "  CASE WHEN ot.SentToAnalyser IS NOT NULL AND ot.SentToAnalyser <> '' THEN 1 ELSE 0 END"
        )

        try:
            chunks = split_date_range(start_date, end_date, self._settings.recap_chunk_days)
            for chunk_start, chunk_end in chunks:
                rows = self._client.fetch_all(
                    sql,
                    (chunk_start.isoformat(), chunk_end.isoformat()),
                )
                for row in rows:
                    inst_id = _clean_str(row[0], 80)
                    key = (
                        inst_id,
                        _to_bool(row[1]),
                        _to_bool(row[2]),
                        _to_bool(row[3]),
                        _to_bool(row[4]),
                        _to_bool(row[5]),
                        _clean_str(row[6], 40),
                        _clean_str(row[7], 40),
                        _to_bool(row[8]),
                    )
                    bucket = merged.setdefault(key, [0, 0])
                    bucket[0] += _to_int(row[9], 0)
                    bucket[1] += _to_int(row[10], 0)
        except Exception as exc:
            warnings.append(f"Jalur A1 (order breakdown) failed: {exc}")
            return []

        result = [
            OrderRunBreakdownRow(
                instrument_id=key[0],
                instrument_name=self._resolve_instrument_name(instruments, key[0]),
                has_ext_sample_id=key[1],
                has_host_id=key[2],
                with_demographics=key[3],
                has_patient=key[4],
                has_validated=key[5],
                order_use=key[6],
                order_origin=key[7],
                sent_to_analyser=key[8],
                order_test_cnt=counts[0],
                total_runs=counts[1],
            )
            for key, counts in merged.items()
        ]
        result.sort(key=lambda r: (r.total_runs, r.order_test_cnt), reverse=True)
        return result

    def _fetch_unregistered_samples(
        self,
        schema_ident: str,
        start_date: date,
        end_date: date,
        sample_limit: int,
        instruments: dict[str, str],
        tests: dict[str, str],
        warnings: list[str],
    ) -> list[UnregisteredSampleRow]:
        if sample_limit <= 0:
            return []
        nolock = self._nolock()
        limit_val = max(int(sample_limit), 1)
        sql = (
            f"SELECT {nolock}TOP {limit_val} "
            "  r.RegisterDate,"
            "  r.rInstruments,"
            "  o.SampleID,"
            "  o.ExtSampleID,"
            "  o.InstrumentSampleID,"
            "  o.WithDemographics,"
            "  CASE WHEN o.rPatients IS NOT NULL THEN 1 ELSE 0 END AS has_patient,"
            "  o.HostID,"
            "  o.Origin,"
            "  o.\"Use\","
            "  r.RackNumber,"
            "  r.RackPosition,"
            "  r.SequenceNumber,"
            "  r.ValStatus,"
            "  ot.rTests,"
            "  r.RegisterUser,"
            "  1 AS run_count "
            f"FROM {schema_ident}.tResults r "
            f"INNER JOIN {schema_ident}.tOrderTests ot ON ot.ID = r.rOrderTests "
            f"INNER JOIN {schema_ident}.tOrders o ON o.ID = ot.rOrders "
            "WHERE r.RegisterDate >= ? AND r.RegisterDate < ?"
            "  AND ("
            "    o.ExtSampleID IS NULL OR o.ExtSampleID = ''"
            "    OR o.WithDemographics = 0 OR o.WithDemographics IS NULL"
            "    OR o.rPatients IS NULL"
            "    OR o.HostID IS NULL"
            "  )"
            "  AND (r.rInstruments IS NOT NULL AND r.rInstruments <> '') "
            "ORDER BY r.RegisterDate DESC, r.ID DESC"
        )
        try:
            rows = self._client.fetch_all(
                sql, (start_date.isoformat(), end_date.isoformat())
            )
        except Exception as exc:
            warnings.append(f"Jalur A2 (unregistered sample rows) failed: {exc}")
            return []

        out: list[UnregisteredSampleRow] = []
        for row in rows:
            inst_id = _clean_str(row[1], 80)
            test_code = _clean_str(row[14], 80)
            out.append(
                UnregisteredSampleRow(
                    register_date=_format_iso(row[0]),
                    instrument_id=inst_id,
                    instrument_name=self._resolve_instrument_name(instruments, inst_id),
                    sample_id=_clean_str(row[2], 60),
                    ext_sample_id=_clean_str(row[3], 60),
                    instrument_sample_id=_clean_str(row[4], 60),
                    with_demographics=_to_bool(row[5]),
                    has_patient=_to_bool(row[6]),
                    host_id=_clean_str(row[7], 40),
                    origin=_clean_str(row[8], 40),
                    order_use=_clean_str(row[9], 40),
                    rack_number=_clean_str(row[10], 40),
                    rack_position=_clean_str(row[11], 40),
                    sequence_number=_clean_str(row[12], 40),
                    val_status=_clean_str(row[13], 20),
                    r_tests=test_code,
                    test_name=tests.get(test_code, test_code),
                    register_user=_clean_str(row[15], 80),
                    run_count=_to_int(row[16], 1),
                )
            )
        return out

    def _fetch_incidence_summary(
        self,
        schema_ident: str,
        horolog_start: int,
        horolog_end: int,
        instruments: dict[str, str],
        warnings: list[str],
    ) -> list[IncidenceSummaryRow]:
        nolock = self._nolock()
        sql = (
            f"SELECT {nolock}"
            "  AnalyserCode,"
            "  AnalyserNumber,"
            "  AnalyserIndex6,"
            "  AnalyserIndex7,"
            "  COUNT(*) AS cnt,"
            "  MIN(AnalyserIndex4) AS min_day,"
            "  MAX(AnalyserIndex4) AS max_day,"
            "  MIN(Valores) AS sample_val_min,"
            "  MAX(Valores) AS sample_val_max "
            f"FROM {schema_ident}.tconIncidences "
            "WHERE AnalyserIndex4 >= ? AND AnalyserIndex4 < ? "
            "GROUP BY AnalyserCode, AnalyserNumber, AnalyserIndex6, AnalyserIndex7"
        )
        try:
            rows = self._client.fetch_all(
                sql, (str(horolog_start), str(horolog_end))
            )
        except Exception as exc:
            warnings.append(f"Jalur B1 (tconIncidences summary) failed: {exc}")
            return []

        out: list[IncidenceSummaryRow] = []
        for row in rows:
            code_int = _to_int(row[0], 0)
            num_int = _to_int(row[1], 0)
            inst_id = f"{code_int}||{num_int}"
            min_day = _clean_str(row[5], 20)
            max_day = _clean_str(row[6], 20)
            out.append(
                IncidenceSummaryRow(
                    analyser_code=code_int,
                    analyser_number=num_int,
                    instrument_name=instruments.get(inst_id, inst_id),
                    level=_clean_str(row[2], 40),
                    code=_clean_str(row[3], 80),
                    row_count=_to_int(row[4], 0),
                    min_day=min_day,
                    max_day=max_day,
                    min_day_iso=horolog_to_iso(min_day),
                    max_day_iso=horolog_to_iso(max_day),
                    sample_val_min=_clean_str(row[7], 180),
                    sample_val_max=_clean_str(row[8], 180),
                )
            )
        out.sort(key=lambda r: r.row_count, reverse=True)
        return out

    def _fetch_incidence_samples(
        self,
        schema_ident: str,
        horolog_start: int,
        horolog_end: int,
        sample_limit: int,
        instruments: dict[str, str],
        warnings: list[str],
    ) -> list[IncidenceSampleRow]:
        if sample_limit <= 0:
            return []
        nolock = self._nolock()
        limit_val = max(int(sample_limit), 1)
        sql = (
            f"SELECT {nolock}TOP {limit_val} "
            "  AnalyserCode,"
            "  AnalyserNumber,"
            "  AnalyserIndex4,"
            "  AnalyserIndex3,"
            "  AnalyserIndex6,"
            "  AnalyserIndex7,"
            "  Valores "
            f"FROM {schema_ident}.tconIncidences "
            "WHERE AnalyserIndex4 >= ? AND AnalyserIndex4 < ?"
            "  AND ("
            "    AnalyserIndex6 <> 'INFO'"
            "    OR LOWER(Valores) LIKE '%sample%'"
            "    OR LOWER(Valores) LIKE '%order%'"
            "    OR LOWER(Valores) LIKE '%unknown%'"
            "    OR LOWER(Valores) LIKE '%exist%'"
            "    OR LOWER(Valores) LIKE '%found%'"
            "    OR LOWER(Valores) LIKE '%reject%'"
            "    OR LOWER(Valores) LIKE '%unmatch%'"
            "    OR LOWER(Valores) LIKE '%barcode%'"
            "    OR LOWER(Valores) LIKE '%result%'"
            "    OR LOWER(Valores) LIKE '%muestr%'"
            "    OR LOWER(Valores) LIKE '%petic%'"
            "    OR LOWER(Valores) LIKE '%descon%'"
            "  ) "
            "ORDER BY AnalyserIndex4 DESC, AnalyserIndex3 DESC"
        )
        try:
            rows = self._client.fetch_all(
                sql, (str(horolog_start), str(horolog_end))
            )
        except Exception as exc:
            warnings.append(f"Jalur B1 (tconIncidences keyword samples) failed: {exc}")
            return []

        out: list[IncidenceSampleRow] = []
        for row in rows:
            code_int = _to_int(row[0], 0)
            num_int = _to_int(row[1], 0)
            inst_id = f"{code_int}||{num_int}"
            hday = _clean_str(row[2], 20)
            out.append(
                IncidenceSampleRow(
                    analyser_code=code_int,
                    analyser_number=num_int,
                    instrument_name=instruments.get(inst_id, inst_id),
                    horolog_day=hday,
                    day_iso=horolog_to_iso(hday),
                    seq=_clean_str(row[3], 40),
                    level=_clean_str(row[4], 40),
                    code=_clean_str(row[5], 80),
                    valores=_clean_str(row[6], 200),
                )
            )
        return out

    def _fetch_trace_summary(
        self,
        schema_ident: str,
        horolog_start: int,
        horolog_end: int,
        trace_per_instrument: int,
        instruments: dict[str, str],
        warnings: list[str],
    ) -> list[TraceTypeSummaryRow]:
        if trace_per_instrument <= 0:
            return []
        pairs = _parse_analyser_pairs(instruments)
        if not pairs:
            return []

        nolock = self._nolock()
        limit_val = max(int(trace_per_instrument), 1)
        sql = (
            f"SELECT {nolock}TOP {limit_val} "
            "  AnalyserCode,"
            "  AnalyserNumber,"
            "  AnalyserIndex3,"
            "  AnalyserIndex4,"
            "  AnalyserIndex6,"
            "  AnalyserIndex7,"
            "  Valores "
            f"FROM {schema_ident}.tconTraces "
            "WHERE AnalyserCode = ? AND AnalyserNumber = ?"
            "  AND AnalyserIndex4 >= ? AND AnalyserIndex4 < ?"
            "  AND AnalyserIndex7 <> 'GetICAWorkCondition' "
            "ORDER BY AnalyserIndex4 DESC, AnalyserIndex3 DESC"
        )

        grouped: dict[tuple[int, int, str, str, str], dict[str, Any]] = {}
        for code_int, num_int, _, inst_name in pairs:
            try:
                rows = self._client.fetch_all(
                    sql,
                    (code_int, num_int, str(horolog_start), str(horolog_end)),
                )
            except Exception as exc:
                warnings.append(
                    f"Jalur B2 (tconTraces probe {code_int}||{num_int}) failed: {exc}"
                )
                continue

            for row in rows:
                idx4 = _clean_str(row[3], 20)
                idx6 = _clean_str(row[4], 60)
                idx7 = _clean_str(row[5], 80)
                val_txt = _clean_str(row[6], 180)
                day_iso = horolog_to_iso(idx4)
                key = (code_int, num_int, inst_name, idx6, idx7)
                bucket = grouped.get(key)
                if bucket is None:
                    grouped[key] = {
                        "count": 1,
                        "max_day_iso": day_iso,
                        "sample_valores": val_txt,
                    }
                else:
                    bucket["count"] += 1
                    if day_iso > bucket["max_day_iso"]:
                        bucket["max_day_iso"] = day_iso
                    if not bucket["sample_valores"] and val_txt:
                        bucket["sample_valores"] = val_txt

        out = [
            TraceTypeSummaryRow(
                analyser_code=key[0],
                analyser_number=key[1],
                instrument_name=key[2],
                index6=key[3],
                index7=key[4],
                sampled_rows=int(data["count"]),
                max_day_iso=str(data["max_day_iso"]),
                sample_valores=str(data["sample_valores"]),
            )
            for key, data in grouped.items()
        ]
        out.sort(key=lambda r: (r.sampled_rows, r.max_day_iso), reverse=True)
        return out

    def _fetch_working_conditions(
        self,
        schema_ident: str,
        warnings: list[str],
    ) -> tuple[list[str], list[list[str]]]:
        nolock = self._nolock()
        sql = f"SELECT {nolock}TOP 50 * FROM {schema_ident}.tconWorkingConditions"
        try:
            cols, rows = self._client.fetch_with_columns(sql)
        except Exception as exc:
            warnings.append(f"Jalur B3 (tconWorkingConditions) failed: {exc}")
            return [], []

        clean_cols = [_clean_str(c, 80) for c in cols]
        clean_rows = [[_clean_str(cell, 120) for cell in row] for row in rows]
        return clean_cols, clean_rows

    def inspect(
        self,
        *,
        schema: str = "SQLUser",
        start_date: date,
        end_date: date,
        samples: int = 30,
        trace_per_instrument: int = 15,
    ) -> UnregisteredDiagnosticReport:
        """Run read-only unregistered-run diagnostics for ``[start_date, end_date)``."""
        if start_date >= end_date:
            raise ValueError(
                f"Invalid date window: start_date={start_date} must be < end_date={end_date}"
            )
        schema_ident = validate_identifier(schema, kind="schema")
        horolog_start = date_to_horolog(start_date)
        horolog_end = date_to_horolog(end_date)
        warnings: list[str] = []

        instruments, tests = self._load_catalogs(schema_ident, warnings)
        order_breakdown = self._fetch_order_breakdown(
            schema_ident, start_date, end_date, instruments, warnings
        )
        unregistered_samples = self._fetch_unregistered_samples(
            schema_ident,
            start_date,
            end_date,
            samples,
            instruments,
            tests,
            warnings,
        )
        incidence_summary = self._fetch_incidence_summary(
            schema_ident, horolog_start, horolog_end, instruments, warnings
        )
        incidence_samples = self._fetch_incidence_samples(
            schema_ident, horolog_start, horolog_end, samples, instruments, warnings
        )
        trace_summary = self._fetch_trace_summary(
            schema_ident,
            horolog_start,
            horolog_end,
            trace_per_instrument,
            instruments,
            warnings,
        )
        wc_cols, wc_rows = self._fetch_working_conditions(schema_ident, warnings)

        return UnregisteredDiagnosticReport(
            generated_at=datetime.now(timezone.utc).isoformat(),
            schema=schema_ident,
            start_date=start_date.isoformat(),
            end_date=end_date.isoformat(),
            horolog_start=horolog_start,
            horolog_end=horolog_end,
            order_breakdown=order_breakdown,
            unregistered_samples=unregistered_samples,
            incidence_summary=incidence_summary,
            incidence_samples=incidence_samples,
            trace_summary=trace_summary,
            working_conditions_columns=wc_cols,
            working_conditions_rows=wc_rows,
            warnings=warnings,
        )


def _md_cell(val: object) -> str:
    return str(val if val is not None else "").replace("|", "\\|")


def render_unregistered_markdown(report: UnregisteredDiagnosticReport) -> str:
    """Render an ``UnregisteredDiagnosticReport`` into readable Markdown."""
    total_runs = sum(r.total_runs for r in report.order_breakdown)
    no_ext_runs = sum(r.total_runs for r in report.order_breakdown if not r.has_ext_sample_id)
    no_host_runs = sum(r.total_runs for r in report.order_breakdown if not r.has_host_id)
    no_demo_runs = sum(
        r.total_runs
        for r in report.order_breakdown
        if (not r.with_demographics or not r.has_patient)
    )

    lines: list[str] = [
        "# Laporan Diagnostik Tes Alat Tanpa Order / Sample ID (Cobas Infinity)",
        "",
        f"- **Generated (UTC)**: `{report.generated_at}`",
        f"- **Schema**: `{report.schema}`",
        f"- **Window Tanggal**: `{report.start_date}` s/d `< {report.end_date}`",
        f"- **Window `$HOROLOG`**: `{report.horolog_start}` s/d `< {report.horolog_end}`",
        f"- **Jalur A Total Runs**: `{total_runs}` (Tanpa ExtSampleID: `{no_ext_runs}`, Tanpa HostID: `{no_host_runs}`, Tanpa Demografi/Pasien: `{no_demo_runs}`)",
        f"- **Jalur B1 Kode Insiden Unik (`tconIncidences`)**: `{len(report.incidence_summary)}`",
        f"- **Jalur B2 Pola Trace (`tconTraces` bounded)**: `{len(report.trace_summary)}`",
        f"- **Jalur B3 Baris `tconWorkingConditions`**: `{len(report.working_conditions_rows)}`",
        "",
    ]

    if report.warnings:
        lines.append("## Peringatan")
        lines.append("")
        for warn in report.warnings:
            lines.append(f"- {warn}")
        lines.append("")

    lines.extend(
        [
            "## 1. Jalur A1 — Breakdown `tResults` + `tOrderTests` + `tOrders`",
            "",
        ]
    )
    if report.order_breakdown:
        lines.append(
            "| Instrument ID | Nama Alat | ExtSampleID | HostID | WithDemo | HasPatient | Validated | Use | Origin | SentToAnalyser | OrderTests | Total Runs |"
        )
        lines.append("|---|---|---|---|---|---|---|---|---|---|---:|---:|")
        for r in report.order_breakdown:
            lines.append(
                "| "
                + " | ".join(
                    [
                        _md_cell(r.instrument_id or "(manual)"),
                        _md_cell(r.instrument_name),
                        "YA" if r.has_ext_sample_id else "TIDAK",
                        "YA" if r.has_host_id else "TIDAK",
                        "YA" if r.with_demographics else "TIDAK",
                        "YA" if r.has_patient else "TIDAK",
                        "YA" if r.has_validated else "TIDAK",
                        _md_cell(r.order_use or "-"),
                        _md_cell(r.order_origin or "-"),
                        "YA" if r.sent_to_analyser else "TIDAK",
                        str(r.order_test_cnt),
                        str(r.total_runs),
                    ]
                )
                + " |"
            )
    else:
        lines.append("_Tidak ada data pada rentang ini._")
    lines.append("")

    lines.extend(
        [
            "## 2. Jalur A2 — Sampel Operasional Unregistered / Non-SIMRS (Zero PII)",
            "",
        ]
    )
    if report.unregistered_samples:
        lines.append(
            "| Tgl Daftar | Alat | SampleID | ExtSampleID | InstSampleID | Demo | Patient | HostID | Origin | Use | Rack | Pos | Seq | Val | Test | User |"
        )
        lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
        for s in report.unregistered_samples:
            lines.append(
                "| "
                + " | ".join(
                    [
                        _md_cell(s.register_date),
                        _md_cell(s.instrument_name),
                        _md_cell(s.sample_id),
                        _md_cell(s.ext_sample_id or "-"),
                        _md_cell(s.instrument_sample_id or "-"),
                        "YA" if s.with_demographics else "TIDAK",
                        "YA" if s.has_patient else "TIDAK",
                        _md_cell(s.host_id or "-"),
                        _md_cell(s.origin or "-"),
                        _md_cell(s.order_use or "-"),
                        _md_cell(s.rack_number or "-"),
                        _md_cell(s.rack_position or "-"),
                        _md_cell(s.sequence_number or "-"),
                        _md_cell(s.val_status or "-"),
                        _md_cell(f"{s.r_tests} ({s.test_name})"),
                        _md_cell(s.register_user or "-"),
                    ]
                )
                + " |"
            )
    else:
        lines.append("_Tidak ada baris sampel unregistered pada rentang ini._")
    lines.append("")

    lines.extend(
        [
            "## 3. Jalur B1 — Ringkasan `tconIncidences`",
            "",
        ]
    )
    if report.incidence_summary:
        lines.append(
            "| Alat | Level | Kode | Jumlah | Dari Tgl | Sampai Tgl | Contoh Min `Valores` | Contoh Max `Valores` |"
        )
        lines.append("|---|---|---|---:|---|---|---|---|")
        for inc in report.incidence_summary:
            lines.append(
                "| "
                + " | ".join(
                    [
                        _md_cell(f"{inc.analyser_code}||{inc.analyser_number} ({inc.instrument_name})"),
                        _md_cell(inc.level),
                        _md_cell(inc.code),
                        str(inc.row_count),
                        _md_cell(inc.min_day_iso or inc.min_day),
                        _md_cell(inc.max_day_iso or inc.max_day),
                        _md_cell(inc.sample_val_min),
                        _md_cell(inc.sample_val_max),
                    ]
                )
                + " |"
            )
    else:
        lines.append("_Tidak ada insiden `tconIncidences` pada rentang ini._")
    lines.append("")

    if report.incidence_samples:
        lines.extend(
            [
                "### Sampel Error / Keyword `tconIncidences`",
                "",
                "| Tgl | Alat | Level | Kode | `Valores` |",
                "|---|---|---|---|---|",
            ]
        )
        for ismp in report.incidence_samples:
            lines.append(
                "| "
                + " | ".join(
                    [
                        _md_cell(ismp.day_iso or ismp.horolog_day),
                        _md_cell(f"{ismp.analyser_code}||{ismp.analyser_number} ({ismp.instrument_name})"),
                        _md_cell(ismp.level),
                        _md_cell(ismp.code),
                        _md_cell(ismp.valores),
                    ]
                )
                + " |"
            )
        lines.append("")

    lines.extend(
        [
            "## 4. Jalur B2 — Ringkasan Probe Bounded `tconTraces`",
            "",
        ]
    )
    if report.trace_summary:
        lines.append(
            "| Alat | Index6 | Index7 | Sampled Rows | Tgl Terakhir | Contoh `Valores` |"
        )
        lines.append("|---|---|---|---:|---|---|")
        for tr in report.trace_summary:
            lines.append(
                "| "
                + " | ".join(
                    [
                        _md_cell(f"{tr.analyser_code}||{tr.analyser_number} ({tr.instrument_name})"),
                        _md_cell(tr.index6),
                        _md_cell(tr.index7),
                        str(tr.sampled_rows),
                        _md_cell(tr.max_day_iso),
                        _md_cell(tr.sample_valores),
                    ]
                )
                + " |"
            )
    else:
        lines.append("_Tidak ada trace non-heartbeat ditemukan pada probe bounded._")
    lines.append("")

    lines.extend(
        [
            "## 5. Jalur B3 — Konfigurasi `tconWorkingConditions`",
            "",
        ]
    )
    if report.working_conditions_columns:
        lines.append("| " + " | ".join(_md_cell(c) for c in report.working_conditions_columns) + " |")
        lines.append("|" + "|".join(["---"] * len(report.working_conditions_columns)) + "|")
        for row in report.working_conditions_rows:
            lines.append("| " + " | ".join(_md_cell(cell) for cell in row) + " |")
    else:
        lines.append("_Kosong atau gagal membaca `tconWorkingConditions`._")
    lines.append("")

    return "\n".join(lines)
