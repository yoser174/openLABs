-- Uji isolasi (ROLLBACK) migrasi 0021:
-- 1) Master Group Instrument (Vendor) + Master Instrument <-> r_tests
-- 2) Filter CPRR per Group Instrument / Vendor pada KPI, Reagen, Detail, & Audit

BEGIN;

DELETE FROM lis.infinity_test_recap WHERE periode = '209911';
DELETE FROM lis.infinity_instrument_test_map WHERE instrument_id LIKE 'INST21_%';
DELETE FROM lis.test_infinity_map WHERE r_tests LIKE 'TST21_%';
DELETE FROM lis.infinity_test_master WHERE r_tests LIKE 'TST21_%';
DELETE FROM lis.infinity_instrument_master WHERE instrument_id LIKE 'INST21_%';
DELETE FROM lis.infinity_instrument_group WHERE group_code LIKE 'GRP21_%';

INSERT INTO lis.infinity_instrument_group (group_code, group_name, vendor_name, sort_order)
VALUES
  ('GRP21_KIMIA', 'Kimia Uji', 'Roche Diagnostics', 91),
  ('GRP21_HEMA',  'Hema Uji',  'Sysmex', 92);

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST21_COBAS', 'Cobas Pro Uji', id, true
FROM lis.infinity_instrument_group WHERE group_code = 'GRP21_KIMIA';

INSERT INTO lis.infinity_instrument_master (instrument_id, instrument_name, group_id, is_active)
SELECT 'INST21_SYSMEX', 'XN-3000 Uji', id, true
FROM lis.infinity_instrument_group WHERE group_code = 'GRP21_HEMA';

INSERT INTO lis.test (
  id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
  flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
  aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
  flg_confidential, organisasi_id
)
VALUES
  ('TST21_GLU', 0, 0, 'KD21GLU', 'Glukosa Uji 21', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1),
  ('TST21_DL',  0, 0, 'KD21DL',  'Darah Lengkap Uji 21', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1)
ON CONFLICT (id) DO NOTHING;

INSERT INTO lis.infinity_test_master (r_tests, test_name, reagent_code, reagent_name, reagent_per_test, source, is_active)
VALUES
  ('TST21_INF_GLU', 'GLUC3 Roche', 'RG21_GLUC', 'GLUC3 Cassette', 1.000, 'MANUAL', true),
  ('TST21_INF_WBC', 'WBC Sysmex',  'RG21_CELL', 'Cellpack DCL',   1.000, 'MANUAL', true);

INSERT INTO lis.infinity_instrument_test_map (instrument_id, r_tests, source, is_active)
VALUES
  ('INST21_COBAS',  'TST21_INF_GLU', 'MANUAL', true),
  ('INST21_SYSMEX', 'TST21_INF_WBC', 'MANUAL', true);

INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
VALUES
  ('TST21_GLU', 'TST21_INF_GLU', 'ACTIVE', 'MANUAL', true),
  ('TST21_DL',  'TST21_INF_WBC', 'ACTIVE', 'MANUAL', true);

INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
VALUES
  ('P209911101', 'RM21_1', 'PASIEN KIMIA', '2099-11-10 09:00:00'),
  ('P209911102', 'RM21_2', 'PASIEN HEMA',  '2099-11-10 09:05:00');

INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
VALUES
  ('P209911101', 'KD21GLU', 'Glukosa Uji 21',       TIMESTAMP '2099-11-10 09:00:00'),
  ('P209911102', 'KD21DL',  'Darah Lengkap Uji 21', TIMESTAMP '2099-11-10 09:05:00');

INSERT INTO lis.infinity_test_recap (
  periode, ext_sample_id, r_orders, r_order_tests, r_tests,
  instrument_id, instrument_name, test_name, jum
)
VALUES
  ('209911', 'P209911101', 'O21_1', 'OT21_1', 'TST21_INF_GLU', 'INST21_COBAS',  'Cobas Pro Uji', 'GLUC3 Roche', 2),
  ('209911', 'P209911102', 'O21_2', 'OT21_2', 'TST21_INF_WBC', 'INST21_SYSMEX', 'XN-3000 Uji',   'WBC Sysmex',  1);

DO $$
DECLARE
  v_kpi_kimia record;
  v_kpi_hema  record;
  v_det_hema  record;
  v_vendor    text;
BEGIN
  SELECT vendor_name INTO v_vendor
  FROM lis.v_infinity_recap_reconcile
  WHERE periode = '209911' AND r_order_tests = 'OT21_1';

  IF v_vendor IS DISTINCT FROM 'Roche Diagnostics' THEN
    RAISE EXCEPTION 'Vendor pada view tidak sesuai: %', v_vendor;
  END IF;

  SELECT * INTO v_kpi_kimia FROM lis.fn_cprr_monthly_kpi('209911', '', 'GRP21_KIMIA');
  IF v_kpi_kimia.simrs_total_orders <> 1
     OR v_kpi_kimia.total_runs <> 2
     OR v_kpi_kimia.total_rerun_count <> 1 THEN
    RAISE EXCEPTION 'KPI GRP21_KIMIA tidak sesuai: %', row_to_json(v_kpi_kimia);
  END IF;

  SELECT * INTO v_kpi_hema FROM lis.fn_cprr_monthly_kpi('209911', '', 'GRP21_HEMA');
  IF v_kpi_hema.simrs_total_orders <> 1
     OR v_kpi_hema.total_runs <> 1
     OR v_kpi_hema.total_rerun_count <> 0 THEN
    RAISE EXCEPTION 'KPI GRP21_HEMA tidak sesuai: %', row_to_json(v_kpi_hema);
  END IF;

  SELECT * INTO v_det_hema FROM lis.fn_cprr_monthly_detail('209911', '', '', '', 'GRP21_HEMA');
  IF v_det_hema.r_tests IS DISTINCT FROM 'TST21_INF_WBC' THEN
    RAISE EXCEPTION 'Detail GRP21_HEMA tidak sesuai: %', row_to_json(v_det_hema);
  END IF;

  RAISE NOTICE 'OK: Uji 0021 (Group Instrument / Vendor & Instrument Test Map) LULUS (Kimia runs=%, Hema runs=%).',
    v_kpi_kimia.total_runs, v_kpi_hema.total_runs;
END
$$;

ROLLBACK;
