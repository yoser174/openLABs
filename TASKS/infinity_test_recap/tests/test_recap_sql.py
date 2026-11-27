"""Unit tests for the read-only Infinity recap query builder and enrichment."""

from __future__ import annotations

from datetime import date

from infinity_test_recap.config import Settings
from infinity_test_recap.db.infinity_client import assert_readonly_sql
from infinity_test_recap.db.infinity_recap_repo import InfinityRecapRepo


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
    ) -> None:
        self.period_rows = period_rows or []
        self.test_rows = test_rows or []
        self.mapping_rows = mapping_rows or []
        self.version_rows = version_rows if version_rows is not None else [("TV-1", "260107")]
        self.instrument_rows = (
            instrument_rows
            if instrument_rows is not None
            else [("572||1", "Cobas Pro 1"), ("572||2", "Cobas Pro 2")]
        )
        self.instrument_test_rows = (
            instrument_test_rows if instrument_test_rows is not None else [("572||1", "260107")]
        )
        self.window_rows_by_range = window_rows_by_range
        self.explain_rows = explain_rows if explain_rows is not None else [("Read index IdxRegisterDate",)]
        self.explain_error = explain_error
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
        if "SQLUser.tTestVersions" in sql:
            return self.version_rows
        if "SQLUser.tconTestMapping" in sql:
            return self.instrument_test_rows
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
    assert "GROUP BY r.rOrderTests, r.rTestVersions, r.rInstruments" in sql
    assert "r.rInstruments IN" not in sql
    assert "INNER JOIN SQLUser.tOrderTests ot ON ot.ID = agg.r_order_tests" in sql
    assert "INNER JOIN SQLUser.tOrders o      ON o.ID = ot.rOrders" in sql
    assert "r.RegisterDate >= ?" in sql
    assert "r.RegisterDate <  ?" in sql
    assert "%NOINDEX r.rTestVersions IN ('TV-1', 'TV-2')" in sql
    assert sql.count("%NOLOCK") == 1
    assert sql.index("%NOLOCK") < sql.index("FROM (")
    assert "%NOFLATTEN" not in sql
    assert "tconTestMapping" not in repo.active_test_version_query()
    assert "rhcaExportIEHostConfig = 14" in repo.external_code_query()
    assert params == ["2026-11-01", "2026-11-08"]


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


def test_fetch_merges_chunks_preserves_multi_instruments_and_manual_rows() -> None:
    client = FakeClient(
        window_rows_by_range={
            ("2026-11-01", "2026-11-08"): [
                ("ORD-1", "100", "TV-1", "OT-1", "572||1", 2),
                ("ORD-1", "100", "TV-2", "OT-1", "572||2", 1),
                ("ORD-2", "102", "TV-1", "OT-2", None, 1),
                (None, "101", "TV-1", None, "572||1", 2),
            ],
            ("2026-11-08", "2026-11-15"): [
                ("ORD-1", "100", "TV-1", "OT-1", "572||1", 4),
            ],
        },
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "aaa"), ("260107", "ZZZ"), ("260107", None)],
        version_rows=[("TV-1", "260107"), ("TV-2", "260107")],
        instrument_rows=[("572||1", "Cobas c503 #1"), ("572||2", "Cobas c503 #2")],
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=7))

    rows = repo.fetch_period_counts("202611")

    assert len(rows) == 3
    by_key = {(r.r_order_tests, r.instrument_id): r for r in rows}
    assert by_key[("OT-1", "572||1")].jum == 6
    assert by_key[("OT-1", "572||1")].instrument_name == "Cobas c503 #1"
    assert by_key[("OT-1", "572||2")].jum == 1
    assert by_key[("OT-1", "572||2")].instrument_name == "Cobas c503 #2"
    assert by_key[("OT-2", "")].instrument_name == "Manual / Tanpa Alat"
    assert by_key[("OT-1", "572||1")].external_code == "ZZZ"
    assert repo.last_skipped == 1

    result_queries = [sql for sql, _ in client.calls if "SQLUser.tResults" in sql]
    assert len(result_queries) == 5


def test_empty_versions_short_circuits_without_querying_tresults() -> None:
    client = FakeClient(
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "GLU")],
        version_rows=[],
    )
    repo = InfinityRecapRepo(client, _settings())

    rows = repo.fetch_period_counts("202611")

    assert rows == []
    assert not any("SQLUser.tResults" in sql for sql, _ in client.calls)


def test_large_version_catalog_omits_sql_in_list_and_filters_in_python() -> None:
    versions = [(f"TV-{i}", "260107") for i in range(505)]
    client = FakeClient(
        period_rows=[
            ("ORD-1", "100", "TV-0", "OT-1", "572||1", 3),
            ("ORD-2", "101", "TV-OTHER", "OT-2", "572||1", 9),
        ],
        test_rows=[("260107", "Glukosa")],
        mapping_rows=[("260107", "GLU")],
        version_rows=versions,
    )
    repo = InfinityRecapRepo(client, _settings(recap_chunk_days=31))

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
        period_rows=[("ORD-1", "100", "TV-1", "OT-1", "572||1", 1)],
        explain_error=RuntimeError("EXPLAIN not supported"),
    )
    fallback_repo = InfinityRecapRepo(fallback_client, _settings(recap_chunk_days=7))
    fb = fallback_repo.explain_period_query("202611")
    assert fb.plan_text is None
    assert fb.explain_error == "EXPLAIN not supported"
    assert fb.probe_rows == 1
    assert fb.probe_elapsed_ms is not None
    assert fallback_client.calls[-1][1] == ["2026-11-01", "2026-11-02"]
