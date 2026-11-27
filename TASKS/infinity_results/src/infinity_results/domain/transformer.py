"""Pure Python transformation from raw Infinity rows + caches to ``OpenLabResultRow``."""

from __future__ import annotations

from infinity_results.domain.models import (
    MasterCatalog,
    OpenLabResultRow,
    OrderDemographics,
    RawInfinityResult,
    TestCatalogEntry,
)
from infinity_results.domain.rules import (
    clean_optional_str,
    clean_str,
    combine_date_and_time,
    format_ref_range,
    format_value_result,
    parse_date_only,
    resolve_flag,
    resolve_method,
)


def transform_raw_result(
    raw: RawInfinityResult,
    *,
    test_entry: TestCatalogEntry,
    catalog: MasterCatalog,
    demographics: OrderDemographics | None,
    comment_text: str,
    default_status_send: str = "0",
) -> OpenLabResultRow:
    """Transform one raw Cobas Infinity result into an OpenLab ``result_detail`` row."""
    sample_id = clean_str(raw.sample_id, max_len=30)
    kode_test = clean_str(test_entry.test_code, max_len=20)
    seqno = clean_str(test_entry.test_code, max_len=6) or "0"
    test_nm = clean_str(test_entry.test_name, max_len=500)
    comment_clean = clean_str(comment_text, max_len=999)

    formatted_value = clean_str(
        format_value_result(raw.value_result, test_entry.dec_primary_unit, comment_clean),
        max_len=999,
    )
    unit = clean_str(test_entry.primary_unit or "-", max_len=100) or "-"
    method = resolve_method(test_entry.group_name, raw.ref_method)
    flag = clean_str(
        resolve_flag(kode_test, formatted_value, raw.value_result, raw.flag_status),
        max_len=100,
    )
    ref_range = format_ref_range(
        kode_test,
        raw.ref_literal,
        raw.ref_low,
        raw.ref_high,
        test_entry.dec_primary_unit,
    )

    tgl_validasi = combine_date_and_time(raw.val_date, raw.val_hour)
    tgl_daftar = combine_date_and_time(raw.register_date, raw.register_hour)
    tgl_input = parse_date_only(raw.value_result_date)

    validate_on = tgl_validasi.strftime("%Y%m%d%H%M%S") if tgl_validasi is not None else ""
    disp_seq = validate_on[:15]

    instrument_id = clean_optional_str(raw.instrument_id)
    sts_mesin = "0" if instrument_id is not None else "1"
    id_mesin = clean_optional_str(catalog.get_instrument_name(instrument_id), max_len=100)

    demo = demographics or OrderDemographics()
    kode_dokter = clean_optional_str(demo.doctor_code, max_len=50)
    nama_dokter = clean_optional_str(
        catalog.get_doctor_name(demo.doctor_code),
        max_len=200,
    )
    visit_number_his = clean_optional_str(demo.visit_number, max_len=50)
    order_number = clean_optional_str(demo.order_number, max_len=50)

    return OpenLabResultRow(
        id=sample_id,
        ono=clean_str(raw.sample_id, max_len=200),
        seqno=seqno,
        test_cd=kode_test,
        kd_tindakan=clean_optional_str(raw.ext_test_id, max_len=100),
        patient_id=clean_optional_str(raw.ext_patient_id, max_len=100),
        test_nm=test_nm,
        data_typ="",
        result_value=formatted_value,
        result_ft="",
        unit=unit,
        method=method,
        flag=flag,
        ref_range=ref_range,
        status="F",
        test_comment=comment_clean,
        validate_by=clean_str(raw.val_user, max_len=60),
        validate_on=validate_on,
        disp_seq=disp_seq,
        order_testid=kode_test,
        order_testnm=test_nm,
        test_group=clean_str(test_entry.grouping_name, max_len=500),
        item_parent=clean_str(test_entry.grouping_id, max_len=6),
        tgl_daftar=tgl_daftar,
        tgl_validasi=tgl_validasi,
        tgl_input=tgl_input,
        sts_mesin=sts_mesin,
        id_mesin=id_mesin,
        visit_number_his=visit_number_his,
        order_number=order_number,
        kode_dokter=kode_dokter,
        nama_dokter=nama_dokter,
        status_send=clean_str(default_status_send, max_len=50) or "0",
    )
