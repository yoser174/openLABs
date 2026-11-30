-- 0035_widen_nm_pelaksana.sql
-- Perlebar nama dokter/pelaksana agar muat nama lengkap + gelar:
--   lis.tlyn_hsl_lab.nm_pelaksana      varchar(35) -> varchar(150)
--   lis.order_glukometer.nm_pelaksana  varchar(35) -> varchar(150)
-- Sekaligus perlebar cast output fungsi laporan Kinerja Dokter (0032) dan
-- Tarikan Data Bulanan (0034) dari varchar(35)/varchar(64) ke varchar(150);
-- tanpa itu nama panjang tersimpan utuh tapi terpotong saat ditampilkan.
--
-- Catatan produksi:
--   * Di PostgreSQL memperbesar varchar TIDAK me-rewrite tabel. Hanya indeks
--     yang memuat kolom ini yang dibangun ulang (di dev: idx_tlyn_hsl_lab_nm_pelaksana
--     + idx_tlyn_hsl_lab_pelaksana_hasil) di bawah lock ACCESS EXCLUSIVE singkat.
--     Jalankan saat task sync kinerja tidak berjalan.
--   * lock_timeout membuat migrasi gagal cepat (bukan mengantre) bila ada query
--     panjang; aman diulang setelah query selesai.
--
-- IDEMPOTENT: aman dijalankan ulang.

BEGIN;

SET search_path TO lis, public;
SET LOCAL lock_timeout = '10s';

-- ============================================================================
-- 1. Kolom penyimpan nama pelaksana
-- ----------------------------------------------------------------------------
-- v_kinerja_validasi menahan ALTER TYPE walau hanya membaca kolom ini,
-- jadi view dibangun ulang di dalam transaksi yang sama (tidak ada objek
-- lain yang bergantung padanya).
-- ============================================================================
DROP VIEW IF EXISTS lis.v_kinerja_validasi;

ALTER TABLE lis.tlyn_hsl_lab
  ALTER COLUMN nm_pelaksana TYPE varchar(150);

ALTER TABLE lis.order_glukometer
  ALTER COLUMN nm_pelaksana TYPE varchar(150);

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

-- ============================================================================
-- 2. Fungsi laporan Kinerja Dokter (0032) — output nama 150
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_kinerja_by_doctor(
  p_from          timestamp,
  p_to            timestamp,
  p_divisi        varchar(4) DEFAULT '',
  p_dokter        varchar(150) DEFAULT '',
  p_on_time_min   integer DEFAULT 60
)
RETURNS TABLE(
  nm_pelaksana   varchar(150),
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_detail(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(150) DEFAULT '',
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
  nm_pelaksana       varchar(150),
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_kinerja_doctor_options(p_days integer DEFAULT 180)
RETURNS TABLE(
  nm_pelaksana  varchar(150),
  last_activity timestamp,
  total         bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
AS $fn$
  SELECT v.nm_pelaksana::varchar(150),
         MAX(v.tgl_hasil),
         COUNT(*)::bigint
  FROM lis.v_kinerja_validasi v
  WHERE v.nm_pelaksana IS NOT NULL
    AND v.tgl_hasil >= CURRENT_TIMESTAMP - make_interval(days => GREATEST(p_days, 1))
  GROUP BY v.nm_pelaksana
  ORDER BY COUNT(*) DESC, v.nm_pelaksana;
$fn$;

-- ============================================================================
-- 3. Fungsi laporan Tarikan Data Bulanan (0034) — output nama 150
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_tarikan_detail(
  p_from      timestamp,
  p_to        timestamp,
  p_divisi    varchar(4)  DEFAULT '',
  p_dokter    varchar(150) DEFAULT '',
  p_after_ts  timestamp   DEFAULT NULL,
  p_after_id  integer     DEFAULT NULL,
  p_limit     integer     DEFAULT 500
)
RETURNS TABLE(
  id                integer,
  no_pendaftaran_lab varchar(12),
  kd_tindakan       varchar(10),
  nm_tindakan       varchar(120),
  norm              varchar(12),
  nama_pasien       varchar(35),
  ruangan           varchar(255),
  asal              varchar(255),
  cara_bayar        varchar(35),
  nm_pelaksana      varchar(150),
  tgl_tindakan      varchar(16),
  tgl_hasil         varchar(16),
  tgl_hasil_cursor  varchar(26),
  send_status       integer
)
LANGUAGE sql
STABLE
PARALLEL SAFE
SET jit = off
AS $fn$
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
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_tarikan_doctor_options(
  p_limit integer DEFAULT 500
)
RETURNS TABLE(
  nm_pelaksana varchar(150),
  total        bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
SET jit = off
AS $fn$
  SELECT NULLIF(BTRIM(tl.nm_pelaksana), '')::varchar(150) AS nm_pelaksana,
         COUNT(*)::bigint AS total
  FROM lis.tlyn_hsl_lab tl
  WHERE tl.send_status_2 = 1
    AND NULLIF(BTRIM(tl.nm_pelaksana), '') IS NOT NULL
  GROUP BY 1
  ORDER BY 2 DESC, 1
  LIMIT GREATEST(COALESCE(p_limit, 500), 1);
$fn$;

-- ============================================================================
-- 4. Ownership + grant (CREATE OR REPLACE mempertahankan ACL lama, blok ini
--    hanya menormalkan bila migrasi dijalankan pada database baru)
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER VIEW lis.v_kinerja_validasi OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_kinerja_doctor_options(integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_tarikan_doctor_options(integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT ON lis.v_kinerja_validasi TO lis_app;
    GRANT EXECUTE ON FUNCTION
      lis.fn_kinerja_by_doctor(timestamp, timestamp, varchar, varchar, integer),
      lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer),
      lis.fn_kinerja_doctor_options(integer),
      lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer),
      lis.fn_tarikan_doctor_options(integer)
    TO lis_app;
  END IF;
END
$$;

ANALYZE lis.tlyn_hsl_lab;

COMMIT;