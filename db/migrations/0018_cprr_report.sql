-- Migrasi fitur Laporan CPRR Infinity vs SIMRS (orderan/tindakan SIMRS, pemakaian per reagen,
-- pengulangan & persentase pengulangan bulanan, serta optimasi fn_sync_simrs_tindakan_master).

BEGIN;

SET search_path TO lis, public;

-- 1. Metadata Reagen pada lis.infinity_test_master (dapat diatur manual oleh user)
ALTER TABLE lis.infinity_test_master
  ADD COLUMN IF NOT EXISTS reagent_code varchar(50),
  ADD COLUMN IF NOT EXISTS reagent_name text,
  ADD COLUMN IF NOT EXISTS reagent_per_test numeric(10,3) NOT NULL DEFAULT 1.000,
  ADD COLUMN IF NOT EXISTS unit_cost numeric(14,2);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'chk_infinity_test_master_reagent_per_test'
      AND conrelid = 'lis.infinity_test_master'::regclass
  ) THEN
    ALTER TABLE lis.infinity_test_master
      ADD CONSTRAINT chk_infinity_test_master_reagent_per_test
      CHECK (reagent_per_test > 0);
  END IF;
END
$$;

CREATE INDEX IF NOT EXISTS idx_infinity_test_master_reagent
  ON lis.infinity_test_master (reagent_name);

-- 2. Index & optimasi fn_sync_simrs_tindakan_master (menghilangkan overhead PL/pgSQL & ARRAY_AGG)
CREATE INDEX IF NOT EXISTS idx_worklist_tindakan_tgl_tindakan
  ON lis.worklist_tindakan (tgl_tindakan);

CREATE OR REPLACE FUNCTION lis.fn_sync_simrs_tindakan_master(p_months integer DEFAULT 12)
RETURNS TABLE(synced_count integer, active_count integer)
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_cutoff     timestamp;
  v_synced     integer := 0;
  v_active_cnt integer := 0;
BEGIN
  IF p_months IS NOT NULL AND p_months > 0 THEN
    v_cutoff := (CURRENT_DATE - make_interval(months => p_months))::timestamp;
  ELSE
    v_cutoff := NULL;
  END IF;

  CREATE TEMP TABLE tmp_sync_tindakan ON COMMIT DROP AS
  WITH src AS (
    SELECT
      BTRIM(wt.kd_tindakan) AS kd_tindakan,
      COALESCE(NULLIF(BTRIM(wt.nm_tindakan), ''), BTRIM(wt.kd_tindakan)) AS nm_tindakan,
      COALESCE(
        wt.tgl_tindakan,
        CASE
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'YYYY-MM-DD HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}$'
            THEN to_timestamp(wh.tanggal_terima, 'YYYY-MM-DD')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'DD/MM/YYYY HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}$'
            THEN to_timestamp(wh.tanggal_terima, 'DD/MM/YYYY')
          ELSE NULL
        END
      ) AS eff_ts
    FROM lis.worklist_tindakan wt
    LEFT JOIN lis.worklist_header wh
      ON wt.tgl_tindakan IS NULL
     AND wh.no_pendaftaran = wt.no_pendaftaran
    WHERE NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
  ),
  filtered AS (
    SELECT kd_tindakan, nm_tindakan, eff_ts
    FROM src
    WHERE v_cutoff IS NULL OR (eff_ts IS NOT NULL AND eff_ts >= v_cutoff)
  ),
  by_name AS (
    SELECT
      kd_tindakan,
      nm_tindakan,
      COUNT(*)::bigint AS name_cnt,
      MAX(eff_ts) AS name_max_ts
    FROM filtered
    GROUP BY kd_tindakan, nm_tindakan
  ),
  totals AS (
    SELECT
      kd_tindakan,
      SUM(name_cnt)::integer AS cnt,
      MAX(name_max_ts) AS max_ts
    FROM by_name
    GROUP BY kd_tindakan
  ),
  latest_name AS (
    SELECT DISTINCT ON (kd_tindakan)
      kd_tindakan,
      nm_tindakan
    FROM by_name
    ORDER BY kd_tindakan, name_max_ts DESC NULLS LAST, name_cnt DESC, nm_tindakan DESC
  )
  SELECT
    t.kd_tindakan,
    ln.nm_tindakan,
    t.cnt,
    t.max_ts::timestamptz AS last_seen_at
  FROM totals t
  JOIN latest_name ln
    ON ln.kd_tindakan = t.kd_tindakan;

  UPDATE lis.simrs_tindakan_master m
  SET order_count_1y = 0,
      updated_at = CURRENT_TIMESTAMP
  WHERE m.order_count_1y <> 0
    AND NOT EXISTS (
      SELECT 1 FROM tmp_sync_tindakan t WHERE t.kd_tindakan = m.kd_tindakan
    );

  INSERT INTO lis.simrs_tindakan_master (
    kd_tindakan, nm_tindakan, order_count_1y, last_seen_at, is_active, updated_at
  )
  SELECT
    t.kd_tindakan,
    t.nm_tindakan,
    t.cnt,
    t.last_seen_at,
    true,
    CURRENT_TIMESTAMP
  FROM tmp_sync_tindakan t
  ON CONFLICT (kd_tindakan) DO UPDATE SET
    nm_tindakan    = COALESCE(NULLIF(EXCLUDED.nm_tindakan, ''), lis.simrs_tindakan_master.nm_tindakan),
    order_count_1y = EXCLUDED.order_count_1y,
    last_seen_at   = COALESCE(EXCLUDED.last_seen_at, lis.simrs_tindakan_master.last_seen_at),
    updated_at     = CURRENT_TIMESTAMP;

  SELECT COUNT(*)::integer INTO v_synced FROM tmp_sync_tindakan;
  SELECT COUNT(*)::integer INTO v_active_cnt FROM lis.simrs_tindakan_master WHERE is_active;

  RETURN QUERY SELECT v_synced, v_active_cnt;
END
$fn$;

-- 3. Helper label periode bahasa Indonesia ('202611' -> 'November 2026')
CREATE OR REPLACE FUNCTION lis.fn_period_label_id(p_periode varchar(6))
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $fn$
DECLARE
  v_clean text := BTRIM(COALESCE(p_periode, ''));
  v_year  text;
  v_month integer;
  v_names text[] := ARRAY[
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
  ];
BEGIN
  IF v_clean !~ '^\d{6}$' THEN
    RETURN v_clean;
  END IF;
  v_year := SUBSTRING(v_clean FROM 1 FOR 4);
  v_month := SUBSTRING(v_clean FROM 5 FOR 2)::integer;
  IF v_month < 1 OR v_month > 12 THEN
    RETURN v_clean;
  END IF;
  RETURN v_names[v_month] || ' ' || v_year;
END
$fn$;

-- 4. Helper internal jumlah order SIMRS per kd_tindakan pada bulan p_periode
CREATE OR REPLACE FUNCTION lis.fn_simrs_monthly_orders_by_kd(p_periode varchar(6))
RETURNS TABLE(kd_tindakan varchar(20), order_cnt bigint)
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
  v_clean  text := BTRIM(COALESCE(p_periode, ''));
  v_start  timestamp;
  v_end    timestamp;
  v_ym     text;
  v_my     text;
BEGIN
  IF v_clean !~ '^\d{6}$' THEN
    RETURN;
  END IF;
  v_start := to_date(v_clean || '01', 'YYYYMMDD')::timestamp;
  v_end := (v_start + interval '1 month')::timestamp;
  v_ym := to_char(v_start, 'YYYY-MM');
  v_my := to_char(v_start, 'MM/YYYY');

  RETURN QUERY
  WITH month_headers AS (
    SELECT wh.no_pendaftaran
    FROM lis.worklist_header wh
    WHERE (
      LEFT(wh.tanggal_terima, 7) = v_ym
      OR SUBSTRING(wh.tanggal_terima FROM 4 FOR 7) = v_my
    )
      AND (
        CASE
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'YYYY-MM-DD HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}$'
            THEN to_timestamp(wh.tanggal_terima, 'YYYY-MM-DD')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'DD/MM/YYYY HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}$'
            THEN to_timestamp(wh.tanggal_terima, 'DD/MM/YYYY')
          ELSE NULL
        END
      ) >= v_start
      AND (
        CASE
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'YYYY-MM-DD HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{4}-\d{2}-\d{2}$'
            THEN to_timestamp(wh.tanggal_terima, 'YYYY-MM-DD')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}\s+\d{2}:\d{2}:\d{2}'
            THEN to_timestamp(SUBSTRING(wh.tanggal_terima FROM 1 FOR 19), 'DD/MM/YYYY HH24:MI:SS')
          WHEN wh.tanggal_terima ~ '^\d{2}/\d{2}/\d{4}$'
            THEN to_timestamp(wh.tanggal_terima, 'DD/MM/YYYY')
          ELSE NULL
        END
      ) < v_end
  ),
  wt_month AS (
    SELECT BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM lis.worklist_tindakan wt
    WHERE wt.tgl_tindakan >= v_start
      AND wt.tgl_tindakan < v_end
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
    UNION ALL
    SELECT BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM lis.worklist_tindakan wt
    JOIN month_headers mh
      ON mh.no_pendaftaran = wt.no_pendaftaran
    WHERE wt.tgl_tindakan IS NULL
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
  )
  SELECT
    wm.kd AS kd_tindakan,
    COUNT(*)::bigint AS order_cnt
  FROM wt_month wm
  GROUP BY wm.kd;
END
$fn$;

-- 5. KPI Eksekutif Bulanan CPRR Infinity vs SIMRS
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_kpi(p_periode varchar(6))
RETURNS TABLE(
  periode                varchar(6),
  period_label           text,
  simrs_total_orders     bigint,
  simrs_mapped_orders    bigint,
  total_reportable_tests bigint,
  total_runs             bigint,
  total_reagent_used     numeric(14,3),
  total_rerun_count      bigint,
  overall_rerun_pct      numeric(6,2),
  matched_tests          bigint,
  unmatched_tests        bigint,
  matched_pct            numeric(6,2)
)
LANGUAGE sql
STABLE
AS $fn$
  WITH simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  simrs_agg AS (
    SELECT
      COALESCE(SUM(s.order_cnt), 0)::bigint AS total_orders,
      COALESCE(SUM(s.order_cnt) FILTER (
        WHERE EXISTS (
          SELECT 1
          FROM lis.simrs_tindakan_infinity_map m
          WHERE m.kd_tindakan = s.kd_tindakan
            AND m.status = 'ACTIVE'
        )
      ), 0)::bigint AS mapped_orders
    FROM simrs_kd s
  ),
  inf_agg AS (
    SELECT
      COUNT(*)::bigint AS reportable_tests,
      COALESCE(SUM(v.jum), 0)::bigint AS runs,
      COALESCE(SUM(v.jum * COALESCE(im.reagent_per_test, 1.000)), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(v.rerun_count), 0)::bigint AS rerun_cnt,
      COUNT(*) FILTER (WHERE v.reconcile_status = 'MATCHED')::bigint AS matched_cnt,
      COUNT(*) FILTER (WHERE v.reconcile_status <> 'MATCHED')::bigint AS unmatched_cnt
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    WHERE v.periode = p_periode
  )
  SELECT
    p_periode::varchar(6) AS periode,
    lis.fn_period_label_id(p_periode) AS period_label,
    sa.total_orders AS simrs_total_orders,
    sa.mapped_orders AS simrs_mapped_orders,
    ia.reportable_tests AS total_reportable_tests,
    ia.runs AS total_runs,
    ia.reagent_used AS total_reagent_used,
    ia.rerun_cnt AS total_rerun_count,
    COALESCE(ROUND(100.0 * ia.rerun_cnt / NULLIF(ia.runs, 0), 2), 0.00)::numeric(6,2) AS overall_rerun_pct,
    ia.matched_cnt AS matched_tests,
    ia.unmatched_cnt AS unmatched_tests,
    COALESCE(ROUND(100.0 * ia.matched_cnt / NULLIF(ia.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct
  FROM simrs_agg sa
  CROSS JOIN inf_agg ia;
$fn$;

-- 6. Ringkasan Bulanan CPRR per Reagen
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_reagent(p_periode varchar(6))
RETURNS TABLE(
  reagent_code         text,
  reagent_name         text,
  test_variety_cnt     integer,
  simrs_order_cnt      bigint,
  simrs_matched_orders bigint,
  reportable_tests     bigint,
  matched_tests        bigint,
  unmatched_tests      bigint,
  total_runs           bigint,
  reagent_used         numeric(14,3),
  rerun_count          bigint,
  rerun_pct            numeric(6,2),
  matched_pct          numeric(6,2)
)
LANGUAGE sql
STABLE
AS $fn$
  WITH simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  recap_enriched AS (
    SELECT
      v.r_tests,
      v.ext_sample_id,
      v.kd_tindakan,
      v.reconcile_status,
      v.jum,
      v.rerun_count,
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, v.test_name)), ''),
        v.r_tests
      ) AS r_name,
      COALESCE(im.reagent_per_test, 1.000) AS r_per_test
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    WHERE v.periode = p_periode
  ),
  reagent_kd AS (
    SELECT DISTINCT
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(im.test_name), ''),
        im.r_tests
      ) AS r_name,
      m.kd_tindakan
    FROM lis.simrs_tindakan_infinity_map m
    JOIN lis.infinity_test_master im
      ON im.r_tests = m.r_tests
    WHERE m.status = 'ACTIVE'
  ),
  simrs_by_reagent AS (
    SELECT
      rk.r_code,
      rk.r_name,
      COALESCE(SUM(sk.order_cnt), 0)::bigint AS simrs_orders
    FROM reagent_kd rk
    JOIN simrs_kd sk
      ON sk.kd_tindakan = rk.kd_tindakan
    GROUP BY rk.r_code, rk.r_name
  ),
  inf_by_reagent AS (
    SELECT
      re.r_code,
      re.r_name,
      COUNT(DISTINCT re.r_tests)::integer AS test_variety_cnt,
      COUNT(DISTINCT (re.ext_sample_id || '|' || re.kd_tindakan))
        FILTER (WHERE re.reconcile_status = 'MATCHED' AND re.ext_sample_id IS NOT NULL)::bigint AS simrs_matched_orders,
      COUNT(*)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE re.reconcile_status = 'MATCHED')::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE re.reconcile_status <> 'MATCHED')::bigint AS unmatched_tests,
      COALESCE(SUM(re.jum), 0)::bigint AS total_runs,
      COALESCE(SUM(re.jum * re.r_per_test), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(re.rerun_count), 0)::bigint AS rerun_count
    FROM recap_enriched re
    GROUP BY re.r_code, re.r_name
  )
  SELECT
    ib.r_code AS reagent_code,
    ib.r_name AS reagent_name,
    ib.test_variety_cnt,
    COALESCE(sr.simrs_orders, 0)::bigint AS simrs_order_cnt,
    ib.simrs_matched_orders,
    ib.reportable_tests,
    ib.matched_tests,
    ib.unmatched_tests,
    ib.total_runs,
    ib.reagent_used,
    ib.rerun_count,
    COALESCE(ROUND(100.0 * ib.rerun_count / NULLIF(ib.total_runs, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    COALESCE(ROUND(100.0 * ib.matched_tests / NULLIF(ib.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct
  FROM inf_by_reagent ib
  LEFT JOIN simrs_by_reagent sr
    ON sr.r_code = ib.r_code
   AND sr.r_name = ib.r_name
  ORDER BY ib.total_runs DESC, ib.r_name ASC;
$fn$;

-- 7. Detail Bulanan CPRR (dipakai UI Perbandingan SIMRS vs Infinity & JasperReports)
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_detail(
  p_periode varchar(6),
  p_reagent text DEFAULT '',
  p_status  text DEFAULT ''
)
RETURNS TABLE(
  reagent_code     text,
  reagent_name     text,
  r_tests          text,
  test_name        text,
  external_code    text,
  kd_tindakan      varchar(20),
  nm_tindakan      text,
  reconcile_status text,
  simrs_order_cnt  bigint,
  reportable_tests bigint,
  matched_tests    bigint,
  unmatched_tests  bigint,
  total_runs       bigint,
  reagent_used     numeric(14,3),
  rerun_count      bigint,
  rerun_pct        numeric(6,2),
  simrs_gap        bigint
)
LANGUAGE sql
STABLE
AS $fn$
  WITH simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, v.test_name)), ''),
        v.r_tests
      ) AS r_name,
      v.r_tests,
      COALESCE(NULLIF(BTRIM(v.test_name), ''), v.r_tests) AS t_name,
      COALESCE(NULLIF(BTRIM(v.external_code), ''), '-') AS ext_code,
      v.kd_tindakan,
      COALESCE(v.nm_tindakan, '-') AS nm_tindakan,
      v.reconcile_status,
      COALESCE(im.reagent_per_test, 1.000) AS r_per_test,
      v.jum,
      v.rerun_count
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    WHERE v.periode = p_periode
  ),
  agg AS (
    SELECT
      b.r_code,
      b.r_name,
      b.r_tests,
      b.t_name,
      b.ext_code,
      b.kd_tindakan,
      b.nm_tindakan,
      b.reconcile_status,
      COUNT(*)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE b.reconcile_status = 'MATCHED')::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE b.reconcile_status <> 'MATCHED')::bigint AS unmatched_tests,
      COALESCE(SUM(b.jum), 0)::bigint AS total_runs,
      COALESCE(SUM(b.jum * b.r_per_test), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(b.rerun_count), 0)::bigint AS rerun_count
    FROM base b
    WHERE (
        NULLIF(BTRIM(COALESCE(p_reagent, '')), '') IS NULL
        OR b.r_name ILIKE ('%' || BTRIM(p_reagent) || '%')
        OR b.r_code ILIKE ('%' || BTRIM(p_reagent) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_status, '')), '') IS NULL
        OR b.reconcile_status = BTRIM(p_status)
      )
    GROUP BY
      b.r_code, b.r_name, b.r_tests, b.t_name, b.ext_code,
      b.kd_tindakan, b.nm_tindakan, b.reconcile_status
  )
  SELECT
    a.r_code AS reagent_code,
    a.r_name AS reagent_name,
    a.r_tests,
    a.t_name AS test_name,
    a.ext_code AS external_code,
    a.kd_tindakan,
    a.nm_tindakan,
    a.reconcile_status,
    COALESCE(sk.order_cnt, 0)::bigint AS simrs_order_cnt,
    a.reportable_tests,
    a.matched_tests,
    a.unmatched_tests,
    a.total_runs,
    a.reagent_used,
    a.rerun_count,
    COALESCE(ROUND(100.0 * a.rerun_count / NULLIF(a.total_runs, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    (a.total_runs - COALESCE(sk.order_cnt, 0))::bigint AS simrs_gap
  FROM agg a
  LEFT JOIN simrs_kd sk
    ON sk.kd_tindakan = a.kd_tindakan
  ORDER BY a.r_name ASC, a.total_runs DESC, a.r_tests ASC, a.kd_tindakan ASC NULLS LAST;
$fn$;

-- 8. Registrasi Menu Reports -> Laporan CPRR Infinity (idempoten + sync sequence)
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
SELECT 4, 'TUniRepCprrInfinity', 'Laporan CPRR Infinity', 1, 1
WHERE NOT EXISTS (
  SELECT 1 FROM lis.menu_child WHERE name = 'TUniRepCprrInfinity'
);

UPDATE lis.menu_child
SET menu_id = 4,
    description = 'Laporan CPRR Infinity',
    flg_active = 1
WHERE name = 'TUniRepCprrInfinity';

INSERT INTO lis.user_profile_menus (user_profile_id, menu_child_id)
SELECT DISTINCT upm.user_profile_id, mc_new.id
FROM lis.menu_child mc_adm
JOIN lis.user_profile_menus upm
  ON upm.menu_child_id = mc_adm.id
CROSS JOIN lis.menu_child mc_new
WHERE mc_adm.name = 'TUniAdmTests'
  AND mc_new.name = 'TUniRepCprrInfinity'
  AND NOT EXISTS (
    SELECT 1
    FROM lis.user_profile_menus x
    WHERE x.user_profile_id = upm.user_profile_id
      AND x.menu_child_id = mc_new.id
  );

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER FUNCTION lis.fn_sync_simrs_tindakan_master(integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_period_label_id(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT EXECUTE
      ON FUNCTION
        lis.fn_sync_simrs_tindakan_master(integer),
        lis.fn_period_label_id(varchar),
        lis.fn_simrs_monthly_orders_by_kd(varchar),
        lis.fn_cprr_monthly_kpi(varchar),
        lis.fn_cprr_monthly_by_reagent(varchar),
        lis.fn_cprr_monthly_detail(varchar, text, text)
      TO lis_app;
  END IF;
END
$$;

COMMIT;
