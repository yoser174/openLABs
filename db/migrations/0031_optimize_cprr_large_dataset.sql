-- 0031_optimize_cprr_large_dataset.sql
-- Optimasi performa Laporan CPRR Infinity untuk dataset besar (jutaan baris recap):
--   1. Helper tables terawat otomatis via statement-level trigger:
--      - lis.cprr_multi_period_rot : hanya r_order_tests lintas >1 periode (anti double-billing)
--      - lis.cprr_multi_row_rot    : hanya (periode, r_order_tests) dengan >1 baris per periode
--   2. Partial index ix_inf_recap_periode_rerun untuk tab Audit Rerun
--   3. Optimasi fn_simrs_monthly_orders_by_kd (anti-join hash tanpa OR correlated EXISTS)
--   4. Optimasi in-place v_infinity_recap_reconcile (56 kolom identik)
--   5. Optimasi in-place fn_cprr_monthly_kpi, fn_cprr_monthly_by_group,
--      fn_cprr_monthly_by_reagent, fn_cprr_monthly_detail, fn_cprr_monthly_qc_cal_detail
--   6. Fungsi baru lis.fn_cprr_audit_rows(...) untuk tab Audit dengan pushdown ke partial index
-- Bersifat idempotent dan aman dijalankan ulang.

BEGIN;

-- ============================================================================
-- 1. Partial Index untuk Tab Audit (Rerun > 1)
-- ============================================================================
CREATE INDEX IF NOT EXISTS ix_inf_recap_periode_rerun
  ON lis.infinity_test_recap (periode, jum DESC, ext_sample_id)
  WHERE jum > 1;

-- ============================================================================
-- 2. Helper Tables & Trigger Otomatis untuk Anti Double-Billing & Multi-Row
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.cprr_multi_period_rot (
  r_order_tests        text PRIMARY KEY,
  first_billed_periode varchar(6) NOT NULL
);

CREATE TABLE IF NOT EXISTS lis.cprr_multi_row_rot (
  periode        varchar(6) NOT NULL,
  r_order_tests  text       NOT NULL,
  ot_period_runs bigint     NOT NULL,
  CONSTRAINT pk_cprr_multi_row_rot PRIMARY KEY (periode, r_order_tests)
);

CREATE OR REPLACE FUNCTION lis.fn_cprr_rebuild_helper_tables()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET work_mem = '64MB'
AS $fn$
BEGIN
  TRUNCATE TABLE lis.cprr_multi_period_rot, lis.cprr_multi_row_rot;

  INSERT INTO lis.cprr_multi_period_rot (r_order_tests, first_billed_periode)
  SELECT
    r.r_order_tests,
    MIN(r.periode) FILTER (
      WHERE r.sample_class = 'PATIENT'
        AND COALESCE(r.has_validated, true) = true
    )::varchar(6) AS first_billed_periode
  FROM lis.infinity_test_recap r
  GROUP BY r.r_order_tests
  HAVING COUNT(DISTINCT r.periode) > 1
     AND MIN(r.periode) FILTER (
           WHERE r.sample_class = 'PATIENT'
             AND COALESCE(r.has_validated, true) = true
         ) IS NOT NULL;

  INSERT INTO lis.cprr_multi_row_rot (periode, r_order_tests, ot_period_runs)
  SELECT
    r.periode,
    r.r_order_tests,
    SUM(r.jum)::bigint AS ot_period_runs
  FROM lis.infinity_test_recap r
  GROUP BY r.periode, r.r_order_tests
  HAVING COUNT(*) > 1;
END
$fn$;

CREATE OR REPLACE FUNCTION lis._cprr_refresh_helper_for_keys(
  p_rots          text[],
  p_pair_periodes varchar(6)[],
  p_pair_rots     text[]
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET work_mem = '64MB'
AS $fn$
BEGIN
  IF COALESCE(array_length(p_rots, 1), 0) > 0 THEN
    WITH rot_keys AS MATERIALIZED (
      SELECT DISTINCT k AS r_order_tests
      FROM UNNEST(p_rots) AS k
    ),
    recalc AS MATERIALIZED (
      SELECT
        r.r_order_tests,
        MIN(r.periode) FILTER (
          WHERE r.sample_class = 'PATIENT'
            AND COALESCE(r.has_validated, true) = true
        )::varchar(6) AS first_billed_periode
      FROM lis.infinity_test_recap r
      JOIN rot_keys k ON k.r_order_tests = r.r_order_tests
      GROUP BY r.r_order_tests
      HAVING COUNT(DISTINCT r.periode) > 1
         AND MIN(r.periode) FILTER (
               WHERE r.sample_class = 'PATIENT'
                 AND COALESCE(r.has_validated, true) = true
             ) IS NOT NULL
    ),
    del AS (
      DELETE FROM lis.cprr_multi_period_rot t
      WHERE EXISTS (SELECT 1 FROM rot_keys k WHERE k.r_order_tests = t.r_order_tests)
        AND NOT EXISTS (SELECT 1 FROM recalc rc WHERE rc.r_order_tests = t.r_order_tests)
    )
    INSERT INTO lis.cprr_multi_period_rot (r_order_tests, first_billed_periode)
    SELECT rc.r_order_tests, rc.first_billed_periode
    FROM recalc rc
    ON CONFLICT (r_order_tests) DO UPDATE
      SET first_billed_periode = EXCLUDED.first_billed_periode
      WHERE lis.cprr_multi_period_rot.first_billed_periode IS DISTINCT FROM EXCLUDED.first_billed_periode;
  END IF;

  IF COALESCE(array_length(p_pair_periodes, 1), 0) > 0 THEN
    WITH pair_keys AS MATERIALIZED (
      SELECT DISTINCT p, rot
      FROM UNNEST(p_pair_periodes, p_pair_rots) AS u(p, rot)
    ),
    recalc AS MATERIALIZED (
      SELECT
        r.periode,
        r.r_order_tests,
        SUM(r.jum)::bigint AS ot_period_runs
      FROM lis.infinity_test_recap r
      JOIN pair_keys k
        ON k.p = r.periode
       AND k.rot = r.r_order_tests
      GROUP BY r.periode, r.r_order_tests
      HAVING COUNT(*) > 1
    ),
    del AS (
      DELETE FROM lis.cprr_multi_row_rot t
      WHERE EXISTS (
        SELECT 1 FROM pair_keys k
        WHERE k.p = t.periode AND k.rot = t.r_order_tests
      )
      AND NOT EXISTS (
        SELECT 1 FROM recalc rc
        WHERE rc.periode = t.periode AND rc.r_order_tests = t.r_order_tests
      )
    )
    INSERT INTO lis.cprr_multi_row_rot (periode, r_order_tests, ot_period_runs)
    SELECT rc.periode, rc.r_order_tests, rc.ot_period_runs
    FROM recalc rc
    ON CONFLICT (periode, r_order_tests) DO UPDATE
      SET ot_period_runs = EXCLUDED.ot_period_runs
      WHERE lis.cprr_multi_row_rot.ot_period_runs IS DISTINCT FROM EXCLUDED.ot_period_runs;
  END IF;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_ins()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_rots text[];
  v_ps   varchar(6)[];
  v_prs  text[];
BEGIN
  SELECT
    ARRAY_AGG(r_order_tests),
    ARRAY_AGG(periode),
    ARRAY_AGG(r_order_tests)
  INTO v_rots, v_ps, v_prs
  FROM (SELECT DISTINCT periode, r_order_tests FROM new_rows) d;

  PERFORM lis._cprr_refresh_helper_for_keys(v_rots, v_ps, v_prs);
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_upd()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_rots text[];
  v_ps   varchar(6)[];
  v_prs  text[];
BEGIN
  SELECT
    ARRAY_AGG(r_order_tests),
    ARRAY_AGG(periode),
    ARRAY_AGG(r_order_tests)
  INTO v_rots, v_ps, v_prs
  FROM (
    SELECT periode, r_order_tests FROM old_rows
    UNION
    SELECT periode, r_order_tests FROM new_rows
  ) d;

  PERFORM lis._cprr_refresh_helper_for_keys(v_rots, v_ps, v_prs);
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_del()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_rots text[];
  v_ps   varchar(6)[];
  v_prs  text[];
BEGIN
  SELECT
    ARRAY_AGG(r_order_tests),
    ARRAY_AGG(periode),
    ARRAY_AGG(r_order_tests)
  INTO v_rots, v_ps, v_prs
  FROM (SELECT DISTINCT periode, r_order_tests FROM old_rows) d;

  PERFORM lis._cprr_refresh_helper_for_keys(v_rots, v_ps, v_prs);
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_trunc()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  TRUNCATE TABLE lis.cprr_multi_period_rot, lis.cprr_multi_row_rot;
  RETURN NULL;
END
$fn$;

DROP TRIGGER IF EXISTS trg_inf_recap_cprr_helper_ins ON lis.infinity_test_recap;
DROP TRIGGER IF EXISTS trg_inf_recap_cprr_helper_upd ON lis.infinity_test_recap;
DROP TRIGGER IF EXISTS trg_inf_recap_cprr_helper_del ON lis.infinity_test_recap;
DROP TRIGGER IF EXISTS trg_inf_recap_cprr_helper_trunc ON lis.infinity_test_recap;

CREATE TRIGGER trg_inf_recap_cprr_helper_ins
  AFTER INSERT ON lis.infinity_test_recap
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_inf_recap_cprr_helper_ins();

CREATE TRIGGER trg_inf_recap_cprr_helper_upd
  AFTER UPDATE ON lis.infinity_test_recap
  REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_inf_recap_cprr_helper_upd();

CREATE TRIGGER trg_inf_recap_cprr_helper_del
  AFTER DELETE ON lis.infinity_test_recap
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_inf_recap_cprr_helper_del();

CREATE TRIGGER trg_inf_recap_cprr_helper_trunc
  AFTER TRUNCATE ON lis.infinity_test_recap
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_inf_recap_cprr_helper_trunc();

-- ============================================================================
-- 3. Optimasi fn_simrs_monthly_orders_by_kd (anti-join hash via partial index)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_simrs_monthly_orders_by_kd(p_periode varchar(6))
RETURNS TABLE(kd_tindakan varchar(20), order_cnt bigint)
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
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
    SELECT wt.no_pendaftaran, BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM lis.worklist_tindakan wt
    WHERE wt.tgl_tindakan >= v_start
      AND wt.tgl_tindakan < v_end
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
    UNION ALL
    SELECT wt.no_pendaftaran, BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM lis.worklist_tindakan wt
    JOIN month_headers mh
      ON mh.no_pendaftaran = wt.no_pendaftaran
    WHERE wt.tgl_tindakan IS NULL
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
  ),
  batal_keys AS (
    SELECT DISTINCT v.k AS no_pendaftaran
    FROM lis.order_header oh
    CROSS JOIN LATERAL (VALUES (oh.host_nomor), (oh.nomor)) v(k)
    WHERE COALESCE(oh.flgbatal, 'N') = 'Y'
      AND v.k IS NOT NULL
  ),
  rujuk_pairs AS (
    SELECT DISTINCT v.k AS no_pendaftaran, UPPER(BTRIM(od.test_kode)) AS kd_upper
    FROM lis.order_detail od
    JOIN lis.order_header oh ON oh.id = od.header_id
    CROSS JOIN LATERAL (VALUES (oh.host_nomor), (oh.nomor)) v(k)
    WHERE COALESCE(od.flg_rujuk, 'N') = 'Y'
      AND v.k IS NOT NULL
      AND NULLIF(BTRIM(od.test_kode), '') IS NOT NULL
  ),
  wt_valid AS (
    SELECT wm.kd
    FROM wt_month wm
    LEFT JOIN batal_keys bk
      ON bk.no_pendaftaran = wm.no_pendaftaran
    LEFT JOIN rujuk_pairs rp
      ON rp.no_pendaftaran = wm.no_pendaftaran
     AND rp.kd_upper = UPPER(wm.kd)
    WHERE bk.no_pendaftaran IS NULL
      AND rp.no_pendaftaran IS NULL
  )
  SELECT
    wv.kd AS kd_tindakan,
    COUNT(*)::bigint AS order_cnt
  FROM wt_valid wv
  GROUP BY wv.kd;
END
$fn$;

-- ============================================================================
-- 4. Optimasi In-Place lis.v_infinity_recap_reconcile (56 Kolom Identik)
-- ============================================================================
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
  GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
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
    WHEN r.sample_class <> 'PATIENT' THEN 'NON_PATIENT_QC'
    WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN 'PANEL_INCLUDED'
    WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN 'NON_BILLABLE_CALC'
    WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
      AND r.jum > 0
      AND COALESCE(r.manual_runs, 0) >= r.jum
      AND NOT COALESCE(im.is_manual_kit, false)
      AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      THEN 'MANUAL_NO_INSTRUMENT'
    WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN 'DUPLICATE_PREV_PERIOD'
    WHEN COALESCE(r.has_patient, true) = false
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      AND COALESCE(BTRIM(r.instrument_id), '') <> ''
      AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      THEN 'UNREGISTERED_NO_PATIENT'
    WHEN COALESCE(r.has_validated, true) = false THEN 'UNVALIDATED_NO_RESULT'
    WHEN matched.test_id IS NOT NULL THEN 'MATCHED'
    WHEN active_map_raw.r_tests IS NULL THEN 'UNMAPPED_TEST'
    WHEN NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      OR (
        NOT EXISTS (
          SELECT 1 FROM lis.worklist_header wh2 WHERE wh2.no_pendaftaran = r.ext_sample_id
        )
        AND NOT EXISTS (
          SELECT 1 FROM lis.worklist_tindakan wt WHERE wt.no_pendaftaran = r.ext_sample_id
        )
      ) THEN 'NO_SIMRS_ORDER'
    ELSE 'ORDER_MISMATCH'
  END AS reconcile_status,
  r.refreshed_at,
  r.work_unit,
  COALESCE(NULLIF(BTRIM(r.work_unit), ''), 'Tanpa WorkUnit') AS work_unit_label,
  r.validated_runs,
  r.has_validated,
  r.rerun_flag_runs,
  r.sample_class,
  r.val_date,
  r.flag_codes,
  COALESCE(im.is_calculated, false) AS is_calculated,
  (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) AS is_billable_master,
  COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
  (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) AS already_billed_prev_period,
  CASE
    WHEN r.sample_class <> 'PATIENT' THEN false
    WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
    WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
    WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
    WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
    WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
    WHEN COALESCE(r.has_patient, true) = false
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
    WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
      AND r.jum > 0
      AND COALESCE(r.manual_runs, 0) >= r.jum
      AND NOT COALESCE(im.is_manual_kit, false) THEN false
    ELSE COALESCE(r.has_validated, true)
  END AS is_billable_reportable,
  adj.adjustment_type,
  COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
  adj.reason AS adjustment_reason,
  adj.ticket_ref,
  r.module_id,
  r.dilution_runs,
  r.manual_runs,
  r.reagent_lot,
  r.is_stat,
  COALESCE(im.is_manual_kit, false) AS is_manual_kit,
  COALESCE(im.panel_billing_mode, 'PER_TEST')::varchar(24) AS panel_billing_mode,
  im.panel_group_code,
  r.has_patient,
  r.host_id,
  r.order_origin,
  r.register_user,
  r.rack_info
FROM lis.infinity_test_recap r
LEFT JOIN lis.infinity_test_master im
  ON im.r_tests = r.r_tests
LEFT JOIN lis.cprr_reconcile_adjustment adj
  ON adj.periode = r.periode
 AND adj.r_order_tests = r.r_order_tests
LEFT JOIN lis.cprr_multi_period_rot mp
  ON mp.r_order_tests = r.r_order_tests
LEFT JOIN lis.cprr_multi_row_rot mr
  ON mr.periode = r.periode
 AND mr.r_order_tests = r.r_order_tests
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
LEFT JOIN (
  SELECT DISTINCT ON (itm.r_tests)
    itm.r_tests,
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
  WHERE itm.is_active = true
  ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
) fb_grp
  ON wu_grp.id IS NULL
 AND grp.id IS NULL
 AND fb_grp.r_tests = r.r_tests
LEFT JOIN (
  SELECT DISTINCT m.r_tests
  FROM lis.test_infinity_map m
  JOIN lis.test t
    ON t.id = m.test_id
   AND t.aktif = 'Y'
  WHERE m.status = 'ACTIVE'
) active_rt
  ON active_rt.r_tests = r.r_tests
LEFT JOIN (
  SELECT DISTINCT r_tests
  FROM lis.test_infinity_map
  WHERE status = 'ACTIVE'
) active_map_raw
  ON active_map_raw.r_tests = r.r_tests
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
  WHERE active_rt.r_tests IS NOT NULL
    AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
    AND wt.no_pendaftaran = r.ext_sample_id
) matched ON true;

-- ============================================================================
-- 5. Optimasi In-Place fn_cprr_monthly_kpi
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_kpi(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  periode                    varchar(6),
  period_label               text,
  simrs_total_orders         bigint,
  simrs_mapped_orders        bigint,
  total_reportable_tests     bigint,
  total_runs                 bigint,
  total_reagent_used         numeric,
  total_rerun_count          bigint,
  overall_rerun_pct          numeric,
  matched_tests              bigint,
  unmatched_tests            bigint,
  matched_pct                numeric,
  rerun_threshold_pct        numeric,
  vendor_fault_rerun         bigint,
  chargeable_rerun_count     bigint,
  free_rerun_quota           bigint,
  billable_excess_rerun      bigint,
  total_billable_tests       bigint,
  est_reportable_cost        numeric,
  est_excess_rerun_cost      numeric,
  est_total_billable_cost    numeric,
  qc_cal_runs                bigint,
  qc_cal_overhead_pct        numeric,
  non_billable_excluded_runs bigint,
  period_lock_status         text,
  bar_number                 text,
  qc_runs                    bigint,
  cal_runs                   bigint,
  bottles_loaded             bigint,
  bottles_discarded          bigint,
  qc_overhead_warn_pct       numeric,
  monthly_min_volume         bigint,
  min_volume_shortfall       bigint,
  contract_no                text,
  contract_period            text,
  ppn_mode                   text,
  ppn_pct                    numeric,
  est_ppn_amount             numeric,
  est_grand_total_cost       numeric,
  snapshot_hash              text,
  is_from_snapshot           boolean
)
LANGUAGE sql
STABLE
SET work_mem = '64MB'
AS $fn$
  WITH cfg AS (
    SELECT
      COALESCE(
        (SELECT g.rerun_threshold_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        5.00
      )::numeric(5,2) AS thr_pct,
      COALESCE(
        (SELECT g.qc_overhead_warn_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        15.00
      )::numeric(5,2) AS qc_warn_pct,
      CASE
        WHEN NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL THEN
          COALESCE((SELECT SUM(g.monthly_min_volume) FROM lis.infinity_instrument_group g WHERE g.is_active), 0)::bigint
        ELSE
          COALESCE(
            (SELECT g.monthly_min_volume::bigint FROM lis.infinity_instrument_group g
             WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(p_group_code)) LIMIT 1),
            0::bigint
          )
      END AS min_vol,
      COALESCE(
        (SELECT NULLIF(BTRIM(g.contract_no), '') FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        '-'
      )::text AS contract_no,
      COALESCE(
        (SELECT NULLIF(BTRIM(g.contract_period), '') FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        '-'
      )::text AS contract_period,
      COALESCE(
        (SELECT g.ppn_mode FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        'EXCLUDE_PPN'
      )::text AS ppn_mode,
      COALESCE(
        (SELECT g.ppn_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, ''))) LIMIT 1),
        11.00
      )::numeric(5,2) AS ppn_pct
  ),
  lock_info AS (
    SELECT
      COALESCE(
        (
          SELECT l.status FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode AND l.group_code = COALESCE(NULLIF(BTRIM(UPPER(p_group_code)), ''), '')
          LIMIT 1
        ),
        (
          SELECT l.status FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode AND l.group_code = ''
          LIMIT 1
        ),
        'OPEN'
      ) AS lock_status,
      COALESCE(
        (
          SELECT l.bar_number FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode AND l.group_code = COALESCE(NULLIF(BTRIM(UPPER(p_group_code)), ''), '')
            AND l.status = 'LOCKED'
          LIMIT 1
        ),
        (
          SELECT l.bar_number FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode AND l.group_code = ''
            AND l.status = 'LOCKED'
          LIMIT 1
        ),
        '-'
      ) AS bar_no
  ),
  fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
      g2.id,
      g2.group_code
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2
      ON im2.instrument_id = itm.instrument_id
     AND im2.is_active = true
    JOIN lis.infinity_instrument_group g2
      ON g2.id = im2.group_id
     AND g2.is_active = true
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  active_rt AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    JOIN lis.test t
      ON t.id = m.test_id
     AND t.aktif = 'Y'
    WHERE m.status = 'ACTIVE'
  ),
  grp_rtests AS (
    SELECT DISTINCT itm.r_tests
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im ON im.instrument_id = itm.instrument_id
    JOIN lis.infinity_instrument_group g ON g.id = im.group_id
    WHERE NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NOT NULL
      AND BTRIM(p_group_code) <> '__UNGROUPED__'
      AND itm.is_active = true
      AND UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(p_group_code))
    UNION
    SELECT DISTINCT r.r_tests
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_workunit_master wu
      ON wu.work_unit = r.work_unit AND wu.is_active = true
    LEFT JOIN lis.infinity_instrument_group wu_grp
      ON wu_grp.id = wu.group_id AND wu_grp.is_active = true
    LEFT JOIN lis.infinity_instrument_master inst
      ON inst.instrument_id = r.instrument_id
    LEFT JOIN lis.infinity_instrument_group grp
      ON grp.id = inst.group_id
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL AND grp.id IS NULL AND fb.r_tests = r.r_tests
    WHERE NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NOT NULL
      AND BTRIM(p_group_code) <> '__UNGROUPED__'
      AND r.periode = p_periode
      AND UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(BTRIM(p_group_code))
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
      r.r_order_tests,
      r.r_tests,
      r.ext_sample_id,
      r.jum,
      r.sample_class,
      (mr.r_order_tests IS NOT NULL) AS is_multi_row,
      (
        CASE
          WHEN r.sample_class <> 'PATIENT' THEN false
          WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
          WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
          WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
          WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
          WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
          WHEN COALESCE(r.has_patient, true) = false
            AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
            AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
          WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
            AND r.jum > 0
            AND COALESCE(r.manual_runs, 0) >= r.jum
            AND NOT COALESCE(im.is_manual_kit, false) THEN false
          ELSE COALESCE(r.has_validated, true)
        END
      ) AS is_billable_reportable,
      (
        r.sample_class = 'PATIENT'
        AND COALESCE(im.panel_billing_mode, 'PER_TEST') <> 'PANEL_MEMBER_INCLUDED'
        AND (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false))
        AND NOT (
          COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0
          AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND NOT (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode)
        AND NOT (
          COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND COALESCE(r.has_validated, true) = true
        AND active_rt.r_tests IS NOT NULL
        AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
      ) AS can_match,
      adj.adjustment_type,
      COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
      COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
      CASE
        WHEN COALESCE(im.is_calculated, false) THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj
      ON adj.periode = r.periode
     AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp
      ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr
      ON mr.periode = r.periode
     AND mr.r_order_tests = r.r_order_tests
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
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL
     AND grp.id IS NULL
     AND fb.r_tests = r.r_tests
    LEFT JOIN active_rt
      ON active_rt.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = BTRIM(p_instrument)
        OR COALESCE(
             NULLIF(BTRIM(r.instrument_name), ''),
             NULLIF(BTRIM(inst.instrument_name), ''),
             NULLIF(BTRIM(r.instrument_id), ''),
             'Manual / Tanpa Alat'
           ) ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(BTRIM(p_group_code))
      )
  ),
  ot_single AS (
    SELECT
      f.r_order_tests,
      f.is_billable_reportable AS is_billable_ot,
      (f.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      (f.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      (
        f.is_billable_reportable
        AND f.can_match
        AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt
            ON wt.no_pendaftaran = f.ext_sample_id
           AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = f.r_tests
            AND m.status = 'ACTIVE'
        )
      ) AS is_matched_ot,
      f.jum::bigint AS ot_runs,
      (f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      f.unit_cost,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM inf_filtered f
    WHERE NOT f.is_multi_row
  ),
  ot_multi AS (
    SELECT
      f.r_order_tests,
      BOOL_OR(f.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(f.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      BOOL_OR(f.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      BOOL_OR(
        f.can_match
        AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt
            ON wt.no_pendaftaran = f.ext_sample_id
           AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = f.r_tests
            AND m.status = 'ACTIVE'
        )
      ) AS is_matched_ot,
      SUM(f.jum)::bigint AS ot_runs,
      SUM(f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(f.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(f.adjustment_type) AS adjustment_type,
      MAX(f.exempt_rerun_qty) AS exempt_rerun_qty
    FROM inf_filtered f
    WHERE f.is_multi_row
    GROUP BY f.r_order_tests
  ),
  ot_agg AS (
    SELECT * FROM ot_single
    UNION ALL
    SELECT * FROM ot_multi
  ),
  ot_calc AS (
    SELECT
      o.*,
      CASE WHEN o.is_billable_ot THEN GREATEST(o.ot_runs - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN o.is_billable_ot AND o.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(o.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(o.ot_runs - 1, 0), o.exempt_rerun_qty)
            ELSE GREATEST(o.ot_runs - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM ot_agg o
  ),
  ot_final AS (
    SELECT
      c.*,
      GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
  ),
  inf_agg AS (
    SELECT
      COUNT(*) FILTER (WHERE is_billable_ot)::bigint AS reportable_tests,
      COALESCE(SUM(ot_runs) FILTER (WHERE is_billable_ot), 0)::bigint AS runs,
      COALESCE(SUM(ot_reagent_used) FILTER (WHERE is_billable_ot), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(raw_rerun), 0)::bigint AS raw_rerun_cnt,
      COALESCE(SUM(vendor_fault_rr), 0)::bigint AS vendor_fault_cnt,
      COALESCE(SUM(chargeable_rr), 0)::bigint AS chargeable_rerun_cnt,
      COUNT(*) FILTER (WHERE is_billable_ot AND is_matched_ot)::bigint AS matched_cnt,
      COUNT(*) FILTER (WHERE is_billable_ot AND NOT is_matched_ot)::bigint AS unmatched_cnt,
      COALESCE(SUM(unit_cost) FILTER (WHERE is_billable_ot), 0)::numeric(14,2) AS reportable_cost,
      COALESCE(SUM(chargeable_rr * unit_cost), 0)::numeric(18,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(ot_runs) FILTER (WHERE is_qc_cal_ot AND NOT is_legacy_cal_ot), 0)::bigint AS legacy_qc_runs_cnt,
      COALESCE(SUM(ot_runs) FILTER (WHERE is_qc_cal_ot AND is_legacy_cal_ot), 0)::bigint AS legacy_cal_runs_cnt,
      COALESCE(SUM(ot_runs) FILTER (WHERE NOT is_billable_ot AND NOT is_qc_cal_ot), 0)::bigint AS non_billable_runs_cnt
    FROM ot_final
  ),
  native_qc_agg AS (
    SELECT
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'QC'), 0)::bigint AS native_qc_runs,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'CALIBRATOR'), 0)::bigint AS native_cal_runs
    FROM lis.v_infinity_qc_cal_reconcile q
    WHERE q.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(q.instrument_id, '') = '')
        OR q.instrument_id = BTRIM(p_instrument)
        OR q.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(q.group_code, '') = '')
        OR UPPER(BTRIM(q.group_code)) = UPPER(BTRIM(p_group_code))
      )
  ),
  bottle_agg AS (
    SELECT
      COALESCE(SUM(b.bottles_loaded), 0)::bigint AS bottles_loaded,
      COALESCE(SUM(b.bottles_discarded), 0)::bigint AS bottles_discarded
    FROM lis.v_infinity_reagent_bottle_reconcile b
    WHERE b.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(b.instrument_id, '') = '')
        OR b.instrument_id = BTRIM(p_instrument)
        OR b.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(b.group_code, '') = '')
        OR UPPER(BTRIM(b.group_code)) = UPPER(BTRIM(p_group_code))
      )
  ),
  billed AS (
    SELECT
      ia.*,
      nqc.native_qc_runs,
      nqc.native_cal_runs,
      (ia.legacy_qc_runs_cnt + nqc.native_qc_runs)::bigint AS total_qc_runs,
      (ia.legacy_cal_runs_cnt + nqc.native_cal_runs)::bigint AS total_cal_runs,
      (ia.legacy_qc_runs_cnt + ia.legacy_cal_runs_cnt + nqc.native_qc_runs + nqc.native_cal_runs)::bigint AS total_qc_cal_runs,
      btl.bottles_loaded,
      btl.bottles_discarded,
      cfg.thr_pct,
      cfg.qc_warn_pct,
      cfg.min_vol,
      GREATEST(cfg.min_vol - ia.reportable_tests, 0)::bigint AS min_vol_shortfall,
      cfg.contract_no,
      cfg.contract_period,
      cfg.ppn_mode,
      cfg.ppn_pct,
      FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(ia.chargeable_rerun_cnt - FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr,
      COALESCE(
        ROUND(
          GREATEST(ia.chargeable_rerun_cnt - FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)
          * (ia.weighted_rerun_cost_num / NULLIF(ia.chargeable_rerun_cnt, 0)),
          2
        ),
        0.00
      )::numeric(14,2) AS excess_cost
    FROM inf_agg ia
    CROSS JOIN native_qc_agg nqc
    CROSS JOIN bottle_agg btl
    CROSS JOIN cfg
  ),
  costed AS (
    SELECT
      b.*,
      (b.reportable_cost + b.excess_cost)::numeric(14,2) AS total_dpp_cost
    FROM billed b
  )
  SELECT
    p_periode::varchar(6) AS periode,
    lis.fn_period_label_id(p_periode) AS period_label,
    sa.total_orders AS simrs_total_orders,
    sa.mapped_orders AS simrs_mapped_orders,
    c.reportable_tests AS total_reportable_tests,
    c.runs AS total_runs,
    c.reagent_used AS total_reagent_used,
    c.raw_rerun_cnt AS total_rerun_count,
    COALESCE(ROUND(100.0 * c.chargeable_rerun_cnt / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS overall_rerun_pct,
    c.matched_cnt AS matched_tests,
    c.unmatched_cnt AS unmatched_tests,
    COALESCE(ROUND(100.0 * c.matched_cnt / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct,
    c.thr_pct AS rerun_threshold_pct,
    c.vendor_fault_cnt AS vendor_fault_rerun,
    c.chargeable_rerun_cnt AS chargeable_rerun_count,
    c.free_quota AS free_rerun_quota,
    c.excess_rr AS billable_excess_rerun,
    (c.reportable_tests + c.excess_rr)::bigint AS total_billable_tests,
    c.reportable_cost AS est_reportable_cost,
    c.excess_cost AS est_excess_rerun_cost,
    c.total_dpp_cost AS est_total_billable_cost,
    c.total_qc_cal_runs AS qc_cal_runs,
    COALESCE(ROUND(100.0 * c.total_qc_cal_runs / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS qc_cal_overhead_pct,
    c.non_billable_runs_cnt AS non_billable_excluded_runs,
    li.lock_status AS period_lock_status,
    li.bar_no AS bar_number,
    c.total_qc_runs AS qc_runs,
    c.total_cal_runs AS cal_runs,
    c.bottles_loaded,
    c.bottles_discarded,
    c.qc_warn_pct AS qc_overhead_warn_pct,
    c.min_vol AS monthly_min_volume,
    c.min_vol_shortfall AS min_volume_shortfall,
    c.contract_no,
    c.contract_period,
    c.ppn_mode,
    c.ppn_pct,
    CASE c.ppn_mode
      WHEN 'EXCLUDE_PPN' THEN ROUND(c.total_dpp_cost * c.ppn_pct / 100.0, 2)
      WHEN 'INCLUDE_PPN' THEN ROUND(c.total_dpp_cost - (c.total_dpp_cost / NULLIF(1.0 + c.ppn_pct / 100.0, 0)), 2)
      ELSE 0.00
    END::numeric(14,2) AS est_ppn_amount,
    CASE c.ppn_mode
      WHEN 'EXCLUDE_PPN' THEN (c.total_dpp_cost + ROUND(c.total_dpp_cost * c.ppn_pct / 100.0, 2))
      ELSE c.total_dpp_cost
    END::numeric(14,2) AS est_grand_total_cost,
    NULL::text AS snapshot_hash,
    false AS is_from_snapshot
  FROM simrs_agg sa
  CROSS JOIN costed c
  CROSS JOIN lock_info li;
$fn$;

-- ============================================================================
-- 6. Optimasi In-Place fn_cprr_monthly_by_group
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_group(
  p_periode varchar(6)
)
RETURNS TABLE(
  group_code                 text,
  group_name                 text,
  vendor_name                text,
  rerun_threshold_pct        numeric,
  reportable_tests           bigint,
  total_runs                 bigint,
  reagent_used               numeric,
  total_rerun_count          bigint,
  vendor_fault_rerun         bigint,
  chargeable_rerun           bigint,
  rerun_pct                  numeric,
  free_rerun_quota           bigint,
  billable_excess_rerun      bigint,
  total_billable_tests       bigint,
  est_reportable_cost        numeric,
  est_excess_rerun_cost      numeric,
  est_total_billable_cost    numeric,
  qc_cal_runs                bigint,
  qc_cal_overhead_pct        numeric,
  qc_overhead_warn_pct       numeric,
  non_billable_excluded_runs bigint,
  matched_pct                numeric,
  lock_status                text,
  bar_number                 text,
  qc_runs                    bigint,
  cal_runs                   bigint,
  bottles_loaded             bigint,
  bottles_discarded          bigint,
  monthly_min_volume         integer,
  min_volume_shortfall       bigint,
  qc_overhead_alert          boolean,
  contract_no                text,
  ppn_mode                   text,
  est_ppn_amount             numeric,
  est_grand_total_cost       numeric
)
LANGUAGE sql
STABLE
SET work_mem = '64MB'
AS $fn$
  WITH fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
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
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  active_rt AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    JOIN lis.test t
      ON t.id = m.test_id
     AND t.aktif = 'Y'
    WHERE m.status = 'ACTIVE'
  ),
  base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')), ''), '__UNGROUPED__') AS g_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-')::varchar(120) AS vendor_name,
      COALESCE(g.rerun_threshold_pct, 5.00)::numeric(5,2) AS thr_pct,
      COALESCE(g.qc_overhead_warn_pct, 15.00)::numeric(5,2) AS qc_warn_pct,
      COALESCE(g.sort_order, 9999) AS sort_ord,
      r.r_order_tests,
      r.r_tests,
      r.ext_sample_id,
      r.jum,
      r.sample_class,
      (mr.r_order_tests IS NOT NULL) AS is_multi_row,
      (
        CASE
          WHEN r.sample_class <> 'PATIENT' THEN false
          WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
          WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
          WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
          WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
          WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
          WHEN COALESCE(r.has_patient, true) = false
            AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
            AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
          WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
            AND r.jum > 0
            AND COALESCE(r.manual_runs, 0) >= r.jum
            AND NOT COALESCE(im.is_manual_kit, false) THEN false
          ELSE COALESCE(r.has_validated, true)
        END
      ) AS is_billable_reportable,
      (
        r.sample_class = 'PATIENT'
        AND COALESCE(im.panel_billing_mode, 'PER_TEST') <> 'PANEL_MEMBER_INCLUDED'
        AND (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false))
        AND NOT (
          COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0
          AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND NOT (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode)
        AND NOT (
          COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND COALESCE(r.has_validated, true) = true
        AND active_rt.r_tests IS NOT NULL
        AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
      ) AS can_match,
      adj.adjustment_type,
      COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
      COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
      CASE
        WHEN COALESCE(im.is_calculated, false) THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj
      ON adj.periode = r.periode
     AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp
      ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr
      ON mr.periode = r.periode
     AND mr.r_order_tests = r.r_order_tests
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
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL
     AND grp.id IS NULL
     AND fb.r_tests = r.r_tests
    LEFT JOIN lis.infinity_instrument_group g
      ON UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')))
    LEFT JOIN active_rt
      ON active_rt.r_tests = r.r_tests
    WHERE r.periode = p_periode
  ),
  ot_single AS (
    SELECT
      b.g_code,
      b.group_name,
      b.vendor_name,
      b.thr_pct,
      b.qc_warn_pct,
      b.sort_ord,
      b.r_order_tests,
      b.is_billable_reportable AS is_billable_ot,
      (b.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      (b.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      (
        b.is_billable_reportable
        AND b.can_match
        AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt
            ON wt.no_pendaftaran = b.ext_sample_id
           AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = b.r_tests
            AND m.status = 'ACTIVE'
        )
      ) AS is_matched_ot,
      b.jum::bigint AS ot_runs,
      (b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      b.unit_cost,
      b.adjustment_type,
      b.exempt_rerun_qty
    FROM base b
    WHERE NOT b.is_multi_row
  ),
  ot_multi AS (
    SELECT
      b.g_code,
      MIN(b.group_name) AS group_name,
      MIN(b.vendor_name) AS vendor_name,
      MAX(b.thr_pct)::numeric(5,2) AS thr_pct,
      MAX(b.qc_warn_pct)::numeric(5,2) AS qc_warn_pct,
      MIN(b.sort_ord) AS sort_ord,
      b.r_order_tests,
      BOOL_OR(b.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(b.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      BOOL_OR(b.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      BOOL_OR(
        b.can_match
        AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt
            ON wt.no_pendaftaran = b.ext_sample_id
           AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = b.r_tests
            AND m.status = 'ACTIVE'
        )
      ) AS is_matched_ot,
      SUM(b.jum)::bigint AS ot_runs,
      SUM(b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(b.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(b.adjustment_type) AS adjustment_type,
      MAX(b.exempt_rerun_qty) AS exempt_rerun_qty
    FROM base b
    WHERE b.is_multi_row
    GROUP BY b.g_code, b.r_order_tests
  ),
  ot_grp AS (
    SELECT * FROM ot_single
    UNION ALL
    SELECT * FROM ot_multi
  ),
  ot_calc AS (
    SELECT
      o.*,
      CASE WHEN o.is_billable_ot THEN GREATEST(o.ot_runs - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN o.is_billable_ot AND o.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(o.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(o.ot_runs - 1, 0), o.exempt_rerun_qty)
            ELSE GREATEST(o.ot_runs - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM ot_grp o
  ),
  ot_final AS (
    SELECT
      c.*,
      GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
  ),
  grp_agg AS (
    SELECT
      f.g_code,
      MIN(f.group_name) AS group_name,
      MIN(f.vendor_name) AS vendor_name,
      MAX(f.thr_pct)::numeric(5,2) AS thr_pct,
      MAX(f.qc_warn_pct)::numeric(5,2) AS qc_warn_pct,
      MIN(f.sort_ord) AS sort_ord,
      COUNT(*) FILTER (WHERE f.is_billable_ot)::bigint AS reportable_tests,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_billable_ot), 0)::bigint AS total_runs,
      COALESCE(SUM(f.ot_reagent_used) FILTER (WHERE f.is_billable_ot), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(f.raw_rerun), 0)::bigint AS total_rerun_count,
      COALESCE(SUM(f.vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(f.chargeable_rr), 0)::bigint AS chargeable_rerun,
      COALESCE(SUM(f.unit_cost) FILTER (WHERE f.is_billable_ot), 0)::numeric(14,2) AS reportable_cost,
      COALESCE(SUM(f.chargeable_rr * f.unit_cost), 0)::numeric(18,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND NOT f.is_legacy_cal_ot), 0)::bigint AS legacy_qc_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND f.is_legacy_cal_ot), 0)::bigint AS legacy_cal_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE NOT f.is_billable_ot AND NOT f.is_qc_cal_ot), 0)::bigint AS non_billable_excluded_runs,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_cnt
    FROM ot_final f
    GROUP BY f.g_code
  ),
  native_qc_grp AS (
    SELECT
      COALESCE(NULLIF(BTRIM(q.group_code), ''), '__UNGROUPED__') AS g_code,
      MIN(q.group_name) AS group_name,
      MIN(q.vendor_name) AS vendor_name,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'QC'), 0)::bigint AS native_qc_runs,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'CALIBRATOR'), 0)::bigint AS native_cal_runs
    FROM lis.v_infinity_qc_cal_reconcile q
    WHERE q.periode = p_periode
    GROUP BY COALESCE(NULLIF(BTRIM(q.group_code), ''), '__UNGROUPED__')
  ),
  bottle_grp AS (
    SELECT
      COALESCE(NULLIF(BTRIM(b.group_code), ''), '__UNGROUPED__') AS g_code,
      MIN(b.group_name) AS group_name,
      MIN(b.vendor_name) AS vendor_name,
      COALESCE(SUM(b.bottles_loaded), 0)::bigint AS bottles_loaded,
      COALESCE(SUM(b.bottles_discarded), 0)::bigint AS bottles_discarded
    FROM lis.v_infinity_reagent_bottle_reconcile b
    WHERE b.periode = p_periode
    GROUP BY COALESCE(NULLIF(BTRIM(b.group_code), ''), '__UNGROUPED__')
  ),
  all_g AS (
    SELECT g_code FROM grp_agg
    UNION
    SELECT g_code FROM native_qc_grp
    UNION
    SELECT g_code FROM bottle_grp
  ),
  combined AS (
    SELECT
      ag.g_code,
      COALESCE(ga.group_name, qg.group_name, bg.group_name, g.group_name, 'Belum Dikelompokkan') AS group_name,
      COALESCE(ga.vendor_name, qg.vendor_name, bg.vendor_name, NULLIF(BTRIM(g.vendor_name), ''), '-') AS vendor_name,
      COALESCE(ga.thr_pct, g.rerun_threshold_pct, 5.00)::numeric(5,2) AS thr_pct,
      COALESCE(ga.qc_warn_pct, g.qc_overhead_warn_pct, 15.00)::numeric(5,2) AS qc_warn_pct,
      COALESCE(ga.sort_ord, g.sort_order, 9999) AS sort_ord,
      COALESCE(g.monthly_min_volume, 0)::integer AS monthly_min_volume,
      COALESCE(NULLIF(BTRIM(g.contract_no), ''), '-')::text AS contract_no,
      COALESCE(g.ppn_mode, 'EXCLUDE_PPN')::text AS ppn_mode,
      COALESCE(g.ppn_pct, 11.00)::numeric(5,2) AS ppn_pct,
      COALESCE(ga.reportable_tests, 0)::bigint AS reportable_tests,
      COALESCE(ga.total_runs, 0)::bigint AS total_runs,
      COALESCE(ga.reagent_used, 0.000)::numeric(14,3) AS reagent_used,
      COALESCE(ga.total_rerun_count, 0)::bigint AS total_rerun_count,
      COALESCE(ga.vendor_fault_rerun, 0)::bigint AS vendor_fault_rerun,
      COALESCE(ga.chargeable_rerun, 0)::bigint AS chargeable_rerun,
      COALESCE(ga.reportable_cost, 0.00)::numeric(14,2) AS reportable_cost,
      COALESCE(ga.weighted_rerun_cost_num, 0)::numeric(18,4) AS weighted_rerun_cost_num,
      (COALESCE(ga.legacy_qc_runs, 0) + COALESCE(qg.native_qc_runs, 0))::bigint AS qc_runs,
      (COALESCE(ga.legacy_cal_runs, 0) + COALESCE(qg.native_cal_runs, 0))::bigint AS cal_runs,
      (
        COALESCE(ga.legacy_qc_runs, 0)
        + COALESCE(ga.legacy_cal_runs, 0)
        + COALESCE(qg.native_qc_runs, 0)
        + COALESCE(qg.native_cal_runs, 0)
      )::bigint AS qc_cal_runs,
      COALESCE(ga.non_billable_excluded_runs, 0)::bigint AS non_billable_excluded_runs,
      COALESCE(ga.matched_cnt, 0)::bigint AS matched_cnt,
      COALESCE(bg.bottles_loaded, 0)::bigint AS bottles_loaded,
      COALESCE(bg.bottles_discarded, 0)::bigint AS bottles_discarded
    FROM all_g ag
    LEFT JOIN grp_agg ga ON ga.g_code = ag.g_code
    LEFT JOIN native_qc_grp qg ON qg.g_code = ag.g_code
    LEFT JOIN bottle_grp bg ON bg.g_code = ag.g_code
    LEFT JOIN lis.infinity_instrument_group g
      ON UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(ag.g_code))
  ),
  billed AS (
    SELECT
      c.*,
      FLOOR(c.reportable_tests * c.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(c.chargeable_rerun - FLOOR(c.reportable_tests * c.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr,
      COALESCE(
        ROUND(
          GREATEST(c.chargeable_rerun - FLOOR(c.reportable_tests * c.thr_pct / 100.0)::bigint, 0)
          * (c.weighted_rerun_cost_num / NULLIF(c.chargeable_rerun, 0)),
          2
        ),
        0.00
      )::numeric(14,2) AS excess_cost,
      COALESCE(ROUND(100.0 * c.qc_cal_runs / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS qc_overhead_pct
    FROM combined c
  ),
  costed AS (
    SELECT
      b.*,
      (b.reportable_cost + b.excess_cost)::numeric(14,2) AS dpp_cost
    FROM billed b
  )
  SELECT
    c.g_code AS group_code,
    c.group_name,
    c.vendor_name,
    c.thr_pct AS rerun_threshold_pct,
    c.reportable_tests,
    c.total_runs,
    c.reagent_used,
    c.total_rerun_count,
    c.vendor_fault_rerun,
    c.chargeable_rerun,
    COALESCE(ROUND(100.0 * c.chargeable_rerun / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    c.free_quota AS free_rerun_quota,
    c.excess_rr AS billable_excess_rerun,
    (c.reportable_tests + c.excess_rr)::bigint AS total_billable_tests,
    c.reportable_cost AS est_reportable_cost,
    c.excess_cost AS est_excess_rerun_cost,
    c.dpp_cost AS est_total_billable_cost,
    c.qc_cal_runs,
    c.qc_overhead_pct AS qc_cal_overhead_pct,
    c.qc_warn_pct AS qc_overhead_warn_pct,
    c.non_billable_excluded_runs,
    COALESCE(ROUND(100.0 * c.matched_cnt / NULLIF(c.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct,
    COALESCE(lk.status, lk_all.status, 'OPEN')::text AS lock_status,
    COALESCE(
      CASE WHEN lk.status = 'LOCKED' THEN lk.bar_number END,
      CASE WHEN lk_all.status = 'LOCKED' THEN lk_all.bar_number END,
      '-'
    )::text AS bar_number,
    c.qc_runs,
    c.cal_runs,
    c.bottles_loaded,
    c.bottles_discarded,
    c.monthly_min_volume,
    GREATEST(c.monthly_min_volume::bigint - c.reportable_tests, 0)::bigint AS min_volume_shortfall,
    (c.qc_warn_pct > 0 AND c.qc_overhead_pct > c.qc_warn_pct) AS qc_overhead_alert,
    c.contract_no,
    c.ppn_mode,
    CASE c.ppn_mode
      WHEN 'EXCLUDE_PPN' THEN ROUND(c.dpp_cost * c.ppn_pct / 100.0, 2)
      WHEN 'INCLUDE_PPN' THEN ROUND(c.dpp_cost - (c.dpp_cost / NULLIF(1.0 + c.ppn_pct / 100.0, 0)), 2)
      ELSE 0.00
    END::numeric(14,2) AS est_ppn_amount,
    CASE c.ppn_mode
      WHEN 'EXCLUDE_PPN' THEN (c.dpp_cost + ROUND(c.dpp_cost * c.ppn_pct / 100.0, 2))
      ELSE c.dpp_cost
    END::numeric(14,2) AS est_grand_total_cost
  FROM costed c
  LEFT JOIN lis.cprr_period_lock lk
    ON lk.periode = p_periode
   AND lk.group_code = UPPER(BTRIM(c.g_code))
  LEFT JOIN lis.cprr_period_lock lk_all
    ON lk_all.periode = p_periode
   AND lk_all.group_code = ''
  ORDER BY c.sort_ord ASC, c.total_runs DESC, c.group_name ASC;
$fn$;

-- ============================================================================
-- 7. Optimasi In-Place fn_cprr_monthly_by_reagent
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_reagent(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  reagent_code          text,
  reagent_name          text,
  test_variety_cnt      integer,
  simrs_order_cnt       bigint,
  simrs_matched_orders  bigint,
  reportable_tests      bigint,
  matched_tests         bigint,
  unmatched_tests       bigint,
  total_runs            bigint,
  reagent_used          numeric,
  rerun_count           bigint,
  rerun_pct             numeric,
  matched_pct           numeric,
  vendor_fault_rerun    bigint,
  chargeable_rerun      bigint,
  free_rerun_quota      bigint,
  billable_excess_rerun bigint,
  total_billable_tests  bigint,
  unit_cost             numeric,
  est_billable_cost     numeric,
  qc_cal_runs           bigint,
  qc_runs               bigint,
  cal_runs              bigint,
  bottles_loaded        bigint,
  bottles_discarded     bigint
)
LANGUAGE sql
STABLE
SET work_mem = '64MB'
AS $fn$
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, '')))
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
      g2.group_code
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2
      ON im2.instrument_id = itm.instrument_id
     AND im2.is_active = true
    JOIN lis.infinity_instrument_group g2
      ON g2.id = im2.group_id
     AND g2.is_active = true
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  active_rt AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    JOIN lis.test t
      ON t.id = m.test_id
     AND t.aktif = 'Y'
    WHERE m.status = 'ACTIVE'
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  recap_enriched AS (
    SELECT
      r.r_tests,
      r.r_order_tests,
      r.ext_sample_id,
      r.jum,
      r.sample_class,
      (mr.r_order_tests IS NOT NULL) AS is_multi_row,
      (
        CASE
          WHEN r.sample_class <> 'PATIENT' THEN false
          WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
          WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
          WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
          WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
          WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
          WHEN COALESCE(r.has_patient, true) = false
            AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
            AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
          WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
            AND r.jum > 0
            AND COALESCE(r.manual_runs, 0) >= r.jum
            AND NOT COALESCE(im.is_manual_kit, false) THEN false
          ELSE COALESCE(r.has_validated, true)
        END
      ) AS is_billable_reportable,
      (
        r.sample_class = 'PATIENT'
        AND COALESCE(im.panel_billing_mode, 'PER_TEST') <> 'PANEL_MEMBER_INCLUDED'
        AND (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false))
        AND NOT (
          COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0
          AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND NOT (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode)
        AND NOT (
          COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
        )
        AND COALESCE(r.has_validated, true) = true
        AND active_rt.r_tests IS NOT NULL
        AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
      ) AS can_match,
      adj.adjustment_type,
      COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
      COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''),
        r.r_tests
      ) AS r_name,
      CASE
        WHEN COALESCE(im.is_calculated, false) THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj
      ON adj.periode = r.periode
     AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp
      ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr
      ON mr.periode = r.periode
     AND mr.r_order_tests = r.r_order_tests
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
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL
     AND grp.id IS NULL
     AND fb.r_tests = r.r_tests
    LEFT JOIN active_rt
      ON active_rt.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = BTRIM(p_instrument)
        OR COALESCE(
             NULLIF(BTRIM(r.instrument_name), ''),
             NULLIF(BTRIM(inst.instrument_name), ''),
             NULLIF(BTRIM(r.instrument_id), ''),
             'Manual / Tanpa Alat'
           ) ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(BTRIM(p_group_code))
      )
  ),
  recap_matched AS (
    SELECT
      re.*,
      m.kd_tindakan,
      (m.kd_tindakan IS NOT NULL) AS is_matched_row
    FROM recap_enriched re
    LEFT JOIN LATERAL (
      SELECT t.kode::varchar(20) AS kd_tindakan
      FROM lis.test_infinity_map tm
      JOIN lis.test t
        ON t.id = tm.test_id
       AND t.aktif = 'Y'
      JOIN lis.worklist_tindakan wt
        ON wt.no_pendaftaran = re.ext_sample_id
       AND wt.kd_tindakan = t.kode
      WHERE re.is_billable_reportable
        AND re.can_match
        AND tm.r_tests = re.r_tests
        AND tm.status = 'ACTIVE'
      ORDER BY tm.is_primary DESC, t.kode ASC, t.id ASC
      LIMIT 1
    ) m ON true
  ),
  ot_single AS (
    SELECT
      rm.r_code,
      rm.r_name,
      rm.r_tests,
      rm.r_order_tests,
      rm.ext_sample_id,
      rm.kd_tindakan,
      rm.is_billable_reportable AS is_billable_ot,
      (rm.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      (rm.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      rm.is_matched_row AS is_matched_ot,
      rm.jum::bigint AS ot_runs,
      (rm.jum * rm.r_per_test)::numeric(14,3) AS ot_reagent_used,
      rm.unit_cost,
      rm.adjustment_type,
      rm.exempt_rerun_qty
    FROM recap_matched rm
    WHERE NOT rm.is_multi_row
  ),
  ot_multi AS (
    SELECT
      rm.r_code,
      rm.r_name,
      rm.r_tests,
      rm.r_order_tests,
      MIN(rm.ext_sample_id) AS ext_sample_id,
      MIN(rm.kd_tindakan)::varchar(20) AS kd_tindakan,
      BOOL_OR(rm.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(rm.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      BOOL_OR(rm.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      BOOL_OR(rm.is_matched_row) AS is_matched_ot,
      SUM(rm.jum)::bigint AS ot_runs,
      SUM(rm.jum * rm.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(rm.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(rm.adjustment_type) AS adjustment_type,
      MAX(rm.exempt_rerun_qty) AS exempt_rerun_qty
    FROM recap_matched rm
    WHERE rm.is_multi_row
    GROUP BY rm.r_code, rm.r_name, rm.r_tests, rm.r_order_tests
  ),
  ot_reag AS (
    SELECT * FROM ot_single
    UNION ALL
    SELECT * FROM ot_multi
  ),
  ot_calc AS (
    SELECT
      o.*,
      CASE WHEN o.is_billable_ot THEN GREATEST(o.ot_runs - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN o.is_billable_ot AND o.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(o.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(o.ot_runs - 1, 0), o.exempt_rerun_qty)
            ELSE GREATEST(o.ot_runs - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM ot_reag o
  ),
  ot_final AS (
    SELECT
      c.*,
      GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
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
      f.r_code,
      f.r_name,
      COUNT(DISTINCT f.r_tests)::integer AS test_variety_cnt,
      COUNT(DISTINCT (f.ext_sample_id || '|' || f.kd_tindakan))
        FILTER (WHERE f.is_billable_ot AND f.is_matched_ot AND f.ext_sample_id IS NOT NULL)::bigint AS simrs_matched_orders,
      COUNT(*) FILTER (WHERE f.is_billable_ot)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND NOT f.is_matched_ot)::bigint AS unmatched_tests,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_billable_ot), 0)::bigint AS total_runs,
      COALESCE(SUM(f.ot_reagent_used) FILTER (WHERE f.is_billable_ot), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(f.raw_rerun), 0)::bigint AS rerun_count,
      COALESCE(SUM(f.vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(f.chargeable_rr), 0)::bigint AS chargeable_rerun,
      COALESCE(MAX(f.unit_cost), 0.00)::numeric(14,2) AS avg_unit_cost,
      COALESCE(SUM(f.unit_cost) FILTER (WHERE f.is_billable_ot), 0.00)::numeric(14,2) AS sum_rep_cost,
      COALESCE(SUM(f.chargeable_rr * f.unit_cost), 0)::numeric(18,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND NOT f.is_legacy_cal_ot), 0)::bigint AS legacy_qc_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND f.is_legacy_cal_ot), 0)::bigint AS legacy_cal_runs
    FROM ot_final f
    GROUP BY f.r_code, f.r_name
  ),
  qc_by_reagent AS (
    SELECT
      q.reagent_code AS r_code,
      q.reagent_name AS r_name,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'QC'), 0)::bigint AS native_qc_runs,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'CALIBRATOR'), 0)::bigint AS native_cal_runs
    FROM lis.v_infinity_qc_cal_reconcile q
    WHERE q.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(q.instrument_id, '') = '')
        OR q.instrument_id = BTRIM(p_instrument)
        OR q.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(q.group_code, '') = '')
        OR UPPER(BTRIM(q.group_code)) = UPPER(BTRIM(p_group_code))
      )
    GROUP BY q.reagent_code, q.reagent_name
  ),
  bottle_by_reagent AS (
    SELECT
      b.reagent_code AS r_code,
      b.reagent_name AS r_name,
      COALESCE(SUM(b.bottles_loaded), 0)::bigint AS bottles_loaded,
      COALESCE(SUM(b.bottles_discarded), 0)::bigint AS bottles_discarded
    FROM lis.v_infinity_reagent_bottle_reconcile b
    WHERE b.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(b.instrument_id, '') = '')
        OR b.instrument_id = BTRIM(p_instrument)
        OR b.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(b.group_code, '') = '')
        OR UPPER(BTRIM(b.group_code)) = UPPER(BTRIM(p_group_code))
      )
    GROUP BY b.reagent_code, b.reagent_name
  ),
  billed AS (
    SELECT
      ib.*,
      FLOOR(ib.reportable_tests * cfg.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(ib.chargeable_rerun - FLOOR(ib.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM inf_by_reagent ib
    CROSS JOIN cfg
  )
  SELECT
    b.r_code AS reagent_code,
    b.r_name AS reagent_name,
    b.test_variety_cnt,
    COALESCE(sr.simrs_orders, 0)::bigint AS simrs_order_cnt,
    b.simrs_matched_orders,
    b.reportable_tests,
    b.matched_tests,
    b.unmatched_tests,
    b.total_runs,
    b.reagent_used,
    b.rerun_count,
    COALESCE(ROUND(100.0 * b.chargeable_rerun / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    COALESCE(ROUND(100.0 * b.matched_tests / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct,
    b.vendor_fault_rerun,
    b.chargeable_rerun,
    b.free_quota AS free_rerun_quota,
    b.excess_rr AS billable_excess_rerun,
    (b.reportable_tests + b.excess_rr)::bigint AS total_billable_tests,
    b.avg_unit_cost AS unit_cost,
    (
      b.sum_rep_cost
      + COALESCE(ROUND(b.excess_rr * (b.weighted_rerun_cost_num / NULLIF(b.chargeable_rerun, 0)), 2), 0.00)
    )::numeric(14,2) AS est_billable_cost,
    (b.legacy_qc_runs + b.legacy_cal_runs + COALESCE(qr.native_qc_runs, 0) + COALESCE(qr.native_cal_runs, 0))::bigint AS qc_cal_runs,
    (b.legacy_qc_runs + COALESCE(qr.native_qc_runs, 0))::bigint AS qc_runs,
    (b.legacy_cal_runs + COALESCE(qr.native_cal_runs, 0))::bigint AS cal_runs,
    COALESCE(br.bottles_loaded, 0)::bigint AS bottles_loaded,
    COALESCE(br.bottles_discarded, 0)::bigint AS bottles_discarded
  FROM billed b
  LEFT JOIN simrs_by_reagent sr
    ON sr.r_code = b.r_code
   AND sr.r_name = b.r_name
  LEFT JOIN qc_by_reagent qr
    ON qr.r_code = b.r_code
   AND qr.r_name = b.r_name
  LEFT JOIN bottle_by_reagent br
    ON br.r_code = b.r_code
   AND br.r_name = b.r_name
  ORDER BY b.total_runs DESC, b.r_name ASC;
$fn$;

-- ============================================================================
-- 8. Optimasi In-Place fn_cprr_monthly_detail
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_detail(
  p_periode    varchar(6),
  p_reagent    text DEFAULT '',
  p_status     text DEFAULT '',
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  reagent_code          text,
  reagent_name          text,
  r_tests               text,
  test_name             text,
  external_code         text,
  kd_tindakan           varchar(20),
  nm_tindakan           text,
  reconcile_status      text,
  simrs_order_cnt       bigint,
  reportable_tests      bigint,
  matched_tests         bigint,
  unmatched_tests       bigint,
  total_runs            bigint,
  reagent_used          numeric,
  rerun_count           bigint,
  rerun_pct             numeric,
  simrs_gap             bigint,
  vendor_fault_rerun    bigint,
  chargeable_rerun      bigint,
  billable_excess_rerun bigint,
  total_billable_tests  bigint,
  is_calculated         boolean,
  unit_cost             numeric,
  est_billable_cost     numeric
)
LANGUAGE sql
STABLE
SET work_mem = '64MB'
AS $fn$
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(COALESCE(p_group_code, '')))
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
      g2.group_code
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2
      ON im2.instrument_id = itm.instrument_id
     AND im2.is_active = true
    JOIN lis.infinity_instrument_group g2
      ON g2.id = im2.group_id
     AND g2.is_active = true
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  active_rt AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    JOIN lis.test t
      ON t.id = m.test_id
     AND t.aktif = 'Y'
    WHERE m.status = 'ACTIVE'
  ),
  active_map_raw AS (
    SELECT DISTINCT r_tests
    FROM lis.test_infinity_map
    WHERE status = 'ACTIVE'
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''),
        r.r_tests
      ) AS r_name,
      r.r_tests,
      COALESCE(NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''), r.r_tests) AS t_name,
      COALESCE(NULLIF(BTRIM(COALESCE(im.external_code, r.external_code)), ''), '-') AS ext_code,
      r.ext_sample_id,
      r.r_order_tests,
      r.jum,
      r.sample_class,
      r.has_validated,
      (mr.r_order_tests IS NOT NULL) AS is_multi_row,
      (active_rt.r_tests IS NOT NULL) AS has_active_rt,
      (active_map_raw.r_tests IS NOT NULL) AS has_active_map_raw,
      CASE
        WHEN r.sample_class <> 'PATIENT' THEN 'NON_PATIENT_QC'
        WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN 'PANEL_INCLUDED'
        WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN 'NON_BILLABLE_CALC'
        WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0
          AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'MANUAL_NO_INSTRUMENT'
        WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN 'DUPLICATE_PREV_PERIOD'
        WHEN COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'UNREGISTERED_NO_PATIENT'
        WHEN COALESCE(r.has_validated, true) = false THEN 'UNVALIDATED_NO_RESULT'
        ELSE NULL
      END AS early_status,
      (
        CASE
          WHEN r.sample_class <> 'PATIENT' THEN false
          WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
          WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
          WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
          WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
          WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
          WHEN COALESCE(r.has_patient, true) = false
            AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
            AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
          WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
            AND r.jum > 0
            AND COALESCE(r.manual_runs, 0) >= r.jum
            AND NOT COALESCE(im.is_manual_kit, false) THEN false
          ELSE COALESCE(r.has_validated, true)
        END
      ) AS is_billable_reportable,
      COALESCE(im.is_calculated, false) AS is_calculated,
      COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
      CASE
        WHEN COALESCE(im.is_calculated, false) THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test,
      adj.adjustment_type,
      COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj
      ON adj.periode = r.periode
     AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp
      ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr
      ON mr.periode = r.periode
     AND mr.r_order_tests = r.r_order_tests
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
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL
     AND grp.id IS NULL
     AND fb.r_tests = r.r_tests
    LEFT JOIN active_rt
      ON active_rt.r_tests = r.r_tests
    LEFT JOIN active_map_raw
      ON active_map_raw.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = BTRIM(p_instrument)
        OR COALESCE(
             NULLIF(BTRIM(r.instrument_name), ''),
             NULLIF(BTRIM(inst.instrument_name), ''),
             NULLIF(BTRIM(r.instrument_id), ''),
             'Manual / Tanpa Alat'
           ) ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(BTRIM(p_group_code))
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_reagent, '')), '') IS NULL
        OR COALESCE(
             NULLIF(BTRIM(im.reagent_name), ''),
             NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''),
             r.r_tests
           ) ILIKE ('%' || BTRIM(p_reagent) || '%')
        OR COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') ILIKE ('%' || BTRIM(p_reagent) || '%')
      )
  ),
  resolved AS (
    SELECT
      b.r_code,
      b.r_name,
      b.r_tests,
      b.t_name,
      b.ext_code,
      m.kd_tindakan,
      COALESCE(m.nm_tindakan, '-') AS nm_tindakan,
      COALESCE(
        b.early_status,
        CASE
          WHEN m.kd_tindakan IS NOT NULL THEN 'MATCHED'
          WHEN NOT b.has_active_map_raw THEN 'UNMAPPED_TEST'
          WHEN NULLIF(BTRIM(b.ext_sample_id), '') IS NULL
            OR (
              NOT EXISTS (
                SELECT 1 FROM lis.worklist_header wh WHERE wh.no_pendaftaran = b.ext_sample_id
              )
              AND NOT EXISTS (
                SELECT 1 FROM lis.worklist_tindakan wt WHERE wt.no_pendaftaran = b.ext_sample_id
              )
            ) THEN 'NO_SIMRS_ORDER'
          ELSE 'ORDER_MISMATCH'
        END
      ) AS reconcile_status,
      b.is_calculated,
      b.unit_cost,
      b.r_order_tests,
      b.is_billable_reportable,
      b.jum,
      b.r_per_test,
      b.adjustment_type,
      b.exempt_rerun_qty,
      b.is_multi_row
    FROM base b
    LEFT JOIN LATERAL (
      SELECT
        t.kode::varchar(20) AS kd_tindakan,
        t.nama::text AS nm_tindakan
      FROM lis.test_infinity_map tm
      JOIN lis.test t
        ON t.id = tm.test_id
       AND t.aktif = 'Y'
      JOIN lis.worklist_tindakan wt
        ON wt.no_pendaftaran = b.ext_sample_id
       AND wt.kd_tindakan = t.kode
      WHERE b.has_active_rt
        AND NULLIF(BTRIM(b.ext_sample_id), '') IS NOT NULL
        AND tm.r_tests = b.r_tests
        AND tm.status = 'ACTIVE'
      ORDER BY tm.is_primary DESC, t.kode ASC, t.id ASC
      LIMIT 1
    ) m ON true
  ),
  filtered AS (
    SELECT *
    FROM resolved res
    WHERE NULLIF(BTRIM(COALESCE(p_status, '')), '') IS NULL
       OR res.reconcile_status = BTRIM(p_status)
  ),
  ot_single AS (
    SELECT
      f.r_code,
      f.r_name,
      f.r_tests,
      f.t_name,
      f.ext_code,
      f.kd_tindakan,
      f.nm_tindakan,
      f.reconcile_status,
      f.is_calculated,
      f.unit_cost,
      f.r_order_tests,
      f.is_billable_reportable AS is_billable_ot,
      (f.reconcile_status = 'MATCHED') AS is_matched_ot,
      f.jum::bigint AS ot_runs,
      (f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM filtered f
    WHERE NOT f.is_multi_row
  ),
  ot_multi AS (
    SELECT
      f.r_code,
      f.r_name,
      f.r_tests,
      f.t_name,
      f.ext_code,
      f.kd_tindakan,
      f.nm_tindakan,
      f.reconcile_status,
      BOOL_OR(f.is_calculated) AS is_calculated,
      MAX(f.unit_cost)::numeric(14,2) AS unit_cost,
      f.r_order_tests,
      BOOL_OR(f.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(f.reconcile_status = 'MATCHED') AS is_matched_ot,
      SUM(f.jum)::bigint AS ot_runs,
      SUM(f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(f.adjustment_type) AS adjustment_type,
      MAX(f.exempt_rerun_qty) AS exempt_rerun_qty
    FROM filtered f
    WHERE f.is_multi_row
    GROUP BY
      f.r_code, f.r_name, f.r_tests, f.t_name, f.ext_code,
      f.kd_tindakan, f.nm_tindakan, f.reconcile_status, f.r_order_tests
  ),
  ot_det AS (
    SELECT * FROM ot_single
    UNION ALL
    SELECT * FROM ot_multi
  ),
  ot_calc AS (
    SELECT
      o.*,
      CASE WHEN o.is_billable_ot THEN GREATEST(o.ot_runs - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN o.is_billable_ot AND o.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(o.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(o.ot_runs - 1, 0), o.exempt_rerun_qty)
            ELSE GREATEST(o.ot_runs - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM ot_det o
  ),
  ot_final AS (
    SELECT
      c.*,
      GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
  ),
  agg AS (
    SELECT
      f.r_code,
      f.r_name,
      f.r_tests,
      f.t_name,
      f.ext_code,
      f.kd_tindakan,
      f.nm_tindakan,
      f.reconcile_status,
      BOOL_OR(f.is_calculated) AS is_calculated,
      MAX(f.unit_cost)::numeric(14,2) AS unit_cost,
      COUNT(*) FILTER (WHERE f.is_billable_ot)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND NOT f.is_matched_ot)::bigint AS unmatched_tests,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_billable_ot), 0)::bigint AS total_runs,
      COALESCE(SUM(f.ot_reagent_used) FILTER (WHERE f.is_billable_ot), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(f.raw_rerun), 0)::bigint AS rerun_count,
      COALESCE(SUM(f.vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(f.chargeable_rr), 0)::bigint AS chargeable_rerun
    FROM ot_final f
    GROUP BY
      f.r_code, f.r_name, f.r_tests, f.t_name, f.ext_code,
      f.kd_tindakan, f.nm_tindakan, f.reconcile_status
  ),
  billed AS (
    SELECT
      a.*,
      GREATEST(a.chargeable_rerun - FLOOR(a.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM agg a
    CROSS JOIN cfg
  )
  SELECT
    b.r_code AS reagent_code,
    b.r_name AS reagent_name,
    b.r_tests,
    b.t_name AS test_name,
    b.ext_code AS external_code,
    b.kd_tindakan,
    b.nm_tindakan,
    b.reconcile_status,
    COALESCE(sk.order_cnt, 0)::bigint AS simrs_order_cnt,
    b.reportable_tests,
    b.matched_tests,
    b.unmatched_tests,
    b.total_runs,
    b.reagent_used,
    b.rerun_count,
    COALESCE(ROUND(100.0 * b.chargeable_rerun / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    (b.reportable_tests - COALESCE(sk.order_cnt, 0))::bigint AS simrs_gap,
    b.vendor_fault_rerun,
    b.chargeable_rerun,
    b.excess_rr AS billable_excess_rerun,
    (b.reportable_tests + b.excess_rr)::bigint AS total_billable_tests,
    b.is_calculated,
    b.unit_cost,
    ROUND((b.reportable_tests + b.excess_rr) * b.unit_cost, 2)::numeric(14,2) AS est_billable_cost
  FROM billed b
  LEFT JOIN simrs_kd sk
    ON UPPER(BTRIM(sk.kd_tindakan)) = UPPER(BTRIM(b.kd_tindakan))
  ORDER BY b.r_name ASC, b.total_runs DESC, b.r_tests ASC, b.kd_tindakan ASC NULLS LAST;
$fn$;

-- ============================================================================
-- 9. Optimasi In-Place fn_cprr_monthly_qc_cal_detail (pat_agg langsung ke recap)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_qc_cal_detail(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  group_name          text,
  vendor_name         text,
  instrument_id       text,
  instrument_name     text,
  module_id           text,
  r_tests             text,
  test_name           text,
  reagent_code        text,
  reagent_name        text,
  qc_runs             bigint,
  cal_runs            bigint,
  total_qc_cal_runs   bigint,
  manual_runs         bigint,
  alarm_runs          bigint,
  control_names       text,
  bottles_loaded      bigint,
  bottles_discarded   bigint,
  distinct_lots       bigint,
  lot_numbers         text,
  tests_per_bottle    integer,
  patient_runs        bigint,
  est_bottle_capacity bigint,
  reagent_yield_pct   numeric
)
LANGUAGE sql
STABLE
SET work_mem = '64MB'
AS $fn$
  WITH fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
      g2.group_code
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2
      ON im2.instrument_id = itm.instrument_id
     AND im2.is_active = true
    JOIN lis.infinity_instrument_group g2
      ON g2.id = im2.group_id
     AND g2.is_active = true
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  qc_agg AS (
    SELECT
      COALESCE(q.instrument_id, '') AS instrument_id,
      COALESCE(q.module_id, '') AS module_id,
      q.r_tests,
      MIN(q.group_name) AS group_name,
      MIN(q.vendor_name) AS vendor_name,
      MIN(q.instrument_name) AS instrument_name,
      MIN(q.test_name) AS test_name,
      MIN(q.reagent_code) AS reagent_code,
      MIN(q.reagent_name) AS reagent_name,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'QC'), 0)::bigint AS qc_runs,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'CALIBRATOR'), 0)::bigint AS cal_runs,
      COALESCE(SUM(q.run_count), 0)::bigint AS total_qc_cal_runs,
      COALESCE(SUM(q.manual_runs), 0)::bigint AS manual_runs,
      COALESCE(SUM(q.alarm_runs), 0)::bigint AS alarm_runs,
      COALESCE(
        NULLIF(STRING_AGG(DISTINCT NULLIF(BTRIM(q.control_name), ''), ', ' ORDER BY NULLIF(BTRIM(q.control_name), '')), ''),
        '-'
      ) AS control_names
    FROM lis.v_infinity_qc_cal_reconcile q
    WHERE q.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(q.instrument_id, '') = '')
        OR q.instrument_id = BTRIM(p_instrument)
        OR q.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(q.group_code, '') = '')
        OR UPPER(BTRIM(q.group_code)) = UPPER(BTRIM(p_group_code))
      )
    GROUP BY COALESCE(q.instrument_id, ''), COALESCE(q.module_id, ''), q.r_tests
  ),
  btl_agg AS (
    SELECT
      COALESCE(b.instrument_id, '') AS instrument_id,
      COALESCE(b.module_id, '') AS module_id,
      b.r_tests,
      MIN(b.group_name) AS group_name,
      MIN(b.vendor_name) AS vendor_name,
      MIN(b.instrument_name) AS instrument_name,
      MIN(b.test_name) AS test_name,
      MIN(b.reagent_code) AS reagent_code,
      MIN(b.reagent_name) AS reagent_name,
      COALESCE(SUM(b.bottles_loaded), 0)::bigint AS bottles_loaded,
      COALESCE(SUM(b.bottles_discarded), 0)::bigint AS bottles_discarded,
      COALESCE(MAX(b.distinct_lots), 0)::bigint AS distinct_lots,
      COALESCE(
        NULLIF(STRING_AGG(DISTINCT NULLIF(BTRIM(b.lot_numbers), ''), ', ' ORDER BY NULLIF(BTRIM(b.lot_numbers), '')), ''),
        '-'
      ) AS lot_numbers
    FROM lis.v_infinity_reagent_bottle_reconcile b
    WHERE b.periode = p_periode
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(b.instrument_id, '') = '')
        OR b.instrument_id = BTRIM(p_instrument)
        OR b.instrument_name ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(b.group_code, '') = '')
        OR UPPER(BTRIM(b.group_code)) = UPPER(BTRIM(p_group_code))
      )
    GROUP BY COALESCE(b.instrument_id, ''), COALESCE(b.module_id, ''), b.r_tests
  ),
  pat_agg AS (
    SELECT
      COALESCE(r.instrument_id, '') AS instrument_id,
      COALESCE(r.module_id, '') AS module_id,
      r.r_tests,
      COALESCE(SUM(r.jum), 0)::bigint AS patient_runs
    FROM lis.infinity_test_recap r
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
    LEFT JOIN fb_grp_map fb
      ON wu_grp.id IS NULL
     AND grp.id IS NULL
     AND fb.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND r.sample_class = 'PATIENT'
      AND (
        NULLIF(BTRIM(COALESCE(p_instrument, '')), '') IS NULL
        OR (BTRIM(p_instrument) = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = BTRIM(p_instrument)
        OR COALESCE(
             NULLIF(BTRIM(r.instrument_name), ''),
             NULLIF(BTRIM(inst.instrument_name), ''),
             NULLIF(BTRIM(r.instrument_id), ''),
             'Manual / Tanpa Alat'
           ) ILIKE ('%' || BTRIM(p_instrument) || '%')
      )
      AND (
        NULLIF(BTRIM(COALESCE(p_group_code, '')), '') IS NULL
        OR (BTRIM(p_group_code) = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(BTRIM(p_group_code))
      )
    GROUP BY COALESCE(r.instrument_id, ''), COALESCE(r.module_id, ''), r.r_tests
  ),
  merged AS (
    SELECT
      COALESCE(q.group_name, b.group_name, 'Belum Dikelompokkan')::text AS group_name,
      COALESCE(q.vendor_name, b.vendor_name, '-')::text AS vendor_name,
      COALESCE(q.instrument_id, b.instrument_id, '') AS raw_inst_id,
      COALESCE(q.instrument_name, b.instrument_name, '-')::text AS instrument_name,
      COALESCE(q.module_id, b.module_id, '') AS raw_mod_id,
      COALESCE(q.r_tests, b.r_tests)::text AS r_tests,
      COALESCE(q.test_name, b.test_name, COALESCE(q.r_tests, b.r_tests))::text AS test_name,
      COALESCE(q.reagent_code, b.reagent_code, '-')::text AS reagent_code,
      COALESCE(q.reagent_name, b.reagent_name, '-')::text AS reagent_name,
      COALESCE(q.qc_runs, 0)::bigint AS qc_runs,
      COALESCE(q.cal_runs, 0)::bigint AS cal_runs,
      COALESCE(q.total_qc_cal_runs, 0)::bigint AS total_qc_cal_runs,
      COALESCE(q.manual_runs, 0)::bigint AS manual_runs,
      COALESCE(q.alarm_runs, 0)::bigint AS alarm_runs,
      COALESCE(q.control_names, '-')::text AS control_names,
      COALESCE(b.bottles_loaded, 0)::bigint AS bottles_loaded,
      COALESCE(b.bottles_discarded, 0)::bigint AS bottles_discarded,
      COALESCE(b.distinct_lots, 0)::bigint AS distinct_lots,
      COALESCE(b.lot_numbers, '-')::text AS lot_numbers,
      COALESCE(im.tests_per_bottle, 0)::integer AS tests_per_bottle,
      COALESCE(p.patient_runs, 0)::bigint AS patient_runs
    FROM qc_agg q
    FULL OUTER JOIN btl_agg b
      ON b.instrument_id = q.instrument_id
     AND b.module_id = q.module_id
     AND b.r_tests = q.r_tests
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = COALESCE(q.r_tests, b.r_tests)
    LEFT JOIN pat_agg p
      ON p.instrument_id = COALESCE(q.instrument_id, b.instrument_id, '')
     AND p.module_id = COALESCE(q.module_id, b.module_id, '')
     AND p.r_tests = COALESCE(q.r_tests, b.r_tests)
  )
  SELECT
    m.group_name,
    m.vendor_name,
    COALESCE(NULLIF(m.raw_inst_id, ''), '-')::text AS instrument_id,
    m.instrument_name,
    COALESCE(NULLIF(m.raw_mod_id, ''), '-')::text AS module_id,
    m.r_tests,
    m.test_name,
    m.reagent_code,
    m.reagent_name,
    m.qc_runs,
    m.cal_runs,
    m.total_qc_cal_runs,
    m.manual_runs,
    m.alarm_runs,
    m.control_names,
    m.bottles_loaded,
    m.bottles_discarded,
    m.distinct_lots,
    m.lot_numbers,
    m.tests_per_bottle,
    m.patient_runs,
    (m.bottles_discarded * m.tests_per_bottle)::bigint AS est_bottle_capacity,
    COALESCE(
      ROUND(100.0 * (m.patient_runs + m.total_qc_cal_runs) / NULLIF(m.bottles_discarded * m.tests_per_bottle, 0), 2),
      0.00
    )::numeric(6,2) AS reagent_yield_pct
  FROM merged m
  ORDER BY
    m.total_qc_cal_runs DESC,
    m.bottles_loaded DESC,
    m.reagent_name ASC,
    m.r_tests ASC;
$fn$;

-- ============================================================================
-- 10. Fungsi Baru lis.fn_cprr_audit_rows(...) untuk Tab Audit Cepat
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_audit_rows(
  p_periode    varchar(6),
  p_scope      text DEFAULT 'ALL',
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT '',
  p_limit      integer DEFAULT 1000
)
RETURNS TABLE(
  reconcile_status  text,
  group_code        varchar(30),
  group_name        varchar(100),
  vendor_name       varchar(120),
  instrument_id     text,
  instrument_name   text,
  module_id         text,
  ext_sample_id     text,
  r_order_tests     text,
  r_tests           text,
  test_name         text,
  sample_class      varchar(20),
  has_validated     boolean,
  flag_codes        text,
  dilution_runs     integer,
  reagent_lot       text,
  jum               integer,
  rerun_count       bigint,
  order_origin      varchar(40),
  register_user     varchar(80),
  rack_info         varchar(60),
  adjustment_type   varchar(30),
  adjustment_reason text,
  ticket_ref        varchar(80)
)
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
DECLARE
  v_scope text := UPPER(BTRIM(COALESCE(p_scope, 'ALL')));
  v_inst  text := BTRIM(COALESCE(p_instrument, ''));
  v_grp   text := BTRIM(COALESCE(p_group_code, ''));
  v_lim   integer := GREATEST(COALESCE(p_limit, 1000), 1);
BEGIN
  IF v_scope = 'UNREGISTERED_NO_PATIENT' THEN
    RETURN QUERY
    WITH fb_grp_map AS (
      SELECT DISTINCT ON (itm.r_tests)
        itm.r_tests, g2.group_code, g2.group_name, g2.vendor_name
      FROM lis.infinity_instrument_test_map itm
      JOIN lis.infinity_instrument_master im2 ON im2.instrument_id = itm.instrument_id AND im2.is_active = true
      JOIN lis.infinity_instrument_group g2 ON g2.id = im2.group_id AND g2.is_active = true
      WHERE itm.is_active = true
      ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
    )
    SELECT
      'UNREGISTERED_NO_PATIENT'::text AS reconcile_status,
      COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')::varchar(30) AS group_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-')::varchar(120) AS vendor_name,
      r.instrument_id,
      COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') AS instrument_name,
      r.module_id,
      r.ext_sample_id,
      r.r_order_tests,
      r.r_tests,
      COALESCE(im.test_name, r.test_name) AS test_name,
      r.sample_class,
      r.has_validated,
      r.flag_codes,
      r.dilution_runs,
      r.reagent_lot,
      r.jum,
      GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
      r.order_origin,
      r.register_user,
      r.rack_info,
      adj.adjustment_type,
      adj.reason AS adjustment_reason,
      adj.ticket_ref
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj ON adj.periode = r.periode AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr ON mr.periode = r.periode AND mr.r_order_tests = r.r_order_tests
    LEFT JOIN lis.infinity_workunit_master wu ON wu.work_unit = r.work_unit AND wu.is_active = true
    LEFT JOIN lis.infinity_instrument_group wu_grp ON wu_grp.id = wu.group_id AND wu_grp.is_active = true
    LEFT JOIN lis.infinity_instrument_master inst ON inst.instrument_id = r.instrument_id
    LEFT JOIN lis.infinity_instrument_group grp ON grp.id = inst.group_id
    LEFT JOIN fb_grp_map fb ON wu_grp.id IS NULL AND grp.id IS NULL AND fb.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND r.has_patient = false
      AND COALESCE(r.ext_sample_id, '') = ''
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      AND COALESCE(r.instrument_id, '') <> ''
      AND COALESCE(BTRIM(r.instrument_id), '') <> ''
      AND r.sample_class = 'PATIENT'
      AND COALESCE(im.panel_billing_mode, 'PER_TEST') <> 'PANEL_MEMBER_INCLUDED'
      AND (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false))
      AND NOT (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode)
      AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      AND (v_inst = '' OR (v_inst <> '__MANUAL__' AND (r.instrument_id = v_inst OR COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') ILIKE ('%' || v_inst || '%'))))
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(v_grp)
      )
    ORDER BY (adj.adjustment_type IS NOT NULL) DESC, GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0) DESC, r.jum DESC, r.ext_sample_id ASC
    LIMIT v_lim;
    RETURN;
  END IF;

  IF v_scope = 'UNVALIDATED_INST' THEN
    RETURN QUERY
    WITH fb_grp_map AS (
      SELECT DISTINCT ON (itm.r_tests)
        itm.r_tests, g2.group_code, g2.group_name, g2.vendor_name
      FROM lis.infinity_instrument_test_map itm
      JOIN lis.infinity_instrument_master im2 ON im2.instrument_id = itm.instrument_id AND im2.is_active = true
      JOIN lis.infinity_instrument_group g2 ON g2.id = im2.group_id AND g2.is_active = true
      WHERE itm.is_active = true
      ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
    )
    SELECT
      'UNVALIDATED_NO_RESULT'::text AS reconcile_status,
      COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')::varchar(30) AS group_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-')::varchar(120) AS vendor_name,
      r.instrument_id,
      COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') AS instrument_name,
      r.module_id,
      r.ext_sample_id,
      r.r_order_tests,
      r.r_tests,
      COALESCE(im.test_name, r.test_name) AS test_name,
      r.sample_class,
      r.has_validated,
      r.flag_codes,
      r.dilution_runs,
      r.reagent_lot,
      r.jum,
      GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
      r.order_origin,
      r.register_user,
      r.rack_info,
      adj.adjustment_type,
      adj.reason AS adjustment_reason,
      adj.ticket_ref
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj ON adj.periode = r.periode AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr ON mr.periode = r.periode AND mr.r_order_tests = r.r_order_tests
    LEFT JOIN lis.infinity_workunit_master wu ON wu.work_unit = r.work_unit AND wu.is_active = true
    LEFT JOIN lis.infinity_instrument_group wu_grp ON wu_grp.id = wu.group_id AND wu_grp.is_active = true
    LEFT JOIN lis.infinity_instrument_master inst ON inst.instrument_id = r.instrument_id
    LEFT JOIN lis.infinity_instrument_group grp ON grp.id = inst.group_id
    LEFT JOIN fb_grp_map fb ON wu_grp.id IS NULL AND grp.id IS NULL AND fb.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND COALESCE(r.has_validated, true) = false
      AND COALESCE(r.instrument_id, '') <> ''
      AND COALESCE(BTRIM(r.instrument_id), '') <> ''
      AND r.sample_class = 'PATIENT'
      AND COALESCE(im.panel_billing_mode, 'PER_TEST') <> 'PANEL_MEMBER_INCLUDED'
      AND (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false))
      AND NOT (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode)
      AND NOT (
        COALESCE(r.has_patient, true) = false
        AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
        AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      )
      AND (v_inst = '' OR (v_inst <> '__MANUAL__' AND (r.instrument_id = v_inst OR COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') ILIKE ('%' || v_inst || '%'))))
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(v_grp)
      )
    ORDER BY (adj.adjustment_type IS NOT NULL) DESC, GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0) DESC, r.jum DESC, r.ext_sample_id ASC
    LIMIT v_lim;
    RETURN;
  END IF;

  IF v_scope = 'RERUN_ONLY' THEN
    RETURN QUERY
    WITH fb_grp_map AS (
      SELECT DISTINCT ON (itm.r_tests)
        itm.r_tests, g2.group_code, g2.group_name, g2.vendor_name
      FROM lis.infinity_instrument_test_map itm
      JOIN lis.infinity_instrument_master im2 ON im2.instrument_id = itm.instrument_id AND im2.is_active = true
      JOIN lis.infinity_instrument_group g2 ON g2.id = im2.group_id AND g2.is_active = true
      WHERE itm.is_active = true
      ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
    ),
    active_rt AS (
      SELECT DISTINCT m.r_tests
      FROM lis.test_infinity_map m
      JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
      WHERE m.status = 'ACTIVE'
    ),
    active_map_raw AS (
      SELECT DISTINCT r_tests FROM lis.test_infinity_map WHERE status = 'ACTIVE'
    ),
    rerun_candidates AS (
      SELECT r.*
      FROM lis.infinity_test_recap r
      WHERE r.periode = p_periode
        AND r.jum > 1
      UNION
      SELECT r.*
      FROM lis.infinity_test_recap r
      JOIN lis.cprr_multi_row_rot mr
        ON mr.periode = r.periode
       AND mr.r_order_tests = r.r_order_tests
      WHERE r.periode = p_periode
        AND GREATEST(mr.ot_period_runs - 1, 0) > 0
    )
    SELECT
      CASE
        WHEN r.sample_class <> 'PATIENT' THEN 'NON_PATIENT_QC'
        WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN 'PANEL_INCLUDED'
        WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN 'NON_BILLABLE_CALC'
        WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0 AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'MANUAL_NO_INSTRUMENT'
        WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN 'DUPLICATE_PREV_PERIOD'
        WHEN COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'UNREGISTERED_NO_PATIENT'
        WHEN COALESCE(r.has_validated, true) = false THEN 'UNVALIDATED_NO_RESULT'
        WHEN active_rt.r_tests IS NOT NULL AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = r.ext_sample_id AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = r.r_tests AND m.status = 'ACTIVE'
        ) THEN 'MATCHED'
        WHEN active_map_raw.r_tests IS NULL THEN 'UNMAPPED_TEST'
        WHEN NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          OR (
            NOT EXISTS (SELECT 1 FROM lis.worklist_header wh WHERE wh.no_pendaftaran = r.ext_sample_id)
            AND NOT EXISTS (SELECT 1 FROM lis.worklist_tindakan wt WHERE wt.no_pendaftaran = r.ext_sample_id)
          ) THEN 'NO_SIMRS_ORDER'
        ELSE 'ORDER_MISMATCH'
      END AS reconcile_status,
      COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')::varchar(30) AS group_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-')::varchar(120) AS vendor_name,
      r.instrument_id,
      COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') AS instrument_name,
      r.module_id,
      r.ext_sample_id,
      r.r_order_tests,
      r.r_tests,
      COALESCE(im.test_name, r.test_name) AS test_name,
      r.sample_class,
      r.has_validated,
      r.flag_codes,
      r.dilution_runs,
      r.reagent_lot,
      r.jum,
      GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
      r.order_origin,
      r.register_user,
      r.rack_info,
      adj.adjustment_type,
      adj.reason AS adjustment_reason,
      adj.ticket_ref
    FROM rerun_candidates r
    LEFT JOIN lis.infinity_test_master im ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj ON adj.periode = r.periode AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr ON mr.periode = r.periode AND mr.r_order_tests = r.r_order_tests
    LEFT JOIN lis.infinity_workunit_master wu ON wu.work_unit = r.work_unit AND wu.is_active = true
    LEFT JOIN lis.infinity_instrument_group wu_grp ON wu_grp.id = wu.group_id AND wu_grp.is_active = true
    LEFT JOIN lis.infinity_instrument_master inst ON inst.instrument_id = r.instrument_id
    LEFT JOIN lis.infinity_instrument_group grp ON grp.id = inst.group_id
    LEFT JOIN fb_grp_map fb ON wu_grp.id IS NULL AND grp.id IS NULL AND fb.r_tests = r.r_tests
    LEFT JOIN active_rt ON active_rt.r_tests = r.r_tests
    LEFT JOIN active_map_raw ON active_map_raw.r_tests = r.r_tests
    WHERE (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = v_inst
        OR COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(v_grp)
      )
    ORDER BY (adj.adjustment_type IS NOT NULL) DESC, GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0) DESC, r.jum DESC, r.ext_sample_id ASC
    LIMIT v_lim;
    RETURN;
  END IF;

  -- Scopes: ALL, UNMATCHED_BILLABLE, NON_BILLABLE
  RETURN QUERY
  WITH fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests, g2.group_code, g2.group_name, g2.vendor_name
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2 ON im2.instrument_id = itm.instrument_id AND im2.is_active = true
    JOIN lis.infinity_instrument_group g2 ON g2.id = im2.group_id AND g2.is_active = true
    WHERE itm.is_active = true
    ORDER BY itm.r_tests, g2.sort_order ASC, im2.instrument_id ASC
  ),
  active_rt AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
    WHERE m.status = 'ACTIVE'
  ),
  active_map_raw AS (
    SELECT DISTINCT r_tests FROM lis.test_infinity_map WHERE status = 'ACTIVE'
  ),
  pre AS (
    SELECT
      COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '')::varchar(30) AS group_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-')::varchar(120) AS vendor_name,
      r.instrument_id,
      COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') AS instrument_name,
      r.module_id,
      r.ext_sample_id,
      r.r_order_tests,
      r.r_tests,
      COALESCE(im.test_name, r.test_name) AS test_name,
      r.sample_class,
      r.has_validated,
      r.flag_codes,
      r.dilution_runs,
      r.reagent_lot,
      r.jum,
      GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
      r.order_origin,
      r.register_user,
      r.rack_info,
      adj.adjustment_type,
      adj.reason AS adjustment_reason,
      adj.ticket_ref,
      (active_rt.r_tests IS NOT NULL) AS has_active_rt,
      (active_map_raw.r_tests IS NOT NULL) AS has_active_map_raw,
      (
        CASE
          WHEN r.sample_class <> 'PATIENT' THEN false
          WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN false
          WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN false
          WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN false
          WHEN adj.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
          WHEN adj.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
          WHEN COALESCE(r.has_patient, true) = false
            AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
            AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
          WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
            AND r.jum > 0
            AND COALESCE(r.manual_runs, 0) >= r.jum
            AND NOT COALESCE(im.is_manual_kit, false) THEN false
          ELSE COALESCE(r.has_validated, true)
        END
      ) AS is_billable_reportable,
      CASE
        WHEN r.sample_class <> 'PATIENT' THEN 'NON_PATIENT_QC'
        WHEN COALESCE(im.panel_billing_mode, 'PER_TEST') = 'PANEL_MEMBER_INCLUDED' THEN 'PANEL_INCLUDED'
        WHEN NOT (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) THEN 'NON_BILLABLE_CALC'
        WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
          AND r.jum > 0 AND COALESCE(r.manual_runs, 0) >= r.jum
          AND NOT COALESCE(im.is_manual_kit, false)
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'MANUAL_NO_INSTRUMENT'
        WHEN (mp.first_billed_periode IS NOT NULL AND mp.first_billed_periode < r.periode) THEN 'DUPLICATE_PREV_PERIOD'
        WHEN COALESCE(r.has_patient, true) = false
          AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
          AND COALESCE(BTRIM(r.instrument_id), '') <> ''
          AND COALESCE(adj.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
          THEN 'UNREGISTERED_NO_PATIENT'
        WHEN COALESCE(r.has_validated, true) = false THEN 'UNVALIDATED_NO_RESULT'
        WHEN active_map_raw.r_tests IS NULL THEN 'UNMAPPED_TEST'
        WHEN NULLIF(BTRIM(r.ext_sample_id), '') IS NULL THEN 'NO_SIMRS_ORDER'
        ELSE NULL
      END AS early_status
    FROM lis.infinity_test_recap r
    LEFT JOIN lis.infinity_test_master im ON im.r_tests = r.r_tests
    LEFT JOIN lis.cprr_reconcile_adjustment adj ON adj.periode = r.periode AND adj.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_period_rot mp ON mp.r_order_tests = r.r_order_tests
    LEFT JOIN lis.cprr_multi_row_rot mr ON mr.periode = r.periode AND mr.r_order_tests = r.r_order_tests
    LEFT JOIN lis.infinity_workunit_master wu ON wu.work_unit = r.work_unit AND wu.is_active = true
    LEFT JOIN lis.infinity_instrument_group wu_grp ON wu_grp.id = wu.group_id AND wu_grp.is_active = true
    LEFT JOIN lis.infinity_instrument_master inst ON inst.instrument_id = r.instrument_id
    LEFT JOIN lis.infinity_instrument_group grp ON grp.id = inst.group_id
    LEFT JOIN fb_grp_map fb ON wu_grp.id IS NULL AND grp.id IS NULL AND fb.r_tests = r.r_tests
    LEFT JOIN active_rt ON active_rt.r_tests = r.r_tests
    LEFT JOIN active_map_raw ON active_map_raw.r_tests = r.r_tests
    WHERE r.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(r.instrument_id, '') = '')
        OR r.instrument_id = v_inst
        OR COALESCE(NULLIF(BTRIM(r.instrument_name), ''), NULLIF(BTRIM(inst.instrument_name), ''), NULLIF(BTRIM(r.instrument_id), ''), 'Manual / Tanpa Alat') ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') = '')
        OR UPPER(BTRIM(COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, ''))) = UPPER(v_grp)
      )
  )
  SELECT
    COALESCE(
      p.early_status,
      CASE
        WHEN p.has_active_rt AND EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = p.ext_sample_id AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = p.r_tests AND m.status = 'ACTIVE'
        ) THEN 'MATCHED'
        WHEN NOT p.has_active_map_raw THEN 'UNMAPPED_TEST'
        WHEN NOT EXISTS (SELECT 1 FROM lis.worklist_header wh WHERE wh.no_pendaftaran = p.ext_sample_id)
          AND NOT EXISTS (SELECT 1 FROM lis.worklist_tindakan wt WHERE wt.no_pendaftaran = p.ext_sample_id)
          THEN 'NO_SIMRS_ORDER'
        ELSE 'ORDER_MISMATCH'
      END
    ) AS reconcile_status,
    p.group_code,
    p.group_name,
    p.vendor_name,
    p.instrument_id,
    p.instrument_name,
    p.module_id,
    p.ext_sample_id,
    p.r_order_tests,
    p.r_tests,
    p.test_name,
    p.sample_class,
    p.has_validated,
    p.flag_codes,
    p.dilution_runs,
    p.reagent_lot,
    p.jum,
    p.rerun_count,
    p.order_origin,
    p.register_user,
    p.rack_info,
    p.adjustment_type,
    p.adjustment_reason,
    p.ticket_ref
  FROM pre p
  WHERE CASE
    WHEN v_scope = 'UNMATCHED_BILLABLE' THEN
      p.is_billable_reportable = true
      AND (
        p.early_status IS NOT NULL
        OR NOT p.has_active_rt
        OR NOT EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = p.ext_sample_id AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = p.r_tests AND m.status = 'ACTIVE'
        )
      )
    WHEN v_scope = 'NON_BILLABLE' THEN
      p.is_billable_reportable = false
    ELSE
      -- ALL: (reconcile_status <> 'MATCHED' OR rerun_count > 0 OR adjustment_type IS NOT NULL)
      (
        p.early_status IS NOT NULL
        OR p.rerun_count > 0
        OR p.adjustment_type IS NOT NULL
        OR NOT p.has_active_rt
        OR NOT EXISTS (
          SELECT 1
          FROM lis.test_infinity_map m
          JOIN lis.test t ON t.id = m.test_id AND t.aktif = 'Y'
          JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = p.ext_sample_id AND wt.kd_tindakan = t.kode
          WHERE m.r_tests = p.r_tests AND m.status = 'ACTIVE'
        )
      )
  END
  ORDER BY (p.adjustment_type IS NOT NULL) DESC, p.rerun_count DESC, p.jum DESC, p.ext_sample_id ASC
  LIMIT v_lim;
END
$fn$;

-- ============================================================================
-- 11. Backfill Helper Tables & Ownership / Grants
-- ============================================================================
SELECT lis.fn_cprr_rebuild_helper_tables();

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.cprr_multi_period_rot OWNER TO lis_owner;
    ALTER TABLE lis.cprr_multi_row_rot OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_rebuild_helper_tables() OWNER TO lis_owner;
    ALTER FUNCTION lis._cprr_refresh_helper_for_keys(text[], varchar[], text[]) OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_ins() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_upd() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_del() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_audit_rows(varchar, text, text, text, integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE lis.cprr_multi_period_rot, lis.cprr_multi_row_rot
      TO lis_app;
    GRANT SELECT
      ON TABLE lis.v_infinity_recap_reconcile
      TO lis_app;
    GRANT EXECUTE ON FUNCTION
      lis.fn_cprr_rebuild_helper_tables(),
      lis.fn_simrs_monthly_orders_by_kd(varchar),
      lis.fn_cprr_monthly_kpi(varchar, text, text),
      lis.fn_cprr_monthly_by_group(varchar),
      lis.fn_cprr_monthly_by_reagent(varchar, text, text),
      lis.fn_cprr_monthly_detail(varchar, text, text, text, text),
      lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text),
      lis.fn_cprr_audit_rows(varchar, text, text, text, integer)
    TO lis_app;
  END IF;
END $$;

COMMIT;

ANALYZE lis.infinity_test_recap;
ANALYZE lis.cprr_multi_period_rot;
ANALYZE lis.cprr_multi_row_rot;
