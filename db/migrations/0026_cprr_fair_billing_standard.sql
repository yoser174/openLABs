-- 0026_cprr_fair_billing_standard.sql
-- Standarisasi perhitungan CPRR yang tepat, teliti, adil (win-win RS & Vendor),
-- serta siap audit BPK/SPI/BAR KSO:
--   1. Enrich lis.infinity_test_recap (validated_runs, has_validated, rerun_flag_runs, sample_class, val_date, flag_codes)
--   2. Master flags is_calculated & is_billable pada lis.infinity_test_master (boleh qty >= 0)
--   3. Batas rerun % (default 5.00%) & QC overhead warning % per Group Instrument / Kontrak Vendor
--   4. Ledger bilateral penyesuaian/dispute (lis.cprr_reconcile_adjustment) & Period Lock BAR (lis.cprr_period_lock)
--   5. Filter batal/rujuk keluar pada fn_simrs_monthly_orders_by_kd
--   6. Agregasi tingkat r_order_tests (anti double-count lintas WorkUnit/Alat/Bulan)
--   7. Rumus standar % Rerun = Chargeable Rerun / Reportable Billable, Kuota Bebas 5%, Excess Rerun Ditagihkan, & estimasi Rupiah
--   8. Summary per Group/Vendor (fn_cprr_monthly_by_group) & Lock/Unlock BAR snapshot functions

BEGIN;

SET search_path TO lis, public;

-- ============================================================================
-- 1. Enrich lis.infinity_test_recap (backward-compatible untuk data historis)
-- ============================================================================
ALTER TABLE lis.infinity_test_recap
  ADD COLUMN IF NOT EXISTS validated_runs  integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS has_validated   boolean,
  ADD COLUMN IF NOT EXISTS rerun_flag_runs integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS sample_class    varchar(20) NOT NULL DEFAULT 'PATIENT',
  ADD COLUMN IF NOT EXISTS val_date        date,
  ADD COLUMN IF NOT EXISTS flag_codes      text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_inf_test_recap_sample_class'
      AND conrelid = 'lis.infinity_test_recap'::regclass
  ) THEN
    ALTER TABLE lis.infinity_test_recap
      ADD CONSTRAINT chk_inf_test_recap_sample_class
      CHECK (sample_class IN ('PATIENT', 'QC', 'CALIBRATOR', 'CONTROL', 'NON_PATIENT'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_inf_test_recap_rot_periode
  ON lis.infinity_test_recap (r_order_tests, periode);

CREATE INDEX IF NOT EXISTS idx_inf_test_recap_period_class
  ON lis.infinity_test_recap (periode, sample_class);

-- ============================================================================
-- 2. Enrich lis.infinity_test_master (is_calculated & is_billable, qty >= 0)
-- ============================================================================
ALTER TABLE lis.infinity_test_master
  ADD COLUMN IF NOT EXISTS is_calculated boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS is_billable   boolean NOT NULL DEFAULT true;

ALTER TABLE lis.infinity_test_master
  DROP CONSTRAINT IF EXISTS chk_infinity_test_master_reagent_per_test;

ALTER TABLE lis.infinity_test_master
  ADD CONSTRAINT chk_infinity_test_master_reagent_per_test
  CHECK (reagent_per_test >= 0);

-- ============================================================================
-- 3. Parameter kontrak per Group Instrument / Vendor
-- ============================================================================
ALTER TABLE lis.infinity_instrument_group
  ADD COLUMN IF NOT EXISTS rerun_threshold_pct  numeric(5,2) NOT NULL DEFAULT 5.00,
  ADD COLUMN IF NOT EXISTS qc_overhead_warn_pct numeric(5,2) NOT NULL DEFAULT 15.00,
  ADD COLUMN IF NOT EXISTS monthly_min_volume   integer NOT NULL DEFAULT 0;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_inf_inst_group_rerun_thr'
      AND conrelid = 'lis.infinity_instrument_group'::regclass
  ) THEN
    ALTER TABLE lis.infinity_instrument_group
      ADD CONSTRAINT chk_inf_inst_group_rerun_thr
      CHECK (rerun_threshold_pct >= 0 AND rerun_threshold_pct <= 100);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_inf_inst_group_qc_warn'
      AND conrelid = 'lis.infinity_instrument_group'::regclass
  ) THEN
    ALTER TABLE lis.infinity_instrument_group
      ADD CONSTRAINT chk_inf_inst_group_qc_warn
      CHECK (qc_overhead_warn_pct >= 0 AND qc_overhead_warn_pct <= 200);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_inf_inst_group_min_vol'
      AND conrelid = 'lis.infinity_instrument_group'::regclass
  ) THEN
    ALTER TABLE lis.infinity_instrument_group
      ADD CONSTRAINT chk_inf_inst_group_min_vol
      CHECK (monthly_min_volume >= 0);
  END IF;
END $$;

-- ============================================================================
-- 4. Ledger Penyesuaian & Sengketa Bilateral (Vendor Fault / CITO / Exclude)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.cprr_reconcile_adjustment (
  id               bigserial    PRIMARY KEY,
  periode          varchar(6)   NOT NULL,
  r_order_tests    text         NOT NULL,
  adjustment_type  varchar(30)  NOT NULL CHECK (
    adjustment_type IN (
      'VENDOR_FAULT_RERUN',
      'AUTO_DILUTION_EXEMPT',
      'VERIFIED_CITO_BILLABLE',
      'EXCLUDE_NON_BILLABLE'
    )
  ),
  exempt_rerun_qty integer      NOT NULL DEFAULT 0 CHECK (exempt_rerun_qty >= 0),
  reason           text         NOT NULL,
  ticket_ref       varchar(80),
  created_by       text,
  approved_by      text,
  created_at       timestamptz  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at       timestamptz  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (periode, r_order_tests)
);

CREATE INDEX IF NOT EXISTS idx_cprr_reconcile_adj_period_type
  ON lis.cprr_reconcile_adjustment (periode, adjustment_type);

-- ============================================================================
-- 5. Snapshot Immutable Lock Periode / Berita Acara Rekonsiliasi (BAR)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.cprr_period_lock (
  id           bigserial    PRIMARY KEY,
  periode      varchar(6)   NOT NULL,
  group_code   varchar(30)  NOT NULL DEFAULT '',
  bar_number   varchar(80)  NOT NULL,
  status       varchar(20)  NOT NULL DEFAULT 'LOCKED' CHECK (status IN ('LOCKED', 'REOPENED')),
  locked_by    text         NOT NULL,
  locked_at    timestamptz  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  vendor_pic   text,
  rs_pic       text,
  notes        text,
  kpi_json     jsonb        NOT NULL DEFAULT '{}'::jsonb,
  reagent_json jsonb        NOT NULL DEFAULT '[]'::jsonb,
  UNIQUE (periode, group_code)
);

CREATE INDEX IF NOT EXISTS idx_cprr_period_lock_status
  ON lis.cprr_period_lock (periode, status);

-- ============================================================================
-- 6. Partial index ringan order_header / order_detail untuk kecualikan batal/rujuk
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_order_header_batal_keys
  ON lis.order_header (host_nomor, nomor)
  WHERE COALESCE(flgbatal, 'N') = 'Y';

CREATE INDEX IF NOT EXISTS idx_order_detail_rujuk_hd_kd
  ON lis.order_detail (header_id, test_kode)
  WHERE COALESCE(flg_rujuk, 'N') = 'Y';

-- Upgrade fn_simrs_monthly_orders_by_kd agar order batal / rujuk keluar tidak dihitung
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
  wt_valid AS (
    SELECT wm.kd
    FROM wt_month wm
    WHERE NOT EXISTS (
      SELECT 1
      FROM lis.order_header oh
      WHERE COALESCE(oh.flgbatal, 'N') = 'Y'
        AND (oh.host_nomor = wm.no_pendaftaran OR oh.nomor = wm.no_pendaftaran)
    )
    AND NOT EXISTS (
      SELECT 1
      FROM lis.order_header oh
      JOIN lis.order_detail od
        ON od.header_id = oh.id
      WHERE COALESCE(od.flg_rujuk, 'N') = 'Y'
        AND (oh.host_nomor = wm.no_pendaftaran OR oh.nomor = wm.no_pendaftaran)
        AND UPPER(BTRIM(od.test_kode)) = UPPER(BTRIM(wm.kd))
    )
  )
  SELECT
    wv.kd AS kd_tindakan,
    COUNT(*)::bigint AS order_cnt
  FROM wt_valid wv
  GROUP BY wv.kd;
END
$fn$;

-- ============================================================================
-- 7. Drop fungsi & view lama sebelum recreate dengan skema adil & lengkap
-- ============================================================================
DROP FUNCTION IF EXISTS lis.fn_cprr_lock_period(varchar, text, text, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_unlock_period(varchar, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_group(varchar);

DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(varchar, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent(varchar, text, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_detail(varchar, text, text, text, text, text);

DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_kpi(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_by_reagent(varchar, text, text);
DROP FUNCTION IF EXISTS lis.fn_cprr_monthly_detail(varchar, text, text, text, text);

DROP VIEW IF EXISTS lis.v_infinity_recap_summary_by_tindakan;
DROP VIEW IF EXISTS lis.v_infinity_recap_reconcile;

-- ============================================================================
-- 8. View Rekonsiliasi & Audit (memuat status validasi, non-billable, & dispute)
-- ============================================================================
CREATE OR REPLACE VIEW lis.v_infinity_recap_reconcile AS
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
  r.ticket_ref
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
-- 9. Fungsi KPI Bulanan CPRR Standar Adil (Reportable = penyebut % Rerun)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_kpi(
  p_periode    varchar(6),
  p_instrument text DEFAULT '',
  p_group_code text DEFAULT ''
)
RETURNS TABLE(
  periode                   varchar(6),
  period_label              text,
  simrs_total_orders        bigint,
  simrs_mapped_orders       bigint,
  total_reportable_tests    bigint,
  total_runs                bigint,
  total_reagent_used        numeric,
  total_rerun_count         bigint,
  overall_rerun_pct         numeric,
  matched_tests             bigint,
  unmatched_tests           bigint,
  matched_pct               numeric,
  rerun_threshold_pct       numeric,
  vendor_fault_rerun        bigint,
  chargeable_rerun_count    bigint,
  free_rerun_quota          bigint,
  billable_excess_rerun     bigint,
  total_billable_tests      bigint,
  est_reportable_cost       numeric,
  est_excess_rerun_cost     numeric,
  est_total_billable_cost   numeric,
  qc_cal_runs               bigint,
  qc_cal_overhead_pct       numeric,
  non_billable_excluded_runs bigint,
  period_lock_status        text,
  bar_number                text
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
      COALESCE(SUM(ot_runs) FILTER (WHERE is_qc_cal_ot), 0)::bigint AS qc_cal_runs_cnt,
      COALESCE(SUM(ot_runs) FILTER (WHERE NOT is_billable_ot AND NOT is_qc_cal_ot), 0)::bigint AS non_billable_runs_cnt
    FROM ot_final
  ),
  billed AS (
    SELECT
      ia.*,
      cfg.thr_pct,
      FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(ia.chargeable_rerun_cnt - FLOOR(ia.reportable_tests * cfg.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM inf_agg ia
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
    b.qc_cal_runs_cnt AS qc_cal_runs,
    COALESCE(ROUND(100.0 * b.qc_cal_runs_cnt / NULLIF(b.reportable_tests, 0), 2), 0.00)::numeric(6,2) AS qc_cal_overhead_pct,
    b.non_billable_runs_cnt AS non_billable_excluded_runs,
    li.lock_status AS period_lock_status,
    li.bar_no AS bar_number
  FROM simrs_agg sa
  CROSS JOIN billed b
  CROSS JOIN lock_info li;
$fn$;

-- ============================================================================
-- 10. Ringkasan Adil per Group Instrument / Vendor (batas 5% independen per kontrak)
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
  bar_number                 text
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
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot), 0)::bigint AS qc_cal_runs,
      COALESCE(SUM(f.ot_runs) FILTER (WHERE NOT f.is_billable_ot AND NOT f.is_qc_cal_ot), 0)::bigint AS non_billable_excluded_runs,
      COUNT(*) FILTER (WHERE f.is_billable_ot AND f.is_matched_ot)::bigint AS matched_cnt
    FROM ot_final f
    GROUP BY f.g_code
  ),
  billed AS (
    SELECT
      ga.*,
      FLOOR(ga.reportable_tests * ga.thr_pct / 100.0)::bigint AS free_quota,
      GREATEST(ga.chargeable_rerun - FLOOR(ga.reportable_tests * ga.thr_pct / 100.0)::bigint, 0)::bigint AS excess_rr
    FROM grp_agg ga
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
    )::text AS bar_number
  FROM billed b
  LEFT JOIN lis.cprr_period_lock lk
    ON lk.periode = p_periode
   AND lk.group_code = UPPER(BTRIM(b.g_code))
  LEFT JOIN lis.cprr_period_lock lk_all
    ON lk_all.periode = p_periode
   AND lk_all.group_code = ''
  ORDER BY b.sort_ord ASC, b.total_runs DESC, b.group_name ASC;
$fn$;

-- ============================================================================
-- 11. Ringkasan per Reagen (Reportable sebagai penyebut % Rerun + Excess 5%)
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
  qc_cal_runs           bigint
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
      COALESCE(SUM(f.ot_runs) FILTER (WHERE f.is_qc_cal_ot), 0)::bigint AS qc_cal_runs
    FROM ot_final f
    GROUP BY f.r_code, f.r_name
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
    b.qc_cal_runs
  FROM billed b
  LEFT JOIN simrs_by_reagent sr
    ON sr.r_code = b.r_code
   AND sr.r_name = b.r_name
  ORDER BY b.total_runs DESC, b.r_name ASC;
$fn$;

-- ============================================================================
-- 12. Detail Perbandingan SIMRS vs Infinity (Grain r_order_tests, simrs_gap akurat)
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
      v.is_calculated,
      v.unit_cost,
      CASE
        WHEN v.is_calculated THEN 0.000
        ELSE COALESCE(im.reagent_per_test, 1.000)
      END AS r_per_test,
      v.r_order_tests,
      v.jum,
      v.is_billable_reportable,
      v.adjustment_type,
      v.exempt_rerun_qty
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
  ot_det AS (
    SELECT
      b.r_code,
      b.r_name,
      b.r_tests,
      b.t_name,
      b.ext_code,
      b.kd_tindakan,
      b.nm_tindakan,
      b.reconcile_status,
      BOOL_OR(b.is_calculated) AS is_calculated,
      MAX(b.unit_cost)::numeric(14,2) AS unit_cost,
      b.r_order_tests,
      BOOL_OR(b.is_billable_reportable) AS is_billable_ot,
      BOOL_OR(b.reconcile_status = 'MATCHED') AS is_matched_ot,
      SUM(b.jum)::bigint AS ot_runs,
      SUM(b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      MAX(b.adjustment_type) AS adjustment_type,
      MAX(b.exempt_rerun_qty) AS exempt_rerun_qty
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
      b.kd_tindakan, b.nm_tindakan, b.reconcile_status, b.r_order_tests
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
-- 13. Fungsi Lock / Unlock Periode BAR Snapshot
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_lock_period(
  p_periode    varchar(6),
  p_group_code text DEFAULT '',
  p_actor      text DEFAULT 'openlab',
  p_rs_pic     text DEFAULT '',
  p_vendor_pic text DEFAULT '',
  p_notes      text DEFAULT ''
)
RETURNS TABLE(bar_number text, locked_at timestamptz)
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_grp      text := UPPER(BTRIM(COALESCE(p_group_code, '')));
  v_bar      text;
  v_kpi      jsonb;
  v_reag     jsonb;
  v_locked   timestamptz;
BEGIN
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

  SELECT COALESCE(jsonb_agg(to_jsonb(r.*)), '[]'::jsonb) INTO v_reag
  FROM lis.fn_cprr_monthly_by_reagent(p_periode, '', v_grp) r;

  INSERT INTO lis.cprr_period_lock (
    periode, group_code, bar_number, status, locked_by, locked_at,
    vendor_pic, rs_pic, notes, kpi_json, reagent_json
  )
  VALUES (
    BTRIM(p_periode), v_grp, v_bar, 'LOCKED', COALESCE(NULLIF(BTRIM(p_actor), ''), 'openlab'),
    CURRENT_TIMESTAMP, NULLIF(BTRIM(p_vendor_pic), ''), NULLIF(BTRIM(p_rs_pic), ''),
    NULLIF(BTRIM(p_notes), ''), COALESCE(v_kpi, '{}'::jsonb), COALESCE(v_reag, '[]'::jsonb)
  )
  ON CONFLICT (periode, group_code) DO UPDATE SET
    bar_number   = EXCLUDED.bar_number,
    status       = 'LOCKED',
    locked_by    = EXCLUDED.locked_by,
    locked_at    = CURRENT_TIMESTAMP,
    vendor_pic   = COALESCE(EXCLUDED.vendor_pic, lis.cprr_period_lock.vendor_pic),
    rs_pic       = COALESCE(EXCLUDED.rs_pic, lis.cprr_period_lock.rs_pic),
    notes        = COALESCE(EXCLUDED.notes, lis.cprr_period_lock.notes),
    kpi_json     = EXCLUDED.kpi_json,
    reagent_json = EXCLUDED.reagent_json
  RETURNING lis.cprr_period_lock.locked_at INTO v_locked;

  RETURN QUERY SELECT v_bar, v_locked;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_unlock_period(
  p_periode    varchar(6),
  p_group_code text DEFAULT '',
  p_actor      text DEFAULT 'openlab',
  p_notes      text DEFAULT ''
)
RETURNS boolean
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_grp text := UPPER(BTRIM(COALESCE(p_group_code, '')));
  v_cnt integer := 0;
BEGIN
  UPDATE lis.cprr_period_lock
  SET status = 'REOPENED',
      notes  = CONCAT_WS(
        ' | ',
        NULLIF(BTRIM(notes), ''),
        format('REOPENED by %s at %s (%s)',
          COALESCE(NULLIF(BTRIM(p_actor), ''), 'openlab'),
          to_char(CURRENT_TIMESTAMP, 'YYYY-MM-DD HH24:MI'),
          COALESCE(NULLIF(BTRIM(p_notes), ''), '-')
        )
      )
  WHERE periode = BTRIM(p_periode)
    AND group_code = v_grp
    AND status = 'LOCKED';

  GET DIAGNOSTICS v_cnt = ROW_COUNT;
  RETURN v_cnt > 0;
END
$fn$;

-- ============================================================================
-- 14. Ownership & Permissions untuk lis_owner & lis_app
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.cprr_reconcile_adjustment OWNER TO lis_owner;
    ALTER TABLE lis.cprr_period_lock OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_summary_by_tindakan OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_lock_period(varchar, text, text, text, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_unlock_period(varchar, text, text, text) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE lis.cprr_reconcile_adjustment, lis.cprr_period_lock
      TO lis_app;
    GRANT USAGE, SELECT
      ON SEQUENCE lis.cprr_reconcile_adjustment_id_seq, lis.cprr_period_lock_id_seq
      TO lis_app;
    GRANT SELECT
      ON TABLE lis.v_infinity_recap_reconcile, lis.v_infinity_recap_summary_by_tindakan
      TO lis_app;
    GRANT EXECUTE
      ON FUNCTION
        lis.fn_simrs_monthly_orders_by_kd(varchar),
        lis.fn_cprr_monthly_kpi(varchar, text, text),
        lis.fn_cprr_monthly_by_group(varchar),
        lis.fn_cprr_monthly_by_reagent(varchar, text, text),
        lis.fn_cprr_monthly_detail(varchar, text, text, text, text),
        lis.fn_cprr_lock_period(varchar, text, text, text, text, text),
        lis.fn_cprr_unlock_period(varchar, text, text, text)
      TO lis_app;
  END IF;
END $$;

COMMIT;
