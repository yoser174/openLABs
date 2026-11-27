-- Uji skema & logika Master Mapping Tindakan SIMRS <-> Infinity (roll back di akhir)
BEGIN;

SET search_path TO lis, public;

DO $$
DECLARE
  v_ts1 timestamp;
  v_ts2 timestamp;
  v_ts3 timestamp;
  v_sync_inf integer;
  v_suggest integer;
  v_recap_sum bigint;
  v_view_sum bigint;
  v_status text;
BEGIN
  -- 1. Test parser tanggal campuran worklist_header.tanggal_terima
  v_ts1 := lis.fn_try_parse_worklist_ts('2026-11-26 10:15:30');
  v_ts2 := lis.fn_try_parse_worklist_ts('31/12/2025 23:47:19');
  v_ts3 := lis.fn_try_parse_worklist_ts('invalid-date');
  ASSERT v_ts1 = timestamp '2026-11-26 10:15:30', 'Parse ISO timestamp gagal';
  ASSERT v_ts2 = timestamp '2025-12-31 23:47:19', 'Parse DD/MM/YYYY timestamp gagal';
  ASSERT v_ts3 IS NULL, 'String invalid seharusnya NULL';

  -- 2. Siapkan data uji master manual & recap + worklist_tindakan
  INSERT INTO lis.simrs_tindakan_master (kd_tindakan, nm_tindakan, order_count_1y)
  VALUES
    ('T-ELEC', 'Paket Elektrolit', 100),
    ('T-GLUA', 'Glukosa Sewaktu', 80),
    ('T-GLUB', 'Paket Metabolik', 50),
    ('T-EXT',  'Tes Match ExtCode', 10)
  ON CONFLICT (kd_tindakan) DO UPDATE SET nm_tindakan = EXCLUDED.nm_tindakan;

  INSERT INTO lis.infinity_test_master (r_tests, test_name, external_code, source)
  VALUES
    ('INF-NA',  'Natrium Manual', 'EXT-NA-MANUAL', 'MANUAL'),
    ('INF-K',   'Kalium',         'EXT-K',         'RECAP'),
    ('INF-GLU', 'Glukosa',        'EXT-GLU',       'MANUAL'),
    ('INF-EXT', 'Match Ext',      'T-EXT',         'RECAP')
  ON CONFLICT (r_tests) DO UPDATE SET
    test_name = EXCLUDED.test_name,
    external_code = EXCLUDED.external_code,
    source = EXCLUDED.source;

  -- Relasi M:N (1 tindakan -> 2 test; 2 tindakan -> 1 test INF-GLU)
  INSERT INTO lis.simrs_tindakan_infinity_map (kd_tindakan, r_tests, status, mapping_source, is_primary)
  VALUES
    ('T-ELEC', 'INF-NA',  'ACTIVE', 'MANUAL', true),
    ('T-ELEC', 'INF-K',   'ACTIVE', 'MANUAL', true),
    ('T-GLUA', 'INF-GLU', 'ACTIVE', 'MANUAL', true),
    ('T-GLUB', 'INF-GLU', 'ACTIVE', 'MANUAL', false)
  ON CONFLICT (kd_tindakan, r_tests) DO NOTHING;

  INSERT INTO lis.worklist_tindakan (no_pendaftaran, kd_tindakan, nm_tindakan)
  VALUES
    ('REG-MATCH',    'T-GLUA', 'Glukosa Sewaktu'),
    ('REG-MATCH',    'T-GLUB', 'Paket Metabolik'),
    ('REG-MISMATCH', 'T-ELEC', 'Paket Elektrolit');

  INSERT INTO lis.infinity_test_recap (periode, ext_sample_id, r_orders, r_order_tests, r_tests, test_name, external_code, jum)
  VALUES
    ('209912', 'REG-MATCH',    'O1', 'OT-MATCH',    'INF-GLU',   'Glukosa Recap', 'EXT-GLU-RECAP', 2),
    ('209912', 'REG-MATCH',    'O1', 'OT-UNMAPPED', 'INF-UNMAP', 'Test Belum Map', '999999', 1),
    ('209912', 'REG-NO-SIMRS', 'O2', 'OT-NOSIMRS',  'INF-NA',    'Natrium Recap', 'EXT-NA-RECAP', 3),
    ('209912', 'REG-MISMATCH', 'O3', 'OT-MISMATCH', 'INF-GLU',   'Glukosa Recap', 'EXT-GLU-RECAP', 1);

  -- 3. fn_sync_infinity_test_master harus menjaga test_name/external_code MANUAL
  SELECT lis.fn_sync_infinity_test_master() INTO v_sync_inf;
  ASSERT v_sync_inf >= 1, 'fn_sync_infinity_test_master seharusnya memproses data';
  ASSERT (SELECT test_name FROM lis.infinity_test_master WHERE r_tests = 'INF-NA') = 'Natrium Manual',
    'Edit MANUAL tertimpa oleh sync recap';
  ASSERT EXISTS (SELECT 1 FROM lis.infinity_test_master WHERE r_tests = 'INF-UNMAP' AND source = 'RECAP'),
    'Test baru dari recap gagal tersync';

  -- 4. fn_suggest_tindakan_infinity_map harus mengusulkan T-EXT <-> INF-EXT sebagai DRAFT
  SELECT lis.fn_suggest_tindakan_infinity_map(75.0, 5) INTO v_suggest;
  ASSERT v_suggest >= 1, 'Auto-suggest extcode seharusnya membuat minimal 1 DRAFT';
  ASSERT (SELECT status FROM lis.simrs_tindakan_infinity_map WHERE kd_tindakan = 'T-EXT' AND r_tests = 'INF-EXT') = 'DRAFT',
    'Suggested mapping harus berstatus DRAFT';

  -- 5. Anti double-counting pada v_infinity_recap_reconcile & 4 status rekonsiliasi
  SELECT SUM(jum) INTO v_recap_sum FROM lis.infinity_test_recap WHERE periode = '209912';
  SELECT SUM(jum) INTO v_view_sum FROM lis.v_infinity_recap_reconcile WHERE periode = '209912';
  ASSERT v_view_sum = v_recap_sum,
    format('Double counting terdeteksi! recap=%s view=%s', v_recap_sum, v_view_sum);

  SELECT reconcile_status INTO v_status FROM lis.v_infinity_recap_reconcile WHERE periode = '209912' AND r_order_tests = 'OT-MATCH';
  ASSERT v_status = 'MATCHED', 'OT-MATCH seharusnya MATCHED';

  SELECT reconcile_status INTO v_status FROM lis.v_infinity_recap_reconcile WHERE periode = '209912' AND r_order_tests = 'OT-UNMAPPED';
  ASSERT v_status = 'UNMAPPED_TEST', 'OT-UNMAPPED seharusnya UNMAPPED_TEST';

  SELECT reconcile_status INTO v_status FROM lis.v_infinity_recap_reconcile WHERE periode = '209912' AND r_order_tests = 'OT-NOSIMRS';
  ASSERT v_status = 'NO_SIMRS_ORDER', 'OT-NOSIMRS seharusnya NO_SIMRS_ORDER';

  SELECT reconcile_status INTO v_status FROM lis.v_infinity_recap_reconcile WHERE periode = '209912' AND r_order_tests = 'OT-MISMATCH';
  ASSERT v_status = 'ORDER_MISMATCH', 'OT-MISMATCH seharusnya ORDER_MISMATCH';

  -- 6. Pastikan fn_sync_simrs_tindakan_master berjalan tanpa error SQL
  PERFORM * FROM lis.fn_sync_simrs_tindakan_master(12);

  RAISE NOTICE 'OK: Semua uji mapping & rekonsiliasi 0017 lulus (anti-double-count sum=%).', v_view_sum;
END
$$;

ROLLBACK;
