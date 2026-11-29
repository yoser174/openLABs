-- 0029_unregistered_no_patient_test.sql
-- Uji pemisahan UNREGISTERED_NO_PATIENT vs NO_SIMRS_ORDER vs UNVALIDATED_NO_RESULT (migration 0029).

BEGIN;

INSERT INTO lis.infinity_instrument_group (
  group_code, group_name, vendor_name, rerun_threshold_pct, sort_order
)
VALUES (
  'T029_NOVA', 'Test BGA Nova 0029', 'Nova Vendor', 5.00, 993
)
ON CONFLICT (group_code) DO UPDATE SET
  group_name = EXCLUDED.group_name,
  vendor_name = EXCLUDED.vendor_name;

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id)
VALUES (
  'T29||7',
  'Nova B T29',
  (SELECT id FROM lis.infinity_instrument_group WHERE group_code = 'T029_NOVA')
)
ON CONFLICT (instrument_id) DO UPDATE SET
  instrument_name = EXCLUDED.instrument_name,
  group_id = EXCLUDED.group_id;

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, unit_cost, is_calculated, is_billable
)
VALUES (
  'T29_PH', 'pH BGA T29', 'RG29-BGA', 'Reagen BGA 29', 20000.00, false, true
)
ON CONFLICT (r_tests) DO UPDATE SET
  test_name = EXCLUDED.test_name,
  reagent_code = EXCLUDED.reagent_code,
  reagent_name = EXCLUDED.reagent_name,
  unit_cost = EXCLUDED.unit_cost;

INSERT INTO lis.infinity_instrument_test_map (instrument_id, r_tests, source, is_active)
VALUES ('T29||7', 'T29_PH', 'MANUAL', true)
ON CONFLICT (instrument_id, r_tests) DO NOTHING;

INSERT INTO lis.test (id, kode, nama, aktif)
VALUES (990291, 'KT29PH', 'Analisa Gas Darah pH', 'Y')
ON CONFLICT (id) DO UPDATE SET
  kode = EXCLUDED.kode,
  nama = EXCLUDED.nama,
  aktif = 'Y';

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, is_primary)
VALUES (990291, 'T29_PH', 'ACTIVE', true)
ON CONFLICT (test_id, r_tests) DO UPDATE SET
  status = 'ACTIVE',
  is_primary = true;

-- 4 skenario periode 209806:
-- 1) Unregistered No-Patient unvalidated (ext=NULL, pat=false, val=false, CSUSER) -> UNREGISTERED_NO_PATIENT (excluded)
-- 2) Unregistered No-Patient validated   (ext=NULL, pat=false, val=true,  CSUSER) -> UNREGISTERED_NO_PATIENT (excluded)
-- 3) Local Patient order tanpa SIMRS     (ext=NULL, pat=true,  val=true,  orig=KP) -> NO_SIMRS_ORDER (billable reportable)
-- 4) Ordered SIMRS tapi Unvalidated       (ext='REG29-1', pat=true, val=false)     -> UNVALIDATED_NO_RESULT (excluded)
-- 5) Normal pasien validated              (ext='REG29-2', pat=true, val=true)      -> NO_SIMRS_ORDER / MATCHED (1 reportable)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class,
  has_patient, host_id, order_origin, register_user, rack_info
)
VALUES
  ('209806', NULL,      'O29-1', 'OT29-UNREG-U', 'T29_PH', 'T29||7', '', 'Nova B T29', 'pH BGA T29', 1, 0, false, 0, 'PATIENT', false, '', '', 'CSUSER', '0004:1'),
  ('209806', NULL,      'O29-2', 'OT29-UNREG-V', 'T29_PH', 'T29||7', '', 'Nova B T29', 'pH BGA T29', 1, 1, true,  0, 'PATIENT', false, '', '', 'CSUSER', '0004:2'),
  ('209806', NULL,      'O29-3', 'OT29-LOC-P',   'T29_PH', 'T29||7', '', 'Nova B T29', 'pH BGA T29', 1, 1, true,  0, 'PATIENT', true,  '', 'KP', 'ANALIS1', '0005:1'),
  ('209806', 'REG29-1', 'O29-4', 'OT29-UNVAL',   'T29_PH', 'T29||7', '', 'Nova B T29', 'pH BGA T29', 1, 0, false, 0, 'PATIENT', true,  '1', '451', 'ANALIS1', '0005:2'),
  ('209806', 'REG29-2', 'O29-5', 'OT29-OK',      'T29_PH', 'T29||7', '', 'Nova B T29', 'pH BGA T29', 1, 1, true,  0, 'PATIENT', true,  '1', '451', 'ANALIS1', '0005:3');

DO $$
DECLARE
  v_st_u   text;
  v_st_v   text;
  v_st_loc text;
  v_st_unv text;
  v_b_u    boolean;
  v_b_v    boolean;
  v_user   text;
  v_rack   text;
  v_orig   text;
  v_rep    bigint;
  v_excl   bigint;
  v_det_c  bigint;
  v_ok     boolean;
  v_b_ov   boolean;
  v_st_ov  text;
BEGIN
  SELECT reconcile_status, is_billable_reportable, register_user, rack_info
    INTO v_st_u, v_b_u, v_user, v_rack
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND r_order_tests = 'OT29-UNREG-U';
  ASSERT v_st_u = 'UNREGISTERED_NO_PATIENT', format('Expected UNREGISTERED_NO_PATIENT for unval, got %s', v_st_u);
  ASSERT v_b_u = false, 'Expected is_billable_reportable=false for OT29-UNREG-U';
  ASSERT v_user = 'CSUSER', format('Expected register_user=CSUSER, got %s', v_user);
  ASSERT v_rack = '0004:1', format('Expected rack_info=0004:1, got %s', v_rack);

  SELECT reconcile_status, is_billable_reportable
    INTO v_st_v, v_b_v
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND r_order_tests = 'OT29-UNREG-V';
  ASSERT v_st_v = 'UNREGISTERED_NO_PATIENT', format('Expected UNREGISTERED_NO_PATIENT even when validated, got %s', v_st_v);
  ASSERT v_b_v = false, 'Expected is_billable_reportable=false for OT29-UNREG-V';

  SELECT reconcile_status, order_origin INTO v_st_loc, v_orig
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND r_order_tests = 'OT29-LOC-P';
  ASSERT v_st_loc = 'NO_SIMRS_ORDER', format('Expected NO_SIMRS_ORDER for local patient order, got %s', v_st_loc);
  ASSERT v_orig = 'KP', format('Expected order_origin=KP, got %s', v_orig);

  SELECT reconcile_status INTO v_st_unv
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND r_order_tests = 'OT29-UNVAL';
  ASSERT v_st_unv = 'UNVALIDATED_NO_RESULT', format('Expected UNVALIDATED_NO_RESULT, got %s', v_st_unv);

  SELECT total_reportable_tests, non_billable_excluded_runs
    INTO v_rep, v_excl
  FROM lis.fn_cprr_monthly_kpi('209806', '', 'T029_NOVA');
  ASSERT v_rep = 2, format('Expected reportable=2 (OT29-LOC-P + OT29-OK), got %s', v_rep);
  ASSERT v_excl = 3, format('Expected excluded=3 (2 unreg no-patient + 1 unvalidated), got %s', v_excl);

  SELECT COUNT(*) INTO v_det_c
  FROM lis.fn_cprr_monthly_detail('209806', '', 'UNREGISTERED_NO_PATIENT', '', 'T029_NOVA');
  ASSERT v_det_c = 1, format('Expected 1 detail group row for UNREGISTERED_NO_PATIENT, got %s', v_det_c);

  SELECT COALESCE(SUM(jum), 0) INTO v_det_c
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND reconcile_status = 'UNREGISTERED_NO_PATIENT';
  ASSERT v_det_c = 2, format('Expected 2 runs in v_infinity_recap_reconcile UNREGISTERED_NO_PATIENT, got %s', v_det_c);

  -- Override VERIFIED_CITO_BILLABLE membuat OT29-UNREG-V sah ditagihkan
  SELECT lis.fn_cprr_apply_adjustment(
    '209806', 'OT29-UNREG-V', 'VERIFIED_CITO_BILLABLE', 0, 'CITO IGD terkonfirmasi', '', 'ka_lab', 1
  ) INTO v_ok;
  ASSERT v_ok = true, 'Expected adjustment success';

  SELECT reconcile_status, is_billable_reportable
    INTO v_st_ov, v_b_ov
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209806' AND r_order_tests = 'OT29-UNREG-V';
  ASSERT v_st_ov = 'NO_SIMRS_ORDER', format('Expected status NO_SIMRS_ORDER after VERIFIED_CITO_BILLABLE, got %s', v_st_ov);
  ASSERT v_b_ov = true, 'Expected is_billable_reportable=true after VERIFIED_CITO_BILLABLE';

  RAISE NOTICE 'PASS 0029_unregistered_no_patient_test: all 5 unregistered/no-patient & performance tests passed!';
END $$;

ROLLBACK;
