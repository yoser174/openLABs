-- Uji isolasi (ROLLBACK) untuk migrasi 0020:
-- 1) 1 lis.test <-> banyak kode r_tests Infinity di lis.test_infinity_map
-- 2) Join worklist_header + worklist_tindakan + lis.test + test_infinity_map + infinity_test_recap
-- 3) Multi-instrument recap (sama r_order_tests di 2 alat) & hasil manual tanpa alat

BEGIN;

-- Bersihkan recap bulan uji agar deterministik (di-rollback)
DELETE FROM lis.infinity_test_recap WHERE periode = '209911';
DELETE FROM lis.test_infinity_map WHERE r_tests LIKE 'TST20_%';
DELETE FROM lis.infinity_test_master WHERE r_tests LIKE 'TST20_%';
DELETE FROM lis.infinity_instrument_master WHERE instrument_id LIKE 'INST20%';

INSERT INTO lis.test (
  id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
  flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
  aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
  flg_confidential, organisasi_id
)
VALUES (
  'TST20_ELEC', 0, 0, 'KD20ELEC', 'Paket Elektrolit Uji', 0, 0,
  'N', 1, 0, 'N', 'N', 'N',
  'Y', 'Y', 'N', 0, 0, ' ',
  0, 1
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO lis.infinity_test_master (
  r_tests, test_name, reagent_code, reagent_name, reagent_per_test, source, is_active
)
VALUES
  ('TST20_NA', 'Natrium Uji', 'RG_ISE', 'Reagen ISE', 1.000, 'MANUAL', true),
  ('TST20_K',  'Kalium Uji',  'RG_ISE', 'Reagen ISE', 1.500, 'MANUAL', true);

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, is_active)
VALUES
  ('INST20_1', 'Cobas Pro #1', true),
  ('INST20_2', 'Cobas Pro #2', true);

-- 1 lis.test ('TST20_ELEC') dipasangkan ke 2 r_tests ('TST20_NA' & 'TST20_K')
INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
VALUES
  ('TST20_ELEC', 'TST20_NA', 'ACTIVE', 'MANUAL', true),
  ('TST20_ELEC', 'TST20_K',  'ACTIVE', 'MANUAL', false);

INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima, ruangan)
VALUES ('P209911001', 'RM20', 'PASIEN UJI 20', '2099-11-15 08:00:00', 'IGD');

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES ('P209911001', 'KD20ELEC', 'Paket Elektrolit Uji', TIMESTAMP '2099-11-15 08:00:00');

INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, instrument_name, test_name, jum
)
VALUES
  -- 1 item hasil TST20_NA dijalankan 1x di INST20_1 dan diulang 1x di INST20_2 => reportable=1, runs=2, rerun=1
  ('209911', 'P209911001', 'ORD20', 'OT20_NA', 'TST20_NA', 'INST20_1', 'Cobas Pro #1', 'Natrium Uji', 1),
  ('209911', 'P209911001', 'ORD20', 'OT20_NA', 'TST20_NA', 'INST20_2', 'Cobas Pro #2', 'Natrium Uji', 1),
  -- 1 item hasil TST20_K diinput manual tanpa alat (instrument_id = '') => Manual / Tanpa Alat
  ('209911', 'P209911001', 'ORD20', 'OT20_K',  'TST20_K',  '',         NULL,           'Kalium Uji',  1);

DO $$
DECLARE
  v_kpi_all     record;
  v_kpi_inst1   record;
  v_kpi_manual  record;
  v_reag        record;
  v_ruangan     text;
  v_manual_lbl  text;
BEGIN
  SELECT ruangan INTO v_ruangan
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209911' AND r_order_tests = 'OT20_NA' AND instrument_id = 'INST20_1';

  IF v_ruangan IS DISTINCT FROM 'IGD' THEN
    RAISE EXCEPTION 'Join worklist_header gagal, ruangan=%', v_ruangan;
  END IF;

  SELECT instrument_name INTO v_manual_lbl
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209911' AND r_order_tests = 'OT20_K' AND instrument_id = '';

  IF v_manual_lbl IS DISTINCT FROM 'Manual / Tanpa Alat' THEN
    RAISE EXCEPTION 'Label instrumen manual salah: %', v_manual_lbl;
  END IF;

  SELECT * INTO v_kpi_all FROM lis.fn_cprr_monthly_kpi('209911', '');
  IF v_kpi_all.simrs_mapped_orders <> 1
     OR v_kpi_all.total_reportable_tests <> 2
     OR v_kpi_all.total_runs <> 3
     OR v_kpi_all.total_rerun_count <> 1
     OR v_kpi_all.matched_tests <> 2 THEN
    RAISE EXCEPTION 'KPI ALL tidak sesuai: %', row_to_json(v_kpi_all);
  END IF;

  SELECT * INTO v_kpi_inst1 FROM lis.fn_cprr_monthly_kpi('209911', 'INST20_1');
  IF v_kpi_inst1.total_runs <> 1 OR v_kpi_inst1.total_rerun_count <> 0 THEN
    RAISE EXCEPTION 'KPI INST20_1 tidak sesuai: %', row_to_json(v_kpi_inst1);
  END IF;

  SELECT * INTO v_kpi_manual FROM lis.fn_cprr_monthly_kpi('209911', '__MANUAL__');
  IF v_kpi_manual.total_runs <> 1 THEN
    RAISE EXCEPTION 'KPI __MANUAL__ tidak sesuai: %', row_to_json(v_kpi_manual);
  END IF;

  SELECT * INTO v_reag FROM lis.fn_cprr_monthly_by_reagent('209911', '') WHERE reagent_code = 'RG_ISE';
  IF v_reag.reagent_used <> 3.500 OR v_reag.total_runs <> 3 OR v_reag.rerun_count <> 1 THEN
    RAISE EXCEPTION 'Reagent RG_ISE tidak sesuai: %', row_to_json(v_reag);
  END IF;

  RAISE NOTICE 'OK: Uji 0020 (lis.test 1:N, multi-instrument, worklist_header/tindakan, CPRR) LULUS (runs=%, reportable=%, rerun=%).',
    v_kpi_all.total_runs, v_kpi_all.total_reportable_tests, v_kpi_all.total_rerun_count;
END
$$;

ROLLBACK;
