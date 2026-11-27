"""Unit tests for optimized InfinityRepo SQL generation, caching, and tiebreaking."""

from __future__ import annotations

from datetime import date, datetime, time

from infinity_results.config import Settings
from infinity_results.db.infinity_repo import InfinityRepo


class _StubInfinityClient:
    def __init__(self, handler) -> None:
        self._handler = handler
        self.queries: list[tuple[str, tuple[object, ...]]] = []

    def fetch_all(self, sql: str, params=()):
        param_tuple = tuple(params)
        self.queries.append((sql, param_tuple))
        return self._handler(sql, param_tuple)


def _make_raw_row(result_id: int, ts: datetime, sample_id: str = "312611240001"):
    return (
        result_id,
        ts,
        "14.0",
        "N",
        "ADMIN",
        ts.date(),
        ts.time(),
        ts.date(),
        "INS1",
        "TST_HB",
        "EXT1",
        f"ORD_{result_id}",
        f"ID1_{result_id}",
        sample_id,
        "000123",
        ts.date(),
        time(10, 0, 0),
        "Photometric",
        None,
        12,
        16,
    )


def test_master_catalog_caches_in_memory_and_dedups_by_testid() -> None:
    def _handler(sql: str, params):
        if "FROM SQLUser.trrpSupergroupings" in sql:
            return [
                ("TST_HB", "1101", "Hemoglobin", "1", "g/dL", 1, "DL", "1", "HEMATO", "PK", 1, 1, 1, 1),
                ("TST_HB", "9999", "Dup Should Ignore", "2", "g/dL", 1, "DL", "2", "OTHER", "PK", 2, 1, 1, 1),
            ]
        if "FROM SQLUser.tInstruments" in sql:
            return [("INS1", "Cobas c503")]
        if "FROM SQLUser.tDemographicValues" in sql:
            return [
                ("115", "DR1", "dr. Budi"),
                ("116", "RJ", "Rawat Jalan"),
            ]
        raise AssertionError(f"Unexpected SQL: {sql}")

    client = _StubInfinityClient(_handler)
    settings = Settings(_env_file=None, catalog_cache_ttl_sec=600)
    repo = InfinityRepo(client, settings)

    cat1 = repo.load_master_catalog()
    cat2 = repo.load_master_catalog()
    assert cat1 is cat2
    assert len(client.queries) == 3
    assert cat1.tests_by_test_id["TST_HB"].test_code == "1101"
    assert cat1.instruments_by_id["INS1"] == "Cobas c503"
    assert cat1.doctors_by_code["DR1"] == "dr. Budi"
    assert "RJ" in cat1.valid_filter_codes


def test_fetch_delta_by_ts_sargable_sql_and_tiebreak_burst() -> None:
    wm_ts = datetime(2026, 11, 24, 10, 0, 0)

    def _handler(sql: str, params):
        if "r.TS_TSDateTime >= ?" in sql:
            return [
                _make_raw_row(100, wm_ts),
                _make_raw_row(101, wm_ts),
            ]
        if "r.TS_TSDateTime = ? AND r.ID > ?" in sql:
            assert params[-1] == 101
            return [_make_raw_row(102, wm_ts)]
        if "r.TS_TSDateTime > ?" in sql:
            return [_make_raw_row(103, datetime(2026, 11, 24, 10, 0, 1))]
        raise AssertionError(f"Unexpected SQL: {sql}")

    client = _StubInfinityClient(_handler)
    settings = Settings(_env_file=None, batch_size=2, infinity_nolock=True, infinity_ts_format="iso")
    repo = InfinityRepo(client, settings)

    rows = repo.fetch_delta_by_ts(wm_ts, watermark_id=101, limit=2)
    assert [r.result_id for r in rows] == [102, 103]
    assert rows[-1].ts_raw == datetime(2026, 11, 24, 10, 0, 1)

    first_sql, first_params = client.queries[0]
    assert "SELECT %NOLOCK TOP 2 " in first_sql
    assert "%NOINDEX r.ValStatus = '1'" in first_sql
    assert "%NOINDEX o.SampleID LIKE ?" in first_sql
    assert "r.RegisterDate >= ?" in first_sql
    assert "o.SampleID <> ?" in first_sql
    assert 'tr."Method"' in first_sql
    assert "to_char" not in first_sql.lower()
    assert "left(" not in first_sql.lower()
    assert "DISTINCT" not in first_sql.upper()
    assert "31%" in first_params
    assert "2026-11-17" in first_params


def test_fetch_delta_uses_compact_ts_literals_after_detecting_compact_column() -> None:
    wm_first = datetime(2026, 1, 1, 0, 0, 0)
    wm_next = datetime(2026, 1, 2, 10, 34, 30)
    calls: list[tuple[str, tuple[object, ...]]] = []

    def _handler(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return []
        calls.append((sql, params))
        if len(calls) == 1:
            row = list(_make_raw_row(19900494, wm_next))
            row[1] = "20260102103430"
            return [tuple(row)]
        if len(calls) == 2:
            # Immediate mid-query retry using compact literals
            row = list(_make_raw_row(19900494, wm_next))
            row[1] = "20260102103430"
            return [tuple(row)]
        return []

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None, batch_size=50, index_window_days=0))

    rows = repo.fetch_delta_by_ts(wm_first, 0, 50)
    assert rows[0].ts_datetime == wm_next
    assert rows[0].ts_raw == "20260102103430"
    assert "20260101000000" in calls[1][1]

    repo.fetch_delta_by_ts(wm_next, 19900494, 50)
    assert "20260102103430" in calls[2][1]
    assert "2026-01-02 10:34:30" not in calls[2][1]


def test_index_date_column_modes_and_window_bounds() -> None:
    wm_ts = datetime(2026, 11, 24, 10, 0, 0)
    end_ts = datetime(2026, 11, 25, 23, 59, 59)

    client_val = _StubInfinityClient(lambda sql, params: [])
    repo_val = InfinityRepo(
        client_val,
        Settings(
            _env_file=None,
            index_date_column="ValueResultDate",
            index_lookback_days=3,
            infinity_ts_format="iso",
        ),
    )
    repo_val.fetch_results_window(wm_ts, end_ts, wm_ts, 0, 50)
    val_sql, val_params = client_val.queries[0]
    assert "r.ValueResultDate >= ?" in val_sql
    assert "r.ValueResultDate <= ?" in val_sql
    assert "%NOINDEX r.ValStatus = '1'" in val_sql
    assert "2026-11-21" in val_params
    assert "2026-11-25" in val_params

    client_none = _StubInfinityClient(lambda sql, params: [])
    repo_none = InfinityRepo(
        client_none,
        Settings(_env_file=None, index_date_column="none", infinity_ts_format="iso"),
    )
    repo_none.fetch_delta_by_ts(wm_ts, watermark_id=0, limit=50)
    none_sql, _ = client_none.queries[0]
    assert "RegisterDate >=" not in none_sql
    assert "ValueResultDate >=" not in none_sql
    assert "%NOINDEX" not in none_sql


def test_explain_hot_query_builds_literal_explain_sql() -> None:
    anchor = datetime(2026, 11, 25, 6, 30, 0)

    def _handler(sql: str, params):
        assert sql.startswith("EXPLAIN SELECT %NOLOCK ")
        assert "?" not in sql
        assert params == ()
        return [("<plan>Read index SQLUser.tResults.IdxRegisterDate</plan>",)]

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None, batch_size=100, infinity_ts_format="iso"))
    repo._today = lambda: date(2026, 11, 25)  # type: ignore[method-assign]
    res = repo.explain_hot_query(anchor)

    assert "r.RegisterDate >= '2026-11-18'" in res.select_sql
    assert "r.TS_TSDateTime >= '2026-11-25 06:30:00'" in res.select_sql
    assert "%NOINDEX r.ValStatus = '1'" in res.select_sql
    assert res.plan_text is not None
    assert "IdxRegisterDate" in res.plan_text


def test_explain_hot_query_falls_back_to_timed_top5_probe_on_cache_error() -> None:
    anchor = datetime(2026, 11, 25, 6, 30, 0)

    def _handler(sql: str, params):
        if sql.startswith("EXPLAIN "):
            raise RuntimeError("SQLCODE: <-51>:<SQL statement expected>")
        assert "SELECT %NOLOCK TOP 5 " in sql
        assert "r.RegisterDate >= ?" in sql
        return [_make_raw_row(1, anchor), _make_raw_row(2, anchor)]

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None, batch_size=500, infinity_ts_format="iso"))
    repo._today = lambda: date(2026, 11, 25)  # type: ignore[method-assign]
    res = repo.explain_hot_query(anchor)

    assert res.plan_text is None
    assert res.explain_error is not None and "-51" in res.explain_error
    assert res.probe_rows == 2
    assert res.probe_elapsed_ms is not None and res.probe_elapsed_ms >= 0.0


def test_fetch_delta_by_val_datetime_two_step_seek() -> None:
    val_date = date(2026, 11, 24)

    def _handler(sql: str, params):
        if "r.ValDate = ? AND r.ValHour >= ?" in sql:
            return [_make_raw_row(10, datetime(2026, 11, 24, 9, 0, 0))]
        if "r.ValDate > ?" in sql:
            return [_make_raw_row(11, datetime(2026, 11, 25, 8, 0, 0))]
        raise AssertionError(f"Unexpected SQL: {sql}")

    client = _StubInfinityClient(_handler)
    settings = Settings(_env_file=None, cursor_mode="val_datetime", batch_size=10)
    repo = InfinityRepo(client, settings)

    rows = repo.fetch_delta_by_val_datetime(
        val_date=val_date,
        val_sec=9 * 3600,
        watermark_id=10,
        limit=10,
    )
    assert [r.result_id for r in rows] == [11]
    assert len(client.queries) == 2


def test_batch_demographics_and_comments_chunking() -> None:
    def _handler(sql: str, params):
        if "FROM SQLUser.tOrderDemographics" in sql:
            return [
                ("ID1_1", "124", "VN-1", None),
                ("ID1_1", "123", "ON-1", None),
                ("ID1_1", "115", None, "DR1"),
                ("ID1_1", "116", None, "RJ"),
                ("ID1_2", "116", None, "BAD"),
            ]
        if "FROM SQLUser.tComments" in sql:
            return [
                (100, "ORD_100", "Catatan A"),
                (100, "ORD_100", "Catatan A"),
                (100, "ORD_100", "Catatan B"),
                (100, "ORD_OTHER", "Bukan milik order ini"),
            ]
        raise AssertionError(f"Unexpected SQL: {sql}")

    client = _StubInfinityClient(_handler)
    settings = Settings(_env_file=None, enrichment_chunk_size=2)
    repo = InfinityRepo(client, settings)

    demos = repo.fetch_demographics_batch(
        ["ID1_1", "ID1_2", "ID1_3"],
        valid_filter_codes=frozenset({"RJ"}),
    )
    assert len([q for q in client.queries if "tOrderDemographics" in q[0]]) == 2
    assert demos["ID1_1"].visit_number == "VN-1"
    assert demos["ID1_1"].order_number == "ON-1"
    assert demos["ID1_1"].doctor_code == "DR1"
    assert demos["ID1_1"].has_valid_filter is True
    assert demos["ID1_2"].has_valid_filter is False

    comments = repo.fetch_comments_batch([100, 101, 102])
    assert comments[(100, "ORD_100")] == "Catatan A; Catatan B"
    assert (100, "ORD_OTHER") in comments


def test_inspect_indexes_falls_back_to_dictionary() -> None:
    def _handler(sql: str, params):
        if "INFORMATION_SCHEMA.INDEXES" in sql:
            raise RuntimeError("INFORMATION_SCHEMA not available")
        return [("SQLUser.tResults", "idxTS", "TS_TSDateTime", 0)]

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None))
    indexes = repo.inspect_indexes()
    assert len(indexes) == 1
    assert indexes[0].table_name == "tResults"
    assert indexes[0].index_name == "idxTS"
    assert indexes[0].columns == "TS_TSDateTime"
    assert indexes[0].is_unique is False


def test_auto_probe_detects_compact_ts_before_first_query_and_backfill_to() -> None:
    wm = datetime(2026, 1, 5, 11, 56, 0)
    end_ts = datetime(2026, 1, 5, 23, 59, 59)

    def _handler(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return [("20260104112540",)]
        if sql.startswith("EXPLAIN "):
            return [("<plan>OK</plan>",)]
        return []

    client_delta = _StubInfinityClient(_handler)
    repo_delta = InfinityRepo(client_delta, Settings(_env_file=None, index_window_days=0))
    repo_delta.fetch_delta_by_ts(wm, watermark_id=10, limit=50)
    assert "TOP 1 TS_TSDateTime" in client_delta.queries[0][0]
    assert "20260105115600" in client_delta.queries[1][1]
    assert "2026-01-05 11:56:00" not in client_delta.queries[1][1]

    client_win = _StubInfinityClient(_handler)
    repo_win = InfinityRepo(client_win, Settings(_env_file=None))
    repo_win.fetch_results_window(wm, end_ts, wm, 0, 50)
    assert "20260105115600" in client_win.queries[1][1]
    assert "20260105235959" in client_win.queries[1][1]
    assert "2026-01-05 23:59:59" not in client_win.queries[1][1]

    client_exp = _StubInfinityClient(_handler)
    repo_exp = InfinityRepo(client_exp, Settings(_env_file=None))
    repo_exp._today = lambda: date(2026, 1, 6)  # type: ignore[method-assign]
    exp_res = repo_exp.explain_hot_query(wm)
    assert "r.TS_TSDateTime >= '20260105115600'" in exp_res.select_sql


def test_fetch_delta_retries_compact_when_detected_mid_query_without_leaking_stale_rows() -> None:
    wm = datetime(2026, 1, 5, 11, 56, 0)
    old_ts = datetime(2026, 1, 4, 11, 25, 40)
    new_ts = datetime(2026, 1, 5, 12, 0, 0)
    hot_queries: list[tuple[str, tuple[object, ...]]] = []

    def _handler(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return []
        hot_queries.append((sql, params))
        if any(p == "2026-01-05 11:56:00" for p in params):
            r1 = list(_make_raw_row(100, old_ts))
            r1[1] = "20260104112540"
            r2 = list(_make_raw_row(101, old_ts))
            r2[1] = "20260104112541"
            return [tuple(r1), tuple(r2)]
        assert "20260105115600" in params
        r_new = list(_make_raw_row(200, new_ts))
        r_new[1] = "20260105120000"
        return [tuple(r_new)]

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None, batch_size=2, index_window_days=0))
    rows = repo.fetch_delta_by_ts(wm, watermark_id=50, limit=2)

    assert [r.result_id for r in rows] == [200]
    assert len(hot_queries) == 2
    assert "r.TS_TSDateTime > ?" not in hot_queries[1][0]


def test_fetch_delta_adaptive_upper_bound_and_holiday_gap_fallback() -> None:
    wm_old = datetime(2026, 1, 5, 11, 56, 0)
    wm_recent = datetime(2026, 11, 24, 10, 0, 0)

    def _handler_hits_in_window(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return [("20260105115600",)]
        r = list(_make_raw_row(301, datetime(2026, 1, 5, 12, 0, 0)))
        r[1] = "20260105120000"
        return [tuple(r)]

    client1 = _StubInfinityClient(_handler_hits_in_window)
    repo1 = InfinityRepo(
        client1,
        Settings(_env_file=None, batch_size=500, index_date_column="RegisterDate", index_window_days=7),
    )
    repo1._today = lambda: date(2026, 11, 25)  # type: ignore[method-assign]
    rows1 = repo1.fetch_delta_by_ts(wm_old, watermark_id=0, limit=500)
    assert len(rows1) == 1
    assert repo1.last_fetch_hit_limit is True
    sql1, params1 = client1.queries[1]
    assert "r.RegisterDate <= ?" in sql1
    assert "r.TS_TSDateTime <= ?" in sql1
    assert "2026-01-12" in params1
    assert "20260112235959" in params1

    # Quiet/holiday gap > 7 days: capped query returns [], automatically falls back to unbounded
    gap_calls: list[tuple[str, tuple[object, ...]]] = []

    def _handler_holiday_gap(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return [("20260105115600",)]
        gap_calls.append((sql, params))
        if "r.RegisterDate <= ?" in sql:
            return []
        r = list(_make_raw_row(401, datetime(2026, 2, 1, 9, 0, 0)))
        r[1] = "20260201090000"
        return [tuple(r)]

    client2 = _StubInfinityClient(_handler_holiday_gap)
    repo2 = InfinityRepo(client2, Settings(_env_file=None, batch_size=500, index_window_days=7))
    repo2._today = lambda: date(2026, 11, 25)  # type: ignore[method-assign]
    rows2 = repo2.fetch_delta_by_ts(wm_old, watermark_id=0, limit=500)
    assert [r.result_id for r in rows2] == [401]
    assert repo2.last_fetch_hit_limit is False
    assert len(gap_calls) == 2
    assert "r.RegisterDate <= ?" not in gap_calls[1][0]

    # Realtime watermark within index_window_days of today: no upper bound
    realtime_calls: list[str] = []

    def _handler_realtime(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return [("20261124100000",)]
        realtime_calls.append(sql)
        return []

    client3 = _StubInfinityClient(_handler_realtime)
    repo3 = InfinityRepo(client3, Settings(_env_file=None, index_window_days=7))
    repo3._today = lambda: date(2026, 11, 25)  # type: ignore[method-assign]
    repo3.fetch_delta_by_ts(wm_recent, watermark_id=0, limit=500)
    assert len(realtime_calls) == 1
    assert "r.RegisterDate <= ?" not in realtime_calls[0]


def test_last_fetch_hit_limit_true_when_tiebreak_reduces_filtered_count() -> None:
    wm = datetime(2026, 11, 24, 10, 0, 0)

    def _handler(sql: str, params):
        if "TOP 1 TS_TSDateTime" in sql:
            return []
        return [
            _make_raw_row(100, wm),
            _make_raw_row(101, datetime(2026, 11, 24, 10, 0, 1)),
        ]

    client = _StubInfinityClient(_handler)
    repo = InfinityRepo(client, Settings(_env_file=None, batch_size=2, infinity_ts_format="iso"))
    rows = repo.fetch_delta_by_ts(wm, watermark_id=100, limit=2)
    assert [r.result_id for r in rows] == [101]
    assert repo.last_fetch_hit_limit is True
