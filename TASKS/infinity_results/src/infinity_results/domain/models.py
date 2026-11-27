"""Typed domain models for Cobas Infinity results and OpenLab ``lis.result_detail``."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date, datetime
from typing import ClassVar


@dataclass(frozen=True, slots=True)
class TestCatalogEntry:
    """Cached metadata for a laboratory test in Cobas Infinity."""

    __test__: ClassVar[bool] = False

    test_id: str
    test_code: str
    test_name: str
    show_order: str
    primary_unit: str
    dec_primary_unit: int | None
    group_name: str
    grouping_id: str
    grouping_name: str
    supergrouping_name: str
    sort_key: tuple[int, int, int, int] = (0, 0, 0, 0)


@dataclass(frozen=True, slots=True)
class MasterCatalog:
    """In-memory snapshot of Infinity master tables refreshed periodically."""

    tests_by_test_id: dict[str, TestCatalogEntry]
    instruments_by_id: dict[str, str]
    doctors_by_code: dict[str, str]
    valid_filter_codes: frozenset[str]
    loaded_at_monotonic: float = 0.0

    def get_test(self, test_id: str) -> TestCatalogEntry | None:
        return self.tests_by_test_id.get(test_id)

    def get_instrument_name(self, instrument_id: str | None) -> str | None:
        if not instrument_id:
            return None
        return self.instruments_by_id.get(instrument_id)

    def get_doctor_name(self, doctor_code: str | None) -> str:
        if not doctor_code:
            return ""
        return self.doctors_by_code.get(doctor_code, "")


@dataclass(frozen=True, slots=True)
class RawInfinityResult:
    """Single row fetched from the lightweight Infinity transactional poll query."""

    result_id: int
    ts_datetime: datetime | None
    value_result: object
    flag_status: str | None
    val_user: str | None
    val_date: object
    val_hour: object
    value_result_date: object
    instrument_id: str | None
    test_id: str
    ext_test_id: str | None
    order_id: str
    order_id1: str
    sample_id: str
    ext_patient_id: str | None
    register_date: object
    register_hour: object
    ref_method: str | None
    ref_literal: str | None
    ref_low: object
    ref_high: object
    ts_raw: object | None = None


@dataclass(slots=True)
class OrderDemographics:
    """Order-level demographic fields aggregated from ``tOrderDemographics``."""

    visit_number: str = ""
    order_number: str = ""
    doctor_code: str = ""
    has_valid_filter: bool = False


@dataclass(frozen=True, slots=True)
class WatermarkState:
    """Durable checkpoint persisted in ``lis.infinity_results_state``."""

    stream_name: str
    watermark_ts: datetime
    watermark_id: int = 0
    watermark_val_date: date | None = None
    watermark_val_sec: int = 0
    rows_synced_total: int = 0
    last_batch_rows: int = 0
    last_error: str | None = None
    updated_at: datetime | None = None


@dataclass(frozen=True, slots=True)
class OpenLabResultRow:
    """Transformed row ready for bulk PostgreSQL upsert into ``lis.result_detail``."""

    id: str
    ono: str
    seqno: str
    test_cd: str
    kd_tindakan: str | None
    patient_id: str | None
    test_nm: str
    data_typ: str
    result_value: str
    result_ft: str
    unit: str
    method: str
    flag: str
    ref_range: str
    status: str
    test_comment: str
    validate_by: str
    validate_on: str
    disp_seq: str
    order_testid: str
    order_testnm: str
    test_group: str
    item_parent: str
    tgl_daftar: datetime | None
    tgl_validasi: datetime | None
    tgl_input: date | None
    sts_mesin: str
    id_mesin: str | None
    visit_number_his: str | None
    order_number: str | None
    kode_dokter: str | None
    nama_dokter: str | None
    status_send: str = field(default="0")
