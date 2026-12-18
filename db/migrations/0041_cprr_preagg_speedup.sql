-- 0041_cprr_preagg_speedup.sql
-- Percepatan buka modul Laporan CPRR Infinity: pra-agregat per group.
--
-- Masalah terukur (dev, periode 202611, 4,75 jt baris recap, 453.930 baris fact):
--   * fn_cprr_instrument_options (dropdown alat) ~320-350 ms (scan 4,75 jt fact)
--   * fn_cprr_monthly_kpi_effective              ~720-870 ms (scan 170 MB fact)
--   * fn_cprr_monthly_by_group                   ~870-920 ms (scan 170 MB fact)
--   * fn_simrs_monthly_orders_by_kd              ~220-310 ms (join tgl_tindakan NULL)
--   total buka modul ~2,1 dtk di DB.
--
-- Solusi:
--   1. Tabel lis.cprr_period_group_fact: ringkasan aditif per (periode, group).
--      Dipelihara inkremental oleh fn_cprr_build_rows (delta per key dirty),
--      sehingga apply dirty tetap milidetik dan pembaca cukup membaca 1 baris
--      per group, bukan memindai seluruh fact.
--   2. fn_cprr_monthly_by_group membaca ringkasan (fallback live tidak perlu).
--   3. fn_cprr_monthly_kpi memakai ringkasan saat filter alat kosong; filter
--      alat tetap jalur fact live (hasil identik).
--   4. fn_cprr_instrument_options menerima p_periode opsional agar cabang fact
--      hanya memindai satu periode (default tetap perilaku lama).
--   5. Indeks parsial worklist_tindakan (tgl_tindakan IS NULL) + predikat
--      partial-index untuk batal/rujuk di fn_simrs_monthly_orders_by_kd.
--
-- Idempotent: aman dijalankan ulang (ringkasan dibangun ulang dari fact).

BEGIN;

SET LOCAL lock_timeout = '10s';

DROP FUNCTION IF EXISTS lis.fn_cprr_instrument_options(text);

CREATE TABLE IF NOT EXISTS lis.cprr_period_group_fact (
  periode                   varchar(6)    NOT NULL,
  group_code                text          NOT NULL,
  group_name                text,
  vendor_name               text,
  ot_count                  bigint        NOT NULL DEFAULT 0,
  reportable_tests          bigint        NOT NULL DEFAULT 0,
  total_runs                bigint        NOT NULL DEFAULT 0,
  reagent_used              numeric(18,3) NOT NULL DEFAULT 0,
  total_rerun_count         bigint        NOT NULL DEFAULT 0,
  vendor_fault_rerun        bigint        NOT NULL DEFAULT 0,
  chargeable_rerun          bigint        NOT NULL DEFAULT 0,
  reportable_cost           numeric(20,2) NOT NULL DEFAULT 0,
  weighted_rerun_cost_num   numeric(24,4) NOT NULL DEFAULT 0,
  legacy_qc_runs            bigint        NOT NULL DEFAULT 0,
  legacy_cal_runs           bigint        NOT NULL DEFAULT 0,
  non_billable_excluded_runs bigint       NOT NULL DEFAULT 0,
  matched_cnt               bigint        NOT NULL DEFAULT 0,
  CONSTRAINT pk_cprr_period_group_fact PRIMARY KEY (periode, group_code)
);

CREATE OR REPLACE FUNCTION lis.fn_cprr_agg_group_delta(
  p_periode varchar(6),
  p_keys text[],
  p_sign integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET work_mem TO '64MB'
AS $fn$
BEGIN
  IF p_sign IS NULL OR p_sign = 0 THEN
    RETURN;
  END IF;
  IF p_periode IS NULL OR p_periode !~ '^\d{6}$' THEN
    RETURN;
  END IF;

  WITH base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(f.group_code), ''), '__UNGROUPED__') AS g_code,
      f.group_name,
      f.vendor_name,
      f.r_order_tests,
      f.jum,
      f.is_multi_row,
      f.is_billable_reportable,
      f.is_qc_cal,
      f.is_legacy_cal,
      (f.reconcile_status = 'MATCHED') AS is_matched_ot,
      f.unit_cost,
      f.reagent_per_test AS r_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND (p_keys IS NULL OR f.r_order_tests = ANY (p_keys))
  ),
  ot_single AS (
    SELECT
      b.g_code, b.r_order_tests,
      b.is_billable_reportable AS is_billable_ot,
      b.is_qc_cal AS is_qc_cal_ot,
      b.is_legacy_cal AS is_legacy_cal_ot,
      b.is_matched_ot,
      b.group_name, b.vendor_name,
      b.jum::bigint AS ot_runs,
      (b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      b.unit_cost, b.adjustment_type, b.exempt_rerun_qty
    FROM base b
    WHERE NOT b.is_multi_row
  ),
  ot_multi AS (
    SELECT
      b.g_code, b.r_order_tests,
      BOOL_OR(b.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(b.is_qc_cal) AS is_qc_cal_ot,
      BOOL_OR(b.is_legacy_cal) AS is_legacy_cal_ot,
      BOOL_OR(b.is_matched_ot) AS is_matched_ot,
      MIN(b.group_name) AS group_name,
      MIN(b.vendor_name) AS vendor_name,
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
    SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
    FROM ot_calc c
  ),
  agg AS (
    SELECT
      f.g_code,
      MIN(f.group_name) AS group_name,
      MIN(f.vendor_name) AS vendor_name,
      COUNT(*)::bigint AS ot_count,
      COUNT(*) FILTER (WHERE f.is_billable_ot)::bigint AS reportable_tests,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_billable_ot), 0)::bigint AS total_runs,
      COALESCE(SUM(f.ot_reagent_used) FILTER (WHERE f.is_billable_ot), 0)::numeric(18,3) AS reagent_used,
      COALESCE(SUM(f.raw_rerun), 0)::bigint AS total_rerun_count,
      COALESCE(SUM(f.vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
      COALESCE(SUM(f.chargeable_rr), 0)::bigint AS chargeable_rerun,
      COALESCE(SUM(f.unit_cost) FILTER (WHERE f.is_billable_ot), 0)::numeric(20,2) AS reportable_cost,
      COALESCE(SUM(f.chargeable_rr * f.unit_cost), 0)::numeric(24,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND NOT f.is_legacy_cal_ot), 0)::bigint AS legacy_qc_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND f.is_legacy_cal_ot), 0)::bigint AS legacy_cal_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE NOT f.is_billable_ot AND NOT f.is_qc_cal_ot), 0)::bigint AS non_billable_excluded_runs,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_cnt
    FROM ot_final f
    GROUP BY f.g_code
  )
  INSERT INTO lis.cprr_period_group_fact AS t (
    periode, group_code, group_name, vendor_name, ot_count,
    reportable_tests, total_runs, reagent_used, total_rerun_count, vendor_fault_rerun,
    chargeable_rerun, reportable_cost, weighted_rerun_cost_num,
    legacy_qc_runs, legacy_cal_runs, non_billable_excluded_runs, matched_cnt
  )
  SELECT
    p_periode, a.g_code,
    CASE WHEN p_sign > 0 THEN a.group_name END,
    CASE WHEN p_sign > 0 THEN a.vendor_name END,
    p_sign * a.ot_count,
    p_sign * a.reportable_tests,
    p_sign * a.total_runs,
    p_sign * a.reagent_used,
    p_sign * a.total_rerun_count,
    p_sign * a.vendor_fault_rerun,
    p_sign * a.chargeable_rerun,
    p_sign * a.reportable_cost,
    p_sign * a.weighted_rerun_cost_num,
    p_sign * a.legacy_qc_runs,
    p_sign * a.legacy_cal_runs,
    p_sign * a.non_billable_excluded_runs,
    p_sign * a.matched_cnt
  FROM agg a
  ON CONFLICT (periode, group_code) DO UPDATE SET
    group_name = COALESCE(EXCLUDED.group_name, t.group_name),
    vendor_name = COALESCE(EXCLUDED.vendor_name, t.vendor_name),
    ot_count = t.ot_count + EXCLUDED.ot_count,
    reportable_tests = t.reportable_tests + EXCLUDED.reportable_tests,
    total_runs = t.total_runs + EXCLUDED.total_runs,
    reagent_used = t.reagent_used + EXCLUDED.reagent_used,
    total_rerun_count = t.total_rerun_count + EXCLUDED.total_rerun_count,
    vendor_fault_rerun = t.vendor_fault_rerun + EXCLUDED.vendor_fault_rerun,
    chargeable_rerun = t.chargeable_rerun + EXCLUDED.chargeable_rerun,
    reportable_cost = t.reportable_cost + EXCLUDED.reportable_cost,
    weighted_rerun_cost_num = t.weighted_rerun_cost_num + EXCLUDED.weighted_rerun_cost_num,
    legacy_qc_runs = t.legacy_qc_runs + EXCLUDED.legacy_qc_runs,
    legacy_cal_runs = t.legacy_cal_runs + EXCLUDED.legacy_cal_runs,
    non_billable_excluded_runs = t.non_billable_excluded_runs + EXCLUDED.non_billable_excluded_runs,
    matched_cnt = t.matched_cnt + EXCLUDED.matched_cnt;

  DELETE FROM lis.cprr_period_group_fact s
  WHERE s.periode = p_periode
    AND s.ot_count = 0;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_instrument_options(
  p_group_code text,
  p_periode varchar(6) DEFAULT ''::varchar
)
RETURNS TABLE(inst_id text, inst_name text)
LANGUAGE plpgsql
STABLE
AS $function$
#variable_conflict use_column
DECLARE
  v_grp text := BTRIM(COALESCE(p_group_code, ''));
  v_per varchar(6) := BTRIM(COALESCE(p_periode, ''));
BEGIN
  RETURN QUERY
  SELECT s.inst_id, s.inst_name
  FROM (
    SELECT im.instrument_id AS inst_id,
           MAX(im.instrument_name) AS inst_name
    FROM lis.infinity_instrument_master im
    LEFT JOIN lis.infinity_instrument_group g ON g.id = im.group_id
    WHERE im.is_active = true
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND im.group_id IS NULL)
        OR UPPER(BTRIM(COALESCE(g.group_code, ''))) = UPPER(v_grp)
        OR EXISTS (
          SELECT 1
          FROM lis.infinity_workunit_master wu
          JOIN lis.infinity_instrument_group gw ON gw.id = wu.group_id
          WHERE wu.instrument_id = im.instrument_id
            AND wu.is_active = true
            AND UPPER(BTRIM(gw.group_code)) = UPPER(v_grp)
        )
      )
    GROUP BY im.instrument_id
    UNION
    SELECT DISTINCT f.instrument_id AS inst_id, f.instrument_id AS inst_name
    FROM lis.cprr_period_fact f
    WHERE (v_grp = '' OR v_grp = '__UNGROUPED__')
      AND NULLIF(BTRIM(f.instrument_id), '') IS NOT NULL
      AND (v_per = '' OR f.periode = v_per)
      AND NOT EXISTS (
        SELECT 1 FROM lis.infinity_instrument_master m WHERE m.instrument_id = f.instrument_id
      )
  ) s
  WHERE s.inst_name IS NOT NULL
  ORDER BY s.inst_name ASC, s.inst_id ASC;
END
$function$;

-- ============================================================================
-- 1. Builder fact memelihara ringkasan per group
-- ============================================================================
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

  -- Ringkasan pra-agregat per group ikut dipelihara: kurangi kontribusi key lama.
  IF p_keys IS NULL THEN
    DELETE FROM lis.cprr_period_group_fact WHERE periode = v_per;
  ELSE
    PERFORM lis.fn_cprr_agg_group_delta(v_per, p_keys, -1);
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
  RETURN v_cnt;
END
$function$;
-- ============================================================================
-- 2. Reader by_group memakai ringkasan per group
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_by_group(p_periode character varying)
 RETURNS TABLE(group_code text, group_name text, vendor_name text, rerun_threshold_pct numeric, reportable_tests bigint, total_runs bigint, reagent_used numeric, total_rerun_count bigint, vendor_fault_rerun bigint, chargeable_rerun bigint, rerun_pct numeric, free_rerun_quota bigint, billable_excess_rerun bigint, total_billable_tests bigint, est_reportable_cost numeric, est_excess_rerun_cost numeric, est_total_billable_cost numeric, qc_cal_runs bigint, qc_cal_overhead_pct numeric, qc_overhead_warn_pct numeric, non_billable_excluded_runs bigint, matched_pct numeric, lock_status text, bar_number text, qc_runs bigint, cal_runs bigint, bottles_loaded bigint, bottles_discarded bigint, monthly_min_volume integer, min_volume_shortfall bigint, qc_overhead_alert boolean, contract_no text, ppn_mode text, est_ppn_amount numeric, est_grand_total_cost numeric)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
#variable_conflict use_column
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  RETURN QUERY
  WITH grp_agg AS (
    SELECT
      s.group_code AS g_code,
      s.group_name,
      s.vendor_name,
      COALESCE(g.rerun_threshold_pct, 5.00)::numeric(5,2) AS thr_pct,
      COALESCE(g.qc_overhead_warn_pct, 15.00)::numeric(5,2) AS qc_warn_pct,
      COALESCE(g.sort_order, 9999) AS sort_ord,
      s.reportable_tests,
      s.total_runs,
      s.reagent_used,
      s.total_rerun_count,
      s.vendor_fault_rerun,
      s.chargeable_rerun,
      s.reportable_cost,
      s.weighted_rerun_cost_num,
      s.legacy_qc_runs,
      s.legacy_cal_runs,
      s.non_billable_excluded_runs,
      s.matched_cnt
    FROM lis.cprr_period_group_fact s
    LEFT JOIN lis.infinity_instrument_group g
      ON UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(s.group_code))
    WHERE s.periode = p_periode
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
END
$function$;
-- ============================================================================
-- 3. Reader KPI memakai ringkasan saat tanpa filter alat
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_kpi(p_periode character varying, p_instrument text DEFAULT ''::text, p_group_code text DEFAULT ''::text)
 RETURNS TABLE(periode character varying, period_label text, simrs_total_orders bigint, simrs_mapped_orders bigint, total_reportable_tests bigint, total_runs bigint, total_reagent_used numeric, total_rerun_count bigint, overall_rerun_pct numeric, matched_tests bigint, unmatched_tests bigint, matched_pct numeric, rerun_threshold_pct numeric, vendor_fault_rerun bigint, chargeable_rerun_count bigint, free_rerun_quota bigint, billable_excess_rerun bigint, total_billable_tests bigint, est_reportable_cost numeric, est_excess_rerun_cost numeric, est_total_billable_cost numeric, qc_cal_runs bigint, qc_cal_overhead_pct numeric, non_billable_excluded_runs bigint, period_lock_status text, bar_number text, qc_runs bigint, cal_runs bigint, bottles_loaded bigint, bottles_discarded bigint, qc_overhead_warn_pct numeric, monthly_min_volume bigint, min_volume_shortfall bigint, contract_no text, contract_period text, ppn_mode text, ppn_pct numeric, est_ppn_amount numeric, est_grand_total_cost numeric, snapshot_hash text, is_from_snapshot boolean)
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

  RETURN QUERY
  WITH cfg AS (
    SELECT
      COALESCE(
        (SELECT g.rerun_threshold_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        5.00
      )::numeric(5,2) AS thr_pct,
      COALESCE(
        (SELECT g.qc_overhead_warn_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        15.00
      )::numeric(5,2) AS qc_warn_pct,
      CASE
        WHEN v_grp = '' THEN
          COALESCE((SELECT SUM(g.monthly_min_volume) FROM lis.infinity_instrument_group g WHERE g.is_active), 0)::bigint
        ELSE
          COALESCE(
            (SELECT g.monthly_min_volume::bigint FROM lis.infinity_instrument_group g
             WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
            0::bigint
          )
      END AS min_vol,
      COALESCE(
        (SELECT NULLIF(BTRIM(g.contract_no), '') FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        '-'
      )::text AS contract_no,
      COALESCE(
        (SELECT NULLIF(BTRIM(g.contract_period), '') FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        '-'
      )::text AS contract_period,
      COALESCE(
        (SELECT g.ppn_mode FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        'EXCLUDE_PPN'
      )::text AS ppn_mode,
      COALESCE(
        (SELECT g.ppn_pct FROM lis.infinity_instrument_group g
         WHERE UPPER(BTRIM(g.group_code)) = UPPER(v_grp) LIMIT 1),
        11.00
      )::numeric(5,2) AS ppn_pct
  ),
  lock_info AS (
    SELECT
      COALESCE(
        (
          SELECT l.status FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode
            AND l.group_code = COALESCE(NULLIF(BTRIM(UPPER(v_grp)), ''), '')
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
          WHERE l.periode = p_periode
            AND l.group_code = COALESCE(NULLIF(BTRIM(UPPER(v_grp)), ''), '')
            AND l.status = 'LOCKED'
          LIMIT 1
        ),
        (
          SELECT l.bar_number FROM lis.cprr_period_lock l
          WHERE l.periode = p_periode AND l.group_code = '' AND l.status = 'LOCKED'
          LIMIT 1
        ),
        '-'
      ) AS bar_no
  ),
  grp_rtests AS (
    SELECT DISTINCT itm.r_tests
    FROM lis.infinity_instrument_test_map itm
    JOIN lis.infinity_instrument_master im2 ON im2.instrument_id = itm.instrument_id
    JOIN lis.infinity_instrument_group g2 ON g2.id = im2.group_id
    WHERE v_grp <> ''
      AND v_grp <> '__UNGROUPED__'
      AND itm.is_active = true
      AND UPPER(BTRIM(g2.group_code)) = UPPER(v_grp)
    UNION
    SELECT DISTINCT f.r_tests
    FROM lis.cprr_period_fact f
    WHERE v_grp <> ''
      AND v_grp <> '__UNGROUPED__'
      AND f.periode = p_periode
      AND UPPER(BTRIM(f.group_code)) = UPPER(v_grp)
  ),
  simrs_kd AS (
    SELECT kd_tindakan, order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd(p_periode)
  ),
  simrs_scoped AS (
    SELECT s.kd_tindakan, s.order_cnt
    FROM simrs_kd s
    WHERE v_grp = ''
       OR v_grp = '__UNGROUPED__'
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
      f.r_order_tests,
      f.jum,
      f.is_multi_row,
      f.is_billable_reportable,
      f.is_qc_cal,
      f.is_legacy_cal,
      (f.reconcile_status = 'MATCHED') AS is_matched_ot,
      f.unit_cost,
      f.reagent_per_test AS r_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM lis.cprr_period_fact f
    WHERE v_inst <> ''
      AND f.periode = p_periode
      AND (
        (v_inst = '__MANUAL__' AND COALESCE(f.instrument_id, '') = '')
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
      i.r_order_tests,
      i.is_billable_reportable AS is_billable_ot,
      i.is_qc_cal AS is_qc_cal_ot,
      i.is_legacy_cal AS is_legacy_cal_ot,
      i.is_matched_ot,
      i.jum::bigint AS ot_runs,
      (i.jum * i.r_per_test)::numeric(14,3) AS ot_reagent_used,
      i.unit_cost,
      i.adjustment_type,
      i.exempt_rerun_qty
    FROM inf_filtered i
    WHERE NOT i.is_multi_row
  ),
  ot_multi AS (
    SELECT
      i.r_order_tests,
      BOOL_OR(i.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(i.is_qc_cal) AS is_qc_cal_ot,
      BOOL_OR(i.is_legacy_cal) AS is_legacy_cal_ot,
      BOOL_OR(i.is_matched_ot) AS is_matched_ot,
      SUM(i.jum)::bigint AS ot_runs,
      SUM(i.jum * i.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(i.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(i.adjustment_type) AS adjustment_type,
      MAX(i.exempt_rerun_qty) AS exempt_rerun_qty
    FROM inf_filtered i
    WHERE i.is_multi_row
    GROUP BY i.r_order_tests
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
  fact_agg AS (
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
  summary_agg AS (
    SELECT
      COALESCE(SUM(s.reportable_tests), 0)::bigint AS reportable_tests,
      COALESCE(SUM(s.total_runs), 0)::bigint AS runs,
      COALESCE(SUM(s.reagent_used), 0)::numeric(14,3) AS reagent_used,
      COALESCE(SUM(s.total_rerun_count), 0)::bigint AS raw_rerun_cnt,
      COALESCE(SUM(s.vendor_fault_rerun), 0)::bigint AS vendor_fault_cnt,
      COALESCE(SUM(s.chargeable_rerun), 0)::bigint AS chargeable_rerun_cnt,
      COALESCE(SUM(s.matched_cnt), 0)::bigint AS matched_cnt,
      GREATEST(COALESCE(SUM(s.reportable_tests), 0) - COALESCE(SUM(s.matched_cnt), 0), 0)::bigint AS unmatched_cnt,
      COALESCE(SUM(s.reportable_cost), 0)::numeric(14,2) AS reportable_cost,
      COALESCE(SUM(s.weighted_rerun_cost_num), 0)::numeric(18,4) AS weighted_rerun_cost_num,
      COALESCE(SUM(s.legacy_qc_runs), 0)::bigint AS legacy_qc_runs_cnt,
      COALESCE(SUM(s.legacy_cal_runs), 0)::bigint AS legacy_cal_runs_cnt,
      COALESCE(SUM(s.non_billable_excluded_runs), 0)::bigint AS non_billable_runs_cnt
    FROM lis.cprr_period_group_fact s
    WHERE v_inst = ''
      AND s.periode = p_periode
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND s.group_code = '__UNGROUPED__')
        OR UPPER(BTRIM(s.group_code)) = UPPER(v_grp)
      )
  ),
  inf_agg AS (
    SELECT
      (fa.reportable_tests + sa.reportable_tests)::bigint AS reportable_tests,
      (fa.runs + sa.runs)::bigint AS runs,
      (fa.reagent_used + sa.reagent_used)::numeric(14,3) AS reagent_used,
      (fa.raw_rerun_cnt + sa.raw_rerun_cnt)::bigint AS raw_rerun_cnt,
      (fa.vendor_fault_cnt + sa.vendor_fault_cnt)::bigint AS vendor_fault_cnt,
      (fa.chargeable_rerun_cnt + sa.chargeable_rerun_cnt)::bigint AS chargeable_rerun_cnt,
      (fa.matched_cnt + sa.matched_cnt)::bigint AS matched_cnt,
      (fa.unmatched_cnt + sa.unmatched_cnt)::bigint AS unmatched_cnt,
      (fa.reportable_cost + sa.reportable_cost)::numeric(14,2) AS reportable_cost,
      (fa.weighted_rerun_cost_num + sa.weighted_rerun_cost_num)::numeric(18,4) AS weighted_rerun_cost_num,
      (fa.legacy_qc_runs_cnt + sa.legacy_qc_runs_cnt)::bigint AS legacy_qc_runs_cnt,
      (fa.legacy_cal_runs_cnt + sa.legacy_cal_runs_cnt)::bigint AS legacy_cal_runs_cnt,
      (fa.non_billable_runs_cnt + sa.non_billable_runs_cnt)::bigint AS non_billable_runs_cnt
    FROM fact_agg fa
    CROSS JOIN summary_agg sa
  ),
  native_qc_agg AS (
    SELECT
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
  ),
  bottle_agg AS (
    SELECT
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
    li.lock_status::text AS period_lock_status,
    li.bar_no::text AS bar_number,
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
END
$function$;
-- ============================================================================
-- 4. fn_simrs_monthly_orders_by_kd: predikat cocok partial index
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_simrs_monthly_orders_by_kd(p_periode character varying)
 RETURNS TABLE(kd_tindakan character varying, order_cnt bigint)
 LANGUAGE plpgsql
 STABLE
 SET work_mem TO '64MB'
AS $function$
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
    WHERE LEFT(wh.tanggal_terima, 7) = v_ym
       OR SUBSTRING(wh.tanggal_terima FROM 4 FOR 7) = v_my
  ),
  hdr_bounds AS (
    SELECT MIN(mh.no_pendaftaran) AS min_k, MAX(mh.no_pendaftaran) AS max_k
    FROM month_headers mh
  ),
  wt_month AS (
    SELECT wt.no_pendaftaran, BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM lis.worklist_tindakan wt
    WHERE wt.tgl_tindakan >= v_start
      AND wt.tgl_tindakan < v_end
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
    UNION ALL
    SELECT wt.no_pendaftaran, BTRIM(wt.kd_tindakan)::varchar(20) AS kd
    FROM month_headers mh
    JOIN hdr_bounds hb
      ON hb.min_k IS NOT NULL
    JOIN lis.worklist_tindakan wt
      ON wt.no_pendaftaran = mh.no_pendaftaran
     AND wt.no_pendaftaran >= hb.min_k
     AND wt.no_pendaftaran <= hb.max_k
    WHERE wt.tgl_tindakan IS NULL
      AND NULLIF(BTRIM(wt.kd_tindakan), '') IS NOT NULL
  ),
  batal_keys AS (
    SELECT DISTINCT v.k AS no_pendaftaran
    FROM lis.order_header oh
    CROSS JOIN LATERAL (VALUES (oh.host_nomor), (oh.nomor)) v(k)
    WHERE oh.flgbatal = 'Y'
      AND v.k IS NOT NULL
  ),
  rujuk_pairs AS (
    SELECT DISTINCT v.k AS no_pendaftaran, UPPER(BTRIM(od.test_kode)) AS kd_upper
    FROM lis.order_detail od
    JOIN lis.order_header oh ON oh.id = od.header_id
    CROSS JOIN LATERAL (VALUES (oh.host_nomor), (oh.nomor)) v(k)
    WHERE od.flg_rujuk = 'Y'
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
$function$;
CREATE OR REPLACE FUNCTION lis.trg_inf_recap_cprr_helper_trunc()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  TRUNCATE TABLE lis.cprr_multi_period_rot, lis.cprr_multi_row_rot;
  DELETE FROM lis.cprr_period_fact;
  DELETE FROM lis.cprr_period_group_fact;
  DELETE FROM lis.cprr_period_dirty;
  UPDATE lis.cprr_period_state SET fact_stale = true, fact_rows = 0;
  RETURN NULL;
END
$fn$;

-- ============================================================================
-- Indeks pendukung fn_simrs_monthly_orders_by_kd
-- Dibuat CONCURRENTLY di bagian akhir file, di luar transaksi.
-- ============================================================================

-- ============================================================================
-- Backfill ringkasan per group dari fact (single-pass, idempotent)
-- ============================================================================
DELETE FROM lis.cprr_period_group_fact;

SET LOCAL work_mem = '256MB';

INSERT INTO lis.cprr_period_group_fact (
  periode, group_code, group_name, vendor_name, ot_count,
  reportable_tests, total_runs, reagent_used, total_rerun_count, vendor_fault_rerun,
  chargeable_rerun, reportable_cost, weighted_rerun_cost_num,
  legacy_qc_runs, legacy_cal_runs, non_billable_excluded_runs, matched_cnt
)
WITH base AS (
  SELECT
    f.periode,
    COALESCE(NULLIF(BTRIM(f.group_code), ''), '__UNGROUPED__') AS g_code,
    f.group_name,
    f.vendor_name,
    f.r_order_tests,
    f.jum,
    f.is_multi_row,
    f.is_billable_reportable,
    f.is_qc_cal,
    f.is_legacy_cal,
    (f.reconcile_status = 'MATCHED') AS is_matched_ot,
    f.unit_cost,
    f.reagent_per_test AS r_per_test,
    f.adjustment_type,
    f.exempt_rerun_qty
  FROM lis.cprr_period_fact f
),
ot_single AS (
  SELECT
    b.periode, b.g_code, b.r_order_tests,
    b.is_billable_reportable AS is_billable_ot,
    b.is_qc_cal AS is_qc_cal_ot,
    b.is_legacy_cal AS is_legacy_cal_ot,
    b.is_matched_ot,
    b.group_name, b.vendor_name,
    b.jum::bigint AS ot_runs,
    (b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
    b.unit_cost, b.adjustment_type, b.exempt_rerun_qty
  FROM base b
  WHERE NOT b.is_multi_row
),
ot_multi AS (
  SELECT
    b.periode, b.g_code, b.r_order_tests,
    BOOL_OR(b.is_billable_reportable) AS is_billable_ot,
    BOOL_OR(b.is_qc_cal) AS is_qc_cal_ot,
    BOOL_OR(b.is_legacy_cal) AS is_legacy_cal_ot,
    BOOL_OR(b.is_matched_ot) AS is_matched_ot,
    MIN(b.group_name) AS group_name,
    MIN(b.vendor_name) AS vendor_name,
    SUM(b.jum)::bigint AS ot_runs,
    SUM(b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
    MAX(b.unit_cost)::numeric(14,2) AS unit_cost,
    MAX(b.adjustment_type) AS adjustment_type,
    MAX(b.exempt_rerun_qty) AS exempt_rerun_qty
  FROM base b
  WHERE b.is_multi_row
  GROUP BY b.periode, b.g_code, b.r_order_tests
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
  SELECT c.*, GREATEST(c.raw_rerun - c.vendor_fault_rr, 0)::bigint AS chargeable_rr
  FROM ot_calc c
),
agg AS (
  SELECT
    f.periode,
    f.g_code,
    MIN(f.group_name) AS group_name,
    MIN(f.vendor_name) AS vendor_name,
    COUNT(*)::bigint AS ot_count,
    COUNT(*) FILTER (WHERE f.is_billable_ot)::bigint AS reportable_tests,
    COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_billable_ot), 0)::bigint AS total_runs,
    COALESCE(SUM(f.ot_reagent_used) FILTER (WHERE f.is_billable_ot), 0)::numeric(18,3) AS reagent_used,
    COALESCE(SUM(f.raw_rerun), 0)::bigint AS total_rerun_count,
    COALESCE(SUM(f.vendor_fault_rr), 0)::bigint AS vendor_fault_rerun,
    COALESCE(SUM(f.chargeable_rr), 0)::bigint AS chargeable_rerun,
    COALESCE(SUM(f.unit_cost) FILTER (WHERE f.is_billable_ot), 0)::numeric(20,2) AS reportable_cost,
    COALESCE(SUM(f.chargeable_rr * f.unit_cost), 0)::numeric(24,4) AS weighted_rerun_cost_num,
    COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND NOT f.is_legacy_cal_ot), 0)::bigint AS legacy_qc_runs,
    COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot AND f.is_legacy_cal_ot), 0)::bigint AS legacy_cal_runs,
    COALESCE(SUM(f.ot_runs) FILTER (WHERE NOT f.is_billable_ot AND NOT f.is_qc_cal_ot), 0)::bigint AS non_billable_excluded_runs,
    COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_cnt
  FROM ot_final f
  GROUP BY f.periode, f.g_code
)
SELECT
  a.periode, a.g_code, a.group_name, a.vendor_name, a.ot_count,
  a.reportable_tests, a.total_runs, a.reagent_used, a.total_rerun_count, a.vendor_fault_rerun,
  a.chargeable_rerun, a.reportable_cost, a.weighted_rerun_cost_num,
  a.legacy_qc_runs, a.legacy_cal_runs, a.non_billable_excluded_runs, a.matched_cnt
FROM agg a;

-- ============================================================================
-- Ownership, grants, analyze
-- ============================================================================
ALTER TABLE lis.cprr_period_group_fact OWNER TO lis_owner;
GRANT SELECT ON TABLE lis.cprr_period_group_fact TO lis_app;

ALTER FUNCTION lis.fn_cprr_agg_group_delta(varchar, text[], integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_build_rows(varchar, text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd(varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_instrument_options(text, varchar) OWNER TO lis_owner;
GRANT EXECUTE ON FUNCTION
  lis.fn_cprr_monthly_kpi(varchar, text, text),
  lis.fn_cprr_monthly_by_group(varchar),
  lis.fn_cprr_instrument_options(text, varchar),
  lis.fn_cprr_agg_group_delta(varchar, text[], integer),
  lis.fn_simrs_monthly_orders_by_kd(varchar)
TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_cprr_monthly_kpi_effective(varchar, text, text) TO lis_app;

ANALYZE lis.cprr_period_group_fact;
ANALYZE lis.worklist_tindakan;

COMMIT;

-- ---------------------------------------------------------------------------
-- Index parsial dibuat di luar transaksi (CONCURRENTLY) agar worklist_tindakan
-- tidak terkunci tulis di production. Di SQL editor GUI, jalankan statement
-- ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_worklist_tindakan_tgl_null
  ON lis.worklist_tindakan (no_pendaftaran, kd_tindakan)
  WHERE tgl_tindakan IS NULL;
