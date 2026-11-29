"""Strictly read-only Cobas Infinity schema discovery and CPRR readiness analyzer."""

from __future__ import annotations

import re
from collections.abc import Sequence
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from typing import Any

import structlog

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import (
    _FORBIDDEN_KEYWORDS,
    InfinityReadOnlyClient,
)

KNOWN_QC_TABLES: tuple[str, ...] = (
    "tqcResults",
    "tqcControls",
    "tqcTests",
    "tqcLots",
    "tqcLotValues",
    "tqcLotValuesByInstrument",
    "tqcInstrumentAssignment",
    "tconResultsQC",
)

CORE_RESULT_TABLES: tuple[str, ...] = (
    "tResults",
    "tOrderTests",
    "tOrders",
    "tTests",
    "tTestVersions",
    "tInstruments",
    "tconTestMapping",
    "thcaExportIETestMapping",
)

DEFAULT_INSPECT_DOMAINS: tuple[str, ...] = (
    "qc",
    "calibration",
    "reagent",
    "rerun_dilution_alarm",
    "instruments_workunits",
    "results_orders",
)

ALL_DOMAINS: tuple[str, ...] = DEFAULT_INSPECT_DOMAINS + ("other",)

_KNOWN_QC_LOWER = frozenset(t.lower() for t in KNOWN_QC_TABLES)
_CORE_RESULT_LOWER = frozenset(t.lower() for t in CORE_RESULT_TABLES)

DOMAIN_RULES: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("qc", ("tqc", "resultsqc", "qc", "control", "westgard", "levy")),
    ("calibration", ("calib", "tcal", "calset", "cfas", "calibr")),
    ("reagent", ("reag", "consum", "cassette", "invent", "stock", "kit", "pack", "lot", "bottle", "cartridge")),
    ("rerun_dilution_alarm", ("rerun", "repeat", "dilut", "alarm", "flag", "reflex", "delta", "reject", "cancel", "audit", "rule")),
    ("results_orders", ("result", "order", "sample", "test")),
    ("instruments_workunits", ("instr", "workunit", "module", "analyz", "tcon")),
)

_PII_TABLE_PATTERNS: tuple[str, ...] = (
    "patient",
    "user",
    "doctor",
    "physician",
    "person",
    "client",
    "ward",
    "address",
    "order",
    "sample",
    "comment",
    "note",
    "demograph",
    "audit",
    "login",
    "password",
    "auth",
    "token",
)

_PII_COLUMN_PATTERNS: tuple[str, ...] = (
    "patient",
    "surname",
    "firstname",
    "lastname",
    "fullname",
    "birth",
    "dob",
    "address",
    "phone",
    "mobile",
    "email",
    "mrn",
    "medicalrecord",
    "ktp",
    "nik",
    "ssn",
    "password",
    "passwd",
    "secret",
    "token",
    "doctor",
    "physician",
)

_DATE_COL_KEYWORDS: tuple[str, ...] = (
    "date",
    "time",
    "timestamp",
    "created",
    "updated",
    "expire",
    "expir",
    "valid",
    "valdate",
    "register",
)

_STATUS_FLAG_COL_KEYWORDS: tuple[str, ...] = (
    "status",
    "flag",
    "alarm",
    "rerun",
    "repeat",
    "dilut",
    "reject",
    "cancel",
    "active",
    "valid",
    "error",
    "rule",
    "state",
    "type",
    "class",
    "level",
    "mode",
)

_VALUE_COL_KEYWORDS: tuple[str, ...] = (
    "value",
    "result",
    "mean",
    "sd",
    "cv",
    "target",
    "count",
    "qty",
    "amount",
    "volume",
    "test",
    "factor",
)

_EXACT_FK_NAMES = frozenset({"workunit", "test", "instrument", "control", "lot"})
_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_BATCH_SIZE = 25
_MAX_SAMPLE_STR_LEN = 80


@dataclass(frozen=True, slots=True)
class ColumnMeta:
    """Column metadata discovered from Cobas Infinity."""

    name: str
    data_type: str
    max_length: int | None
    nullable: bool | None
    ordinal: int


@dataclass(frozen=True, slots=True)
class TableIndexMeta:
    """Index metadata discovered for a single Cobas Infinity table."""

    index_name: str
    columns: str
    is_unique: bool | None


@dataclass(frozen=True, slots=True)
class TableAnalysis:
    """Schema, index, heuristic role, and optional safe sample summary for a table."""

    schema: str
    table_name: str
    table_type: str
    domain: str
    columns: list[ColumnMeta]
    indexes: list[TableIndexMeta]
    fk_columns: list[str]
    date_columns: list[str]
    status_flag_columns: list[str]
    value_columns: list[str]
    has_data: bool | None
    probe_error: str | None
    sample_columns: list[str]
    sample_rows: list[list[str | None]]
    sample_skipped_reason: str | None


@dataclass(frozen=True, slots=True)
class SchemaReport:
    """Complete read-only Cobas Infinity schema analysis report."""

    generated_at: str
    schema: str
    target_summary: str
    total_tables_in_schema: int
    tables_by_domain: dict[str, list[str]]
    inspected_tables: list[TableAnalysis]
    other_tables: list[str]
    warnings: list[str]


_SQL_RESERVED_IDENTIFIERS = frozenset({"SELECT", "WITH", "FROM", "WHERE", "JOIN", "UNION", "EXPLAIN"})


def validate_identifier(name: str, *, kind: str = "identifier") -> str:
    """Validate SQL identifier against strict allowlist to prevent SQL injection."""
    cleaned = (name or "").strip()
    if (
        not _IDENT_RE.match(cleaned)
        or cleaned.upper() in _FORBIDDEN_KEYWORDS
        or cleaned.upper() in _SQL_RESERVED_IDENTIFIERS
    ):
        raise ValueError(f"Unsafe {kind}: {name!r}")
    return cleaned


def _quote_sql_literal(value: str) -> str:
    if "\x00" in value:
        raise ValueError("NUL byte in SQL literal is not permitted.")
    return "'" + value.replace("'", "''") + "'"


def _clean(value: object) -> str | None:
    if value is None:
        return None
    text_val = str(value).strip()
    return text_val or None


def _to_int_or_none(value: object) -> int | None:
    if value is None:
        return None
    try:
        return int(value)  # type: ignore[arg-type]
    except (TypeError, ValueError):
        return None


def _to_nullable_bool(value: object) -> bool | None:
    if value is None:
        return None
    if isinstance(value, bool):
        return value
    s = str(value).strip().upper()
    if s in {"YES", "Y", "TRUE", "1"}:
        return True
    if s in {"NO", "N", "FALSE", "0"}:
        return False
    return None


def classify_table_domain(table_name: str) -> str:
    """Classify a Cobas Infinity table name into a CPRR analysis domain."""
    lower = (table_name or "").strip().lower()
    if not lower:
        return "other"
    if lower in _KNOWN_QC_LOWER:
        return "qc"
    if lower in _CORE_RESULT_LOWER:
        return "results_orders"
    for domain, patterns in DOMAIN_RULES:
        if any(pat in lower for pat in patterns):
            return domain
    return "other"


def analyze_column_roles(
    columns: Sequence[ColumnMeta],
) -> tuple[list[str], list[str], list[str], list[str]]:
    """Derive FK/link, date/time, status/flag, and numeric/value column lists."""
    fk_cols: list[str] = []
    date_cols: list[str] = []
    status_cols: list[str] = []
    value_cols: list[str] = []

    for col in columns:
        name = col.name
        lower = name.lower()
        dtype_upper = (col.data_type or "").upper()

        is_fk = (
            (len(name) >= 2 and name.startswith("r") and name[1].isupper())
            or (lower != "id" and (lower.endswith("id") or lower.endswith("code")))
            or lower in _EXACT_FK_NAMES
        )
        if is_fk:
            fk_cols.append(name)

        if (
            any(k in lower for k in _DATE_COL_KEYWORDS)
            or "DATE" in dtype_upper
            or "TIME" in dtype_upper
        ):
            date_cols.append(name)

        if any(k in lower for k in _STATUS_FLAG_COL_KEYWORDS):
            status_cols.append(name)

        if any(k in lower for k in _VALUE_COL_KEYWORDS):
            value_cols.append(name)

    return fk_cols, date_cols, status_cols, value_cols


def _is_pii_column(column_name: str) -> bool:
    lower = (column_name or "").strip().lower()
    return any(pat in lower for pat in _PII_COLUMN_PATTERNS)


def _sample_skip_reason(table_name: str, domain: str) -> str | None:
    lower = table_name.strip().lower()
    if lower in _KNOWN_QC_LOWER or domain in {"qc", "calibration", "reagent"}:
        return None
    for pat in _PII_TABLE_PATTERNS:
        if pat in lower:
            return f"Dilewati demi privasi (pola tabel '{pat}')"
    return None


def _sanitize_sample_value(col_name: str, val: object) -> str | None:
    if _is_pii_column(col_name):
        return "[REDACTED]"
    if val is None:
        return None
    text_val = str(val).replace("\r", " ").replace("\n", " ").strip()
    if len(text_val) > _MAX_SAMPLE_STR_LEN:
        return text_val[: _MAX_SAMPLE_STR_LEN - 3] + "..."
    return text_val


def _chunked(items: Sequence[str], size: int) -> list[list[str]]:
    return [list(items[i : i + size]) for i in range(0, len(items), size)]


class InfinitySchemaInspector:
    """Read-only inspector for Cobas Infinity tables, columns, indexes, and CPRR readiness."""

    def __init__(self, client: InfinityReadOnlyClient, settings: Settings) -> None:
        self._client = client
        self._settings = settings
        self._log = structlog.get_logger("schema_inspector")

    def _nolock(self) -> str:
        return "%NOLOCK " if self._settings.infinity_nolock else ""

    def list_tables(self, schema: str = "SQLUser") -> list[tuple[str, str]]:
        """Discover tables/views in ``schema`` via ``INFORMATION_SCHEMA.TABLES`` with ``%Dictionary`` fallback."""
        valid_schema = validate_identifier(schema, kind="schema")
        nolock = self._nolock()
        schema_lit = _quote_sql_literal(valid_schema)
        sql_primary = (
            f"SELECT {nolock}TABLE_NAME, TABLE_TYPE "
            "FROM INFORMATION_SCHEMA.TABLES "
            f"WHERE TABLE_SCHEMA = {schema_lit} "
            "ORDER BY TABLE_NAME ASC"
        )
        try:
            rows = self._client.fetch_all(sql_primary)
            parsed = [
                (_clean(r[0]) or "", _clean(r[1]) or "BASE TABLE")
                for r in rows
                if _clean(r[0])
            ]
            if parsed:
                return parsed
        except Exception as exc:
            self._log.debug("INFORMATION_SCHEMA.TABLES failed, trying %Dictionary", error=str(exc))

        sql_fallback = (
            f"SELECT {nolock}SqlTableName, 'BASE TABLE' "
            "FROM %Dictionary.CompiledClass "
            f"WHERE SqlSchemaName = {schema_lit} "
            "AND SqlTableName IS NOT NULL "
            "ORDER BY SqlTableName ASC"
        )
        rows = self._client.fetch_all(sql_fallback)
        return [
            (_clean(r[0]) or "", _clean(r[1]) or "BASE TABLE")
            for r in rows
            if _clean(r[0])
        ]

    def fetch_columns(
        self, schema: str, table_names: Sequence[str]
    ) -> dict[str, list[ColumnMeta]]:
        """Fetch ordered column metadata for ``table_names`` in batches."""
        valid_schema = validate_identifier(schema, kind="schema")
        valid_tables = [validate_identifier(t, kind="table") for t in table_names]
        result: dict[str, list[ColumnMeta]] = {t: [] for t in valid_tables}
        canonical_by_lower = {t.lower(): t for t in valid_tables}
        if not valid_tables:
            return result

        nolock = self._nolock()
        schema_lit = _quote_sql_literal(valid_schema)

        for batch in _chunked(valid_tables, _BATCH_SIZE):
            in_list = ", ".join(_quote_sql_literal(t) for t in batch)
            sql_primary = (
                f"SELECT {nolock}TABLE_NAME, COLUMN_NAME, DATA_TYPE, "
                "CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE, ORDINAL_POSITION "
                "FROM INFORMATION_SCHEMA.COLUMNS "
                f"WHERE TABLE_SCHEMA = {schema_lit} "
                f"AND TABLE_NAME IN ({in_list}) "
                "ORDER BY TABLE_NAME ASC, ORDINAL_POSITION ASC"
            )
            batch_loaded = False
            try:
                rows = self._client.fetch_all(sql_primary)
                for row in rows:
                    tbl_raw = _clean(row[0]) or ""
                    tbl_key = canonical_by_lower.get(tbl_raw.lower())
                    col_name = _clean(row[1])
                    if not tbl_key or not col_name:
                        continue
                    result[tbl_key].append(
                        ColumnMeta(
                            name=col_name,
                            data_type=_clean(row[2]) or "UNKNOWN",
                            max_length=_to_int_or_none(row[3]),
                            nullable=_to_nullable_bool(row[4]),
                            ordinal=_to_int_or_none(row[5]) or (len(result[tbl_key]) + 1),
                        )
                    )
                if any(result[t] for t in batch):
                    batch_loaded = True
            except Exception as exc:
                self._log.debug(
                    "INFORMATION_SCHEMA.COLUMNS failed for batch, trying %Dictionary",
                    error=str(exc),
                )

            if batch_loaded:
                continue

            parents = ", ".join(_quote_sql_literal(f"{valid_schema}.{t}") for t in batch)
            sql_fallback = (
                f"SELECT {nolock}parent, COALESCE(SqlFieldName, Name), Type, Required, SequenceNumber "
                "FROM %Dictionary.CompiledProperty "
                f"WHERE parent IN ({parents}) "
                "ORDER BY parent ASC, SequenceNumber ASC"
            )
            try:
                rows = self._client.fetch_all(sql_fallback)
            except Exception as exc:
                self._log.warning("Column fallback failed for batch", error=str(exc))
                continue

            prefix = f"{valid_schema.lower()}."
            for row in rows:
                parent_raw = (_clean(row[0]) or "").lower()
                if parent_raw.startswith(prefix):
                    parent_raw = parent_raw[len(prefix) :]
                tbl_key = canonical_by_lower.get(parent_raw)
                col_name = _clean(row[1])
                if not tbl_key or not col_name:
                    continue
                req_bool = _to_nullable_bool(row[3])
                nullable = (not req_bool) if req_bool is not None else None
                result[tbl_key].append(
                    ColumnMeta(
                        name=col_name,
                        data_type=_clean(row[2]) or "UNKNOWN",
                        max_length=None,
                        nullable=nullable,
                        ordinal=_to_int_or_none(row[4]) or (len(result[tbl_key]) + 1),
                    )
                )

        return result

    def fetch_indexes(
        self, schema: str, table_names: Sequence[str]
    ) -> dict[str, list[TableIndexMeta]]:
        """Fetch index definitions for ``table_names`` in batches."""
        valid_schema = validate_identifier(schema, kind="schema")
        valid_tables = [validate_identifier(t, kind="table") for t in table_names]
        result: dict[str, list[TableIndexMeta]] = {t: [] for t in valid_tables}
        canonical_by_lower = {t.lower(): t for t in valid_tables}
        if not valid_tables:
            return result

        nolock = self._nolock()
        schema_lit = _quote_sql_literal(valid_schema)

        for batch in _chunked(valid_tables, _BATCH_SIZE):
            in_list = ", ".join(_quote_sql_literal(t) for t in batch)
            sql_primary = (
                f"SELECT {nolock}TABLE_NAME, INDEX_NAME, COLUMN_NAME, ORDINAL_POSITION, NON_UNIQUE "
                "FROM INFORMATION_SCHEMA.INDEXES "
                f"WHERE TABLE_SCHEMA = {schema_lit} "
                f"AND TABLE_NAME IN ({in_list}) "
                "ORDER BY TABLE_NAME ASC, INDEX_NAME ASC, ORDINAL_POSITION ASC"
            )
            batch_loaded = False
            try:
                rows = self._client.fetch_all(sql_primary)
                grouped: dict[tuple[str, str], tuple[list[str], bool | None]] = {}
                for row in rows:
                    tbl_raw = _clean(row[0]) or ""
                    tbl_key = canonical_by_lower.get(tbl_raw.lower())
                    idx_name = _clean(row[1]) or ""
                    col_name = _clean(row[2])
                    if not tbl_key or not idx_name:
                        continue
                    non_uniq = _to_int_or_none(row[4])
                    is_unique = None if non_uniq is None else (non_uniq == 0)
                    key = (tbl_key, idx_name)
                    if key not in grouped:
                        grouped[key] = ([], is_unique)
                    if col_name:
                        grouped[key][0].append(col_name)
                if grouped:
                    for (tbl_key, idx_name), (cols, is_uniq) in grouped.items():
                        result[tbl_key].append(
                            TableIndexMeta(
                                index_name=idx_name,
                                columns=", ".join(cols),
                                is_unique=is_uniq,
                            )
                        )
                    batch_loaded = True
            except Exception as exc:
                self._log.debug(
                    "INFORMATION_SCHEMA.INDEXES failed for batch, trying %Dictionary",
                    error=str(exc),
                )

            if batch_loaded:
                continue

            parents = ", ".join(_quote_sql_literal(f"{valid_schema}.{t}") for t in batch)
            sql_fallback = (
                f'SELECT {nolock}parent, Name, Properties, "Unique" '
                "FROM %Dictionary.CompiledIndex "
                f"WHERE parent IN ({parents}) "
                "ORDER BY parent ASC, Name ASC"
            )
            try:
                rows = self._client.fetch_all(sql_fallback)
            except Exception as exc:
                self._log.warning("Index fallback failed for batch", error=str(exc))
                continue

            prefix = f"{valid_schema.lower()}."
            for row in rows:
                parent_raw = (_clean(row[0]) or "").lower()
                if parent_raw.startswith(prefix):
                    parent_raw = parent_raw[len(prefix) :]
                tbl_key = canonical_by_lower.get(parent_raw)
                idx_name = _clean(row[1]) or ""
                if not tbl_key or not idx_name:
                    continue
                result[tbl_key].append(
                    TableIndexMeta(
                        index_name=idx_name,
                        columns=_clean(row[2]) or "",
                        is_unique=_to_nullable_bool(row[3]),
                    )
                )

        return result

    def probe_has_data(self, schema: str, table_name: str) -> tuple[bool | None, str | None]:
        """Run lightweight ``SELECT %NOLOCK TOP 1 1`` probe without locking or full-scanning."""
        valid_schema = validate_identifier(schema, kind="schema")
        valid_table = validate_identifier(table_name, kind="table")
        nolock = self._nolock()
        sql = f"SELECT {nolock}TOP 1 1 FROM {valid_schema}.{valid_table}"
        try:
            rows = self._client.fetch_all(sql)
            return bool(rows), None
        except Exception as exc:
            return None, str(exc)

    def fetch_safe_samples(
        self,
        schema: str,
        table_name: str,
        domain: str,
        limit: int,
    ) -> tuple[list[str], list[list[str | None]], str | None]:
        """Fetch up to ``limit`` rows on non-PII tables with PII column redaction."""
        if limit <= 0:
            return [], [], None
        skip_reason = _sample_skip_reason(table_name, domain)
        if skip_reason is not None:
            return [], [], skip_reason

        valid_schema = validate_identifier(schema, kind="schema")
        valid_table = validate_identifier(table_name, kind="table")
        safe_limit = min(max(int(limit), 1), 10)
        nolock = self._nolock()
        sql = f"SELECT {nolock}TOP {safe_limit} * FROM {valid_schema}.{valid_table}"
        try:
            cols, rows = self._client.fetch_with_columns(sql)
        except Exception as exc:
            return [], [], f"Gagal ambil sample: {exc}"

        if not cols and rows:
            cols = [f"col_{i + 1}" for i in range(len(rows[0]))]

        sanitized_rows: list[list[str | None]] = []
        for row in rows:
            sanitized_rows.append(
                [
                    _sanitize_sample_value(cols[idx] if idx < len(cols) else f"col_{idx + 1}", val)
                    for idx, val in enumerate(row)
                ]
            )
        return cols, sanitized_rows, None

    def analyze(
        self,
        *,
        schema: str = "SQLUser",
        tables: Sequence[str] | None = None,
        domains: Sequence[str] | None = None,
        samples: int = 0,
        probe_data: bool = True,
        max_tables: int = 60,
    ) -> SchemaReport:
        """Discover tables, inspect columns/indexes/data-presence, and build a ``SchemaReport``."""
        valid_schema = validate_identifier(schema, kind="schema")
        warnings: list[str] = []

        discovered = self.list_tables(valid_schema)
        table_type_map: dict[str, str] = {name.lower(): ttype for name, ttype in discovered}
        canonical_name_map: dict[str, str] = {name.lower(): name for name, _ in discovered}

        tables_by_domain: dict[str, list[str]] = {d: [] for d in ALL_DOMAINS}
        for name, _ in discovered:
            dom = classify_table_domain(name)
            tables_by_domain.setdefault(dom, []).append(name)

        target_tables: list[str]
        if tables:
            explicit_clean: list[str] = []
            seen_lower: set[str] = set()
            for raw in tables:
                cleaned = validate_identifier(raw, kind="table")
                low = cleaned.lower()
                if low in seen_lower:
                    continue
                seen_lower.add(low)
                explicit_clean.append(canonical_name_map.get(low, cleaned))
            target_tables = explicit_clean
        else:
            selected_domains = tuple(
                d.strip().lower() for d in (domains or DEFAULT_INSPECT_DOMAINS) if d.strip()
            )
            selected_set = set(selected_domains)

            ordered_candidates: list[str] = []
            seen_lower = set()

            def _add_candidate(tbl_name: str) -> None:
                low = tbl_name.lower()
                if low in seen_lower:
                    return
                seen_lower.add(low)
                ordered_candidates.append(canonical_name_map.get(low, tbl_name))

            if "qc" in selected_set:
                for qc_tbl in KNOWN_QC_TABLES:
                    _add_candidate(qc_tbl)

            domain_priority = [
                "qc",
                "calibration",
                "reagent",
                "rerun_dilution_alarm",
                "instruments_workunits",
                "results_orders",
                "other",
            ]
            for dom in domain_priority:
                if dom in selected_set:
                    for name in tables_by_domain.get(dom, []):
                        _add_candidate(name)

            limit_cap = max(int(max_tables), 1)
            if len(ordered_candidates) > limit_cap:
                warnings.append(
                    f"Ditemukan {len(ordered_candidates)} tabel pada domain terpilih; "
                    f"inspeksi mendalam dibatasi {limit_cap} tabel terprioritas (--max-tables)."
                )
                target_tables = ordered_candidates[:limit_cap]
            else:
                target_tables = ordered_candidates

        cols_map = self.fetch_columns(valid_schema, target_tables)
        idx_map = self.fetch_indexes(valid_schema, target_tables)

        inspected: list[TableAnalysis] = []
        for tbl_name in target_tables:
            dom = classify_table_domain(tbl_name)
            ttype = table_type_map.get(tbl_name.lower(), "BASE TABLE")
            cols = cols_map.get(tbl_name, [])
            idxs = idx_map.get(tbl_name, [])
            fk_cols, date_cols, status_cols, value_cols = analyze_column_roles(cols)

            has_data: bool | None = None
            probe_err: str | None = None
            if probe_data:
                has_data, probe_err = self.probe_has_data(valid_schema, tbl_name)

            sample_cols: list[str] = []
            sample_rows: list[list[str | None]] = []
            sample_skipped: str | None = None
            if samples > 0:
                sample_cols, sample_rows, sample_skipped = self.fetch_safe_samples(
                    valid_schema, tbl_name, dom, samples
                )

            inspected.append(
                TableAnalysis(
                    schema=valid_schema,
                    table_name=tbl_name,
                    table_type=ttype,
                    domain=dom,
                    columns=cols,
                    indexes=idxs,
                    fk_columns=fk_cols,
                    date_columns=date_cols,
                    status_flag_columns=status_cols,
                    value_columns=value_cols,
                    has_data=has_data,
                    probe_error=probe_err,
                    sample_columns=sample_cols,
                    sample_rows=sample_rows,
                    sample_skipped_reason=sample_skipped,
                )
            )

        return SchemaReport(
            generated_at=datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
            schema=valid_schema,
            target_summary=self._settings.infinity_target_summary(),
            total_tables_in_schema=len(discovered),
            tables_by_domain=tables_by_domain,
            inspected_tables=inspected,
            other_tables=list(tables_by_domain.get("other", [])),
            warnings=warnings,
        )


def _md_cell(val: object) -> str:
    if val is None:
        return ""
    return str(val).replace("|", "\\|").replace("\r", " ").replace("\n", " ")


def _format_has_data(table: TableAnalysis) -> str:
    if table.has_data is True:
        return "YA (ada data)"
    if table.has_data is False:
        return "KOSONG"
    if table.probe_error:
        return f"ERROR ({table.probe_error[:40]})"
    return "TIDAK DIPROBE"


def render_markdown(report: SchemaReport, *, include_other_tables: bool = False) -> str:
    """Render a human-readable Markdown schema & CPRR readiness report."""
    lines: list[str] = [
        "# Laporan Analisis Skema Cobas Infinity (Read-Only)",
        "",
        f"- **Waktu Analisis**: `{report.generated_at}`",
        f"- **Target Infinity**: `{report.target_summary}`",
        f"- **Schema**: `{report.schema}`",
        f"- **Total Tabel Terdeteksi**: `{report.total_tables_in_schema}`",
        f"- **Total Tabel Dianalisis Mendalam**: `{len(report.inspected_tables)}`",
        "",
    ]

    if report.warnings:
        lines.append("> **Catatan / Peringatan:**")
        for w in report.warnings:
            lines.append(f"> - {w}")
        lines.append("")

    lines.extend(
        [
            "## 1. Ringkasan Tabel Ditemukan per Domain",
            "",
            "| Domain | Jumlah | Daftar Tabel |",
            "|---|---:|---|",
        ]
    )
    for dom in ALL_DOMAINS:
        names = report.tables_by_domain.get(dom, [])
        preview = ", ".join(f"`{n}`" for n in names[:25])
        if len(names) > 25:
            preview += f", ... (+{len(names) - 25} lainnya)"
        lines.append(f"| `{dom}` | {len(names)} | {preview or '-'} |")

    cprr_domains = {"qc", "calibration", "reagent", "rerun_dilution_alarm"}
    cprr_tables = [t for t in report.inspected_tables if t.domain in cprr_domains]
    lines.extend(
        [
            "",
            "## 2. Kesiapan Integrasi CPRR (QC, Kalibrasi, Reagen, Rerun/Alarm)",
            "",
            "| Tabel | Domain | Ada Data? | Kolom Tanggal | Kolom Relasi (FK/ID) | Indeks |",
            "|---|---|---|---|---|---|",
        ]
    )
    if not cprr_tables:
        lines.append("| - | - | - | - | - | - |")
    else:
        for t in cprr_tables:
            dates_str = ", ".join(f"`{c}`" for c in t.date_columns[:6]) or "-"
            fks_str = ", ".join(f"`{c}`" for c in t.fk_columns[:6]) or "-"
            idxs_str = ", ".join(f"`{i.index_name}` ({i.columns})" for i in t.indexes[:4]) or "-"
            lines.append(
                f"| `{t.table_name}` | `{t.domain}` | {_md_cell(_format_has_data(t))} "
                f"| {dates_str} | {fks_str} | {_md_cell(idxs_str)} |"
            )

    lines.extend(["", "## 3. Detail Skema Tabel"])
    for t in report.inspected_tables:
        lines.extend(
            [
                "",
                f"### `{t.schema}.{t.table_name}` ({t.domain})",
                "",
                f"- **Tipe**: `{t.table_type}` | **Status Data**: {_format_has_data(t)} | **Jumlah Kolom**: `{len(t.columns)}`",
                f"- **Kolom Tanggal**: {', '.join(f'`{c}`' for c in t.date_columns) or '-'}",
                f"- **Kolom Relasi/FK**: {', '.join(f'`{c}`' for c in t.fk_columns) or '-'}",
                f"- **Kolom Status/Flag**: {', '.join(f'`{c}`' for c in t.status_flag_columns) or '-'}",
                f"- **Kolom Nilai/Angka**: {', '.join(f'`{c}`' for c in t.value_columns) or '-'}",
            ]
        )
        if t.indexes:
            idx_items = "; ".join(
                f"`{i.index_name}` ({i.columns}) [{'UNIQUE' if i.is_unique else 'NON-UNIQUE' if i.is_unique is False else '?'}]"
                for i in t.indexes
            )
            lines.append(f"- **Indeks**: {idx_items}")
        else:
            lines.append("- **Indeks**: -")

        if t.columns:
            lines.extend(
                [
                    "",
                    "| # | Kolom | Tipe Data | Max Len | Nullable |",
                    "|---:|---|---|---:|---|",
                ]
            )
            for col in t.columns:
                null_str = "YES" if col.nullable is True else ("NO" if col.nullable is False else "?")
                len_str = str(col.max_length) if col.max_length is not None else "-"
                lines.append(
                    f"| {col.ordinal} | `{_md_cell(col.name)}` | `{_md_cell(col.data_type)}` | {len_str} | {null_str} |"
                )

        if t.sample_skipped_reason:
            lines.append(f"\n> *Preview baris dilewati: {t.sample_skipped_reason}*")
        elif t.sample_columns and t.sample_rows:
            lines.append("\n**Sample Baris (Tersanitasi):**\n")
            lines.append("| " + " | ".join(f"`{_md_cell(c)}`" for c in t.sample_columns) + " |")
            lines.append("|" + "|".join("---" for _ in t.sample_columns) + "|")
            for srow in t.sample_rows:
                lines.append("| " + " | ".join(_md_cell(v) for v in srow) + " |")

    if include_other_tables:
        lines.extend(["", "## 4. Daftar Tabel Domain `other`"])
        if report.other_tables:
            lines.append("")
            for name in sorted(report.other_tables, key=str.lower):
                lines.append(f"- `{name}`")
        else:
            lines.append("\n- (tidak ada)")

    lines.append("")
    return "\n".join(lines)


def report_to_dict(report: SchemaReport) -> dict[str, Any]:
    """Convert ``SchemaReport`` into a JSON-serializable dictionary."""
    return asdict(report)
