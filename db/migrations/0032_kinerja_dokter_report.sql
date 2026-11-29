-- 0032_kinerja_dokter_report.sql
-- Laporan Kinerja Dokter (validasi hasil PK & MK) di menu Report.
-- Read-only atas lis.tlyn_hsl_lab; klasifikasi divisi dari master test (lis.test / lis.kelompok_test)
-- dengan tabel override manual lis.kinerja_divisi_map. Tidak ada perubahan kolom pada tlyn_hsl_lab.
--
-- Objek:
--   1. Tabel checkpoint sync (idempotent, sama dengan 0030) + tabel override divisi
--   2. View lis.v_test_master_kode & lis.v_kinerja_validasi
--   3. Fungsi KPI / tren harian / per dokter / per tindakan / detail / opsi filter / operasional
--   4. Index pendukung + seed menu Report (menu_id = 4)

BEGIN;

SET search_path TO lis, public;

-- ---------------------------------------------------------------- 1. Tabel dasar
CREATE TABLE IF NOT EXISTS lis.kinerja_dokter_pk_state (
  stream_name        varchar(64) PRIMARY KEY,
  watermark_ts       timestamp   NOT NULL,
  watermark_id       bigint      NOT NULL DEFAULT 0,
  rows_synced_total  bigint      NOT NULL DEFAULT 0,
  last_batch_rows    integer     NOT NULL DEFAULT 0,
  last_skipped_simrs integer     NOT NULL DEFAULT 0,
  last_error         text,
  updated_at         timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Override klasifikasi PK/MK per kode tindakan (diisi hanya bila pola master test kurang tepat).
CREATE TABLE IF NOT EXISTS lis.kinerja_divisi_map (
  kd_tindakan varchar(14) PRIMARY KEY,
  divisi      char(2)     NOT NULL CHECK (divisi IN ('PK', 'MK')),
  keterangan  text,
  updated_at  timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_tlyn_hsl_lab_pelaksana_hasil
  ON lis.tlyn_hsl_lab (nm_pelaksana, tgl_hasil);

CREATE INDEX IF NOT EXISTS idx_tlyn_hsl_lab_lab_kd_lookup
  ON lis.tlyn_hsl_lab (no_pendaftaran_lab, kd_tindakan_periksa);

CREATE INDEX IF NOT EXISTS idx_worklist_tindakan_tgl_nopend
  ON lis.worklist_tindakan (tgl_tindakan, no_pendaftaran);

-- ---------------------------------------------------------------- 2. View
-- View bergantung pada kolom view lama; dibangun ulang agar aman saat migrasi diulang.
DROP VIEW IF EXISTS lis.v_kinerja_validasi CASCADE;
DROP VIEW IF EXISTS lis.v_test_master_kode CASCADE;

-- Satu baris per kode tindakan aktif (kode bisa duplikat di master test).
-- Klasifikasi regex dilakukan sekali di sini (ribuan baris), bukan per baris validasi.
CREATE OR REPLACE VIEW lis.v_test_master_kode AS
SELECT DISTINCT ON (t.kode)
  t.kode,
  COALESCE(NULLIF(BTRIM(t.nama), ''), 'Tindakan ' || t.kode) AS nama,
  COALESCE(NULLIF(BTRIM(k.nama), ''), '') AS kelompok_nama,
  CASE
    WHEN COALESCE(k.nama, '') ~* '(MIKRO|BAKTERI|KULTUR|JAMUR|PARASIT)' THEN 'MK'
    WHEN COALESCE(t.nama, '') ~* '(BIAKAN|KULTUR|BAKTERI|BAKTERIOLOGI|MIKROORGANISME|JAMUR|BTA|PARASITOLOGI|ANTIBIOGRAM|MALARIA|DIFTERI|MORBUS HANSEN|CANDIDA|FUNGI|ANAEROB|MIKROSKOPIS)' THEN 'MK'
    ELSE 'PK'
  END AS divisi_master
FROM lis.test t
LEFT JOIN lis.kelompok_test k
  ON k.id = t.kelompok_test_id
WHERE t.aktif = 'Y'
  AND NULLIF(BTRIM(t.kode), '') IS NOT NULL
ORDER BY
  t.kode,
  (COALESCE(k.nama, '') ~* '(MIKRO|BAKTERI|KULTUR|JAMUR|PARASIT)') DESC,
  (COALESCE(t.nama, '') ~* '(BIAKAN|KULTUR|BAKTERI|BAKTERIOLOGI|MIKROORGANISME|JAMUR|BTA|PARASITOLOGI|ANTIBIOGRAM|MALARIA|DIFTERI|MORBUS HANSEN|CANDIDA|FUNGI|ANAEROB|MIKROSKOPIS)') DESC,
  (NULLIF(BTRIM(t.nama), '') IS NOT NULL) DESC,
  t.id;

CREATE OR REPLACE VIEW lis.v_kinerja_validasi AS
SELECT
  v.id,
  BTRIM(v.no_pendaftaran)              AS no_pendaftaran,
  BTRIM(v.no_pendaftaran_lab)          AS no_pendaftaran_lab,
  BTRIM(v.kd_tindakan_periksa)         AS kd_tindakan_periksa,
  COALESCE(tm.nama, 'Tindakan ' || BTRIM(v.kd_tindakan_periksa)) AS nm_tindakan,
  CASE
    WHEN dm.divisi IS NOT NULL THEN dm.divisi
    ELSE COALESCE(tm.divisi_master, 'PK')
  END                                  AS divisi,
  CASE
    WHEN dm.divisi IS NOT NULL THEN 'OVERRIDE'
    WHEN tm.kode IS NOT NULL THEN 'MASTER'
    ELSE 'DEFAULT'
  END                                  AS divisi_source,
  (tm.kode IS NOT NULL)                AS has_test_master,
  v.tgl_daftar,
  v.tgl_tindakan,
  v.tgl_hasil,
  CASE
    WHEN v.tgl_tindakan IS NOT NULL
     AND v.tgl_hasil IS NOT NULL
     AND v.tgl_hasil > v.tgl_tindakan
     AND (v.tgl_hasil - v.tgl_tindakan) <= interval '7 days'
    THEN ROUND((EXTRACT(EPOCH FROM (v.tgl_hasil - v.tgl_tindakan)) / 60.0)::numeric, 2)
  END                                  AS tat_menit,
  NULLIF(BTRIM(v.nm_pelaksana), '')    AS nm_pelaksana,
  NULLIF(BTRIM(v.userid), '')          AS userid,
  v.send_status,
  v.send_status_2
FROM lis.tlyn_hsl_lab v
LEFT JOIN lis.v_test_master_kode tm
  ON tm.kode = v.kd_tindakan_periksa
LEFT JOIN lis.kinerja_divisi_map dm
  ON dm.kd_tindakan = v.kd_tindakan_periksa;

-- ---------------------------------------------------------------- 3. Fungsi laporan
CREATE OR REPLACE FUNCTION lis.fn_kinerja_kpi(
  p_from          timestamp,
  p_to            timestamp,
  p_divisi        varchar(4) DEFAULT '',
  p_dokter        varchar(64) DEFAULT '',
  p_on_time_min   integer DEFAULT 60
)
RETURNS TABLE(
  total             bigint,
  total_pk          bigint,
  total_mk          bigint,
  doctors           bigint,
  median_tat        numeric,
  p90_tat           numeric,
  on_time_pct       numeric,
  tat_coverage_pct  numeric,
  prev_total        bigint,
  prev_median_tat   numeric,
  on_time_minutes   integer
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  WITH span AS (
    SELECT p_from AS f, p_to AS t, p_from - (p_to - p_from) AS pf
  ),
  base AS (
    SELECT v.tat_menit, v.divisi, v.nm_pelaksana, v.tgl_hasil
    FROM lis.v_kinerja_validasi v, span s
    WHERE v.tgl_hasil >= s.pf
      AND v.tgl_hasil < s.t
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  ),
  cur AS (
    SELECT * FROM base b, span s WHERE b.tgl_hasil >= s.f
  ),
  prev AS (
    SELECT * FROM base b, span s WHERE b.tgl_hasil < s.f
  )
  SELECT
    COUNT(*)::bigint,
    COUNT(*) FILTER (WHERE c.divisi = 'PK')::bigint,
    COUNT(*) FILTER (WHERE c.divisi = 'MK')::bigint,
    COUNT(DISTINCT c.nm_pelaksana)::bigint,
    ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY c.tat_menit)
          FILTER (WHERE c.tat_menit IS NOT NULL)::numeric, 1),
    ROUND(percentile_cont(0.9) WITHIN GROUP (ORDER BY c.tat_menit)
          FILTER (WHERE c.tat_menit IS NOT NULL)::numeric, 1),
    ROUND(100.0 * COUNT(*) FILTER (WHERE c.tat_menit <= p_on_time_min)
          / NULLIF(COUNT(*) FILTER (WHERE c.tat_menit IS NOT NULL), 0), 1),
    ROUND(100.0 * COUNT(*) FILTER (WHERE c.tat_menit IS NOT NULL)
          / NULLIF(COUNT(*), 0), 1),
    (SELECT COUNT(*)::bigint FROM prev),
    (SELECT ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY p.tat_menit)
                  FILTER (WHERE p.tat_menit IS NOT NULL)::numeric, 1) FROM prev p),
    p_on_time_min
  FROM cur c;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_daily(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(64) DEFAULT ''
)
RETURNS TABLE(
  kerja_tgl   date,
  total       bigint,
  total_pk    bigint,
  total_mk    bigint,
  median_tat  numeric
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_tat_buckets(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(64) DEFAULT ''
)
RETURNS TABLE(
  urutan   integer,
  bucket   text,
  total    bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  WITH base AS (
    SELECT
      CASE
        WHEN v.tat_menit < 30  THEN 1
        WHEN v.tat_menit <= 60 THEN 2
        WHEN v.tat_menit <= 120 THEN 3
        ELSE 4
      END AS urutan,
      CASE
        WHEN v.tat_menit < 30  THEN '< 30 menit'
        WHEN v.tat_menit <= 60 THEN '30 - 60 menit'
        WHEN v.tat_menit <= 120 THEN '1 - 2 jam'
        ELSE '> 2 jam'
      END AS bucket
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND v.tat_menit IS NOT NULL
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
  )
  SELECT b.urutan, b.bucket::text, COUNT(*)::bigint
  FROM base b
  GROUP BY b.urutan, b.bucket
  ORDER BY b.urutan;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_by_doctor(
  p_from          timestamp,
  p_to            timestamp,
  p_divisi        varchar(4) DEFAULT '',
  p_dokter        varchar(64) DEFAULT '',
  p_on_time_min   integer DEFAULT 60
)
RETURNS TABLE(
  nm_pelaksana   varchar(64),
  divisi         char(2),
  total          bigint,
  total_pk       bigint,
  total_mk       bigint,
  active_days    bigint,
  per_day        numeric,
  median_tat     numeric,
  p90_tat        numeric,
  on_time_pct    numeric,
  top_tindakan   text
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  WITH base AS (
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
  SELECT d.nm_pelaksana::varchar(64),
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_by_test(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(64) DEFAULT ''
)
RETURNS TABLE(
  kd_tindakan    varchar(14),
  nm_tindakan    text,
  divisi         char(2),
  total          bigint,
  doctor_count   bigint,
  median_tat     numeric
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  SELECT v.kd_tindakan_periksa::varchar(14),
         MIN(v.nm_tindakan)::text,
         MIN(v.divisi)::char(2),
         COUNT(*)::bigint,
         COUNT(DISTINCT v.nm_pelaksana)::bigint,
         ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY v.tat_menit)
               FILTER (WHERE v.tat_menit IS NOT NULL)::numeric, 1)
  FROM lis.v_kinerja_validasi v
  WHERE v.tgl_hasil >= p_from
    AND v.tgl_hasil < p_to
    AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
         OR v.divisi = UPPER(BTRIM(p_divisi)))
    AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
         OR v.nm_pelaksana = BTRIM(p_dokter))
  GROUP BY v.kd_tindakan_periksa
  ORDER BY COUNT(*) DESC, MIN(v.nm_tindakan);
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_detail(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(64) DEFAULT '',
  p_kd      varchar(14) DEFAULT '',
  p_limit   integer DEFAULT 500,
  p_offset  integer DEFAULT 0
)
RETURNS TABLE(
  total_count        bigint,
  no_pendaftaran_lab varchar(12),
  nama_pasien        varchar(35),
  ruangan            varchar(255),
  cara_bayar         varchar(35),
  kd_tindakan        varchar(14),
  nm_tindakan        text,
  divisi             char(2),
  tgl_daftar         timestamp,
  tgl_tindakan       timestamp,
  tgl_hasil          timestamp,
  tat_menit          numeric,
  nm_pelaksana       varchar(64),
  userid             varchar(100)
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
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
         v.nm_pelaksana::varchar(64),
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_doctor_options(p_days integer DEFAULT 180)
RETURNS TABLE(
  nm_pelaksana  varchar(64),
  last_activity timestamp,
  total         bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  SELECT v.nm_pelaksana::varchar(64),
         MAX(v.tgl_hasil),
         COUNT(*)::bigint
  FROM lis.v_kinerja_validasi v
  WHERE v.nm_pelaksana IS NOT NULL
    AND v.tgl_hasil >= CURRENT_TIMESTAMP - make_interval(days => GREATEST(p_days, 1))
  GROUP BY v.nm_pelaksana
  ORDER BY COUNT(*) DESC, v.nm_pelaksana;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_test_options(p_days integer DEFAULT 180)
RETURNS TABLE(
  kd_tindakan  varchar(14),
  nm_tindakan  text,
  divisi       char(2),
  total        bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  SELECT v.kd_tindakan_periksa::varchar(14),
         MIN(v.nm_tindakan)::text,
         MIN(v.divisi)::char(2),
         COUNT(*)::bigint
  FROM lis.v_kinerja_validasi v
  WHERE v.tgl_hasil >= CURRENT_TIMESTAMP - make_interval(days => GREATEST(p_days, 1))
  GROUP BY v.kd_tindakan_periksa
  ORDER BY COUNT(*) DESC, MIN(v.nm_tindakan);
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_sync_state()
RETURNS TABLE(
  stream_name        varchar(64),
  watermark_ts       timestamp,
  watermark_id       bigint,
  rows_synced_total  bigint,
  last_batch_rows    integer,
  last_skipped_simrs integer,
  last_error         text,
  updated_at         timestamptz
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  SELECT s.stream_name, s.watermark_ts, s.watermark_id,
         s.rows_synced_total, s.last_batch_rows, s.last_skipped_simrs,
         s.last_error, s.updated_at
  FROM lis.kinerja_dokter_pk_state s
  ORDER BY s.stream_name;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_ops(p_backlog_hours integer DEFAULT 4)
RETURNS TABLE(
  window_days            integer,
  backlog_hours          integer,
  total_30d              bigint,
  unmatched_master_30d   bigint,
  unmatched_pct          numeric,
  backlog_orders         bigint,
  backlog_oldest         timestamp,
  last_validation_at     timestamp
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  WITH win AS (
    SELECT GREATEST(p_backlog_hours, 1) AS hours
  ),
  recent AS (
    SELECT v.has_test_master
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= CURRENT_TIMESTAMP - interval '30 days'
      AND v.tgl_hasil < CURRENT_TIMESTAMP
  ),
  backlog AS (
    SELECT COUNT(DISTINCT wt.no_pendaftaran)::bigint AS cnt,
           MIN(wt.tgl_tindakan) AS oldest
    FROM lis.worklist_tindakan wt, win w
    WHERE wt.tgl_tindakan IS NOT NULL
      AND wt.tgl_tindakan >= CURRENT_TIMESTAMP - interval '7 days'
      AND wt.tgl_tindakan < CURRENT_TIMESTAMP - make_interval(hours => w.hours)
      AND NOT EXISTS (
        SELECT 1
        FROM lis.tlyn_hsl_lab v
        WHERE v.no_pendaftaran_lab = wt.no_pendaftaran
          AND v.kd_tindakan_periksa = wt.kd_tindakan
      )
  )
  SELECT 30,
         (SELECT hours FROM win),
         (SELECT COUNT(*)::bigint FROM recent),
         (SELECT COUNT(*) FILTER (WHERE NOT r.has_test_master)::bigint FROM recent r),
         (SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE NOT r.has_test_master)
                       / NULLIF(COUNT(*), 0), 2) FROM recent r),
         b.cnt,
         b.oldest,
         (SELECT MAX(tgl_hasil) FROM lis.tlyn_hsl_lab)
  FROM backlog b;
$fn$;

-- ---------------------------------------------------------------- 4. Menu Report + hak akses
DO $$
DECLARE
  v_seq text;
  v_max bigint;
BEGIN
  v_seq := pg_get_serial_sequence('lis.menu_child', 'id');
  IF v_seq IS NOT NULL THEN
    SELECT COALESCE(MAX(id), 0) INTO v_max FROM lis.menu_child;
    PERFORM setval(v_seq, GREATEST(v_max, 1), v_max > 0);
  END IF;

  v_seq := pg_get_serial_sequence('lis.user_profile_menus', 'id');
  IF v_seq IS NOT NULL THEN
    SELECT COALESCE(MAX(id), 0) INTO v_max FROM lis.user_profile_menus;
    PERFORM setval(v_seq, GREATEST(v_max, 1), v_max > 0);
  END IF;
END
$$;

INSERT INTO lis.menu_child (menu_id, name, description, sort_seq, flg_active)
SELECT 4, 'TUniRepKinerjaDokter', 'Laporan Kinerja Dokter', 2, 1
WHERE NOT EXISTS (
  SELECT 1 FROM lis.menu_child WHERE name = 'TUniRepKinerjaDokter'
);

UPDATE lis.menu_child
SET menu_id = 4,
    description = 'Laporan Kinerja Dokter',
    sort_seq = 2,
    flg_active = 1
WHERE name = 'TUniRepKinerjaDokter';

-- Berikan akses ke profil yang sudah memakai laporan CPRR atau administrasi test.
INSERT INTO lis.user_profile_menus (user_profile_id, menu_child_id)
SELECT DISTINCT upm.user_profile_id, mc_new.id
FROM lis.menu_child mc_src
JOIN lis.user_profile_menus upm
  ON upm.menu_child_id = mc_src.id
CROSS JOIN lis.menu_child mc_new
WHERE mc_src.name IN ('TUniRepCprrInfinity', 'TUniAdmTests')
  AND mc_new.name = 'TUniRepKinerjaDokter'
  AND NOT EXISTS (
    SELECT 1
    FROM lis.user_profile_menus x
    WHERE x.user_profile_id = upm.user_profile_id
      AND x.menu_child_id = mc_new.id
  );

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.kinerja_divisi_map OWNER TO lis_owner;
    ALTER VIEW lis.v_test_master_kode OWNER TO lis_owner;
    ALTER VIEW lis.v_kinerja_validasi OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_kpi(timestamp, timestamp, varchar, varchar, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_daily(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_tat_buckets(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_by_test(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_doctor_options(integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_test_options(integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_sync_state() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_ops(integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT ON lis.v_test_master_kode, lis.v_kinerja_validasi TO lis_app;
    GRANT SELECT ON lis.kinerja_divisi_map TO lis_app;
    GRANT SELECT ON lis.kinerja_dokter_pk_state TO lis_app;
    GRANT EXECUTE ON FUNCTION
      lis.fn_kinerja_kpi(timestamp, timestamp, varchar, varchar, integer),
      lis.fn_kinerja_daily(timestamp, timestamp, varchar, varchar),
      lis.fn_kinerja_tat_buckets(timestamp, timestamp, varchar, varchar),
      lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer),
      lis.fn_kinerja_by_test(timestamp, timestamp, varchar, varchar),
      lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer),
      lis.fn_kinerja_doctor_options(integer),
      lis.fn_kinerja_test_options(integer),
      lis.fn_kinerja_sync_state(),
      lis.fn_kinerja_ops(integer)
    TO lis_app;
  END IF;
END
$$;

COMMIT;