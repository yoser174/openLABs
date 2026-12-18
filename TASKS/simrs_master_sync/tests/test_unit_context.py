"""Tests for the read-only unit-context analysis query."""

from __future__ import annotations

from datetime import datetime


def test_fetch_unit_context_returns_total_and_breakdown():
    from simrs_master_sync.db.simrs_reader import fetch_unit_context

    t1 = datetime(2025, 12, 8, 8, 0, 0)
    t2 = datetime(2026, 12, 7, 9, 0, 0)
    calls: list[tuple[str, dict[str, object]]] = []

    class FakeResult:
        def __init__(self, rows):
            self._rows = rows

        def scalar(self):
            return self._rows[0][0]

        def fetchall(self):
            return list(self._rows)

    class FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return None

        def execute(self, stmt, params):
            calls.append((str(stmt), dict(params)))
            if "GROUP BY 1, 2, 3" in str(stmt):
                return FakeResult([("451", "451", "IGD", 10, t1, t2)])
            return FakeResult([(12,)])

    class FakeEngine:
        def connect(self):
            return FakeConn()

    since = datetime(2025, 12, 7, 17, 0, 0)
    ctx = fetch_unit_context(
        FakeEngine(), "400143156", schema="bridging_lis", since=since, limit=5
    )

    assert ctx.kd_unit == "400143156"
    assert ctx.total_orders == 12
    assert len(ctx.rows) == 1
    assert ctx.rows[0].reg_unit == "451"
    assert ctx.rows[0].ward_name == "IGD"
    assert ctx.rows[0].jml_order == 10

    assert len(calls) == 2
    for sql_text, params in calls:
        assert "FROM bridging_lis.registration_mapping rm" in sql_text
        assert params["kd"] == "400143156"
        assert params["since"] == since
    assert "LIMIT :limit" in calls[1][0]
    assert calls[1][1]["limit"] == 5


def test_fetch_unit_context_without_window_has_no_since_clause():
    from simrs_master_sync.db.simrs_reader import fetch_unit_context

    sql_seen: list[str] = []

    class FakeResult:
        def __init__(self, rows):
            self._rows = rows

        def scalar(self):
            return self._rows[0][0]

        def fetchall(self):
            return list(self._rows)

    class FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return None

        def execute(self, stmt, params):
            sql_seen.append(str(stmt))
            if "GROUP BY 1, 2, 3" in str(stmt):
                return FakeResult([])
            return FakeResult([(0,)])

    class FakeEngine:
        def connect(self):
            return FakeConn()

    ctx = fetch_unit_context(FakeEngine(), "999", since=None)

    assert ctx.total_orders == 0
    assert ctx.rows == []
    assert all("order_datetime >=" not in sql for sql in sql_seen)


def test_fetch_unit_top_items_uses_non_deleted_filter():
    from simrs_master_sync.db.simrs_reader import fetch_unit_top_items

    calls: list[tuple[str, dict[str, object]]] = []

    class FakeResult:
        def fetchall(self):
            return [("GLUCOMETER (GDS)", 7)]

    class FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return None

        def execute(self, stmt, params):
            calls.append((str(stmt), dict(params)))
            return FakeResult()

    class FakeEngine:
        def connect(self):
            return FakeConn()

    rows = fetch_unit_top_items(FakeEngine(), " 400143156 ", since=None, limit=3)

    assert rows[0].label == "GLUCOMETER (GDS)"
    assert rows[0].jml_order == 7
    sql_text, params = calls[0]
    assert "ordered_item oi" in sql_text
    assert "LIMIT :limit" in sql_text
    assert params == {"kd": "400143156", "sts_delete": "0", "limit": 3}
