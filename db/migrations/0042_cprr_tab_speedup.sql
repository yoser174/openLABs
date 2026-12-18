
-- ============================================================================
-- 0042: percepat tab Ringkasan per Reagen dan Perbandingan SIMRS vs Infinity
--       dengan tabel pra-agregat incremental per (periode, group, instrument,
--       reagen) dan per (periode, group, instrument, dimensi detail).
--       Periode yang punya baris multi-row tetap memakai jalur fact lama
--       (fallback helper) agar semantik ot_multi tidak berubah.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

CREATE TABLE IF NOT EXISTS lis.cprr_period_reagent_fact (
  periode varchar(6) NOT NULL,
  group_code text NOT NULL,
  instrument_id text NOT NULL,
  instrument_name text NOT NULL,
  r_code text NOT NULL,
  r_name text NOT NULL,
  r_tests text NOT NULL,
  unit_cost numeric(14,2) NOT NULL DEFAULT 0.00,
  row_count bigint NOT NULL DEFAULT 0,
  simrs_matched_orders bigint NOT NULL DEFAULT 0,
  reportable_tests bigint NOT NULL DEFAULT 0,
  matched_tests bigint NOT NULL DEFAULT 0,
  unmatched_tests bigint NOT NULL DEFAULT 0,
  total_runs bigint NOT NULL DEFAULT 0,
  reagent_used numeric(18,3) NOT NULL DEFAULT 0.000,
  rerun_count bigint NOT NULL DEFAULT 0,
  vendor_fault_rerun bigint NOT NULL DEFAULT 0,
  chargeable_rerun bigint NOT NULL DEFAULT 0,
  sum_rep_cost numeric(20,2) NOT NULL DEFAULT 0.00,
  weighted_rerun_cost_num numeric(24,4) NOT NULL DEFAULT 0.0000,
  legacy_qc_runs bigint NOT NULL DEFAULT 0,
  legacy_cal_runs bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests)
);

CREATE TABLE IF NOT EXISTS lis.cprr_period_detail_fact (
  periode varchar(6) NOT NULL,
  group_code text NOT NULL,
  instrument_id text NOT NULL,
  instrument_name text NOT NULL,
  r_code text NOT NULL,
  r_name text NOT NULL,
  r_tests text NOT NULL,
  test_name text NOT NULL,
  external_key text NOT NULL,
  kd_key varchar(20) NOT NULL,
  nm_key text NOT NULL,
  reconcile_status text NOT NULL,
  unit_cost numeric(14,2) NOT NULL DEFAULT 0.00,
  row_count bigint NOT NULL DEFAULT 0,
  calc_true_count bigint NOT NULL DEFAULT 0,
  reportable_tests bigint NOT NULL DEFAULT 0,
  matched_tests bigint NOT NULL DEFAULT 0,
  unmatched_tests bigint NOT NULL DEFAULT 0,
  total_runs bigint NOT NULL DEFAULT 0,
  reagent_used numeric(18,3) NOT NULL DEFAULT 0.000,
  rerun_count bigint NOT NULL DEFAULT 0,
  vendor_fault_rerun bigint NOT NULL DEFAULT 0,
  chargeable_rerun bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
               test_name, external_key, kd_key, nm_key, reconcile_status)
);

-- Index parsial untuk fallback multi-row dibuat CONCURRENTLY di bagian akhir
-- file, di luar transaksi.

CREATE OR REPLACE FUNCTION lis.fn_cprr_agg_reagent_delta(
  p_periode varchar(6), p_keys text[], p_sign integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET work_mem TO '64MB'
AS $fn$
BEGIN
  WITH base AS (
    SELECT
      COALESCE(f.group_code, chr(1)) AS g_code,
      COALESCE(f.instrument_id, '') AS inst_id,
      COALESCE(f.instrument_name, '') AS inst_name,
      f.r_code,
      f.r_name,
      f.r_tests,
      f.jum,
      f.is_billable_reportable,
      f.is_qc_cal,
      f.is_legacy_cal,
      (f.reconcile_status = 'MATCHED') AS is_matched,
      f.unit_cost,
      f.reagent_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty,
      f.ext_sample_id,
      f.kd_tindakan
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND NOT f.is_multi_row
      AND (p_keys IS NULL OR f.r_order_tests = ANY (p_keys))
  ),
  calc AS (
    SELECT
      b.*,
      CASE WHEN b.is_billable_reportable THEN GREATEST(b.jum - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN b.is_billable_reportable
         AND b.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(b.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(b.jum - 1, 0), b.exempt_rerun_qty)
            ELSE GREATEST(b.jum - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM base b
  ),
  fin AS (
    SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM calc c
  ),
  agg AS (
    SELECT
      g_code, inst_id, inst_name, r_code, r_name, r_tests,
      MAX(unit_cost)::numeric(14,2) AS unit_cost,
      COUNT(*)::bigint AS row_count,
      COUNT(DISTINCT (ext_sample_id || '|' || kd_tindakan))
        FILTER (WHERE is_billable_reportable AND is_matched AND ext_sample_id IS NOT NULL)::bigint AS simrs_matched_orders,
      COUNT(*) FILTER (WHERE is_billable_reportable)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE is_billable_reportable AND is_matched)::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE is_billable_reportable AND NOT is_matched)::bigint AS unmatched_tests,
      COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)::bigint AS total_runs,
      COALESCE(SUM(jum * reagent_per_test) FILTER (WHERE is_billable_reportable), 0)::numeric(18,3) AS reagent_used,
      COALESCE(SUM(raw_rerun), 0)::bigint AS rerun_count,
      COALESCE(SUM(vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(chargeable_rr), 0)::bigint AS chargeable_rerun,
      COALESCE(SUM(unit_cost) FILTER (WHERE is_billable_reportable), 0)::numeric(20,2) AS sum_rep_cost,
      COALESCE(SUM(chargeable_rr * unit_cost), 0)::numeric(24,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(jum) FILTER (WHERE is_qc_cal AND NOT is_legacy_cal), 0)::bigint AS legacy_qc_runs,
      COALESCE(SUM(jum) FILTER (WHERE is_qc_cal AND is_legacy_cal), 0)::bigint AS legacy_cal_runs
    FROM fin
    GROUP BY g_code, inst_id, inst_name, r_code, r_name, r_tests
  )
  INSERT INTO lis.cprr_period_reagent_fact (
    periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
    unit_cost, row_count, simrs_matched_orders, reportable_tests, matched_tests,
    unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
    chargeable_rerun, sum_rep_cost, weighted_rerun_cost_num, legacy_qc_runs, legacy_cal_runs
  )
  SELECT
    p_periode, g_code, inst_id, inst_name, r_code, r_name, r_tests,
    unit_cost, row_count, simrs_matched_orders, reportable_tests, matched_tests,
    unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
    chargeable_rerun, sum_rep_cost, weighted_rerun_cost_num, legacy_qc_runs, legacy_cal_runs
  FROM agg
  ON CONFLICT (periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests)
  DO UPDATE SET
    unit_cost = CASE WHEN p_sign > 0 THEN EXCLUDED.unit_cost ELSE cprr_period_reagent_fact.unit_cost END,
    row_count = cprr_period_reagent_fact.row_count + p_sign * EXCLUDED.row_count,
    simrs_matched_orders = cprr_period_reagent_fact.simrs_matched_orders + p_sign * EXCLUDED.simrs_matched_orders,
    reportable_tests = cprr_period_reagent_fact.reportable_tests + p_sign * EXCLUDED.reportable_tests,
    matched_tests = cprr_period_reagent_fact.matched_tests + p_sign * EXCLUDED.matched_tests,
    unmatched_tests = cprr_period_reagent_fact.unmatched_tests + p_sign * EXCLUDED.unmatched_tests,
    total_runs = cprr_period_reagent_fact.total_runs + p_sign * EXCLUDED.total_runs,
    reagent_used = cprr_period_reagent_fact.reagent_used + p_sign * EXCLUDED.reagent_used,
    rerun_count = cprr_period_reagent_fact.rerun_count + p_sign * EXCLUDED.rerun_count,
    vendor_fault_rerun = cprr_period_reagent_fact.vendor_fault_rerun + p_sign * EXCLUDED.vendor_fault_rerun,
    chargeable_rerun = cprr_period_reagent_fact.chargeable_rerun + p_sign * EXCLUDED.chargeable_rerun,
    sum_rep_cost = cprr_period_reagent_fact.sum_rep_cost + p_sign * EXCLUDED.sum_rep_cost,
    weighted_rerun_cost_num = cprr_period_reagent_fact.weighted_rerun_cost_num + p_sign * EXCLUDED.weighted_rerun_cost_num,
    legacy_qc_runs = cprr_period_reagent_fact.legacy_qc_runs + p_sign * EXCLUDED.legacy_qc_runs,
    legacy_cal_runs = cprr_period_reagent_fact.legacy_cal_runs + p_sign * EXCLUDED.legacy_cal_runs;

  DELETE FROM lis.cprr_period_reagent_fact
  WHERE periode = p_periode
    AND row_count = 0;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_agg_detail_delta(
  p_periode varchar(6), p_keys text[], p_sign integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET work_mem TO '64MB'
AS $fn$
BEGIN
  WITH base AS (
    SELECT
      COALESCE(f.group_code, chr(1)) AS g_code,
      COALESCE(f.instrument_id, '') AS inst_id,
      COALESCE(f.instrument_name, '') AS inst_name,
      f.r_code,
      f.r_name,
      f.r_tests,
      f.test_name,
      COALESCE(f.external_code, chr(1)) AS external_key,
      COALESCE(f.kd_tindakan::text, chr(1))::varchar(20) AS kd_key,
      COALESCE(f.nm_tindakan, chr(1)) AS nm_key,
      f.reconcile_status,
      f.is_calculated,
      f.jum,
      f.is_billable_reportable,
      f.unit_cost,
      f.reagent_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND NOT f.is_multi_row
      AND (p_keys IS NULL OR f.r_order_tests = ANY (p_keys))
  ),
  calc AS (
    SELECT
      b.*,
      (b.reconcile_status = 'MATCHED') AS is_matched,
      CASE WHEN b.is_billable_reportable THEN GREATEST(b.jum - 1, 0) ELSE 0 END::bigint AS raw_rerun,
      CASE
        WHEN b.is_billable_reportable
         AND b.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
          CASE
            WHEN COALESCE(b.exempt_rerun_qty, 0) > 0
              THEN LEAST(GREATEST(b.jum - 1, 0), b.exempt_rerun_qty)
            ELSE GREATEST(b.jum - 1, 0)
          END
        ELSE 0
      END::bigint AS vendor_fault_rr
    FROM base b
  ),
  fin AS (
    SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM calc c
  ),
  agg AS (
    SELECT
      g_code, inst_id, inst_name, r_code, r_name, r_tests, test_name,
      external_key, kd_key, nm_key, reconcile_status,
      MAX(unit_cost)::numeric(14,2) AS unit_cost,
      COUNT(*)::bigint AS row_count,
      COUNT(*) FILTER (WHERE is_calculated)::bigint AS calc_true_count,
      COUNT(*) FILTER (WHERE is_billable_reportable)::bigint AS reportable_tests,
      COUNT(*) FILTER (WHERE is_billable_reportable AND is_matched)::bigint AS matched_tests,
      COUNT(*) FILTER (WHERE is_billable_reportable AND NOT is_matched)::bigint AS unmatched_tests,
      COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)::bigint AS total_runs,
      COALESCE(SUM(jum * reagent_per_test) FILTER (WHERE is_billable_reportable), 0)::numeric(18,3) AS reagent_used,
      COALESCE(SUM(raw_rerun), 0)::bigint AS rerun_count,
      COALESCE(SUM(vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(chargeable_rr), 0)::bigint AS chargeable_rerun
    FROM fin
    GROUP BY g_code, inst_id, inst_name, r_code, r_name, r_tests, test_name,
             external_key, kd_key, nm_key, reconcile_status
  )
  INSERT INTO lis.cprr_period_detail_fact (
    periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
    test_name, external_key, kd_key, nm_key, reconcile_status,
    unit_cost, row_count, calc_true_count, reportable_tests, matched_tests,
    unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
    chargeable_rerun
  )
  SELECT
    p_periode, g_code, inst_id, inst_name, r_code, r_name, r_tests,
    test_name, external_key, kd_key, nm_key, reconcile_status,
    unit_cost, row_count, calc_true_count, reportable_tests, matched_tests,
    unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
    chargeable_rerun
  FROM agg
  ON CONFLICT (periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
               test_name, external_key, kd_key, nm_key, reconcile_status)
  DO UPDATE SET
    unit_cost = CASE WHEN p_sign > 0 THEN GREATEST(cprr_period_detail_fact.unit_cost, EXCLUDED.unit_cost)
                     ELSE cprr_period_detail_fact.unit_cost END,
    row_count = cprr_period_detail_fact.row_count + p_sign * EXCLUDED.row_count,
    calc_true_count = cprr_period_detail_fact.calc_true_count + p_sign * EXCLUDED.calc_true_count,
    reportable_tests = cprr_period_detail_fact.reportable_tests + p_sign * EXCLUDED.reportable_tests,
    matched_tests = cprr_period_detail_fact.matched_tests + p_sign * EXCLUDED.matched_tests,
    unmatched_tests = cprr_period_detail_fact.unmatched_tests + p_sign * EXCLUDED.unmatched_tests,
    total_runs = cprr_period_detail_fact.total_runs + p_sign * EXCLUDED.total_runs,
    reagent_used = cprr_period_detail_fact.reagent_used + p_sign * EXCLUDED.reagent_used,
    rerun_count = cprr_period_detail_fact.rerun_count + p_sign * EXCLUDED.rerun_count,
    vendor_fault_rerun = cprr_period_detail_fact.vendor_fault_rerun + p_sign * EXCLUDED.vendor_fault_rerun,
    chargeable_rerun = cprr_period_detail_fact.chargeable_rerun + p_sign * EXCLUDED.chargeable_rerun;

  DELETE FROM lis.cprr_period_detail_fact
  WHERE periode = p_periode
    AND row_count = 0;
END
$fn$;



-- Jalur fact lama untuk periode multi-row (fallback)
CREATE OR REPLACE FUNCTION lis.fn_cprr_reagent_from_fact(p_periode character varying, p_instrument text, p_group_code text)
 RETURNS TABLE(reagent_code text, reagent_name text, test_variety_cnt integer, simrs_order_cnt bigint, simrs_matched_orders bigint, reportable_tests bigint, matched_tests bigint, unmatched_tests bigint, total_runs bigint, reagent_used numeric, rerun_count bigint, rerun_pct numeric, matched_pct numeric, vendor_fault_rerun bigint, chargeable_rerun bigint, free_rerun_quota bigint, billable_excess_rerun bigint, total_billable_tests bigint, unit_cost numeric, est_billable_cost numeric, qc_cal_runs bigint, qc_runs bigint, cal_runs bigint, bottles_loaded bigint, bottles_discarded bigint)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
#variable_conflict use_column
DECLARE
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  -- caller sudah memanggil fn_cprr_ensure_period

  RETURN QUERY
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp)
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  recap_enriched AS (
    SELECT
      f.r_code,
      f.r_name,
      f.r_tests,
      f.r_order_tests,
      f.ext_sample_id,
      f.kd_tindakan,
      f.jum,
      f.is_multi_row,
      f.is_billable_reportable,
      f.is_qc_cal,
      f.is_legacy_cal,
      (f.reconcile_status = 'MATCHED') AS is_matched_row,
      f.unit_cost,
      f.reagent_per_test AS r_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(f.instrument_id, '') = '')
        OR f.instrument_id = v_inst
        OR f.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND f.group_code = '')
        OR UPPER(BTRIM(f.group_code)) = UPPER(v_grp)
      )
  ),
  ot_single AS (
    SELECT
      rm.r_code, rm.r_name, rm.r_tests, rm.r_order_tests, rm.ext_sample_id, rm.kd_tindakan,
      rm.is_billable_reportable AS is_billable_ot,
      rm.is_qc_cal AS is_qc_cal_ot,
      rm.is_legacy_cal AS is_legacy_cal_ot,
      rm.is_matched_row AS is_matched_ot,
      rm.jum::bigint AS ot_runs,
      (rm.jum * rm.r_per_test)::numeric(14,3) AS ot_reagent_used,
      rm.unit_cost, rm.adjustment_type, rm.exempt_rerun_qty
    FROM recap_enriched rm
    WHERE NOT rm.is_multi_row
  ),
  ot_multi AS (
    SELECT
      rm.r_code, rm.r_name, rm.r_tests, rm.r_order_tests,
      MIN(rm.ext_sample_id) AS ext_sample_id,
      MIN(rm.kd_tindakan)::varchar(20) AS kd_tindakan,
      BOOL_OR(rm.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(rm.is_qc_cal) AS is_qc_cal_ot,
      BOOL_OR(rm.is_legacy_cal) AS is_legacy_cal_ot,
      BOOL_OR(rm.is_matched_row) AS is_matched_ot,
      SUM(rm.jum)::bigint AS ot_runs,
      SUM(rm.jum * rm.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(rm.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(rm.adjustment_type) AS adjustment_type,
      MAX(rm.exempt_rerun_qty) AS exempt_rerun_qty
    FROM recap_enriched rm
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
    SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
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
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(q.instrument_id, '') = '')
        OR q.instrument_id = v_inst
        OR q.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(q.group_code, '') = '')
        OR UPPER(BTRIM(q.group_code)) = UPPER(v_grp)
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
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(b.instrument_id, '') = '')
        OR b.instrument_id = v_inst
        OR b.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(b.group_code, '') = '')
        OR UPPER(BTRIM(b.group_code)) = UPPER(v_grp)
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
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_detail_from_fact(p_periode character varying, p_reagent text, p_status text, p_instrument text, p_group_code text)
 RETURNS TABLE(reagent_code text, reagent_name text, r_tests text, test_name text, external_code text, kd_tindakan character varying, nm_tindakan text, reconcile_status text, simrs_order_cnt bigint, reportable_tests bigint, matched_tests bigint, unmatched_tests bigint, total_runs bigint, reagent_used numeric, rerun_count bigint, rerun_pct numeric, simrs_gap bigint, vendor_fault_rerun bigint, chargeable_rerun bigint, billable_excess_rerun bigint, total_billable_tests bigint, is_calculated boolean, unit_cost numeric, est_billable_cost numeric)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
#variable_conflict use_column
DECLARE
  v_reag text := BTRIM(COALESCE(p_reagent, ''));
  v_st   text := BTRIM(COALESCE(p_status, ''));
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  -- caller sudah memanggil fn_cprr_ensure_period

  RETURN QUERY
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp)
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  filtered AS (
    SELECT
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
      f.kd_tindakan, f.nm_tindakan, f.reconcile_status,
      f.is_calculated, f.unit_cost, f.r_order_tests,
      f.is_billable_reportable, f.jum, f.reagent_per_test AS r_per_test,
      f.is_multi_row, f.adjustment_type, f.exempt_rerun_qty
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(f.instrument_id, '') = '')
        OR f.instrument_id = v_inst
        OR f.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND f.group_code = '')
        OR UPPER(BTRIM(f.group_code)) = UPPER(v_grp)
      )
      AND (
        v_reag = ''
        OR f.r_name ILIKE ('%' || v_reag || '%')
        OR f.r_code ILIKE ('%' || v_reag || '%')
      )
      AND (v_st = '' OR f.reconcile_status = v_st)
  ),
  ot_single AS (
    SELECT
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
      f.kd_tindakan, COALESCE(f.nm_tindakan, '-') AS nm_tindakan,
      f.reconcile_status, f.is_calculated, f.unit_cost, f.r_order_tests,
      f.is_billable_reportable AS is_billable_ot,
      (f.reconcile_status = 'MATCHED') AS is_matched_ot,
      f.jum::bigint AS ot_runs,
      (f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      f.adjustment_type, f.exempt_rerun_qty
    FROM filtered f
    WHERE NOT f.is_multi_row
  ),
  ot_multi AS (
    SELECT
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
      f.kd_tindakan, COALESCE(MIN(f.nm_tindakan), '-') AS nm_tindakan,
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
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
      f.kd_tindakan, f.reconcile_status, f.r_order_tests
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
    SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
  ),
  agg AS (
    SELECT
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
      f.kd_tindakan, f.nm_tindakan, f.reconcile_status,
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
      f.r_code, f.r_name, f.r_tests, f.test_name, f.external_code,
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
    b.test_name,
    COALESCE(NULLIF(BTRIM(b.external_code), ''), '-') AS external_code,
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
END
$function$;


CREATE OR REPLACE FUNCTION lis.fn_cprr_build_rows(p_periode character varying, p_keys text[] DEFAULT NULL::text[])
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET work_mem TO '96MB'
AS $function$
DECLARE
  v_per varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_cnt bigint := 0;
BEGIN
  IF v_per !~ '^\d{6}$' THEN
    RETURN 0;
  END IF;

  -- Ringkasan pra-agregat per group/reagen/detail ikut dipelihara.
  IF p_keys IS NULL THEN
    DELETE FROM lis.cprr_period_group_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_reagent_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_detail_fact WHERE periode = v_per;
  ELSE
    PERFORM lis.fn_cprr_agg_group_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_reagent_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_detail_delta(v_per, p_keys, -1);
  END IF;

  DELETE FROM lis.cprr_period_fact
  WHERE periode = v_per
    AND (p_keys IS NULL OR r_order_tests = ANY (p_keys));

  INSERT INTO lis.cprr_period_fact (
    periode, r_order_tests, instrument_id, work_unit, r_tests, ext_sample_id,
    module_id, instrument_name, sample_class, jum, has_validated, has_patient,
    flag_codes, dilution_runs, reagent_lot, order_origin, register_user, rack_info,
    r_code, r_name, test_name, external_code,
    group_code, group_name, vendor_name,
    unit_cost, reagent_per_test, is_calculated,
    is_billable_reportable, is_qc_cal, is_legacy_cal, is_multi_row,
    reconcile_status, kd_tindakan, nm_tindakan, rerun_count,
    adjustment_type, adjustment_reason, ticket_ref, exempt_rerun_qty
  )
  WITH month_orders AS (
    SELECT DISTINCT r.ext_sample_id
    FROM lis.infinity_test_recap r
    WHERE r.periode = v_per
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
      AND (p_keys IS NULL OR r.r_order_tests = ANY (p_keys))
  ),
  month_match AS (
    SELECT DISTINCT ON (wt.no_pendaftaran, tm.r_tests)
      wt.no_pendaftaran AS ext_sample_id,
      tm.r_tests,
      t.kode::varchar(20) AS kd,
      t.nama::text AS nm
    FROM month_orders mo
    JOIN lis.worklist_tindakan wt
      ON wt.no_pendaftaran = mo.ext_sample_id
    JOIN lis.test t
      ON t.kode = wt.kd_tindakan
     AND t.aktif = 'Y'
    JOIN lis.test_infinity_map tm
      ON tm.test_id = t.id
     AND tm.status = 'ACTIVE'
    ORDER BY wt.no_pendaftaran, tm.r_tests, tm.is_primary DESC, t.kode, t.id
  ),
  month_exists AS (
    SELECT DISTINCT x.sid AS ext_sample_id
    FROM (
      SELECT wt.no_pendaftaran AS sid
      FROM month_orders mo
      JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = mo.ext_sample_id
      UNION
      SELECT wh.no_pendaftaran
      FROM month_orders mo
      JOIN lis.worklist_header wh ON wh.no_pendaftaran = mo.ext_sample_id
    ) x
  ),
  fb_grp_map AS (
    SELECT DISTINCT ON (itm.r_tests)
      itm.r_tests,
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
  active_map_raw AS (
    SELECT DISTINCT m.r_tests
    FROM lis.test_infinity_map m
    WHERE m.status = 'ACTIVE'
  ),
  src AS (
    SELECT
      r.periode,
      r.r_order_tests,
      r.instrument_id,
      r.work_unit,
      r.r_tests,
      r.ext_sample_id,
      r.module_id,
      COALESCE(
        NULLIF(BTRIM(r.instrument_name), ''),
        NULLIF(BTRIM(inst.instrument_name), ''),
        NULLIF(BTRIM(r.instrument_id), ''),
        'Manual / Tanpa Alat'
      ) AS instrument_name,
      r.sample_class,
      r.jum,
      r.has_validated,
      r.has_patient,
      r.flag_codes,
      r.dilution_runs,
      r.reagent_lot,
      r.order_origin,
      r.register_user,
      r.rack_info,
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''),
        r.r_tests
      ) AS r_name,
      COALESCE(NULLIF(BTRIM(COALESCE(im.test_name, r.test_name)), ''), r.r_tests) AS test_name,
      COALESCE(im.external_code, r.external_code) AS external_code,
      COALESCE(wu_grp.group_code, grp.group_code, fb.group_code, '') AS group_code,
      COALESCE(wu_grp.group_name, grp.group_name, fb.group_name, 'Belum Dikelompokkan') AS group_name,
      COALESCE(NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb.vendor_name)), ''), '-') AS vendor_name,
      COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
      CASE WHEN COALESCE(im.is_calculated, false) THEN 0.000
           ELSE COALESCE(im.reagent_per_test, 1.000) END AS reagent_per_test,
      COALESCE(im.is_calculated, false) AS is_calculated,
      (mr.r_order_tests IS NOT NULL) AS is_multi_row,
      mm.kd,
      mm.nm,
      GREATEST(COALESCE(mr.ot_period_runs, r.jum::bigint) - 1, 0)::bigint AS rerun_count,
      adj.adjustment_type,
      adj.reason AS adjustment_reason,
      adj.ticket_ref,
      COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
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
        WHEN mm.kd IS NOT NULL THEN 'MATCHED'
        WHEN am.r_tests IS NULL THEN 'UNMAPPED_TEST'
        WHEN NOT (me.ext_sample_id IS NOT NULL) THEN 'NO_SIMRS_ORDER'
        ELSE 'ORDER_MISMATCH'
      END AS reconcile_status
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
    LEFT JOIN active_map_raw am
      ON am.r_tests = r.r_tests
    LEFT JOIN month_match mm
      ON mm.ext_sample_id = r.ext_sample_id
     AND mm.r_tests = r.r_tests
    LEFT JOIN month_exists me
      ON me.ext_sample_id = r.ext_sample_id
    WHERE r.periode = v_per
      AND (p_keys IS NULL OR r.r_order_tests = ANY (p_keys))
  )
  SELECT
    s.periode, s.r_order_tests, s.instrument_id, s.work_unit, s.r_tests, s.ext_sample_id,
    s.module_id, s.instrument_name, s.sample_class, s.jum, s.has_validated, s.has_patient,
    s.flag_codes, s.dilution_runs, s.reagent_lot, s.order_origin, s.register_user, s.rack_info,
    s.r_code, s.r_name, s.test_name, s.external_code,
    s.group_code, s.group_name, s.vendor_name,
    s.unit_cost, s.reagent_per_test, s.is_calculated,
    s.is_billable_reportable,
    (s.sample_class <> 'PATIENT') AS is_qc_cal,
    (s.sample_class = 'CALIBRATOR') AS is_legacy_cal,
    s.is_multi_row,
    s.reconcile_status, s.kd, s.nm, s.rerun_count,
    s.adjustment_type, s.adjustment_reason, s.ticket_ref, s.exempt_rerun_qty
  FROM src s;

  GET DIAGNOSTICS v_cnt = ROW_COUNT;
  PERFORM lis.fn_cprr_agg_group_delta(v_per, p_keys, 1);
  PERFORM lis.fn_cprr_agg_reagent_delta(v_per, p_keys, 1);
  PERFORM lis.fn_cprr_agg_detail_delta(v_per, p_keys, 1);
  RETURN v_cnt;
END
$function$;

CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_trunc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
BEGIN
  TRUNCATE TABLE lis.cprr_multi_period_rot, lis.cprr_multi_row_rot;
  DELETE FROM lis.cprr_period_fact;
  DELETE FROM lis.cprr_period_group_fact;
  DELETE FROM lis.cprr_period_reagent_fact;
  DELETE FROM lis.cprr_period_detail_fact;
  DELETE FROM lis.cprr_period_dirty;
  UPDATE lis.cprr_period_state SET fact_stale = true, fact_rows = 0;
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_reagent(p_periode character varying, p_instrument text DEFAULT ''::text, p_group_code text DEFAULT ''::text)
 RETURNS TABLE(reagent_code text, reagent_name text, test_variety_cnt integer, simrs_order_cnt bigint, simrs_matched_orders bigint, reportable_tests bigint, matched_tests bigint, unmatched_tests bigint, total_runs bigint, reagent_used numeric, rerun_count bigint, rerun_pct numeric, matched_pct numeric, vendor_fault_rerun bigint, chargeable_rerun bigint, free_rerun_quota bigint, billable_excess_rerun bigint, total_billable_tests bigint, unit_cost numeric, est_billable_cost numeric, qc_cal_runs bigint, qc_runs bigint, cal_runs bigint, bottles_loaded bigint, bottles_discarded bigint)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
#variable_conflict use_column
DECLARE
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  IF EXISTS (
    SELECT 1 FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode AND f.is_multi_row
    LIMIT 1
  ) THEN
    RETURN QUERY
    SELECT * FROM lis.fn_cprr_reagent_from_fact(p_periode, p_instrument, p_group_code);
    RETURN;
  END IF;

  RETURN QUERY
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp)
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  reag_filtered AS (
    SELECT
      r.r_code, r.r_name, r.r_tests, r.unit_cost,
      r.simrs_matched_orders, r.reportable_tests, r.matched_tests, r.unmatched_tests,
      r.total_runs, r.reagent_used, r.rerun_count, r.vendor_fault_rerun, r.chargeable_rerun,
      r.sum_rep_cost, r.weighted_rerun_cost_num, r.legacy_qc_runs, r.legacy_cal_runs
    FROM lis.cprr_period_reagent_fact r
    WHERE r.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND r.instrument_id = '')
        OR r.instrument_id = v_inst
        OR r.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND r.group_code = '')
        OR UPPER(BTRIM(r.group_code)) = UPPER(v_grp)
      )
  ),
  inf_by_reagent AS (
    SELECT
      r.r_code,
      r.r_name,
      COUNT(DISTINCT r.r_tests)::integer AS test_variety_cnt,
      COALESCE(SUM(r.simrs_matched_orders), 0)::bigint AS simrs_matched_orders,
      COALESCE(SUM(r.reportable_tests), 0)::bigint AS reportable_tests,
      COALESCE(SUM(r.matched_tests), 0)::bigint AS matched_tests,
      COALESCE(SUM(r.unmatched_tests), 0)::bigint AS unmatched_tests,
      COALESCE(SUM(r.total_runs), 0)::bigint AS total_runs,
      COALESCE(SUM(r.reagent_used), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(r.rerun_count), 0)::bigint AS rerun_count,
      COALESCE(SUM(r.vendor_fault_rerun), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(r.chargeable_rerun), 0)::bigint AS chargeable_rerun,
      COALESCE(MAX(r.unit_cost), 0.00)::numeric(14,2) AS avg_unit_cost,
      COALESCE(SUM(r.sum_rep_cost), 0.00)::numeric(14,2) AS sum_rep_cost,
      COALESCE(SUM(r.weighted_rerun_cost_num), 0)::numeric(18,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(r.legacy_qc_runs), 0)::bigint AS legacy_qc_runs,
      COALESCE(SUM(r.legacy_cal_runs), 0)::bigint AS legacy_cal_runs
    FROM reag_filtered r
    GROUP BY r.r_code, r.r_name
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
  qc_by_reagent AS (
    SELECT
      q.reagent_code AS r_code,
      q.reagent_name AS r_name,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'QC'), 0)::bigint AS native_qc_runs,
      COALESCE(SUM(q.run_count) FILTER (WHERE q.run_type = 'CALIBRATOR'), 0)::bigint AS native_cal_runs
    FROM lis.v_infinity_qc_cal_reconcile q
    WHERE q.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(q.instrument_id, '') = '')
        OR q.instrument_id = v_inst
        OR q.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(q.group_code, '') = '')
        OR UPPER(BTRIM(q.group_code)) = UPPER(v_grp)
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
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND COALESCE(b.instrument_id, '') = '')
        OR b.instrument_id = v_inst
        OR b.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND COALESCE(b.group_code, '') = '')
        OR UPPER(BTRIM(b.group_code)) = UPPER(v_grp)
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
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_detail(p_periode character varying, p_reagent text DEFAULT ''::text, p_status text DEFAULT ''::text, p_instrument text DEFAULT ''::text, p_group_code text DEFAULT ''::text)
 RETURNS TABLE(reagent_code text, reagent_name text, r_tests text, test_name text, external_code text, kd_tindakan character varying, nm_tindakan text, reconcile_status text, simrs_order_cnt bigint, reportable_tests bigint, matched_tests bigint, unmatched_tests bigint, total_runs bigint, reagent_used numeric, rerun_count bigint, rerun_pct numeric, simrs_gap bigint, vendor_fault_rerun bigint, chargeable_rerun bigint, billable_excess_rerun bigint, total_billable_tests bigint, is_calculated boolean, unit_cost numeric, est_billable_cost numeric)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
#variable_conflict use_column
DECLARE
  v_reag text := BTRIM(COALESCE(p_reagent, ''));
  v_st   text := BTRIM(COALESCE(p_status, ''));
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  IF EXISTS (
    SELECT 1 FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode AND f.is_multi_row
    LIMIT 1
  ) THEN
    RETURN QUERY
    SELECT * FROM lis.fn_cprr_detail_from_fact(p_periode, p_reagent, p_status, p_instrument, p_group_code);
    RETURN;
  END IF;

  RETURN QUERY
  WITH cfg AS (
    SELECT COALESCE(
      (
        SELECT g.rerun_threshold_pct
        FROM lis.infinity_instrument_group g
        WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp)
        LIMIT 1
      ),
      5.00
    )::numeric(5,2) AS thr_pct
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  det_filtered AS (
    SELECT
      d.r_code, d.r_name, d.r_tests, d.test_name,
      d.external_key, d.kd_key, d.nm_key, d.reconcile_status,
      d.unit_cost, d.calc_true_count, d.reportable_tests, d.matched_tests,
      d.unmatched_tests, d.total_runs, d.reagent_used, d.rerun_count,
      d.vendor_fault_rerun, d.chargeable_rerun
    FROM lis.cprr_period_detail_fact d
    WHERE d.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND d.instrument_id = '')
        OR d.instrument_id = v_inst
        OR d.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND d.group_code = '')
        OR UPPER(BTRIM(d.group_code)) = UPPER(v_grp)
      )
      AND (
        v_reag = ''
        OR d.r_name ILIKE ('%' || v_reag || '%')
        OR d.r_code ILIKE ('%' || v_reag || '%')
      )
      AND (v_st = '' OR d.reconcile_status = v_st)
  ),
  det_agg AS (
    SELECT
      d.r_code, d.r_name, d.r_tests, d.test_name,
      d.external_key, d.kd_key, d.nm_key, d.reconcile_status,
      BOOL_OR(d.calc_true_count > 0) AS is_calculated,
      MAX(d.unit_cost)::numeric(14,2) AS unit_cost,
      COALESCE(SUM(d.reportable_tests), 0)::bigint AS reportable_tests,
      COALESCE(SUM(d.matched_tests), 0)::bigint AS matched_tests,
      COALESCE(SUM(d.unmatched_tests), 0)::bigint AS unmatched_tests,
      COALESCE(SUM(d.total_runs), 0)::bigint AS total_runs,
      COALESCE(SUM(d.reagent_used), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(d.rerun_count), 0)::bigint AS rerun_count,
      COALESCE(SUM(d.vendor_fault_rerun), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(d.chargeable_rerun), 0)::bigint AS chargeable_rerun
    FROM det_filtered d
    GROUP BY d.r_code, d.r_name, d.r_tests, d.test_name,
             d.external_key, d.kd_key, d.nm_key, d.reconcile_status
  ),
  agg AS (
    SELECT
      a.r_code, a.r_name, a.r_tests, a.test_name,
      CASE WHEN a.external_key = chr(1) THEN NULL ELSE a.external_key END AS external_code,
      CASE WHEN a.kd_key = chr(1) THEN NULL ELSE a.kd_key END::varchar(20) AS kd_tindakan,
      CASE WHEN a.nm_key = chr(1) THEN '-' ELSE a.nm_key END AS nm_tindakan,
      a.reconcile_status, a.is_calculated, a.unit_cost,
      a.reportable_tests, a.matched_tests, a.unmatched_tests, a.total_runs,
      a.reagent_used, a.rerun_count, a.vendor_fault_rerun, a.chargeable_rerun
    FROM det_agg a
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
    b.test_name,
    COALESCE(NULLIF(BTRIM(b.external_code), ''), '-') AS external_code,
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
END
$function$;


-- ============================================================================
-- Backfill tabel pra-agregat reagen & detail dari fact (single-pass)
-- ============================================================================
DELETE FROM lis.cprr_period_reagent_fact;
DELETE FROM lis.cprr_period_detail_fact;

SET LOCAL work_mem = '256MB';

INSERT INTO lis.cprr_period_reagent_fact (
  periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
  unit_cost, row_count, simrs_matched_orders, reportable_tests, matched_tests,
  unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
  chargeable_rerun, sum_rep_cost, weighted_rerun_cost_num, legacy_qc_runs, legacy_cal_runs
)
WITH base AS (
  SELECT
    f.periode,
    COALESCE(f.group_code, chr(1)) AS g_code,
    COALESCE(f.instrument_id, '') AS inst_id,
    COALESCE(f.instrument_name, '') AS inst_name,
    f.r_code,
    f.r_name,
    f.r_tests,
    f.jum,
    f.is_billable_reportable,
    f.is_qc_cal,
    f.is_legacy_cal,
    (f.reconcile_status = 'MATCHED') AS is_matched,
    f.unit_cost,
    f.reagent_per_test,
    f.adjustment_type,
    f.exempt_rerun_qty,
    f.ext_sample_id,
    f.kd_tindakan
  FROM lis.cprr_period_fact f
  WHERE NOT f.is_multi_row
),
calc AS (
  SELECT
    b.*,
    CASE WHEN b.is_billable_reportable THEN GREATEST(b.jum - 1, 0) ELSE 0 END::bigint AS raw_rerun,
    CASE
      WHEN b.is_billable_reportable
       AND b.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
        CASE
          WHEN COALESCE(b.exempt_rerun_qty, 0) > 0
            THEN LEAST(GREATEST(b.jum - 1, 0), b.exempt_rerun_qty)
          ELSE GREATEST(b.jum - 1, 0)
        END
      ELSE 0
    END::bigint AS vendor_fault_rr
  FROM base b
),
fin AS (
  SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
  FROM calc c
),
agg AS (
  SELECT
    periode, g_code, inst_id, inst_name, r_code, r_name, r_tests,
    MAX(unit_cost)::numeric(14,2) AS unit_cost,
    COUNT(*)::bigint AS row_count,
    COUNT(DISTINCT (ext_sample_id || '|' || kd_tindakan))
      FILTER (WHERE is_billable_reportable AND is_matched AND ext_sample_id IS NOT NULL)::bigint AS simrs_matched_orders,
    COUNT(*) FILTER (WHERE is_billable_reportable)::bigint AS reportable_tests,
    COUNT(*) FILTER (WHERE is_billable_reportable AND is_matched)::bigint AS matched_tests,
    COUNT(*) FILTER (WHERE is_billable_reportable AND NOT is_matched)::bigint AS unmatched_tests,
    COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)::bigint AS total_runs,
    COALESCE(SUM(jum * reagent_per_test) FILTER (WHERE is_billable_reportable), 0)::numeric(18,3) AS reagent_used,
    COALESCE(SUM(raw_rerun), 0)::bigint AS rerun_count,
    COALESCE(SUM(vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
    COALESCE(SUM(chargeable_rr), 0)::bigint AS chargeable_rerun,
    COALESCE(SUM(unit_cost) FILTER (WHERE is_billable_reportable), 0)::numeric(20,2) AS sum_rep_cost,
    COALESCE(SUM(chargeable_rr * unit_cost), 0)::numeric(24,4) AS weighted_rerun_cost_num,
    COALESCE(SUM(jum) FILTER (WHERE is_qc_cal AND NOT is_legacy_cal), 0)::bigint AS legacy_qc_runs,
    COALESCE(SUM(jum) FILTER (WHERE is_qc_cal AND is_legacy_cal), 0)::bigint AS legacy_cal_runs
  FROM fin
  GROUP BY periode, g_code, inst_id, inst_name, r_code, r_name, r_tests
)
SELECT
  a.periode, a.g_code, a.inst_id, a.inst_name, a.r_code, a.r_name, a.r_tests,
  a.unit_cost, a.row_count, a.simrs_matched_orders, a.reportable_tests, a.matched_tests,
  a.unmatched_tests, a.total_runs, a.reagent_used, a.rerun_count, a.vendor_fault_rerun,
  a.chargeable_rerun, a.sum_rep_cost, a.weighted_rerun_cost_num, a.legacy_qc_runs, a.legacy_cal_runs
FROM agg a;

INSERT INTO lis.cprr_period_detail_fact (
  periode, group_code, instrument_id, instrument_name, r_code, r_name, r_tests,
  test_name, external_key, kd_key, nm_key, reconcile_status,
  unit_cost, row_count, calc_true_count, reportable_tests, matched_tests,
  unmatched_tests, total_runs, reagent_used, rerun_count, vendor_fault_rerun,
  chargeable_rerun
)
WITH base AS (
  SELECT
    f.periode,
    COALESCE(f.group_code, chr(1)) AS g_code,
    COALESCE(f.instrument_id, '') AS inst_id,
    COALESCE(f.instrument_name, '') AS inst_name,
    f.r_code,
    f.r_name,
    f.r_tests,
    f.test_name,
    COALESCE(f.external_code, chr(1)) AS external_key,
    COALESCE(f.kd_tindakan::text, chr(1))::varchar(20) AS kd_key,
    COALESCE(f.nm_tindakan, chr(1)) AS nm_key,
    f.reconcile_status,
    f.is_calculated,
    f.jum,
    f.is_billable_reportable,
    f.unit_cost,
    f.reagent_per_test,
    f.adjustment_type,
    f.exempt_rerun_qty
  FROM lis.cprr_period_fact f
  WHERE NOT f.is_multi_row
),
calc AS (
  SELECT
    b.*,
    (b.reconcile_status = 'MATCHED') AS is_matched,
    CASE WHEN b.is_billable_reportable THEN GREATEST(b.jum - 1, 0) ELSE 0 END::bigint AS raw_rerun,
    CASE
      WHEN b.is_billable_reportable
       AND b.adjustment_type IN ('VENDOR_FAULT_RERUN', 'AUTO_DILUTION_EXEMPT') THEN
        CASE
          WHEN COALESCE(b.exempt_rerun_qty, 0) > 0
            THEN LEAST(GREATEST(b.jum - 1, 0), b.exempt_rerun_qty)
          ELSE GREATEST(b.jum - 1, 0)
        END
      ELSE 0
    END::bigint AS vendor_fault_rr
  FROM base b
),
fin AS (
  SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
  FROM calc c
),
agg AS (
  SELECT
    periode, g_code, inst_id, inst_name, r_code, r_name, r_tests, test_name,
    external_key, kd_key, nm_key, reconcile_status,
    MAX(unit_cost)::numeric(14,2) AS unit_cost,
    COUNT(*)::bigint AS row_count,
    COUNT(*) FILTER (WHERE is_calculated)::bigint AS calc_true_count,
    COUNT(*) FILTER (WHERE is_billable_reportable)::bigint AS reportable_tests,
    COUNT(*) FILTER (WHERE is_billable_reportable AND is_matched)::bigint AS matched_tests,
    COUNT(*) FILTER (WHERE is_billable_reportable AND NOT is_matched)::bigint AS unmatched_tests,
    COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)::bigint AS total_runs,
    COALESCE(SUM(jum * reagent_per_test) FILTER (WHERE is_billable_reportable), 0)::numeric(18,3) AS reagent_used,
    COALESCE(SUM(raw_rerun), 0)::bigint AS rerun_count,
    COALESCE(SUM(vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
    COALESCE(SUM(chargeable_rr), 0)::bigint AS chargeable_rerun
  FROM fin
  GROUP BY periode, g_code, inst_id, inst_name, r_code, r_name, r_tests, test_name,
           external_key, kd_key, nm_key, reconcile_status
)
SELECT
  a.periode, a.g_code, a.inst_id, a.inst_name, a.r_code, a.r_name, a.r_tests,
  a.test_name, a.external_key, a.kd_key, a.nm_key, a.reconcile_status,
  a.unit_cost, a.row_count, a.calc_true_count, a.reportable_tests, a.matched_tests,
  a.unmatched_tests, a.total_runs, a.reagent_used, a.rerun_count, a.vendor_fault_rerun,
  a.chargeable_rerun
FROM agg a;

-- ============================================================================
-- Ownership, grants, analyze
-- ============================================================================
ALTER TABLE lis.cprr_period_reagent_fact OWNER TO lis_owner;
ALTER TABLE lis.cprr_period_detail_fact OWNER TO lis_owner;
GRANT SELECT ON TABLE lis.cprr_period_reagent_fact TO lis_app;
GRANT SELECT ON TABLE lis.cprr_period_detail_fact TO lis_app;

ALTER FUNCTION lis.fn_cprr_agg_reagent_delta(varchar, text[], integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_agg_detail_delta(varchar, text[], integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_reagent_from_fact(varchar, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_detail_from_fact(varchar, text, text, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_build_rows(varchar, text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;

GRANT EXECUTE ON FUNCTION
  lis.fn_cprr_agg_reagent_delta(varchar, text[], integer),
  lis.fn_cprr_agg_detail_delta(varchar, text[], integer),
  lis.fn_cprr_reagent_from_fact(varchar, text, text),
  lis.fn_cprr_detail_from_fact(varchar, text, text, text, text),
  lis.fn_cprr_monthly_by_reagent(varchar, text, text),
  lis.fn_cprr_monthly_detail(varchar, text, text, text, text)
TO lis_app;

ANALYZE lis.cprr_period_reagent_fact;
ANALYZE lis.cprr_period_detail_fact;

COMMIT;

-- ---------------------------------------------------------------------------
-- Index parsial fallback multi-row dibuat di luar transaksi (CONCURRENTLY)
-- agar cprr_period_fact tidak terkunci tulis di production. Di SQL editor GUI,
-- jalankan statement ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_cprr_fact_multi_periode
  ON lis.cprr_period_fact (periode) WHERE is_multi_row;
