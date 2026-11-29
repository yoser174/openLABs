"""Unit tests for the read-only unregistered Cobas Infinity run diagnostic."""

from __future__ import annotations

import json
from datetime import date
from typing import Any

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import assert_readonly_sql
from infinity_test_recap.db.unregistered_inspector import (
    InfinityUnregisteredInspector,
    date_to_horolog,
    horolog_to_iso,
    render_unregistered_markdown,
)


class _FakeUnregClient:
    def __init__(self, *, fail_traces: bool = False) -> None:
        self.fail_traces = fail_traces
        self.calls: list[tuple[str, tuple[Any, ...]]] = []

    def fetch_all(self, sql: str, params: tuple[Any, ...] = ()) -> list[tuple[Any, ...]]:
        _, rows = self.fetch_with_columns(sql, params)
        return rows

    def fetch_with_columns(
        self, sql: str, params: tuple[Any, ...] = ()
    ) -> tuple[list[str], list[tuple[Any, ...]]]:
        assert_readonly_sql(sql)
        upper = sql.upper()
        for forbidden in (
            "TPATIENTS",
            "PATIENTNAME",
            "SURNAME",
            "BIRTHDATE",
            "MEDICALRECORD",
        ):
            assert forbidden not in upper, f"Forbidden PII reference {forbidden} in {sql}"

        self.calls.append((sql, tuple(params)))

        if "FROM SQLUSER.TINSTRUMENTS" in upper:
            return (
                ["ID", "Name"],
                [
                    ("572||1", "Cobas c503"),
                    ("185||1", "Microscopy"),
                ],
            )

        if "FROM SQLUSER.TTESTS" in upper:
            return (
                ["TestID", "TestName"],
                [
                    ("260107", "Glukosa"),
                ],
            )

        if "GROUP BY" in upper and "ORDER_TEST_CNT" in upper:
            chunk_start = params[0] if params else ""
            if chunk_start == "2026-11-01":
                return (
                    ["cols"],
                    [
                        ("572||1", 1, 1, 1, 1, 1, "R", "SIMRS", 1, 10, 12),
                        ("572||1", 0, 0, 0, 0, 0, "Q", "INST", 0, 2, 3),
                    ],
                )
            return (
                ["cols"],
                [
                    ("572||1", 0, 0, 0, 0, 0, "Q", "INST", 0, 1, 2),
                ],
            )

        if "TOP 5" in upper and "FROM SQLUSER.TRESULTS R" in upper:
            return (
                ["cols"],
                [
                    (
                        date(2026, 11, 20),
                        "572||1",
                        "SAMP-9001",
                        None,
                        "INST-77",
                        0,
                        0,
                        None,
                        "INST",
                        "Q",
                        "R01",
                        "P03",
                        "42",
                        "0",
                        "260107",
                        "ANALIS1",
                        1,
                    )
                ],
            )

        if "FROM SQLUSER.TCONINCIDENCES" in upper and "GROUP BY" in upper:
            return (
                ["cols"],
                [
                    (572, 1, "ERR", "UNK_SAMP", 4, "67890", "67898", "SampleID 999 not found", "SampleID 888 unknown"),
                ],
            )

        if "FROM SQLUSER.TCONINCIDENCES" in upper:
            return (
                ["cols"],
                [
                    (572, 1, "67898", "910", "ERR", "UNK_SAMP", "SampleID 888 unknown"),
                ],
            )

        if "FROM SQLUSER.TCONTRACES" in upper:
            if self.fail_traces:
                raise RuntimeError("tconTraces read timeout")
            if params and int(params[0]) == 572:
                return (
                    ["cols"],
                    [
                        (572, 1, "101", "67898", "RX", "ASTMR", "R|1|^^^260107|95|mg/dL"),
                        (572, 1, "100", "67897", "RX", "ASTMR", "R|2|^^^260107|102|mg/dL"),
                    ],
                )
            return (["cols"], [])

        if "FROM SQLUSER.TCONWORKINGCONDITIONS" in upper:
            return (
                ["AnalyserCode", "AutoCreateOrder"],
                [("572", "0")],
            )

        raise AssertionError(f"Unexpected query: {sql}")


def test_horolog_conversions() -> None:
    assert date_to_horolog(date(2026, 11, 24)) == 67898
    assert date_to_horolog(date(2026, 10, 29)) == 67872
    assert horolog_to_iso("67898") == "2026-11-24"
    assert horolog_to_iso("67872") == "2026-10-29"
    assert horolog_to_iso(None) == ""


def test_unregistered_inspector_merges_chunks_and_captures_traces() -> None:
    client = _FakeUnregClient()
    settings = Settings(_env_file=None, infinity_nolock=True, recap_chunk_days=15)
    inspector = InfinityUnregisteredInspector(client, settings)

    report = inspector.inspect(
        schema="SQLUser",
        start_date=date(2026, 11, 1),
        end_date=date(2026, 12, 1),
        samples=5,
        trace_per_instrument=10,
    )

    assert report.horolog_start == date_to_horolog(date(2026, 11, 1))
    assert report.horolog_end == date_to_horolog(date(2026, 12, 1))
    assert report.warnings == []

    # Merged across 2 chunks: (0,0,0,0) bucket summed 2+1 order_tests and 3+2 runs
    assert len(report.order_breakdown) == 2
    by_ext = {r.has_ext_sample_id: r for r in report.order_breakdown}
    assert by_ext[True].total_runs == 12
    assert by_ext[False].order_test_cnt == 3
    assert by_ext[False].total_runs == 5
    assert by_ext[False].instrument_name == "Cobas c503"

    assert len(report.unregistered_samples) == 1
    smp = report.unregistered_samples[0]
    assert smp.instrument_sample_id == "INST-77"
    assert smp.test_name == "Glukosa"
    assert smp.rack_number == "R01"

    assert len(report.incidence_summary) == 1
    assert report.incidence_summary[0].code == "UNK_SAMP"
    assert report.incidence_summary[0].max_day_iso == "2026-11-24"
    assert len(report.incidence_samples) == 1

    assert len(report.trace_summary) == 1
    assert report.trace_summary[0].sampled_rows == 2
    assert report.trace_summary[0].index7 == "ASTMR"

    assert report.working_conditions_columns == ["AnalyserCode", "AutoCreateOrder"]
    assert report.working_conditions_rows == [["572", "0"]]

    # Verify JSON serializable & Markdown sections
    as_json = json.dumps(report.to_dict(), ensure_ascii=False)
    assert "UNK_SAMP" in as_json
    md = render_unregistered_markdown(report)
    assert "Jalur A1" in md
    assert "tconIncidences" in md
    assert "tconTraces" in md
    assert "tconWorkingConditions" in md

    # Every query emitted used %NOLOCK, avoided COALESCE on BIT WithDemographics, and bounded tconTraces
    assert all("%NOLOCK" in sql for sql, _ in client.calls)
    assert all("COALESCE(o.WithDemographics" not in sql for sql, _ in client.calls)
    trace_calls = [sql for sql, _ in client.calls if "TCONTRACES" in sql.upper()]
    assert len(trace_calls) == 2
    assert all("TOP 10" in sql for sql in trace_calls)


def test_unregistered_inspector_isolates_trace_errors() -> None:
    client = _FakeUnregClient(fail_traces=True)
    settings = Settings(_env_file=None, recap_chunk_days=31)
    report = InfinityUnregisteredInspector(client, settings).inspect(
        start_date=date(2026, 11, 1),
        end_date=date(2026, 12, 1),
        samples=5,
        trace_per_instrument=5,
    )
    assert len(report.order_breakdown) == 2
    assert report.trace_summary == []
    assert any("tconTraces probe" in w for w in report.warnings)
