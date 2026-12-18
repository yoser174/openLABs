"""Tests for RSUP Fatmawati unit mapping, age formatting, NORM fallback, and PG truncation."""

from __future__ import annotations

from datetime import date, datetime

import pytest

from hl7_bridge.domain.models import (
    LabOrder,
    OrderItem,
    calculate_age_str,
    normalize_norm,
    resolve_lab_unit,
)


@pytest.mark.parametrize(
    ("rm_su", "expected"),
    [
        ("458", ("458", "Lab Induk IGH")),
        (458, ("458", "Lab Induk IGH")),
        ("460", ("460", "Lab 24 Jam")),
        ("459", ("459", "Lab MCU")),
        ("457", ("457", "Lab Induk IRNA")),
        ("456", ("456", "Lab Induk IRJ")),
        (None, ("456", "Lab Induk IRJ")),
        ("999999", ("456", "Lab Induk IRJ")),
    ],
)
def test_resolve_lab_unit(rm_su, expected):
    assert resolve_lab_unit(rm_su) == expected


def test_calculate_age_str():
    order_dt = datetime(2026, 11, 18, 10, 0, 0)
    assert calculate_age_str(date(1990, 5, 14), order_dt) == "36th 6bln 4hr"
    assert calculate_age_str(None, order_dt) == "-"


def test_normalize_norm_handles_non_rm_cases():
    assert normalize_norm("00123456", "REG001") == "00123456"
    assert normalize_norm(None, "REG001") == "REG001"
    assert normalize_norm("None", "REG001") == "REG001"
    assert normalize_norm(r"\esc27", "REG001") == "REG001"
    assert normalize_norm("\x1b27", "REG001") == "REG001"


def test_postgresql_column_truncation_and_types():
    order = LabOrder(
        no_pendaftaran="123456789012345",
        norm="987654321098765",
        nama_pasien="A" * 60,
        gender_id="0",
        tanggal_lahir=None,
        alamat="Z" * 300,
        no_hp="08123",
        email="",
        kd_poli="460",
        nm_poli="P" * 300,
        ward_id="W01",
        ward_name="W" * 300,
        kode_dokter_pengirim="D01",
        nama_dokter_pengirim="Dr. Test",
        diagnosa="Diagnosa panjang",
        cara_bayar="C" * 50,
        order_datetime=datetime(2026, 11, 18, 8, 5, 3),
        visit_number="V" * 70,
        order_number="ORD1",
        no_urut_lab="1234567890123",
        items=[
            OrderItem(
                kode_tindakan="KD1234567890",
                nama_tindakan="T" * 120,
                tgl_tindakan=datetime(2026, 11, 18, 8, 5, 3),
            )
        ],
    )

    hdr = order.to_worklist_header_params()
    assert len(str(hdr["no_pendaftaran"])) == 12
    assert len(str(hdr["norm"])) == 12
    assert len(str(hdr["nama"])) == 35
    assert hdr["tanggal_lahir"] is None  # Must stay SQL NULL, never '-'
    assert len(str(hdr["cara_bayar"])) == 35
    assert len(str(hdr["no_urutlab"])) == 10
    assert len(str(hdr["alamat"])) == 255
    assert len(str(hdr["ruangan"])) == 255
    assert len(str(hdr["rujukan"])) == 255
    assert len(str(hdr["visit_number"])) == 50
    assert str(hdr["ruangan"]).startswith("W")  # ruangan = ward_name
    assert str(hdr["rujukan"]).startswith("P")  # rujukan = nm_poli
    assert hdr["kd_jenis_kelamin"] == "P"
    assert hdr["tanggal_terima"] == "18/11/2026 08:05:03"

    items = order.to_worklist_tindakan_params()
    assert len(items) == 1
    assert len(str(items[0]["no_pendaftaran"])) == 12
    assert len(str(items[0]["kd_tindakan"])) == 10
    assert len(str(items[0]["nm_tindakan"])) == 80


def test_settings_simrs_postgresql_uses_psycopg_and_schema(monkeypatch):
    from hl7_bridge.config import Settings
    from hl7_bridge.db import engines

    s = Settings(
        _env_file=None,
        simrs_host="10.0.0.5",
        simrs_port=5959,
        simrs_db="bridging_lis",
        simrs_user="user_lis",
        simrs_password="pw",
        simrs_schema="bridging_lis",
        openlab_password="pw",
    )
    eng = engines.create_simrs_engine(s)
    try:
        assert eng.url.drivername == "postgresql+psycopg"
        assert eng.url.host == "10.0.0.5"
        assert eng.url.port == 5959
        assert eng.url.database == "bridging_lis"
    finally:
        eng.dispose()

    captured: dict[str, object] = {}

    def spy_create_engine(url, **kwargs):
        captured["url"] = url
        captured["kwargs"] = kwargs
        return "fake-engine"

    monkeypatch.setattr(engines, "create_engine", spy_create_engine)
    assert engines.create_simrs_engine(s) == "fake-engine"
    assert captured["kwargs"]["connect_args"] == {
        "options": "-csearch_path=bridging_lis,public -cdefault_transaction_read_only=on",
        "prepare_threshold": 1,
    }


def test_simrs_repo_queries_are_postgresql_compatible():
    from hl7_bridge.db.simrs_repo import SimrsRepo

    executed: list[tuple[str, dict[str, object]]] = []

    class FakeResult:
        def __init__(self, rows=None):
            self._rows = rows or []

        def fetchall(self):
            return list(self._rows)

        def mappings(self):
            return self

        def all(self):
            return list(self._rows)

    class FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return None

        def execute(self, stmt, params):
            executed.append((str(stmt), dict(params)))
            sql_text = str(stmt)
            if "FROM bridging_lis.registration r" in sql_text:
                return FakeResult(
                    [
                        {
                            "no_pendaftaran": "012611230001",
                            "patient_id": "00123456",
                            "patient_name": "BUDI SANTOSO",
                            "gender_id": "1",
                            "date_of_birth": date(1990, 5, 14),
                            "patient_address": "Jl. Fatmawati",
                            "city_name": "Jakarta",
                            "phone_number": "081234",
                            "email": "",
                            "rm_service_unit_id": "458",
                            "ward_id": "W1",
                            "ward_name": "IGD",
                            "doctor_id": "DR1",
                            "doctor_name": "dr. A",
                            "order_datetime": datetime(2026, 11, 23, 9, 0, 0),
                            "diagnosa": "Demam",
                            "guarantor_name": "BPJS",
                            "visit_number": "VN1",
                            "order_number": "ON1",
                        }
                    ]
                )
            if "oi.order_item_id AS order_item_id" in sql_text:
                return FakeResult(
                    [
                        {
                            "no_pendaftaran": "012611230001",
                            "order_item_id": "9043",
                            "order_item_name": "Darah Lengkap",
                            "order_item_datetime": datetime(2026, 11, 23, 9, 5, 0),
                            "sysdatetime": datetime(2026, 11, 23, 9, 6, 0),
                        }
                    ]
                )
            return FakeResult([])

    class FakeEngine:
        def connect(self):
            return FakeConn()

    repo = SimrsRepo(FakeEngine(), schema="bridging_lis", cancel_table="ordered_item")
    wm = datetime(2026, 11, 23, 8, 0, 0)
    repo.fetch_changed_order_refs(wm, "", 50, cancelled=False)
    repo.fetch_changed_order_refs(wm, "", 50, cancelled=True)
    active_orders = repo.fetch_orders_by_reg_nos(["012611230001"], cancelled=False)
    cancel_orders = repo.fetch_orders_by_reg_nos(["012611230001"], cancelled=True)

    assert len(active_orders) == 1
    assert active_orders[0].kd_poli == "458"
    assert active_orders[0].diagnosa == "Demam"
    assert active_orders[0].norm == "00123456"
    assert len(cancel_orders) == 1

    repo_batal = SimrsRepo(FakeEngine(), schema="bridging_lis", cancel_table="ordered_item_batal")
    repo_batal.fetch_changed_order_refs(wm, "", 50, cancelled=True)
    repo_batal.fetch_orders_by_reg_nos(["012611230001"], cancelled=True)

    for sql_text, _ in executed:
        assert "`" not in sql_text
        assert "master_group" not in sql_text
        assert "diagnose_name" not in sql_text
        assert "bridging_lis." in sql_text

    assert executed[0][1]["sts_delete"] == "0"
    assert "FROM bridging_lis.ordered_item oi" in executed[0][0]
    assert executed[1][1]["sts_delete"] == "1"
    assert "FROM bridging_lis.ordered_item oi" in executed[1][0]
    assert "r.diagnosa AS diagnosa" in executed[2][0]
    assert "rm.patient_id_string AS patient_id" in executed[2][0]
    assert executed[3][1]["sts_delete"] == "0"
    assert executed[5][1]["sts_delete"] == "1"
    assert "FROM bridging_lis.ordered_item_batal oi" in executed[6][0]
    assert "FROM bridging_lis.ordered_item_batal oi" in executed[8][0]

