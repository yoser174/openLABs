-- 0028_cprr_governance_bpk_fairness_test.sql
-- Uji lengkap seluruh fitur keadilan & tata kelola BPK/Legal (migration 0028).

BEGIN;

INSERT INTO lis.infinity_instrument_group (
  group_code, group_name, vendor_name, rerun_threshold_pct, qc_overhead_warn_pct,
  monthly_min_volume, contract_no, contract_period, ppn_mode, ppn_pct, sort_order
)
VALUES (
  'T028_ROCHE', 'Test Kimia 0028', 'Roche Legal', 5.00, 15.00,
  15, 'PKS/2026/028', '2026-2029', 'EXCLUDE_PPN', 11.00, 992
)
ON CONFLICT (group_code) DO UPDATE SET
  group_name = EXCLUDED.group_name,
  vendor_name = EXCLUDED.vendor_name,
  rerun_threshold_pct = EXCLUDED.rerun_threshold_pct,
  qc_overhead_warn_pct = EXCLUDED.qc_overhead_warn_pct,
  monthly_min_volume = EXCLUDED.monthly_min_volume,
  contract_no = EXCLUDED.contract_no,
  contract_period = EXCLUDED.contract_period,
  ppn_mode = EXCLUDED.ppn_mode,
  ppn_pct = EXCLUDED.ppn_pct;

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id)
VALUES (
  'T28||1',
  'Cobas c502 T28',
  (SELECT id FROM lis.infinity_instrument_group WHERE group_code = 'T028_ROCHE')
)
ON CONFLICT (instrument_id) DO UPDATE SET
  instrument_name = EXCLUDED.instrument_name,
  group_id = EXCLUDED.group_id;

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, unit_cost,
  is_calculated, is_billable, is_manual_kit, panel_billing_mode, panel_group_code, tests_per_bottle
)
VALUES
  ('T28_GLUC',    'Glukosa T28',         'RG28-GLUC', 'Reagen Glukosa 28', 10000.00, false, true, false, 'PER_TEST', NULL, 100),
  ('T28_MAN_NON', 'Urin Mikro Manual',   'RG28-MAN',  'Manual Tanpa Alat',  5000.00, false, true, false, 'PER_TEST', NULL, 0),
  ('T28_MAN_KIT', 'Rapid Antigen Kit',   'RG28-KIT',  'Kit Manual Resmi',  25000.00, false, true, true,  'PER_TEST', NULL, 0),
  ('T28_HB',      'Hemoglobin (Anchor)', 'RG28-CBC',  'Paket CBC DL',      30000.00, false, true, false, 'PANEL_ANCHOR', 'CBC_DL', 0),
  ('T28_MCV',     'MCV (Member Panel)',  'RG28-CBC',  'Paket CBC DL',      15000.00, false, true, false, 'PANEL_MEMBER_INCLUDED', 'CBC_DL', 0)
ON CONFLICT (r_tests) DO UPDATE SET
  test_name = EXCLUDED.test_name,
  reagent_code = EXCLUDED.reagent_code,
  reagent_name = EXCLUDED.reagent_name,
  unit_cost = EXCLUDED.unit_cost,
  is_calculated = EXCLUDED.is_calculated,
  is_billable = EXCLUDED.is_billable,
  is_manual_kit = EXCLUDED.is_manual_kit,
  panel_billing_mode = EXCLUDED.panel_billing_mode,
  panel_group_code = EXCLUDED.panel_group_code,
  tests_per_bottle = EXCLUDED.tests_per_bottle;

INSERT INTO lis.infinity_instrument_test_map (instrument_id, r_tests, source, is_active)
VALUES
  ('T28||1', 'T28_GLUC', 'MANUAL', true),
  ('T28||1', 'T28_HB',   'MANUAL', true),
  ('T28||1', 'T28_MCV',  'MANUAL', true)
ON CONFLICT (instrument_id, r_tests) DO NOTHING;

-- Pasien:
-- 1) 8x Glukosa di alat (1 di antaranya rerun 2x) -> reportable=8, total_runs=9, raw_rerun=1
-- 2) 1x Manual tanpa alat, BUKAN manual kit -> MANUAL_NO_INSTRUMENT (non-billable!)
-- 3) 1x Manual tanpa alat, is_manual_kit=true -> billable!
-- 4) 1x CBC Anchor (T28_HB) + 1x CBC Member (T28_MCV) -> Anchor=1 reportable, Member=PANEL_INCLUDED!
-- Total Reportable = 8 + 1 + 1 = 10 (< min_volume 15 -> shortfall = 5)
--Total cost DPP = 8*10000 + 1*25000 + 1*30000 = 135.000 (1 rerun masuk free quota? FLOOR(10*5%)=0, jadi 1 excess=10000 -> total DPP=145.000!)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, module_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, manual_runs
)
SELECT
  '209805', 'S28-' || g::text, 'O28-' || g::text, 'OT28-G' || g::text, 'T28_GLUC',
  'T28||1', 'T28||1||c502', '', 'Cobas c502 T28', 'Glukosa T28',
  CASE WHEN g = 1 THEN 2 ELSE 1 END,
  CASE WHEN g = 1 THEN 2 ELSE 1 END,
  true, CASE WHEN g = 1 THEN 1 ELSE 0 END, 'PATIENT', 0
FROM generate_series(1, 8) g;

INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, manual_runs
)
VALUES
  ('209805', 'S28-M1', 'O28-M1', 'OT28-MAN-NON', 'T28_MAN_NON', '', '', 'Manual / Tanpa Alat', 'Urin Mikro Manual', 1, 1, true, 0, 'PATIENT', 1),
  ('209805', 'S28-M2', 'O28-M2', 'OT28-MAN-KIT', 'T28_MAN_KIT', '', '', 'Manual / Tanpa Alat', 'Rapid Antigen Kit', 1, 1, true, 0, 'PATIENT', 1),
  ('209805', 'S28-P1', 'O28-P1', 'OT28-HB',      'T28_HB',      'T28||1', '', 'Cobas c502 T28', 'Hemoglobin (Anchor)', 1, 1, true, 0, 'PATIENT', 0),
  ('209805', 'S28-P1', 'O28-P1', 'OT28-MCV',     'T28_MCV',     'T28||1', '', 'Cobas c502 T28', 'MCV (Member Panel)', 1, 1, true, 0, 'PATIENT', 0);

-- Native QC 2 run -> qc_cal_overhead_pct = 2/10 = 20% (> 15% warn -> alert!)
INSERT INTO lis.infinity_qc_cal_recap (
  periode, instrument_id, module_id, work_unit, r_tests, run_type, control_name, run_count
)
VALUES ('209805', 'T28||1', 'T28||1||c502', '', 'T28_GLUC', 'QC', 'PCCC1', 2);

-- Botol habis 1 (kapasitas 100 tes) -> patient_runs=9 + qc=2 = 11 -> yield = 11.00%
INSERT INTO lis.infinity_reagent_bottle_recap (
  periode, instrument_id, module_id, r_tests, bottles_loaded, bottles_discarded, distinct_lots, lot_numbers
)
VALUES ('209805', 'T28||1', 'T28||1||c502', 'T28_GLUC', 1, 1, 1, 'LOT-28X');

DO $$
DECLARE
  v_st      text;
  v_bill    boolean;
  v_kpi     RECORD;
  v_grp     RECORD;
  v_qcd     RECORD;
  v_bar     RECORD;
  v_ok      boolean;
  v_blocked boolean;
  v_hash1   text;
  v_log_cnt integer;
BEGIN
  -- Test 1: Manual no-instrument guard (B1)
  SELECT reconcile_status, is_billable_reportable INTO v_st, v_bill
  FROM lis.v_infinity_recap_reconcile WHERE periode = '209805' AND r_order_tests = 'OT28-MAN-NON';
  ASSERT v_st = 'MANUAL_NO_INSTRUMENT' AND v_bill = false,
    format('Expected MANUAL_NO_INSTRUMENT / false, got %s / %s', v_st, v_bill);

  SELECT is_billable_reportable INTO v_bill
  FROM lis.v_infinity_recap_reconcile WHERE periode = '209805' AND r_order_tests = 'OT28-MAN-KIT';
  ASSERT v_bill = true, 'Official manual kit harus tetap billable';

  -- Test 2: Panel Billing Mode (B2)
  SELECT is_billable_reportable INTO v_bill
  FROM lis.v_infinity_recap_reconcile WHERE periode = '209805' AND r_order_tests = 'OT28-HB';
  ASSERT v_bill = true, 'PANEL_ANCHOR harus billable';

  SELECT reconcile_status, is_billable_reportable INTO v_st, v_bill
  FROM lis.v_infinity_recap_reconcile WHERE periode = '209805' AND r_order_tests = 'OT28-MCV';
  ASSERT v_st = 'PANEL_INCLUDED' AND v_bill = false,
    format('Expected PANEL_INCLUDED / false, got %s / %s', v_st, v_bill);

  -- Test 3: KPI Live (PPN 11% + Min Volume Shortfall)
  -- (Catatan: MANUAL_KIT test tanpa map instrument terhitung saat filter T028_ROCHE? T28_MAN_KIT ada di grup __UNGROUPED__ karena instrument_id='', jadi pada T028_ROCHE reportable=9: 8 Glukosa + 1 HB!)
  SELECT * INTO v_kpi FROM lis.fn_cprr_monthly_kpi('209805', '', 'T028_ROCHE');
  ASSERT v_kpi.total_reportable_tests = 9,
    format('Expected reportable=9 for T028_ROCHE, got %s', v_kpi.total_reportable_tests);
  ASSERT v_kpi.monthly_min_volume = 15 AND v_kpi.min_volume_shortfall = 6,
    format('Expected min_vol=15 shortfall=6, got %s/%s', v_kpi.monthly_min_volume, v_kpi.min_volume_shortfall);
  ASSERT v_kpi.contract_no = 'PKS/2026/028' AND v_kpi.ppn_mode = 'EXCLUDE_PPN',
    format('Expected PKS & EXCLUDE_PPN, got %s / %s', v_kpi.contract_no, v_kpi.ppn_mode);
  -- DPP = 8*10000 + 1*30000 + 1 excess*10000 = 120000; PPN 11% = 13200; Grand total = 133200
  ASSERT v_kpi.est_total_billable_cost = 120000.00 AND v_kpi.est_ppn_amount = 13200.00 AND v_kpi.est_grand_total_cost = 133200.00,
    format('Expected cost 120000/13200/133200, got %s/%s/%s', v_kpi.est_total_billable_cost, v_kpi.est_ppn_amount, v_kpi.est_grand_total_cost);

  -- Test 4: Group QC Alert & Yield % (C3 + C4)
  SELECT * INTO v_grp FROM lis.fn_cprr_monthly_by_group('209805') WHERE group_code = 'T028_ROCHE';
  ASSERT v_grp.qc_overhead_alert = true, 'Expected qc_overhead_alert=true (2/9 = 22.22% > 15%)';

  SELECT * INTO v_qcd FROM lis.fn_cprr_monthly_qc_cal_detail('209805', '', 'T028_ROCHE');
  ASSERT v_qcd.tests_per_bottle = 100 AND v_qcd.est_bottle_capacity = 100 AND v_qcd.reagent_yield_pct = 11.00,
    format('Expected yield 11.00%% (9 pat + 2 qc / 100), got %s%%', v_qcd.reagent_yield_pct);

  -- Test 5: Adjustment wajib Ticket FSE (C2) & Append-Only Audit Log
  v_blocked := false;
  BEGIN
    PERFORM lis.fn_cprr_apply_adjustment('209805', 'OT28-G1', 'VENDOR_FAULT_RERUN', 0, 'Error pompa', '', 'tester', 8);
  EXCEPTION WHEN OTHERS THEN
    v_blocked := true;
  END;
  ASSERT v_blocked, 'VENDOR_FAULT_RERUN tanpa no. tiket FSE harus ditolak';

  SELECT lis.fn_cprr_apply_adjustment('209805', 'OT28-G1', 'VENDOR_FAULT_RERUN', 0, 'Reagen bubble error', 'FSE-2026-099', 'tester', 8) INTO v_ok;
  ASSERT v_ok = true, 'Expected apply adjustment with ticket_ref to succeed';

  -- Verifikasi lis_app tidak boleh DELETE audit log!
  v_blocked := false;
  BEGIN
    DELETE FROM lis.cprr_audit_log WHERE periode = '209805';
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := true;
  END;
  ASSERT v_blocked, 'lis_app tidak boleh diberi izin DELETE pada cprr_audit_log';

  -- Test 6: Frozen BAR Snapshot tidak berubah walau master tarif berubah! (B3)
  SELECT * INTO v_bar FROM lis.fn_cprr_lock_period('209805', 'T028_ROCHE', 'admin_lab', 'Ka Lab', 'FSE Roche', 'Lock resmi BPK', 2);
  SELECT * INTO v_kpi FROM lis.fn_cprr_monthly_kpi_effective('209805', '', 'T028_ROCHE');
  ASSERT v_kpi.is_from_snapshot = true AND v_kpi.est_grand_total_cost = 122100.00,
    format('Expected frozen grand total 122100.00 (karena rerun OT28-G1 di-exempt), got %s (snap=%s)', v_kpi.est_grand_total_cost, v_kpi.is_from_snapshot);
  v_hash1 := v_kpi.snapshot_hash;

  -- Mutasi harga live menjadi 999999!
  UPDATE lis.infinity_test_master SET unit_cost = 999999.00 WHERE r_tests = 'T28_GLUC';

  -- Effective harus tetap mengembalikan angka frozen 122100.00!
  SELECT * INTO v_kpi FROM lis.fn_cprr_monthly_kpi_effective('209805', '', 'T028_ROCHE');
  ASSERT v_kpi.is_from_snapshot = true AND v_kpi.est_grand_total_cost = 122100.00 AND v_kpi.snapshot_hash = v_hash1,
    format('Snapshot beku tidak boleh berubah meski master harga diubah! got %s', v_kpi.est_grand_total_cost);

  -- Test 7: Segregation of Duties pada Unlock BAR (D1)
  v_blocked := false;
  BEGIN
    PERFORM lis.fn_cprr_unlock_period('209805', 'T028_ROCHE', 'staff_lab', 'Revisi data', 8);
  EXCEPTION WHEN OTHERS THEN
    v_blocked := true;
  END;
  ASSERT v_blocked, 'Non-Admin (profile 8) harus ditolak membuka kunci BAR';

  v_blocked := false;
  BEGIN
    PERFORM lis.fn_cprr_unlock_period('209805', 'T028_ROCHE', 'admin_spv', 'ok', 2);
  EXCEPTION WHEN OTHERS THEN
    v_blocked := true;
  END;
  ASSERT v_blocked, 'Alasan unlock < 5 karakter harus ditolak';

  SELECT lis.fn_cprr_unlock_period('209805', 'T028_ROCHE', 'admin_spv', 'Revisi berdasarkan berita acara addendum', 2) INTO v_ok;
  ASSERT v_ok = true, 'Admin dengan alasan sah harus bisa membuka kunci BAR';

  SELECT COUNT(*) INTO v_log_cnt FROM lis.cprr_audit_log WHERE periode = '209805';
  ASSERT v_log_cnt >= 3, format('Expected >= 3 audit log rows (ADJ_SET, BAR_LOCK, BAR_UNLOCK), got %s', v_log_cnt);

  RAISE NOTICE 'PASS 0028_cprr_governance_bpk_fairness_test: all 7 governance & fairness tests passed!';
END $$;

ROLLBACK;
