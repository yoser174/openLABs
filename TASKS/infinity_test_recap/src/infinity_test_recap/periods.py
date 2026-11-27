"""Period (``YYYYMM``) parsing and expansion helpers."""

from __future__ import annotations

import re
from datetime import date, timedelta

_PERIOD_RE = re.compile(r"^(\d{4})(\d{2})$")


class PeriodError(ValueError):
    """Raised when a period string is not a valid ``YYYYMM`` month."""


def parse_period(periode: str) -> tuple[date, date]:
    """Return ``[month_start, next_month_start)`` for a ``YYYYMM`` period."""
    match = _PERIOD_RE.match(periode.strip())
    if match is None:
        raise PeriodError(f"Invalid period {periode!r}; expected YYYYMM (e.g. 202611)")
    year = int(match.group(1))
    month = int(match.group(2))
    if not 1 <= month <= 12:
        raise PeriodError(f"Invalid month in period {periode!r}")
    start = date(year, month, 1)
    end = date(year + 1, 1, 1) if month == 12 else date(year, month + 1, 1)
    return start, end


def period_of(day: date) -> str:
    """Return the ``YYYYMM`` period containing ``day``."""
    return f"{day.year:04d}{day.month:02d}"


def previous_period(periode: str) -> str:
    start, _ = parse_period(periode)
    year, month = start.year, start.month - 1
    if month == 0:
        year, month = year - 1, 12
    return f"{year:04d}{month:02d}"


def auto_periods(count: int, *, today: date | None = None) -> list[str]:
    """Return the last ``count`` periods (oldest first), ending with the current month."""
    current = period_of(today or date.today())
    periods = [current]
    for _ in range(count - 1):
        periods.append(previous_period(periods[-1]))
    return sorted(periods)


def expand_period_range(start: str, end: str, *, max_periods: int = 120) -> list[str]:
    """Return every period from ``start`` to ``end`` inclusive (oldest first)."""
    start_date, _ = parse_period(start)
    end_date, _ = parse_period(end)
    if start_date > end_date:
        raise PeriodError(f"Backfill start {start!r} is after end {end!r}")

    periods: list[str] = []
    year, month = start_date.year, start_date.month
    while (year, month) <= (end_date.year, end_date.month):
        periods.append(f"{year:04d}{month:02d}")
        if len(periods) > max_periods:
            raise PeriodError(f"Refusing to expand more than {max_periods} periods")
        month += 1
        if month == 13:
            year, month = year + 1, 1
    return periods


def split_date_range(start: date, end: date, chunk_days: int) -> list[tuple[date, date]]:
    """Split half-open ``[start, end)`` into contiguous chunks of at most ``chunk_days`` days."""
    if chunk_days < 1:
        raise PeriodError(f"chunk_days must be >= 1 (got {chunk_days})")
    if start > end:
        raise PeriodError(f"Date range start {start.isoformat()} is after end {end.isoformat()}")
    if start == end:
        return []

    windows: list[tuple[date, date]] = []
    step = timedelta(days=chunk_days)
    cur = start
    while cur < end:
        nxt = min(cur + step, end)
        windows.append((cur, nxt))
        cur = nxt
    return windows
