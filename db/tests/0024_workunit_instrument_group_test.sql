-- Uji isolasi (ROLLBACK) migrasi 0024:
-- 1) Sync WorkUnit ke lis.infinity_workunit_master
-- 2) Override group pada WorkUnit spesifik (1 instrument_id bisa dibagi ke group berbeda)
-- 3) Fallback ke instrument_master.group_id untuk WorkUnit kosong
-- 4) Agregasi fn_cprr_monthly_detail tetap bersih (tidak dipecah per work_unit)
-- 5) Re-sync fn_sync_workunit_master() tidak menimpa group_id yang sudah di-mapping

BEGIN;

DELETE FROM lis.infinity_test_recap WHERE periode = '209912';
DELETE FROM lis.infinity_workunit_master WHERE work_unit LIKE '%MU24_%';
DELETE FROM lis.infinity_instrument_test_map WHERE instrument_id LIKE 'INST24_%';
DELETE FROM lis.test_infinity_map WHERE r_tests LIKE 'TST24_%';
DELETE FROM lis.infinity_test_master WHERE r_tests LIKE 'TST24_%';
DELETE FROM lis.infinity_instrument_master WHERE instrument_id LIKE 'INST24_%';
DELETE FROM lis.infinity_instrument_group WHERE group_code LIKE 'GRP24_%';

INSERT INTO lis.infinity_instrument_group (group_code, group_name, vendor_name, sort_order)
VALUES
  ('GRP24_KIMIA', 'Kimia Uji 24', 'Roche Kimia', 91),
  ('GRP24_IMUN',  'Imun Uji 24',  'Roche Imun',  92);

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST24_572', 'Cobas Pro 24', id, true
FROM lis.infinity_instrument_group WHERE group_code = 'GRP24_KIMIA';

INSERT INTO lis.test (
  id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
  flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
  aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
  flg_confidential, organisasi_id
)
VALUES
  ('TST24_GLU', 0, 0, 'KD24GLU', 'Glukosa Uji 24', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1),
  ('TST24_TSH', 0, 0, 'KD24TSH', 'TSH Uji 24',     0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1)
ON CONFLICT (id) DO NOTHING;

INSERT INTO lis.infinity_test_master (r_tests, test_name, reagent_code, reagent_name, reagent_per_test, source, is_active)
VALUES
  ('TST24_INF_GLU', 'GLUC3 Roche', 'RG24_GLUC', 'GLUC3 Cassette', 1.000, 'MANUAL', true),
  ('TST24_INF_TSH', 'TSH Roche',   'RG24_TSH',  'TSH Cassette',   1.000, 'MANUAL', true);

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
VALUES
  ('TST24_GLU', 'TST24_INF_GLU', 'ACTIVE', 'MANUAL', true),
  ('TST24_TSH', 'TST24_INF_TSH', 'ACTIVE', 'MANUAL', true);

INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
VALUES
  ('P209912011', 'RM24_1', 'PASIEN 1', '2099-12-10 08:00:00'),
  ('P209912012', 'RM24_2', 'PASIEN 2', '2099-12-10 08:05:00'),
  ('P209912013', 'RM24_3', 'PASIEN 3', '2099-12-10 08:10:00');

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES
  ('P209912011', 'KD24GLU', 'Glukosa Uji 24', TIMESTAMP '2099-12-10 08:00:00'),
  ('P209912012', 'KD24TSH', 'TSH Uji 24',     TIMESTAMP '2099-12-10 08:05:00'),
  ('P209912013', 'KD24GLU', 'Glukosa Uji 24', TIMESTAMP '2099-12-10 08:10:00');

INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, work_unit, instrument_name, test_name, jum
)
VALUES
  ('209912', 'P209912011', 'O24_1', 'OT24_1', 'TST24_INF_GLU', 'INST24_572', 'Instr.: 6 N. Serie.: MU24_c502#1#1', 'Cobas Pro 24', 'GLUC3 Roche', 2),
  ('209912', 'P209912012', 'O24_2', 'OT24_2', 'TST24_INF_TSH', 'INST24_572', 'Instr.: 7 N. Serie.: MU24_e801#1#1', 'Cobas Pro 24', 'TSH Roche',   3),
  ('209912', 'P209912013', 'O24_3', 'OT24_3', 'TST24_INF_GLU', 'INST24_572', '',                                   'Cobas Pro 24', 'GLUC3 Roche', 1);

DO $$
DECLARE
  v_sync_cnt  integer;
  v_wu_cnt    integer;
  v_imun_gid  integer;
  v_kept_gid  integer;
  v_kpi_imun  record;
  v_kpi_kimia record;
  v_det_cnt   integer;
  v_det_kimia record;
BEGIN
  SELECT lis.fn_sync_workunit_master() INTO v_sync_cnt;
  SELECT COUNT(*) INTO v_wu_cnt
  FROM lis.infinity_workunit_master
  WHERE work_unit IN ('Instr.: 6 N. Serie.: MU24_c502#1#1', 'Instr.: 7 N. Serie.: MU24_e801#1#1');
  IF v_wu_cnt <> 2 THEN
    RAISE EXCEPTION 'Sync work_unit master seharusnya 2 baris, got % (fn ret %)', v_wu_cnt, v_sync_cnt;
  END IF;

  SELECT id INTO v_imun_gid FROM lis.infinity_instrument_group WHERE group_code = 'GRP24_IMUN';
  UPDATE lis.infinity_workunit_master
  SET group_id = v_imun_gid
  WHERE work_unit = 'Instr.: 7 N. Serie.: MU24_e801#1#1';

  -- Pastikan re-sync tidak menimpa group_id
  PERFORM lis.fn_sync_workunit_master();
  SELECT group_id INTO v_kept_gid
  FROM lis.infinity_workunit_master
  WHERE work_unit = 'Instr.: 7 N. Serie.: MU24_e801#1#1';
  IF v_kept_gid IS DISTINCT FROM v_imun_gid THEN
    RAISE EXCEPTION 'Re-sync menimpa group_id! expected %, got %', v_imun_gid, v_kept_gid;
  END IF;

  -- Verifikasi KPI Imun (OT24_2 lewat WorkUnit override walau instrument_id ada di GRP24_KIMIA)
  SELECT * INTO v_kpi_imun FROM lis.fn_cprr_monthly_kpi('209912', '', 'GRP24_IMUN');
  IF v_kpi_imun.total_runs <> 3 OR v_kpi_imun.total_reportable_tests <> 1 THEN
    RAISE EXCEPTION 'KPI GRP24_IMUN tidak sesuai: %', row_to_json(v_kpi_imun);
  END IF;

  -- Verifikasi KPI Kimia (OT24_1 unmapped WU fallback ke INST24_572 + OT24_3 empty WU fallback ke INST24_572)
  SELECT * INTO v_kpi_kimia FROM lis.fn_cprr_monthly_kpi('209912', '', 'GRP24_KIMIA');
  IF v_kpi_kimia.total_runs <> 3 OR v_kpi_kimia.total_reportable_tests <> 2 THEN
    RAISE EXCEPTION 'KPI GRP24_KIMIA tidak sesuai: %', row_to_json(v_kpi_kimia);
  END IF;

  -- Verifikasi fn_cprr_monthly_detail menggabungkan OT24_1 & OT24_3 menjadi 1 baris (tidak pecah per work_unit)
  SELECT COUNT(*) INTO v_det_cnt
  FROM lis.fn_cprr_monthly_detail('209912', '', '', '', 'GRP24_KIMIA');
  IF v_det_cnt <> 1 THEN
    RAISE EXCEPTION 'Detail GRP24_KIMIA seharusnya 1 baris teragregasi, got %', v_det_cnt;
  END IF;

  SELECT * INTO v_det_kimia
  FROM lis.fn_cprr_monthly_detail('209912', '', '', '', 'GRP24_KIMIA');
  IF v_det_kimia.total_runs <> 3 OR v_det_kimia.reportable_tests <> 2 THEN
    RAISE EXCEPTION 'Angka Detail GRP24_KIMIA tidak sesuai: %', row_to_json(v_det_kimia);
  END IF;
END $$;

ROLLBACK;
