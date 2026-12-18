"""Aggregate recap rows into master rows with manual-name-safe semantics."""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass
from datetime import datetime

from simrs_master_sync.db.simrs_reader import RecapRow, WardUnitRow

# Nama unit lab mengikuti mapping aplikasi (SIMRS hanya menyimpan kode).
UNIT_NAMES: dict[str, str] = {
    "460": "Lab 24 Jam",
    "456": "Lab Induk IRJ",
    "457": "Lab Induk IRNA",
    "458": "Lab Induk IGH",
    "459": "Lab MCU",
    "400143156": "Glukometer (POCT)",
}


@dataclass(frozen=True, slots=True)
class WardMaster:
    """Recap satu ruangan; ``parent_kd_unit`` = unit lab yang menaunginya."""

    kode: str
    nama: str
    parent_kd_unit: str | None
    jml_order: int
    first_seen: datetime | None
    last_seen: datetime | None


@dataclass(frozen=True, slots=True)
class UnitMaster:
    """Recap satu unit lab; ``nm_unit`` None berarti kode belum dipetakan."""

    kode: str
    nm_unit: str | None
    jml_order: int
    first_seen: datetime | None
    last_seen: datetime | None


def _min_dt(a: datetime | None, b: datetime | None) -> datetime | None:
    if a is None:
        return b
    if b is None:
        return a
    return a if a <= b else b


def _max_dt(a: datetime | None, b: datetime | None) -> datetime | None:
    if a is None:
        return b
    if b is None:
        return a
    return a if a >= b else b


def _dominant_parents(pairs: list[WardUnitRow]) -> dict[str, str]:
    """Pick the unit with the most orders for each ward."""
    agg: dict[str, dict[str, int]] = {}
    for pair in pairs:
        per_unit = agg.setdefault(pair.ward_kode.strip(), {})
        unit = pair.unit_kode.strip()
        per_unit[unit] = per_unit.get(unit, 0) + pair.jml_order
    return {
        ward: sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[0][0]
        for ward, counts in agg.items()
    }


def summarize_wards(
    rows: list[RecapRow],
    unit_pairs: list[WardUnitRow] | None = None,
) -> list[WardMaster]:
    """Merge recap rows per ``ward_id``; parent unit = unit with most orders."""
    parents = _dominant_parents(unit_pairs or [])
    agg: dict[str, dict[str, object]] = {}
    names: dict[str, defaultdict[str, int]] = {}

    for row in rows:
        kode = row.kode.strip()
        if not kode:
            continue
        entry = agg.setdefault(
            kode,
            {"jml": 0, "first": None, "last": None},
        )
        entry["jml"] = int(entry["jml"]) + row.jml_order
        entry["first"] = _min_dt(entry["first"], row.first_seen)  # type: ignore[arg-type]
        entry["last"] = _max_dt(entry["last"], row.last_seen)  # type: ignore[arg-type]

        name_counts = names.setdefault(kode, defaultdict(int))
        cleaned = row.nama.strip()
        if cleaned:
            name_counts[cleaned] += row.jml_order

    result: list[WardMaster] = []
    for kode in sorted(agg, key=lambda k: (k.isdigit() is False, k.zfill(20))):
        counts = names.get(kode)
        if not counts:
            continue
        canonical = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[0][0]
        entry = agg[kode]
        result.append(
            WardMaster(
                kode=kode,
                nama=canonical,
                parent_kd_unit=parents.get(kode),
                jml_order=int(entry["jml"]),
                first_seen=entry["first"],  # type: ignore[arg-type]
                last_seen=entry["last"],  # type: ignore[arg-type]
            )
        )
    return result


def summarize_units(
    rows: list[RecapRow],
    unit_names: dict[str, str] | None = None,
) -> list[UnitMaster]:
    """Merge recap rows per ``service_unit_id`` and attach the known unit name."""
    mapping = UNIT_NAMES if unit_names is None else unit_names
    agg: dict[str, dict[str, object]] = {}

    for row in rows:
        kode = row.kode.strip()
        if not kode:
            continue
        entry = agg.setdefault(kode, {"jml": 0, "first": None, "last": None})
        entry["jml"] = int(entry["jml"]) + row.jml_order
        entry["first"] = _min_dt(entry["first"], row.first_seen)  # type: ignore[arg-type]
        entry["last"] = _max_dt(entry["last"], row.last_seen)  # type: ignore[arg-type]

    result: list[UnitMaster] = []
    for kode in sorted(agg, key=lambda k: (-int(agg[k]["jml"]), k)):  # type: ignore[arg-type]
        entry = agg[kode]
        result.append(
            UnitMaster(
                kode=kode,
                nm_unit=mapping.get(kode),
                jml_order=int(entry["jml"]),
                first_seen=entry["first"],  # type: ignore[arg-type]
                last_seen=entry["last"],  # type: ignore[arg-type]
            )
        )
    return result
