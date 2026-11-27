"""Unit tests for recap row dedupe/chunk helpers and schema guard."""

from __future__ import annotations

import pytest

from infinity_test_recap.db.openlab_recap_repo import (
    OpenLabRecapRepo,
    chunked,
    dedupe_rows,
)
from infinity_test_recap.models import RecapRow


def _row(order_test: str, jum: int, inst: str = "572||1") -> RecapRow:
    return RecapRow(
        periode="202611",
        ext_sample_id="ORD-1",
        r_orders="100",
        r_order_tests=order_test,
        r_tests="260107",
        test_name="Glukosa",
        external_code="GLU",
        jum=jum,
        instrument_id=inst,
        instrument_name="Cobas 1",
    )


def test_dedupe_keeps_last_row_per_order_test_and_instrument() -> None:
    deduped = dedupe_rows(
        [
            _row("OT-1", 1, "572||1"),
            _row("OT-1", 2, "572||2"),
            _row("OT-1", 5, "572||1"),
        ]
    )
    by_key = {(r.r_order_tests, r.instrument_id): r.jum for r in deduped}
    assert by_key == {("OT-1", "572||1"): 5, ("OT-1", "572||2"): 2}


def test_chunked_splits_without_loss() -> None:
    rows = [_row(f"OT-{i}", 1) for i in range(25)]
    chunks = chunked(rows, 10)
    assert [len(c) for c in chunks] == [10, 10, 5]
    assert sum(len(c) for c in chunks) == 25


def test_invalid_schema_rejected() -> None:
    with pytest.raises(ValueError):
        OpenLabRecapRepo(object(), schema="lis; drop table t")  # type: ignore[arg-type]
