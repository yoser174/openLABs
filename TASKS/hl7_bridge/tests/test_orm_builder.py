"""Tests for HL7 v2.5 ORM^O01 file-drop message builder (NW & XO)."""

from __future__ import annotations

from datetime import date, datetime

import pytest

from hl7_bridge.domain.hl7_builder import build_orm_o01
from hl7_bridge.domain.models import LabOrder, OrderItem


def make_orm_order() -> LabOrder:
    order_dt = datetime(2026, 12, 4, 16, 23, 48)
    return LabOrder(
        no_pendaftaran="2612040450",
        norm="000872835",
        nama_pasien="SHOLEH",
        gender_id="1",
        tanggal_lahir=date(1967, 9, 5),
        alamat="MENGANTI 16/4 BANTEN",
        no_hp="085725892243",
        email="",
        kd_poli="IGD",
        nm_poli="IGD",
        ward_id="8",
        ward_name="IGD",
        kode_dokter_pengirim="744",
        nama_dokter_pengirim="Anna, dr. Sp.PK",
        diagnosa="Obs febris",
        cara_bayar="IP",
        order_datetime=order_dt,
        visit_number="V0001",
        order_number="26120400450",
        nomor_lab="2612040001",
        items=[
            OrderItem(kode_tindakan="01.38", nama_tindakan="GLUCOMETER (GDS)", tgl_tindakan=order_dt),
            OrderItem(kode_tindakan="01.106", nama_tindakan="UREUM", tgl_tindakan=order_dt),
        ],
    )


def _expected_obr(idx: int, kode: str, nama: str) -> str:
    return (
        f"OBR|{idx}|2612040001|26120400450|{kode}^{nama}|R|20261204162348|20261204162348"
        + "|" * 17
        + "A"
    )


EXPECTED_SEGMENTS = [
    "MSH|^~\\&|SIMRS|FATMAWATI|LAB|LAB|20261204162348||ORM^O01|26120400450|P|2.5",
    "PID|1||000872835||SHOLEH^^^^Tn||19670905|M|||MENGANTI 16/4 BANTEN||085725892243|||||2612040450",
    "PV1|1|I|8^IGD||||744^Anna, dr. Sp.PK|||IGD^IGD||||ER||||IP|V0001",
    "ORC|NW|2612040001|26120400450|||R|||20261204162348|744||744^Anna, dr. Sp.PK|8^IGD|085725892243||Obs febris",
    _expected_obr(1, "01.38", "GLUCOMETER (GDS)"),
    _expected_obr(2, "01.106", "UREUM"),
]


def test_build_orm_o01_matches_standard_layout():
    order = make_orm_order()
    cid, msg = build_orm_o01(order)

    assert cid == "26120400450"
    assert msg == "\r".join(EXPECTED_SEGMENTS) + "\r"
    assert msg.endswith("\r")
    assert "\n" not in msg
    assert "\x0b" not in msg
    assert "\x1c" not in msg


def test_build_orm_o01_cancel_uses_xo():
    _, msg = build_orm_o01(make_orm_order(), control_code="XO")
    orc = [s for s in msg.split("\r") if s.startswith("ORC|")][0].split("|")
    assert orc[1] == "XO"


def test_build_orm_o01_control_id_override():
    cid, msg = build_orm_o01(make_orm_order(), control_id="CTRL123")
    assert cid == "CTRL123"
    assert msg.split("\r")[0].split("|")[9] == "CTRL123"


def test_build_orm_o01_falls_back_to_no_pendaftaran():
    order = make_orm_order()
    order.order_number = ""
    cid, msg = build_orm_o01(order)
    assert cid == "2612040450"
    assert msg.split("\r")[0].split("|")[9] == "2612040450"
    orc = [s for s in msg.split("\r") if s.startswith("ORC|")][0].split("|")
    assert orc[3] == "2612040450"


def test_build_orm_o01_sanitizes_delimiters_and_rejects_empty_items():
    order = make_orm_order()
    order.diagnosa = "Demam|Tinggi\r\nSuspek^DBD"
    order.nama_pasien = "BUDI|SANTOSO\n"
    _, msg = build_orm_o01(order)
    assert "\n" not in msg
    assert "Demam/Tinggi Suspek DBD" in msg
    assert "BUDI/SANTOSO" in msg

    order.items = []
    with pytest.raises(ValueError):
        build_orm_o01(order)


def test_build_orm_o01_includes_email_in_pid13():
    order = make_orm_order()
    order.email = "sholeh@example.com"
    _, msg = build_orm_o01(order)
    pid = msg.split("\r")[1].split("|")
    assert pid[13] == "085725892243^PRN^PH^sholeh@example.com"


def test_build_orm_o01_uses_nomor_lab_in_orc2_and_obr2():
    _, msg = build_orm_o01(make_orm_order())
    orc = [s for s in msg.split("\r") if s.startswith("ORC|")][0].split("|")
    obr = [s for s in msg.split("\r") if s.startswith("OBR|")][0].split("|")
    assert orc[2] == "2612040001"
    assert obr[2] == "2612040001"
    assert orc[3] == "26120400450"
    assert obr[3] == "26120400450"


def test_build_orm_o01_nomor_lab_falls_back_to_no_pendaftaran():
    order = make_orm_order()
    order.nomor_lab = ""
    _, msg = build_orm_o01(order)
    orc = [s for s in msg.split("\r") if s.startswith("ORC|")][0].split("|")
    obr = [s for s in msg.split("\r") if s.startswith("OBR|")][0].split("|")
    assert orc[2] == "2612040450"
    assert obr[2] == "2612040450"


def test_build_orm_o01_pid3_is_norm_only():
    _, msg = build_orm_o01(make_orm_order())
    pid = msg.split("\r")[1].split("|")
    assert pid[3] == "000872835"
    assert "FATMAWATI" not in pid[3]


def test_build_orm_o01_keeps_visit_number_in_pv1_19():
    _, msg = build_orm_o01(make_orm_order())
    pv1 = msg.split("\r")[2].split("|")
    assert pv1[19] == "V0001"
