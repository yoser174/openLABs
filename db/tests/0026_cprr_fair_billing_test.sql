-- 0026_cprr_fair_billing_test.sql
-- Uji komprehensif (ROLLBACK) standar CPRR adil & akurat (migrasi 0026):
--   1) Batas tepat 5.00% -> 0 excess; 5.20% -> excess 1 (vs rumus lama 4.94% yang merugikan vendor)
--   2) Tes kalkulasi (is_calculated=true, qty=0) & unvalidated tidak ditagih
--   3) Override VERIFIED_CITO_BILLABLE tetap masuk tagihan
--   4) Sampel QC & Kalibrator tidak masuk reportable, tercatat terpisah di qc_cal_runs
--   5) Vendor-fault rerun (full & partial exempt) mengurangi chargeable rerun & excess
--   6) Anti double-billing lintas bulan (validated bulan lalu -> blok bulan ini; unval bulan lalu -> tagih saat valid)
--   7) Anti double-count lintas WorkUnit/Alat untuk 1 r_order_tests
--   8) Isolasi per Group/Vendor via fn_cprr_monthly_by_group + estimasi Rupiah
--   9) Eksklusi order SIMRS batal/rujuk keluar & perbaikan simrs_gap = reportable - simrs_order_cnt
--  10) Period Lock & Unlock BAR snapshot immutable

BEGIN;

SET search_path TO lis, public;

DELETE FROM lis.cprr_period_lock WHERE periode IN ('209810', '209811');
DELETE FROM lis.cprr_reconcile_adjustment WHERE periode IN ('209810', '209811');
DELETE FROM lis.infinity_test_recap WHERE periode IN ('209810', '209811');
DELETE FROM lis.worklist_tindakan WHERE no_pendaftaran LIKE 'P26_%';
DELETE FROM lis.worklist_header WHERE no_pendaftaran LIKE 'P26_%';
DELETE FROM lis.order_detail WHERE test_kode LIKE 'KD26%';
DELETE FROM lis.order_header WHERE nomor LIKE 'OH26_%';
DELETE FROM lis.test_infinity_map WHERE r_tests LIKE 'INF26_%';
DELETE FROM lis.infinity_test_master WHERE r_tests LIKE 'INF26_%';
DELETE FROM lis.infinity_workunit_master WHERE work_unit LIKE 'WU26_%';
DELETE FROM lis.infinity_instrument_master WHERE instrument_id LIKE 'INST26_%';
DELETE FROM lis.infinity_instrument_group WHERE group_code LIKE 'GRP26_%';

INSERT INTO lis.infinity_instrument_group (
  group_code, group_name, vendor_name, sort_order, rerun_threshold_pct, qc_overhead_warn_pct
)
VALUES
  ('GRP26_KIMIA', 'Kimia Uji 26', 'Vendor Kimia', 95, 5.00, 15.00),
  ('GRP26_IMUN',  'Imun Uji 26',  'Vendor Imun',  96, 5.00, 20.00);

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST26_K', 'Cobas c503 Uji 26', id, true FROM lis.infinity_instrument_group WHERE group_code = 'GRP26_KIMIA';

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST26_I', 'Cobas e801 Uji 26', id, true FROM lis.infinity_instrument_group WHERE group_code = 'GRP26_IMUN';

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, reagent_per_test,
  unit_cost, is_calculated, is_billable, source, is_active
)
VALUES
  ('INF26_GLU',  'GLUC3 Uji 26',  'RG26_GLU', 'GLUC3 Kit',   1.000,  10000.00, false, true,  'MANUAL', true),
  ('INF26_EGFR', 'eGFR Calc 26',  'CALC',     'Calculated',  0.000,  15000.00, true,  false, 'MANUAL', true),
  ('INF26_TSH',  'TSH Imun 26',   'RG26_TSH', 'TSH Kit',     1.000, 100000.00, false, true,  'MANUAL', true);

INSERT INTO lis.test (
  id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
  flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
  aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
  flg_confidential, organisasi_id
)
VALUES
  ('TST26_GLU', 0, 0, 'KD26GLU', 'Glukosa 26', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1),
  ('TST26_TSH', 0, 0, 'KD26TSH', 'TSH 26',     0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1)
ON CONFLICT (id) DO NOTHING;

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
VALUES
  ('TST26_GLU', 'INF26_GLU', 'ACTIVE', 'MANUAL', true),
  ('TST26_TSH', 'INF26_TSH', 'ACTIVE', 'MANUAL', true);

-- ============================================================================
-- Periode 209810:
--   - GRP26_KIMIA: 98 normal validated GLUC3 (5 dari mereka jum=2? Buat 97 single + 1 split WorkUnit + 1 unval + 1 CITO)
--     Mari hitung presisi:
--       97 single validated (jum=1, raw_rerun=0)
--       1  split across 2 WorkUnit (jum=1 di WU26_A, jum=2 di WU26_B -> ot_runs=3, reportable=1, raw_rerun=2)
--       1  validated single? Jadikan total reportable GRP26_KIMIA = 100 dengan total raw_rerun = 5!
--          Rinciannya: 95 single validated (jum=1) + 4 double validated (jum=2) + 1 split (WU_A=1, WU_B=1 -> ot_runs=2, rerun=1)
--          => reportable = 95 + 4 + 1 = 100; total_runs = 95 + 8 + 2 = 105; raw_rerun = 4 + 1 = 5; rerun_pct = 5/100 = 5.00%; excess = 0!
--       + 10 eGFR kalkulasi (has_validated=true, sample_class='PATIENT', is_calculated=true -> excluded!)
--       + 1 unvalidated empty result (OT26_UNVAL, has_validated=false -> excluded!)
--       + 2 non-patient QC & Calibrator (jum=8 QC, jum=4 CAL -> qc_cal_runs=12!)
--   - Di GRP26_KIMIA juga ada OT26_XM2 unvalidated (has_validated=false) -> tidak ditagih di 209810, nanti valid di 209811
--   - Di GRP26_KIMIA juga ada OT26_CITO (has_validated=false tapi adjustment VERIFIED_CITO_BILLABLE -> tambah 209810 atau uji khusus)
--     Agar 100 reportable bulat di 209810: 94 single + 4 double + 1 split + 1 OT26_CITO (VERIFIED_CITO_BILLABLE) = 100 reportable, 5 reruns!
-- ============================================================================
INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
SELECT format('P26_10_%s', g), format('RM26_%s', g), 'Pasien Uji 26', '2098-10-15 08:00:00'
FROM generate_series(1, 102) AS g;

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
SELECT format('P26_10_%s', g), 'KD26GLU', 'Glukosa 26', TIMESTAMP '2098-10-15 08:00:00'
FROM generate_series(1, 100) AS g;

-- Order #101 batal (flgbatal='Y'), Order #102 rujuk keluar (flg_rujuk='Y') -> harus dikecualikan dari simrs_total_orders!
INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES
  ('P26_10_101', 'KD26GLU', 'Glukosa 26', TIMESTAMP '2098-10-15 08:00:00'),
  ('P26_10_102', 'KD26GLU', 'Glukosa 26', TIMESTAMP '2098-10-15 08:00:00');

INSERT INTO lis.order_header (
  tanggal, pasien_id, urgency_id, dokter_id, tipe_pasien_id, tipe_hasil_id,
  asal_pasien_id, ansuransi_pasien_id, ruangan_pasien_id, nomor,
  sub_total, disc_pct, disc_amount, total, tagihan, flglunas, flgbatal,
  cetak, host_nomor, organisasi_id, lokasi_id
)
VALUES
  (TIMESTAMP '2098-10-15 08:00:00', 1, 1, 1, 1, 1, 1, 1, 1, 'P26_10_101', 0, 0, 0, 0, 0, 'N', 'Y', 0, 'P26_10_101', 1, 1),
  (TIMESTAMP '2098-10-15 08:00:00', 1, 1, 1, 1, 1, 1, 1, 1, 'P26_10_102', 0, 0, 0, 0, 0, 'N', 'N', 0, 'P26_10_102', 1, 1);

INSERT INTO lis.order_detail (
  header_id, test_id, test_kode, test_harga, level, cetak_nota, cetak_hasil,
  ada_hasil, urgency_id, nama_test, harga, diskon, flg_rujuk
)
SELECT id, 'TST26_GLU', 'KD26GLU', 0, 1, 'N', 'N', 'Y', 1, 'Glukosa 26', 0, 0, 'Y'
FROM lis.order_header WHERE nomor = 'P26_10_102';

-- 94 single + 4 double GLUC3
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
SELECT
  '209810', format('P26_10_%s', g), format('O26_%s', g), format('OT26_K_%s', g), 'INF26_GLU',
  'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26',
  CASE WHEN g <= 4 THEN 2 ELSE 1 END,
  1, true, CASE WHEN g <= 4 THEN 1 ELSE 0 END, 'PATIENT', DATE '2098-10-15'
FROM generate_series(1, 98) AS g;

-- 1 split cross-WorkUnit (jum=1 di WU26_C503_1, jum=1 di WU26_C503_2 -> total runs=2, reportable=1, raw_rerun=1)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
VALUES
  ('209810', 'P26_10_99', 'O26_99', 'OT26_SPLIT', 'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 1, true,  0, 'PATIENT', DATE '2098-10-15'),
  ('209810', 'P26_10_99', 'O26_99', 'OT26_SPLIT', 'INF26_GLU', 'INST26_K', 'WU26_C503_2', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 0, false, 1, 'PATIENT', NULL);

-- 1 CITO manual (tanpa order SIMRS & has_validated=false tapi di-override VERIFIED_CITO_BILLABLE -> ke-100 reportable)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
VALUES
  ('209810', 'P26_CITO_100', 'O26_CITO', 'OT26_CITO', 'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 0, false, 0, 'PATIENT', NULL);

INSERT INTO lis.cprr_reconcile_adjustment (periode, r_order_tests, adjustment_type, exempt_rerun_qty, reason, created_by)
VALUES ('209810', 'OT26_CITO', 'VERIFIED_CITO_BILLABLE', 0, 'CITO IGD terverifikasi manual', 'tester');

-- Non-billable: 10 eGFR calc, 1 OT26_UNVAL (unvalidated), 1 OT26_XM2 (unval di 209810, nanti valid di 209811), QC(8), CAL(4)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
SELECT
  '209810', format('P26_10_%s', g), format('O26_E_%s', g), format('OT26_EGFR_%s', g), 'INF26_EGFR',
  '', '', 'Manual / Tanpa Alat', 'eGFR Calc 26',
  1, 1, true, 0, 'PATIENT', DATE '2098-10-15'
FROM generate_series(1, 10) AS g;

INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
VALUES
  ('209810', 'P26_10_UNV', 'O26_UNV', 'OT26_UNVAL', 'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 2, 0, false, 1, 'PATIENT', NULL),
  ('209810', 'P26_XM_2',   'O26_XM2', 'OT26_XM2',   'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 0, false, 0, 'PATIENT', NULL),
  ('209810', 'QC-GLUC-1',  'O26_QC1', 'OT26_QC1',   'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 8, 8, true,  0, 'QC', DATE '2098-10-15'),
  ('209810', 'CAL-GLUC-1', 'O26_CL1', 'OT26_CAL1',  'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 4, 4, true,  0, 'CALIBRATOR', DATE '2098-10-15');

-- GRP26_IMUN di 209810: 20 TSH validated, 3 di antaranya jum=2 (3 reruns / 20 reportable = 15.00% -> free quota=1, excess=2!)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
SELECT
  '209810', format('P26_10_%s', g), format('O26_I_%s', g), format('OT26_I_%s', g), 'INF26_TSH',
  'INST26_I', 'WU26_E801_1', 'Cobas e801 Uji 26', 'TSH Imun 26',
  CASE WHEN g <= 3 THEN 2 ELSE 1 END,
  1, true, CASE WHEN g <= 3 THEN 1 ELSE 0 END, 'PATIENT', DATE '2098-10-15'
FROM generate_series(1, 20) AS g;

-- ============================================================================
-- Periode 209811: Uji ambang 5.20% (250 reportable, 13 reruns -> free=12, excess=1)
--                 + Cross-month double-bill guard (OT26_K_1 sudah valid di 209810, OT26_XM2 baru valid di 209811)
-- ============================================================================
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
SELECT
  '209811', format('P26_11_%s', g), format('O26_11_%s', g), format('OT26_11_%s', g), 'INF26_GLU',
  'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26',
  CASE WHEN g <= 13 THEN 2 ELSE 1 END,
  1, true, CASE WHEN g <= 13 THEN 1 ELSE 0 END, 'PATIENT', DATE '2098-11-10'
FROM generate_series(1, 249) AS g;

-- #250 adalah OT26_XM2 yang baru valid di 209811 (di 209810 unval!), PLUS OT26_K_1 yang SUDAH ditagih di 209810 (harus diblok!)
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name,
  jum, validated_runs, has_validated, rerun_flag_runs, sample_class, val_date
)
VALUES
  ('209811', 'P26_XM_2', 'O26_XM2', 'OT26_XM2', 'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 1, true, 0, 'PATIENT', DATE '2098-11-01'),
  ('209811', 'P26_10_1', 'O26_1',   'OT26_K_1', 'INF26_GLU', 'INST26_K', 'WU26_C503_1', 'Cobas c503 Uji 26', 'GLUC3 Uji 26', 1, 1, true, 0, 'PATIENT', DATE '2098-11-01');

DO $$
DECLARE
  v_kpi_10      record;
  v_kpi_11      record;
  v_grp_k       record;
  v_grp_i       record;
  v_det_k       record;
  v_split_rr    bigint;
  v_bar         record;
  v_reopened    boolean;
  v_simrs_cnt   bigint;
BEGIN
  -- Test 1 & 2 & 3 & 4 & 7: Periode 209810 GRP26_KIMIA
  SELECT * INTO v_kpi_10 FROM lis.fn_cprr_monthly_kpi('209810', '', 'GRP26_KIMIA');
  ASSERT v_kpi_10.total_reportable_tests = 100,
    format('Expected reportable=100, got %s', v_kpi_10.total_reportable_tests);
  ASSERT v_kpi_10.total_runs = 105,
    format('Expected total_runs=105, got %s', v_kpi_10.total_runs);
  ASSERT v_kpi_10.total_reagent_used = 105.000,
    format('Expected reagent_used=105.000 (eGFR=0), got %s', v_kpi_10.total_reagent_used);
  ASSERT v_kpi_10.total_rerun_count = 5,
    format('Expected total_rerun_count=5, got %s', v_kpi_10.total_rerun_count);
  ASSERT v_kpi_10.overall_rerun_pct = 5.00,
    format('Expected overall_rerun_pct=5.00, got %s', v_kpi_10.overall_rerun_pct);
  ASSERT v_kpi_10.free_rerun_quota = 5,
    format('Expected free_rerun_quota=5, got %s', v_kpi_10.free_rerun_quota);
  ASSERT v_kpi_10.billable_excess_rerun = 0,
    format('Expected billable_excess_rerun=0 at 5.00%%, got %s', v_kpi_10.billable_excess_rerun);
  ASSERT v_kpi_10.total_billable_tests = 100,
    format('Expected total_billable_tests=100, got %s', v_kpi_10.total_billable_tests);
  ASSERT v_kpi_10.est_reportable_cost = 1000000.00,
    format('Expected est_reportable_cost=1000000.00, got %s', v_kpi_10.est_reportable_cost);
  ASSERT v_kpi_10.est_excess_rerun_cost = 0.00,
    format('Expected est_excess_rerun_cost=0.00, got %s', v_kpi_10.est_excess_rerun_cost);
  ASSERT v_kpi_10.qc_cal_runs = 12,
    format('Expected qc_cal_runs=12, got %s', v_kpi_10.qc_cal_runs);
  ASSERT v_kpi_10.qc_cal_overhead_pct = 12.00,
    format('Expected qc_cal_overhead_pct=12.00, got %s', v_kpi_10.qc_cal_overhead_pct);
  -- Excluded non-billable: OT26_UNVAL (2 runs) + OT26_XM2 (1 run) + eGFR? Notice in GRP26_KIMIA filter eGFR has empty inst/grp so only GRP26_KIMIA unval (2+1=3)!
  ASSERT v_kpi_10.non_billable_excluded_runs = 3,
    format('Expected non_billable_excluded_runs=3, got %s', v_kpi_10.non_billable_excluded_runs);

  -- Cek Audit view rerun_count untuk OT26_SPLIT (2 baris lintas WorkUnit, rerun_count harus = 1 bukan 0!)
  SELECT MIN(rerun_count) INTO v_split_rr
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209810' AND r_order_tests = 'OT26_SPLIT';
  ASSERT v_split_rr = 1, format('Expected split rerun_count=1, got %s', v_split_rr);

  -- Test 9: Order batal (#101) & rujuk keluar (#102) tidak dihitung di fn_simrs_monthly_orders_by_kd!
  SELECT order_cnt INTO v_simrs_cnt
  FROM lis.fn_simrs_monthly_orders_by_kd('209810')
  WHERE kd_tindakan = 'KD26GLU';
  ASSERT v_simrs_cnt = 100, format('Expected SIMRS valid order_cnt=100 (101 & 102 excluded), got %s', v_simrs_cnt);

  SELECT * INTO v_det_k
  FROM lis.fn_cprr_monthly_detail('209810', '', 'MATCHED', '', 'GRP26_KIMIA')
  WHERE r_tests = 'INF26_GLU';
  ASSERT v_det_k.reportable_tests = 99 AND v_det_k.simrs_gap = -1,
    format('Expected matched GLU reportable=99, simrs_gap=-1, got %', row_to_json(v_det_k));

  -- Test 8: Isolasi Group via fn_cprr_monthly_by_group (KIMIA=0 excess, IMUN=2 excess @ 100rb = 200rb)
  SELECT * INTO v_grp_k FROM lis.fn_cprr_monthly_by_group('209810') WHERE group_code = 'GRP26_KIMIA';
  SELECT * INTO v_grp_i FROM lis.fn_cprr_monthly_by_group('209810') WHERE group_code = 'GRP26_IMUN';
  ASSERT v_grp_k.billable_excess_rerun = 0 AND v_grp_k.est_total_billable_cost = 1000000.00,
    format('GRP26_KIMIA mismatch: %', row_to_json(v_grp_k));
  ASSERT v_grp_i.reportable_tests = 20 AND v_grp_i.chargeable_rerun = 3
     AND v_grp_i.rerun_pct = 15.00 AND v_grp_i.free_rerun_quota = 1
     AND v_grp_i.billable_excess_rerun = 2 AND v_grp_i.total_billable_tests = 22
     AND v_grp_i.est_total_billable_cost = 2200000.00,
    format('GRP26_IMUN mismatch: %', row_to_json(v_grp_i));

  -- Test 1 & 6: Periode 209811 (250 reportable, 13 reruns -> 5.20% > 5%, excess = 1; OT26_K_1 duplicate blocked, OT26_XM2 billed!)
  SELECT * INTO v_kpi_11 FROM lis.fn_cprr_monthly_kpi('209811', '', 'GRP26_KIMIA');
  ASSERT v_kpi_11.total_reportable_tests = 250,
    format('Expected 209811 reportable=250 (XM2 included, K_1 blocked), got %s', v_kpi_11.total_reportable_tests);
  ASSERT v_kpi_11.overall_rerun_pct = 5.20,
    format('Expected 209811 rerun_pct=5.20, got %s', v_kpi_11.overall_rerun_pct);
  ASSERT v_kpi_11.free_rerun_quota = 12 AND v_kpi_11.billable_excess_rerun = 1,
    format('Expected free=12, excess=1, got %', row_to_json(v_kpi_11));
  ASSERT v_kpi_11.est_total_billable_cost = 2510000.00,
    format('Expected 209811 cost=2510000.00, got %s', v_kpi_11.est_total_billable_cost);

  -- Test 5: Tandai 1 rerun di 209811 sebagai VENDOR_FAULT_RERUN -> chargeable=12 (4.80% <= 5%), excess jadi 0!
  INSERT INTO lis.cprr_reconcile_adjustment (periode, r_order_tests, adjustment_type, exempt_rerun_qty, reason, created_by)
  VALUES ('209811', 'OT26_11_1', 'VENDOR_FAULT_RERUN', 0, 'Lamp drift error analyzer', 'vendor_eng');

  SELECT * INTO v_kpi_11 FROM lis.fn_cprr_monthly_kpi('209811', '', 'GRP26_KIMIA');
  ASSERT v_kpi_11.vendor_fault_rerun = 1 AND v_kpi_11.chargeable_rerun_count = 12
     AND v_kpi_11.overall_rerun_pct = 4.80 AND v_kpi_11.billable_excess_rerun = 0,
    format('Expected vendor_fault=1, chargeable=12 (4.80%%), excess=0, got %', row_to_json(v_kpi_11));

  -- Test 10: Lock & Unlock BAR Period
  SELECT * INTO v_bar FROM lis.fn_cprr_lock_period('209810', 'GRP26_KIMIA', 'admin_test', 'Ka.Lab', 'AppSpec');
  ASSERT v_bar.bar_number = 'BAR-CPRR-209810-GRP26_KIMIA', format('Bad BAR number: %s', v_bar.bar_number);
  SELECT period_lock_status, bar_number INTO v_kpi_10 FROM lis.fn_cprr_monthly_kpi('209810', '', 'GRP26_KIMIA');
  ASSERT v_kpi_10.period_lock_status = 'LOCKED' AND v_kpi_10.bar_number = 'BAR-CPRR-209810-GRP26_KIMIA',
    format('Expected LOCKED BAR status, got %', row_to_json(v_kpi_10));

  SELECT lis.fn_cprr_unlock_period('209810', 'GRP26_KIMIA', 'admin_test', 'Revisi audit') INTO v_reopened;
  ASSERT v_reopened = true, 'Expected unlock to return true';
  SELECT period_lock_status INTO v_kpi_10 FROM lis.fn_cprr_monthly_kpi('209810', '', 'GRP26_KIMIA');
  ASSERT v_kpi_10.period_lock_status = 'REOPENED',
    format('Expected REOPENED status, got %s', v_kpi_10.period_lock_status);

  RAISE NOTICE 'OK: Semua 10 skenario uji Fair CPRR 0026 lulus sempurna!';
END $$;

ROLLBACK;
