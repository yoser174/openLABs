
-- ============================================================================
-- 0043: percepat sisa biaya tampilan CPRR:
--   1. cache hasil hitung order SIMRS bulanan per (periode, kd_tindakan)
--      dengan invalidasi otomatis (trigger) saat tabel sumber SIMRS berubah.
--   2. pra-agregat patient_runs untuk tab QC/Kalibrasi/Botol.
--   3. partial index urutan Audit Selisih/Rerun.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

-- ---------------------------------------------------------------------------
-- 1. Cache order SIMRS bulanan per kd_tindakan
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lis.cprr_period_simrs_state (
  periode varchar(6) PRIMARY KEY,
  built_at timestamptz NOT NULL DEFAULT now(),
  row_count bigint NOT NULL DEFAULT 0
);

ALTER TABLE lis.cprr_period_simrs_state OWNER TO lis_owner;

CREATE TABLE IF NOT EXISTS lis.cprr_period_simrs_kd (
  periode varchar(6) NOT NULL,
  kd_tindakan varchar(20) NOT NULL,
  order_cnt bigint NOT NULL,
  PRIMARY KEY (periode, kd_tindakan)
);
ALTER TABLE lis.cprr_period_simrs_kd OWNER TO lis_owner;

CREATE OR REPLACE FUNCTION lis.fn_simrs_period_from_text(p_ts text)
 RETURNS varchar(6)
 LANGUAGE sql
 IMMUTABLE
AS $fn$
  SELECT CASE
    WHEN p_ts IS NULL THEN NULL
    WHEN BTRIM(p_ts) ~ '^[0-9]{4}-[0-9]{2}' THEN
      SUBSTRING(BTRIM(p_ts) FROM 1 FOR 4) || SUBSTRING(BTRIM(p_ts) FROM 6 FOR 2)
    WHEN BTRIM(p_ts) ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}' THEN
      SUBSTRING(BTRIM(p_ts) FROM 7 FOR 4) || SUBSTRING(BTRIM(p_ts) FROM 4 FOR 2)
    ELSE NULL
  END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_simrs_periods_for_keys(p_keys text[])
 RETURNS text[]
 LANGUAGE sql
 STABLE
AS $fn$
  SELECT array_agg(DISTINCT p)
  FROM (
    SELECT lis.fn_simrs_period_from_text(wh.tanggal_terima) AS p
    FROM unnest(p_keys) AS k(no_pendaftaran)
    JOIN lis.worklist_header wh ON wh.no_pendaftaran = k.no_pendaftaran
    UNION ALL
    SELECT to_char(wt.tgl_tindakan, 'YYYYMM') AS p
    FROM unnest(p_keys) AS k(no_pendaftaran)
    JOIN lis.worklist_tindakan wt ON wt.no_pendaftaran = k.no_pendaftaran
    WHERE wt.tgl_tindakan IS NOT NULL
  ) s
  WHERE p IS NOT NULL
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_simrs_invalidate(p_periodes text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO pg_catalog, lis
AS $fn$
DECLARE
  v_p text;
BEGIN
  IF p_periodes IS NULL OR COALESCE(array_length(p_periodes, 1), 0) = 0 THEN
    RETURN;
  END IF;
  FOR v_p IN
    SELECT DISTINCT x FROM unnest(p_periodes) AS x
    WHERE x IS NOT NULL AND x <> ''
    ORDER BY 1
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('cprr_simrs_kd:' || v_p));
  END LOOP;
  DELETE FROM lis.cprr_period_simrs_state st WHERE st.periode = ANY(p_periodes);
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_simrs_monthly_orders_by_kd(p_periode character varying)
 RETURNS TABLE(kd_tindakan character varying, order_cnt bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO pg_catalog, lis
AS $function$
#variable_conflict use_column
DECLARE
  v_clean text := BTRIM(COALESCE(p_periode, ''));
BEGIN
  IF v_clean !~ '^\d{6}$' THEN
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM lis.cprr_period_simrs_state s WHERE s.periode = v_clean) THEN
    RETURN QUERY
    SELECT k.kd_tindakan::varchar, k.order_cnt
    FROM lis.cprr_period_simrs_kd k
    WHERE k.periode = v_clean
    ORDER BY k.kd_tindakan;
    RETURN;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('cprr_simrs_kd:' || v_clean));

  IF NOT EXISTS (SELECT 1 FROM lis.cprr_period_simrs_state s WHERE s.periode = v_clean) THEN
    DELETE FROM lis.cprr_period_simrs_kd k WHERE k.periode = v_clean;
    INSERT INTO lis.cprr_period_simrs_kd (periode, kd_tindakan, order_cnt)
    SELECT v_clean::varchar(6), l.kd_tindakan::varchar(20), l.order_cnt
    FROM lis.fn_simrs_monthly_orders_by_kd_live(v_clean) l;
    INSERT INTO lis.cprr_period_simrs_state (periode, built_at, row_count)
    VALUES (
      v_clean::varchar(6),
      now(),
      (SELECT COUNT(*) FROM lis.cprr_period_simrs_kd k WHERE k.periode = v_clean)
    )
    ON CONFLICT (periode) DO UPDATE
      SET built_at = EXCLUDED.built_at,
          row_count = EXCLUDED.row_count;
  END IF;

  RETURN QUERY
  SELECT k.kd_tindakan::varchar, k.order_cnt
  FROM lis.cprr_period_simrs_kd k
  WHERE k.periode = v_clean
  ORDER BY k.kd_tindakan;
END
$function$;

CREATE OR REPLACE FUNCTION lis.trg_cprr_simrs_inv_stmt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO pg_catalog, lis
AS $fn$
DECLARE
  v_periodes text[] := ARRAY[]::text[];
  v_arr text[];
  v_keys text[];
BEGIN
  IF TG_TABLE_NAME = 'worklist_header' THEN
    IF TG_OP = 'INSERT' THEN
      EXECUTE $q$
        SELECT array_agg(DISTINCT p)
        FROM (SELECT lis.fn_simrs_period_from_text(tanggal_terima) AS p FROM new_rows) s
        WHERE p IS NOT NULL $q$ INTO v_arr;
    ELSE
      EXECUTE $q$
        SELECT array_agg(DISTINCT p)
        FROM (SELECT lis.fn_simrs_period_from_text(tanggal_terima) AS p FROM old_rows) s
        WHERE p IS NOT NULL $q$ INTO v_arr;
    END IF;
    v_periodes := COALESCE(v_arr, ARRAY[]::text[]);
  ELSIF TG_TABLE_NAME = 'worklist_tindakan' THEN
    IF TG_OP = 'INSERT' THEN
      EXECUTE $q$
        SELECT array_agg(DISTINCT p) FROM (
          SELECT to_char(n.tgl_tindakan, 'YYYYMM') AS p
          FROM new_rows n WHERE n.tgl_tindakan IS NOT NULL
          UNION
          SELECT lis.fn_simrs_period_from_text(wh.tanggal_terima) AS p
          FROM new_rows n
          JOIN lis.worklist_header wh ON wh.no_pendaftaran = n.no_pendaftaran
          WHERE n.tgl_tindakan IS NULL
        ) s WHERE p IS NOT NULL $q$ INTO v_arr;
    ELSE
      EXECUTE $q$
        SELECT array_agg(DISTINCT p) FROM (
          SELECT to_char(o.tgl_tindakan, 'YYYYMM') AS p
          FROM old_rows o WHERE o.tgl_tindakan IS NOT NULL
          UNION
          SELECT lis.fn_simrs_period_from_text(wh.tanggal_terima) AS p
          FROM old_rows o
          JOIN lis.worklist_header wh ON wh.no_pendaftaran = o.no_pendaftaran
          WHERE o.tgl_tindakan IS NULL
        ) s WHERE p IS NOT NULL $q$ INTO v_arr;
    END IF;
    v_periodes := COALESCE(v_arr, ARRAY[]::text[]);
  ELSIF TG_TABLE_NAME = 'order_header' THEN
    IF TG_OP = 'INSERT' THEN
      EXECUTE $q$
        SELECT array_agg(DISTINCT k) FROM (
          SELECT unnest(ARRAY[host_nomor, nomor]) AS k
          FROM new_rows WHERE flgbatal = 'Y'
        ) s WHERE k IS NOT NULL $q$ INTO v_keys;
    ELSE
      EXECUTE $q$
        SELECT array_agg(DISTINCT k) FROM (
          SELECT unnest(ARRAY[host_nomor, nomor]) AS k
          FROM old_rows
        ) s WHERE k IS NOT NULL $q$ INTO v_keys;
    END IF;
    v_periodes := COALESCE(lis.fn_cprr_simrs_periods_for_keys(v_keys), ARRAY[]::text[]);
  ELSIF TG_TABLE_NAME = 'order_detail' THEN
    IF TG_OP = 'INSERT' THEN
      EXECUTE $q$
        SELECT array_agg(DISTINCT k) FROM (
          SELECT unnest(ARRAY[oh.host_nomor, oh.nomor]) AS k
          FROM new_rows d
          JOIN lis.order_header oh ON oh.id = d.header_id
          WHERE d.flg_rujuk = 'Y'
        ) s WHERE k IS NOT NULL $q$ INTO v_keys;
    ELSE
      EXECUTE $q$
        SELECT array_agg(DISTINCT k) FROM (
          SELECT unnest(ARRAY[oh.host_nomor, oh.nomor]) AS k
          FROM old_rows d
          JOIN lis.order_header oh ON oh.id = d.header_id
          WHERE d.flg_rujuk = 'Y'
        ) s WHERE k IS NOT NULL $q$ INTO v_keys;
    END IF;
    v_periodes := COALESCE(lis.fn_cprr_simrs_periods_for_keys(v_keys), ARRAY[]::text[]);
  END IF;

  PERFORM lis.fn_cprr_simrs_invalidate(v_periodes);
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_cprr_simrs_inv_upd()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO pg_catalog, lis
AS $fn$
DECLARE
  v_periodes text[] := ARRAY[]::text[];
  v_keys text[];
  v_p text;
BEGIN
  IF TG_TABLE_NAME = 'worklist_header' THEN
    v_p := lis.fn_simrs_period_from_text(OLD.tanggal_terima);
    IF v_p IS NOT NULL THEN v_periodes := array_append(v_periodes, v_p); END IF;
    v_p := lis.fn_simrs_period_from_text(NEW.tanggal_terima);
    IF v_p IS NOT NULL THEN v_periodes := array_append(v_periodes, v_p); END IF;
  ELSIF TG_TABLE_NAME = 'worklist_tindakan' THEN
    IF OLD.tgl_tindakan IS NOT NULL THEN
      v_p := to_char(OLD.tgl_tindakan, 'YYYYMM');
    ELSE
      SELECT lis.fn_simrs_period_from_text(wh.tanggal_terima) INTO v_p
      FROM lis.worklist_header wh
      WHERE wh.no_pendaftaran = OLD.no_pendaftaran;
    END IF;
    IF v_p IS NOT NULL THEN v_periodes := array_append(v_periodes, v_p); END IF;

    v_p := NULL;
    IF NEW.tgl_tindakan IS NOT NULL THEN
      v_p := to_char(NEW.tgl_tindakan, 'YYYYMM');
    ELSE
      SELECT lis.fn_simrs_period_from_text(wh.tanggal_terima) INTO v_p
      FROM lis.worklist_header wh
      WHERE wh.no_pendaftaran = NEW.no_pendaftaran;
    END IF;
    IF v_p IS NOT NULL THEN v_periodes := array_append(v_periodes, v_p); END IF;
  ELSIF TG_TABLE_NAME = 'order_header' THEN
    v_keys := ARRAY[OLD.host_nomor, OLD.nomor, NEW.host_nomor, NEW.nomor];
    v_periodes := COALESCE(lis.fn_cprr_simrs_periods_for_keys(v_keys), ARRAY[]::text[]);
  ELSIF TG_TABLE_NAME = 'order_detail' THEN
    IF OLD.flg_rujuk = 'Y' THEN
      SELECT array_agg(DISTINCT k) INTO v_keys FROM (
        SELECT unnest(ARRAY[oh.host_nomor, oh.nomor]) AS k
        FROM lis.order_header oh WHERE oh.id = OLD.header_id
      ) s WHERE k IS NOT NULL;
      v_periodes := v_periodes || COALESCE(lis.fn_cprr_simrs_periods_for_keys(v_keys), ARRAY[]::text[]);
    END IF;
    IF NEW.flg_rujuk = 'Y' THEN
      SELECT array_agg(DISTINCT k) INTO v_keys FROM (
        SELECT unnest(ARRAY[oh.host_nomor, oh.nomor]) AS k
        FROM lis.order_header oh WHERE oh.id = NEW.header_id
      ) s WHERE k IS NOT NULL;
      v_periodes := v_periodes || COALESCE(lis.fn_cprr_simrs_periods_for_keys(v_keys), ARRAY[]::text[]);
    END IF;
  END IF;

  PERFORM lis.fn_cprr_simrs_invalidate(v_periodes);
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.trg_cprr_simrs_inv_trunc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO pg_catalog, lis
AS $fn$
BEGIN
  DELETE FROM lis.cprr_period_simrs_state;
  DELETE FROM lis.cprr_period_simrs_kd;
  RETURN NULL;
END
$fn$;

-- ---------------------------------------------------------------------------
-- 2. Pra-agregat patient runs untuk tab QC/Kalibrasi/Botol
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lis.cprr_period_qc_patient_fact (
  periode varchar(6) NOT NULL,
  group_code text NOT NULL,
  instrument_id text NOT NULL,
  instrument_name text NOT NULL,
  module_id text NOT NULL,
  r_tests text NOT NULL,
  row_count bigint NOT NULL DEFAULT 0,
  patient_runs bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (periode, group_code, instrument_id, instrument_name, module_id, r_tests)
);
ALTER TABLE lis.cprr_period_qc_patient_fact OWNER TO lis_owner;

CREATE OR REPLACE FUNCTION lis.fn_cprr_agg_qc_patient_delta(
  p_periode varchar(6), p_keys text[], p_sign integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET work_mem TO '64MB'
AS $fn$
BEGIN
  WITH agg AS (
    SELECT
      COALESCE(f.group_code, chr(1)) AS g_code,
      COALESCE(f.instrument_id, '') AS inst_id,
      COALESCE(f.instrument_name, '') AS inst_name,
      COALESCE(f.module_id, '') AS mod_id,
      f.r_tests,
      COUNT(*)::bigint AS row_count,
      COALESCE(SUM(f.jum), 0)::bigint AS patient_runs
    FROM lis.cprr_period_fact f
    WHERE f.periode = p_periode
      AND f.sample_class = 'PATIENT'
      AND (p_keys IS NULL OR f.r_order_tests = ANY (p_keys))
    GROUP BY
      COALESCE(f.group_code, chr(1)),
      COALESCE(f.instrument_id, ''),
      COALESCE(f.instrument_name, ''),
      COALESCE(f.module_id, ''),
      f.r_tests
  )
  INSERT INTO lis.cprr_period_qc_patient_fact (
    periode, group_code, instrument_id, instrument_name, module_id, r_tests,
    row_count, patient_runs
  )
  SELECT p_periode, g_code, inst_id, inst_name, mod_id, r_tests, row_count, patient_runs
  FROM agg
  ON CONFLICT (periode, group_code, instrument_id, instrument_name, module_id, r_tests)
  DO UPDATE SET
    row_count = cprr_period_qc_patient_fact.row_count + p_sign * EXCLUDED.row_count,
    patient_runs = cprr_period_qc_patient_fact.patient_runs + p_sign * EXCLUDED.patient_runs;

  DELETE FROM lis.cprr_period_qc_patient_fact
  WHERE periode = p_periode
    AND row_count = 0;
END
$fn$;

-- ---------------------------------------------------------------------------
-- 3. Index urutan audit (partial, hanya baris yang relevan audit)
--    Dibuat CONCURRENTLY di bagian akhir file, di luar transaksi, agar tidak
--    memblokir tulis pada cprr_period_fact di production.
-- ---------------------------------------------------------------------------


CREATE OR REPLACE FUNCTION lis.fn_simrs_monthly_orders_by_kd_live(p_periode character varying)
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

CREATE OR REPLACE FUNCTION lis.fn_cprr_monthly_qc_cal_detail(p_periode character varying, p_instrument text DEFAULT ''::text, p_group_code text DEFAULT ''::text)
 RETURNS TABLE(group_name text, vendor_name text, instrument_id text, instrument_name text, module_id text, r_tests text, test_name text, reagent_code text, reagent_name text, qc_runs bigint, cal_runs bigint, total_qc_cal_runs bigint, manual_runs bigint, alarm_runs bigint, control_names text, bottles_loaded bigint, bottles_discarded bigint, distinct_lots bigint, lot_numbers text, tests_per_bottle integer, patient_runs bigint, est_bottle_capacity bigint, reagent_yield_pct numeric)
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
      p.instrument_id,
      p.module_id,
      p.r_tests,
      COALESCE(SUM(p.patient_runs), 0)::bigint AS patient_runs
    FROM lis.cprr_period_qc_patient_fact p
    WHERE p.periode = p_periode
      AND (
        v_inst = ''
        OR (v_inst = '__MANUAL__' AND p.instrument_id = '')
        OR p.instrument_id = v_inst
        OR p.instrument_name ILIKE ('%' || v_inst || '%')
      )
      AND (
        v_grp = ''
        OR (v_grp = '__UNGROUPED__' AND p.group_code = '')
        OR UPPER(BTRIM(p.group_code)) = UPPER(v_grp)
      )
    GROUP BY p.instrument_id, p.module_id, p.r_tests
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

  -- Ringkasan pra-agregat per group/reagen/detail/qc ikut dipelihara.
  IF p_keys IS NULL THEN
    DELETE FROM lis.cprr_period_group_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_reagent_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_detail_fact WHERE periode = v_per;
    DELETE FROM lis.cprr_period_qc_patient_fact WHERE periode = v_per;
  ELSE
    PERFORM lis.fn_cprr_agg_group_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_reagent_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_detail_delta(v_per, p_keys, -1);
    PERFORM lis.fn_cprr_agg_qc_patient_delta(v_per, p_keys, -1);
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
  DELETE FROM lis.cprr_period_dirty;
  UPDATE lis.cprr_period_state SET fact_stale = true, fact_rows = 0;
  RETURN NULL;
END
$function$;


-- ---------------------------------------------------------------------------
-- Trigger invalidasi cache SIMRS (statement-level untuk INSERT/DELETE,
-- row-level untuk UPDATE kolom relevan agar tidak membebani update lain)
-- ---------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wh_ins ON lis.worklist_header;
CREATE TRIGGER trg_cprr_simrs_inv_wh_ins
  AFTER INSERT ON lis.worklist_header
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wh_del ON lis.worklist_header;
CREATE TRIGGER trg_cprr_simrs_inv_wh_del
  AFTER DELETE ON lis.worklist_header
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wh_upd ON lis.worklist_header;
CREATE TRIGGER trg_cprr_simrs_inv_wh_upd
  AFTER UPDATE OF tanggal_terima, no_pendaftaran ON lis.worklist_header
  FOR EACH ROW EXECUTE FUNCTION lis.trg_cprr_simrs_inv_upd();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wh_trunc ON lis.worklist_header;
CREATE TRIGGER trg_cprr_simrs_inv_wh_trunc
  AFTER TRUNCATE ON lis.worklist_header
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_trunc();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wt_ins ON lis.worklist_tindakan;
CREATE TRIGGER trg_cprr_simrs_inv_wt_ins
  AFTER INSERT ON lis.worklist_tindakan
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wt_del ON lis.worklist_tindakan;
CREATE TRIGGER trg_cprr_simrs_inv_wt_del
  AFTER DELETE ON lis.worklist_tindakan
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wt_upd ON lis.worklist_tindakan;
CREATE TRIGGER trg_cprr_simrs_inv_wt_upd
  AFTER UPDATE OF tgl_tindakan, no_pendaftaran, kd_tindakan ON lis.worklist_tindakan
  FOR EACH ROW EXECUTE FUNCTION lis.trg_cprr_simrs_inv_upd();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_wt_trunc ON lis.worklist_tindakan;
CREATE TRIGGER trg_cprr_simrs_inv_wt_trunc
  AFTER TRUNCATE ON lis.worklist_tindakan
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_trunc();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_oh_ins ON lis.order_header;
CREATE TRIGGER trg_cprr_simrs_inv_oh_ins
  AFTER INSERT ON lis.order_header
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_oh_del ON lis.order_header;
CREATE TRIGGER trg_cprr_simrs_inv_oh_del
  AFTER DELETE ON lis.order_header
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_oh_upd ON lis.order_header;
CREATE TRIGGER trg_cprr_simrs_inv_oh_upd
  AFTER UPDATE OF flgbatal, host_nomor, nomor ON lis.order_header
  FOR EACH ROW EXECUTE FUNCTION lis.trg_cprr_simrs_inv_upd();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_oh_trunc ON lis.order_header;
CREATE TRIGGER trg_cprr_simrs_inv_oh_trunc
  AFTER TRUNCATE ON lis.order_header
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_trunc();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_od_ins ON lis.order_detail;
CREATE TRIGGER trg_cprr_simrs_inv_od_ins
  AFTER INSERT ON lis.order_detail
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_od_del ON lis.order_detail;
CREATE TRIGGER trg_cprr_simrs_inv_od_del
  AFTER DELETE ON lis.order_detail
  REFERENCING OLD TABLE AS old_rows
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_stmt();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_od_upd ON lis.order_detail;
CREATE TRIGGER trg_cprr_simrs_inv_od_upd
  AFTER UPDATE OF flg_rujuk, test_kode, header_id ON lis.order_detail
  FOR EACH ROW EXECUTE FUNCTION lis.trg_cprr_simrs_inv_upd();

DROP TRIGGER IF EXISTS trg_cprr_simrs_inv_od_trunc ON lis.order_detail;
CREATE TRIGGER trg_cprr_simrs_inv_od_trunc
  AFTER TRUNCATE ON lis.order_detail
  FOR EACH STATEMENT EXECUTE FUNCTION lis.trg_cprr_simrs_inv_trunc();



-- ---------------------------------------------------------------------------
-- Backfill pra-agregat QC patient runs
-- Satu kali scan/sort seluruh cprr_period_fact (bukan loop per periode).
-- ---------------------------------------------------------------------------
DELETE FROM lis.cprr_period_qc_patient_fact;

SET LOCAL work_mem = '256MB';

INSERT INTO lis.cprr_period_qc_patient_fact (
  periode, group_code, instrument_id, instrument_name, module_id, r_tests,
  row_count, patient_runs
)
SELECT
  f.periode,
  COALESCE(f.group_code, chr(1)) AS group_code,
  COALESCE(f.instrument_id, '') AS instrument_id,
  COALESCE(f.instrument_name, '') AS instrument_name,
  COALESCE(f.module_id, '') AS module_id,
  f.r_tests,
  COUNT(*)::bigint AS row_count,
  COALESCE(SUM(f.jum), 0)::bigint AS patient_runs
FROM lis.cprr_period_fact f
WHERE f.sample_class = 'PATIENT'
GROUP BY 1, 2, 3, 4, 5, 6;

-- ---------------------------------------------------------------------------
-- Cache SIMRS bulanan diisi lazy saat periode pertama kali dibuka, jadi tidak
-- ada pre-warm loop yang memanggil query SIMRS live untuk semua periode.
-- ---------------------------------------------------------------------------
DELETE FROM lis.cprr_period_simrs_state;
DELETE FROM lis.cprr_period_simrs_kd;

-- ---------------------------------------------------------------------------
-- Ownership, grants, analyze
-- ---------------------------------------------------------------------------
ALTER TABLE lis.cprr_period_simrs_state OWNER TO lis_owner;
ALTER TABLE lis.cprr_period_simrs_kd OWNER TO lis_owner;
ALTER TABLE lis.cprr_period_qc_patient_fact OWNER TO lis_owner;
GRANT SELECT ON TABLE lis.cprr_period_simrs_state TO lis_app;
GRANT SELECT ON TABLE lis.cprr_period_simrs_kd TO lis_app;
GRANT SELECT ON TABLE lis.cprr_period_qc_patient_fact TO lis_app;

ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd_live(varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_simrs_period_from_text(text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_simrs_periods_for_keys(text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_simrs_invalidate(text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_simrs_monthly_orders_by_kd(varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.trg_cprr_simrs_inv_stmt() OWNER TO lis_owner;
ALTER FUNCTION lis.trg_cprr_simrs_inv_upd() OWNER TO lis_owner;
ALTER FUNCTION lis.trg_cprr_simrs_inv_trunc() OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_agg_qc_patient_delta(varchar, text[], integer) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_build_rows(varchar, text[]) OWNER TO lis_owner;
ALTER FUNCTION lis.trg_inf_recap_cprr_helper_trunc() OWNER TO lis_owner;

GRANT EXECUTE ON FUNCTION
  lis.fn_simrs_monthly_orders_by_kd(varchar),
  lis.fn_cprr_agg_qc_patient_delta(varchar, text[], integer),
  lis.fn_cprr_monthly_qc_cal_detail(varchar, text, text)
TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_simrs_monthly_orders_by_kd_live(varchar) TO lis_owner;

ANALYZE lis.cprr_period_simrs_state;
ANALYZE lis.cprr_period_simrs_kd;
ANALYZE lis.cprr_period_qc_patient_fact;

COMMIT;

-- ---------------------------------------------------------------------------
-- Index audit dibuat di luar transaksi (CONCURRENTLY) supaya cprr_period_fact
-- tidak terkunci tulis selama pembuatan index. Jika dijalankan lewat SQL editor
-- GUI, eksekusi statement ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_cprr_fact_audit_order
  ON lis.cprr_period_fact (
    periode,
    ((adjustment_type IS NOT NULL)) DESC,
    rerun_count DESC,
    jum DESC,
    ext_sample_id ASC
  )
  WHERE reconcile_status <> 'MATCHED'
     OR rerun_count > 0
     OR adjustment_type IS NOT NULL;
