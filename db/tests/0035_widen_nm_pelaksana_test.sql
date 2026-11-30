-- 0035_widen_nm_pelaksana_test.sql
-- Uji lebar kolom nm_pelaksana (varchar(150)) dan output fungsi laporan
-- Kinerja Dokter / Tarikan Data Bulanan tidak memotong nama panjang.
-- Fixture memakai tanggal 1900 agar tidak bercampur dengan data operasional.

BEGIN;

DO $$
DECLARE
  v_width integer;
  v_cnt   integer;
  v_len   integer;
  v_name  text := 'dr. Lidya Utami Puspitasari, Sp.PK, Subsp. H.K. (Konsultan)';
BEGIN
  ASSERT length(v_name) > 35, 'fixture name harus lebih panjang dari lebar lama 35';
  -- ---------- Lebar kolom
  SELECT character_maximum_length INTO v_width
  FROM information_schema.columns
  WHERE table_schema = 'lis' AND table_name = 'tlyn_hsl_lab'
    AND column_name = 'nm_pelaksana';
  ASSERT v_width = 150, format('tlyn_hsl_lab.nm_pelaksana expected 150, got %s', v_width);

  SELECT character_maximum_length INTO v_width
  FROM information_schema.columns
  WHERE table_schema = 'lis' AND table_name = 'order_glukometer'
    AND column_name = 'nm_pelaksana';
  ASSERT v_width = 150, format('order_glukometer.nm_pelaksana expected 150, got %s', v_width);

  -- ---------- Fixture nama panjang (60 karakter) + nama pendek
  INSERT INTO lis.tlyn_hsl_lab (
    no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
    tgl_tindakan, tgl_hasil, userid, tgl_daftar, nm_pelaksana,
    send_status, send_status_2
  )
  VALUES
    ('T035-1', 'T035-L1', 'T035PK', '1900-01-01 08:00', '1900-01-01 09:00',
     'U1', '1900-01-01 07:50', v_name, 1, 1),
    ('T035-2', 'T035-L2', 'T035PK', '1900-01-01 08:00', '1900-01-01 09:30',
     'U2', '1900-01-01 07:50', 'Dokter Pendek', 1, 1);

  -- ---------- Nilai tersimpan utuh
  SELECT MAX(length(nm_pelaksana)) INTO v_len
  FROM lis.tlyn_hsl_lab
  WHERE no_pendaftaran_lab LIKE 'T035-%';
  ASSERT v_len = length(v_name), format('stored name expected %s chars, got %s', length(v_name), v_len);

  -- ---------- fn_kinerja_detail mempertahankan nama penuh
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_kinerja_detail('1900-01-01 00:00', '1900-01-03 00:00',
                             '', v_name, '', 10, 0) d
  WHERE d.no_pendaftaran_lab = 'T035-L1'
    AND length(d.nm_pelaksana) = length(v_name);
  ASSERT v_cnt = 1, format('fn_kinerja_detail expected 1 full-name row, got %s', v_cnt);

  -- ---------- fn_kinerja_by_doctor mengelompokkan nama penuh, bukan terpotong
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_kinerja_by_doctor('1900-01-01 00:00', '1900-01-03 00:00', '', '', 60) d
  WHERE length(d.nm_pelaksana) = length(v_name);
  ASSERT v_cnt = 1, format('fn_kinerja_by_doctor expected 1 full-name row, got %s', v_cnt);

  -- ---------- fn_tarikan_detail mempertahankan nama penuh
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_tarikan_detail('1900-01-01 00:00', '1900-01-03 00:00',
                             '', '', NULL, NULL, 10) d
  WHERE d.no_pendaftaran_lab = 'T035-L1'
    AND length(d.nm_pelaksana) = length(v_name);
  ASSERT v_cnt = 1, format('fn_tarikan_detail expected 1 full-name row, got %s', v_cnt);

  -- ---------- fn_tarikan_doctor_options mempertahankan nama penuh
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_tarikan_doctor_options(500) d
  WHERE length(d.nm_pelaksana) = length(v_name);
  ASSERT v_cnt = 1, format('fn_tarikan_doctor_options expected 1 full-name row, got %s', v_cnt);
END
$$;

ROLLBACK;