-- 0032_kinerja_dokter_report_test.sql
-- Uji view lis.v_kinerja_validasi, klasifikasi PK/MK dari master test, override divisi,
-- KPI/tren/per dokter/per tindakan/detail, state sync, dan seed menu Report.
-- Fixture memakai tanggal 1900 agar tidak bercampur dengan data operasional.

BEGIN;

-- Master test uji (dibersihkan oleh ROLLBACK)
INSERT INTO lis.test (id, kode, nama, aktif, kelompok_test_id)
VALUES ('T0032-PK', 'T032PK', 'Darah Rutin Uji 0032', 'Y', 0),
       ('T0032-MK', 'T032MK', 'Biakan Kultur Uji 0032', 'Y', 0)
ON CONFLICT (id) DO UPDATE SET kode = EXCLUDED.kode, nama = EXCLUDED.nama;

INSERT INTO lis.tlyn_hsl_lab (
  no_pendaftaran, no_pendaftaran_lab, kd_tindakan_periksa,
  tgl_tindakan, tgl_hasil, userid, tgl_daftar, nm_pelaksana,
  send_status, send_status_2
)
VALUES
  ('T032-1', 'T032-L1', 'T032PK', '1900-01-01 08:00', '1900-01-01 09:00', 'U1', '1900-01-01 07:50', 'Dokter Uji Satu', 1, 1),
  ('T032-2', 'T032-L2', 'T032PK', '1900-01-01 08:00', '1900-01-01 10:00', 'U2', '1900-01-01 07:50', 'Dokter Uji Satu', 1, 1),
  ('T032-3', 'T032-L3', 'T032MK', '1900-01-01 08:00', '1900-01-01 08:30', 'U3', '1900-01-01 07:50', 'Dokter Uji Dua',  1, 1),
  ('T032-4', 'T032-L4', 'T032MK', '1900-01-02 08:00', '1900-01-02 08:20', 'U4', '1900-01-02 07:50', 'Dokter Uji Dua',  1, 1),
  ('T032-5', 'T032-L5', 'T032MK', '1900-01-02 08:00', '1900-01-02 08:00', 'U5', '1900-01-02 07:50', 'Dokter Uji Satu', 1, 1),
  ('T032-6', 'T032-L6', 'T032PK', NULL,                  '1900-01-02 11:00', 'U6', '1900-01-02 07:50', 'Dokter Uji Tiga', 1, 1),
  ('T032-7', 'T032-L7', 'T032XX', '1900-01-05 08:00',   '1900-01-05 08:10', 'U7', '1900-01-05 07:50', 'Dokter Uji Tiga', 1, 1);

INSERT INTO lis.kinerja_dokter_pk_state (stream_name, watermark_ts, watermark_id, rows_synced_total)
VALUES ('kinerja_dokter_pk', '1900-01-03 00:00', 0, 6),
       ('kinerja_dokter_mk', '1900-01-03 00:00', 0, 3);

DO $$
DECLARE
  r      record;
  v_cnt  integer;
  v_days integer;
  v_bool boolean;
  v_txt  text;
BEGIN
  -- ---------- Klasifikasi PK/MK dari master test
  SELECT COUNT(*) INTO v_cnt
  FROM lis.v_kinerja_validasi v
  WHERE v.no_pendaftaran_lab LIKE 'T032-%'
    AND v.divisi = 'MK';
  ASSERT v_cnt = 3, format('Expected 3 MK rows, got %s', v_cnt);

  SELECT divisi_source INTO v_txt
  FROM lis.v_kinerja_validasi
  WHERE no_pendaftaran_lab = 'T032-L3';
  ASSERT v_txt = 'MASTER', format('Expected divisi_source MASTER, got %s', v_txt);

  SELECT has_test_master INTO v_bool
  FROM lis.v_kinerja_validasi
  WHERE no_pendaftaran_lab = 'T032-L7';
  ASSERT v_bool = false, 'Expected T032XX has_test_master = false';

  -- ---------- KPI (2 hari bersih + 1 baris di luar periode)
  SELECT * INTO r
  FROM lis.fn_kinerja_kpi('1900-01-01 00:00', '1900-01-03 00:00', '', '', 60);
  ASSERT r.total = 6, format('KPI total expected 6, got %s', r.total);
  ASSERT r.total_pk = 3 AND r.total_mk = 3,
    format('KPI PK/MK expected 3/3, got %s/%s', r.total_pk, r.total_mk);
  ASSERT r.doctors = 3, format('KPI doctors expected 3, got %s', r.doctors);
  ASSERT r.median_tat = 45.0, format('KPI median expected 45.0, got %s', r.median_tat);
  ASSERT r.p90_tat = 102.0, format('KPI p90 expected 102.0, got %s', r.p90_tat);
  ASSERT r.on_time_pct = 75.0, format('KPI on_time expected 75.0, got %s', r.on_time_pct);
  ASSERT r.tat_coverage_pct = 66.7, format('KPI coverage expected 66.7, got %s', r.tat_coverage_pct);
  ASSERT r.prev_total = 0, format('KPI prev_total expected 0, got %s', r.prev_total);

  SELECT * INTO r
  FROM lis.fn_kinerja_kpi('1900-01-01 00:00', '1900-01-03 00:00', 'MK', '', 60);
  ASSERT r.total = 3 AND r.on_time_pct = 100.0,
    format('KPI MK expected total 3 / 100.0%%, got %s / %s', r.total, r.on_time_pct);

  -- ---------- Tren harian
  SELECT * INTO r FROM lis.fn_kinerja_daily('1900-01-01 00:00', '1900-01-03 00:00', '', '')
  WHERE kerja_tgl = '1900-01-01';
  ASSERT r.total = 3 AND r.total_pk = 2 AND r.total_mk = 1,
    format('Daily day1 expected 3 (2/1), got %s (%s/%s)', r.total, r.total_pk, r.total_mk);
  ASSERT r.median_tat = 60.0, format('Daily day1 median expected 60.0, got %s', r.median_tat);

  SELECT * INTO r FROM lis.fn_kinerja_daily('1900-01-01 00:00', '1900-01-03 00:00', '', '')
  WHERE kerja_tgl = '1900-01-02';
  ASSERT r.total = 3 AND r.total_pk = 1 AND r.total_mk = 2,
    format('Daily day2 expected 3 (1/2), got %s (%s/%s)', r.total, r.total_pk, r.total_mk);

  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_kinerja_daily('1900-01-01 00:00', '1900-01-04 00:00', '', '');
  ASSERT v_cnt = 3, format('Daily expected 3 generated days, got %s', v_cnt);

  -- ---------- Distribusi TAT
  SELECT SUM(total), COUNT(*) INTO v_cnt, v_days
  FROM lis.fn_kinerja_tat_buckets('1900-01-01 00:00', '1900-01-03 00:00', '', '');
  ASSERT v_cnt = 4, format('TAT buckets expected sum 4, got %s', v_cnt);
  ASSERT v_days = 3, format('TAT buckets expected 3 buckets, got %s', v_days);

  -- ---------- Per dokter
  SELECT * INTO r FROM lis.fn_kinerja_by_doctor('1900-01-01 00:00', '1900-01-03 00:00', '', '', 60)
  WHERE nm_pelaksana = 'Dokter Uji Satu';
  ASSERT r.total = 3 AND r.total_pk = 2 AND r.total_mk = 1,
    format('Doctor1 expected 3 (2/1), got %s (%s/%s)', r.total, r.total_pk, r.total_mk);
  ASSERT r.divisi = 'PK', format('Doctor1 dominant division expected PK, got %s', r.divisi);
  ASSERT r.active_days = 2 AND r.per_day = 1.5,
    format('Doctor1 active_days/per_day expected 2/1.5, got %s/%s', r.active_days, r.per_day);
  ASSERT r.median_tat = 90.0 AND r.on_time_pct = 50.0,
    format('Doctor1 median/on_time expected 90.0/50.0, got %s/%s', r.median_tat, r.on_time_pct);

  SELECT * INTO r FROM lis.fn_kinerja_by_doctor('1900-01-01 00:00', '1900-01-03 00:00', '', '', 60)
  WHERE nm_pelaksana = 'Dokter Uji Dua';
  ASSERT r.divisi = 'MK' AND r.median_tat = 25.0 AND r.on_time_pct = 100.0,
    format('Doctor2 expected MK/25.0/100.0, got %s/%s/%s', r.divisi, r.median_tat, r.on_time_pct);

  -- ---------- Per tindakan
  SELECT * INTO r FROM lis.fn_kinerja_by_test('1900-01-01 00:00', '1900-01-03 00:00', '', '')
  WHERE kd_tindakan = 'T032MK';
  ASSERT r.total = 3 AND r.divisi = 'MK' AND r.doctor_count = 2,
    format('ByTest MK expected 3/MK/2, got %s/%s/%s', r.total, r.divisi, r.doctor_count);

  -- ---------- Detail + paging
  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_kinerja_detail('1900-01-01 00:00', '1900-01-03 00:00', '', '', 'T032PK', 2, 0);
  ASSERT v_cnt = 2, format('Detail page1 expected 2 rows, got %s', v_cnt);

  SELECT * INTO r
  FROM lis.fn_kinerja_detail('1900-01-01 00:00', '1900-01-03 00:00', '', '', 'T032PK', 2, 0);
  ASSERT r.total_count = 3, format('Detail total_count expected 3, got %s', r.total_count);

  SELECT COUNT(*) INTO v_cnt
  FROM lis.fn_kinerja_detail('1900-01-01 00:00', '1900-01-03 00:00', '', '', 'T032PK', 2, 2);
  ASSERT v_cnt = 1, format('Detail page2 expected 1 row, got %s', v_cnt);

  -- ---------- Override divisi manual
  INSERT INTO lis.kinerja_divisi_map (kd_tindakan, divisi, keterangan)
  VALUES ('T032PK', 'MK', 'uji override 0032');
  BEGIN
    SELECT * INTO r
    FROM lis.fn_kinerja_kpi('1900-01-01 00:00', '1900-01-03 00:00', 'MK', '', 60);
    ASSERT r.total = 6, format('Override expected all 6 as MK, got %s', r.total);

    SELECT divisi_source INTO v_txt
    FROM lis.v_kinerja_validasi
    WHERE no_pendaftaran_lab = 'T032-L1';
    ASSERT v_txt = 'OVERRIDE', format('Expected divisi_source OVERRIDE, got %s', v_txt);
  EXCEPTION
    WHEN OTHERS THEN
      DELETE FROM lis.kinerja_divisi_map WHERE kd_tindakan = 'T032PK';
      RAISE;
  END;
  DELETE FROM lis.kinerja_divisi_map WHERE kd_tindakan = 'T032PK';

  -- ---------- Opsi filter
  SELECT COUNT(*) INTO v_cnt FROM lis.fn_kinerja_doctor_options(100000);
  ASSERT v_cnt >= 3, format('Doctor options expected >= 3, got %s', v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM lis.fn_kinerja_test_options(100000);
  ASSERT v_cnt >= 2, format('Test options expected >= 2, got %s', v_cnt);

  -- ---------- State sync & operasional
  SELECT COUNT(*) INTO v_cnt FROM lis.fn_kinerja_sync_state();
  ASSERT v_cnt >= 2, format('Sync state expected >= 2 streams, got %s', v_cnt);

  SELECT COUNT(*), MAX(window_days) INTO v_cnt, v_days
  FROM lis.fn_kinerja_ops(4);
  ASSERT v_cnt = 1, format('Ops summary expected exactly 1 row, got %s', v_cnt);
  ASSERT v_days = 30, format('Ops window_days expected 30, got %s', v_days);

  -- ---------- Seed menu Report
  SELECT COUNT(*) INTO v_cnt
  FROM lis.menu_child
  WHERE name = 'TUniRepKinerjaDokter' AND menu_id = 4 AND flg_active = 1;
  ASSERT v_cnt = 1, format('Menu TUniRepKinerjaDokter expected 1 active row, got %s', v_cnt);

  RAISE NOTICE 'PASS 0032_kinerja_dokter_report_test: divisi, KPI, tren, dokter, tindakan, detail, override, state & menu OK';
END $$;

ROLLBACK;