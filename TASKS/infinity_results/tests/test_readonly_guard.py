"""Unit tests for strictly READ-ONLY Cobas Infinity SQL guard and ODBC client."""

from __future__ import annotations

import pytest

from infinity_results.db.infinity_client import (
    InfinityReadOnlyClient,
    ReadOnlyViolationError,
    assert_readonly_sql,
    render_readonly_inline_sql,
)


@pytest.mark.parametrize(
    "sql",
    [
        "SELECT 1",
        "SELECT %NOLOCK TOP 100 r.ID, tr.\"Method\" FROM SQLUser.tResults r",
        "WITH cte AS (SELECT ID FROM SQLUser.tOrders) SELECT * FROM cte",
        "SELECT 'DELETE FROM tResults; DROP TABLE tOrders' AS safe_literal, '-- UPDATE' AS txt FROM SQLUser.tTests",
        "/* read only check */ SELECT /* inline */ r.ID FROM SQLUser.tResults r -- trailing comment",
        "SELECT 'it''s UPDATE safe' FROM SQLUser.tResults",
        "EXPLAIN SELECT %NOLOCK r.ID FROM SQLUser.tResults r",
        "EXPLAIN ALT SELECT r.ID FROM SQLUser.tResults r",
        "EXPLAIN WITH c AS (SELECT 1) SELECT * FROM c",
    ],
)
def test_assert_readonly_sql_allows_safe_selects(sql: str) -> None:
    assert_readonly_sql(sql)


@pytest.mark.parametrize(
    "sql",
    [
        "",
        "   -- just a comment",
        "INSERT INTO tResults VALUES (1)",
        "UPDATE SQLUser.tResults SET ValStatus = '0'",
        "DELETE FROM SQLUser.tResults WHERE ID = 1",
        "DROP TABLE SQLUser.tResults",
        "ALTER TABLE SQLUser.tResults ADD x INT",
        "CREATE TABLE evil (id INT)",
        "TRUNCATE TABLE SQLUser.tResults",
        "MERGE INTO SQLUser.tResults USING ...",
        "EXEC sp_who2",
        "CALL my_proc()",
        "SELECT 1; DELETE FROM SQLUser.tResults",
        "SELECT * INTO temp_tbl FROM SQLUser.tResults",
        "/* trick */ DELETE FROM SQLUser.tResults",
        "WITH d AS (SELECT 1) DELETE FROM SQLUser.tResults",
        "LOCK TABLE SQLUser.tResults IN EXCLUSIVE MODE",
        "SET TRANSACTION READ WRITE",
        "EXPLAIN",
        "EXPLAIN ALT",
        "EXPLAIN DELETE FROM SQLUser.tResults",
        "EXPLAIN STAT SELECT 1 FROM SQLUser.tResults",
        "EXPLAIN ALT STAT SELECT 1 FROM SQLUser.tResults",
    ],
)
def test_assert_readonly_sql_rejects_mutations_and_multi_statements(sql: str) -> None:
    with pytest.raises(ReadOnlyViolationError):
        assert_readonly_sql(sql)


class _FakeCursor:
    def __init__(self, rows, raise_on_execute: Exception | None = None) -> None:
        self._rows = rows
        self._raise_on_execute = raise_on_execute
        self.executed: list[tuple[str, tuple[object, ...]]] = []
        self.closed = False

    def execute(self, sql: str, params=()) -> None:
        if self._raise_on_execute is not None:
            raise self._raise_on_execute
        self.executed.append((sql, tuple(params)))

    def fetchall(self):
        return self._rows

    def close(self) -> None:
        self.closed = True


class _FakeConnection:
    def __init__(self, cursor: _FakeCursor, *, fail_set_attr: bool = False) -> None:
        self._cursor = cursor
        self._fail_set_attr = fail_set_attr
        self.timeout = 0
        self.attrs: list[tuple[int, int]] = []
        self.closed = False

    def set_attr(self, attr_id: int, value: int) -> None:
        if self._fail_set_attr:
            raise RuntimeError("unsupported attr")
        self.attrs.append((attr_id, value))

    def cursor(self) -> _FakeCursor:
        return self._cursor

    def close(self) -> None:
        self.closed = True


def test_client_enforces_readonly_connection_attributes_and_blocks_writes() -> None:
    connect_calls: list[dict[str, object]] = []
    cursor = _FakeCursor(rows=[(1,)])
    fake_conn = _FakeConnection(cursor)

    def _connect(conn_str: str, **kwargs):
        connect_calls.append({"conn_str": conn_str, **kwargs})
        return fake_conn

    client = InfinityReadOnlyClient(
        "DSN=infinity;UID=_SYSTEM;PWD=secret",
        connect_timeout_sec=7,
        query_timeout_sec=19,
        connect_fn=_connect,
    )

    assert not hasattr(client, "execute_write")
    assert not hasattr(client, "commit")

    assert client.ping() is True
    assert client.is_connected is True
    assert connect_calls == [
        {
            "conn_str": "DSN=infinity;UID=_SYSTEM;PWD=secret",
            "autocommit": True,
            "readonly": True,
            "timeout": 7,
        }
    ]
    assert fake_conn.timeout == 19
    assert (101, 1) in fake_conn.attrs  # SQL_ATTR_ACCESS_MODE = SQL_MODE_READ_ONLY
    assert (108, 1) in fake_conn.attrs  # SQL_ATTR_TXN_ISOLATION = SQL_TXN_READ_UNCOMMITTED
    assert cursor.closed is True

    with pytest.raises(ReadOnlyViolationError):
        client.fetch_all("DELETE FROM SQLUser.tResults")

    client.close()
    assert fake_conn.closed is True
    assert client.is_connected is False


def test_client_tolerates_set_attr_failure_and_closes_on_query_error() -> None:
    cursor = _FakeCursor(rows=[], raise_on_execute=RuntimeError("ODBC link lost"))
    fake_conn = _FakeConnection(cursor, fail_set_attr=True)
    client = InfinityReadOnlyClient(
        "DSN=infinity",
        connect_fn=lambda *a, **kw: fake_conn,
    )

    with pytest.raises(RuntimeError, match="ODBC link lost"):
        client.fetch_all("SELECT 1")

    assert fake_conn.closed is True
    assert client.is_connected is False


def test_render_readonly_inline_sql_escapes_and_validates() -> None:
    rendered = render_readonly_inline_sql(
        "SELECT '?' AS q, Name FROM SQLUser.tOrders WHERE Doctor = ? AND Report = ? AND Extra = ?",
        ("dr. O'Brien; DROP TABLE x", 10, None),
    )
    assert "'?'" in rendered
    assert "'dr. O''Brien; DROP TABLE x'" in rendered
    assert "Report = 10" in rendered
    assert "Extra = NULL" in rendered
    assert "?" not in rendered.replace("'?'", "")

    with pytest.raises(ValueError, match="NUL byte"):
        render_readonly_inline_sql("SELECT * FROM t WHERE id = ?", ("bad\x00str",))

    with pytest.raises(ValueError, match="Too many SQL parameters"):
        render_readonly_inline_sql("SELECT 1", ("extra",))

    with pytest.raises(ReadOnlyViolationError):
        render_readonly_inline_sql("DELETE FROM t WHERE id = ?", ("1",))


class _BindModeCursor:
    def __init__(self, state: dict) -> None:
        self._state = state
        self._has_inputsizes = False
        self._rows: list[tuple[object, ...]] = []

    def setinputsizes(self, sizes) -> None:
        self._has_inputsizes = True
        self._state["inputsizes"].append(list(sizes))

    def execute(self, sql: str, params=()) -> None:
        self._state["calls"].append((sql, tuple(params), self._has_inputsizes))
        if params:
            if self._has_inputsizes and self._state.get("fail_varchar"):
                raise RuntimeError(
                    "('HY004', '[HY004] [Microsoft][ODBC Driver Manager] SQL data type out of range (0) (SQLBindParameter)')"
                )
            if not self._has_inputsizes and self._state.get("fail_native"):
                if any(isinstance(p, str) for p in params):
                    raise RuntimeError(
                        "('HY004', '[HY004] [Microsoft][ODBC Driver Manager] SQL data type out of range (0) (SQLBindParameter)')"
                    )
        self._rows = [(sql, len(params))]

    def fetchall(self):
        return self._rows

    def close(self) -> None:
        pass


class _BindModeConn:
    def __init__(self, state: dict) -> None:
        self._state = state
        self.timeout = 0

    def cursor(self) -> _BindModeCursor:
        return _BindModeCursor(self._state)

    def close(self) -> None:
        self._state["closed"] = True


def test_client_auto_falls_back_to_varchar_and_inline_on_hy004() -> None:
    # Case 1: int-only passes native, then str hits HY004 -> recovers via SQL_VARCHAR and latches "varchar"
    state_varchar = {"fail_native": True, "fail_varchar": False, "calls": [], "inputsizes": []}
    client_varchar = InfinityReadOnlyClient(
        "DSN=infinity",
        param_mode="auto",
        connect_fn=lambda *a, **kw: _BindModeConn(state_varchar),
    )
    assert client_varchar.fetch_all("SELECT * FROM t WHERE r = ?", (10,)) == [
        ("SELECT * FROM t WHERE r = ?", 1)
    ]
    assert client_varchar.resolved_param_mode == "auto"

    res1 = client_varchar.fetch_all("SELECT * FROM t WHERE s LIKE ?", ("31%",))
    assert res1 == [("SELECT * FROM t WHERE s LIKE ?", 1)]
    assert client_varchar.resolved_param_mode == "varchar"
    assert state_varchar["inputsizes"][0][0][0] == 12  # pyodbc.SQL_VARCHAR

    # Subsequent query uses "varchar" directly (only 1 execute call)
    calls_before = len(state_varchar["calls"])
    client_varchar.fetch_all("SELECT * FROM t WHERE s LIKE ?", ("32%",))
    assert len(state_varchar["calls"]) == calls_before + 1
    assert state_varchar["calls"][-1][2] is True

    # Case 2: both native and varchar hit HY004 -> recovers via read-only inline literal and latches "inline"
    state_inline = {"fail_native": True, "fail_varchar": True, "calls": [], "inputsizes": []}
    client_inline = InfinityReadOnlyClient(
        "DSN=infinity",
        param_mode="auto",
        connect_fn=lambda *a, **kw: _BindModeConn(state_inline),
    )
    res2 = client_inline.fetch_all("SELECT * FROM t WHERE s LIKE ?", ("31%",))
    assert res2 == [("SELECT * FROM t WHERE s LIKE '31%'", 0)]
    assert client_inline.resolved_param_mode == "inline"

    calls_before_inline = len(state_inline["calls"])
    res3 = client_inline.fetch_all("SELECT * FROM t WHERE s = ?", ("O'Brien",))
    assert res3 == [("SELECT * FROM t WHERE s = 'O''Brien'", 0)]
    assert len(state_inline["calls"]) == calls_before_inline + 1
