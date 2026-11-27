\set ON_ERROR_STOP on
SET TIME ZONE 'UTC';

DO $$
DECLARE
  y int;
  m int;
  d int;
BEGIN
  SELECT years, months, days INTO y, m, d
    FROM lis.fn_patient_age('2000-01-15'::date, '2026-11-18'::date);
  ASSERT y = 26 AND m = 10 AND d = 3,
    format('fn_patient_age salah: %s/%s/%s', y, m, d);
END
$$;

DO $$
BEGIN
  ASSERT lis.fn_render_pattern('{YY}{MM}', '2026-11-18 12:00:00+00'::timestamptz) = '2611',
    'fn_render_pattern {YY}{MM} gagal';
  ASSERT lis.fn_render_pattern('LAB-{YYYYMMDD}-', '2026-11-18 12:00:00+00'::timestamptz) = 'LAB-20261118-',
    'fn_render_pattern literal gagal';
  ASSERT lis.fn_render_pattern(NULL, now()) = '',
    'fn_render_pattern NULL harus string kosong';
END
$$;

DO $$
DECLARE
  r record;
BEGIN
  SELECT * INTO r FROM lis.fn_normal_range(-1, -1);
  ASSERT r.nilai_min = '0' AND r.nilai_max = '0'
     AND r.rujukan = '' AND r.keterangan = '' AND r.flg_auto = 'N',
    'default fn_normal_range salah';
END
$$;

DO $$
BEGIN
  ASSERT lis.fn_test_price(-1) = 0,
    'fn_test_price untuk test tidak ada harus 0';
END
$$;
