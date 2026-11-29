"""Unit tests for the read-only Infinity recap query builder and enrichment."""

from __future__ import annotations

from datetime import date

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import assert_readonly_sql
from infinity_test_recap.db.infinity_recap_repo import InfinityRecapRepo, classify_sample


class FakeClient:
    def __init__(
        self,
        period_rows: list[tuple[object, ...]] | None = None,
        test_rows: list[tuple[object, ...]] | None = None,
        mapping_rows: list[tuple[object, ...]] | None = None,
        version_rows: list[tuple[object, ...]] | None = None,
        instrument_rows: list[tuple[object, ...]] | None = None,
        instrument_test_rows: list[tuple[object, ...]] | None = None,
        window_rows_by_range: dict[tuple[str, str], list[tuple[object, ...]]] | None = None,
        explain_rows: list[tuple[object, ...]] | None = None,
        explain_error: Exception | None = None,
        qc_controls_rows: list[tuple[object, ...]] | None = None,
        qc_lots_rows: list[tuple[object, ...]] | None = None,
        qc_results_rows: list[tuple[object, ...]] | None = None,
        bottle_rows: list[tuple[object, ...]] | None = None,
        module_rows: list[tuple[object, ...]] | None = None,
        carryover_rows: list[tuple[object, ...]] | None = None,
    ) -> None:
        self.period_rows = period_rows or []
        self.test_rows = test_rows or []
        self.mapping_rows = mapping_rows or []
        self.version_rows = version_rows if version_rows is not None else [("TV-1", "260107")]
        self.instrument_rows = (
            instrument_rows
            if instrument_rows is not None
            else [("572||1", "Cobas Pro 1"), ("572||2", "Cobas Pro 2"), ("SYSMEX||1", "XN-3000")]
        )
        self.instrument_test_rows = (
            instrument_test_rows if instrument_test_rows is not None else [("572||1", "260107")]
        )
        self.window_rows_by_range = window_rows_by_range
        self.explain_rows = explain_rows if explain_rows is not None else [("Read index IdxRegisterDate",)]
        self.explain_error = explain_error
        self.qc_controls_rows = qc_controls_rows or []
        self.qc_lots_rows = qc_lots_rows or []
        self.qc_results_rows = qc_results_rows or []
        self.bottle_rows = bottle_rows or []
        self.module_rows = module_rows or []
        self.carryover_rows = carryover_rows or []
        self.calls: list[tuple[str, list[object]]] = []

    def fetch_all(self, sql: str, params: tuple[object, ...] | list[object] = ()) -> list[tuple[object, ...]]:
        assert_readonly_sql(sql)
        param_list = list(params)
        self.calls.append((sql, param_list))
        if sql.lstrip().upper().startswith("EXPLAIN"):
            if self.explain_error is not None:
                raise self.explain_error
            return self.explain_rows
        if "thcaExportIETestMapping" in sql:
            return self.mapping_rows
        if "SQLUser.tTests" in sql:
            return self.test_rows
        if "SQLUser.tInstruments" in sql:
            return self.instrument_rows
        if "SQLUser.tInstrumentModules" in sql:
            return self.module_rows
        if "SQLUser.tTestVersions" in sql:
            return self.version_rows
        if "SQLUser.tconTestMapping" in sql:
            return self.instrument_test_rows
        if "SQLUser.tqcControls" in sql:
            return self.qc_controls_rows
        if "SQLUser.tqcLots" in sql:
            return self.qc_lots_rows
        if "SQLUser.tqcResults" in sql:
            return self.qc_results_rows
        if "SQLUser.tqcBottles" in sql:
            return self.bottle_rows
        if len(param_list) == 4:
            return self.carryover_rows
        if self.window_rows_by_range is not None and len(param_list) == 2:
            key = (str(param_list[0]), str(param_list[1]))
            return self.window_rows_by_range.get(key, [])
        return self.period_rows


def _settings(**overrides: object) -> Settings:
    return Settings(_env_file=None, **overrides)  # type: ignore[arg-type]


def test_default_settings_allow_all_instruments() -> None:
    s = _settings()
    assert s.parsed_instrument_ids() == ()
    assert _settings(recap_instrument_ids="ALL").parsed_instrument_ids() == ()
    assert _settings(recap_instrument_ids="572||1, 572||2").parsed_instrument_ids() == ("572||1", "572||2")


def test_window_query_all_instruments_uses_one_table_preagg() -> None:
    repo = InfinityRecapRepo(FakeClient(), _settings())

    sql, params = repo.build_window_query(
        date(2026, 11, 1),
        date(2026, 11, 8),
        version_ids=["TV-2", "TV-1", "TV-1"],
    )

    assert_readonly_sql(sql)
    assert "ot.rTests" in sql
    assert "GROUP BY r.rOrderTests, r.rTestVersions, r.rInstruments, r.WorkUnit" in sql
    assert "r.rInstruments IN" not in sql
    assert "INNER JOIN SQLUser.tOrderTests ot ON ot.ID = agg.r_order_tests" in sql
    assert "INNER JOIN SQLUser.tOrders o      ON o.ID = ot.rOrders" in sql
    assert "r.RegisterDate >= ?" in sql
    assert "r.RegisterDate <  ?" in sql
    assert "%NOINDEX r.rTestVersions IN ('TV-1', 'TV-2')" in sql
    assert sql.count("%NOLOCK") == 1
    assert sql.index("%NOLOCK") < sql.index("FROM (")
    assert "%NOFLATTEN" not in sql
    ver_sql = repo.active_test_version_query()
    assert "tconTestMapping" not in ver_sql
    assert "Status = 1" not in ver_sql
    assert "rhcaExportIEHostConfig = 14" in repo.external_code_query()
    assert params == ["2026-11-01", "2026-11-08"]

    period_sql, _ = repo.build_period_query("202611")
    assert "r.rTestVersions IN" not in period_sql


def test_query_options_explicit_instruments_noindex_and_export_host_config() -> None:
    repo = InfinityRecapRepo(
        FakeClient(),
        _settings(
            infinity_nolock=False,
            infinity_noindex_hints=False,
            recap_count_validated_only=True,
            recap_instrument_ids="572||1,572||2,573||1",
            recap_export_host_config_id=27,
        ),
    )

    sql, params = repo.build_period_query("202512", version_ids=["TV-9"])

    assert "%NOLOCK" not in sql
    assert "%NOINDEX" not in sql
    assert "r.rTestVersions IN ('TV-9')" in sql
    assert "r.rInstruments IN ('572||1', '572||2', '573||1')" in sql
    assert "r.Rerun = '0'" in sql
    assert "r.ValStatus = '1'" in sql
    assert params == ["2025-12-01", "2026-01-01"]
    assert "573||1" in repo.active_test_version_query()
    assert "rhcaExportIEHostConfig = 27" in repo.external_code_query()


def test_fetch_merges_chunks_preserves_multi_instruments_work_units_and_manual_rows() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-11-01", "2026-11-08"): [
                ("ORD-1", "100", "260107", "TV-1", "OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1", 2),
                ("ORD-1", "100", "260107", "TV-1", "OT-1", "572||1", "Instr.: 7 N. Serie.: MU2#c702#1#1", 3),
                ("ORD-1", "100", "260107", "TV-2", "OT-1", "572||2", "Instr.: 6 N. Serie.: MU1#c502#1#1", 1),
                ("ORD-3", "103", "WBC", None, "OT-3", "SYSMEX||1", "XN-3000#1", 2),
                ("ORD-2", "102", "260107", "TV-1", "OT-2", None, None, 1),
                (None, "101", "260107", "TV-1", None, "572||1", None, 2),
            ],
            ("2026-11-08", "2026-11-15"): [
                ("ORD-1", "100", "260107", "TV-1", "OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1", 4),
            ],
        },
        test_rows=[("260107", "Glukosa"), ("WBC", "Leukosit")],
        mapping_rows=[("260107", "aaa"), ("260107", "ZZZ"), ("260107", None)],
        version_rows=[("TV-1", "260107"), ("TV-2", "260107")],
        instrument_rows=[
            ("572||1", "Cobas c503 #1"),
            ("572||2", "Cobas c503 #2"),
            ("SYSMEX||1", "XN-3000"),
        ],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=7, recap_carryover_days=0))

    rows = repo.fetch_period_counts("202611")

    assert len(rows) == 5
    by_key = {(r.r_order_tests, r.instrument_id, r.work_unit): r for r in rows}
    assert by_key[("OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1")].jum == 6
    assert by_key[("OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1")].instrument_name == "Cobas c503 #1"
    assert by_key[("OT-1", "572||1", "Instr.: 7 N. Serie.: MU2#c702#1#1")].jum == 3
    assert by_key[("OT-1", "572||2", "Instr.: 6 N. Serie.: MU1#c502#1#1")].jum == 1
    assert by_key[("OT-1", "572||2", "Instr.: 6 N. Serie.: MU1#c502#1#1")].instrument_name == "Cobas c503 #2"
    assert by_key[("OT-3", "SYSMEX||1", "XN-3000#1")].r_tests == "WBC"
    assert by_key[("OT-3", "SYSMEX||1", "XN-3000#1")].test_name == "Leukosit"
    assert by_key[("OT-3", "SYSMEX||1", "XN-3000#1")].instrument_name == "XN-3000"
    assert by_key[("OT-2", "", "")].instrument_name == "Manual / Tanpa Alat"
    assert by_key[("OT-2", "", "")].work_unit == ""
    assert by_key[("OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1")].external_code == "ZZZ"
    assert repo.last_skipped == 1

    result_queries = [sql for sql, _ in client.calls if "SQLUser.tResults" in sql]
    assert len(result_queries) == 5
    assert all("r.rTestVersions IN" not in sql for sql in result_queries)


def test_empty_versions_still_fetches_all_instruments_via_order_tests() -> None:
    client = FakeClient(
        period_rows=[
            ("ORD-1", "100", "WBC", "TV-INACTIVE", "OT-1", "SYSMEX||1", "XN-1", 2),
        ],
        test_rows=[("WBC", "Leukosit")],
        version_rows=[],
        instrument_rows=[("SYSMEX||1", "Sysmex XN-1000")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31))

    rows = repo.fetch_period_counts("202611")

    assert len(rows) == 1
    assert rows[0].r_tests == "WBC"
    assert rows[0].instrument_id == "SYSMEX||1"
    assert rows[0].instrument_name == "Sysmex XN-1000"
    assert any("SQLUser.tResults" in sql for sql, _ in client.calls)


def test_empty_versions_short_circuits_only_for_explicit_instruments() -> None:
    client = FakeClient(
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "GLU")],
        version_rows=[],
    )
    repo = InfinityRecapRepo(client, _settings(recap_instrument_ids="572||1"))

    rows = repo.fetch_period_counts("202611")

    assert rows == []
    assert not any("SQLUser.tResults" in sql for sql, _ in client.calls)


def test_large_version_catalog_omits_sql_in_list_and_filters_in_python_for_explicit_inst() -> None:
    versions = [(f"TV-{i}", "260107") for i in range(505)]
    client = FakeClient(
        period_rows=[
            ("ORD-1", "100", "260107", "TV-0", "OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1", 3),
            ("ORD-2", "101", "OTHER_TEST", "TV-OTHER", "OT-2", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1", 9),
        ],
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "GLU")],
        version_rows=versions,
    )
    repo = InfinityRecapRepo(
        client,
        _settings(recap_chunk_days=31, recap_instrument_ids="572||1"),
    )

    rows = repo.fetch_period_counts("202611")

    assert len(rows) == 1
    assert rows[0].r_order_tests == "OT-1"
    result_sql = next(sql for sql, _ in client.calls if "SQLUser.tResults" in sql)
    assert "r.rTestVersions IN" not in result_sql


def test_catalogs_are_loaded_once_per_repo() -> None:
    client = FakeClient(
        period_rows=[],
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "GLU")],
        version_rows=[("TV-1", "260107")],
        instrument_rows=[("572||1", "Cobas")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31))

    repo.fetch_period_counts("202611")
    repo.fetch_period_counts("202610")

    catalog_calls = [
        sql
        for sql, _ in client.calls
        if "SQLUser.tTests" in sql
        or "SQLUser.tInstruments" in sql
        or "thcaExportIETestMapping" in sql
        or "SQLUser.tTestVersions" in sql
        or "SQLUser.tconTestMapping" in sql
    ]
    assert len(catalog_calls) == 5


def test_explain_period_query_and_fallback_probe() -> None:
    ok_client = FakeClient(explain_rows=[("Read index IdxRegisterDate",)])
    ok_repo = InfinityRecapRepo(ok_client, _settings(recap_chunk_days=7))
    res = ok_repo.explain_period_query("202611")
    assert res.plan_text == "Read index IdxRegisterDate"
    assert "'2026-11-01'" in res.select_sql
    assert "'2026-11-08'" in res.select_sql

    fallback_client = FakeClient(
        period_rows=[("ORD-1", "100", "260107", "TV-1", "OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1", 1)],
        explain_error=RuntimeError("EXPLAIN not supported"),
    )
    fallback_repo = InfinityRecapRepo(fallback_client, _settings(recap_chunk_days=7))
    fb = fallback_repo.explain_period_query("202611")
    assert fb.plan_text is None
    assert fb.explain_error == "EXPLAIN not supported"
    assert fb.probe_rows == 1
    assert fb.probe_elapsed_ms is not None
    assert fallback_client.calls[-1][1] == ["2026-11-01", "2026-11-02"]


def test_classify_sample_distinguishes_qc_cal_and_patient() -> None:
    assert classify_sample("QC-GLUC-1", None) == "QC"
    assert classify_sample("CTRL01", "CTRL01") == "QC"
    assert classify_sample("CAL-LDL-2", None) == "CALIBRATOR"
    assert classify_sample("PME-2026-01", None) == "NON_PATIENT"
    assert classify_sample("202611270001", "202611270001") == "PATIENT"
    assert classify_sample("ICAL-99", None, patient_prefixes=("20", "RM")) == "NON_PATIENT"
    assert classify_sample("202611270002", None, patient_prefixes=("20", "RM")) == "PATIENT"


def test_fetch_captures_validation_flags_and_sample_class_13_columns() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-11-01", "2026-11-08"): [
                ("20261101001", "100", "260107", "TV-1", "OT-10", "572||1", "MU1", 2, 1, 1, date(2026, 11, 2), "H", "20261101001"),
                ("20261101002", "101", "260107", "TV-1", "OT-11", "572||1", "MU1", 1, 0, 0, None, None, "20261101002"),
                ("QC-CHM-1", "102", "260107", "TV-1", "OT-12", "572||1", "MU1", 3, 3, 0, "20261103", None, "QC-CHM-1"),
            ],
            ("2026-11-08", "2026-11-15"): [
                ("20261101001", "100", "260107", "TV-1", "OT-10", "572||1", "MU1", 1, 0, 1, None, "DL", "20261101001"),
            ],
        },
        test_rows=[("260107", "Glukosa")],
        version_rows=[("TV-1", "260107")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=7, recap_carryover_days=0))
    rows = repo.fetch_period_counts("202611")
    by_ot = {r.r_order_tests: r for r in rows}

    assert by_ot["OT-10"].jum == 3
    assert by_ot["OT-10"].validated_runs == 1
    assert by_ot["OT-10"].has_validated is True
    assert by_ot["OT-10"].rerun_flag_runs == 2
    assert by_ot["OT-10"].sample_class == "PATIENT"
    assert by_ot["OT-10"].val_date == "2026-11-02"
    assert by_ot["OT-10"].flag_codes == "DL,H"

    assert by_ot["OT-11"].has_validated is False
    assert by_ot["OT-11"].validated_runs == 0
    assert by_ot["OT-12"].sample_class == "QC"
    assert by_ot["OT-12"].val_date == "2026-11-03"


def test_fetch_18_columns_enrichment_dot_exclusion_and_test_use() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-11-01", "2026-12-01"): [
                (
                    "20261101001", "100", "260107", "TV-1", "OT-18",
                    "572||1", "MU1", 2, 1, 1, date(2026, 11, 2), "DL", "20261101001",
                    "572||1||c502-1-1", 1, 1, "LOT-R1-A", 1,
                ),
            ],
        },
        test_rows=[("260107", "Glukosa", 1), ("1101", "Darah Lengkap", 2)],
        version_rows=[("TV-1", "260107")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31))
    sql, _ = repo.build_window_query(date(2026, 11, 1), date(2026, 11, 8))
    assert "r.ValueResult <> '.'" in sql
    assert "r.InstrumentModuleID" in sql
    assert "r.ReagentLot1" in sql

    rows = repo.fetch_period_counts("202611")
    assert len(rows) == 1
    assert rows[0].module_id == "572||1||c502-1-1"
    assert rows[0].dilution_runs == 1
    assert rows[0].manual_runs == 1
    assert rows[0].reagent_lot == "LOT-R1-A"
    assert rows[0].is_stat is True
    assert repo.test_use_catalog == {"260107": 1, "1101": 2}


def test_fetch_native_qc_cal_bottles_and_modules() -> None:
    client = FakeClient(
        test_rows=[("2100", "Albumin", 1), ("260201", "ISE Na", 1)],
        version_rows=[("TV-1", "2100"), ("TV-2", "260201")],
        qc_controls_rows=[("1", "PCCC1_001", "PCCC1"), ("4", "CFAS_001", "CFAS")],
        qc_lots_rows=[("15", "LOT-15A"), ("94", "LOT-94B")],
        qc_results_rows=[
            ("572||1", "572||1||c502-1-1", "", 2100, False, 1, 4, 0, 1),
            ("572||1", "572||1||ISE-1-1", "", 260201, True, 4, 2, 0, 0),
        ],
        bottle_rows=[
            ("572||1", "572||1||c502-1-1", "2100", "2026-11-05 08:00:00", "2026-11-20 17:00:00", 15, 94),
            ("572||1", "572||1||c502-1-1", "2100", "2026-10-25 08:00:00", "2026-11-04 12:00:00", 15, None),
        ],
        module_rows=[
            ("572||1||c502-1-1", None, "c502-1-1", "c502-1-1", 572, 1),
        ],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31))

    mods = repo.fetch_instrument_modules()
    assert len(mods) == 1
    assert mods[0].instrument_id == "572||1"
    assert mods[0].module_code == "c502-1-1"

    qc_rows = repo.fetch_period_qc_cal("202611")
    qc_call = next((sql, p) for sql, p in client.calls if "SQLUser.tqcResults" in sql)
    assert "q.rTest IN (2100, 260201)" in qc_call[0]
    assert qc_call[1] == ["20261101000000", "20261201000000"]
    assert len(qc_rows) == 2
    by_type = {r.run_type: r for r in qc_rows}
    assert by_type["QC"].run_count == 4
    assert by_type["QC"].alarm_runs == 1
    assert by_type["QC"].control_name == "PCCC1"
    assert by_type["CALIBRATOR"].run_count == 2
    assert by_type["CALIBRATOR"].control_name == "CFAS"

    bottles = repo.fetch_period_reagent_bottles("202611")
    assert len(bottles) == 1
    assert bottles[0].bottles_loaded == 1
    assert bottles[0].bottles_discarded == 2
    assert bottles[0].distinct_lots == 2
    assert bottles[0].lot_numbers == "LOT-15A, LOT-94B"


def test_carryover_captures_prev_month_registered_validated_in_current_period() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-12-01", "2027-01-01"): [
                ("20261201001", "200", "260107", "TV-1", "OT-200", "572||1", "MU1", 1, 1, 0, date(2026, 12, 1), None, "20261201001"),
            ],
        },
        carryover_rows=[
            ("20261130999", "199", "260107", "TV-1", "OT-199", "572||1", "MU1", 1, 1, 0, date(2026, 12, 1), None, "20261130999"),
        ],
        test_rows=[("260107", "Glukosa", 1)],
        version_rows=[("TV-1", "260107")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31, recap_carryover_days=14))
    rows = repo.fetch_period_counts("202612")
    by_ot = {r.r_order_tests: r for r in rows}

    assert set(by_ot) == {"OT-200", "OT-199"}
    assert by_ot["OT-199"].val_date == "2026-12-01"
    carry_call = next((sql, p) for sql, p in client.calls if len(p) == 4)
    assert "r.ValDate >= ?" in carry_call[0]
    assert carry_call[1] == ["2026-11-17", "2026-12-01", "2026-12-01", "2027-01-01"]


def test_fetch_24_columns_unregistered_no_patient_and_zero_extra_joins() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-11-01", "2026-12-01"): [
                (
                    None, "900", "260101", "TV-1", "OT-UNREG",
                    "800||6", "Nova A", 1, 0, 0, None, None, "000000270159",
                    "800||6||M1", 0, 0, None, 0,
                    0, None, None, "CSUSER", "0004", "1",
                ),
                (
                    None, "901", "260101", "TV-1", "OT-LOC-KP",
                    "800||3", "UWAM-3", 1, 1, 0, date(2026, 11, 25), None, "372611250002",
                    "800||3||M1", 0, 0, None, 0,
                    1, None, "KP", "SUAIF", "0005", None,
                ),
            ],
        },
        test_rows=[("260101", "pH", 1)],
        version_rows=[("TV-1", "260101")],
        instrument_rows=[("800||6", "Nova A"), ("800||3", "Sysmex UWAM-3")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31, recap_carryover_days=0))
    win_sql, _ = repo.build_window_query(date(2026, 11, 1), date(2026, 12, 1))
    carry_sql, _ = repo.build_carryover_query(date(2026, 10, 18), date(2026, 11, 1), date(2026, 12, 1))
    for sql in (win_sql, carry_sql):
        assert "o.rPatients" in sql
        assert "r.RegisterUser" in sql
        assert "r.RackNumber" in sql
        assert "JOIN" in sql
        assert "tPatients" not in sql

    rows = repo.fetch_period_counts("202611")
    by_ot = {r.r_order_tests: r for r in rows}
    assert by_ot["OT-UNREG"].has_patient is False
    assert by_ot["OT-UNREG"].host_id == ""
    assert by_ot["OT-UNREG"].register_user == "CSUSER"
    assert by_ot["OT-UNREG"].rack_info == "0004:1"
    assert by_ot["OT-LOC-KP"].has_patient is True
    assert by_ot["OT-LOC-KP"].order_origin == "KP"
    assert by_ot["OT-LOC-KP"].register_user == "SUAIF"
    assert by_ot["OT-LOC-KP"].rack_info == "0005"
