-- 0030_kinerja_dokter_pk_sync_test.sql
-- Uji auto-increment identity lis.tlyn_hsl_lab, atomic ON CONFLICT UPSERT (termasuk apostrof),
-- dan tabel state lis.kinerja_dokter_pk_state sebagai lis_app.

BEGIN;

DO $$
DECLARE
  v_id1  integer;
  v_id2  integer;
  v_cnt  integer;
  v_name text;
  v_wm   timestamp;
BEGIN
  INSERT INTO lis.tlyn_hsl_lab (
    no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
    tgl_tindakan, tgl_hasil, userid, tgl_daftar, nm_pelaksana,
    send_status, send_status_2
  )
  VALUES (
    'T030-REG-1', 'T030-LAB-1', '0403000001',
    '2026-11-29 10:00:00', '2026-11-29 10:15:00', 'ADMIN', '2026-11-29 10:00:00',
    'Dr. Lidya Utami, SpPK(K)', 1, 1
  )
  ON CONFLICT (no_pendaftaran_lab, kd_tindakan_periksa) DO UPDATE SET
    nm_pelaksana = EXCLUDED.nm_pelaksana
  RETURNING id INTO v_id1;

  ASSERT v_id1 IS NOT NULL AND v_id1 > 0, 'Expected generated identity id > 0';

  -- Uji apostrof pada nama dokter & idempotent UPSERT tanpa menambah baris duplikat
  INSERT INTO lis.tlyn_hsl_lab (
    no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
    tgl_tindakan, tgl_hasil, userid, tgl_daftar, nm_pelaksana,
    send_status, send_status_2
  )
  VALUES (
    'T030-REG-1', 'T030-LAB-1', '0403000001',
    '2026-11-29 10:00:00', '2026-11-29 10:20:00', 'USER2', '2026-11-29 10:00:00',
    'Dr. Ma''ruf, SpPK', 1, 1
  )
  ON CONFLICT (no_pendaftaran_lab, kd_tindakan_periksa) DO UPDATE SET
    tgl_hasil = EXCLUDED.tgl_hasil,
    userid = EXCLUDED.userid,
    nm_pelaksana = EXCLUDED.nm_pelaksana
  RETURNING id INTO v_id2;

  ASSERT v_id2 = v_id1, format('Expected ON CONFLICT update on same row id (%s != %s)', v_id2, v_id1);

  SELECT COUNT(*), MAX(nm_pelaksana)
    INTO v_cnt, v_name
  FROM lis.tlyn_hsl_lab
  WHERE no_pendaftaran_lab = 'T030-LAB-1'
    AND kd_tindakan_periksa = '0403000001';

  ASSERT v_cnt = 1, format('Expected exactly 1 row after upsert, got %s', v_cnt);
  ASSERT v_name = 'Dr. Ma''ruf, SpPK', format('Expected updated doctor name with apostrophe, got %s', v_name);

  INSERT INTO lis.kinerja_dokter_pk_state (
    stream_name, watermark_ts, watermark_id, rows_synced_total, last_batch_rows, last_skipped_simrs
  )
  VALUES ('test_stream_030', '2026-11-29 10:20:00', 12345, 1, 1, 0)
  ON CONFLICT (stream_name) DO UPDATE SET
    watermark_ts = EXCLUDED.watermark_ts,
    watermark_id = EXCLUDED.watermark_id,
    rows_synced_total = EXCLUDED.rows_synced_total;

  SELECT watermark_ts INTO v_wm
  FROM lis.kinerja_dokter_pk_state
  WHERE stream_name = 'test_stream_030';

  ASSERT v_wm = '2026-11-29 10:20:00'::timestamp, 'Expected persisted watermark_ts match';

  RAISE NOTICE 'PASS 0030_kinerja_dokter_pk_sync_test: all identity, upsert, apostrophe & state tests passed!';
END $$;

ROLLBACK;
