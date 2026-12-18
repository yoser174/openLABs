-- 0039_nomor_lab_worklist_test.sql
-- Uji nomor lab worklist_header: format YYMMDD+4 digit, reset harian,
-- trigger insert, re-upsert tidak mengubah/menghabiskan nomor, proteksi
-- UNIQUE, dan penolakan overflow di atas 9999. Fixture di-ROLLBACK.

BEGIN;

SET search_path TO lis, public;

DO $$
DECLARE
  v_prefix text;
  v_seq1   integer;
  v_seq2   integer;
  v_lab1   text;
  v_lab2   text;
  v_last   integer;
  v_width  integer;
  v_at     date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  DELETE FROM lis.nomor_lab_counter
   WHERE tanggal IN (DATE '1999-01-01', DATE '1999-01-02', DATE '1999-01-03');

  -- ---------- Format + urut + reset harian (tanggal tetap, deterministik)
  ASSERT lis.fn_next_nomor_lab(DATE '1999-01-01') = '9901010001',
    'nomor pertama harus 0001';
  ASSERT lis.fn_next_nomor_lab(DATE '1999-01-01') = '9901010002',
    'nomor berikutnya harus 0002';
  ASSERT lis.fn_next_nomor_lab(DATE '1999-01-02') = '9901020001',
    'ganti hari harus reset ke 0001';

  -- ---------- Lebar kolom
  SELECT character_maximum_length INTO v_width
    FROM information_schema.columns
   WHERE table_schema = 'lis' AND table_name = 'worklist_header'
     AND column_name = 'nomor_lab';
  ASSERT v_width = 10, format('nomor_lab harus varchar(10), dapat %s', v_width);

  -- ---------- Trigger: registrasi baru mendapat nomor berurutan
  INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
  VALUES ('T039-A', 'RM039A', 'Fixture Nomor Lab A',
          to_char(now(), 'DD/MM/YYYY HH24:MI:SS'))
  RETURNING nomor_lab INTO v_lab1;

  INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
  VALUES ('T039-B', 'RM039B', 'Fixture Nomor Lab B',
          to_char(now(), 'DD/MM/YYYY HH24:MI:SS'))
  RETURNING nomor_lab INTO v_lab2;

  v_prefix := to_char(v_at, 'YYMMDD');
  ASSERT v_lab1 ~ '^[0-9]{10}$',
    format('nomor lab harus 10 digit, dapat %s', v_lab1);
  ASSERT left(v_lab1, 6) = v_prefix,
    format('prefix tanggal harus %s, dapat %s', v_prefix, v_lab1);
  v_seq1 := right(v_lab1, 4)::int;
  v_seq2 := right(v_lab2, 4)::int;
  ASSERT v_seq2 = v_seq1 + 1,
    format('nomor harus berurutan: %s lalu %s', v_lab1, v_lab2);

  -- ---------- Re-upsert tidak mengubah nomor dan tidak memakai counter
  SELECT last_seq INTO v_last
    FROM lis.nomor_lab_counter WHERE tanggal = v_at;

  INSERT INTO lis.worklist_header (no_pendaftaran, norm, nama, tanggal_terima)
  VALUES ('T039-A', 'RM039A', 'Fixture Nomor Lab A (update)',
          to_char(now(), 'DD/MM/YYYY HH24:MI:SS'))
  ON CONFLICT (no_pendaftaran) DO UPDATE SET nama = EXCLUDED.nama;

  ASSERT (SELECT nomor_lab FROM lis.worklist_header
           WHERE no_pendaftaran = 'T039-A') = v_lab1,
    're-upsert tidak boleh mengubah nomor lab';
  ASSERT (SELECT last_seq FROM lis.nomor_lab_counter
           WHERE tanggal = v_at) = v_last,
    're-upsert tidak boleh menghabiskan nomor';

  -- ---------- Proteksi UNIQUE
  BEGIN
    INSERT INTO lis.worklist_header
      (no_pendaftaran, norm, nama, tanggal_terima, nomor_lab)
    VALUES ('T039-C', 'RM039C', 'Fixture Duplikat',
            to_char(now(), 'DD/MM/YYYY HH24:MI:SS'), v_lab1);
    ASSERT false, 'nomor lab duplikat harus ditolak UNIQUE';
  EXCEPTION
    WHEN unique_violation THEN
      NULL;
  END;

  -- ---------- Format selain 10 digit ditolak CHECK
  BEGIN
    INSERT INTO lis.worklist_header
      (no_pendaftaran, norm, nama, tanggal_terima, nomor_lab)
    VALUES ('T039-D', 'RM039D', 'Fixture Format Salah',
            to_char(now(), 'DD/MM/YYYY HH24:MI:SS'), 'ABC');
    ASSERT false, 'nomor lab bukan 10 digit harus ditolak CHECK';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  -- ---------- Overflow > 9999 ditolak
  INSERT INTO lis.nomor_lab_counter (tanggal, last_seq)
  VALUES (DATE '1999-01-03', 9998)
  ON CONFLICT (tanggal) DO UPDATE SET last_seq = 9998;

  ASSERT lis.fn_next_nomor_lab(DATE '1999-01-03') = '9901039999',
    'seq 9999 masih valid';

  BEGIN
    PERFORM lis.fn_next_nomor_lab(DATE '1999-01-03');
    ASSERT false, 'seq di atas 9999 harus ditolak';
  EXCEPTION
    WHEN SQLSTATE 'P0001' THEN
      NULL;
  END;
END
$$;

-- Bersihkan fixture (dalam transaksi, tidak persist)
DELETE FROM lis.worklist_header
 WHERE no_pendaftaran IN ('T039-A', 'T039-B', 'T039-C', 'T039-D');
DELETE FROM lis.nomor_lab_counter
 WHERE tanggal IN (DATE '1999-01-01', DATE '1999-01-02', DATE '1999-01-03');

ROLLBACK;
