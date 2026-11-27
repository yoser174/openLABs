-- Uji isolasi (ROLLBACK) migrasi 0023:
-- 1) Multi WorkUnit pada instrument_id & r_order_tests yang sama di PK infinity_test_recap
-- 2) Kolom work_unit & work_unit_label pada view v_infinity_recap_reconcile & summary
-- 3) Filter p_work_unit (nilai spesifik, semua '', dan '__NONE__' kosong/manual) pada KPI, Reagen, Detail

BEGIN;

DELETE FROM lis.infinity_test_recap WHERE periode = '209912';
DELETE FROM lis.infinity_instrument_test_map WHERE instrument_id LIKE 'INST23_%';
DELETE FROM lis.test_infinity_map WHERE r_tests LIKE 'TST23_%';
DELETE FROM lis.infinity_test_master WHERE r_tests LIKE 'TST23_%';
DELETE FROM lis.infinity_instrument_master WHERE instrument_id LIKE 'INST23_%';
DELETE FROM lis.infinity_instrument_group WHERE group_code LIKE 'GRP23_%';

INSERT INTO lis.infinity_instrument_group (group_code, group_name, vendor_name, sort_order)
VALUES ('GRP23_KIMIA', 'Kimia Uji 23', 'Roche Diagnostics', 95);

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST23_572', 'Cobas Pro Uji 23', id, true
FROM lis.infinity_instrument_group WHERE group_code = 'GRP23_KIMIA';

INSERT INTO lis.test (
  id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
  flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
  aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
  flg_confidential, organisasi_id
)
VALUES
  ('TST23_GLU', 0, 0, 'KD23GLU', 'Glukosa Uji 23', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1)
ON CONFLICT (id) DO NOTHING;

INSERT INTO lis.infinity_test_master (r_tests, test_name, reagent_code, reagent_name, reagent_per_test, source, is_active)
VALUES
  ('TST23_INF_GLU', 'GLUC3 Roche', 'RG23_GLUC', 'GLUC3 Cassette', 1.000, 'MANUAL', true);

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
VALUES
  ('TST23_GLU', 'TST23_INF_GLU', 'ACTIVE', 'MANUAL', true);

INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
VALUES
  ('P209912001', 'RM23_1', 'PASIEN WU 1', '2099-12-10 08:00:00'),
  ('P209912002', 'RM23_2', 'PASIEN WU 2', '2099-12-10 08:05:00');

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES
  ('P209912001', 'KD23GLU', 'Glukosa Uji 23', TIMESTAMP '2099-12-10 08:00:00'),
  ('P209912002', 'KD23GLU', 'Glukosa Uji 23', TIMESTAMP '2099-12-10 08:05:00');

-- Uji 2 WorkUnit berbeda pada instrument_id ('INST23_572') & r_order_tests ('OT23_1') yang sama,
-- ditambah 1 baris WorkUnit kosong ('') untuk skenario '__NONE__' / manual.
INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name, jum
)
VALUES
  ('209912', 'P209912001', 'O23_1', 'OT23_1', 'TST23_INF_GLU', 'INST23_572', 'Instr.: 6 N. Serie.: MU1#c502#1#1', 'Cobas Pro Uji 23', 'GLUC3 Roche', 2),
  ('209912', 'P209912001', 'O23_1', 'OT23_1', 'TST23_INF_GLU', 'INST23_572', 'Instr.: 7 N. Serie.: MU2#c702#1#1', 'Cobas Pro Uji 23', 'GLUC3 Roche', 1),
  ('209912', 'P209912002', 'O23_2', 'OT23_2', 'TST23_INF_GLU', '',           '',                                'Manual / Tanpa Alat', 'GLUC3 Roche', 3);

DO $$
DECLARE
  v_cnt integer;
  v_label text;
  v_split_rr bigint;
  v_kpi_all record;
  v_kpi_inst record;
  v_kpi_manual record;
  v_reag_inst record;
  v_det_cnt integer;
  v_det_all record;
BEGIN
  SELECT count(*) INTO v_cnt
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209912';
  IF v_cnt <> 3 THEN
    RAISE EXCEPTION 'Jumlah baris view tidak sesuai (expected 3, got %)', v_cnt;
  END IF;

  SELECT work_unit_label INTO v_label
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209912' AND r_order_tests = 'OT23_2';
  IF v_label IS DISTINCT FROM 'Tanpa WorkUnit' THEN
    RAISE EXCEPTION 'work_unit_label kosong tidak sesuai: %', v_label;
  END IF;

  -- Multi WorkUnit pada 1 order_test OT23_1 (2 + 1 = 3 runs) -> rerun_count = 2 di level order_test
  SELECT MIN(rerun_count) INTO v_split_rr
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209912' AND r_order_tests = 'OT23_1';
  IF v_split_rr <> 2 THEN
    RAISE EXCEPTION 'Split multi-WorkUnit rerun_count seharusnya 2, got %', v_split_rr;
  END IF;

  -- KPI semua instrument: reportable_tests = 2 distinct r_order_tests, total_runs = 6, rerun = 4
  SELECT * INTO v_kpi_all FROM lis.fn_cprr_monthly_kpi('209912', '', '');
  IF v_kpi_all.total_reportable_tests <> 2 OR v_kpi_all.total_runs <> 6 OR v_kpi_all.total_rerun_count <> 4 THEN
    RAISE EXCEPTION 'KPI ALL tidak sesuai: %', row_to_json(v_kpi_all);
  END IF;

  -- KPI filter spesifik INST23_572 (menggabungkan 2 WorkUnit MU1 & MU2 menjadi 1 reportable, 3 runs, 2 rerun)
  SELECT * INTO v_kpi_inst FROM lis.fn_cprr_monthly_kpi('209912', 'INST23_572', '');
  IF v_kpi_inst.total_reportable_tests <> 1 OR v_kpi_inst.total_runs <> 3 OR v_kpi_inst.total_rerun_count <> 2 THEN
    RAISE EXCEPTION 'KPI INST23_572 tidak sesuai: %', row_to_json(v_kpi_inst);
  END IF;

  -- KPI filter '__MANUAL__' (tanpa alat / WorkUnit)
  SELECT * INTO v_kpi_manual FROM lis.fn_cprr_monthly_kpi('209912', '__MANUAL__', '');
  IF v_kpi_manual.total_reportable_tests <> 1 OR v_kpi_manual.total_runs <> 3 OR v_kpi_manual.total_rerun_count <> 2 THEN
    RAISE EXCEPTION 'KPI __MANUAL__ tidak sesuai: %', row_to_json(v_kpi_manual);
  END IF;

  -- Reagent filter INST23_572
  SELECT * INTO v_reag_inst FROM lis.fn_cprr_monthly_by_reagent('209912', 'INST23_572', '');
  IF v_reag_inst.total_runs <> 3 OR v_reag_inst.reagent_code <> 'RG23_GLUC' THEN
    RAISE EXCEPTION 'Reagent INST23_572 tidak sesuai: %', row_to_json(v_reag_inst);
  END IF;

  -- Detail bersih tanpa pemecahan WorkUnit -> 1 baris teragregasi (2 reportable, 6 runs)
  SELECT count(*) INTO v_det_cnt FROM lis.fn_cprr_monthly_detail('209912', '', '', '', '');
  IF v_det_cnt <> 1 THEN
    RAISE EXCEPTION 'Detail seharusnya 1 baris teragregasi, got %', v_det_cnt;
  END IF;

  SELECT * INTO v_det_all FROM lis.fn_cprr_monthly_detail('209912', '', '', '', '');
  IF v_det_all.reportable_tests <> 2 OR v_det_all.total_runs <> 6 THEN
    RAISE EXCEPTION 'Angka Detail tidak sesuai: %', row_to_json(v_det_all);
  END IF;

  RAISE NOTICE 'OK: Uji 0023 multi-WorkUnit PK & agregasi anti double-count LULUS.';
END $$;

ROLLBACK;
