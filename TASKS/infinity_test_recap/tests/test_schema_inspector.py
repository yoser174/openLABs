"""Unit tests for the read-only Cobas Infinity schema analyzer."""

from __future__ import annotations

import json
from typing import Any

import pytest

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import InfinityReadOnlyClient, assert_readonly_sql
from infinity_test_recap.db.schema_inspector import (
    KNOWN_QC_TABLES,
    InfinitySchemaInspector,
    classify_table_domain,
    render_markdown,
    report_to_dict,
    validate_identifier,
)


class _FakeCursor:
    def __init__(self, columns: list[str], rows: list[tuple[Any, ...]]) -> None:
        self.description = [(c,) for c in columns]
        self._rows = rows
        self.closed = False

    def execute(self, sql: str, params: tuple[Any, ...] | None = None) -> None:
        self.last_sql = sql
        self.last_params = params

    def fetchall(self) -> list[tuple[Any, ...]]:
        return list(self._rows)

    def close(self) -> None:
        self.closed = True


class _FakeConn:
    def __init__(self, cursor: _FakeCursor) -> None:
        self._cursor = cursor

    def cursor(self) -> _FakeCursor:
        return self._cursor

    def set_attr(self, attr_id: int, val: int) -> None:
        return None

    def close(self) -> None:
        return None


class _FakeSchemaClient:
    def __init__(self, *, use_fallback: bool = False) -> None:
        self.use_fallback = use_fallback
        self.queries: list[str] = []

    def fetch_all(self, sql: str, params: tuple[Any, ...] = ()) -> list[tuple[Any, ...]]:
        _, rows = self.fetch_with_columns(sql, params)
        return rows

    def fetch_with_columns(
        self, sql: str, params: tuple[Any, ...] = ()
    ) -> tuple[list[str], list[tuple[Any, ...]]]:
        assert_readonly_sql(sql)
        self.queries.append(sql)
        upper = sql.upper()

        if "INFORMATION_SCHEMA.TABLES" in upper:
            if self.use_fallback:
                raise RuntimeError("INFORMATION_SCHEMA disabled")
            return (
                ["TABLE_NAME", "TABLE_TYPE"],
                [
                    ("tqcResults", "BASE TABLE"),
                    ("tqcControls", "BASE TABLE"),
                    ("tqcTests", "BASE TABLE"),
                    ("tqcLots", "BASE TABLE"),
                    ("tqcLotValues", "BASE TABLE"),
                    ("tqcLotValuesByInstrument", "BASE TABLE"),
                    ("tqcInstrumentAssignment", "BASE TABLE"),
                    ("tconResultsQC", "BASE TABLE"),
                    ("tCalibrations", "BASE TABLE"),
                    ("tReagentPacks", "BASE TABLE"),
                    ("tRerunRules", "BASE TABLE"),
                    ("tOrders", "BASE TABLE"),
                    ("tZebraBillingMisc", "BASE TABLE"),
                ],
            )

        if "%DICTIONARY.COMPILEDCLASS" in upper:
            return (
                ["SqlTableName", "Type"],
                [
                    ("tqcResults", "BASE TABLE"),
                    ("tCalibrations", "BASE TABLE"),
                ],
            )

        if "INFORMATION_SCHEMA.COLUMNS" in upper:
            if self.use_fallback:
                raise RuntimeError("INFORMATION_SCHEMA.COLUMNS disabled")
            return (
                [
                    "TABLE_NAME",
                    "COLUMN_NAME",
                    "DATA_TYPE",
                    "CHARACTER_MAXIMUM_LENGTH",
                    "IS_NULLABLE",
                    "ORDINAL_POSITION",
                ],
                [
                    ("tqcResults", "ID", "VARCHAR", 50, "NO", 1),
                    ("tqcResults", "rControls", "VARCHAR", 50, "NO", 2),
                    ("tqcResults", "rInstruments", "VARCHAR", 50, "YES", 3),
                    ("tqcResults", "RegisterDate", "DATE", None, "NO", 4),
                    ("tqcResults", "ValueResult", "VARCHAR", 40, "YES", 5),
                    ("tqcResults", "FlagStatus", "VARCHAR", 20, "YES", 6),
                    ("tqcResults", "PatientName", "VARCHAR", 80, "YES", 7),
                    ("tCalibrations", "ID", "VARCHAR", 50, "NO", 1),
                    ("tCalibrations", "CalDate", "DATE", None, "NO", 2),
                    ("tCalibrations", "rLots", "VARCHAR", 50, "YES", 3),
                    ("tCalibrations", "Status", "VARCHAR", 10, "YES", 4),
                    ("tReagentPacks", "ID", "VARCHAR", 50, "NO", 1),
                    ("tReagentPacks", "ExpireDate", "DATE", None, "YES", 2),
                    ("tReagentPacks", "RemainingTests", "INTEGER", None, "YES", 3),
                    ("tOrders", "ID", "VARCHAR", 50, "NO", 1),
                    ("tOrders", "RegisterDate", "DATE", None, "NO", 2),
                ],
            )

        if "%DICTIONARY.COMPILEDPROPERTY" in upper:
            return (
                ["parent", "ColName", "Type", "Required", "SequenceNumber"],
                [
                    ("SQLUser.tqcResults", "ID", "%String", 1, 1),
                    ("SQLUser.tqcResults", "ValDate", "%Date", 0, 2),
                    ("SQLUser.tCalibrations", "ID", "%String", 1, 1),
                ],
            )

        if "INFORMATION_SCHEMA.INDEXES" in upper:
            if self.use_fallback:
                raise RuntimeError("INFORMATION_SCHEMA.INDEXES disabled")
            return (
                ["TABLE_NAME", "INDEX_NAME", "COLUMN_NAME", "ORDINAL_POSITION", "NON_UNIQUE"],
                [
                    ("tqcResults", "IdxRegisterDate", "RegisterDate", 1, 1),
                    ("tqcResults", "PK_tqcResults", "ID", 1, 0),
                ],
            )

        if "%DICTIONARY.COMPILEDINDEX" in upper:
            return (
                ["parent", "Name", "Properties", "Unique"],
                [
                    ("SQLUser.tqcResults", "IdxQCDate", "ValDate", 0),
                ],
            )

        if "TOP 1 1 FROM SQLUSER.TQCLOTS" in upper:
            raise RuntimeError("simulated table read permission error")

        if "TOP 1 1 FROM SQLUSER." in upper:
            if "TREAGENTPACKS" in upper:
                return ["col"], []
            return ["col"], [(1,)]

        if "TOP 2 * FROM SQLUSER.TQCRESULTS" in upper:
            return (
                ["ID", "rControls", "ValueResult", "PatientName"],
                [("QC-1", "PreciControl1", "101.5", "Budi Santoso")],
            )

        if "TOP 2 * FROM SQLUSER.TCALIBRATIONS" in upper:
            return (
                ["ID", "CalDate", "Status"],
                [("CAL-1", "2026-11-28", "VALID")],
            )

        return [], []


def test_classify_table_domain_covers_qc_calibration_reagent_and_other() -> None:
    for qc_tbl in KNOWN_QC_TABLES:
        assert classify_table_domain(qc_tbl) == "qc"

    assert classify_table_domain("tCalibrations") == "calibration"
    assert classify_table_domain("tCalSetLots") == "calibration"
    assert classify_table_domain("tReagentCassette") == "reagent"
    assert classify_table_domain("tRerunRules") == "rerun_dilution_alarm"
    assert classify_table_domain("tInstruments") == "results_orders"
    assert classify_table_domain("tWorkUnits") == "instruments_workunits"
    assert classify_table_domain("tZebraBillingMisc") == "other"


def test_validate_identifier_and_nolock_top_syntax() -> None:
    assert validate_identifier("tqcResults") == "tqcResults"
    assert validate_identifier("SQLUser", kind="schema") == "SQLUser"

    for unsafe in ("tqcResults; DROP TABLE x", "SELECT", "t qc", "123bad", ""):
        with pytest.raises(ValueError):
            validate_identifier(unsafe)

    assert_readonly_sql("SELECT %NOLOCK TOP 1 1 FROM SQLUser.tqcResults")
    assert_readonly_sql("SELECT %NOLOCK TOP 3 * FROM SQLUser.tqcControls")


def test_infinity_client_fetch_with_columns_and_fetch_all() -> None:
    cur = _FakeCursor(["ID", "Name"], [("1", "Cobas c502")])
    client = InfinityReadOnlyClient(
        "DSN=infinity",
        connect_fn=lambda *a, **kw: _FakeConn(cur),
    )
    cols, rows = client.fetch_with_columns("SELECT %NOLOCK TOP 1 ID, Name FROM SQLUser.tInstruments")
    assert cols == ["ID", "Name"]
    assert rows == [("1", "Cobas c502")]
    assert cur.closed is True

    rows_only = client.fetch_all("SELECT ID, Name FROM SQLUser.tInstruments")
    assert rows_only == [("1", "Cobas c502")]


def test_schema_inspector_primary_flow_pii_guards_and_error_isolation() -> None:
    client = _FakeSchemaClient(use_fallback=False)
    settings = Settings(_env_file=None)
    inspector = InfinitySchemaInspector(client, settings)

    report = inspector.analyze(
        samples=2,
        probe_data=True,
        max_tables=50,
    )

    assert report.total_tables_in_schema == 13
    assert "tZebraBillingMisc" in report.other_tables
    by_name = {t.table_name: t for t in report.inspected_tables}

    for qc_tbl in KNOWN_QC_TABLES:
        assert qc_tbl in by_name
        assert by_name[qc_tbl].domain == "qc"

    qc_res = by_name["tqcResults"]
    assert qc_res.has_data is True
    assert "RegisterDate" in qc_res.date_columns
    assert "rControls" in qc_res.fk_columns
    assert "FlagStatus" in qc_res.status_flag_columns
    assert "ValueResult" in qc_res.value_columns
    assert qc_res.sample_rows == [["QC-1", "PreciControl1", "101.5", "[REDACTED]"]]

    # Probe error on one table is isolated cleanly and never aborts the report
    assert by_name["tqcLots"].has_data is None
    assert "permission error" in (by_name["tqcLots"].probe_error or "")

    # Empty table reports False
    assert by_name["tReagentPacks"].has_data is False

    # PII table (tOrders) skips sample rows even though domain is results_orders
    assert by_name["tOrders"].sample_rows == []
    assert by_name["tOrders"].sample_skipped_reason is not None

    md = render_markdown(report, include_other_tables=True)
    assert "Laporan Analisis Skema Cobas Infinity" in md
    assert "Kesiapan Integrasi CPRR" in md
    assert "tqcLotValuesByInstrument" in md
    assert "[REDACTED]" in md
    assert "Budi Santoso" not in md
    assert "tZebraBillingMisc" in md

    payload = report_to_dict(report)
    serialized = json.dumps(payload, ensure_ascii=False)
    assert '"tconResultsQC"' in serialized


def test_schema_inspector_dictionary_fallback_flow() -> None:
    client = _FakeSchemaClient(use_fallback=True)
    inspector = InfinitySchemaInspector(client, Settings(_env_file=None))

    report = inspector.analyze(
        tables=["tqcResults", "tCalibrations"],
        samples=0,
        probe_data=True,
    )

    by_name = {t.table_name: t for t in report.inspected_tables}
    assert [c.name for c in by_name["tqcResults"].columns] == ["ID", "ValDate"]
    assert by_name["tqcResults"].indexes[0].index_name == "IdxQCDate"
    assert by_name["tCalibrations"].has_data is True
