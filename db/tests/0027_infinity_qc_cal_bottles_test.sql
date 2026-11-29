-- 0027_infinity_qc_cal_bottles_test.sql
-- Verifikasi integrasi native QC/Kalibrasi (tqcResults), Botol Reagen (tqcBottles),
-- dan pengayaan tResults tanpa mempengaruhi tagihan pasien CPRR.

BEGIN;

INSERT INTO lis.infinity_instrument_group (group_code, group_name, vendor_name, rerun_threshold_pct, sort_order)
VALUES ('T027_ROCHE', 'Test Kimia 0027', 'Roche Test', 5.00, 991)
ON CONFLICT (group_code) DO UPDATE SET
  group_name = EXCLUDED.group_name,
  vendor_name = EXCLUDED.vendor_name,
  rerun_threshold_pct = EXCLUDED.rerun_threshold_pct;

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id)
VALUES (
  'T27||1',
  'Cobas Pro T27',
  (SELECT id FROM lis.infinity_instrument_group WHERE group_code = 'T027_ROCHE')
)
ON CONFLICT (instrument_id) DO UPDATE SET
  instrument_name = EXCLUDED.instrument_name,
  group_id = EXCLUDED.group_id;

INSERT INTO lis.infinity_instrument_module (module_id, instrument_id, module_code, description)
VALUES ('T27||1||c502-1', 'T27||1', 'c502-1', 'Cobas c502 Module 1')
ON CONFLICT (module_id) DO UPDATE SET
  instrument_id = EXCLUDED.instrument_id,
  module_code = EXCLUDED.module_code,
  description = EXCLUDED.description;

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, unit_cost,
  is_calculated, is_billable, infinity_test_use
)
VALUES
  ('T27_GLUC', 'Glukosa T27', 'RG27-GLUC', 'Reagen Glukosa T27', 10000.00, false, true, 1),
  ('T27_DL',   'Darah Lengkap Header', NULL, NULL, 0.00, true, false, 2)
ON CONFLICT (r_tests) DO UPDATE SET
  test_name = EXCLUDED.test_name,
  reagent_code = EXCLUDED.reagent_code,
  reagent_name = EXCLUDED.reagent_name,
  unit_cost = EXCLUDED.unit_cost,
  is_calculated = EXCLUDED.is_calculated,
  is_billable = EXCLUDED.is_billable,
  infinity_test_use = EXCLUDED.infinity_test_use;

-- 10 order pasien tervalidasi (reportable = 10, total_runs = 10, rerun = 0, billable = 10)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class,
  module_id, dilution_runs, manual_runs, reagent_lot, is_stat
)
SELECT
  '209804',
  '20980400' || g::text,
  'O27-' || g::text,
  'OT27-' || g::text,
  'T27_GLUC',
  'T27||1',
  '',
  'Cobas Pro T27',
  'Glukosa T27',
  1, 1, true, 0, 'PATIENT',
  'T27||1||c502-1', CASE WHEN g = 1 THEN 1 ELSE 0 END, 0, 'LOT-27A', (g = 2)
FROM generate_series(1, 10) g;

-- Native QC (6 runs) & Kalibrasi (4 runs) pada tqcResults -> TIDAK boleh masuk tagihan pasien!
INSERT INTO lis.infinity_qc_cal_recap (
  periode, instrument_id, module_id, work_unit, r_tests,
  run_type, control_name, run_count, manual_runs, alarm_runs
)
VALUES
  ('209804', 'T27||1', 'T27||1||c502-1', '', 'T27_GLUC', 'QC', 'PCCC1', 4, 0, 1),
  ('209804', 'T27||1', 'T27||1||c502-1', '', 'T27_GLUC', 'QC', 'PCCC2', 2, 1, 0),
  ('209804', 'T27||1', 'T27||1||c502-1', '', 'T27_GLUC', 'CALIBRATOR', 'CFAS', 4, 0, 0);

-- Tracking botol reagen fisik (tqcBottles): 2 dipasang, 1 habis
INSERT INTO lis.infinity_reagent_bottle_recap (
  periode, instrument_id, module_id, r_tests,
  bottles_loaded, bottles_discarded, distinct_lots, lot_numbers
)
VALUES (
  '209804', 'T27||1', 'T27||1||c502-1', 'T27_GLUC',
  2, 1, 2, 'LOT-27A, LOT-27B'
);

DO $$
DECLARE
  v_kpi RECORD;
  v_grp RECORD;
  v_reg RECORD;
  v_qcd RECORD;
  v_mod text;
  v_lot text;
  v_dil integer;
  v_stat boolean;
BEGIN
  -- 1. KPI check
  SELECT * INTO v_kpi
  FROM lis.fn_cprr_monthly_kpi('209804', '', 'T027_ROCHE');

  ASSERT v_kpi.total_reportable_tests = 10,
    format('Reportable harus 10 (tidak tercemar QC/Cal), got %s', v_kpi.total_reportable_tests);
  ASSERT v_kpi.total_billable_tests = 10,
    format('Total billable harus 10, got %s', v_kpi.total_billable_tests);
  ASSERT v_kpi.qc_runs = 6,
    format('Expected qc_runs=6, got %s', v_kpi.qc_runs);
  ASSERT v_kpi.cal_runs = 4,
    format('Expected cal_runs=4, got %s', v_kpi.cal_runs);
  ASSERT v_kpi.qc_cal_runs = 10,
    format('Expected qc_cal_runs=10, got %s', v_kpi.qc_cal_runs);
  ASSERT v_kpi.qc_cal_overhead_pct = 100.00,
    format('Expected qc_cal_overhead_pct=100.00, got %s', v_kpi.qc_cal_overhead_pct);
  ASSERT v_kpi.bottles_loaded = 2 AND v_kpi.bottles_discarded = 1,
    format('Expected bottles 2/1, got %s/%s', v_kpi.bottles_loaded, v_kpi.bottles_discarded);

  -- 2. Group breakdown check
  SELECT * INTO v_grp
  FROM lis.fn_cprr_monthly_by_group('209804')
  WHERE group_code = 'T027_ROCHE';

  ASSERT v_grp.reportable_tests = 10 AND v_grp.qc_runs = 6 AND v_grp.cal_runs = 4 AND v_grp.qc_cal_runs = 10,
    format('Group breakdown mismatch: rep=%s qc=%s cal=%s total=%s', v_grp.reportable_tests, v_grp.qc_runs, v_grp.cal_runs, v_grp.qc_cal_runs);
  ASSERT v_grp.bottles_loaded = 2 AND v_grp.bottles_discarded = 1,
    format('Group bottles mismatch: %s/%s', v_grp.bottles_loaded, v_grp.bottles_discarded);

  -- 3. Reagent breakdown check
  SELECT * INTO v_reg
  FROM lis.fn_cprr_monthly_by_reagent('209804', '', 'T027_ROCHE')
  WHERE reagent_code = 'RG27-GLUC';

  ASSERT v_reg.reportable_tests = 10 AND v_reg.qc_runs = 6 AND v_reg.cal_runs = 4 AND v_reg.qc_cal_runs = 10,
    format('Reagent breakdown mismatch: rep=%s qc=%s cal=%s', v_reg.reportable_tests, v_reg.qc_runs, v_reg.cal_runs);
  ASSERT v_reg.bottles_loaded = 2 AND v_reg.bottles_discarded = 1,
    format('Reagent bottles mismatch: %s/%s', v_reg.bottles_loaded, v_reg.bottles_discarded);

  -- 4. Detail QC/Cal & Bottles function check
  SELECT * INTO v_qcd
  FROM lis.fn_cprr_monthly_qc_cal_detail('209804', '', 'T027_ROCHE');

  ASSERT v_qcd.qc_runs = 6 AND v_qcd.cal_runs = 4 AND v_qcd.total_qc_cal_runs = 10,
    format('QC/Cal detail mismatch: qc=%s cal=%s tot=%s', v_qcd.qc_runs, v_qcd.cal_runs, v_qcd.total_qc_cal_runs);
  ASSERT v_qcd.manual_runs = 1 AND v_qcd.alarm_runs = 1,
    format('Expected manual=1 alarm=1, got %s/%s', v_qcd.manual_runs, v_qcd.alarm_runs);
  ASSERT POSITION('PCCC1' IN v_qcd.control_names) > 0 AND POSITION('CFAS' IN v_qcd.control_names) > 0,
    format('Expected PCCC1 and CFAS in control_names, got %s', v_qcd.control_names);
  ASSERT v_qcd.bottles_loaded = 2 AND v_qcd.bottles_discarded = 1 AND v_qcd.distinct_lots = 2,
    format('Expected bottle detail 2/1/2, got %s/%s/%s', v_qcd.bottles_loaded, v_qcd.bottles_discarded, v_qcd.distinct_lots);

  -- 5. View enrichment columns check
  SELECT module_id, dilution_runs, reagent_lot, is_stat
    INTO v_mod, v_dil, v_lot, v_stat
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209804' AND r_order_tests = 'OT27-1';

  ASSERT v_mod = 'T27||1||c502-1' AND v_dil = 1 AND v_lot = 'LOT-27A' AND v_stat = false,
    format('View enrichment mismatch: mod=%s dil=%s lot=%s stat=%s', v_mod, v_dil, v_lot, v_stat);

  RAISE NOTICE 'PASS 0027_infinity_qc_cal_bottles_test: all assertions succeeded';
END $$;

ROLLBACK;
