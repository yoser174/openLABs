"""Typed recap row model."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class RecapRow:
    """One aggregated ``(rOrderTests, instrument_id)`` row for a recap period."""

    periode: str
    ext_sample_id: str | None
    r_orders: str
    r_order_tests: str
    r_tests: str
    test_name: str | None
    external_code: str | None
    jum: int
    instrument_id: str = ""
    instrument_name: str | None = None
