-- 0038_test_label_tube_test.sql
-- Uji mapping label per test: normalisasi kode, qty, replace vs fallback,
-- dan konsistensi barcode tabung hasil mapping dengan Sample Receive.
-- Fixture memakai kode/id khusus dan di-ROLLBACK.

BEGIN;

SET search_path TO lis, public;

DO $$
DECLARE
  v_cnt integer;
  v_tube integer;
  v_qty integer;
  v_barcode text;
BEGIN
  -- ---------- Normalisasi kode
  ASSERT lis.fn_label_kode(' 1985' || chr(13) || chr(10)) = '1985',
    'fn_label_kode harus membuang spasi/CR/LF';
  ASSERT lis.fn_label_kode('abc' || chr(9)) = 'ABC',
    'fn_label_kode harus uppercase dan membuang TAB';

  -- ---------- Fixture: dua baris test kode sama (satu ber-CRLF), tube default 1
  INSERT INTO lis.test (id, kode, nama, tube_id, organisasi_id)
  VALUES
    ('T038TEST1', 'T038X', 'Fixture label 1', 1, 1),
    ('T038TEST2', 'T038X' || chr(13) || chr(10), 'Fixture label 2', 1, 1);

  -- Tanpa mapping: fallback ke default tube, duplikat kode tidak menggandakan
  SELECT count(*), min(tube_id), min(qty)
    INTO v_cnt, v_tube, v_qty
  FROM lis.v_test_label_tube
  WHERE test_kode = 'T038X';

  ASSERT v_cnt = 1, format('fallback harus 1 baris, dapat %s', v_cnt);
  ASSERT v_tube = 1, format('fallback tube harus 1, dapat %s', v_tube);
  ASSERT v_qty = (SELECT LEAST(GREATEST(COALESCE(print_qty, 1), 1), 99)
                  FROM lis.tubes WHERE id = 1),
    format('fallback qty harus print_qty tube 1, dapat %s', v_qty);

  -- ---------- Mapping menggantikan default
  INSERT INTO lis.test_label_tube (test_kode, tube_id, qty)
  VALUES ('t038x', 6, 2);

  SELECT count(*), min(tube_id), min(qty)
    INTO v_cnt, v_tube, v_qty
  FROM lis.v_test_label_tube
  WHERE test_kode = 'T038X';

  ASSERT v_cnt = 1, format('mapped harus 1 baris, dapat %s', v_cnt);
  ASSERT v_tube = 6, format('mapped tube harus 6, dapat %s', v_tube);
  ASSERT v_qty = 2, format('mapped qty harus 2, dapat %s', v_qty);

  -- ---------- ON CONFLICT update qty
  INSERT INTO lis.test_label_tube (test_kode, tube_id, qty)
  VALUES ('T038X', 6, 3)
  ON CONFLICT (test_kode, tube_id) DO UPDATE
    SET qty = excluded.qty, updated_at = now();

  SELECT qty INTO v_qty
  FROM lis.v_test_label_tube
  WHERE test_kode = 'T038X' AND tube_id = 6;

  ASSERT v_qty = 3, format('qty setelah upsert harus 3, dapat %s', v_qty);

  -- ---------- Barcode hasil mapping = kode tube hasil view
  SELECT substr('123456789012' || tb.kode, 13) INTO v_barcode
  FROM lis.v_test_label_tube m
  JOIN lis.tubes tb ON tb.id = m.tube_id
  WHERE m.test_kode = 'T038X';

  ASSERT v_barcode = (SELECT kode FROM lis.tubes WHERE id = 6),
    format('barcode tube mapping harus %s, dapat %s', 
           (SELECT kode FROM lis.tubes WHERE id = 6), v_barcode);

  -- ---------- CHECK qty 0 ditolak
  BEGIN
    INSERT INTO lis.test_label_tube (test_kode, tube_id, qty)
    VALUES ('T038X', 5, 0);
    ASSERT false, 'qty 0 harus ditolak CHECK';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  -- ---------- Hapus mapping -> kembali ke default
  DELETE FROM lis.test_label_tube WHERE test_kode = 'T038X';

  SELECT count(*), min(tube_id), min(qty)
    INTO v_cnt, v_tube, v_qty
  FROM lis.v_test_label_tube
  WHERE test_kode = 'T038X';

  ASSERT v_cnt = 1 AND v_tube = 1,
    format('setelah delete harus fallback tube 1, dapat cnt=%s tube=%s',
           v_cnt, v_tube);
END
$$;

-- Bersihkan fixture (dalam transaksi, tidak persist)
DELETE FROM lis.test_label_tube WHERE test_kode = 'T038X';
DELETE FROM lis.test WHERE id IN ('T038TEST1', 'T038TEST2');

ROLLBACK;
