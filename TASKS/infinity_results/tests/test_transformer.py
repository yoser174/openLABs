"""Unit tests for clinical formatting rules, date/time parsing, and row transformation."""

from __future__ import annotations

from datetime import date, datetime, time, timedelta

import pytest

from infinity_results.domain.models import (
    MasterCatalog,
    OrderDemographics,
    RawInfinityResult,
    TestCatalogEntry,
)
from infinity_results.domain.rules import (
    combine_date_and_time,
    format_ref_range,
    format_value_result,
    parse_time_only,
    parse_timestamp,
    resolve_flag,
    resolve_method,
)
from infinity_results.domain.transformer import transform_raw_result


@pytest.mark.parametrize(
    ("raw_val", "dec", "comment", "expected"),
    [
        ("12", 1, "", "12.0"),
        ("12", 2, "", "12.00"),
        ("12.34", 1, "", "12.3"),
        ("12.35", 1, "", "12.4"),
        ("0.5", 2, "", "0.50"),
        (".5", 2, "", "0.50"),
        ("14.6", 0, "", "15"),
        ("12.5", None, "", "12.5"),
        ("(!) Lihat catatan", 1, "Sampel lisis", "Sampel lisis"),
        ("Negatif", 1, "Abstain", "Negatif"),
        (None, 2, "abc", ""),
        ("   ", 2, "", ""),
    ],
)
def test_format_value_result(raw_val, dec, comment, expected: str) -> None:
    assert format_value_result(raw_val, dec, comment) == expected


def test_resolve_method_hitung_jenis_override() -> None:
    assert resolve_method("HITUNG JENIS", "Flow Cytometry") == "Optical, Cytochemical & Microscopy"
    assert resolve_method("hitung jenis ", None) == "Optical, Cytochemical & Microscopy"
    assert resolve_method("KIMIA KLINIK", "Photometric") == "Photometric"
    assert resolve_method("KIMIA KLINIK", None) == ""


@pytest.mark.parametrize(
    ("test_code", "formatted", "raw_val", "flag_status", "expected"),
    [
        ("1101", "10.0", "10", "TL", "L"),
        ("1101", "20.0", "20", "TH", "H"),
        ("1101", "3.0", "3", "TPL", "KRITIS"),
        ("1101", "99.0", "99", "TPH", "KRITIS"),
        ("1202", "> 180", "> 180", "", "KRITIS"),
        ("1202", ">180", ">180", None, "KRITIS"),
        ("1202", "< 10", "<10", "", "KRITIS"),
        ("1201", "> 90", ">90", "", "KRITIS"),
        ("1201", "<10", "< 10", "", "KRITIS"),
        ("1203", "> 5.0", ">5.0", "", "KRITIS"),
        ("1204", "> 1200", ">1200", "", "KRITIS"),
        ("1204", "< 60", "<60", "", "KRITIS"),
        ("1205", "> 20000", ">20000", "", "KRITIS"),
        ("1205", "< 0.1", "<0.1", "", "KRITIS"),
        ("3102", "> 32.00", ">32.00", "", "KRITIS"),
        ("3102", ">32", "> 32", "", "KRITIS"),
        ("1101", "12.0", "12", "N", ""),
    ],
)
def test_resolve_flag(test_code, formatted, raw_val, flag_status, expected: str) -> None:
    assert resolve_flag(test_code, formatted, raw_val, flag_status) == expected


@pytest.mark.parametrize(
    ("test_code", "literal", "low", "high", "dec", "expected"),
    [
        ("1101", "Negatif", 0, 1, 1, "Negatif"),
        ("260107", None, -2, 2, 1, "-2.5 - 2.5"),
        ("2216", None, None, 130, 0, "< 130"),
        ("3424", None, None, "4.99", 2, "< 5"),
        ("3424", None, None, 9.99, 2, "< 10"),
        ("3435", None, None, 9.51999, 2, "< 9.52"),
        ("3436", None, None, 6.39999, 2, "< 6.40"),
        ("2611", None, None, 0.199, 2, "Dewasa: < 0.20"),
        ("3835", None, None, 199.9999, 0, "<200"),
        ("3835", None, None, 149.9999, 0, "<150"),
        ("3108", None, None, 29.9, 1, "< 30"),
        ("1101", None, 0.4, 0.8, 2, "0.40 - 0.80"),
        ("1101", None, 0.4, 1.5, 2, "0.40 - 1.50"),
        ("1101", None, 12, 16, 1, "12.0 - 16.0"),
        ("1101", None, 10, None, 1, ">= 10.0"),
        ("1101", None, None, 150, 0, "<=150"),
        ("1101", None, None, 0.5, 2, "<= 0.50"),
        ("1101", None, None, None, 1, ""),
    ],
)
def test_format_ref_range(test_code, literal, low, high, dec, expected: str) -> None:
    assert format_ref_range(test_code, literal, low, high, dec) == expected


def test_parse_time_only_formats() -> None:
    assert parse_time_only(time(14, 15, 25)) == time(14, 15, 25)
    assert parse_time_only(timedelta(hours=8, minutes=5, seconds=3)) == time(8, 5, 3)
    assert parse_time_only(51325) == time(14, 15, 25)
    assert parse_time_only("14:15:25.123") == time(14, 15, 25)
    assert combine_date_and_time(date(2026, 11, 24), 51325) == datetime(2026, 11, 24, 14, 15, 25)


def test_parse_timestamp_accepts_locale_formats() -> None:
    expected = datetime(2026, 11, 25, 7, 30, 0)
    assert parse_timestamp("2026-11-25 07:30:00") == expected
    assert parse_timestamp("2026-11-25T07:30:00") == expected
    assert parse_timestamp("25/11/2026 07:30:00") == expected
    assert parse_timestamp("25-11-2026 07:30:00") == expected
    assert parse_timestamp("25.11.2026 07:30:00") == expected
    assert parse_timestamp("2026/11/25 07:30:00") == expected
    assert parse_timestamp("20261125073000") == expected
    assert parse_timestamp("20261125") == datetime(2026, 11, 25, 0, 0, 0)
    assert parse_timestamp("bukan tanggal") is None
    assert parse_timestamp(None) is None


def test_transform_raw_result_maps_fields_and_sanitizes_none() -> None:
    catalog = MasterCatalog(
        tests_by_test_id={
            "TST_HB": TestCatalogEntry(
                test_id="TST_HB",
                test_code="1101",
                test_name="Hemoglobin",
                show_order="10",
                primary_unit="g/dL",
                dec_primary_unit=1,
                group_name="DARAH LENGKAP",
                grouping_id="1",
                grouping_name="HEMATOLOGI",
                supergrouping_name="PATOLOGI KLINIK",
            )
        },
        instruments_by_id={"INS_XN": "Sysmex XN-1000"},
        doctors_by_code={"DR01": "dr. Ma'ruf, Sp.PK"},
        valid_filter_codes=frozenset({"OK"}),
    )
    raw = RawInfinityResult(
        result_id=9001,
        ts_datetime=datetime(2026, 11, 24, 14, 15, 25),
        value_result="14",
        flag_status="TL",
        val_user="ADMIN",
        val_date=date(2026, 11, 24),
        val_hour=51325,
        value_result_date=date(2026, 11, 24),
        instrument_id="INS_XN",
        test_id="TST_HB",
        ext_test_id="HGB01",
        order_id="ORD-KEY",
        order_id1="10055",
        sample_id="312611240001",
        ext_patient_id="00123456",
        register_date=date(2026, 11, 24),
        register_hour=time(13, 0, 0),
        ref_method="SLS-Hb",
        ref_literal=None,
        ref_low=12,
        ref_high=16,
    )
    demo = OrderDemographics(
        visit_number="VN-99",
        order_number="ON-88",
        doctor_code="DR01",
        has_valid_filter=True,
    )

    row = transform_raw_result(
        raw,
        test_entry=catalog.tests_by_test_id["TST_HB"],
        catalog=catalog,
        demographics=demo,
        comment_text="",
        default_status_send="0",
    )

    assert row.id == "312611240001"
    assert row.test_cd == "1101"
    assert row.seqno == "1101"
    assert row.result_value == "14.0"
    assert row.unit == "g/dL"
    assert row.method == "SLS-Hb"
    assert row.flag == "L"
    assert row.ref_range == "12.0 - 16.0"
    assert row.test_group == "HEMATOLOGI"
    assert row.item_parent == "1"
    assert row.validate_on == "20261124141525"
    assert row.disp_seq == "20261124141525"
    assert row.tgl_validasi == datetime(2026, 11, 24, 14, 15, 25)
    assert row.tgl_daftar == datetime(2026, 11, 24, 13, 0, 0)
    assert row.tgl_input == date(2026, 11, 24)
    assert row.sts_mesin == "0"
    assert row.id_mesin == "Sysmex XN-1000"
    assert row.visit_number_his == "VN-99"
    assert row.order_number == "ON-88"
    assert row.kode_dokter == "DR01"
    assert row.nama_dokter == "dr. Ma'ruf, Sp.PK"
    assert row.status_send == "0"

    # Empty optional values must become None (never literal "None").
    raw_manual = RawInfinityResult(
        result_id=9002,
        ts_datetime=datetime(2026, 11, 24, 14, 16, 0),
        value_result="(!)",
        flag_status=None,
        val_user=None,
        val_date=None,
        val_hour=None,
        value_result_date=None,
        instrument_id=None,
        test_id="TST_HB",
        ext_test_id=None,
        order_id="ORD-KEY2",
        order_id1="10056",
        sample_id="312611240002",
        ext_patient_id=None,
        register_date=None,
        register_hour=None,
        ref_method=None,
        ref_literal=None,
        ref_low=None,
        ref_high=None,
    )
    row2 = transform_raw_result(
        raw_manual,
        test_entry=catalog.tests_by_test_id["TST_HB"],
        catalog=catalog,
        demographics=None,
        comment_text="Bekuan darah",
    )
    assert row2.result_value == "Bekuan darah"
    assert row2.sts_mesin == "1"
    assert row2.id_mesin is None
    assert row2.visit_number_his is None
    assert row2.kode_dokter is None
    assert row2.nama_dokter is None
    assert row2.tgl_validasi is None
    assert row2.tgl_input is None
