-- 0029_unregistered_no_patient_and_perf.sql
-- Jalur A unregistered/no-patient analyzer runs + high-performance partial/covering indexes.

BEGIN;

-- ============================================================================
-- 1. Operational Non-PII Columns on lis.infinity_test_recap (Zero PII)
-- ============================================================================
ALTER TABLE lis.infinity_test_recap
  ADD COLUMN IF NOT EXISTS has_patient   boolean     NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS host_id       varchar(40) NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS order_origin  varchar(40) NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS register_user varchar(80) NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS rack_info     varchar(60) NOT NULL DEFAULT '';

-- ============================================================================
-- 2. High-Performance Partial & Covering Indexes
-- ============================================================================
-- Fast Index-Only Scan untuk anti double-billing lintas periode (already_billed_prev_period)
CREATE INDEX IF NOT EXISTS ix_inf_recap_prev_billed
  ON lis.infinity_test_recap (r_order_tests, periode)
  WHERE sample_class = 'PATIENT' AND COALESCE(has_validated, true) = true;

-- Instant lookup tab Audit: Alat Tanpa Order SIMRS & Tanpa Pasien (Nova A/B CSUSER pattern)
CREATE INDEX IF NOT EXISTS ix_inf_recap_unreg_no_pat
  ON lis.infinity_test_recap (periode, instrument_id)
  WHERE has_patient = false
    AND COALESCE(ext_sample_id, '') = ''
    AND COALESCE(instrument_id, '') <> '';

-- Instant lookup tab Audit: Jalan di Alat, Belum Divalidasi Analis
CREATE INDEX IF NOT EXISTS ix_inf_recap_unval_inst
  ON lis.infinity_test_recap (periode, instrument_id)
  WHERE COALESCE(has_validated, true) = false
    AND COALESCE(instrument_id, '') <> '';

-- Fast active mapping check untuk UNMAPPED_TEST & matched LATERAL join
CREATE INDEX IF NOT EXISTS ix_test_inf_map_rtests_active
  ON lis.test_infinity_map (r_tests, test_id)
  WHERE status = 'ACTIVE';

-- ============================================================================
-- 3. In-place Upgrade lis.v_infinity_recap_reconcile (Append-Only Columns)
-- ============================================================================
CREATE OR REPLACE VIEW lis.v_infinity_recap_reconcile AS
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
    WHEN COALESCE(r.has_patient, true) = false
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      AND COALESCE(BTRIM(r.instrument_id), '') <> ''
      AND COALESCE(r.adjustment_type, '') <> 'VERIFIED_CITO_BILLABLE'
      THEN 'UNREGISTERED_NO_PATIENT'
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
    WHEN COALESCE(r.has_patient, true) = false
      AND NULLIF(BTRIM(r.ext_sample_id), '') IS NULL
      AND COALESCE(BTRIM(r.instrument_id), '') <> '' THEN false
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
  r.panel_group_code,
  r.has_patient,
  r.host_id,
  r.order_origin,
  r.register_user,
  r.rack_info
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

GRANT SELECT ON lis.v_infinity_recap_reconcile TO lis_app;

COMMIT;

ANALYZE lis.infinity_test_recap;
ANALYZE lis.test_infinity_map;
