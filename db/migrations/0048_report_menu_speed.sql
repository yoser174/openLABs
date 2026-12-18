-- ============================================================================
-- 0048: percepat menu Laporan Kinerja Dokter & Tarikan Data Bulanan
--
-- Akar masalah (prod 15 Des 2026):
--   - fn_kinerja_doctor_options / fn_kinerja_test_options / fn_tarikan_doctor_options
--     scan penuh tlyn_hsl_lab (1,16 jt baris) ~0,5 dtk per panggilan.
--   - v_test_master_kode menjalankan regex + sort 2.169 test tiap query (~35 ms)
--     dan v_kinerja_validasi masih join kinerja_divisi_map terpisah.
--   - fungsi laporan jalan dengan work_mem 4MB sesi aplikasi (sort spill disk).
--
-- Perbaikan:
--   1. lis.test_master_kode_cache: tabel kecil (test aktif + override divisi)
--      disinkronkan trigger dari test / kelompok_test / kinerja_divisi_map.
--      v_test_master_kode & v_kinerja_validasi membaca tabel ini (tanpa regex).
--   2. lis.tlyn_hsl_daily_agg: agregat harian (day, kd, dokter, send_status_2)
--      dipelihara statement-level trigger (transition table) + TRUNCATE.
--      Fungsi opsi membaca agregat (~59 rb baris) + boundary hari cutoff saja.
--   3. Rewrite fn_kinerja_kpi (prev dihitung sekali), fn_kinerja_tat_buckets
--      (tat_menit dihitung sekali), fn_tarikan_summary (satu range scan untuk
--      current+prev, distinct pasien sebelum join worklist_header), SET work_mem.
--
-- Aman diulang.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

-- ---------------------------------------------------------------------------
-- 1. Cache master kode test + override divisi
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lis.test_master_kode_cache (
  kode            varchar(14) PRIMARY KEY,
  has_master      boolean NOT NULL DEFAULT false,
  nama            text,
  kelompok_nama   text,
  divisi_master   text,
  divisi_override char(2)
);

CREATE OR REPLACE FUNCTION lis.fn_test_master_cache_refresh(p_kodes text[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_kodes text[];
BEGIN
  SELECT ARRAY(
    SELECT DISTINCT k
    FROM unnest(p_kodes) AS u(k)
    WHERE NULLIF(BTRIM(k), '') IS NOT NULL
  ) INTO v_kodes;

  IF v_kodes IS NULL OR CARDINALITY(v_kodes) = 0 THEN
    RETURN;
  END IF;

  DELETE FROM lis.test_master_kode_cache WHERE kode::text = ANY(v_kodes);

  INSERT INTO lis.test_master_kode_cache
    (kode, has_master, nama, kelompok_nama, divisi_master, divisi_override)
  SELECT tm.kode, true, tm.nama, tm.kelompok_nama, tm.divisi_master, dm.divisi
  FROM (
    SELECT DISTINCT ON (t.kode)
      t.kode,
      COALESCE(NULLIF(BTRIM(t.nama::text), ''), 'Tindakan ' || t.kode::text) AS nama,
      COALESCE(NULLIF(BTRIM(k.nama::text), ''), '') AS kelompok_nama,
      CASE
        WHEN COALESCE(k.nama, ''::character varying)::text ~* '(MIKRO|BAKTERI|KULTUR|JAMUR|PARASIT)' THEN 'MK'
        WHEN COALESCE(t.nama, ''::character varying)::text ~* '(BIAKAN|KULTUR|BAKTERI|BAKTERIOLOGI|MIKROORGANISME|JAMUR|BTA|PARASITOLOGI|ANTIBIOGRAM|MALARIA|DIFTERI|MORBUS HANSEN|CANDIDA|FUNGI|ANAEROB|MIKROSKOPIS)' THEN 'MK'
        ELSE 'PK'
      END AS divisi_master
    FROM lis.test t
    LEFT JOIN lis.kelompok_test k ON k.id = t.kelompok_test_id
    WHERE t.aktif = 'Y'::bpchar
      AND NULLIF(BTRIM(t.kode::text), '') IS NOT NULL
      AND t.kode::text = ANY(v_kodes)
    ORDER BY t.kode,
      (COALESCE(k.nama, ''::character varying)::text ~* '(MIKRO|BAKTERI|KULTUR|JAMUR|PARASIT)') DESC,
      (COALESCE(t.nama, ''::character varying)::text ~* '(BIAKAN|KULTUR|BAKTERI|BAKTERIOLOGI|MIKROORGANISME|JAMUR|BTA|PARASITOLOGI|ANTIBIOGRAM|MALARIA|DIFTERI|MORBUS HANSEN|CANDIDA|FUNGI|ANAEROB|MIKROSKOPIS)') DESC,
      (NULLIF(BTRIM(t.nama::text), '') IS NOT NULL) DESC,
      t.id
  ) tm
  LEFT JOIN lis.kinerja_divisi_map dm ON dm.kd_tindakan = tm.kode;

  INSERT INTO lis.test_master_kode_cache
    (kode, has_master, nama, kelompok_nama, divisi_master, divisi_override)
  SELECT dm.kd_tindakan, false, NULL, NULL, NULL, dm.divisi
  FROM lis.kinerja_divisi_map dm
  WHERE dm.kd_tindakan::text = ANY(v_kodes)
    AND NOT EXISTS (
      SELECT 1 FROM lis.test_master_kode_cache c WHERE c.kode = dm.kd_tindakan
    );
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_test_master_cache_trg_test()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[NEW.kode::text]);
  ELSIF TG_OP = 'DELETE' THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[OLD.kode::text]);
  ELSIF OLD.kode IS NOT DISTINCT FROM NEW.kode THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[NEW.kode::text]);
  ELSE
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[OLD.kode::text, NEW.kode::text]);
  END IF;
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_test_master_cache_trg_kelompok()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_ids   integer[];
  v_kodes text[];
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_ids := ARRAY[NEW.id];
  ELSIF TG_OP = 'DELETE' THEN
    v_ids := ARRAY[OLD.id];
  ELSIF OLD.id IS NOT DISTINCT FROM NEW.id THEN
    v_ids := ARRAY[NEW.id];
  ELSE
    v_ids := ARRAY[OLD.id, NEW.id];
  END IF;

  SELECT ARRAY(
    SELECT DISTINCT t.kode::text
    FROM lis.test t
    WHERE t.kelompok_test_id = ANY(v_ids)
      AND t.kode IS NOT NULL
  ) INTO v_kodes;

  PERFORM lis.fn_test_master_cache_refresh(v_kodes);
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_test_master_cache_trg_map()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[NEW.kd_tindakan::text]);
  ELSIF TG_OP = 'DELETE' THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[OLD.kd_tindakan::text]);
  ELSIF OLD.kd_tindakan IS NOT DISTINCT FROM NEW.kd_tindakan THEN
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[NEW.kd_tindakan::text]);
  ELSE
    PERFORM lis.fn_test_master_cache_refresh(ARRAY[OLD.kd_tindakan::text, NEW.kd_tindakan::text]);
  END IF;
  RETURN NULL;
END
$function$;

DELETE FROM lis.test_master_kode_cache;
SELECT lis.fn_test_master_cache_refresh(ARRAY(
  SELECT DISTINCT t.kode::text FROM lis.test t WHERE t.kode IS NOT NULL
  UNION
  SELECT DISTINCT dm.kd_tindakan::text FROM lis.kinerja_divisi_map dm
));

DROP TRIGGER IF EXISTS trg_test_master_cache_test ON lis.test;
CREATE TRIGGER trg_test_master_cache_test
AFTER INSERT OR UPDATE OR DELETE ON lis.test
FOR EACH ROW EXECUTE FUNCTION lis.fn_test_master_cache_trg_test();

DROP TRIGGER IF EXISTS trg_test_master_cache_kelompok ON lis.kelompok_test;
CREATE TRIGGER trg_test_master_cache_kelompok
AFTER INSERT OR UPDATE OR DELETE ON lis.kelompok_test
FOR EACH ROW EXECUTE FUNCTION lis.fn_test_master_cache_trg_kelompok();

DROP TRIGGER IF EXISTS trg_test_master_cache_map ON lis.kinerja_divisi_map;
CREATE TRIGGER trg_test_master_cache_map
AFTER INSERT OR UPDATE OR DELETE ON lis.kinerja_divisi_map
FOR EACH ROW EXECUTE FUNCTION lis.fn_test_master_cache_trg_map();

CREATE OR REPLACE VIEW lis.v_test_master_kode AS
SELECT c.kode,
       c.nama,
       c.kelompok_nama,
       c.divisi_master
FROM lis.test_master_kode_cache c
WHERE c.has_master;

CREATE OR REPLACE VIEW lis.v_kinerja_validasi AS
SELECT v.id,
       btrim(v.no_pendaftaran::text) AS no_pendaftaran,
       btrim(v.no_pendaftaran_lab::text) AS no_pendaftaran_lab,
       btrim(v.kd_tindakan_periksa::text) AS kd_tindakan_periksa,
       COALESCE(c.nama, 'Tindakan '::text || btrim(v.kd_tindakan_periksa::text)) AS nm_tindakan,
       COALESCE(c.divisi_override::text, c.divisi_master, 'PK'::text) AS divisi,
       CASE
         WHEN c.divisi_override IS NOT NULL THEN 'OVERRIDE'::text
         WHEN c.has_master THEN 'MASTER'::text
         ELSE 'DEFAULT'::text
       END AS divisi_source,
       COALESCE(c.has_master, false) AS has_test_master,
       v.tgl_daftar,
       v.tgl_tindakan,
       v.tgl_hasil,
       CASE
         WHEN v.tgl_tindakan IS NOT NULL
          AND v.tgl_hasil IS NOT NULL
          AND v.tgl_hasil > v.tgl_tindakan
          AND (v.tgl_hasil - v.tgl_tindakan) <= '7 days'::interval
           THEN round(EXTRACT(epoch FROM v.tgl_hasil - v.tgl_tindakan) / 60.0, 2)
         ELSE NULL::numeric
       END AS tat_menit,
       NULLIF(btrim(v.nm_pelaksana::text), ''::text) AS nm_pelaksana,
       NULLIF(btrim(v.userid::text), ''::text) AS userid,
       v.send_status,
       v.send_status_2
FROM lis.tlyn_hsl_lab v
LEFT JOIN lis.test_master_kode_cache c
  ON c.kode::text = v.kd_tindakan_periksa::text;

-- ---------------------------------------------------------------------------
-- 2. Agregat harian tlyn_hsl_lab + trigger
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lis.tlyn_hsl_daily_agg (
  day           date NOT NULL,
  kd_tindakan   text NOT NULL,
  nm_pelaksana  text NOT NULL,
  send_status_2 integer NOT NULL,
  cnt           bigint NOT NULL,
  max_hasil     timestamp without time zone NOT NULL,
  PRIMARY KEY (day, kd_tindakan, nm_pelaksana, send_status_2)
);

CREATE OR REPLACE FUNCTION lis.fn_tlyn_daily_agg_refresh_days(p_days date[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_days date[];
BEGIN
  IF p_days IS NULL OR CARDINALITY(p_days) = 0 THEN
    RETURN;
  END IF;

  SELECT ARRAY(
    SELECT DISTINCT d FROM unnest(p_days) AS u(d) WHERE d IS NOT NULL
  ) INTO v_days;
  IF v_days IS NULL OR CARDINALITY(v_days) = 0 THEN
    RETURN;
  END IF;

  DELETE FROM lis.tlyn_hsl_daily_agg a WHERE a.day = ANY(v_days);

  INSERT INTO lis.tlyn_hsl_daily_agg
    (day, kd_tindakan, nm_pelaksana, send_status_2, cnt, max_hasil)
  SELECT tl.tgl_hasil::date,
         BTRIM(tl.kd_tindakan_periksa::text),
         COALESCE(BTRIM(tl.nm_pelaksana::text), ''),
         COALESCE(tl.send_status_2, -2147483648),
         COUNT(*)::bigint,
         MAX(tl.tgl_hasil)
  FROM lis.tlyn_hsl_lab tl
  JOIN unnest(v_days) AS d(day)
    ON tl.tgl_hasil >= d.day::timestamp
   AND tl.tgl_hasil < (d.day + 1)::timestamp
  GROUP BY 1, 2, 3, 4;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tlyn_hsl_lab_agg_ins()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_days date[];
BEGIN
  SELECT ARRAY(
    SELECT DISTINCT nr.tgl_hasil::date
    FROM new_rows nr
    WHERE nr.tgl_hasil IS NOT NULL
  ) INTO v_days;
  PERFORM lis.fn_tlyn_daily_agg_refresh_days(v_days);
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tlyn_hsl_lab_agg_upd()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_days date[];
BEGIN
  SELECT ARRAY(
    SELECT DISTINCT s.d
    FROM (
      SELECT orw.tgl_hasil::date AS d FROM old_rows orw WHERE orw.tgl_hasil IS NOT NULL
      UNION
      SELECT nrw.tgl_hasil::date AS d FROM new_rows nrw WHERE nrw.tgl_hasil IS NOT NULL
    ) s
  ) INTO v_days;
  PERFORM lis.fn_tlyn_daily_agg_refresh_days(v_days);
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tlyn_hsl_lab_agg_del()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
DECLARE
  v_days date[];
BEGIN
  SELECT ARRAY(
    SELECT DISTINCT orw.tgl_hasil::date
    FROM old_rows orw
    WHERE orw.tgl_hasil IS NOT NULL
  ) INTO v_days;
  PERFORM lis.fn_tlyn_daily_agg_refresh_days(v_days);
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tlyn_hsl_lab_agg_truncate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_temp
AS $function$
BEGIN
  DELETE FROM lis.tlyn_hsl_daily_agg;
  RETURN NULL;
END
$function$;

DELETE FROM lis.tlyn_hsl_daily_agg;
INSERT INTO lis.tlyn_hsl_daily_agg
  (day, kd_tindakan, nm_pelaksana, send_status_2, cnt, max_hasil)
SELECT tl.tgl_hasil::date,
       BTRIM(tl.kd_tindakan_periksa::text),
       COALESCE(BTRIM(tl.nm_pelaksana::text), ''),
       COALESCE(tl.send_status_2, -2147483648),
       COUNT(*)::bigint,
       MAX(tl.tgl_hasil)
FROM lis.tlyn_hsl_lab tl
WHERE tl.tgl_hasil IS NOT NULL
GROUP BY 1, 2, 3, 4;

DROP TRIGGER IF EXISTS trg_tlyn_hsl_lab_agg_ins ON lis.tlyn_hsl_lab;
CREATE TRIGGER trg_tlyn_hsl_lab_agg_ins
AFTER INSERT ON lis.tlyn_hsl_lab
REFERENCING NEW TABLE AS new_rows
FOR EACH STATEMENT EXECUTE FUNCTION lis.fn_tlyn_hsl_lab_agg_ins();

DROP TRIGGER IF EXISTS trg_tlyn_hsl_lab_agg_upd ON lis.tlyn_hsl_lab;
CREATE TRIGGER trg_tlyn_hsl_lab_agg_upd
AFTER UPDATE ON lis.tlyn_hsl_lab
REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
FOR EACH STATEMENT EXECUTE FUNCTION lis.fn_tlyn_hsl_lab_agg_upd();

DROP TRIGGER IF EXISTS trg_tlyn_hsl_lab_agg_del ON lis.tlyn_hsl_lab;
CREATE TRIGGER trg_tlyn_hsl_lab_agg_del
AFTER DELETE ON lis.tlyn_hsl_lab
REFERENCING OLD TABLE AS old_rows
FOR EACH STATEMENT EXECUTE FUNCTION lis.fn_tlyn_hsl_lab_agg_del();

DROP TRIGGER IF EXISTS trg_tlyn_hsl_lab_agg_truncate ON lis.tlyn_hsl_lab;
CREATE TRIGGER trg_tlyn_hsl_lab_agg_truncate
AFTER TRUNCATE ON lis.tlyn_hsl_lab
FOR EACH STATEMENT EXECUTE FUNCTION lis.fn_tlyn_hsl_lab_agg_truncate();

-- ---------------------------------------------------------------------------
-- 3. Fungsi opsi memakai agregat harian
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION lis.fn_kinerja_doctor_options(p_days integer DEFAULT 180)
 RETURNS TABLE(nm_pelaksana character varying, last_activity timestamp without time zone, total bigint)
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  WITH c AS (
    SELECT CURRENT_TIMESTAMP - make_interval(days => GREATEST(p_days, 1)) AS ts
  ),
  src AS (
    SELECT a.nm_pelaksana, a.max_hasil AS last_activity, a.cnt
    FROM lis.tlyn_hsl_daily_agg a, c
    WHERE a.day > c.ts::date
      AND a.nm_pelaksana <> ''
    UNION ALL
    SELECT NULLIF(BTRIM(tl.nm_pelaksana::text), '') AS nm_pelaksana,
           tl.tgl_hasil AS last_activity,
           1::bigint AS cnt
    FROM lis.tlyn_hsl_lab tl, c
    WHERE tl.tgl_hasil >= c.ts
      AND tl.tgl_hasil < (c.ts::date + 1)::timestamp
      AND NULLIF(BTRIM(tl.nm_pelaksana::text), '') IS NOT NULL
  )
  SELECT s.nm_pelaksana::varchar(150),
         MAX(s.last_activity),
         SUM(s.cnt)::bigint
  FROM src s
  WHERE s.nm_pelaksana IS NOT NULL
  GROUP BY s.nm_pelaksana
  ORDER BY SUM(s.cnt) DESC, s.nm_pelaksana;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_test_options(p_days integer DEFAULT 180)
 RETURNS TABLE(kd_tindakan character varying, nm_tindakan text, divisi character, total bigint)
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  WITH c AS (
    SELECT CURRENT_TIMESTAMP - make_interval(days => GREATEST(p_days, 1)) AS ts
  ),
  tot AS (
    SELECT x.kd_tindakan, SUM(x.cnt)::bigint AS total
    FROM (
      SELECT a.kd_tindakan, a.cnt
      FROM lis.tlyn_hsl_daily_agg a, c
      WHERE a.day > c.ts::date
      UNION ALL
      SELECT BTRIM(tl.kd_tindakan_periksa::text) AS kd_tindakan, 1::bigint AS cnt
      FROM lis.tlyn_hsl_lab tl, c
      WHERE tl.tgl_hasil >= c.ts
        AND tl.tgl_hasil < (c.ts::date + 1)::timestamp
    ) x
    GROUP BY x.kd_tindakan
  )
  SELECT t.kd_tindakan::varchar(14),
         COALESCE(m.nama, 'Tindakan '::text || t.kd_tindakan)::text,
         COALESCE(m.divisi_override::text, m.divisi_master, 'PK'::text)::char(2),
         t.total
  FROM tot t
  LEFT JOIN lis.test_master_kode_cache m ON m.kode::text = t.kd_tindakan
  ORDER BY t.total DESC, COALESCE(m.nama, 'Tindakan '::text || t.kd_tindakan);
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tarikan_doctor_options(p_limit integer DEFAULT 500)
 RETURNS TABLE(nm_pelaksana character varying, total bigint)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET jit TO 'off'
AS $function$
  SELECT a.nm_pelaksana::varchar(150) AS nm_pelaksana,
         SUM(a.cnt)::bigint AS total
  FROM lis.tlyn_hsl_daily_agg a
  WHERE a.send_status_2 = 1
    AND a.nm_pelaksana <> ''
  GROUP BY a.nm_pelaksana
  ORDER BY SUM(a.cnt) DESC, a.nm_pelaksana
  LIMIT GREATEST(COALESCE(p_limit, 500), 1);
$function$;

-- ---------------------------------------------------------------------------
-- 4. Rewrite fungsi laporan
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION lis.fn_kinerja_kpi(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying, p_on_time_min integer DEFAULT 60)
 RETURNS TABLE(total bigint, total_pk bigint, total_mk bigint, doctors bigint, median_tat numeric, p90_tat numeric, on_time_pct numeric, tat_coverage_pct numeric, prev_total bigint, prev_median_tat numeric, on_time_minutes integer)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET work_mem TO '32MB'
AS $function$
  WITH span AS (
    SELECT p_from AS f, p_to AS t, p_from - (p_to - p_from) AS pf
  ),
  base AS MATERIALIZED (
    SELECT v.tat_menit, v.divisi, v.nm_pelaksana, v.tgl_hasil, s.f
    FROM lis.v_kinerja_validasi v, span s
    WHERE v.tgl_hasil >= s.pf
      AND v.tgl_hasil < s.t
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  ),
  cur_agg AS (
    SELECT COUNT(*)::bigint AS total,
           COUNT(*) FILTER (WHERE c.divisi = 'PK')::bigint AS total_pk,
           COUNT(*) FILTER (WHERE c.divisi = 'MK')::bigint AS total_mk,
           COUNT(DISTINCT c.nm_pelaksana)::bigint AS doctors,
           ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY c.tat_menit)
                 FILTER (WHERE c.tat_menit IS NOT NULL)::numeric, 1) AS median_tat,
           ROUND(percentile_cont(0.9) WITHIN GROUP (ORDER BY c.tat_menit)
                 FILTER (WHERE c.tat_menit IS NOT NULL)::numeric, 1) AS p90_tat,
           ROUND(100.0 * COUNT(*) FILTER (WHERE c.tat_menit <= p_on_time_min)
                 / NULLIF(COUNT(*) FILTER (WHERE c.tat_menit IS NOT NULL), 0), 1) AS on_time_pct,
           ROUND(100.0 * COUNT(*) FILTER (WHERE c.tat_menit IS NOT NULL)
                 / NULLIF(COUNT(*), 0), 1) AS tat_coverage_pct
    FROM base c
    WHERE c.tgl_hasil >= c.f
  ),
  prev_agg AS (
    SELECT COUNT(*)::bigint AS prev_total,
           ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY p.tat_menit)
                 FILTER (WHERE p.tat_menit IS NOT NULL)::numeric, 1) AS prev_median_tat
    FROM base p
    WHERE p.tgl_hasil < p.f
  )
  SELECT c.total, c.total_pk, c.total_mk, c.doctors,
         c.median_tat, c.p90_tat, c.on_time_pct, c.tat_coverage_pct,
         p.prev_total, p.prev_median_tat, p_on_time_min
  FROM cur_agg c CROSS JOIN prev_agg p;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_tat_buckets(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying)
 RETURNS TABLE(urutan integer, bucket text, total bigint)
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  WITH base AS MATERIALIZED (
    SELECT v.tat_menit AS tm
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND v.tat_menit IS NOT NULL
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  ),
  bucketed AS (
    SELECT CASE
             WHEN tm < 30 THEN 1
             WHEN tm <= 60 THEN 2
             WHEN tm <= 120 THEN 3
             ELSE 4
           END AS urutan,
           CASE
             WHEN tm < 30 THEN '< 30 menit'
             WHEN tm <= 60 THEN '30 - 60 menit'
             WHEN tm <= 120 THEN '1 - 2 jam'
             ELSE '> 2 jam'
           END AS bucket
    FROM base
  )
  SELECT b.urutan, b.bucket::text, COUNT(*)::bigint
  FROM bucketed b
  GROUP BY b.urutan, b.bucket
  ORDER BY b.urutan;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_daily(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying)
 RETURNS TABLE(kerja_tgl date, total bigint, total_pk bigint, total_mk bigint, median_tat numeric)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET work_mem TO '32MB'
AS $function$
  WITH days AS (
    SELECT generate_series(p_from::date, (p_to - interval '1 second')::date, '1 day')::date AS d
  ),
  base AS (
    SELECT v.tgl_hasil::date AS d, v.divisi, v.tat_menit
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  ),
  agg AS (
    SELECT b.d,
           COUNT(*)::bigint AS total,
           COUNT(*) FILTER (WHERE b.divisi = 'PK')::bigint AS total_pk,
           COUNT(*) FILTER (WHERE b.divisi = 'MK')::bigint AS total_mk,
           ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY b.tat_menit)
                 FILTER (WHERE b.tat_menit IS NOT NULL)::numeric, 1) AS median_tat
    FROM base b
    GROUP BY b.d
  )
  SELECT d.d,
         COALESCE(a.total, 0)::bigint,
         COALESCE(a.total_pk, 0)::bigint,
         COALESCE(a.total_mk, 0)::bigint,
         a.median_tat
  FROM days d
  LEFT JOIN agg a ON a.d = d.d
  ORDER BY d.d;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_by_doctor(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying, p_on_time_min integer DEFAULT 60)
 RETURNS TABLE(nm_pelaksana character varying, divisi character, total bigint, total_pk bigint, total_mk bigint, active_days bigint, per_day numeric, median_tat numeric, p90_tat numeric, on_time_pct numeric, top_tindakan text)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET work_mem TO '32MB'
AS $function$
  WITH base AS MATERIALIZED (
    SELECT v.nm_pelaksana, v.divisi, v.nm_tindakan, v.tat_menit,
           v.tgl_hasil::date AS kerja_tgl
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND v.nm_pelaksana IS NOT NULL
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  ),
  doc AS (
    SELECT b.nm_pelaksana,
           COUNT(*)::bigint AS total,
           COUNT(*) FILTER (WHERE b.divisi = 'PK')::bigint AS total_pk,
           COUNT(*) FILTER (WHERE b.divisi = 'MK')::bigint AS total_mk,
           COUNT(DISTINCT b.kerja_tgl)::bigint AS active_days,
           ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY b.tat_menit)
                 FILTER (WHERE b.tat_menit IS NOT NULL)::numeric, 1) AS median_tat,
           ROUND(percentile_cont(0.9) WITHIN GROUP (ORDER BY b.tat_menit)
                 FILTER (WHERE b.tat_menit IS NOT NULL)::numeric, 1) AS p90_tat,
           ROUND(100.0 * COUNT(*) FILTER (WHERE b.tat_menit <= p_on_time_min)
                 / NULLIF(COUNT(*) FILTER (WHERE b.tat_menit IS NOT NULL), 0), 1) AS on_time_pct
    FROM base b
    GROUP BY b.nm_pelaksana
  ),
  top AS (
    SELECT x.nm_pelaksana,
           string_agg(x.nm_tindakan, ', ' ORDER BY x.cnt DESC, x.nm_tindakan) AS top_tindakan
    FROM (
      SELECT b.nm_pelaksana, b.nm_tindakan, COUNT(*) AS cnt,
             ROW_NUMBER() OVER (PARTITION BY b.nm_pelaksana
                                ORDER BY COUNT(*) DESC, b.nm_tindakan) AS rn
      FROM base b
      GROUP BY b.nm_pelaksana, b.nm_tindakan
    ) x
    WHERE x.rn <= 3
    GROUP BY x.nm_pelaksana
  )
  SELECT d.nm_pelaksana::varchar(150),
         CASE WHEN d.total_mk > d.total_pk THEN 'MK'::char(2) ELSE 'PK'::char(2) END,
         d.total,
         d.total_pk,
         d.total_mk,
         d.active_days,
         ROUND(d.total::numeric / GREATEST(d.active_days, 1), 1),
         d.median_tat,
         d.p90_tat,
         d.on_time_pct,
         COALESCE(t.top_tindakan, '')
  FROM doc d
  LEFT JOIN top t ON t.nm_pelaksana = d.nm_pelaksana
  ORDER BY d.total DESC, d.nm_pelaksana;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_detail(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying, p_kd character varying DEFAULT ''::character varying, p_limit integer DEFAULT 500, p_offset integer DEFAULT 0)
 RETURNS TABLE(total_count bigint, no_pendaftaran_lab character varying, nama_pasien character varying, ruangan character varying, cara_bayar character varying, kd_tindakan character varying, nm_tindakan text, divisi character, tgl_daftar timestamp without time zone, tgl_tindakan timestamp without time zone, tgl_hasil timestamp without time zone, tat_menit numeric, nm_pelaksana character varying, userid character varying)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET work_mem TO '32MB'
AS $function$
  SELECT COUNT(*) OVER ()::bigint,
         v.no_pendaftaran_lab::varchar(12),
         h.nama::varchar(35),
         h.ruangan::varchar(255),
         h.cara_bayar::varchar(35),
         v.kd_tindakan_periksa::varchar(14),
         v.nm_tindakan,
         v.divisi::char(2),
         v.tgl_daftar,
         v.tgl_tindakan,
         v.tgl_hasil,
         v.tat_menit,
         v.nm_pelaksana::varchar(150),
         v.userid::varchar(100)
  FROM lis.v_kinerja_validasi v
  LEFT JOIN lis.worklist_header h
    ON h.no_pendaftaran = v.no_pendaftaran_lab
  WHERE v.tgl_hasil >= p_from
    AND v.tgl_hasil < p_to
    AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
         OR v.divisi = UPPER(BTRIM(p_divisi)))
    AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
         OR v.nm_pelaksana = BTRIM(p_dokter))
    AND (NULLIF(BTRIM(COALESCE(p_kd, '')), '') IS NULL
         OR v.kd_tindakan_periksa = BTRIM(p_kd))
  ORDER BY v.tgl_hasil DESC, v.id DESC
  LIMIT GREATEST(p_limit, 1)
  OFFSET GREATEST(p_offset, 0);
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tarikan_summary(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying)
 RETURNS TABLE(total bigint, patients bigint, tindakan bigint, doctors bigint, active_days bigint, prev_total bigint, trend_mode character varying, trend jsonb, first_hasil timestamp without time zone, last_hasil timestamp without time zone)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET jit TO 'off'
 SET work_mem TO '32MB'
AS $function$
  WITH p AS (
    SELECT p_from AS f, p_to AS t, p_from - (p_to - p_from) AS pf
  ),
  mode AS (
    SELECT CASE WHEN (t - f) <= interval '31 days' THEN true ELSE false END AS is_daily
    FROM p
  ),
  base AS MATERIALIZED (
    SELECT tl.tgl_hasil,
           tl.kd_tindakan_periksa,
           tl.no_pendaftaran_lab,
           NULLIF(BTRIM(tl.nm_pelaksana), '') AS nm_pelaksana,
           (tl.tgl_hasil >= p.f) AS is_cur
    FROM p
    JOIN lis.tlyn_hsl_lab tl
      ON tl.tgl_hasil >= p.pf
     AND tl.tgl_hasil <  p.t
    LEFT JOIN lis.v_test_master_kode tm
      ON tm.kode = tl.kd_tindakan_periksa
    LEFT JOIN lis.kinerja_divisi_map dm
      ON dm.kd_tindakan = tl.kd_tindakan_periksa
    WHERE tl.send_status_2 = 1
      AND (p_divisi = '' OR COALESCE(dm.divisi, tm.divisi_master, 'PK') = p_divisi)
      AND (p_dokter = '' OR BTRIM(tl.nm_pelaksana) = p_dokter)
  ),
  cur AS MATERIALIZED (
    SELECT * FROM base WHERE is_cur
  ),
  agg AS (
    SELECT COUNT(*)::bigint                              AS total,
           COUNT(DISTINCT f.kd_tindakan_periksa)::bigint AS tindakan,
           COUNT(DISTINCT f.nm_pelaksana)::bigint        AS doctors,
           COUNT(DISTINCT f.tgl_hasil::date)::bigint     AS active_days,
           MIN(f.tgl_hasil)                              AS first_hasil,
           MAX(f.tgl_hasil)                              AS last_hasil
    FROM cur f
  ),
  pat AS (
    SELECT COUNT(DISTINCT wh.norm)::bigint AS c
    FROM (
      SELECT DISTINCT f.no_pendaftaran_lab
      FROM cur f
      WHERE f.no_pendaftaran_lab IS NOT NULL
    ) f
    JOIN lis.worklist_header wh
      ON wh.no_pendaftaran = f.no_pendaftaran_lab
  ),
  bucket AS (
    SELECT CASE WHEN (SELECT is_daily FROM mode)
                THEN date_trunc('day', f.tgl_hasil)
                ELSE date_trunc('month', f.tgl_hasil)
           END AS b,
           COUNT(*)::bigint                        AS total,
           COUNT(DISTINCT f.nm_pelaksana)::bigint  AS doctors
    FROM cur f
    GROUP BY 1
  ),
  tr AS (
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
             'bucket',  CASE WHEN (SELECT is_daily FROM mode)
                             THEN to_char(b, 'YYYY-MM-DD')
                             ELSE to_char(b, 'YYYY-MM') END,
             'label',   CASE WHEN (SELECT is_daily FROM mode)
                             THEN to_char(b, 'DD/MM')
                             ELSE to_char(b, 'MM/YYYY') END,
             'total',   total,
             'doctors', doctors) ORDER BY b), '[]'::jsonb) AS j
    FROM bucket
  ),
  prev AS (
    SELECT COUNT(*)::bigint AS c
    FROM base
    WHERE NOT is_cur
  )
  SELECT a.total,
         pt.c,
         a.tindakan,
         a.doctors,
         a.active_days,
         pr.c,
         CASE WHEN (SELECT is_daily FROM mode) THEN 'hari' ELSE 'bulan' END,
         tr.j,
         a.first_hasil,
         a.last_hasil
  FROM agg a
  CROSS JOIN pat pt
  CROSS JOIN tr
  CROSS JOIN prev pr;
$function$;

CREATE OR REPLACE FUNCTION lis.fn_tarikan_detail(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying, p_after_ts timestamp without time zone DEFAULT NULL::timestamp without time zone, p_after_id integer DEFAULT NULL::integer, p_limit integer DEFAULT 500)
 RETURNS TABLE(id integer, no_pendaftaran_lab character varying, kd_tindakan character varying, nm_tindakan character varying, norm character varying, nama_pasien character varying, ruangan character varying, asal character varying, cara_bayar character varying, nm_pelaksana character varying, tgl_tindakan character varying, tgl_hasil character varying, tgl_hasil_cursor character varying, send_status integer)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET jit TO 'off'
 SET work_mem TO '32MB'
AS $function$
  SELECT tl.id,
         tl.no_pendaftaran_lab,
         tl.kd_tindakan_periksa,
         COALESCE(tm.nama, 'Tindakan ' || tl.kd_tindakan_periksa)::varchar(120),
         wh.norm,
         wh.nama,
         wh.ruangan,
         wh.rujukan,
         wh.cara_bayar,
         NULLIF(BTRIM(tl.nm_pelaksana), '')::varchar(150),
         to_char(tl.tgl_tindakan, 'DD/MM/YYYY HH24:MI')::varchar(16),
         to_char(tl.tgl_hasil, 'DD/MM/YYYY HH24:MI')::varchar(16),
         to_char(tl.tgl_hasil, 'YYYY-MM-DD HH24:MI:SS.US')::varchar(26),
         tl.send_status
  FROM lis.tlyn_hsl_lab tl
  LEFT JOIN lis.worklist_header wh
    ON wh.no_pendaftaran = tl.no_pendaftaran_lab
  LEFT JOIN lis.v_test_master_kode tm
    ON tm.kode = tl.kd_tindakan_periksa
  LEFT JOIN lis.kinerja_divisi_map dm
    ON dm.kd_tindakan = tl.kd_tindakan_periksa
  WHERE tl.tgl_hasil >= p_from
    AND tl.tgl_hasil <  p_to
    AND tl.send_status_2 = 1
    AND (p_divisi = '' OR COALESCE(dm.divisi, tm.divisi_master, 'PK') = p_divisi)
    AND (p_dokter = '' OR BTRIM(tl.nm_pelaksana) = p_dokter)
    AND (p_after_ts IS NULL
         OR tl.tgl_hasil > p_after_ts
         OR (tl.tgl_hasil = p_after_ts AND tl.id > COALESCE(p_after_id, 0)))
  ORDER BY tl.tgl_hasil, tl.id
  LIMIT GREATEST(COALESCE(p_limit, 500), 1);
$function$;

-- ---------------------------------------------------------------------------
-- 5. Owner + grant
-- ---------------------------------------------------------------------------
ALTER TABLE lis.test_master_kode_cache OWNER TO lis_owner;
ALTER TABLE lis.tlyn_hsl_daily_agg OWNER TO lis_owner;
GRANT SELECT ON lis.test_master_kode_cache TO lis_app;
GRANT SELECT ON lis.tlyn_hsl_daily_agg TO lis_app;

ALTER VIEW lis.v_test_master_kode OWNER TO lis_owner;
ALTER VIEW lis.v_kinerja_validasi OWNER TO lis_owner;
GRANT SELECT ON lis.v_test_master_kode TO lis_app;
GRANT SELECT ON lis.v_kinerja_validasi TO lis_app;

ALTER FUNCTION lis.fn_test_master_cache_refresh(text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_test_master_cache_trg_test() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_test_master_cache_trg_kelompok() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_test_master_cache_trg_map() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tlyn_daily_agg_refresh_days(date[]) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tlyn_hsl_lab_agg_ins() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tlyn_hsl_lab_agg_upd() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tlyn_hsl_lab_agg_del() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tlyn_hsl_lab_agg_truncate() OWNER TO lis_owner;

ALTER FUNCTION lis.fn_kinerja_doctor_options(integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_test_options(integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tarikan_doctor_options(integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_kpi(timestamp, timestamp, varchar, varchar, integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_tat_buckets(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_daily(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tarikan_summary(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer) OWNER TO lis_owner;

GRANT EXECUTE ON FUNCTION lis.fn_kinerja_doctor_options(integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_test_options(integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_tarikan_doctor_options(integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_kpi(timestamp, timestamp, varchar, varchar, integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_tat_buckets(timestamp, timestamp, varchar, varchar) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_daily(timestamp, timestamp, varchar, varchar) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_tarikan_summary(timestamp, timestamp, varchar, varchar) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer) TO lis_app;

COMMIT;
