-- 0034_tarikan_data_bulanan.sql
-- Laporan "Tarikan Data Bulanan" (menu Report) — PostgreSQL only.
-- Melanjutkan query manual lama TASKS/Tmp/report_tarikan_data_bulanan/mysql_tarik_data.sql
-- (dulu MySQL) ke lis.tlyn_hsl_lab + lis.worklist_header + lis.test.
--
-- Filter: periode tgl_hasil, divisi (PK/MK dari master test + override 0032), dokter.
-- Hanya baris send_status_2 = 1 (sesuai query asal).
--
-- Desain kecepatan:
--   * index partial covering utk keyset pagination (index-only scan kolom tlyn)
--   * satu roundtrip ringkasan: KPI + tren (harian <= 31 hari, selain itu bulanan)
--     dikembalikan dalam satu row (jsonb)
--   * detail memakai keyset (after_ts, after_id), bukan OFFSET
--   * fn_tarikan_doctor_options tanpa window tanggal (data legacy tetap muncul)
--
-- IDEMPOTENT: aman dijalankan ulang.

BEGIN;

SET search_path TO lis, public;

-- ============================================================================
-- 1. Index pendukung keyset + index-only scan
-- ============================================================================
-- Di produksi jalankan manual saat sepi (tidak boleh di dalam transaksi):
--   CREATE INDEX CONCURRENTLY idx_tlyn_hsl_lab_tarikan
--     ON lis.tlyn_hsl_lab (tgl_hasil, id) WHERE send_status_2 = 1;
-- Index sengaja TANPA INCLUDE: versi INCLUDE 91 MB (lebih besar dari heap)
-- terbukti tidak dipakai planner; versi lean 27 MB dipakai keyset detail
-- dan membuang heap rows non-validasi.
CREATE INDEX IF NOT EXISTS idx_tlyn_hsl_lab_tarikan
  ON lis.tlyn_hsl_lab (tgl_hasil, id)
  WHERE send_status_2 = 1;

-- ============================================================================
-- 2. Ringkasan: KPI + tren dalam SATU roundtrip
-- ----------------------------------------------------------------------------
-- Patokan dev (Nov 2021, 78.129 baris): scan TLN-only ~95 ms, trend ~43 ms,
-- prev ~40 ms, join pasien unik ~200 ms, total ~380-450 ms warm.
-- Join worklist hanya dipakai utk hitung pasien unik (norm), bukan agregat.
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_tarikan_summary(
  p_from    timestamp,
  p_to      timestamp,
  p_divisi  varchar(4) DEFAULT '',
  p_dokter  varchar(64) DEFAULT ''
)
RETURNS TABLE(
  total        bigint,
  patients     bigint,
  tindakan     bigint,
  doctors      bigint,
  active_days  bigint,
  prev_total   bigint,
  trend_mode   varchar(6),
  trend        jsonb,
  first_hasil  timestamp,
  last_hasil   timestamp
)
LANGUAGE sql
STABLE
PARALLEL SAFE
SET jit = off
SET work_mem = '32MB'
AS $fn$
  WITH p AS (
    SELECT p_from AS f, p_to AS t, p_from - (p_to - p_from) AS pf
  ),
  mode AS (
    SELECT CASE WHEN (t - f) <= interval '31 days' THEN true ELSE false END AS is_daily
    FROM p
  ),
  flt AS (
    SELECT tl.tgl_hasil,
           tl.kd_tindakan_periksa,
           tl.no_pendaftaran_lab,
           NULLIF(BTRIM(tl.nm_pelaksana), '') AS nm_pelaksana
    FROM p
    JOIN lis.tlyn_hsl_lab tl
      ON tl.tgl_hasil >= p.f
     AND tl.tgl_hasil <  p.t
    LEFT JOIN lis.v_test_master_kode tm
      ON tm.kode = tl.kd_tindakan_periksa
    LEFT JOIN lis.kinerja_divisi_map dm
      ON dm.kd_tindakan = tl.kd_tindakan_periksa
    WHERE tl.send_status_2 = 1
      AND (p_divisi = '' OR COALESCE(dm.divisi, tm.divisi_master, 'PK') = p_divisi)
      AND (p_dokter = '' OR BTRIM(tl.nm_pelaksana) = p_dokter)
  ),
  agg AS (
    SELECT COUNT(*)::bigint                              AS total,
           COUNT(DISTINCT f.kd_tindakan_periksa)::bigint AS tindakan,
           COUNT(DISTINCT f.nm_pelaksana)::bigint        AS doctors,
           COUNT(DISTINCT f.tgl_hasil::date)::bigint     AS active_days,
           MIN(f.tgl_hasil)                              AS first_hasil,
           MAX(f.tgl_hasil)                              AS last_hasil
    FROM flt f
  ),
  pat AS (
    SELECT COUNT(DISTINCT wh.norm)::bigint AS c
    FROM flt f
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
    FROM flt f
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
    FROM p
    JOIN lis.tlyn_hsl_lab tl
      ON tl.tgl_hasil >= p.pf
     AND tl.tgl_hasil <  p.f
    LEFT JOIN lis.v_test_master_kode tm
      ON tm.kode = tl.kd_tindakan_periksa
    LEFT JOIN lis.kinerja_divisi_map dm
      ON dm.kd_tindakan = tl.kd_tindakan_periksa
    WHERE tl.send_status_2 = 1
      AND (p_divisi = '' OR COALESCE(dm.divisi, tm.divisi_master, 'PK') = p_divisi)
      AND (p_dokter = '' OR BTRIM(tl.nm_pelaksana) = p_dokter)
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
$fn$;

-- ============================================================================
-- 3. Detail keyset (tanpa OFFSET)
-- ============================================================================
DROP FUNCTION IF EXISTS lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer);
CREATE FUNCTION lis.fn_tarikan_detail(
  p_from      timestamp,
  p_to        timestamp,
  p_divisi    varchar(4)  DEFAULT '',
  p_dokter    varchar(64) DEFAULT '',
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
  nm_pelaksana      varchar(35),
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
         NULLIF(BTRIM(tl.nm_pelaksana), '')::varchar(35),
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

-- ============================================================================
-- 4. Opsi dokter (tanpa window tanggal — data arsip tetap muncul)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_tarikan_doctor_options(
  p_limit integer DEFAULT 500
)
RETURNS TABLE(
  nm_pelaksana varchar(35),
  total        bigint
)
LANGUAGE sql
STABLE
PARALLEL SAFE
SET jit = off
AS $fn$
  SELECT NULLIF(BTRIM(tl.nm_pelaksana), '')::varchar(35) AS nm_pelaksana,
         COUNT(*)::bigint AS total
  FROM lis.tlyn_hsl_lab tl
  WHERE tl.send_status_2 = 1
    AND NULLIF(BTRIM(tl.nm_pelaksana), '') IS NOT NULL
  GROUP BY 1
  ORDER BY 2 DESC, 1
  LIMIT GREATEST(COALESCE(p_limit, 500), 1);
$fn$;

-- ============================================================================
-- 5. Menu Report (menu_id = 4) + hak akses
-- ============================================================================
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
SELECT 4, 'TUniRepTarikanDataBulanan', 'Tarikan Data Bulanan', 3, 1
WHERE NOT EXISTS (
  SELECT 1 FROM lis.menu_child WHERE name = 'TUniRepTarikanDataBulanan'
);

UPDATE lis.menu_child
SET menu_id = 4,
    description = 'Tarikan Data Bulanan',
    sort_seq = 3,
    flg_active = 1
WHERE name = 'TUniRepTarikanDataBulanan';

INSERT INTO lis.user_profile_menus (user_profile_id, menu_child_id)
SELECT DISTINCT upm.user_profile_id, mc_new.id
FROM lis.menu_child mc_src
JOIN lis.user_profile_menus upm
  ON upm.menu_child_id = mc_src.id
CROSS JOIN lis.menu_child mc_new
WHERE mc_src.name IN ('TUniRepCprrInfinity', 'TUniRepKinerjaDokter')
  AND mc_new.name = 'TUniRepTarikanDataBulanan'
  AND NOT EXISTS (
    SELECT 1
    FROM lis.user_profile_menus x
    WHERE x.user_profile_id = upm.user_profile_id
      AND x.menu_child_id = mc_new.id
  );

-- ============================================================================
-- 6. Ownership, grant, statistik
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER FUNCTION lis.fn_tarikan_summary(timestamp, timestamp, varchar, varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_tarikan_doctor_options(integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT EXECUTE ON FUNCTION
      lis.fn_tarikan_summary(timestamp, timestamp, varchar, varchar),
      lis.fn_tarikan_detail(timestamp, timestamp, varchar, varchar, timestamp, integer, integer),
      lis.fn_tarikan_doctor_options(integer)
    TO lis_app;
  END IF;
END
$$;

ANALYZE lis.tlyn_hsl_lab;

COMMIT;