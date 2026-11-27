"""Unit tests for period parsing and expansion."""

from __future__ import annotations

from datetime import date

import pytest

from infinity_test_recap.periods import (
    PeriodError,
    auto_periods,
    expand_period_range,
    parse_period,
    period_of,
    previous_period,
    split_date_range,
)


def test_parse_period_bounds() -> None:
    assert parse_period("202611") == (date(2026, 11, 1), date(2026, 12, 1))


def test_parse_period_december_wraps_to_next_year() -> None:
    assert parse_period("202612") == (date(2026, 12, 1), date(2027, 1, 1))


@pytest.mark.parametrize("bad", ["2026-11", "20261", "202613", "202600", "abc", ""])
def test_parse_period_rejects_invalid(bad: str) -> None:
    with pytest.raises(PeriodError):
        parse_period(bad)


def test_period_of_and_previous_period() -> None:
    assert period_of(date(2026, 1, 31)) == "202601"
    assert previous_period("202601") == "202512"
    assert previous_period("202611") == "202610"


def test_auto_periods_oldest_first() -> None:
    assert auto_periods(2, today=date(2026, 1, 15)) == ["202512", "202601"]
    assert auto_periods(3, today=date(2026, 11, 26)) == ["202609", "202610", "202611"]


def test_expand_period_range_inclusive_across_year() -> None:
    assert expand_period_range("202511", "202602") == [
        "202511",
        "202512",
        "202601",
        "202602",
    ]


def test_expand_period_range_rejects_reversed_and_too_long() -> None:
    with pytest.raises(PeriodError):
        expand_period_range("202602", "202601")
    with pytest.raises(PeriodError):
        expand_period_range("202001", "202601", max_periods=12)


def test_split_date_range_chunks_month_contiguously() -> None:
    windows = split_date_range(date(2026, 11, 1), date(2026, 12, 1), 7)
    assert windows == [
        (date(2026, 11, 1), date(2026, 11, 8)),
        (date(2026, 11, 8), date(2026, 11, 15)),
        (date(2026, 11, 15), date(2026, 11, 22)),
        (date(2026, 11, 22), date(2026, 11, 29)),
        (date(2026, 11, 29), date(2026, 12, 1)),
    ]


def test_split_date_range_single_chunk_and_validation() -> None:
    assert split_date_range(date(2026, 11, 1), date(2026, 12, 1), 31) == [
        (date(2026, 11, 1), date(2026, 12, 1)),
    ]
    assert len(split_date_range(date(2026, 11, 1), date(2026, 12, 1), 1)) == 30
    assert split_date_range(date(2026, 11, 1), date(2026, 11, 1), 7) == []
    with pytest.raises(PeriodError):
        split_date_range(date(2026, 11, 1), date(2026, 12, 1), 0)
    with pytest.raises(PeriodError):
        split_date_range(date(2026, 12, 1), date(2026, 11, 1), 7)
