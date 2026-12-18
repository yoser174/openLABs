-- ============================================================================
-- 0046: cegah CPRR lambat/macet saat periode baru (statistik planner basi)
--
-- Akar masalah: infinity_test_recap dianalisis autovacuum sangat jarang
-- (~5 jt baris, ambang 10%). Periode bulan berjalan belum ada di MCV sehingga
-- planner memperkirakan periode = 1 baris, lalu memilih nested loop berlipat
-- saat rebuild fact -> query menggantung bermenit-menit.
--
-- Perbaikan:
--   1. fn_cprr_ensure_period: sebelum rebuild/apply, jika estimasi baris
--      periode di infinity_test_recap jauh di bawah antrian dirty, jalankan
--      ANALYZE (statistics_target lokal 20 agar cepat).
--   2. fn_cprr_rebuild_facts: setelah full rebuild, ANALYZE cprr_period_fact
--      bila estimasi periode baru masih jauh di bawah jumlah baris hasil.
--   3. fn_cprr_monthly_kpi + fn_cprr_monthly_kpi_effective: VOLATILE, karena
--      keduanya memicu write lewat fn_cprr_ensure_period; STABLE membuat
--      panggilan pertama setelah rebuild melihat snapshot lama (KPI nol).
--
-- Aman diulang.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

CREATE OR REPLACE FUNCTION lis.fn_cprr_ensure_period(p_periode varchar(6))
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  v_per        varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_stale      boolean;
  v_found      boolean;
  v_dirty      boolean;
  v_pending    bigint := 0;
  v_est        numeric := 0;
  v_old_target text;
BEGIN
  IF v_per = '' THEN
    RETURN;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('lis.cprr.fact:' || v_per, 0));

  -- Segarkan statistik planner bila periode baru belum terwakili akurat.
  SELECT count(*) INTO v_pending
  FROM lis.cprr_period_dirty d
  WHERE d.periode = v_per;

  SELECT COALESCE(c.reltuples, 0)
       * COALESCE((s.most_common_freqs)[array_position(s.most_common_vals::text::text[], v_per)], 0)
    INTO v_est
  FROM pg_class c
  LEFT JOIN pg_stats s
    ON s.schemaname = 'lis'
   AND s.tablename = 'infinity_test_recap'
   AND s.attname = 'periode'
  WHERE c.oid = 'lis.infinity_test_recap'::regclass;

  IF v_pending > 1000 AND COALESCE(v_est, 0) < (v_pending::numeric * 0.5) THEN
    v_old_target := current_setting('default_statistics_target');
    PERFORM set_config('default_statistics_target', '20', true);
    ANALYZE lis.infinity_test_recap;
    PERFORM set_config('default_statistics_target', v_old_target, true);
  END IF;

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
$function$;

CREATE OR REPLACE FUNCTION lis.fn_cprr_rebuild_facts(p_periode character varying)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  v_per        varchar(6) := BTRIM(COALESCE(p_periode, ''));
  v_cnt        bigint := 0;
  v_est        numeric := 0;
  v_old_target text;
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

  SELECT COALESCE(c.reltuples, 0)
       * COALESCE((s.most_common_freqs)[array_position(s.most_common_vals::text::text[], v_per)], 0)
    INTO v_est
  FROM pg_class c
  LEFT JOIN pg_stats s
    ON s.schemaname = 'lis'
   AND s.tablename = 'cprr_period_fact'
   AND s.attname = 'periode'
  WHERE c.oid = 'lis.cprr_period_fact'::regclass;

  IF v_cnt > 5000 AND COALESCE(v_est, 0) < (v_cnt::numeric * 0.5) THEN
    v_old_target := current_setting('default_statistics_target');
    PERFORM set_config('default_statistics_target', '20', true);
    ANALYZE lis.cprr_period_fact;
    PERFORM set_config('default_statistics_target', v_old_target, true);
  END IF;

  RETURN v_cnt;
END
$function$;

ALTER FUNCTION lis.fn_cprr_ensure_period(varchar) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_cprr_rebuild_facts(varchar) OWNER TO lis_owner;

GRANT EXECUTE ON FUNCTION lis.fn_cprr_ensure_period(varchar) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_cprr_rebuild_facts(varchar) TO lis_app;

ALTER FUNCTION lis.fn_cprr_monthly_kpi_effective(varchar, text, text) VOLATILE;
ALTER FUNCTION lis.fn_cprr_monthly_kpi(varchar, text, text) VOLATILE;

COMMIT;
