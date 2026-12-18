-- ============================================================================
-- 0047: naikkan ambang full rebuild fn_cprr_apply_dirty (20.000 -> 100.000)
--
-- Antrian dirty bulan berjalan bisa menumpuk puluhan ribu key per hari (mis.
-- 25.426 key untuk 202612 pada 15 Des 2026). Dengan ambang 20.000, buka modul
-- CPRR berikutnya memicu fn_cprr_rebuild_facts penuh (~30 dtk di prod).
--
-- Benchmark dev (202611, 454 rb baris fact):
--   incremental 25.000 key  :   1,8 dtk
--   incremental 100.000 key :  17,4 dtk
--   full rebuild            :  59,1 dtk
-- Naik ambang ke 100.000 agar dirty harian diproses incremental (hitungan
-- detik), full rebuild hanya untuk akumulasi besar.
--
-- Aman diulang.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

CREATE OR REPLACE FUNCTION lis.fn_cprr_apply_dirty(p_periode character varying)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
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

  IF CARDINALITY(v_keys) > 100000 THEN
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
$function$;

ALTER FUNCTION lis.fn_cprr_apply_dirty(varchar) OWNER TO lis_owner;
GRANT EXECUTE ON FUNCTION lis.fn_cprr_apply_dirty(varchar) TO lis_app;

COMMIT;
