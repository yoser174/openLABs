-- 0024_workunit_instrument_group.sql
-- Memfokuskan WorkUnit (tResults.WorkUnit) sebagai pengelompokan unit pada Master Group Instrument
-- (lis.infinity_workunit_master -> lis.infinity_instrument_group), serta mengembalikan
-- laporan CPRR (fungsi & view summary) agar bersih tanpa filter/kolom WorkUnit terpisah.
-- Tetap mempertahankan optimasi performa join langsung t.kode = wt.kd_tindakan dari migrasi 0022.

BEGIN;

-- 1) Master WorkUnit <-> Group Instrument / Vendor
CREATE TABLE IF NOT EXISTS lis.infinity_workunit_master (
  work_unit      text        PRIMARY KEY,
  instrument_id  text,
  group_id       integer     REFERENCES lis.infinity_instrument_group(id)
                             ON UPDATE CASCADE ON DELETE SET NULL,
  is_active      boolean     NOT NULL DEFAULT true,
  notes          text,
  last_seen_at   timestamptz,
  created_by     text,
  updated_by     text,
  created_at     timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at     timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_inf_workunit_master_group
  ON lis.infinity_workunit_master (group_id);

CREATE INDEX IF NOT EXISTS idx_inf_workunit_master_inst
  ON lis.infinity_workunit_master (instrument_id);

-- 2) Fungsi sync otomatis daftar WorkUnit dari lis.infinity_test_recap (tanpa menimpa group_id)
CREATE OR REPLACE FUNCTION lis.fn_sync_workunit_master()
RETURNS integer
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_cnt integer := 0;
BEGIN
  WITH wu_src AS (
    SELECT
      BTRIM(r.work_unit) AS work_unit,
      (
        ARRAY_AGG(NULLIF(BTRIM(r.instrument_id), '') ORDER BY r.refreshed_at DESC)
        FILTER (WHERE NULLIF(BTRIM(r.instrument_id), '') IS NOT NULL)
      )[1] AS instrument_id,
      MAX(r.refreshed_at) AS last_seen_at
    FROM lis.infinity_test_recap r
    WHERE NULLIF(BTRIM(r.work_unit), '') IS NOT NULL
    GROUP BY BTRIM(r.work_unit)
  ),
  upserted AS (
    INSERT INTO lis.infinity_workunit_master (
      work_unit, instrument_id, is_active, last_seen_at, updated_at
    )
    SELECT
      s.work_unit,
      s.instrument_id,
      true,
      s.last_seen_at,
      CURRENT_TIMESTAMP
    FROM wu_src s
    ON CONFLICT (work_unit) DO UPDATE SET
      instrument_id = COALESCE(
        NULLIF(BTRIM(EXCLUDED.instrument_id), ''),
        lis.infinity_workunit_master.instrument_id
      ),
      last_seen_at = GREATEST(
        COALESCE(lis.infinity_workunit_master.last_seen_at, EXCLUDED.last_seen_at),
        EXCLUDED.last_seen_at
      ),
      updated_at = CURRENT_TIMESTAMP
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_cnt FROM upserted;

  RETURN v_cnt;
END
$fn$;

-- Update fn_sync_instrument_test_map agar sekalian menyinkronkan WorkUnit
CREATE OR REPLACE FUNCTION lis.fn_sync_instrument_test_map()
RETURNS TABLE(instrument_cnt integer, map_cnt integer)
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_inst_cnt integer := 0;
  v_map_cnt  integer := 0;
BEGIN
  PERFORM lis.fn_sync_infinity_test_master();

  WITH inst_src AS (
    SELECT
      BTRIM(r.instrument_id) AS instrument_id,
      COALESCE(
        (
          ARRAY_AGG(NULLIF(BTRIM(r.instrument_name), '') ORDER BY r.refreshed_at DESC)
          FILTER (WHERE NULLIF(BTRIM(r.instrument_name), '') IS NOT NULL)
        )[1],
        BTRIM(r.instrument_id)
      ) AS instrument_name,
      MAX(r.refreshed_at) AS last_seen_at
    FROM lis.infinity_test_recap r
    WHERE NULLIF(BTRIM(r.instrument_id), '') IS NOT NULL
    GROUP BY BTRIM(r.instrument_id)
  ),
  upserted_inst AS (
    INSERT INTO lis.infinity_instrument_master (
      instrument_id, instrument_name, is_active, last_seen_at, updated_at
    )
    SELECT
      s.instrument_id,
      s.instrument_name,
      true,
      s.last_seen_at,
      CURRENT_TIMESTAMP
    FROM inst_src s
    ON CONFLICT (instrument_id) DO UPDATE SET
      instrument_name = COALESCE(
        NULLIF(BTRIM(EXCLUDED.instrument_name), ''),
        lis.infinity_instrument_master.instrument_name
      ),
      last_seen_at = GREATEST(
        COALESCE(lis.infinity_instrument_master.last_seen_at, EXCLUDED.last_seen_at),
        EXCLUDED.last_seen_at
      ),
      updated_at = CURRENT_TIMESTAMP
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_inst_cnt FROM upserted_inst;

  WITH map_src AS (
    SELECT DISTINCT
      BTRIM(r.instrument_id) AS instrument_id,
      BTRIM(r.r_tests) AS r_tests
    FROM lis.infinity_test_recap r
    WHERE NULLIF(BTRIM(r.instrument_id), '') IS NOT NULL
      AND NULLIF(BTRIM(r.r_tests), '') IS NOT NULL
  ),
  upserted_map AS (
    INSERT INTO lis.infinity_instrument_test_map (
      instrument_id, r_tests, source, is_active
    )
    SELECT ms.instrument_id, ms.r_tests, 'RECAP', true
    FROM map_src ms
    JOIN lis.infinity_instrument_master im ON im.instrument_id = ms.instrument_id
    JOIN lis.infinity_test_master tm ON tm.r_tests = ms.r_tests
    ON CONFLICT (instrument_id, r_tests) DO NOTHING
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_map_cnt FROM upserted_map;

  PERFORM lis.fn_sync_workunit_master();

  RETURN QUERY SELECT v_inst_cnt, v_map_cnt;
END
$fn$;

-- 3) Drop fungsi CPRR lama (baik signature 0023 maupun 0021) sebelum drop & recreate views
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(character varying, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent(character varying, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_detail(character varying, text, text, text, text, text);

DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(character varying, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent(character varying, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_detail(character varying, text, text, text, text);

DROP VIEW IF EXISTS lis.v_infinity_recap_summary_by_tindakan;
DROP VIEW IF EXISTS lis.v_infinity_recap_reconcile;

-- 4) Recreate v_infinity_recap_reconcile dengan prioritas group: wu_grp -> grp -> fb_grp
CREATE OR REPLACE VIEW lis.v_infinity_recap_reconcile AS
SELECT
  r.periode,
  r.ext_sample_id,
  r.r_orders,
  r.r_order_tests,
  r.r_tests,
  r.instrument_id,
  COALESCE(
    NULLIF(BTRIM(r.instrument_name), ''),
    NULLIF(BTRIM(inst.instrument_name), ''),
    NULLIF(BTRIM(r.instrument_id), ''),
    'Manual / Tanpa Alat'
  ) AS instrument_name,
  COALESCE(wu_grp.id, grp.id, fb_grp.id) AS group_id,
  COALESCE(wu_grp.group_code, grp.group_code, fb_grp.group_code, '')::varchar(30) AS group_code,
  COALESCE(wu_grp.group_name, grp.group_name, fb_grp.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
  COALESCE(
    NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb_grp.vendor_name)), ''),
    '-'
  )::varchar(120) AS vendor_name,
  COALESCE(im.test_name, r.test_name) AS test_name,
  COALESCE(im.external_code, r.external_code) AS external_code,
  r.jum,
  GREATEST(r.jum - 1, 0) AS rerun_count,
  matched.test_id,
  matched.kd_tindakan,
  matched.nm_tindakan,
  matched.matched_kd_list,
  COALESCE(matched.matched_tindakan_count, 0) AS matched_tindakan_count,
  wh.tanggal_terima,
  wh.ruangan,
  wh.poli_asal,
  wh.cara_bayar,
  CASE
    WHEN matched.test_id IS NOT NULL THEN 'MATCHED'
    WHEN NOT EXISTS (
      SELECT 1
      FROM lis.test_infinity_map am
      WHERE am.r_tests = r.r_tests
        AND am.status = 'ACTIVE'
    ) THEN 'UNMAPPED_TEST'
    WHEN NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      OR (
        wh.no_pendaftaran IS NULL
        AND NOT EXISTS (
          SELECT 1
          FROM lis.worklist_tindakan wt
          WHERE wt.no_pendaftaran = r.ext_sample_id
        )
      ) THEN 'NO_SIMRS_ORDER'
    ELSE 'ORDER_MISMATCH'
  END AS reconcile_status,
  r.refreshed_at,
  r.work_unit,
  COALESCE(NULLIF(BTRIM(r.work_unit), ''), 'Tanpa WorkUnit') AS work_unit_label
FROM lis.infinity_test_recap r
LEFT JOIN lis.infinity_test_master im
  ON im.r_tests = r.r_tests
LEFT JOIN lis.infinity_workunit_master wu
  ON wu.work_unit = r.work_unit
 AND wu.is_active = true
LEFT JOIN lis.infinity_instrument_group wu_grp
  ON wu_grp.id = wu.group_id
 AND wu_grp.is_active = true
LEFT JOIN lis.infinity_instrument_master inst
  ON inst.instrument_id = r.instrument_id
LEFT JOIN lis.infinity_instrument_group grp
  ON grp.id = inst.group_id
LEFT JOIN LATERAL (
  SELECT
    g2.id,
    g2.group_code,
    g2.group_name,
    g2.vendor_name
  FROM lis.infinity_instrument_test_map itm
  JOIN lis.infinity_instrument_master im2
    ON im2.instrument_id = itm.instrument_id
   AND im2.is_active = true
  JOIN lis.infinity_instrument_group g2
    ON g2.id = im2.group_id
   AND g2.is_active = true
  WHERE wu_grp.id IS NULL
    AND grp.id IS NULL
    AND itm.r_tests = r.r_tests
    AND itm.is_active = true
  ORDER BY g2.sort_order ASC, im2.instrument_id ASC
  LIMIT 1
) fb_grp ON true
LEFT JOIN lis.worklist_header wh
  ON wh.no_pendaftaran = r.ext_sample_id
LEFT JOIN LATERAL (
  SELECT
    (ARRAY_AGG(t.id ORDER BY m.is_primary DESC, t.kode ASC, t.id ASC))[1] AS test_id,
    (ARRAY_AGG(t.kode ORDER BY m.is_primary DESC, t.kode ASC, t.id ASC))[1]::varchar(20) AS kd_tindakan,
    (ARRAY_AGG(t.nama ORDER BY m.is_primary DESC, t.kode ASC, t.id ASC))[1]::text AS nm_tindakan,
    STRING_AGG(DISTINCT t.kode::text, ', ' ORDER BY t.kode::text) AS matched_kd_list,
    COUNT(DISTINCT t.id)::integer AS matched_tindakan_count
  FROM lis.worklist_tindakan wt
  JOIN lis.test t
    ON t.kode = wt.kd_tindakan
   AND t.aktif = 'Y'
  JOIN lis.test_infinity_map m
    ON m.test_id = t.id
   AND m.r_tests = r.r_tests
   AND m.status = 'ACTIVE'
  WHERE wt.no_pendaftaran = r.ext_sample_id
) matched ON true;

-- 5) View summary kembali bersih tanpa pemecahan per work_unit
CREATE OR REPLACE VIEW lis.v_infinity_recap_summary_by_tindakan AS
SELECT
  periode,
  reconcile_status,
  group_code,
  group_name,
  vendor_name,
  instrument_id,
  instrument_name,
  kd_tindakan,
  nm_tindakan,
  r_tests,
  test_name,
  COUNT(DISTINCT r_order_tests)::bigint AS total_order_tests,
  COUNT(DISTINCT ext_sample_id)::bigint AS total_samples,
  COALESCE(SUM(jum), 0)::bigint AS total_jum,
  GREATEST(COALESCE(SUM(jum), 0) - COUNT(DISTINCT r_order_tests), 0)::bigint AS total_rerun
FROM lis.v_infinity_recap_reconcile
GROUP BY
  periode, reconcile_status, group_code, group_name, vendor_name,
  instrument_id, instrument_name, kd_tindakan, nm_tindakan, r_tests, test_name;

-- 6) Recreate 3 fungsi CPRR dengan signature bersih (filter p_instrument & p_group_code)
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_kpi(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  periode                varchar(6),
  period_label           text,
  simrs_total_orders     bigint,
  simrs_mapped_orders    bigint,
  total_reportable_tests bigint,
  total_runs             bigint,
  total_reagent_used     numeric,
  total_rerun_count      bigint,
  overall_rerun_pct      numeric,
  matched_tests          bigint,
  unmatched_tests        bigint,
  matched_pct            numeric
)
LANGUAGE sql
STABLE
AS $fn$
  WITH grp_rtests AS (
    SELECT DISTINCT itm.r_tests
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im ON im.instrument_id = itm.instrument_id
    JOIN lis.infinity_instrument_group g ON g.id = im.group_id
    WHERE itm.is_active = true
      AND UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(p_group_code))
    UNION
    SELECT DISTINCT v.r_tests
    FROM lis.v_infinity_recap_reconcile v
    WHERE v.periode = p_periode
      AND UPPER(BTRIM(v.group_code)) = UPPER(BTRIM(p_group_code))
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  simrs_scoped AS (
    SELECT s.kd_tindakan, s.order_cnt
    FROM simrs_kd s
    WHERE NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
       OR BTRIM(p_group_code) = '__UNGROUPED__'
       OR EXISTS (
         SELECT 1
         FROM lis.test t
         JOIN lis.test_infinity_map m ON m.test_id = t.id AND m.status = 'ACTIVE'
         JOIN grp_rtests gr ON gr.r_tests = m.r_tests
         WHERE UPPER(BTRIM(t.kode)) = UPPER(BTRIM(s.kd_tindakan))
           AND t.aktif = 'Y'
       )
  ),
  simrs_agg AS (
    SELECT
      COALESCE(SUM(s.order_cnt), 0)::bigint AS total_orders,
      COALESCE(SUM(s.order_cnt) FILTER (
        WHERE EXISTS (
          SELECT 1
          FROM lis.test t
          JOIN lis.test_infinity_map m
            ON m.test_id = t.id
           AND m.status = 'ACTIVE'
          WHERE UPPER(BTRIM(t.kode)) = UPPER(BTRIM(s.kd_tindakan))
            AND t.aktif = 'Y'
        )
      ), 0)::bigint AS mapped_orders
    FROM simrs_scoped s
  ),
  inf_filtered AS (
    SELECT
      v.r_order_tests,
      v.reconcile_status,
      v.jum,
      COALESCE(im.reagent_per_test, 1.000) AS r_per_test
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    WHERE v.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(v.instrument_id, '') = '')
        OR v.instrument_id = BTRIM(p_instrument)
        OR v.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(v.group_code, '') = '')
        OR UPPER(BTRIM(v.group_code)) = UPPER(BTRIM(p_group_code))
      )
  ),
  inf_agg AS (
    SELECT
      COUNT(DISTINCT f.r_order_tests)::bigint AS reportable_tests,
      COALESCE(SUM(f.jum), 0)::bigint AS runs,
      COALESCE(SUM(f.jum * f.r_per_test), 0)::numeric(14,3) AS reagent_used,
      GREATEST(COALESCE(SUM(f.jum), 0) - COUNT(DISTINCT f.r_order_tests), 0)::bigint AS rerun_cnt,
      COUNT(DISTINCT f.r_order_tests) FILTER (WHERE f.reconcile_status = 'MATCHED')::bigint AS matched_cnt,
      COUNT(DISTINCT f.r_order_tests) FILTER (WHERE f.reconcile_status <> 'MATCHED')::bigint AS unmatched_cnt
    FROM inf_filtered f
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

CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_reagent(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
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
  reagent_used         numeric,
  rerun_count          bigint,
  rerun_pct            numeric,
  matched_pct          numeric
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
      v.r_order_tests,
      v.ext_sample_id,
      v.kd_tindakan,
      v.reconcile_status,
      v.jum,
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
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(v.instrument_id, '') = '')
        OR v.instrument_id = BTRIM(p_instrument)
        OR v.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(v.group_code, '') = '')
        OR UPPER(BTRIM(v.group_code)) = UPPER(BTRIM(p_group_code))
      )
  ),
  reagent_kd AS (
    SELECT DISTINCT
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(im.test_name), ''),
        im.r_tests
      ) AS r_name,
      BTRIM(t.kode)::varchar(20) AS kd_tindakan
    FROM lis.test_infinity_map m
    JOIN lis.test t
      ON t.id = m.test_id
     AND t.aktif = 'Y'
    JOIN lis.infinity_test_master im
      ON im.r_tests = m.r_tests
    WHERE m.status = 'ACTIVE'
      AND NULLIF(BTRIM(t.kode), '') IS NOT NULL
  ),
  simrs_by_reagent AS (
    SELECT
      rk.r_code,
      rk.r_name,
      COALESCE(SUM(sk.order_cnt), 0)::bigint AS simrs_orders
    FROM reagent_kd rk
    JOIN simrs_kd sk
      ON UPPER(BTRIM(sk.kd_tindakan)) = UPPER(BTRIM(rk.kd_tindakan))
    GROUP BY rk.r_code, rk.r_name
  ),
  inf_by_reagent AS (
    SELECT
      re.r_code,
      re.r_name,
      COUNT(DISTINCT re.r_tests)::integer AS test_variety_cnt,
      COUNT(DISTINCT (re.ext_sample_id || '|' || re.kd_tindakan))
        FILTER (WHERE re.reconcile_status = 'MATCHED' AND re.ext_sample_id IS NOT NULL)::bigint AS simrs_matched_orders,
      COUNT(DISTINCT re.r_order_tests)::bigint AS reportable_tests,
      COUNT(DISTINCT re.r_order_tests) FILTER (WHERE re.reconcile_status = 'MATCHED')::bigint AS matched_tests,
      COUNT(DISTINCT re.r_order_tests) FILTER (WHERE re.reconcile_status <> 'MATCHED')::bigint AS unmatched_tests,
      COALESCE(SUM(re.jum), 0)::bigint AS total_runs,
      COALESCE(SUM(re.jum * re.r_per_test), 0)::numeric(14,3) AS reagent_used,
      GREATEST(COALESCE(SUM(re.jum), 0) - COUNT(DISTINCT re.r_order_tests), 0)::bigint AS rerun_count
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

CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_detail(
  p_periode    varchar(6),
  p_reagent    text DEFAULT '',
  p_status     text DEFAULT '',
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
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
  reagent_used     numeric,
  rerun_count      bigint,
  rerun_pct        numeric,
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
      v.r_order_tests,
      v.jum
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    WHERE v.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(v.instrument_id, '') = '')
        OR v.instrument_id = BTRIM(p_instrument)
        OR v.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(v.group_code, '') = '')
        OR UPPER(BTRIM(v.group_code)) = UPPER(BTRIM(p_group_code))
      )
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
      COUNT(DISTINCT b.r_order_tests)::bigint AS reportable_tests,
      COUNT(DISTINCT b.r_order_tests) FILTER (WHERE b.reconcile_status = 'MATCHED')::bigint AS matched_tests,
      COUNT(DISTINCT b.r_order_tests) FILTER (WHERE b.reconcile_status <> 'MATCHED')::bigint AS unmatched_tests,
      COALESCE(SUM(b.jum), 0)::bigint AS total_runs,
      COALESCE(SUM(b.jum * b.r_per_test), 0)::numeric(14,3) AS reagent_used,
      GREATEST(COALESCE(SUM(b.jum), 0) - COUNT(DISTINCT b.r_order_tests), 0)::bigint AS rerun_count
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
    ON UPPER(BTRIM(sk.kd_tindakan)) = UPPER(BTRIM(a.kd_tindakan))
  ORDER BY a.r_name ASC, a.total_runs DESC, a.r_tests ASC, a.kd_tindakan ASC NULLS LAST;
$fn$;

-- 7) Ownership & Privileges untuk lis_owner / lis_app
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.infinity_workunit_master OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_summary_by_tindakan OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_sync_workunit_master() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_sync_instrument_test_map() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text, text, text) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE lis.infinity_workunit_master
      TO lis_app;
    GRANT SELECT
      ON TABLE lis.v_infinity_recap_reconcile, lis.v_infinity_recap_summary_by_tindakan
      TO lis_app;
    GRANT EXECUTE
      ON FUNCTION
        lis.fn_sync_workunit_master(),
        lis.fn_sync_instrument_test_map(),
        lis.fn_cprr_monthly_kpi(varchar, text, text),
        lis.fn_cprr_monthly_by_reagent(varchar, text, text),
        lis.fn_cprr_monthly_detail(varchar, text, text, text, text)
      TO lis_app;
  END IF;
END $$;

COMMIT;
