-- 0028_cprr_governance_bpk_fairness.sql
-- Penguatan Tata Kelola, Legal Kontrak KSO, Panel/Manual Kit Guard,
-- Frozen Immutable BAR Snapshot, dan Audit Trail BPK-Proof.
-- Bersifat idempotent & transaksional.

BEGIN;

-- ============================================================================
-- 1. Pengayaan Master Test (B1 Manual Kit, B2 Panel Billing Mode, C4 Tes/Botol)
-- ============================================================================
ALTER TABLE lis.infinity_test_master
  ADD COLUMN IF NOT EXISTS is_manual_kit      boolean     NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS panel_billing_mode varchar(24) NOT NULL DEFAULT 'PER_TEST',
  ADD COLUMN IF NOT EXISTS panel_group_code   varchar(40),
  ADD COLUMN IF NOT EXISTS tests_per_bottle   integer     NOT NULL DEFAULT 0;

ALTER TABLE lis.infinity_test_master
  DROP CONSTRAINT IF EXISTS chk_inf_test_panel_mode,
  DROP CONSTRAINT IF EXISTS chk_inf_test_per_bottle;

ALTER TABLE lis.infinity_test_master
  ADD CONSTRAINT chk_inf_test_panel_mode
    CHECK (panel_billing_mode IN ('PER_TEST', 'PANEL_ANCHOR', 'PANEL_MEMBER_INCLUDED')),
  ADD CONSTRAINT chk_inf_test_per_bottle
    CHECK (tests_per_bottle >= 0);

-- ============================================================================
-- 2. Pengayaan Group / Kontrak KSO (D2 PKS No, Masa Berlaku, Skema PPN)
-- ============================================================================
ALTER TABLE lis.infinity_instrument_group
  ADD COLUMN IF NOT EXISTS contract_no     varchar(80),
  ADD COLUMN IF NOT EXISTS contract_period varchar(80),
  ADD COLUMN IF NOT EXISTS ppn_mode        varchar(20)  NOT NULL DEFAULT 'EXCLUDE_PPN',
  ADD COLUMN IF NOT EXISTS ppn_pct         numeric(5,2) NOT NULL DEFAULT 11.00;

ALTER TABLE lis.infinity_instrument_group
  DROP CONSTRAINT IF EXISTS chk_inf_grp_ppn_mode,
  DROP CONSTRAINT IF EXISTS chk_inf_grp_ppn_pct;

ALTER TABLE lis.infinity_instrument_group
  ADD CONSTRAINT chk_inf_grp_ppn_mode
    CHECK (ppn_mode IN ('EXCLUDE_PPN', 'INCLUDE_PPN', 'EXEMPT_PPN')),
  ADD CONSTRAINT chk_inf_grp_ppn_pct
    CHECK (ppn_pct >= 0 AND ppn_pct <= 100);

-- ============================================================================
-- 3. Kolom Snapshot Lengkap & Hash Integritas pada cprr_period_lock (B3)
-- ============================================================================
ALTER TABLE lis.cprr_period_lock
  ADD COLUMN IF NOT EXISTS group_json    jsonb       NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS detail_json   jsonb       NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS snapshot_hash varchar(64);

-- ============================================================================
-- 4. Append-Only Audit Log Tata Kelola BPK / SPI (C2 + D1)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.cprr_audit_log (
  id               bigserial   PRIMARY KEY,
  event_time       timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  periode          varchar(6)  NOT NULL,
  group_code       varchar(30) NOT NULL DEFAULT '',
  r_order_tests    text,
  action_type      varchar(24) NOT NULL CHECK (
    action_type IN ('ADJ_SET', 'ADJ_CLEAR', 'BAR_LOCK', 'BAR_UNLOCK')
  ),
  actor            varchar(80) NOT NULL,
  actor_profile_id integer,
  ticket_ref       varchar(80),
  reason           text,
  old_payload      jsonb,
  new_payload      jsonb
);

CREATE INDEX IF NOT EXISTS ix_cprr_audit_log_periode_time
  ON lis.cprr_audit_log (periode, event_time DESC);

CREATE INDEX IF NOT EXISTS ix_cprr_audit_log_action_time
  ON lis.cprr_audit_log (action_type, event_time DESC);

-- ============================================================================
-- 5. Recreate v_infinity_recap_reconcile (Guard Manual Tanpa Alat & Panel Member)
-- ============================================================================
DROP VIEW IF EXISTS lis.v_infinity_recap_summary_by_tindakan;
DROP VIEW IF EXISTS lis.v_infinity_recap_reconcile;

CREATE VIEW lis.v_infinity_recap_reconcile AS
WITH recap_enriched AS (
  SELECT
    r.*,
    COALESCE(im.is_calculated, false) AS is_calculated,
    (COALESCE(im.is_billable, true) AND NOT COALESCE(im.is_calculated, false)) AS is_billable_master,
    COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost,
    COALESCE(im.is_manual_kit, false) AS is_manual_kit,
    COALESCE(im.panel_billing_mode, 'PER_TEST')::varchar(24) AS panel_billing_mode,
    im.panel_group_code,
    SUM(r.jum) OVER (PARTITION BY r.periode, r.r_order_tests)::bigint AS ot_period_runs,
    EXISTS (
      SELECT 1
      FROM lis.infinity_test_recap prev
      WHERE prev.r_order_tests = r.r_order_tests
        AND prev.periode < r.periode
        AND prev.sample_class = 'PATIENT'
        AND COALESCE(prev.has_validated, true) = true
    ) AS already_billed_prev_period,
    adj.adjustment_type,
    COALESCE(adj.exempt_rerun_qty, 0) AS exempt_rerun_qty,
    adj.reason AS adjustment_reason,
    adj.ticket_ref
  FROM lis.infinity_test_recap r
  LEFT JOIN lis.infinity_test_master im
    ON im.r_tests = r.r_tests
  LEFT JOIN lis.cprr_reconcile_adjustment adj
    ON adj.periode = r.periode
   AND adj.r_order_tests = r.r_order_tests
)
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
  GREATEST(r.ot_period_runs - 1, 0)::bigint AS rerun_count,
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
    WHEN r.panel_billing_mode = 'PANEL_MEMBER_INCLUDED' THEN 'PANEL_INCLUDED'
    WHEN NOT r.is_billable_master THEN 'NON_BILLABLE_CALC'
    WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
      AND r.jum > 0
      AND COALESCE(r.manual_runs, 0) >= r.jum
      AND NOT r.is_manual_kit
      AND COALESCE(r.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      THEN 'MANUAL_NO_INSTRUMENT'
    WHEN r.already_billed_prev_period THEN 'DUPLICATE_PREV_PERIOD'
    WHEN COALESCE(r.has_validated, true) = false THEN 'UNVALIDATED_NO_RESULT'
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
  COALESCE(NULLIF(BTRIM(r.work_unit), ''), 'Tanpa WorkUnit') AS work_unit_label,
  r.validated_runs,
  r.has_validated,
  r.rerun_flag_runs,
  r.sample_class,
  r.val_date,
  r.flag_codes,
  r.is_calculated,
  r.is_billable_master,
  r.unit_cost,
  r.already_billed_prev_period,
  CASE
    WHEN r.sample_class <> 'PATIENT' THEN false
    WHEN r.panel_billing_mode = 'PANEL_MEMBER_INCLUDED' THEN false
    WHEN NOT r.is_billable_master THEN false
    WHEN r.already_billed_prev_period THEN false
    WHEN r.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
    WHEN r.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
    WHEN COALESCE(BTRIM(r.instrument_id), '') = ''
      AND r.jum > 0
      AND COALESCE(r.manual_runs, 0) >= r.jum
      AND NOT r.is_manual_kit THEN false
    ELSE COALESCE(r.has_validated, true)
  END AS is_billable_reportable,
  r.adjustment_type,
  r.exempt_rerun_qty,
  r.adjustment_reason,
  r.ticket_ref,
  r.module_id,
  r.dilution_runs,
  r.manual_runs,
  r.reagent_lot,
  r.is_stat,
  r.is_manual_kit,
  r.panel_billing_mode,
  r.panel_group_code
FROM recap_enriched r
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

CREATE VIEW lis.v_infinity_recap_summary_by_tindakan AS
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
  COUNT(DISTINCT r_order_tests) FILTER (WHERE is_billable_reportable)::bigint AS total_order_tests,
  COUNT(DISTINCT ext_sample_id) FILTER (WHERE is_billable_reportable)::bigint AS total_samples,
  COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)::bigint AS total_jum,
  GREATEST(
    COALESCE(SUM(jum) FILTER (WHERE is_billable_reportable), 0)
    - COUNT(DISTINCT r_order_tests) FILTER (WHERE is_billable_reportable),
    0
  )::bigint AS total_rerun
FROM lis.v_infinity_recap_reconcile
GROUP BY
  periode, reconcile_status, group_code, group_name, vendor_name,
  instrument_id, instrument_name, kd_tindakan, nm_tindakan, r_tests, test_name;

-- ============================================================================
-- 6. Drop fungsi yang signature output/argumennya diperluas
-- ============================================================================
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi_effective(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent_effective(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_detail_effective(varchar, text, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_group(varchar);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_lock_period(varchar, text, text, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_lock_period(varchar, text, text, text, text, text, integer);
DROP FUNCTION IF EXISTS lis.fn_cprr_unlock_period(varchar, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_unlock_period(varchar, text, text, text, integer);
DROP FUNCTION IF EXISTS lis.fn_cprr_apply_adjustment(varchar, text, text, integer, text, text, text, integer);

-- ============================================================================
-- 7. fn_cprr_monthly_kpi (Live: Min Vol Shortfall, QC Warn, PKS, PPN)
-- ============================================================================
CREATE FUNCTION lis.fn_cprr_monthly_kpi(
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
  grp_rtests AS (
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
      v.sample_class,
      v.is_billable_reportable,
      v.adjustment_type,
      v.exempt_rerun_qty,
      v.unit_cost,
      CASE
        WHEN v.is_calculated THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test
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
  ot_agg AS (
    SELECT
      f.r_order_tests,
      BOOL_OR(f.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(f.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      BOOL_OR(f.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      BOOL_OR(f.reconcile_status = 'MATCHED') AS is_matched_ot,
      SUM(f.jum)::bigint AS ot_runs,
      SUM(f.jum * f.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(f.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(f.adjustment_type) AS adjustment_type,
      MAX(f.exempt_rerun_qty) AS exempt_rerun_qty
    FROM inf_filtered f
    GROUP BY f.r_order_tests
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
-- 8. fn_cprr_monthly_by_group (Min Vol Shortfall, QC Alert, PKS, PPN)
-- ============================================================================
CREATE FUNCTION lis.fn_cprr_monthly_by_group(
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
AS $fn$
  WITH base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(v.group_code), ''), '__UNGROUPED__') AS g_code,
      v.group_name,
      v.vendor_name,
      COALESCE(g.rerun_threshold_pct, 5.00)::numeric(5,2) AS thr_pct,
      COALESCE(g.qc_overhead_warn_pct, 15.00)::numeric(5,2) AS qc_warn_pct,
      COALESCE(g.sort_order, 9999) AS sort_ord,
      v.r_order_tests,
      v.reconcile_status,
      v.jum,
      v.sample_class,
      v.is_billable_reportable,
      v.adjustment_type,
      v.exempt_rerun_qty,
      v.unit_cost,
      CASE
        WHEN v.is_calculated THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test
    FROM lis.v_infinity_recap_reconcile v
    LEFT JOIN lis.infinity_test_master im
      ON im.r_tests = v.r_tests
    LEFT JOIN lis.infinity_instrument_group g
      ON UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(v.group_code))
    WHERE v.periode = p_periode
  ),
  ot_grp AS (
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
      BOOL_OR(b.reconcile_status = 'MATCHED') AS is_matched_ot,
      SUM(b.jum)::bigint AS ot_runs,
      SUM(b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(b.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(b.adjustment_type) AS adjustment_type,
      MAX(b.exempt_rerun_qty) AS exempt_rerun_qty
    FROM base b
    GROUP BY b.g_code, b.r_order_tests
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
-- 9. fn_cprr_monthly_qc_cal_detail (Plus Kapasitas Tes/Botol & Yield %)
-- ============================================================================
CREATE FUNCTION lis.fn_cprr_monthly_qc_cal_detail(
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
AS $fn$
  WITH qc_agg AS (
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
      COALESCE(v.instrument_id, '') AS instrument_id,
      COALESCE(v.module_id, '') AS module_id,
      v.r_tests,
      COALESCE(SUM(v.jum) FILTER (WHERE v.sample_class = 'PATIENT'), 0)::bigint AS patient_runs
    FROM lis.v_infinity_recap_reconcile v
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
    GROUP BY COALESCE(v.instrument_id, ''), COALESCE(v.module_id, ''), v.r_tests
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
-- 10. Effective Reader Functions (B3: Cetak Ulang Periode LOCKED Membaca Snapshot)
-- ============================================================================
CREATE FUNCTION lis.fn_cprr_monthly_kpi_effective(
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
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
  v_grp  text := COALESCE(NULLIF(BTRIM(UPPER(COALESCE(p_group_code, ''))), ''), '');
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_lock RECORD;
BEGIN
  IF v_inst = '' THEN
    SELECT l.bar_number, l.kpi_json, l.snapshot_hash
      INTO v_lock
    FROM lis.cprr_period_lock l
    WHERE l.periode = p_periode
      AND l.group_code = v_grp
      AND l.status = 'LOCKED'
      AND l.kpi_json IS NOT NULL
      AND l.kpi_json <> '{}'::jsonb
    LIMIT 1;

    IF FOUND THEN
      RETURN QUERY
      SELECT
        COALESCE(s.periode, p_periode)::varchar(6),
        COALESCE(s.period_label, lis.fn_period_label_id(p_periode)),
        COALESCE(s.simrs_total_orders, 0)::bigint,
        COALESCE(s.simrs_mapped_orders, 0)::bigint,
        COALESCE(s.total_reportable_tests, 0)::bigint,
        COALESCE(s.total_runs, 0)::bigint,
        COALESCE(s.total_reagent_used, 0.000)::numeric,
        COALESCE(s.total_rerun_count, 0)::bigint,
        COALESCE(s.overall_rerun_pct, 0.00)::numeric,
        COALESCE(s.matched_tests, 0)::bigint,
        COALESCE(s.unmatched_tests, 0)::bigint,
        COALESCE(s.matched_pct, 0.00)::numeric,
        COALESCE(s.rerun_threshold_pct, 5.00)::numeric,
        COALESCE(s.vendor_fault_rerun, 0)::bigint,
        COALESCE(s.chargeable_rerun_count, 0)::bigint,
        COALESCE(s.free_rerun_quota, 0)::bigint,
        COALESCE(s.billable_excess_rerun, 0)::bigint,
        COALESCE(s.total_billable_tests, 0)::bigint,
        COALESCE(s.est_reportable_cost, 0.00)::numeric,
        COALESCE(s.est_excess_rerun_cost, 0.00)::numeric,
        COALESCE(s.est_total_billable_cost, 0.00)::numeric,
        COALESCE(s.qc_cal_runs, 0)::bigint,
        COALESCE(s.qc_cal_overhead_pct, 0.00)::numeric,
        COALESCE(s.non_billable_excluded_runs, 0)::bigint,
        'LOCKED'::text,
        COALESCE(v_lock.bar_number, '-')::text,
        COALESCE(s.qc_runs, 0)::bigint,
        COALESCE(s.cal_runs, 0)::bigint,
        COALESCE(s.bottles_loaded, 0)::bigint,
        COALESCE(s.bottles_discarded, 0)::bigint,
        COALESCE(s.qc_overhead_warn_pct, 15.00)::numeric,
        COALESCE(s.monthly_min_volume, 0)::bigint,
        COALESCE(s.min_volume_shortfall, 0)::bigint,
        COALESCE(s.contract_no, '-')::text,
        COALESCE(s.contract_period, '-')::text,
        COALESCE(s.ppn_mode, 'EXCLUDE_PPN')::text,
        COALESCE(s.ppn_pct, 11.00)::numeric,
        COALESCE(s.est_ppn_amount, 0.00)::numeric,
        COALESCE(s.est_grand_total_cost, COALESCE(s.est_total_billable_cost, 0.00))::numeric,
        v_lock.snapshot_hash::text,
        true
      FROM jsonb_to_record(v_lock.kpi_json) AS s(
        periode varchar(6),
        period_label text,
        simrs_total_orders bigint,
        simrs_mapped_orders bigint,
        total_reportable_tests bigint,
        total_runs bigint,
        total_reagent_used numeric,
        total_rerun_count bigint,
        overall_rerun_pct numeric,
        matched_tests bigint,
        unmatched_tests bigint,
        matched_pct numeric,
        rerun_threshold_pct numeric,
        vendor_fault_rerun bigint,
        chargeable_rerun_count bigint,
        free_rerun_quota bigint,
        billable_excess_rerun bigint,
        total_billable_tests bigint,
        est_reportable_cost numeric,
        est_excess_rerun_cost numeric,
        est_total_billable_cost numeric,
        qc_cal_runs bigint,
        qc_cal_overhead_pct numeric,
        non_billable_excluded_runs bigint,
        qc_runs bigint,
        cal_runs bigint,
        bottles_loaded bigint,
        bottles_discarded bigint,
        qc_overhead_warn_pct numeric,
        monthly_min_volume bigint,
        min_volume_shortfall bigint,
        contract_no text,
        contract_period text,
        ppn_mode text,
        ppn_pct numeric,
        est_ppn_amount numeric,
        est_grand_total_cost numeric
      );
      RETURN;
    END IF;
  END IF;

  RETURN QUERY
  SELECT * FROM lis.fn_cprr_monthly_kpi(p_periode, p_instrument, p_group_code);
END
$fn$;

CREATE FUNCTION lis.fn_cprr_monthly_by_reagent_effective(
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
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
  v_grp  text := COALESCE(NULLIF(BTRIM(UPPER(COALESCE(p_group_code, ''))), ''), '');
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_json jsonb;
BEGIN
  IF v_inst = '' THEN
    SELECT l.reagent_json INTO v_json
    FROM lis.cprr_period_lock l
    WHERE l.periode = p_periode
      AND l.group_code = v_grp
      AND l.status = 'LOCKED'
      AND l.reagent_json IS NOT NULL
      AND jsonb_typeof(l.reagent_json) = 'array'
      AND jsonb_array_length(l.reagent_json) > 0
    LIMIT 1;

    IF FOUND THEN
      RETURN QUERY
      SELECT * FROM jsonb_to_recordset(v_json) AS r(
        reagent_code text,
        reagent_name text,
        test_variety_cnt integer,
        simrs_order_cnt bigint,
        simrs_matched_orders bigint,
        reportable_tests bigint,
        matched_tests bigint,
        unmatched_tests bigint,
        total_runs bigint,
        reagent_used numeric,
        rerun_count bigint,
        rerun_pct numeric,
        matched_pct numeric,
        vendor_fault_rerun bigint,
        chargeable_rerun bigint,
        free_rerun_quota bigint,
        billable_excess_rerun bigint,
        total_billable_tests bigint,
        unit_cost numeric,
        est_billable_cost numeric,
        qc_cal_runs bigint,
        qc_runs bigint,
        cal_runs bigint,
        bottles_loaded bigint,
        bottles_discarded bigint
      );
      RETURN;
    END IF;
  END IF;

  RETURN QUERY
  SELECT * FROM lis.fn_cprr_monthly_by_reagent(p_periode, p_instrument, p_group_code);
END
$fn$;

CREATE FUNCTION lis.fn_cprr_monthly_detail_effective(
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
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
  v_grp  text := COALESCE(NULLIF(BTRIM(UPPER(COALESCE(p_group_code, ''))), ''), '');
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_json jsonb;
BEGIN
  IF v_inst = '' THEN
    SELECT l.detail_json INTO v_json
    FROM lis.cprr_period_lock l
    WHERE l.periode = p_periode
      AND l.group_code = v_grp
      AND l.status = 'LOCKED'
      AND l.detail_json IS NOT NULL
      AND jsonb_typeof(l.detail_json) = 'array'
      AND jsonb_array_length(l.detail_json) > 0
    LIMIT 1;

    IF FOUND THEN
      RETURN QUERY
      SELECT d.*
      FROM jsonb_to_recordset(v_json) AS d(
        reagent_code text,
        reagent_name text,
        r_tests text,
        test_name text,
        external_code text,
        kd_tindakan varchar(20),
        nm_tindakan text,
        reconcile_status text,
        simrs_order_cnt bigint,
        reportable_tests bigint,
        matched_tests bigint,
        unmatched_tests bigint,
        total_runs bigint,
        reagent_used numeric,
        rerun_count bigint,
        rerun_pct numeric,
        simrs_gap bigint,
        vendor_fault_rerun bigint,
        chargeable_rerun bigint,
        billable_excess_rerun bigint,
        total_billable_tests bigint,
        is_calculated boolean,
        unit_cost numeric,
        est_billable_cost numeric
      )
      WHERE (
          NULLIF(BTRIM(COALESCE(p_reagent, '')), '') IS NULL
          OR d.reagent_name ILIKE ('%' || BTRIM(p_reagent) || '%')
          OR d.reagent_code ILIKE ('%' || BTRIM(p_reagent) || '%')
        )
        AND (
          NULLIF(BTRIM(COALESCE(p_status, '')), '') IS NULL
          OR d.reconcile_status = BTRIM(p_status)
        );
      RETURN;
    END IF;
  END IF;

  RETURN QUERY
  SELECT * FROM lis.fn_cprr_monthly_detail(p_periode, p_reagent, p_status, p_instrument, p_group_code);
END
$fn$;

-- ============================================================================
-- 11. Governance Write Functions: Koreksi Audit, Lock & Unlock BAR (C2 + D1)
-- ============================================================================
CREATE FUNCTION lis.fn_cprr_apply_adjustment(
  p_periode          varchar(6),
  p_r_order_tests    text,
  p_adjustment_type  text,
  p_exempt_qty       integer DEFAULT 0,
  p_reason           text DEFAULT '',
  p_ticket_ref       text DEFAULT '',
  p_actor            text DEFAULT 'openlab',
  p_actor_profile_id integer DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_per     varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_rot     text := BTRIM(COALESCE(p_r_order_tests, ''));
  v_adj     text := UPPER(BTRIM(COALESCE(p_adjustment_type, '')));
  v_reason  text := BTRIM(COALESCE(p_reason, ''));
  v_ticket  text := BTRIM(COALESCE(p_ticket_ref, ''));
  v_actor   text := COALESCE(NULLIF(BTRIM(p_actor), ''), 'openlab');
  v_old     jsonb;
  v_new     jsonb;
BEGIN
  IF p_actor_profile_id IN (0, 3) THEN
    RAISE EXCEPTION 'Hak akses Viewer tidak diizinkan mengubah koreksi audit CPRR.';
  END IF;

  IF v_per !~ '^\d{6}$' OR v_rot = '' THEN
    RAISE EXCEPTION 'Periode atau OrderTest ID tidak valid.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM lis.cprr_period_lock l
    WHERE l.periode = v_per AND l.group_code = '' AND l.status = 'LOCKED'
  ) THEN
    RAISE EXCEPTION 'Periode % sudah TERKUNCI (BAR). Buka kunci terlebih dahulu jika ingin mengubah penyesuaian.', v_per;
  END IF;

  SELECT to_jsonb(a.*) INTO v_old
  FROM lis.cprr_reconcile_adjustment a
  WHERE a.periode = v_per AND a.r_order_tests = v_rot;

  IF v_adj = '' THEN
    DELETE FROM lis.cprr_reconcile_adjustment
    WHERE periode = v_per AND r_order_tests = v_rot;

    INSERT INTO lis.cprr_audit_log (
      periode, r_order_tests, action_type, actor, actor_profile_id,
      ticket_ref, reason, old_payload, new_payload
    )
    VALUES (
      v_per, v_rot, 'ADJ_CLEAR', v_actor, p_actor_profile_id,
      NULLIF(v_ticket, ''), COALESCE(NULLIF(v_reason, ''), 'Reset penyesuaian'), v_old, NULL
    );
    RETURN true;
  END IF;

  IF v_adj = 'VENDOR_FAULT_RERUN' THEN
    IF v_ticket = '' THEN
      RAISE EXCEPTION 'No. Tiket FSE / Service Report wajib diisi untuk Error Alat (Vendor).';
    END IF;
    IF char_length(v_reason) < 3 THEN
      RAISE EXCEPTION 'Alasan teknis error alat wajib diisi minimal 3 karakter.';
    END IF;
  END IF;

  INSERT INTO lis.cprr_reconcile_adjustment (
    periode, r_order_tests, adjustment_type, exempt_rerun_qty,
    reason, ticket_ref, created_by, updated_at
  )
  VALUES (
    v_per, v_rot, v_adj, GREATEST(COALESCE(p_exempt_qty, 0), 0),
    NULLIF(v_reason, ''), NULLIF(v_ticket, ''), v_actor, CURRENT_TIMESTAMP
  )
  ON CONFLICT (periode, r_order_tests) DO UPDATE SET
    adjustment_type  = EXCLUDED.adjustment_type,
    exempt_rerun_qty = EXCLUDED.exempt_rerun_qty,
    reason           = EXCLUDED.reason,
    ticket_ref       = EXCLUDED.ticket_ref,
    created_by       = EXCLUDED.created_by,
    updated_at       = CURRENT_TIMESTAMP
  RETURNING to_jsonb(lis.cprr_reconcile_adjustment.*) INTO v_new;

  INSERT INTO lis.cprr_audit_log (
    periode, r_order_tests, action_type, actor, actor_profile_id,
    ticket_ref, reason, old_payload, new_payload
  )
  VALUES (
    v_per, v_rot, 'ADJ_SET', v_actor, p_actor_profile_id,
    NULLIF(v_ticket, ''), NULLIF(v_reason, ''), v_old, v_new
  );

  RETURN true;
END
$fn$;

CREATE FUNCTION lis.fn_cprr_lock_period(
  p_periode          varchar(6),
  p_group_code       text DEFAULT '',
  p_actor            text DEFAULT 'openlab',
  p_rs_pic           text DEFAULT '',
  p_vendor_pic       text DEFAULT '',
  p_notes            text DEFAULT '',
  p_actor_profile_id integer DEFAULT NULL
)
RETURNS TABLE(bar_number text, locked_at timestamptz)
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_grp      text := UPPER(BTRIM(COALESCE(p_group_code, '')));
  v_actor    text := COALESCE(NULLIF(BTRIM(p_actor), ''), 'openlab');
  v_bar      text;
  v_kpi      jsonb;
  v_grp_json jsonb;
  v_reag     jsonb;
  v_detail   jsonb;
  v_hash     text;
  v_locked   timestamptz;
BEGIN
  IF p_actor_profile_id IN (0, 3) THEN
    RAISE EXCEPTION 'Hak akses Viewer tidak diizinkan mengunci BAR.';
  END IF;

  IF BTRIM(COALESCE(p_periode, '')) !~ '^\d{6}$' THEN
    RAISE EXCEPTION 'Periode tidak valid: %', p_periode;
  END IF;

  IF v_grp = '' THEN
    v_bar := format('BAR-CPRR-%s-ALL', BTRIM(p_periode));
  ELSE
    v_bar := format('BAR-CPRR-%s-%s', BTRIM(p_periode), REGEXP_REPLACE(v_grp, '[^A-Z0-9_-]', '', 'g'));
  END IF;

  SELECT to_jsonb(k.*) INTO v_kpi
  FROM lis.fn_cprr_monthly_kpi(p_periode, '', v_grp) k
  LIMIT 1;

  SELECT COALESCE(jsonb_agg(to_jsonb(g.*)), '[]'::jsonb) INTO v_grp_json
  FROM lis.fn_cprr_monthly_by_group(p_periode) g
  WHERE v_grp = '' OR UPPER(BTRIM(g.group_code)) = v_grp;

  SELECT COALESCE(jsonb_agg(to_jsonb(r.*)), '[]'::jsonb) INTO v_reag
  FROM lis.fn_cprr_monthly_by_reagent(p_periode, '', v_grp) r;

  SELECT COALESCE(jsonb_agg(to_jsonb(d.*)), '[]'::jsonb) INTO v_detail
  FROM lis.fn_cprr_monthly_detail(p_periode, '', '', '', v_grp) d;

  v_hash := md5(
    COALESCE(v_kpi::text, '{}')
    || COALESCE(v_grp_json::text, '[]')
    || COALESCE(v_reag::text, '[]')
    || COALESCE(v_detail::text, '[]')
  );

  INSERT INTO lis.cprr_period_lock (
    periode, group_code, bar_number, status, locked_by, locked_at,
    vendor_pic, rs_pic, notes, kpi_json, group_json, reagent_json, detail_json, snapshot_hash
  )
  VALUES (
    BTRIM(p_periode), v_grp, v_bar, 'LOCKED', v_actor, CURRENT_TIMESTAMP,
    NULLIF(BTRIM(p_vendor_pic), ''), NULLIF(BTRIM(p_rs_pic), ''),
    NULLIF(BTRIM(p_notes), ''),
    COALESCE(v_kpi, '{}'::jsonb), v_grp_json, v_reag, v_detail, v_hash
  )
  ON CONFLICT (periode, group_code) DO UPDATE SET
    bar_number    = EXCLUDED.bar_number,
    status        = 'LOCKED',
    locked_by     = EXCLUDED.locked_by,
    locked_at     = CURRENT_TIMESTAMP,
    vendor_pic    = COALESCE(EXCLUDED.vendor_pic, lis.cprr_period_lock.vendor_pic),
    rs_pic        = COALESCE(EXCLUDED.rs_pic, lis.cprr_period_lock.rs_pic),
    notes         = COALESCE(EXCLUDED.notes, lis.cprr_period_lock.notes),
    kpi_json      = EXCLUDED.kpi_json,
    group_json    = EXCLUDED.group_json,
    reagent_json  = EXCLUDED.reagent_json,
    detail_json   = EXCLUDED.detail_json,
    snapshot_hash = EXCLUDED.snapshot_hash
  RETURNING lis.cprr_period_lock.locked_at INTO v_locked;

  INSERT INTO lis.cprr_audit_log (
    periode, group_code, action_type, actor, actor_profile_id, reason, new_payload
  )
  VALUES (
    BTRIM(p_periode), v_grp, 'BAR_LOCK', v_actor, p_actor_profile_id,
    NULLIF(BTRIM(p_notes), ''),
    jsonb_build_object('bar_number', v_bar, 'snapshot_hash', v_hash, 'rs_pic', p_rs_pic, 'vendor_pic', p_vendor_pic)
  );

  RETURN QUERY SELECT v_bar, v_locked;
END
$fn$;

CREATE FUNCTION lis.fn_cprr_unlock_period(
  p_periode          varchar(6),
  p_group_code       text DEFAULT '',
  p_actor            text DEFAULT 'openlab',
  p_notes            text DEFAULT '',
  p_actor_profile_id integer DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_grp   text := UPPER(BTRIM(COALESCE(p_group_code, '')));
  v_actor text := COALESCE(NULLIF(BTRIM(p_actor), ''), 'openlab');
  v_notes text := BTRIM(COALESCE(p_notes, ''));
  v_old   jsonb;
  v_cnt   integer := 0;
BEGIN
  IF p_actor_profile_id IS NOT NULL AND p_actor_profile_id <> 2 THEN
    RAISE EXCEPTION 'Hanya Admin / Supervisor (profile Admin) yang berhak membuka kunci BAR.';
  END IF;

  IF char_length(v_notes) < 5 THEN
    RAISE EXCEPTION 'Alasan pembukaan kunci BAR wajib diisi minimal 5 karakter.';
  END IF;

  SELECT jsonb_build_object('bar_number', bar_number, 'status', status, 'snapshot_hash', snapshot_hash)
    INTO v_old
  FROM lis.cprr_period_lock
  WHERE periode = BTRIM(p_periode) AND group_code = v_grp;

  UPDATE lis.cprr_period_lock
  SET status = 'REOPENED',
      notes  = CONCAT_WS(
        ' | ',
        NULLIF(BTRIM(notes), ''),
        format('REOPENED by %s at %s (%s)', v_actor, to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI'), v_notes)
      )
  WHERE periode = BTRIM(p_periode)
    AND group_code = v_grp
    AND status = 'LOCKED';

  GET DIAGNOSTICS v_cnt = ROW_COUNT;

  IF v_cnt > 0 THEN
    INSERT INTO lis.cprr_audit_log (
      periode, group_code, action_type, actor, actor_profile_id, reason, old_payload
    )
    VALUES (
      BTRIM(p_periode), v_grp, 'BAR_UNLOCK', v_actor, p_actor_profile_id, v_notes, v_old
    );
  END IF;

  RETURN v_cnt > 0;
END
$fn$;

-- ============================================================================
-- 12. Ownership & Least-Privilege Grants (cprr_audit_log append-only untuk lis_app!)
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.cprr_audit_log OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_summary_by_tindakan OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi_effective(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent_effective(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail_effective(varchar, text, text, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_apply_adjustment(varchar, text, text, integer, text, text, text, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_lock_period(varchar, text, text, text, text, text, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_unlock_period(varchar, text, text, text, integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    REVOKE ALL ON TABLE lis.cprr_audit_log FROM lis_app;
    GRANT SELECT, INSERT ON TABLE lis.cprr_audit_log TO lis_app;
    GRANT USAGE, SELECT ON SEQUENCE lis.cprr_audit_log_id_seq TO lis_app;
    GRANT SELECT ON TABLE lis.v_infinity_recap_reconcile, lis.v_infinity_recap_summary_by_tindakan TO lis_app;
    GRANT EXECUTE ON FUNCTION
      lis.fn_cprr_monthly_kpi(varchar, text, text),
      lis.fn_cprr_monthly_by_group(varchar),
      lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text),
      lis.fn_cprr_monthly_kpi_effective(varchar, text, text),
      lis.fn_cprr_monthly_by_reagent_effective(varchar, text, text),
      lis.fn_cprr_monthly_detail_effective(varchar, text, text, text, text),
      lis.fn_cprr_apply_adjustment(varchar, text, text, integer, text, text, text, integer),
      lis.fn_cprr_lock_period(varchar, text, text, text, text, text, integer),
      lis.fn_cprr_unlock_period(varchar, text, text, text, integer)
    TO lis_app;
  END IF;
END $$;

COMMIT;
