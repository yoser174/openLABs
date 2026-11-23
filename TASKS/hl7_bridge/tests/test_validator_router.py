"""Tests for ValidatorRouter TTL caching, pool routing, least-assigned balancing, and rollback."""

from __future__ import annotations

from datetime import date

from hl7_bridge.domain.models import ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter


class _CountingStore:
    def __init__(self) -> None:
        self.schedule_calls = 0
        self.count_calls = 0
        self.schedules: dict[str, list[ValidatorDoctor]] = {"jaga": [], "dpjp": []}
        self.counts: dict[str, int] = {}

    def get_scheduled_validators(self, tanggal: date, pool_type: str) -> list[ValidatorDoctor]:
        self.schedule_calls += 1
        return list(self.schedules[pool_type])

    def get_validator_counts(self, tanggal: date) -> dict[str, int]:
        self.count_calls += 1
        return dict(self.counts)


def test_zero_and_single_doctor_shortcuts():
    store = _CountingStore()
    router = ValidatorRouter(store, ttl_sec=300)
    today = date(2026, 11, 18)

    doc, should_inc = router.select_validator("INDUKIRJ", today=today)
    assert doc.dokter_id == "-"
    assert should_inc is False

    only_doc = ValidatorDoctor("ATD", "dr. A", "SIP1", "K1")
    store.schedules["dpjp"] = [only_doc]
    router.invalidate()
    doc, should_inc = router.select_validator("INDUKIRJ", today=today)
    assert doc == only_doc
    assert should_inc is False


def test_least_assigned_balancing_pool_routing_and_ttl_cache():
    store = _CountingStore()
    doc_a = ValidatorDoctor("ATD", "dr. A", "SIP1", "K1")
    doc_b = ValidatorDoctor("EWT", "dr. B", "SIP2", "K2")
    doc_j = ValidatorDoctor("LID", "dr. Jaga", "SIP3", "K3")
    store.schedules["dpjp"] = [doc_a, doc_b]
    store.schedules["jaga"] = [doc_j]
    store.counts = {"ATD": 2, "EWT": 1}

    now = [100.0]
    router = ValidatorRouter(store, ttl_sec=300, clock=lambda: now[0])
    today = date(2026, 11, 18)

    # First DPJP pick -> EWT (count 1 < 2) -> EWT becomes 2
    d1, inc1 = router.select_validator("INDUKIRJ", today=today)
    assert d1.dokter_id == "EWT"
    assert inc1 is True

    # Second DPJP pick -> tie (ATD=2, EWT=2), alphabetical tie-break -> ATD -> ATD becomes 3
    d2, inc2 = router.select_validator("MCU", today=today)
    assert d2.dokter_id == "ATD"
    assert inc2 is True

    # Third DPJP pick -> EWT (2 < 3)
    d3, inc3 = router.select_validator("INDUKIRNA", today=today)
    assert d3.dokter_id == "EWT"
    assert inc3 is True

    # Rollback EWT back to 2 -> next pick should pick EWT again
    router.rollback_in_memory_increment(today, "EWT")
    d4, _ = router.select_validator("INDUKIRJ", today=today)
    assert d4.dokter_id == "EWT"

    # Non-mutating dry-run pick
    d5, inc5 = router.select_validator("INDUKIRJ", today=today, mutate=False)
    assert d5.dokter_id == "ATD"
    assert inc5 is False

    # Jaga routing for LAB24JAM / IGH (single scheduled doctor -> no DB counter increment)
    dj, incj = router.select_validator("LAB24JAM", today=today)
    assert dj.dokter_id == "LID"
    assert incj is False

    # Within TTL: dpjp schedule fetched once, jaga schedule fetched once, counts fetched once
    assert store.schedule_calls == 2
    assert store.count_calls == 1

    # Advance past TTL -> refreshes on next call
    now[0] = 500.0
    router.select_validator("INDUKIRJ", today=today)
    assert store.schedule_calls == 3
    assert store.count_calls == 2
