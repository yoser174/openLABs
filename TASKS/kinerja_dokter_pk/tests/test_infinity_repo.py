"""Unit tests for strictly read-only Cobas Infinity doctor validation repo."""

from __future__ import annotations

from datetime import date, datetime, time as dt_time
from typing import Any

import pytest

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.db.infinity_client import (
    InfinityReadOnlyClient,
    ReadOnlyViolationError,
    assert_readonly_sql,
)
from kinerja_dokter_pk.db.infinity_repo import (
    InfinityDoctorValidationRepo,
    InfinityMicroValidationRepo,
    combine_val_datetime,
    parse_ts_datetime,
)


class _FakeInfClient:
    def __init__(self, responses: list[tuple[str, list[tuple[Any, ...]]]]) -> None:
        self._responses = list(responses)
        self.calls: list[tuple[str, tuple[Any, ...]]] = []

    def fetch_all(self, sql: str, params: tuple[Any, ...] = ()) -> list[tuple[Any, ...]]:
        assert_readonly_sql(sql)
        self.calls.append((sql, tuple(params)))
        upper = sql.upper()
        for idx, (needle, rows) in enumerate(self._responses):
            if needle.upper() in upper:
                self._responses.pop(idx)
                return rows
        return []


def test_assert_readonly_sql_rejects_mutations() -> None:
    assert_readonly_sql("SELECT %NOLOCK 1 FROM SQLUser.tResults")
    for bad in (
        "DELETE FROM SQLUser.tResults",
        "INSERT INTO SQLUser.tOrders VALUES (1)",
        "UPDATE SQLUser.tResults SET ValUser='x'",
        "SELECT 1; DROP TABLE tOrders",
    ):
        with pytest.raises(ReadOnlyViolationError):
            assert_readonly_sql(bad)


def test_parse_and_combine_datetimes() -> None:
    assert parse_ts_datetime("20261127161447") == datetime(2026, 11, 27, 16, 14, 47)
    assert parse_ts_datetime("2026-11-27 16:14:47") == datetime(2026, 11, 27, 16, 14, 47)
    assert combine_val_datetime(date(2026, 11, 27), dt_time(8, 30, 5)) == datetime(
        2026, 11, 27, 8, 30, 5
    )
    assert combine_val_datetime(date(2026, 11, 27), "08:30:05") == datetime(
        2026, 11, 27, 8, 30, 5
    )


def test_fetch_delta_compact_ts_and_batch_demographics() -> None:
    client = _FakeInfClient(
        [
            ("TOP 1 TS_TSDateTime", [("20261127160000",)]),
            (
                "FROM SQLUser.tResults r",
                [
                    (
                        101,
                        "9001",
                        "312611270001",
                        "0403000007",
                        date(2026, 11, 27),
                        dt_time(16, 10, 0),
                        "ADMIN",
                        "20261127161447",
                    ),
                    (
                        102,
                        "9001",
                        "312611270001",
                        "0403000007",
                        date(2026, 11, 27),
                        dt_time(16, 14, 47),
                        "ADMIN2",
                        "20261127161447",
                    ),
                ],
            ),
            (
                "FROM SQLUser.tDemographicValues",
                [
                    ("LID", "Dr. Lidya Utami, SpPK(K)"),
                    ("MRF", "Dr. Ma'ruf, SpPK"),
                ],
            ),
            (
                "FROM SQLUser.tOrderDemographics",
                [
                    ("9001", "115", "MRF", None),
                    ("9001", "123", None, "ORD-9001"),
                    ("9001", "124", None, "VIS-9001"),
                ],
            ),
        ]
    )
    settings = Settings(_env_file=None, infinity_ts_format="auto", index_lookback_days=14)
    repo = InfinityDoctorValidationRepo(client, settings)  # type: ignore[arg-type]

    rows = repo.fetch_delta(
        datetime(2026, 11, 27, 16, 14, 47),
        watermark_id=101,
        limit=500,
        today=date(2026, 11, 29),
    )
    assert len(rows) == 1
    assert rows[0].result_id == 102
    assert rows[0].ts_datetime == datetime(2026, 11, 27, 16, 14, 47)

    delta_sql, delta_params = client.calls[1]
    assert "%NOLOCK" in delta_sql
    assert "r.RegisterDate >= ?" in delta_sql
    assert "ORDER BY r.TS_TSDateTime ASC, r.ID ASC" in delta_sql
    assert "(SELECT" not in delta_sql  # Zero correlated subqueries
    assert delta_params == ("2026-11-13", "20261127161447")

    docs = repo.get_doctor_names()
    assert docs["MRF"] == "Dr. Ma'ruf, SpPK"

    demos = repo.fetch_order_demographics(["9001", "9002"])
    assert demos["9001"].doctor_code == "MRF"
    assert demos["9001"].present_demo_ids == frozenset({"123", "124"})
    assert demos["9002"].doctor_code is None


def test_infinity_client_pymysql_not_imported_and_inline_fallback() -> None:
    assert "mysql" not in Settings.model_fields
    rendered_calls: list[str] = []

    class _Cur:
        def execute(self, sql: str, params: tuple[Any, ...] | None = None) -> None:
            if params is not None:
                raise RuntimeError("HY004 SQLBindParameter rejected")
            rendered_calls.append(sql)

        def fetchall(self) -> list[tuple[Any, ...]]:
            return [(1,)]

        def close(self) -> None:
            return None

    class _Conn:
        def set_attr(self, attr_id: int, val: int) -> None:
            return None

        def cursor(self) -> _Cur:
            return _Cur()

        def close(self) -> None:
            return None

    client = InfinityReadOnlyClient(
        "DSN=infinity",
        connector=lambda *args, **kwargs: _Conn(),
    )
    assert client.fetch_all("SELECT 1 FROM SQLUser.tOrders WHERE ExtSampleID = ?", ("3126'1",)) == [(1,)]
    assert "'3126''1'" in rendered_calls[0]


def test_fetch_delta_bounded_window_ytd_backfill_skips_quiet_weeks_and_respects_until() -> None:
    # Simulate sequential queries: 1st slice (Jan 1..8) is empty, 2nd slice (Jan 9..15) has 1 row.
    seen_calls: list[tuple[str, tuple[Any, ...]]] = []

    class _SeqClient:
        def __init__(self) -> None:
            self._delta_idx = 0

        def fetch_all(self, sql: str, params: tuple[Any, ...] = ()) -> list[tuple[Any, ...]]:
            seen_calls.append((sql, tuple(params)))
            if "TOP 1 TS_TSDateTime" in sql:
                return [("20260110090000",)]
            self._delta_idx += 1
            if self._delta_idx == 1:
                return []  # quiet first slice 2026-01-01..2026-01-08
            return [
                (
                    201,
                    "9100",
                    "312601100001",
                    "0403000007",
                    date(2026, 1, 10),
                    dt_time(9, 0, 0),
                    "ADMIN",
                    "20260110090000",
                )
            ]

    settings = Settings(
        _env_file=None,
        index_lookback_days=7,
        index_window_days=7,
    )
    repo = InfinityDoctorValidationRepo(_SeqClient(), settings)  # type: ignore[arg-type]

    rows = repo.fetch_delta(
        datetime(2026, 1, 1, 0, 0, 0),
        watermark_id=0,
        limit=500,
        until_ts=datetime(2026, 1, 20, 23, 59, 59),
    )

    assert len(rows) == 1
    assert rows[0].result_id == 201
    assert repo.last_fetch_hit_limit is True  # Still bounded before until_ts (Jan 20)

    # First delta slice: RegisterDate >= 2025-12-25 AND RegisterDate <= 2026-01-08
    sql1, p1 = seen_calls[1]
    assert "r.RegisterDate >= ?" in sql1
    assert "r.RegisterDate <= ?" in sql1
    assert "r.TS_TSDateTime >= ?" in sql1
    assert "r.TS_TSDateTime <= ?" in sql1
    assert p1 == ("2025-12-25", "2026-01-08", "20260101000000", "20260108235959")

    # Second delta slice: RegisterDate >= 2026-01-02 AND RegisterDate <= 2026-01-15
    sql2, p2 = seen_calls[2]
    assert p2 == ("2026-01-02", "2026-01-15", "20260109000000", "20260115235959")


def test_micro_repo_targets_tmic_order_tests_ts_via_id1_and_skips_register_bounds() -> None:
    client = _FakeInfClient(
        [
            ("TOP 1 TS_TSDateTime", [("20261127160000",)]),
            (
                "FROM SQLUser.tmicOrderTestsTS r",
                [
                    (
                        301,
                        "9200",
                        "312611270009",
                        "0501000001",
                        date(2026, 11, 27),
                        dt_time(16, 30, 0),
                        "MKUSER",
                        "20261127163000",
                    )
                ],
            ),
        ]
    )
    settings = Settings(_env_file=None, infinity_ts_format="auto", index_window_days=7)
    repo = InfinityMicroValidationRepo(client, settings)  # type: ignore[arg-type]

    sql = repo.build_delta_query(
        limit=25,
        register_floor=date(2026, 11, 1),
        extra_clauses=["r.TS_TSDateTime >= ?"],
        order_by="r.TS_TSDateTime ASC, r.ID ASC",
    )
    assert "FROM SQLUser.tmicOrderTestsTS r" in sql
    assert "ot.ID1 = r.rOrderTests" in sql
    assert "r.ValDDate, r.ValDHour, r.ValDUser" in sql
    assert "r.RegisterDate" not in sql
    assert "TOP 25" in sql

    rows = repo.fetch_delta(
        datetime(2026, 11, 27, 16, 0, 0),
        0,
        500,
        until_ts=datetime(2026, 11, 28, 23, 59, 59),
    )
    assert len(rows) == 1
    assert rows[0].result_id == 301
    assert rows[0].val_date == datetime(2026, 11, 27, 16, 30, 0)
    assert rows[0].val_user == "MKUSER"

    query_sql, params = client.calls[1]
    assert "FROM SQLUser.tmicOrderTestsTS r" in query_sql
    assert params == ("20261127160000", "20261128235959")
