-- 0031_optimize_cprr_large_dataset_test.sql
-- Uji helper tables trigger-maintained (cprr_multi_period_rot, cprr_multi_row_rot),
-- paritas hasil seluruh fungsi CPRR (KPI, Group, Reagent, Detail, QC/Cal, SIMRS),
-- dan semua scope lis.fn_cprr_audit_rows (migration 0031).

BEGIN;

INSERT INTO lis.infinity_instrument_group (
  group_code, group_name, vendor_name, rerun_threshold_pct, sort_order
)
VALUES (
  'T031_GRP', 'Test Group 0031', 'Vendor 0031', 5.00, 991
)
ON CONFLICT (group_code) DO UPDATE SET
  group_name = EXCLUDED.group_name,
  vendor_name = EXCLUDED.vendor_name;

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id)
VALUES
  ('T31||A', 'Analyzer 31A', (SELECT id FROM lis.infinity_instrument_group WHERE group_code = 'T031_GRP')),
  ('T31||B', 'Analyzer 31B', (SELECT id FROM lis.infinity_instrument_group WHERE group_code = 'T031_GRP'))
ON CONFLICT (instrument_id) DO UPDATE SET
  instrument_name = EXCLUDED.instrument_name,
  group_id = EXCLUDED.group_id;

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, unit_cost, is_calculated, is_billable, is_manual_kit, panel_billing_mode
)
VALUES
  ('T31_GLU', 'Glukosa 31', 'RG31-GLU', 'Reagen Glukosa 31', 15000.00, false, true, false, 'PER_TEST'),
  ('T31_CALC', 'Kalkulasi 31', 'RG31-CALC', 'Kalkulasi 31', 0.00, true, false, false, 'PER_TEST')
ON CONFLICT (r_tests) DO UPDATE SET
  test_name = EXCLUDED.test_name,
  reagent_code = EXCLUDED.reagent_code,
  reagent_name = EXCLUDED.reagent_name,
  unit_cost = EXCLUDED.unit_cost,
  is_calculated = EXCLUDED.is_calculated,
  is_billable = EXCLUDED.is_billable;

INSERT INTO lis.infinity_instrument_test_map (instrument_id, r_tests, source, is_active)
VALUES
  ('T31||A', 'T31_GLU', 'MANUAL', true),
  ('T31||B', 'T31_GLU', 'MANUAL', true)
ON CONFLICT (instrument_id, r_tests) DO NOTHING;

INSERT INTO lis.test (id, kode, nama, aktif)
VALUES (990311, 'KT31GLU', 'Glukosa Darah 31', 'Y')
ON CONFLICT (id) DO UPDATE SET
  kode = EXCLUDED.kode,
  nama = EXCLUDED.nama,
  aktif = 'Y';

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, is_primary)
VALUES (990311, 'T31_GLU', 'ACTIVE', true)
ON CONFLICT (test_id, r_tests) DO UPDATE SET
  status = 'ACTIVE',
  is_primary = true;

INSERT INTO lis.worklist_header (no_pendaftaran, tanggal_terima)
VALUES
  ('REG31-MATCH', '2099-02-10 08:00:00'),
  ('REG31-MISMATCH', '2099-02-10 09:00:00')
ON CONFLICT (no_pendaftaran) DO UPDATE SET
  tanggal_terima = EXCLUDED.tanggal_terima;

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES
  ('REG31-MATCH', 'KT31GLU', 'Glukosa Darah 31', '2099-02-10 08:00:00'::timestamp)
ON CONFLICT (no_pendaftaran, kd_tindakan) DO UPDATE SET
  tgl_tindakan = EXCLUDED.tgl_tindakan;

-- Data uji periode 209901 & 209902
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class,
  has_patient, host_id, order_origin, register_user, rack_info
)
VALUES
  -- 1) Lintas periode: OT31-DUP di 209901 & 209902
  ('209901', 'REG31-MATCH',    'O31-1', 'OT31-DUP',    'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 1, true,  0, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:1'),
  ('209902', 'REG31-MATCH',    'O31-1', 'OT31-DUP',    'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 1, true,  0, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:1'),
  -- 2) Multi-row dalam periode 209902 (2 baris * jum 1 = ot_period_runs 2, rerun_count 1)
  ('209902', 'REG31-MATCH',    'O31-2', 'OT31-MULTI',  'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 1, true,  0, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:2'),
  ('209902', 'REG31-MATCH',    'O31-2', 'OT31-MULTI',  'T31_GLU',  'T31||B', '', 'Analyzer 31B', 'Glukosa 31', 1, 1, true,  1, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:2'),
  -- 3) Single-row matched dengan rerun jum=2
  ('209902', 'REG31-MATCH',    'O31-3', 'OT31-MATCH2', 'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 2, 2, true,  1, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:3'),
  -- 4) Order mismatch (ada di worklist_header, tidak ada tindakan)
  ('209902', 'REG31-MISMATCH', 'O31-4', 'OT31-MISM',   'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 1, true,  0, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:4'),
  -- 5) Unregistered no-patient
  ('209902', NULL,             'O31-5', 'OT31-UNREG',  'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 0, false, 0, 'PATIENT', false, '',  '',      'CSUSER', 'R1:5'),
  -- 6) Unvalidated on instrument
  ('209902', 'REG31-MATCH',    'O31-6', 'OT31-UNVAL',  'T31_GLU',  'T31||A', '', 'Analyzer 31A', 'Glukosa 31', 1, 0, false, 0, 'PATIENT', true,  '1', 'SIMRS', 'ANALIS', 'R1:6'),
  -- 7) Non-billable calculated
  ('209902', 'REG31-MATCH',    'O31-7', 'OT31-CALC',   'T31_CALC', 'T31||A', '', 'Analyzer 31A', 'Kalkulasi 31', 1, 1, true, 0, 'PATIENT', true, '1', 'SIMRS', 'ANALIS', 'R1:7');

DO $$
DECLARE
  v_first_p   varchar(6);
  v_multi_cnt bigint;
  v_st        text;
  v_bill      boolean;
  v_rr        bigint;
  v_rep       bigint;
  v_runs      bigint;
  v_matched   bigint;
  v_excl      bigint;
  v_cnt       bigint;
BEGIN
  -- 1. Verifikasi trigger INSERT mengisi cprr_multi_period_rot & cprr_multi_row_rot
  SELECT first_billed_periode INTO v_first_p
  FROM lis.cprr_multi_period_rot
  WHERE r_order_tests = 'OT31-DUP';
  ASSERT v_first_p = '209901', format('Expected first_billed_periode=209901, got %s', v_first_p);

  SELECT ot_period_runs INTO v_multi_cnt
  FROM lis.cprr_multi_row_rot
  WHERE periode = '209902' AND r_order_tests = 'OT31-MULTI';
  ASSERT v_multi_cnt = 2, format('Expected ot_period_runs=2 for OT31-MULTI, got %s', v_multi_cnt);

  -- 2. Verifikasi trigger UPDATE saat 209901 diubah ke unvalidated -> first_billed jadi 209902
  UPDATE lis.infinity_test_recap
  SET has_validated = false
  WHERE periode = '209901' AND r_order_tests = 'OT31-DUP';

  SELECT first_billed_periode INTO v_first_p
  FROM lis.cprr_multi_period_rot
  WHERE r_order_tests = 'OT31-DUP';
  ASSERT v_first_p = '209902', format('Expected updated first_billed_periode=209902, got %s', v_first_p);

  -- Kembalikan ke validated=true
  UPDATE lis.infinity_test_recap
  SET has_validated = true
  WHERE periode = '209901' AND r_order_tests = 'OT31-DUP';

  -- 3. Verifikasi trigger DELETE menghapus multi_row lalu INSERT mengembalikan
  DELETE FROM lis.infinity_test_recap
  WHERE periode = '209902' AND r_order_tests = 'OT31-MULTI' AND instrument_id = 'T31||B';

  SELECT COUNT(*) INTO v_cnt
  FROM lis.cprr_multi_row_rot
  WHERE periode = '209902' AND r_order_tests = 'OT31-MULTI';
  ASSERT v_cnt = 0, format('Expected 0 rows in cprr_multi_row_rot after delete, got %s', v_cnt);

  INSERT INTO lis.infinity_test_recap (
    periode, ext_sample_id, r_orders, r_order_tests, r_tests,
    instrument_id, work_unit, instrument_name, test_name,
    jum, validated_runs, has_validated, rerun_flag_runs, sample_class,
    has_patient, host_id, order_origin, register_user, rack_info
  )
  VALUES (
    '209902', 'REG31-MATCH', 'O31-2', 'OT31-MULTI', 'T31_GLU',
    'T31||B', '', 'Analyzer 31B', 'Glukosa 31',
    1, 1, true, 1, 'PATIENT', true, '1', 'SIMRS', 'ANALIS', 'R1:2'
  );

  SELECT ot_period_runs INTO v_multi_cnt
  FROM lis.cprr_multi_row_rot
  WHERE periode = '209902' AND r_order_tests = 'OT31-MULTI';
  ASSERT v_multi_cnt = 2, format('Expected restored ot_period_runs=2, got %s', v_multi_cnt);

  -- 4. Verifikasi view v_infinity_recap_reconcile
  SELECT reconcile_status, is_billable_reportable
    INTO v_st, v_bill
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209902' AND r_order_tests = 'OT31-DUP';
  ASSERT v_st = 'DUPLICATE_PREV_PERIOD' AND v_bill = false,
    format('Expected DUPLICATE_PREV_PERIOD/false for OT31-DUP, got %s/%s', v_st, v_bill);

  SELECT MAX(rerun_count) INTO v_rr
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209902' AND r_order_tests = 'OT31-MULTI';
  ASSERT v_rr = 1, format('Expected rerun_count=1 for OT31-MULTI, got %s', v_rr);

  -- 5. Verifikasi KPI, Group, Reagent, Detail, QC/Cal
  -- Reportable di 209902 T031_GRP: OT31-MULTI (2 runs, 1 rerun), OT31-MATCH2 (2 runs, 1 rerun), OT31-MISM (1 run, 0 rerun) => 3 reportable, 5 runs, 2 matched, 2 rerun
  SELECT total_reportable_tests, total_runs, matched_tests, total_rerun_count
    INTO v_rep, v_runs, v_matched, v_rr
  FROM lis.fn_cprr_monthly_kpi('209902', '', 'T031_GRP');
  ASSERT v_rep = 3 AND v_runs = 5 AND v_matched = 2 AND v_rr = 2,
    format('KPI mismatch: rep=%s runs=%s matched=%s rr=%s', v_rep, v_runs, v_matched, v_rr);

  SELECT reportable_tests, total_runs, total_rerun_count
    INTO v_rep, v_runs, v_rr
  FROM lis.fn_cprr_monthly_by_group('209902')
  WHERE group_code = 'T031_GRP';
  ASSERT v_rep = 3 AND v_runs = 5 AND v_rr = 2,
    format('Group mismatch: rep=%s runs=%s rr=%s', v_rep, v_runs, v_rr);

  SELECT reportable_tests, total_runs, matched_tests, rerun_count
    INTO v_rep, v_runs, v_matched, v_rr
  FROM lis.fn_cprr_monthly_by_reagent('209902', '', 'T031_GRP')
  WHERE reagent_code = 'RG31-GLU';
  ASSERT v_rep = 3 AND v_runs = 5 AND v_matched = 2 AND v_rr = 2,
    format('Reagent mismatch: rep=%s runs=%s matched=%s rr=%s', v_rep, v_runs, v_matched, v_rr);

  SELECT COALESCE(SUM(reportable_tests), 0), COALESCE(SUM(total_runs), 0)
    INTO v_rep, v_runs
  FROM lis.fn_cprr_monthly_detail('209902', '', '', '', 'T031_GRP');
  ASSERT v_rep = 3 AND v_runs = 5,
    format('Detail mismatch: rep=%s runs=%s', v_rep, v_runs);

  -- 6. Verifikasi fn_cprr_audit_rows pada semua 6 scope
  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'ALL', '', 'T031_GRP', 100);
  ASSERT v_cnt = 8, format('Expected 8 rows in audit ALL (3 rerun + 1 mism + 1 dup + 1 unreg + 1 unval + 1 calc), got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'UNMATCHED_BILLABLE', '', 'T031_GRP', 100);
  ASSERT v_cnt = 1, format('Expected 1 row in audit UNMATCHED_BILLABLE (OT31-MISM), got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'RERUN_ONLY', '', 'T031_GRP', 100);
  ASSERT v_cnt = 3, format('Expected 3 rows in audit RERUN_ONLY (2 OT31-MULTI + 1 OT31-MATCH2), got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'NON_BILLABLE', '', 'T031_GRP', 100);
  ASSERT v_cnt = 4, format('Expected 4 rows in audit NON_BILLABLE (DUP, UNREG, UNVAL, CALC), got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'UNREGISTERED_NO_PATIENT', '', 'T031_GRP', 100);
  ASSERT v_cnt = 1, format('Expected 1 row in audit UNREGISTERED_NO_PATIENT, got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_cprr_audit_rows('209902', 'UNVALIDATED_INST', '', 'T031_GRP', 100);
  ASSERT v_cnt = 1, format('Expected 1 row in audit UNVALIDATED_INST, got %s', v_cnt);

  -- 7. Verifikasi fn_cprr_monthly_qc_cal_detail tidak error
  PERFORM * FROM lis.fn_cprr_monthly_qc_cal_detail('209902', '', 'T031_GRP');

  -- 8. Verifikasi fn_simrs_monthly_orders_by_kd
  SELECT order_cnt INTO v_cnt FROM lis.fn_simrs_monthly_orders_by_kd('209902') WHERE kd_tindakan = 'KT31GLU';
  ASSERT v_cnt = 1, format('Expected simrs order_cnt=1 for KT31GLU in 209902, got %s', v_cnt);

  RAISE NOTICE 'PASS 0031_optimize_cprr_large_dataset_test: all trigger, parity, and audit scope tests passed!';
END $$;

ROLLBACK;
