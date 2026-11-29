-- 0033_cprr_fact_speedup.sql
-- Percepatan radikal Laporan CPRR Infinity untuk dataset besar.
--
-- Masalah terukur (dev, periode 202611, 4.75 jt baris recap):
--   * fn_cprr_monthly_detail   ~5.2-9.4 dtk per klik tab
--   * fn_cprr_monthly_by_reagent ~2.8-9.0 dtk
--   * fn_cprr_monthly_by_group ~0.8-5.3 dtk
--   * fn_cprr_monthly_kpi      ~1.4 dtk
--   * fn_cprr_audit_rows       ERROR "column reference r_tests is ambiguous"
--   * dropdown periode & alat (recursive CTE) 6.8 dtk + 18 dtk
--
-- Akar masalah: seluruh enrichment (join master, adjustment, helper tabel,
-- rerun, status rekonsiliasi, pencocokan SIMRS per baris) diulang setiap
-- klik tab. Solusi: tabel fakta per periode (lis.cprr_period_fact) yang
-- dibangun sekali, lalu reader hanya mengagregasi fakta.
--
-- Isi migrasi:
--   1. Tabel lis.cprr_period_fact + lis.cprr_period_state + lis.cprr_period_dirty
--   2. Builder fn_cprr_build_rows (inti) / fn_cprr_rebuild_facts (1 periode)
--      / fn_cprr_rebuild_facts_all (backfill)
--   3. Antrian dirty per r_order_tests: trigger recap mencatat key yang
--      berubah; pembaca berikutnya hanya membangun ulang key itu
--      (fn_cprr_apply_dirty, >20.000 key = rebuild penuh). Trigger
--      cprr_reconcile_adjustment menandai periode stale penuh.
--   4. fn_cprr_ensure_period: full rebuild saat stale/tanpa state, selain
--      itu apply dirty (advisory xact lock per periode)
--   5. Reader functions ditulis ulang (KPI, by_group, by_reagent, detail,
--      qc_cal_detail, audit_rows) — signature & kolom output identik
--   6. fn_cprr_period_options + fn_cprr_instrument_options utk dropdown
--   7. Backfill, ownership, grants, ANALYZE
-- Idempotent dan aman dijalankan ulang.

BEGIN;

-- ============================================================================
-- 1. Tabel Fakta per Periode
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.cprr_period_fact (
  periode                varchar(6)   NOT NULL,
  r_order_tests          text         NOT NULL,
  instrument_id          text         NOT NULL DEFAULT '',
  work_unit              text         NOT NULL DEFAULT '',
  r_tests                text         NOT NULL,
  ext_sample_id          text,
  module_id              text,
  instrument_name        text,
  sample_class           varchar(20),
  jum                    integer      NOT NULL,
  has_validated          boolean,
  has_patient            boolean,
  flag_codes             varchar(60),
  dilution_runs          integer,
  reagent_lot            varchar(60),
  order_origin           varchar(40),
  register_user          varchar(80),
  rack_info              varchar(60),
  r_code                 text         NOT NULL,
  r_name                 text         NOT NULL,
  test_name              text         NOT NULL,
  external_code          text,
  group_code             text         NOT NULL,
  group_name             text         NOT NULL,
  vendor_name            text         NOT NULL,
  unit_cost              numeric(14,2) NOT NULL,
  reagent_per_test       numeric(14,3) NOT NULL,
  is_calculated          boolean      NOT NULL,
  is_billable_reportable boolean      NOT NULL,
  is_qc_cal              boolean      NOT NULL,
  is_legacy_cal          boolean      NOT NULL,
  is_multi_row           boolean      NOT NULL,
  reconcile_status       text         NOT NULL,
  kd_tindakan            varchar(20),
  nm_tindakan            text,
  rerun_count            bigint       NOT NULL,
  adjustment_type        varchar(30),
  adjustment_reason      varchar(255),
  ticket_ref             varchar(80),
  exempt_rerun_qty       integer      NOT NULL DEFAULT 0,
  built_at               timestamptz  NOT NULL DEFAULT now(),
  CONSTRAINT pk_cprr_period_fact PRIMARY KEY (periode, r_order_tests, instrument_id, work_unit)
);

CREATE INDEX IF NOT EXISTS ix_cprr_fact_period_instrument
  ON lis.cprr_period_fact (periode, instrument_id);

CREATE INDEX IF NOT EXISTS ix_cprr_fact_period_rtests
  ON lis.cprr_period_fact (periode, r_tests);

CREATE INDEX IF NOT EXISTS ix_cprr_fact_instrument
  ON lis.cprr_period_fact (instrument_id)
  WHERE instrument_id <> '';

CREATE INDEX IF NOT EXISTS ix_cprr_fact_audit
  ON lis.cprr_period_fact (periode, rerun_count DESC, jum DESC)
  WHERE reconcile_status <> 'MATCHED'
     OR rerun_count > 0
     OR adjustment_type IS NOT NULL;

CREATE TABLE IF NOT EXISTS lis.cprr_period_state (
  periode       varchar(6)  PRIMARY KEY,
  fact_stale    boolean     NOT NULL DEFAULT true,
  fact_built_at timestamptz,
  fact_rows     bigint      NOT NULL DEFAULT 0
);

-- Antrian key kotor: trigger recap mencatat (periode, r_order_tests) yang berubah,
-- bukan menandai satu periode stale, supaya pembaca hanya membangun ulang key itu.
CREATE TABLE IF NOT EXISTS lis.cprr_period_dirty (
  periode       varchar(6)  NOT NULL,
  r_order_tests text        NOT NULL,
  flagged_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT pk_cprr_period_dirty PRIMARY KEY (periode, r_order_tests)
);

-- ============================================================================
-- 2. Invalidation Helper
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_mark_stale(p_periodes varchar(6)[])
RETURNS void
LANGUAGE sql
SECURITY DEFINER
AS $fn$
  INSERT INTO lis.cprr_period_state (periode, fact_stale)
  SELECT DISTINCT p, true
  FROM UNNEST(p_periodes) AS p
  WHERE p IS NOT NULL AND BTRIM(p) <> ''
  ON CONFLICT (periode) DO UPDATE SET fact_stale = true;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_mark_dirty(p_periodes varchar(6)[], p_rots text[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  -- Periode yang belum pernah dibangun: buat state stale agar muncul di
  -- dropdown periode dan ensure berikutnya melakukan full build.
  INSERT INTO lis.cprr_period_state (periode, fact_stale)
  SELECT DISTINCT t.pid, true
  FROM UNNEST(p_periodes, p_rots) AS t(pid, rot)
  WHERE t.pid IS NOT NULL
    AND t.pid ~ '^\d{6}$'
    AND COALESCE(BTRIM(t.rot), '') <> ''
  ON CONFLICT (periode) DO NOTHING;

  INSERT INTO lis.cprr_period_dirty (periode, r_order_tests)
  SELECT DISTINCT pid, rot
  FROM UNNEST(p_periodes, p_rots) AS t(pid, rot)
  WHERE pid IS NOT NULL
    AND pid ~ '^\d{6}$'
    AND COALESCE(BTRIM(rot), '') <> ''
  ON CONFLICT (periode, r_order_tests) DO UPDATE
    SET flagged_at = clock_timestamp();
END
$fn$;

-- ============================================================================
-- 3. Builder Tabel Fakta
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_build_rows(p_periode varchar(6), p_keys text[] DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET work_mem = '96MB'
AS $fn$
DECLARE
  v_per varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_cnt bigint := 0;
BEGIN
  IF v_per !~ '^\d{6}$' THEN
    RETURN 0;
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
  RETURN v_cnt;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_rebuild_facts(p_periode varchar(6))
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_per varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_cnt bigint := 0;
BEGIN
  IF v_per !~ '^\d{6}$' THEN
    RETURN 0;
  END IF;

  v_cnt := lis.fn_cprr_build_rows(v_per, NULL);

  DELETE FROM lis.cprr_period_dirty WHERE periode = v_per;

  INSERT INTO lis.cprr_period_state (periode, fact_stale, fact_built_at, fact_rows)
  VALUES (v_per, false, now(), v_cnt)
  ON CONFLICT (periode) DO UPDATE
    SET fact_stale = false,
        fact_built_at = EXCLUDED.fact_built_at,
        fact_rows = EXCLUDED.fact_rows;

  RETURN v_cnt;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_apply_dirty(p_periode varchar(6))
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_per  varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_keys text[];
  v_cnt  bigint := 0;
BEGIN
  IF v_per !~ '^\d{6}$' THEN
    RETURN 0;
  END IF;

  -- Ambil dan bersihkan antrian lebih dulu: baris dirty yang masuk setelah titik ini
  -- (dari transaksi recap lain) tetap tersisa untuk apply berikutnya.
  WITH gone AS (
    DELETE FROM lis.cprr_period_dirty d
    WHERE d.periode = v_per
    RETURNING d.r_order_tests
  )
  SELECT ARRAY_AGG(g.r_order_tests) INTO v_keys FROM gone g;

  IF v_keys IS NULL OR CARDINALITY(v_keys) = 0 THEN
    RETURN 0;
  END IF;

  IF CARDINALITY(v_keys) > 20000 THEN
    RETURN lis.fn_cprr_rebuild_facts(v_per);
  END IF;

  v_cnt := lis.fn_cprr_build_rows(v_per, v_keys);

  UPDATE lis.cprr_period_state s
     SET fact_stale = false,
         fact_built_at = now(),
         fact_rows = (SELECT COUNT(*) FROM lis.cprr_period_fact f WHERE f.periode = v_per)
   WHERE s.periode = v_per;

  RETURN v_cnt;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_rebuild_facts_all()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_per varchar(6);
  v_n integer := 0;
BEGIN
  FOR v_per IN
    SELECT DISTINCT r.periode::varchar(6)
    FROM lis.infinity_test_recap r
    WHERE r.periode ~ '^\d{6}$'
    ORDER BY 1
  LOOP
    PERFORM lis.fn_cprr_rebuild_facts(v_per);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END
$fn$;

-- ============================================================================
-- 4. Lazy Ensure (advisory lock per periode; rebuild penuh hanya saat stale)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_ensure_period(p_periode varchar(6))
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
DECLARE
  v_per   varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_stale boolean;
  v_found boolean;
  v_dirty boolean;
BEGIN
  IF v_per = '' THEN
    RETURN;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('lis.cprr.fact:' || v_per, 0));

  SELECT s.fact_stale
    INTO v_stale
  FROM lis.cprr_period_state s
  WHERE s.periode = v_per;
  v_found := FOUND;

  IF (NOT v_found) OR v_stale THEN
    PERFORM lis.fn_cprr_rebuild_facts(v_per);
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM lis.cprr_period_dirty d WHERE d.periode = v_per
  ) INTO v_dirty;

  IF v_dirty THEN
    PERFORM lis.fn_cprr_apply_dirty(v_per);
  END IF;
END
$fn$;

-- ============================================================================
-- 5. Trigger Recap: tandai periode kotor (helper tabel tetap seperti 0031)
-- ============================================================================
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
  PERFORM lis.fn_cprr_mark_dirty(v_ps, v_prs);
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
  PERFORM lis.fn_cprr_mark_dirty(v_ps, v_prs);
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
  PERFORM lis.fn_cprr_mark_dirty(v_ps, v_prs);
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
  DELETE FROM lis.cprr_period_fact;
  DELETE FROM lis.cprr_period_dirty;
  UPDATE lis.cprr_period_state SET fact_stale = true, fact_rows = 0;
  RETURN NULL;
END
$fn$;

-- ============================================================================
-- 6. Trigger Penyesuaian Audit: periode jadi kotor
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.trg_cprr_adj_fact_stale_ins()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  PERFORM lis.fn_cprr_mark_stale(ARRAY(SELECT DISTINCT periode::varchar(6) FROM new_rows));
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_cprr_adj_fact_stale_upd()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  PERFORM lis.fn_cprr_mark_stale(ARRAY(
    SELECT DISTINCT periode::varchar(6) FROM old_rows
    UNION
    SELECT DISTINCT periode::varchar(6) FROM new_rows
  ));
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_cprr_adj_fact_stale_del()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  PERFORM lis.fn_cprr_mark_stale(ARRAY(SELECT DISTINCT periode::varchar(6) FROM old_rows));
  RETURN NULL;
END
$fn$;

DROP TRIGGER IF EXISTS trg_cprr_adj_fact_stale_ins ON lis.cprr_reconcile_adjustment;
DROP TRIGGER IF EXISTS trg_cprr_adj_fact_stale_upd ON lis.cprr_reconcile_adjustment;
DROP TRIGGER IF EXISTS trg_cprr_adj_fact_stale_del ON lis.cprr_reconcile_adjustment;

CREATE TRIGGER trg_cprr_adj_fact_stale_ins
  AFTER INSERT ON lis.cprr_reconcile_adjustment
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_cprr_adj_fact_stale_ins();

CREATE TRIGGER trg_cprr_adj_fact_stale_upd
  AFTER UPDATE ON lis.cprr_reconcile_adjustment
  REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_cprr_adj_fact_stale_upd();

CREATE TRIGGER trg_cprr_adj_fact_stale_del
  AFTER DELETE ON lis.cprr_reconcile_adjustment
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT
  EXECUTE FUNCTION lis.trg_cprr_adj_fact_stale_del();

-- ============================================================================
-- 7. Reader: fn_cprr_monthly_kpi (signature & kolom identik)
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
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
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
$fn$;

-- ============================================================================
-- 8. Reader: fn_cprr_monthly_by_group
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
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
#variable_conflict use_column
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  RETURN QUERY
  WITH base AS (
    SELECT
      COALESCE(NULLIF(BTRIM(f.group_code), ''), '__UNGROUPED__') AS g_code,
      f.group_name,
      f.vendor_name,
      COALESCE(g.rerun_threshold_pct, 5.00)::numeric(5,2) AS thr_pct,
      COALESCE(g.qc_overhead_warn_pct, 15.00)::numeric(5,2) AS qc_warn_pct,
      COALESCE(g.sort_order, 9999) AS sort_ord,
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
    LEFT JOIN lis.infinity_instrument_group g
      ON UPPER(BTRIM(g.group_code)) = UPPER(BTRIM(f.group_code))
    WHERE f.periode = p_periode
  ),
  ot_single AS (
    SELECT
      b.g_code, b.group_name, b.vendor_name, b.thr_pct, b.qc_warn_pct, b.sort_ord,
      b.r_order_tests,
      b.is_billable_reportable AS is_billable_ot,
      b.is_qc_cal AS is_qc_cal_ot,
      b.is_legacy_cal AS is_legacy_cal_ot,
      b.is_matched_ot,
      b.jum::bigint AS ot_runs,
      (b.jum * b.r_per_test)::numeric(14,3) AS ot_reagent_used,
      b.unit_cost, b.adjustment_type, b.exempt_rerun_qty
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
      BOOL_OR(b.is_qc_cal) AS is_qc_cal_ot,
      BOOL_OR(b.is_legacy_cal) AS is_legacy_cal_ot,
      BOOL_OR(b.is_matched_ot) AS is_matched_ot,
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
END
$fn$;

-- ============================================================================
-- 9. Reader: fn_cprr_monthly_by_reagent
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
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
#variable_conflict use_column
DECLARE
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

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
$fn$;

-- ============================================================================
-- 10. Reader: fn_cprr_monthly_detail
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
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
#variable_conflict use_column
DECLARE
  v_reag text := BTRIM(COALESCE(p_reagent, ''));
  v_st   text := BTRIM(COALESCE(p_status, ''));
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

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
$fn$;

-- ============================================================================
-- 11. Reader: fn_cprr_monthly_qc_cal_detail (pat_agg dari tabel fakta)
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
LANGUAGE plpgsql
STABLE
SET work_mem = '64MB'
AS $fn$
#variable_conflict use_column
DECLARE
  v_inst text := BTRIM(COALESCE(p_instrument, ''));
  v_grp  text := BTRIM(COALESCE(p_group_code, ''));
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  RETURN QUERY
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
    GROUP BY COALESCE(b.instrument_id, ''), COALESCE(b.module_id, ''), b.r_tests
  ),
  pat_agg AS (
    SELECT
      COALESCE(f.instrument_id, '') AS instrument_id,
      COALESCE(f.module_id, '') AS module_id,
      f.r_tests,
      COALESCE(SUM(f.jum), 0)::bigint AS patient_runs
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND f.sample_class = 'PATIENT'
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
    GROUP BY COALESCE(f.instrument_id, ''), COALESCE(f.module_id, ''), f.r_tests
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
END
$fn$;

-- ============================================================================
-- 12. Reader: fn_cprr_audit_rows (sekaligus perbaikan bug ambiguitas kolom)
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
#variable_conflict use_column
DECLARE
  v_scope text := UPPER(BTRIM(COALESCE(p_scope, 'ALL')));
  v_inst  text := BTRIM(COALESCE(p_instrument, ''));
  v_grp   text := BTRIM(COALESCE(p_group_code, ''));
  v_lim   integer := GREATEST(COALESCE(p_limit, 1000), 1);
BEGIN
  PERFORM lis.fn_cprr_ensure_period(p_periode);

  RETURN QUERY
  SELECT
    f.reconcile_status,
    f.group_code::varchar(30),
    f.group_name::varchar(100),
    f.vendor_name::varchar(120),
    f.instrument_id,
    f.instrument_name,
    COALESCE(f.module_id, '-'),
    COALESCE(f.ext_sample_id, '-'),
    f.r_order_tests,
    f.r_tests,
    f.test_name,
    f.sample_class,
    COALESCE(f.has_validated, true),
    COALESCE(f.flag_codes, '-')::text,
    f.dilution_runs,
    COALESCE(f.reagent_lot, '-')::text,
    f.jum,
    f.rerun_count,
    COALESCE(f.order_origin, '-')::varchar(40),
    COALESCE(f.register_user, '-')::varchar(80),
    COALESCE(f.rack_info, '-')::varchar(60),
    f.adjustment_type::varchar(30),
    COALESCE(f.adjustment_reason, '')::text,
    COALESCE(f.ticket_ref, '-')::varchar(80)
  FROM lis.cprr_period_fact f
  WHERE f.periode = p_periode
    AND (
      v_scope = 'UNREGISTERED_NO_PATIENT' AND f.reconcile_status = 'UNREGISTERED_NO_PATIENT'
      OR v_scope = 'UNVALIDATED_INST' AND f.reconcile_status = 'UNVALIDATED_NO_RESULT'
      OR v_scope = 'RERUN_ONLY' AND f.rerun_count > 0
      OR v_scope = 'NON_BILLABLE' AND NOT f.is_billable_reportable
      OR v_scope = 'UNMATCHED_BILLABLE' AND f.is_billable_reportable AND f.reconcile_status <> 'MATCHED'
      OR v_scope NOT IN ('UNREGISTERED_NO_PATIENT', 'UNVALIDATED_INST', 'RERUN_ONLY', 'NON_BILLABLE', 'UNMATCHED_BILLABLE')
         AND (f.reconcile_status <> 'MATCHED' OR f.rerun_count > 0 OR f.adjustment_type IS NOT NULL)
    )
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
  ORDER BY (f.adjustment_type IS NOT NULL) DESC, f.rerun_count DESC, f.jum DESC, f.ext_sample_id ASC
  LIMIT v_lim;
END
$fn$;

-- ============================================================================
-- 13. Helper Dropdown (pengganti recursive CTE di Delphi)
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_cprr_period_options()
RETURNS TABLE(periode varchar(6))
LANGUAGE sql
STABLE
AS $fn$
  SELECT s.periode
  FROM lis.cprr_period_state s
  WHERE s.fact_stale OR s.fact_rows > 0
  ORDER BY s.periode DESC;
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_instrument_options(p_group_code text DEFAULT '')
RETURNS TABLE(inst_id text, inst_name text)
LANGUAGE plpgsql
STABLE
AS $fn$
#variable_conflict use_column
DECLARE
  v_grp text := BTRIM(COALESCE(p_group_code, ''));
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
      AND NOT EXISTS (
        SELECT 1 FROM lis.infinity_instrument_master m WHERE m.instrument_id = f.instrument_id
      )
  ) s
  WHERE s.inst_name IS NOT NULL
  ORDER BY s.inst_name ASC, s.inst_id ASC;
END
$fn$;

-- ============================================================================
-- 14. Backfill, Ownership, Grants
-- ============================================================================
SELECT lis.fn_cprr_rebuild_facts_all();

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.cprr_period_fact OWNER TO lis_owner;
    ALTER TABLE lis.cprr_period_state OWNER TO lis_owner;
    ALTER TABLE lis.cprr_period_dirty OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_mark_stale(varchar[]) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_mark_dirty(varchar[], text[]) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_build_rows(varchar, text[]) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_apply_dirty(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_rebuild_facts(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_rebuild_facts_all() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_ensure_period(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_ins() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_upd() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_del() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_cprr_adj_fact_stale_ins() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_cprr_adj_fact_stale_upd() OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_cprr_adj_fact_stale_del() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_group(varchar) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_by_reagent(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_detail(varchar, text, text, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_audit_rows(varchar, text, text, text, integer) OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_period_options() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_cprr_instrument_options(text) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT ON TABLE lis.cprr_period_fact, lis.cprr_period_state TO lis_app;
    GRANT EXECUTE ON FUNCTION
      lis.fn_cprr_ensure_period(varchar),
      lis.fn_cprr_rebuild_facts(varchar),
      lis.fn_cprr_apply_dirty(varchar),
      lis.fn_cprr_period_options(),
      lis.fn_cprr_instrument_options(text),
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

VACUUM (ANALYZE) lis.cprr_period_fact;
ANALYZE lis.cprr_period_state;
ANALYZE lis.infinity_test_recap;