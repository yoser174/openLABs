"""Validator doctor distribution with in-memory TTL cache and least-assigned balancing."""

from __future__ import annotations

import threading
import time
from datetime import date
from typing import Callable, Literal, Protocol

from hl7_bridge.domain.models import ValidatorDoctor

PoolType = Literal["jaga", "dpjp"]


class ValidatorScheduleStore(Protocol):
    """Repository interface consumed by :class:`ValidatorRouter`."""

    def get_scheduled_validators(self, tanggal: date, pool_type: PoolType) -> list[ValidatorDoctor]:
        ...

    def get_validator_counts(self, tanggal: date) -> dict[str, int]:
        ...


class ValidatorRouter:
    """Assigns a clinical pathologist (SpPK) for each order using TTL-cached DB schedules."""

    def __init__(
        self,
        store: ValidatorScheduleStore,
        *,
        ttl_sec: int = 300,
        clock: Callable[[], float] | None = None,
    ) -> None:
        self._store = store
        self._ttl_sec = ttl_sec
        self._clock = clock or time.monotonic
        self._lock = threading.Lock()
        self._schedules: dict[tuple[date, PoolType], tuple[float, list[ValidatorDoctor]]] = {}
        self._counts_date: date | None = None
        self._counts_loaded_at: float = 0.0
        self._counts: dict[str, int] = {}

    @staticmethod
    def pool_for_unit(kd_poli: str) -> PoolType:
        """Select ``jaga`` for 24-hour / IGH units (``460``/``458``) and ``dpjp`` otherwise."""
        if kd_poli in ("460", "458"):
            return "jaga"
        return "dpjp"

    def _get_schedule_and_counts(
        self,
        today: date,
        pool_type: PoolType,
    ) -> list[ValidatorDoctor]:
        now = self._clock()
        cache_key = (today, pool_type)
        cached = self._schedules.get(cache_key)
        if cached is None or (now - cached[0]) >= self._ttl_sec:
            doctors = self._store.get_scheduled_validators(today, pool_type)
            self._schedules[cache_key] = (now, doctors)
            # Evict stale dates to keep memory bounded across midnight rollovers.
            stale_keys = [k for k in self._schedules if k[0] != today]
            for stale_key in stale_keys:
                del self._schedules[stale_key]
        else:
            doctors = cached[1]

        if self._counts_date != today or (now - self._counts_loaded_at) >= self._ttl_sec:
            self._counts = dict(self._store.get_validator_counts(today))
            self._counts_date = today
            self._counts_loaded_at = now

        return doctors

    def select_validator(
        self,
        kd_poli: str,
        *,
        today: date | None = None,
        mutate: bool = True,
    ) -> tuple[ValidatorDoctor, bool]:
        """Select a validator for ``kd_poli`` and return ``(doctor, should_increment_db)``."""
        target_date = today or date.today()
        pool_type = self.pool_for_unit(kd_poli)

        with self._lock:
            doctors = self._get_schedule_and_counts(target_date, pool_type)
            if not doctors:
                return ValidatorDoctor.empty(), False
            if len(doctors) == 1:
                return doctors[0], False

            chosen = min(
                doctors,
                key=lambda doc: (self._counts.get(doc.dokter_id, 0), doc.dokter_id),
            )
            if mutate:
                self._counts[chosen.dokter_id] = self._counts.get(chosen.dokter_id, 0) + 1
            return chosen, mutate

    def rollback_in_memory_increment(self, today: date, dokter_id: str) -> None:
        """Revert an in-memory count bump when an MLLP send fails before DB persistence."""
        with self._lock:
            if self._counts_date == today and dokter_id in self._counts:
                self._counts[dokter_id] = max(0, self._counts[dokter_id] - 1)

    def invalidate(self) -> None:
        """Clear cached schedules and counters."""
        with self._lock:
            self._schedules.clear()
            self._counts.clear()
            self._counts_date = None
            self._counts_loaded_at = 0.0
