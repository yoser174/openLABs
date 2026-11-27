\set ON_ERROR_STOP on

DO $$
BEGIN
  ASSERT lis.password('qoder-test') = '*06087793EC9B6972F4C656F56F7265129557DCC7',
    'password() harus sama dengan MySQL: ' || coalesce(lis.password('qoder-test'), 'NULL');
  ASSERT lis.password(NULL) IS NULL, 'password(NULL) harus NULL';
END
$$;

DO $$
BEGIN
  -- %m = bulan (bug historis aplikasi), %s = detik. Harus meniru MySQL persis.
  ASSERT lis.date_format('2026-03-05 17:42:09'::timestamp, '%Y-%m-%d %H:%m:%s') = '2026-03-05 17:03:09',
    'date_format %Y-%m-%d %H:%m:%s -> ' || lis.date_format('2026-03-05 17:42:09'::timestamp, '%Y-%m-%d %H:%m:%s');
  ASSERT lis.date_format('2026-03-05 17:42:09'::timestamp, '%d-%m-%Y') = '05-03-2026',
    'date_format %d-%m-%Y';
  ASSERT lis.date_format('1985-07-09'::timestamp, '%d%m%y') = '090785',
    'date_format %d%m%y';
  ASSERT lis.date_format('2026-03-05 17:42:09'::timestamp, '%H:%i:%s') = '17:42:09',
    'date_format %H:%i:%s';
  ASSERT lis.date_format('2026-03-05 17:42:09'::timestamp, '%d/%m/%Y %T') = '05/03/2026 17:42:09',
    'date_format %d/%m/%Y %T';
  ASSERT lis.date_format('2026-03-05 00:00:00'::timestamp, '%h:%i %p') = '12:00 AM',
    'date_format %h:%i %p';
  ASSERT lis.date_format('2026-03-05 13:05:00'::timestamp, '%l:%i %p') = '1:05 PM',
    'date_format %l:%i %p';

  -- Timestamptz memakai zona Asia/Jakarta.
  ASSERT lis.date_format('2026-03-05 17:42:09+07'::timestamptz, '%Y-%m-%d %H:%i:%s') = '2026-03-05 17:42:09',
    'date_format timestamptz harus konversi Asia/Jakarta';

  -- Teks: format MySQL yang dikenali tetap jalan, format ambigu (dd/mm/yyyy) -> NULL.
  ASSERT lis.date_format('2024-01-15 10:20:30', '%d/%m/%Y') = '15/01/2024',
    'date_format text ISO';
  ASSERT lis.date_format('20240115', '%d/%m/%Y') = '15/01/2024',
    'date_format text YYYYMMDD';
  ASSERT lis.date_format('15/01/2024', '%d/%m/%Y') IS NULL,
    'date_format text dd/mm/yyyy harus NULL seperti MySQL';
END
$$;

DO $$
BEGIN
  ASSERT lis.str_to_date('20240115', '%Y%m%D') = timestamp '2024-01-15',
    'str_to_date %Y%m%D';
  ASSERT lis.str_to_date('20240115', '%Y%m%d') = timestamp '2024-01-15',
    'str_to_date %Y%m%d';
  ASSERT lis.str_to_date('153045', '%H%i%s') = timestamp '1970-01-01 15:30:45',
    'str_to_date time-only';
  ASSERT lis.str_to_date('01/01/2022 00:06:55', '%d/%m/%Y %H:%i:%s') = timestamp '2022-01-01 00:06:55',
    'str_to_date dmy hms';
  ASSERT lis.str_to_date('01/01/2022', '%d/%m/%Y') = timestamp '2022-01-01',
    'str_to_date date-only';
  ASSERT lis.str_to_date('2022-01-01', '%d/%m/%Y') IS NULL,
    'str_to_date format tidak cocok harus NULL';
  ASSERT lis.str_to_date('01/01/2022 00:06:55', '%d/%m/%Y') IS NULL,
    'str_to_date sisa karakter harus NULL';
END
$$;

DO $$
BEGIN
  ASSERT lis.timestampdiff('YEAR',  '1980-05-10'::date, '2026-11-18'::date) = 46,
    'timestampdiff YEAR';
  ASSERT lis.timestampdiff('year',  '1980-05-10'::date, '2026-11-18'::date) = 46,
    'timestampdiff year lowercase';
  ASSERT lis.timestampdiff('MONTH', '1980-05-10'::date, '2026-11-18'::date) = 558,
    'timestampdiff MONTH';
  ASSERT lis.timestampdiff('DAY',   '1980-05-10'::date, '2026-11-18'::date) = 16993,
    'timestampdiff DAY';
  ASSERT lis.timestampdiff('HOUR',  '2026-11-18 08:00:00'::timestamp, '2026-11-18 10:30:00'::timestamp) = 2,
    'timestampdiff HOUR memotong ke bawah';
  ASSERT lis.timestampdiff('MINUTE', '2026-11-18 08:00:00'::timestamp, '2026-11-18 10:30:45'::timestamp) = 150,
    'timestampdiff MINUTE';
  ASSERT lis.timestampdiff('YEAR',  '2026-11-18'::date, '1980-05-10'::date) = -46,
    'timestampdiff YEAR negatif';
END
$$;

DO $$
BEGIN
  ASSERT lis.substring_index('a|b|c.pdf', '|', 1) = 'a',
    'substring_index count 1';
  ASSERT lis.substring_index('a|b|c.pdf', '|', 2) = 'a|b',
    'substring_index count 2';
  ASSERT lis.substring_index('a|b|c.pdf', '|', -1) = 'c.pdf',
    'substring_index count -1';
  ASSERT lis.substring_index('a|b|c.pdf', '|', -2) = 'b|c.pdf',
    'substring_index count -2';
  ASSERT lis.substring_index('a|b|c.pdf', '|', 0) = '',
    'substring_index count 0';
  ASSERT lis.substring_index('a|b|c.pdf', '|', 99) = 'a|b|c.pdf',
    'substring_index count > parts';
  ASSERT lis.substring_index('C:\folder\hasil.pdf', '\', -1) = 'hasil.pdf',
    'substring_index delimiter multi-karakter -> ' || lis.substring_index('C:\folder\hasil.pdf', '\', -1);
  ASSERT lis.substring_index('a.b.c', '.', -1) = 'c',
    'substring_index titik';
END
$$;

DO $$
DECLARE
  v_id bigint;
BEGIN
  v_id := lis.last_insert_id();
  ASSERT v_id = 0, 'last_insert_id tanpa sequence harus 0, dapat ' || v_id;
END
$$;

DO $$
BEGIN
  ASSERT EXISTS (
    SELECT 1
      FROM pg_db_role_setting s
      JOIN pg_roles r ON r.oid = s.setrole
     WHERE r.rolname = 'lis_app'
       AND array_to_string(s.setconfig, ',') LIKE '%search_path=lis, pg_catalog%'
  ), 'lis_app harus punya search_path = lis, pg_catalog';
END
$$;

DO $$
BEGIN
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'lis'
       AND p.proname IN ('password','date_format','str_to_date','timestampdiff','substring_index','last_insert_id')
       AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a
                        WHERE a.grantee = 'lis_app'::regrole AND a.privilege_type = 'EXECUTE')
  ), 'lis_app harus punya EXECUTE untuk semua fungsi kompat';
END
$$;
