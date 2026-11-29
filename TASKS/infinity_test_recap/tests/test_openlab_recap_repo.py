"""Unit tests for recap row dedupe/chunk helpers and schema guard."""

from __future__ import annotations

import pytest

from infinity_test_recap.db.openlab_recap_repo import (
    OpenLabRecapRepo,
    chunked,
    dedupe_rows,
)
from infinity_test_recap.models import RecapRow


def _row(
    order_test: str,
    jum: int,
    inst: str = "572||1",
    work_unit: str = "Instr.: 6 N. Serie.: MU1#c502#1#1",
) -> RecapRow:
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
        work_unit=work_unit,
    )


def test_dedupe_keeps_last_row_per_order_test_instrument_and_work_unit() -> None:
    deduped = dedupe_rows(
        [
            _row("OT-1", 1, "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1"),
            _row("OT-1", 2, "572||2", "Instr.: 7 N. Serie.: MU2#c702#1#1"),
            _row("OT-1", 3, "572||1", "Instr.: 7 N. Serie.: MU2#c702#1#1"),
            _row("OT-1", 5, "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1"),
        ]
    )
    by_key = {(r.r_order_tests, r.instrument_id, r.work_unit): r.jum for r in deduped}
    assert by_key == {
        ("OT-1", "572||1", "Instr.: 6 N. Serie.: MU1#c502#1#1"): 5,
        ("OT-1", "572||2", "Instr.: 7 N. Serie.: MU2#c702#1#1"): 2,
        ("OT-1", "572||1", "Instr.: 7 N. Serie.: MU2#c702#1#1"): 3,
    }


def test_chunked_splits_without_loss() -> None:
    rows = [_row(f"OT-{i}", 1) for i in range(25)]
    chunks = chunked(rows, 10)
    assert [len(c) for c in chunks] == [10, 10, 5]
    assert sum(len(c) for c in chunks) == 25


def test_invalid_schema_rejected() -> None:
    with pytest.raises(ValueError):
        OpenLabRecapRepo(object(), schema="lis; drop table t")  # type: ignore[arg-type]


def test_upsert_period_skips_when_locked_unless_forced(monkeypatch) -> None:
    repo = OpenLabRecapRepo(object(), schema="lis")  # type: ignore[arg-type]

    class _FakeBegin:
        def __enter__(self):
            return object()

        def __exit__(self, *args):
            return False

    class _FakeEngine:
        def begin(self):
            return _FakeBegin()

    repo._engine = _FakeEngine()  # type: ignore[assignment]
    monkeypatch.setattr(repo, "_is_period_locked", lambda conn, p: True)

    assert repo.upsert_period("202611", [_row("OT-1", 2)]) == (0, 0, 0)


def test_dedupe_preserves_unregistered_fields_and_merge_uses_cte_one() -> None:
    row = RecapRow(
        periode="202611",
        ext_sample_id=None,
        r_orders="900",
        r_order_tests="OT-UNREG",
        r_tests="260101",
        test_name="pH",
        external_code=None,
        jum=1,
        instrument_id="800||7",
        instrument_name="Nova B",
        work_unit="",
        has_patient=False,
        host_id="",
        order_origin="",
        register_user="CSUSER",
        rack_info="0004:1",
    )
    deduped = dedupe_rows([row])
    assert len(deduped) == 1
    assert deduped[0].has_patient is False
    assert deduped[0].register_user == "CSUSER"
    assert deduped[0].rack_info == "0004:1"

    executed_sql: list[str] = []

    class _FakeResult:
        rowcount = 0

        def one(self):
            return (12, 3)

    class _FakeConn:
        def execute(self, stmt, params=None):
            executed_sql.append(str(stmt))
            return _FakeResult()

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

    class _FakeEngine:
        def begin(self):
            return _FakeConn()

    repo = OpenLabRecapRepo(_FakeEngine(), schema="lis")  # type: ignore[arg-type]
    repo._is_period_locked = lambda conn, p: False  # type: ignore[method-assign]
    assert repo.upsert_period("202611", [row]) == (12, 3, 0)
    joined = "\n".join(executed_sql)
    assert "CREATE INDEX ix_tmp_inf_recap_pk" in joined
    assert "ANALYZE tmp_inf_recap" in joined
    assert "WITH upserted AS" in joined
