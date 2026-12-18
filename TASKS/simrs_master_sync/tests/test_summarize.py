"""Aggregation tests: dominant ward spelling, merged counts, unit mapping."""

from __future__ import annotations

from datetime import datetime

from tests.conftest import make_recap_row


def test_summarize_wards_merges_spellings_and_counts():
    from simrs_master_sync.domain.summarize import summarize_wards

    t1 = datetime(2025, 1, 1, 8, 0, 0)
    t2 = datetime(2026, 12, 1, 9, 0, 0)
    rows = [
        make_recap_row("475", "Bougenville Diag. Center", 10, t1, t2),
        make_recap_row("475", "Bougenville", 2, t1, t2),
        make_recap_row("8", "IGD", 5, t1, t1),
        make_recap_row("", "kosong", 99, t1, t1),
    ]

    result = {w.kode: w for w in summarize_wards(rows)}

    assert set(result) == {"475", "8"}
    assert result["475"].nama == "Bougenville Diag. Center"  # ejaan paling banyak
    assert result["475"].jml_order == 12
    assert result["475"].first_seen == t1
    assert result["475"].last_seen == t2
    assert result["8"].nama == "IGD"


def test_summarize_units_marks_unknown_codes():
    from simrs_master_sync.domain.summarize import summarize_units

    rows = [
        make_recap_row("460", "", 30),
        make_recap_row("460", "", 5),
        make_recap_row("999", "", 1),
    ]

    result = {u.kode: u for u in summarize_units(rows)}

    assert result["460"].nm_unit == "Lab 24 Jam"
    assert result["460"].jml_order == 35
    assert result["999"].nm_unit is None


def test_summarize_wards_derives_dominant_parent_unit():
    from simrs_master_sync.db.simrs_reader import WardUnitRow
    from simrs_master_sync.domain.summarize import summarize_wards

    rows = [
        make_recap_row("451", "IGD", 12),
        make_recap_row("8", "IGD", 5),
    ]
    pairs = [
        WardUnitRow(ward_kode="451", unit_kode="460", jml_order=10),
        WardUnitRow(ward_kode="451", unit_kode="456", jml_order=2),
        WardUnitRow(ward_kode="8", unit_kode="457", jml_order=4),
        WardUnitRow(ward_kode="8", unit_kode="460", jml_order=4),
    ]

    result = {w.kode: w for w in summarize_wards(rows, pairs)}

    assert result["451"].parent_kd_unit == "460"  # unit dengan order terbanyak
    assert result["8"].parent_kd_unit == "457"  # seri -> kode unit terkecil


def test_summarize_wards_without_pairs_has_no_parent():
    from simrs_master_sync.domain.summarize import summarize_wards

    result = {w.kode: w for w in summarize_wards([make_recap_row("451", "IGD", 1)])}

    assert result["451"].parent_kd_unit is None


def test_summarize_units_maps_glukometer_poct_code():
    from simrs_master_sync.domain.summarize import summarize_units

    result = {u.kode: u for u in summarize_units([make_recap_row("400143156", "", 9)])}

    assert result["400143156"].nm_unit == "Glukometer (POCT)"
