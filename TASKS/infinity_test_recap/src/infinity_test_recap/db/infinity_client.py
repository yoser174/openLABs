"""Strictly READ-ONLY ODBC client for Roche Cobas Infinity (InterSystems Cache/IRIS)."""

from __future__ import annotations

import math
import re
from collections.abc import Callable, Sequence
from datetime import date, datetime
from typing import Any, Literal

import pyodbc
import structlog

ParamMode = Literal["auto", "odbc", "varchar", "inline"]

_SQL_ATTR_ACCESS_MODE = 101
_SQL_MODE_READ_ONLY = 1
_SQL_ATTR_TXN_ISOLATION = 108
_SQL_TXN_READ_UNCOMMITTED = 1

_TOKEN_RE = re.compile(r"%?[A-Za-z_][A-Za-z0-9_]*")

_ALLOWED_START_TOKENS = frozenset({"SELECT", "WITH"})
_FORBIDDEN_KEYWORDS = frozenset(
    {
        "INSERT",
        "UPDATE",
        "DELETE",
        "MERGE",
        "UPSERT",
        "REPLACE",
        "DROP",
        "ALTER",
        "CREATE",
        "TRUNCATE",
        "GRANT",
        "REVOKE",
        "CALL",
        "EXEC",
        "EXECUTE",
        "INTO",
        "LOCK",
        "SET",
        "COMMIT",
        "ROLLBACK",
        "SAVEPOINT",
        "DO",
        "COPY",
        "LOAD",
        "IMPORT",
        "PURGE",
        "TUNE",
        "BUILD",
    }
)


class ReadOnlyViolationError(ValueError):
    """Raised when any non-SELECT or mutating SQL statement is passed to Infinity client."""


class _UnsupportedSetInputSizesError(RuntimeError):
    """Internal signal when a cursor object lacks ``setinputsizes``."""


def _is_bind_param_error(exc: Exception) -> bool:
    msg = str(exc)
    return (
        "HY004" in msg
        or "SQLBindParameter" in msg
        or "SQL data type out of range" in msg
    )


def _format_inline_literal(val: object) -> str:
    if val is None:
        return "NULL"
    if isinstance(val, bool):
        return "1" if val else "0"
    if isinstance(val, int):
        return str(val)
    if isinstance(val, float):
        if not math.isfinite(val):
            raise ValueError(f"Non-finite float parameter is not permitted: {val!r}")
        return repr(val)
    if isinstance(val, datetime):
        if val.microsecond:
            ts_str = val.strftime("%Y-%m-%d %H:%M:%S.%f").rstrip("0").rstrip(".")
        else:
            ts_str = val.strftime("%Y-%m-%d %H:%M:%S")
        return f"'{ts_str}'"
    if isinstance(val, date):
        return f"'{val.strftime('%Y-%m-%d')}'"
    text_val = str(val)
    if "\x00" in text_val:
        raise ValueError("NUL byte in SQL parameter is not permitted.")
    return "'" + text_val.replace("'", "''") + "'"


def render_readonly_inline_sql(sql: str, params: Sequence[object]) -> str:
    """Safely render ``?`` parameters as SQL literals and re-verify read-only guard."""
    assert_readonly_sql(sql)
    out: list[str] = []
    n = len(sql)
    i = 0
    param_idx = 0

    while i < n:
        ch = sql[i]
        nxt = sql[i + 1] if i + 1 < n else ""

        if ch == "-" and nxt == "-":
            start = i
            i += 2
            while i < n and sql[i] not in ("\r", "\n"):
                i += 1
            out.append(sql[start:i])
            continue

        if ch == "/" and nxt == "*":
            start = i
            i += 2
            while i + 1 < n and not (sql[i] == "*" and sql[i + 1] == "/"):
                i += 1
            i += 2
            out.append(sql[start:i])
            continue

        if ch == "'":
            start = i
            i += 1
            while i < n:
                if sql[i] == "'":
                    if i + 1 < n and sql[i + 1] == "'":
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(sql[start:i])
            continue

        if ch == "?":
            if param_idx >= len(params):
                raise ValueError(
                    f"Too few SQL parameters provided (expected more than {len(params)})."
                )
            out.append(_format_inline_literal(params[param_idx]))
            param_idx += 1
            i += 1
            continue

        out.append(ch)
        i += 1

    if param_idx != len(params):
        raise ValueError(
            f"Too many SQL parameters provided: used {param_idx}, received {len(params)}."
        )

    rendered = "".join(out)
    assert_readonly_sql(rendered)
    return rendered


def _build_ansi_inputsizes(params: Sequence[object]) -> list[tuple[int, int, int] | None]:
    sizes: list[tuple[int, int, int] | None] = []
    for p in params:
        if isinstance(p, str):
            sizes.append((pyodbc.SQL_VARCHAR, max(len(p), 1), 0))
        elif isinstance(p, int) and not isinstance(p, bool):
            if -2_147_483_648 <= p <= 2_147_483_647:
                sizes.append((pyodbc.SQL_INTEGER, 0, 0))
            else:
                sizes.append((pyodbc.SQL_VARCHAR, len(str(p)), 0))
        else:
            sizes.append(None)
    return sizes


def _strip_comments_and_literals(sql: str) -> str:
    """Strip SQL comments and single-quoted string literals while keeping token boundaries."""
    out: list[str] = []
    n = len(sql)
    i = 0
    while i < n:
        ch = sql[i]
        nxt = sql[i + 1] if i + 1 < n else ""

        # Line comment: -- ... \n
        if ch == "-" and nxt == "-":
            out.append(" ")
            i += 2
            while i < n and sql[i] not in ("\r", "\n"):
                i += 1
            continue

        # Block comment: /* ... */
        if ch == "/" and nxt == "*":
            out.append(" ")
            i += 2
            while i + 1 < n and not (sql[i] == "*" and sql[i + 1] == "/"):
                i += 1
            i += 2
            continue

        # Single-quoted literal: '...' with '' escaping
        if ch == "'":
            out.append(" ")
            i += 1
            while i < n:
                if sql[i] == "'":
                    if i + 1 < n and sql[i + 1] == "'":
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def assert_readonly_sql(sql: str) -> None:
    """Validate that ``sql`` is a single read-only ``SELECT``/``WITH`` query."""
    if not sql or not sql.strip():
        raise ReadOnlyViolationError("Empty SQL statement is not permitted.")

    stripped = _strip_comments_and_literals(sql).strip()
    if not stripped:
        raise ReadOnlyViolationError("SQL contains no executable tokens.")

    if ";" in stripped:
        raise ReadOnlyViolationError("Multiple SQL statements (';') are forbidden on Infinity.")

    tokens = [tok.upper() for tok in _TOKEN_RE.findall(stripped)]
    if not tokens:
        raise ReadOnlyViolationError("SQL contains no recognizable keywords.")

    if tokens[0] == "EXPLAIN":
        inner_idx = 2 if len(tokens) >= 2 and tokens[1] == "ALT" else 1
        if inner_idx >= len(tokens) or tokens[inner_idx] not in _ALLOWED_START_TOKENS:
            raise ReadOnlyViolationError(
                "EXPLAIN is only permitted for read-only SELECT/WITH statements (without STAT)."
            )
    elif tokens[0] not in _ALLOWED_START_TOKENS:
        raise ReadOnlyViolationError(
            f"Only SELECT/WITH statements are allowed on Infinity (got {tokens[0]!r})."
        )

    for tok in tokens:
        if tok in _FORBIDDEN_KEYWORDS:
            raise ReadOnlyViolationError(
                f"Forbidden SQL keyword {tok!r} detected in Infinity read-only client."
            )


class InfinityReadOnlyClient:
    """Persistent, strictly read-only ODBC wrapper for Cobas Infinity.

    Exposes only read methods (``fetch_all``, ``ping``, ``close``). Write/commit APIs
    are intentionally absent and every SQL string is gated by :func:`assert_readonly_sql`.
    """

    def __init__(
        self,
        connection_string: str,
        *,
        connect_timeout_sec: int = 10,
        query_timeout_sec: int = 30,
        param_mode: ParamMode = "auto",
        connect_fn: Callable[..., Any] | None = None,
    ) -> None:
        self._connection_string = connection_string
        self._connect_timeout_sec = int(connect_timeout_sec)
        self._query_timeout_sec = int(query_timeout_sec)
        self._param_mode: ParamMode = param_mode
        self._resolved_param_mode: ParamMode = param_mode
        self._connect_fn = connect_fn or pyodbc.connect
        self._conn: Any = None
        self._log = structlog.get_logger("infinity_client")

    @property
    def resolved_param_mode(self) -> ParamMode:
        return self._resolved_param_mode

    @property
    def is_connected(self) -> bool:
        return self._conn is not None

    def _ensure_connection(self) -> Any:
        if self._conn is not None:
            return self._conn

        conn = self._connect_fn(
            self._connection_string,
            autocommit=True,
            readonly=True,
            timeout=self._connect_timeout_sec,
        )
        try:
            conn.timeout = self._query_timeout_sec
        except Exception as exc:
            self._log.debug("ODBC driver did not accept query timeout", error=str(exc))

        for attr_id, attr_val, label in (
            (_SQL_ATTR_ACCESS_MODE, _SQL_MODE_READ_ONLY, "SQL_ATTR_ACCESS_MODE"),
            (_SQL_ATTR_TXN_ISOLATION, _SQL_TXN_READ_UNCOMMITTED, "SQL_ATTR_TXN_ISOLATION"),
        ):
            set_attr = getattr(conn, "set_attr", None)
            if callable(set_attr):
                try:
                    set_attr(attr_id, attr_val)
                except Exception as exc:
                    self._log.debug(
                        "ODBC driver ignored read-only attribute",
                        attr=label,
                        error=str(exc),
                    )

        self._conn = conn
        return conn

    def _execute_with_mode_and_columns(
        self,
        conn: Any,
        mode: ParamMode,
        sql: str,
        params: Sequence[object],
    ) -> tuple[list[str], list[tuple[Any, ...]]]:
        cursor = conn.cursor()
        try:
            if not params:
                cursor.execute(sql)
            elif mode == "inline":
                rendered = render_readonly_inline_sql(sql, params)
                cursor.execute(rendered)
            elif mode == "varchar":
                setinputsizes = getattr(cursor, "setinputsizes", None)
                if not callable(setinputsizes):
                    raise _UnsupportedSetInputSizesError("cursor lacks setinputsizes")
                setinputsizes(_build_ansi_inputsizes(params))
                cursor.execute(sql, tuple(params))
            else:
                cursor.execute(sql, tuple(params))
            columns = [str(col[0]) for col in (getattr(cursor, "description", None) or ())]
            rows = cursor.fetchall()
            return columns, [tuple(r) for r in rows]
        finally:
            try:
                cursor.close()
            except Exception:
                pass

    def fetch_with_columns(
        self, sql: str, params: Sequence[object] = ()
    ) -> tuple[list[str], list[tuple[Any, ...]]]:
        """Execute a strictly read-only ``SELECT`` query and return ``(columns, rows)``."""
        assert_readonly_sql(sql)
        conn = self._ensure_connection()

        if not params or self._resolved_param_mode != "auto":
            try:
                return self._execute_with_mode_and_columns(
                    conn, self._resolved_param_mode, sql, params
                )
            except Exception:
                self.close()
                raise

        try:
            cols, rows = self._execute_with_mode_and_columns(conn, "odbc", sql, params)
            if any(isinstance(p, str) for p in params):
                self._resolved_param_mode = "odbc"
            return cols, rows
        except Exception as exc:
            if not _is_bind_param_error(exc):
                self.close()
                raise

            try:
                cols, rows = self._execute_with_mode_and_columns(conn, "varchar", sql, params)
                self._resolved_param_mode = "varchar"
                self._log.info(
                    "ODBC SQLBindParameter HY004 detected; switched to ANSI SQL_VARCHAR binding"
                )
                return cols, rows
            except Exception as varchar_exc:
                if not (
                    _is_bind_param_error(varchar_exc)
                    or isinstance(varchar_exc, _UnsupportedSetInputSizesError)
                ):
                    self.close()
                    raise

                try:
                    cols, rows = self._execute_with_mode_and_columns(conn, "inline", sql, params)
                    self._resolved_param_mode = "inline"
                    self._log.warning(
                        "ODBC driver rejected SQLBindParameter (HY004); switched to read-only literal parameter binding"
                    )
                    return cols, rows
                except Exception:
                    self.close()
                    raise

    def fetch_all(self, sql: str, params: Sequence[object] = ()) -> list[tuple[Any, ...]]:
        """Execute a strictly read-only ``SELECT`` query and return fetched tuples."""
        _, rows = self.fetch_with_columns(sql, params)
        return rows

    def ping(self) -> bool:
        """Verify read-only Infinity connectivity with ``SELECT 1``."""
        rows = self.fetch_all("SELECT 1")
        return bool(rows)

    def close(self) -> None:
        """Close the persistent ODBC connection if open."""
        conn = self._conn
        self._conn = None
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
