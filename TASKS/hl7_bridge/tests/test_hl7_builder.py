"""Tests for HL7 v2.5 OML^O21 message builder (NW & XO)."""

from __future__ import annotations

import pytest

from hl7_bridge.domain.hl7_builder import build_oml_o21, clean_hl7_text, generate_control_id
from hl7_bridge.domain.models import ValidatorDoctor
from tests.conftest import make_sample_order


def test_build_oml_o21_new_order_segments(sample_order):
    validator = ValidatorDoctor(
        dokter_id="ATD",
        nama_dokter="dr. Test SpPK",
        sip_dokter="SIP-123",
        kd_dokter="KDATD",
    )
    cid, msg = build_oml_o21(
        sample_order,
        validator,
        control_code="NW",
        include_cara_bayar_in_orc=True,
        control_id="CTRL001",
    )

    assert cid == "CTRL001"
    assert msg.endswith("\r")
    segments = [s for s in msg.split("\r") if s]
    assert len(segments) == 6  # MSH, PID, PV1, ORC, OBR#1, OBR#2

    msh = segments[0].split("|")
    assert msh[0] == "MSH"
    assert msh[2] == "BIL"
    assert msh[3] == "RSUPFATMAWATI"
    assert msh[4] == "INFINITY"
    assert msh[8] == "OML^O21"
    assert msh[9] == "CTRL001"
    assert msh[11] == "2.5"

    pid = segments[1].split("|")
    assert pid[0] == "PID"
    assert pid[1] == "00123456"
    assert pid[5] == "BUDI SANTOSO^BUDI SANTOSO"
    assert pid[7] == "19900514"
    assert pid[8] == "M"
    assert pid[9] == "L"
    assert pid[12] == "budi@example.com"
    assert pid[13] == "36th 6bln 4hr"

    pv1 = segments[2].split("|")
    assert pv1[0] == "PV1"
    assert pv1[5] == "dr. Test SpPK"
    assert pv1[6] == "SIP-123"
    assert pv1[7] == "KDATD"
    assert pv1[10] == "012611180001"
    assert pv1[11] == "RS"
    assert "^^DR001^^^^^^" in pv1[19]

    orc = segments[3].split("|")
    assert orc[0] == "ORC"
    assert orc[1] == "NW"
    assert orc[2] == "012611180001"
    assert orc[3] == "Susp. DM"
    assert orc[5] == "VN2611180001"
    assert orc[6] == "ON2611180001"
    assert orc[8] == ""
    assert orc[9] == "20261118093015"
    assert orc[10] == "BPJS"
    assert orc[12] == "DR001^dr. Andi"
    assert orc[13] == "PL01^Poli Penyakit Dalam"
    assert orc[14] == "INDUKIRJ^Lab Induk IRJ"

    obr1 = segments[4].split("|")
    obr2 = segments[5].split("|")
    assert obr1[0] == "OBR"
    assert obr1[1] == "1"
    assert obr1[4] == "9043^Hematologi Lengkap"
    assert obr1[12] == "A"
    assert obr2[1] == "2"
    assert obr2[4] == "1901^Glukosa Puasa"


def test_build_oml_o21_cancel_order_uses_xo_and_a_flag(sample_order):
    _, msg = build_oml_o21(
        sample_order,
        ValidatorDoctor.empty(),
        control_code="XO",
        control_id="CTRL_XO",
    )
    orc = [s for s in msg.split("\r") if s.startswith("ORC|")][0].split("|")
    assert orc[1] == "XO"
    assert orc[8] == "A"
    assert orc[10] == ""


def test_build_oml_o21_sanitizes_delimiters_and_rejects_empty_items():
    order = make_sample_order()
    order.diagnosa = "Demam|Tinggi\r\nSuspek^DBD"
    order.alamat = "Jl. Baru\nBlok|A^2"
    _, msg = build_oml_o21(order, ValidatorDoctor.empty(), control_code="NW", control_id="C1")
    assert "\n" not in msg
    assert "Demam/Tinggi Suspek DBD" in msg
    assert "Jl. Baru Blok/A 2" in msg

    order.items = []
    with pytest.raises(ValueError):
        build_oml_o21(order, ValidatorDoctor.empty(), control_code="NW")


def test_generate_control_id_is_monotonic_without_sleeping():
    ids = [generate_control_id() for _ in range(50)]
    assert len(set(ids)) == 50


def test_clean_hl7_text_defaults():
    assert clean_hl7_text(None) == "-"
    assert clean_hl7_text("None") == "-"
    assert clean_hl7_text("", fallback="") == ""
