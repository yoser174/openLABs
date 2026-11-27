-- Uji fungsi laporan CPRR bulanan (KPI, Reagen, Detail SIMRS vs Infinity, anti double-count)
BEGIN;

SET search_path TO lis, public;

DO $$
DECLARE
  v_kpi_orders     bigint;
  v_kpi_mapped     bigint;
  v_kpi_rep        bigint;
  v_kpi_runs       bigint;
  v_kpi_reagent    numeric(14,3);
  v_kpi_rerun      bigint;
  v_kpi_rerun_pct  numeric(6,2);
  v_kpi_matched    bigint;
  v_kpi_unmatched  bigint;
  v_reag_runs      bigint;
  v_reag_rerun_pct numeric(6,2);
  v_detail_runs    bigint;
BEGIN
  ASSERT lis.fn_period_label_id('209911') = 'November 2099', 'Format label periode gagal';

  INSERT INTO lis.test (
    id, ref_test_id, specimen_id, kode, nama, layanan_id, kelompok_test_id,
    flg_paket, level, induk_kode_id, cetak_nota, cetak_hasil, ada_subtest,
    aktif, ada_hasil, ada_harga, jenis_sample_id, alat_id, flag,
    flg_confidential, organisasi_id
  )
  VALUES
    ('TST18_EL', 0, 0, 'CPRR-EL', 'Paket Elektrolit CPRR', 0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1),
    ('TST18_UN', 0, 0, 'CPRR-UN', 'Tindakan Tanpa Map',    0, 0, 'N', 1, 0, 'N', 'N', 'N', 'Y', 'Y', 'N', 0, 0, ' ', 0, 1)
  ON CONFLICT (id) DO UPDATE SET kode = EXCLUDED.kode, nama = EXCLUDED.nama, aktif = 'Y';

  INSERT INTO lis.infinity_test_master (
    r_tests, test_name, external_code, reagent_code, reagent_name, reagent_per_test, source
  )
  VALUES
    ('INF-NA-C', 'Natrium', 'EXT-NA', 'R-ISE', 'ISE Electrolyte Kit', 1.000, 'MANUAL'),
    ('INF-K-C',  'Kalium',  'EXT-K',  'R-ISE', 'ISE Electrolyte Kit', 1.500, 'MANUAL'),
    ('INF-UN-C', 'Amilase', 'EXT-AM', 'R-AML', 'Amylase Reagent',     1.000, 'MANUAL')
  ON CONFLICT (r_tests) DO UPDATE SET
    reagent_code = EXCLUDED.reagent_code,
    reagent_name = EXCLUDED.reagent_name,
    reagent_per_test = EXCLUDED.reagent_per_test;

  INSERT INTO lis.test_infinity_map (test_id, r_tests, status, mapping_source, is_primary)
  VALUES
    ('TST18_EL', 'INF-NA-C', 'ACTIVE', 'MANUAL', true),
    ('TST18_EL', 'INF-K-C',  'ACTIVE', 'MANUAL', true)
  ON CONFLICT (test_id, r_tests) DO UPDATE SET status = 'ACTIVE';

  -- Order SIMRS bulan Nov 2099: 2 order paket elektrolit + 1 order tanpa mapping
  INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan, tgl_tindakan)
  VALUES
    ('2099110001', 'CPRR-EL', 'Paket Elektrolit CPRR', timestamp '2099-11-05 08:00:00'),
    ('2099110002', 'CPRR-EL', 'Paket Elektrolit CPRR', timestamp '2099-11-06 09:00:00'),
    ('2099110003', 'CPRR-UN', 'Tindakan Tanpa Map',    timestamp '2099-11-07 10:00:00');

  -- Recap Infinity Nov 2099:
  -- 1) INF-NA-C matched (jum=1, rerun=0)
  -- 2) INF-K-C  matched (jum=3, rerun=2, reagent=3*1.5=4.5)
  -- 3) INF-UN-C unmapped_test (jum=2, rerun=1)
  INSERT INTO lis.infinity_test_recap (
    periode, ext_sample_id, r_orders, r_order_tests, r_tests, test_name, external_code, jum
  )
  VALUES
    ('209911', '2099110001', 'O1', 'OTC-1', 'INF-NA-C', 'Natrium', 'EXT-NA', 1),
    ('209911', '2099110001', 'O1', 'OTC-2', 'INF-K-C',  'Kalium',  'EXT-K',  3),
    ('209911', '2099110003', 'O2', 'OTC-3', 'INF-UN-C', 'Amilase', 'EXT-AM', 2);

  SELECT
    simrs_total_orders, simrs_mapped_orders, total_reportable_tests,
    total_runs, total_reagent_used, total_rerun_count, overall_rerun_pct,
    matched_tests, unmatched_tests
  INTO
    v_kpi_orders, v_kpi_mapped, v_kpi_rep,
    v_kpi_runs, v_kpi_reagent, v_kpi_rerun, v_kpi_rerun_pct,
    v_kpi_matched, v_kpi_unmatched
  FROM lis.fn_cprr_monthly_kpi('209911');

  ASSERT v_kpi_orders = 3, format('Expected simrs_total_orders=3, got %s', v_kpi_orders);
  ASSERT v_kpi_mapped = 2, format('Expected simrs_mapped_orders=2, got %s', v_kpi_mapped);
  ASSERT v_kpi_rep = 3, format('Expected reportable=3, got %s', v_kpi_rep);
  ASSERT v_kpi_runs = 6, format('Expected total_runs=6, got %s', v_kpi_runs);
  ASSERT v_kpi_reagent = 7.500, format('Expected total_reagent_used=7.500, got %s', v_kpi_reagent);
  ASSERT v_kpi_rerun = 3, format('Expected total_rerun_count=3, got %s', v_kpi_rerun);
  -- Standar Fair CPRR (0026): % Rerun = chargeable_rerun / reportable_tests = 3 / 3 = 100.00%
  ASSERT v_kpi_rerun_pct = 100.00, format('Expected overall_rerun_pct=100.00, got %s', v_kpi_rerun_pct);
  ASSERT v_kpi_matched = 2, format('Expected matched_tests=2, got %s', v_kpi_matched);
  ASSERT v_kpi_unmatched = 1, format('Expected unmatched_tests=1, got %s', v_kpi_unmatched);

  -- Cek ringkasan reagen ISE Electrolyte Kit (2 reportable, 1+3=4 runs, 2 reruns -> 100.00%)
  SELECT total_runs, rerun_pct
  INTO v_reag_runs, v_reag_rerun_pct
  FROM lis.fn_cprr_monthly_by_reagent('209911')
  WHERE reagent_name = 'ISE Electrolyte Kit';
  ASSERT v_reag_runs = 4 AND v_reag_rerun_pct = 100.00,
    format('Reagent ISE mismatch: runs=%s pct=%s', v_reag_runs, v_reag_rerun_pct);

  -- Anti double-counting di fn_cprr_monthly_detail
  SELECT COALESCE(SUM(total_runs), 0)
  INTO v_detail_runs
  FROM lis.fn_cprr_monthly_detail('209911', '', '');
  ASSERT v_detail_runs = v_kpi_runs,
    format('Double counting di fn_cprr_monthly_detail: detail=%s kpi=%s', v_detail_runs, v_kpi_runs);

  RAISE NOTICE 'OK: Semua uji CPRR 0018 lulus (runs=%, reagent=%, rerun=%/%).',
    v_kpi_runs, v_kpi_reagent, v_kpi_rerun, v_kpi_rerun_pct;
END
$$;

ROLLBACK;
