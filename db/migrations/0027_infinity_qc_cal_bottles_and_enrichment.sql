-- 0027_infinity_qc_cal_bottles_and_enrichment.sql
-- Integrasi Native QC & Kalibrasi (tqcResults + tqcControls), Tracking Botol/Kaset
-- Reagen (tqcBottles + tqcLots), Modul Instrumen (tInstrumentModules), serta pengayaan
-- sinyal tResults/tTests (module_id, dilution_runs, manual_runs, reagent_lot, is_stat,
-- dan infinity_test_use) tanpa mencemari perhitungan tagihan pasien (CPRR).
-- Bersifat idempotent dan aman dijalankan ulang.

BEGIN;

-- ============================================================================
-- 1. Pengayaan lis.infinity_test_recap & lis.infinity_test_master
-- ============================================================================
ALTER TABLE lis.infinity_test_recap
  ADD COLUMN IF NOT EXISTS module_id     text    NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS dilution_runs integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS manual_runs   integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS reagent_lot   text,
  ADD COLUMN IF NOT EXISTS is_stat       boolean NOT NULL DEFAULT false;

ALTER TABLE lis.infinity_test_master
  ADD COLUMN IF NOT EXISTS infinity_test_use integer;

-- ============================================================================
-- 2. Master Modul Instrumen (sumber: SQLUser.tInstrumentModules)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.infinity_instrument_module (
  module_id     text PRIMARY KEY,
  instrument_id text,
  module_code   text,
  description   text,
  is_active     boolean NOT NULL DEFAULT true,
  last_seen_at  timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS ix_inf_inst_module_inst
  ON lis.infinity_instrument_module (instrument_id);

-- ============================================================================
-- 3. Rekap Native QC & Kalibrasi (sumber: SQLUser.tqcResults + tqcControls)
--    Terpisah dari transaksi pasien agar tidak pernah mencemari tagihan CPRR.
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.infinity_qc_cal_recap (
  periode       varchar(6)  NOT NULL,
  instrument_id text        NOT NULL DEFAULT '',
  module_id     text        NOT NULL DEFAULT '',
  work_unit     text        NOT NULL DEFAULT '',
  r_tests       text        NOT NULL,
  run_type      varchar(16) NOT NULL CHECK (run_type IN ('QC', 'CALIBRATOR')),
  control_name  text        NOT NULL DEFAULT '',
  run_count     integer     NOT NULL DEFAULT 0 CHECK (run_count >= 0),
  manual_runs   integer     NOT NULL DEFAULT 0 CHECK (manual_runs >= 0),
  alarm_runs    integer     NOT NULL DEFAULT 0 CHECK (alarm_runs >= 0),
  refreshed_at  timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT pk_infinity_qc_cal_recap PRIMARY KEY (
    periode, instrument_id, module_id, work_unit, r_tests, run_type, control_name
  )
);

CREATE INDEX IF NOT EXISTS ix_inf_qc_cal_periode_inst
  ON lis.infinity_qc_cal_recap (periode, instrument_id);

CREATE INDEX IF NOT EXISTS ix_inf_qc_cal_periode_rtests
  ON lis.infinity_qc_cal_recap (periode, r_tests);

CREATE INDEX IF NOT EXISTS ix_inf_qc_cal_periode_type
  ON lis.infinity_qc_cal_recap (periode, run_type);

-- ============================================================================
-- 4. Rekap Tracking Botol / Kaset Reagen Fisik (sumber: SQLUser.tqcBottles + tqcLots)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.infinity_reagent_bottle_recap (
  periode           varchar(6)  NOT NULL,
  instrument_id     text        NOT NULL DEFAULT '',
  module_id         text        NOT NULL DEFAULT '',
  r_tests           text        NOT NULL,
  bottles_loaded    integer     NOT NULL DEFAULT 0 CHECK (bottles_loaded >= 0),
  bottles_discarded integer     NOT NULL DEFAULT 0 CHECK (bottles_discarded >= 0),
  distinct_lots     integer     NOT NULL DEFAULT 0 CHECK (distinct_lots >= 0),
  lot_numbers       text,
  refreshed_at      timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT pk_infinity_reagent_bottle_recap PRIMARY KEY (
    periode, instrument_id, module_id, r_tests
  )
);

CREATE INDEX IF NOT EXISTS ix_inf_bottle_periode_inst
  ON lis.infinity_reagent_bottle_recap (periode, instrument_id);

CREATE INDEX IF NOT EXISTS ix_inf_bottle_periode_rtests
  ON lis.infinity_reagent_bottle_recap (periode, r_tests);

-- ============================================================================
-- 5. Helper Views untuk QC/Kalibrasi Native & Botol Reagen
-- ============================================================================
DROP VIEW IF EXISTS lis.v_infinity_qc_cal_reconcile;
CREATE VIEW lis.v_infinity_qc_cal_reconcile AS
SELECT
  q.periode,
  q.instrument_id,
  COALESCE(
    NULLIF(BTRIM(inst.instrument_name), ''),
    NULLIF(BTRIM(q.instrument_id), ''),
    'Manual / Tanpa Alat'
  ) AS instrument_name,
  q.module_id,
  q.work_unit,
  COALESCE(wu_grp.id, grp.id, fb_grp.id) AS group_id,
  COALESCE(wu_grp.group_code, grp.group_code, fb_grp.group_code, '')::varchar(30) AS group_code,
  COALESCE(wu_grp.group_name, grp.group_name, fb_grp.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
  COALESCE(
    NULLIF(BTRIM(COALESCE(wu_grp.vendor_name, grp.vendor_name, fb_grp.vendor_name)), ''),
    '-'
  )::varchar(120) AS vendor_name,
  q.r_tests,
  COALESCE(NULLIF(BTRIM(im.test_name), ''), q.r_tests) AS test_name,
  COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS reagent_code,
  COALESCE(
    NULLIF(BTRIM(im.reagent_name), ''),
    NULLIF(BTRIM(im.test_name), ''),
    q.r_tests
  ) AS reagent_name,
  q.run_type,
  q.control_name,
  q.run_count,
  q.manual_runs,
  q.alarm_runs,
  q.refreshed_at
FROM lis.infinity_qc_cal_recap q
LEFT JOIN lis.infinity_test_master im
  ON im.r_tests = q.r_tests
LEFT JOIN lis.infinity_workunit_master wu
  ON wu.work_unit = q.work_unit
 AND wu.is_active = true
LEFT JOIN lis.infinity_instrument_group wu_grp
  ON wu_grp.id = wu.group_id
 AND wu_grp.is_active = true
LEFT JOIN lis.infinity_instrument_master inst
  ON inst.instrument_id = q.instrument_id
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
    AND itm.r_tests = q.r_tests
    AND itm.is_active = true
  ORDER BY g2.sort_order ASC, im2.instrument_id ASC
  LIMIT 1
) fb_grp ON true;

DROP VIEW IF EXISTS lis.v_infinity_reagent_bottle_reconcile;
CREATE VIEW lis.v_infinity_reagent_bottle_reconcile AS
SELECT
  b.periode,
  b.instrument_id,
  COALESCE(
    NULLIF(BTRIM(inst.instrument_name), ''),
    NULLIF(BTRIM(b.instrument_id), ''),
    'Manual / Tanpa Alat'
  ) AS instrument_name,
  b.module_id,
  COALESCE(grp.id, fb_grp.id) AS group_id,
  COALESCE(grp.group_code, fb_grp.group_code, '')::varchar(30) AS group_code,
  COALESCE(grp.group_name, fb_grp.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
  COALESCE(
    NULLIF(BTRIM(COALESCE(grp.vendor_name, fb_grp.vendor_name)), ''),
    '-'
  )::varchar(120) AS vendor_name,
  b.r_tests,
  COALESCE(NULLIF(BTRIM(im.test_name), ''), b.r_tests) AS test_name,
  COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS reagent_code,
  COALESCE(
    NULLIF(BTRIM(im.reagent_name), ''),
    NULLIF(BTRIM(im.test_name), ''),
    b.r_tests
  ) AS reagent_name,
  b.bottles_loaded,
  b.bottles_discarded,
  b.distinct_lots,
  b.lot_numbers,
  b.refreshed_at
FROM lis.infinity_reagent_bottle_recap b
LEFT JOIN lis.infinity_test_master im
  ON im.r_tests = b.r_tests
LEFT JOIN lis.infinity_instrument_master inst
  ON inst.instrument_id = b.instrument_id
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
  WHERE grp.id IS NULL
    AND itm.r_tests = b.r_tests
    AND itm.is_active = true
  ORDER BY g2.sort_order ASC, im2.instrument_id ASC
  LIMIT 1
) fb_grp ON true;

-- ============================================================================
-- 6. Recreate v_infinity_recap_reconcile dengan kolom enrichment di akhir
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
    WHEN NOT r.is_billable_master THEN 'NON_BILLABLE_CALC'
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
    WHEN NOT r.is_billable_master THEN false
    WHEN r.already_billed_prev_period THEN false
    WHEN r.adjustment_type = 'EXCLUDE_NON_BILLABLE' THEN false
    WHEN r.adjustment_type = 'VERIFIED_CITO_BILLABLE' THEN true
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
  r.is_stat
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
-- 7. Upgrade Fungsi Bulanan (KPI, Group, Reagent) + Fungsi Detail QC/Cal/Botol
-- ============================================================================
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_group(varchar);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text);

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
  bottles_discarded          bigint
)
LANGUAGE sql
STABLE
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
      FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(ia.chargeable_rerun_cnt - FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM inf_agg ia
    CROSS JOIN native_qc_agg nqc
    CROSS JOIN bottle_agg btl
    CROSS JOIN cfg
  )
  SELECT
    p_periode::varchar(6) AS periode,
    lis.fn_period_label_id(p_periode) AS period_label,
    sa.total_orders AS simrs_total_orders,
    sa.mapped_orders AS simrs_mapped_orders,
    b.reportable_tests AS total_reportable_tests,
    b.runs AS total_runs,
    b.reagent_used AS total_reagent_used,
    b.raw_rerun_cnt AS total_rerun_count,
    COALESCE(ROUND(100.0 * b.chargeable_rerun_cnt / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS overall_rerun_pct,
    b.matched_cnt AS matched_tests,
    b.unmatched_cnt AS unmatched_tests,
    COALESCE(ROUND(100.0 * b.matched_cnt / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct,
    b.thr_pct AS rerun_threshold_pct,
    b.vendor_fault_cnt AS vendor_fault_rerun,
    b.chargeable_rerun_cnt AS chargeable_rerun_count,
    b.free_quota AS free_rerun_quota,
    b.excess_rr AS billable_excess_rerun,
    (b.reportable_tests + b.excess_rr)::bigint AS total_billable_tests,
    b.reportable_cost AS est_reportable_cost,
    COALESCE(
      ROUND(b.excess_rr * (b.weighted_rerun_cost_num / NULLIF(b.chargeable_rerun_cnt, 0)), 2),
      0.00
    )::numeric(14,2) AS est_excess_rerun_cost,
    (
      b.reportable_cost
      + COALESCE(ROUND(b.excess_rr * (b.weighted_rerun_cost_num / NULLIF(b.chargeable_rerun_cnt, 0)), 2), 0.00)
    )::numeric(14,2) AS est_total_billable_cost,
    b.total_qc_cal_runs AS qc_cal_runs,
    COALESCE(ROUND(100.0 * b.total_qc_cal_runs / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS qc_cal_overhead_pct,
    b.non_billable_runs_cnt AS non_billable_excluded_runs,
    li.lock_status AS period_lock_status,
    li.bar_no AS bar_number,
    b.total_qc_runs AS qc_runs,
    b.total_cal_runs AS cal_runs,
    b.bottles_loaded,
    b.bottles_discarded
  FROM simrs_agg sa
  CROSS JOIN billed b
  CROSS JOIN lock_info li;
$fn$;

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
  bottles_discarded          bigint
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
      GREATEST(c.chargeable_rerun - FLOOR(c.reportable_tests * c.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM combined c
  )
  SELECT
    b.g_code AS group_code,
    b.group_name,
    b.vendor_name,
    b.thr_pct AS rerun_threshold_pct,
    b.reportable_tests,
    b.total_runs,
    b.reagent_used,
    b.total_rerun_count,
    b.vendor_fault_rerun,
    b.chargeable_rerun,
    COALESCE(ROUND(100.0 * b.chargeable_rerun / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS rerun_pct,
    b.free_quota AS free_rerun_quota,
    b.excess_rr AS billable_excess_rerun,
    (b.reportable_tests + b.excess_rr)::bigint AS total_billable_tests,
    b.reportable_cost AS est_reportable_cost,
    COALESCE(
      ROUND(b.excess_rr * (b.weighted_rerun_cost_num / NULLIF(b.chargeable_rerun, 0)), 2),
      0.00
    )::numeric(14,2) AS est_excess_rerun_cost,
    (
      b.reportable_cost
      + COALESCE(ROUND(b.excess_rr * (b.weighted_rerun_cost_num / NULLIF(b.chargeable_rerun, 0)), 2), 0.00)
    )::numeric(14,2) AS est_total_billable_cost,
    b.qc_cal_runs,
    COALESCE(ROUND(100.0 * b.qc_cal_runs / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS qc_cal_overhead_pct,
    b.qc_warn_pct AS qc_overhead_warn_pct,
    b.non_billable_excluded_runs,
    COALESCE(ROUND(100.0 * b.matched_cnt / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS matched_pct,
    COALESCE(lk.status, lk_all.status, 'OPEN')::text AS lock_status,
    COALESCE(
      CASE WHEN lk.status = 'LOCKED' THEN lk.bar_number END,
      CASE WHEN lk_all.status = 'LOCKED' THEN lk_all.bar_number END,
      '-'
    )::text AS bar_number,
    b.qc_runs,
    b.cal_runs,
    b.bottles_loaded,
    b.bottles_discarded
  FROM billed b
  LEFT JOIN lis.cprr_period_lock lk
    ON lk.periode = p_periode
   AND lk.group_code = UPPER(BTRIM(b.g_code))
  LEFT JOIN lis.cprr_period_lock lk_all
    ON lk_all.periode = p_periode
   AND lk_all.group_code = ''
  ORDER BY b.sort_ord ASC, b.total_runs DESC, b.group_name ASC;
$fn$;

CREATE FUNCTION lis.fn_cprr_monthly_by_reagent(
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
  simrs_kd AS (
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
      v.sample_class,
      v.is_billable_reportable,
      v.adjustment_type,
      v.exempt_rerun_qty,
      v.unit_cost,
      COALESCE(NULLIF(BTRIM(im.reagent_code), ''), '-') AS r_code,
      COALESCE(
        NULLIF(BTRIM(im.reagent_name), ''),
        NULLIF(BTRIM(COALESCE(im.test_name, v.test_name)), ''),
        v.r_tests
      ) AS r_name,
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
  ot_reag AS (
    SELECT
      re.r_code,
      re.r_name,
      re.r_tests,
      re.r_order_tests,
      MIN(re.ext_sample_id) AS ext_sample_id,
      MIN(re.kd_tindakan) AS kd_tindakan,
      BOOL_OR(re.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(re.sample_class <> 'PATIENT') AS is_qc_cal_ot,
      BOOL_OR(re.sample_class = 'CALIBRATOR') AS is_legacy_cal_ot,
      BOOL_OR(re.reconcile_status = 'MATCHED') AS is_matched_ot,
      SUM(re.jum)::bigint AS ot_runs,
      SUM(re.jum * re.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(re.unit_cost)::numeric(14,2) AS unit_cost,
      MAX(re.adjustment_type) AS adjustment_type,
      MAX(re.exempt_rerun_qty) AS exempt_rerun_qty
    FROM recap_enriched re
    GROUP BY re.r_code, re.r_name, re.r_tests, re.r_order_tests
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

CREATE FUNCTION lis.fn_cprr_monthly_qc_cal_detail(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  group_name        text,
  vendor_name       text,
  instrument_id     text,
  instrument_name   text,
  module_id         text,
  r_tests           text,
  test_name         text,
  reagent_code      text,
  reagent_name      text,
  qc_runs           bigint,
  cal_runs          bigint,
  total_qc_cal_runs bigint,
  manual_runs       bigint,
  alarm_runs        bigint,
  control_names     text,
  bottles_loaded    bigint,
  bottles_discarded bigint,
  distinct_lots     bigint,
  lot_numbers       text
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
  )
  SELECT
    COALESCE(q.group_name, b.group_name, 'Belum Dikelompokkan')::text AS group_name,
    COALESCE(q.vendor_name, b.vendor_name, '-')::text AS vendor_name,
    COALESCE(NULLIF(COALESCE(q.instrument_id, b.instrument_id), ''), '-')::text AS instrument_id,
    COALESCE(q.instrument_name, b.instrument_name, '-')::text AS instrument_name,
    COALESCE(NULLIF(COALESCE(q.module_id, b.module_id), ''), '-')::text AS module_id,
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
    COALESCE(b.lot_numbers, '-')::text AS lot_numbers
  FROM qc_agg q
  FULL OUTER JOIN btl_agg b
    ON b.instrument_id = q.instrument_id
   AND b.module_id = q.module_id
   AND b.r_tests = q.r_tests
  ORDER BY
    total_qc_cal_runs DESC,
    bottles_loaded DESC,
    reagent_name ASC,
    r_tests ASC;
$fn$;

-- ============================================================================
-- 8. Ownership & Permissions untuk lis_owner & lis_app
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.infinity_instrument_module OWNER TO lis_owner;
    ALTER TABLE lis.infinity_qc_cal_recap OWNER TO lis_owner;
    ALTER TABLE lis.infinity_reagent_bottle_recap OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_qc_cal_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_reagent_bottle_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_summary_by_tindakan OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE
        lis.infinity_instrument_module,
        lis.infinity_qc_cal_recap,
        lis.infinity_reagent_bottle_recap
      TO lis_app;
    GRANT SELECT
      ON TABLE
        lis.v_infinity_qc_cal_reconcile,
        lis.v_infinity_reagent_bottle_reconcile,
        lis.v_infinity_recap_reconcile,
        lis.v_infinity_recap_summary_by_tindakan
      TO lis_app;
    GRANT EXECUTE
      ON FUNCTION
        lis.fn_cprr_monthly_kpi(varchar, text, text),
        lis.fn_cprr_monthly_by_group(varchar),
        lis.fn_cprr_monthly_by_reagent(varchar, text, text),
        lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text)
      TO lis_app;
  END IF;
END $$;

COMMIT;
