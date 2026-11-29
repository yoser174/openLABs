-- 0034_tarikan_data_bulanan_test.sql
-- Uji fn_tarikan_summary (KPI + tren + prev), fn_tarikan_detail (keyset),
-- fn_tarikan_doctor_options, dan seed menu Report.
-- Fixture memakai tanggal 1900 agar tidak bercampur data operasional.

BEGIN;

INSERT INTO lis.test (id, kode, nama, aktif, kelompok_test_id)
VALUES ('T034-T-PK', 'T034PK', 'Darah Rutin Uji 0034', 'Y', 0),
       ('T034-T-MK', 'T034MK', 'Biakan Kultur Uji 0034', 'Y', 0)
ON CONFLICT (id) DO UPDATE SET kode = EXCLUDED.kode, nama = EXCLUDED.nama;

INSERT INTO lis.worklist_header
  (no_pendaftaran, norm, nama, ruangan, cara_bayar, rujukan, tanggal_terima)
VALUES
  ('T034-1', 'N0034A', 'Pasien Uji Satu', 'Rawat Inap', 'BPJS', 'Puskesmas Uji', '1900-01-01 07:00'),
  ('T034-2', 'N0034B', 'Pasien Uji Dua',  'Poliklinik', 'Umum', 'Rujukan Uji',  '1900-01-01 07:00'),
  ('T034-3', 'N0034A', 'Pasien Uji Satu', 'IGD',        'BPJS', NULL,           '1900-01-01 07:00')
ON CONFLICT (no_pendaftaran) DO NOTHING;

INSERT INTO lis.tlyn_hsl_lab
  (no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
   tgl_tindakan, tgl_hasil, userid, tgl_daftar, nm_pelaksana,
   send_status, send_status_2)
VALUES
  ('T034-1', 'T034-1', 'T034PK', '1900-01-01 08:00', '1900-01-01 09:00', 'U1', '1900-01-01 07:50', 'Dokter Uji A', 1, 1),
  ('T034-2', 'T034-2', 'T034MK', '1900-01-02 08:00', '1900-01-02 08:30', 'U2', '1900-01-02 07:50', 'Dokter Uji B', 1, 1),
  ('T034-3', 'T034-3', 'T034PK', '1900-01-02 06:30', '1900-01-02 07:00', 'U3', '1900-01-02 07:50', 'Dokter Uji A', 1, 1),
  ('T034-1', 'T034-1', 'T034MK', '1900-01-02 09:00', '1900-01-02 10:00', 'U4', '1900-01-02 07:50', 'Dokter Uji B', 1, 1),
  ('T034-2', 'T034-2', 'T034PK', '1900-01-03 08:00', '1900-01-03 09:00', 'U5', '1900-01-03 07:50', 'Dokter Uji A', 1, 0),
  ('T034-3', 'T034-3', 'T034PK', '1900-02-15 08:00', '1900-02-15 09:00', 'U6', '1900-02-15 07:50', 'Dokter Uji A', 1, 1),
  ('T034-1', 'T034-1', 'T034PK', '1899-12-20 08:00', '1899-12-20 09:00', 'U7', '1899-12-20 07:50', 'Dokter Uji A', 1, 1);

DO $$
DECLARE
  r         record;
  v_cnt     integer;
  v_txt     text;
  v_ts      timestamp;
  v_id      integer;
  v_total   bigint;
BEGIN
  -- ---------- Summary Januari (daily mode)
  SELECT * INTO r
  FROM lis.fn_tarikan_summary('1900-01-01 00:00', '1900-02-01 00:00', '', '');

  ASSERT r.total = 4, format('summary total expected 4, got %s', r.total);
  ASSERT r.patients = 2, format('patients expected 2, got %s', r.patients);
  ASSERT r.tindakan = 2, format('tindakan expected 2, got %s', r.tindakan);
  ASSERT r.doctors = 2, format('doctors expected 2, got %s', r.doctors);
  ASSERT r.active_days = 2, format('active_days expected 2, got %s', r.active_days);
  ASSERT r.prev_total = 1, format('prev_total expected 1, got %s', r.prev_total);
  ASSERT r.trend_mode = 'hari', format('trend_mode expected hari, got %s', r.trend_mode);
  ASSERT jsonb_array_length(r.trend) = 2,
    format('trend buckets expected 2, got %s', jsonb_array_length(r.trend));
  ASSERT (r.trend -> 1 ->> 'total')::bigint = 3,
    format('trend second bucket expected 3, got %s', r.trend -> 1 ->> 'total');

  -- ---------- Filter divisi
  SELECT * INTO r
  FROM lis.fn_tarikan_summary('1900-01-01 00:00', '1900-02-01 00:00', 'MK', '');
  ASSERT r.total = 2, format('MK total expected 2, got %s', r.total);

  -- ---------- Filter dokter
  SELECT * INTO r
  FROM lis.fn_tarikan_summary('1900-01-01 00:00', '1900-02-01 00:00', '', 'Dokter Uji B');
  ASSERT r.total = 2, format('dokter B total expected 2, got %s', r.total);
  ASSERT r.doctors = 1, format('dokter B doctors expected 1, got %s', r.doctors);

  -- ---------- Mode bulanan (rentang 59 hari)
  SELECT * INTO r
  FROM lis.fn_tarikan_summary('1900-01-01 00:00', '1900-03-01 00:00', '', '');
  ASSERT r.trend_mode = 'bulan', format('trend_mode expected bulan, got %s', r.trend_mode);
  ASSERT jsonb_array_length(r.trend) = 2,
    format('monthly buckets expected 2, got %s', jsonb_array_length(r.trend));
  ASSERT (r.trend -> 1 ->> 'total')::bigint = 1,
    format('Feb bucket expected 1, got %s', r.trend -> 1 ->> 'total');

  -- ---------- Detail keyset halaman 1
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_tarikan_detail('1900-01-01 00:00', '1900-02-01 00:00', '', '', NULL, NULL, 2);
  ASSERT v_cnt = 2, format('detail page1 expected 2 rows, got %s', v_cnt);

  SELECT d.tgl_hasil_cursor, d.id INTO v_ts, v_id
  FROM lis.fn_tarikan_detail('1900-01-01 00:00', '1900-02-01 00:00', '', '', NULL, NULL, 2) d
  ORDER BY d.tgl_hasil DESC, d.id DESC
  LIMIT 1;

  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_tarikan_detail('1900-01-01 00:00', '1900-02-01 00:00', '', '',
                             v_ts::timestamp, v_id, 2);
  ASSERT v_cnt = 2, format('detail page2 expected 2 rows, got %s', v_cnt);

  -- ---------- Detail membawa kolom pasien dari worklist
  SELECT d.norm, d.nama_pasien, d.nm_tindakan INTO r
  FROM lis.fn_tarikan_detail('1900-01-01 00:00', '1900-02-01 00:00', '', '', NULL, NULL, 1) d;
  ASSERT r.norm = 'N0034A', format('detail norm expected N0034A, got %s', r.norm);
  ASSERT r.nama_pasien = 'Pasien Uji Satu', format('detail patient got %s', r.nama_pasien);
  ASSERT r.nm_tindakan = 'Darah Rutin Uji 0034', format('detail test got %s', r.nm_tindakan);

  -- ---------- Opsi dokter
  SELECT total INTO v_total
  FROM lis.fn_tarikan_doctor_options(500)
  WHERE nm_pelaksana = 'Dokter Uji A';
  ASSERT v_total = 4, format('options dokter A expected 4, got %s', v_total);

  -- ---------- Menu Report
  SELECT COUNT(*) INTO v_cnt
  FROM lis.menu_child
  WHERE name = 'TUniRepTarikanDataBulanan'
    AND menu_id = 4
    AND flg_active = 1;
  ASSERT v_cnt = 1, 'menu TUniRepTarikanDataBulanan belum terdaftar di menu Report';

  RAISE NOTICE 'PASS 0034_tarikan_data_bulanan_test';
END
$$;

ROLLBACK;