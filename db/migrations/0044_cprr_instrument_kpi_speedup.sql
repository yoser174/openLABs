
-- ============================================================================
-- 0044: percepat daftar pilihan Alat (instrumen) dan query KPI SIMRS.
--   - tabel pra-agregat instrumen per periode (termasuk baris multi-row)
--   - KPI: precompute mapping kode tes aktif sekali, hindari EXISTS berulang
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

CREATE TABLE IF NOT EXISTS lis.cprr_period_instrument_fact (
  periode varchar(6) NOT NULL,
  instrument_id text NOT NULL,
  row_count bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (periode, instrument_id)
);
ALTER TABLE lis.cprr_period_instrument_fact OWNER TO lis_owner;

CREATE OR REPLACE FUNCTION lis.fn_cprr_agg_instrument_delta(
  p_periode varchar(6), p_keys text[], p_sign integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET work_mem TO '64MB'
AS $fn$
BEGIN
  WITH agg AS (
    SELECT
      f.instrument_id,
      COUNT(*)::bigint AS row_count
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND NULLIF(BTRIM(f.instrument_id), '') IS NOT NULL
      AND (p_keys IS NULL OR f.r_order_tests = ANY (p_keys))
    GROUP BY f.instrument_id
  )
  INSERT INTO lis.cprr_period_instrument_fact (periode, instrument_id, row_count)
  SELECT p_periode, instrument_id, row_count
  FROM agg
  ON CONFLICT (periode, instrument_id)
  DO UPDATE SET
    row_count = cprr_period_instrument_fact.row_count + p_sign * EXCLUDED.row_count;

  DELETE FROM lis.cprr_period_instrument_fact
  WHERE periode = p_periode
    AND row_count = 0;
END
$fn$;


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

  -- Ringkasan pra-agregat per group/reagen/detail/qc/instrumen ikut dipelihara.
  IF p_keys IS NULL THEN
    DELETE FROM lis.cprr_period_group_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_reagent_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_detail_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_qc_patient_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_instrument_fact WHERE periode = v_per;
  ELSE
    PERFORM lis.fn_cprr_agg_group_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_reagent_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_detail_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_qc_patient_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_instrument_delta(v_per, p_keys, -1);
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
  PERFORM lis.fn_cprr_agg_qc_patient_delta(v_per, p_keys, 1);
  PERFORM lis.fn_cprr_agg_instrument_delta(v_per, p_keys, 1);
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
  DELETE FROM lis.cprr_period_qc_patient_fact;
  DELETE FROM lis.cprr_period_instrument_fact;
  DELETE FROM lis.cprr_period_dirty;
  UPDATE lis.cprr_period_state SET fact_stale = true, fact_rows = 0;
  RETURN NULL;
END
$function$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_instrument_options(p_group_code text, p_periode character varying DEFAULT ''::character varying)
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
    SELECT DISTINCT s.instrument_id AS inst_id, s.instrument_id AS inst_name
    FROM lis.cprr_period_instrument_fact s
    WHERE (v_grp = '' OR v_grp = '__UNGROUPED__')
      AND s.row_count > 0
      AND (v_per = '' OR s.periode = v_per)
      AND NOT EXISTS (
        SELECT 1 FROM lis.infinity_instrument_master m WHERE m.instrument_id = s.instrument_id
      )
  ) s
  WHERE s.inst_name IS NOT NULL
  ORDER BY s.inst_name ASC, s.inst_id ASC;
END
$function$;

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
  test_kode_map AS (
    SELECT DISTINCT
      UPPER(BTRIM(t.kode)) AS kd_upper,
      m.r_tests
    FROM lis.test t
    JOIN lis.test_infinity_map m
      ON m.test_id = t.id
     AND m.status = 'ACTIVE'
    WHERE t.aktif = 'Y'
      AND NULLIF(BTRIM(t.kode), '') IS NOT NULL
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
    SELECT DISTINCT rf.r_tests
    FROM lis.cprr_period_reagent_fact rf
    WHERE v_grp <> ''
      AND v_grp <> '__UNGROUPED__'
      AND rf.periode = p_periode
      AND rf.row_count > 0
      AND UPPER(BTRIM(rf.group_code)) = UPPER(v_grp)
    UNION
    SELECT DISTINCT f.r_tests
    FROM lis.cprr_period_fact f
    WHERE v_grp <> ''
      AND v_grp <> '__UNGROUPED__'
      AND f.periode = p_periode
      AND f.is_multi_row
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
         FROM test_kode_map km
         JOIN grp_rtests gr ON gr.r_tests = km.r_tests
         WHERE km.kd_upper = UPPER(BTRIM(s.kd_tindakan))
       )
  ),
  simrs_agg AS (
    SELECT
      COALESCE(SUM(s.order_cnt), 0)::bigint AS total_orders,
      COALESCE(SUM(s.order_cnt) FILTER (WHERE km.kd_upper IS NOT NULL), 0)::bigint AS mapped_orders
    FROM simrs_scoped s
    LEFT JOIN (
      SELECT DISTINCT kd_upper FROM test_kode_map
    ) km ON km.kd_upper = UPPER(BTRIM(s.kd_tindakan))
  ),
  inst_match_pairs AS (
    SELECT DISTINCT s.instrument_id AS inst_id, s.instrument_name AS inst_name
    FROM lis.cprr_period_reagent_fact s
    WHERE v_inst <> ''
      AND s.periode = p_periode
      AND s.row_count > 0
      AND (
        (v_inst = '__MANUAL__' AND s.instrument_id = '')
        OR s.instrument_id = v_inst
        OR s.instrument_name ILIKE ('%' || v_inst || '%')
      )
    UNION
    SELECT DISTINCT f.instrument_id AS inst_id, COALESCE(f.instrument_name, '') AS inst_name
    FROM lis.cprr_period_fact f
    WHERE v_inst <> ''
      AND f.periode = p_periode
      AND f.is_multi_row
      AND (
        (v_inst = '__MANUAL__' AND f.instrument_id = '')
        OR f.instrument_id = v_inst
        OR f.instrument_name ILIKE ('%' || v_inst || '%')
      )
  ),
  inf_filtered AS (
    SELECT
      f.r_order_tests,
      f.jum,
      f.is_multi_row,
      f.is_billable_reportable,
      f.is_qc_cal,
      f.is_legacy_cal,
      f.is_matched_ot,
      f.unit_cost,
      f.r_per_test,
      f.adjustment_type,
      f.exempt_rerun_qty
    FROM inst_match_pairs mp
    CROSS JOIN LATERAL (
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
        AND f.instrument_id = mp.inst_id
        AND COALESCE(f.instrument_name, '') = mp.inst_name
        AND (
          v_grp = ''
          OR (v_grp = '__UNGROUPED__' AND f.group_code = '')
          OR UPPER(BTRIM(f.group_code)) = UPPER(v_grp)
        )
      OFFSET 0
    ) f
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


-- Backfill pra-agregat instrumen (single-pass, bukan loop per periode)
DELETE FROM lis.cprr_period_instrument_fact;

SET LOCAL work_mem = '256MB';

INSERT INTO lis.cprr_period_instrument_fact (periode, instrument_id, row_count)
SELECT
  f.periode,
  f.instrument_id,
  COUNT(*)::bigint AS row_count
FROM lis.cprr_period_fact f
WHERE NULLIF(BTRIM(f.instrument_id), '') IS NOT NULL
GROUP BY f.periode, f.instrument_id;

-- Ownership, grants, analyze
ALTER TABLE lis.cprr_period_instrument_fact OWNER TO lis_owner;
GRANT SELECT ON TABLE lis.cprr_period_instrument_fact TO lis_app;

ALTER FUNCTION lis.fn_cprr_agg_instrument_delta(varchar, text[], integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_instrument_options(text, varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_build_rows(varchar, text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;

GRANT EXECUTE ON FUNCTION
  lis.fn_cprr_agg_instrument_delta(varchar, text[], integer),
  lis.fn_cprr_instrument_options(text, varchar),
  lis.fn_cprr_monthly_kpi(varchar, text, text)
TO lis_app;

ANALYZE lis.cprr_period_instrument_fact;

COMMIT;
