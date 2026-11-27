-- Menyederhanakan alur mapping SIMRS <-> Infinity:
-- Mengabaikan external_code pada sync master & auto-suggest,
-- serta memfokuskan mapping langsung antara kd_tindakan (SIMRS) <-> r_tests (Infinity).

BEGIN;

SET search_path TO lis, public;

-- 1. Bersihkan usulan DRAFT lama yang berasal dari AUTO_EXTCODE (tidak menyentuh ACTIVE atau MANUAL)
DELETE FROM lis.simrs_tindakan_infinity_map
WHERE status = 'DRAFT'
  AND mapping_source = 'AUTO_EXTCODE';

-- 2. Sync master test internal Infinity dari recap tanpa menyentuh external_code
CREATE OR REPLACE FUNCTION lis.fn_sync_infinity_test_master()
RETURNS integer
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_count integer := 0;
BEGIN
  WITH agg AS (
    SELECT
      BTRIM(r.r_tests) AS r_tests,
      COALESCE(
        (
          ARRAY_AGG(NULLIF(BTRIM(r.test_name), '') ORDER BY r.refreshed_at DESC)
          FILTER (WHERE NULLIF(BTRIM(r.test_name), '') IS NOT NULL)
        )[1],
        BTRIM(r.r_tests)
      ) AS test_name,
      MAX(r.refreshed_at) AS last_seen_at
    FROM lis.infinity_test_recap r
    WHERE NULLIF(BTRIM(r.r_tests), '') IS NOT NULL
    GROUP BY BTRIM(r.r_tests)
  ),
  upserted AS (
    INSERT INTO lis.infinity_test_master (
      r_tests, test_name, source, is_active, last_seen_at, updated_at
    )
    SELECT
      a.r_tests,
      a.test_name,
      'RECAP',
      true,
      a.last_seen_at,
      CURRENT_TIMESTAMP
    FROM agg a
    ON CONFLICT (r_tests) DO UPDATE SET
      test_name = CASE
        WHEN lis.infinity_test_master.source = 'MANUAL'
         AND NULLIF(BTRIM(lis.infinity_test_master.test_name), '') IS NOT NULL
        THEN lis.infinity_test_master.test_name
        ELSE COALESCE(NULLIF(BTRIM(EXCLUDED.test_name), ''), lis.infinity_test_master.test_name)
      END,
      last_seen_at = GREATEST(
        COALESCE(lis.infinity_test_master.last_seen_at, EXCLUDED.last_seen_at),
        EXCLUDED.last_seen_at
      ),
      updated_at = CURRENT_TIMESTAMP
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_count FROM upserted;

  RETURN v_count;
END
$fn$;

-- 3. Auto-suggest pasangan mapping langsung kd_tindakan <-> r_tests (mengabaikan external_code)
CREATE OR REPLACE FUNCTION lis.fn_suggest_tindakan_infinity_map(
  p_min_confidence numeric DEFAULT 75.0,
  p_min_samples    integer DEFAULT 5
)
RETURNS integer
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_direct_cnt integer := 0;
  v_mined_cnt  integer := 0;
BEGIN
  -- Rule 1: Kecocokan langsung r_tests = kd_tindakan
  WITH ins_direct AS (
    INSERT INTO lis.simrs_tindakan_infinity_map (
      kd_tindakan, r_tests, expected_qty, is_primary,
      status, mapping_source, confidence, notes
    )
    SELECT
      s.kd_tindakan,
      i.r_tests,
      1,
      true,
      'DRAFT',
      'AUTO_MINED',
      100.00,
      'Auto-suggest kecocokan langsung r_tests = kd_tindakan'
    FROM lis.simrs_tindakan_master s
    JOIN lis.infinity_test_master i
      ON NULLIF(BTRIM(i.r_tests), '') IS NOT NULL
     AND UPPER(BTRIM(i.r_tests)) = UPPER(BTRIM(s.kd_tindakan))
    WHERE s.is_active
      AND i.is_active
    ON CONFLICT (kd_tindakan, r_tests) DO NOTHING
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_direct_cnt FROM ins_direct;

  -- Rule 2: Data-mining ko-okurensi order SIMRS (no_pendaftaran) vs hasil Infinity (ext_sample_id)
  WITH recap_samples AS (
    SELECT DISTINCT
      BTRIM(r.ext_sample_id) AS ext_sample_id,
      BTRIM(r.r_tests) AS r_tests
    FROM lis.infinity_test_recap r
    WHERE NULLIF(BTRIM(r.ext_sample_id), '') IS NOT NULL
      AND NULLIF(BTRIM(r.r_tests), '') IS NOT NULL
  ),
  kd_totals AS (
    SELECT
      BTRIM(wt.kd_tindakan) AS kd_tindakan,
      COUNT(DISTINCT wt.no_pendaftaran) AS total_samples
    FROM lis.worklist_tindakan wt
    WHERE EXISTS (
      SELECT 1 FROM recap_samples rs WHERE rs.ext_sample_id = wt.no_pendaftaran
    )
    GROUP BY BTRIM(wt.kd_tindakan)
  ),
  co_counts AS (
    SELECT
      BTRIM(wt.kd_tindakan) AS kd_tindakan,
      rs.r_tests,
      COUNT(DISTINCT wt.no_pendaftaran) AS co_samples
    FROM lis.worklist_tindakan wt
    JOIN recap_samples rs
      ON rs.ext_sample_id = wt.no_pendaftaran
    GROUP BY BTRIM(wt.kd_tindakan), rs.r_tests
  ),
  candidates AS (
    SELECT
      c.kd_tindakan,
      c.r_tests,
      c.co_samples,
      kt.total_samples,
      ROUND(100.0 * c.co_samples / NULLIF(kt.total_samples, 0), 2) AS confidence
    FROM co_counts c
    JOIN kd_totals kt
      ON kt.kd_tindakan = c.kd_tindakan
    JOIN lis.simrs_tindakan_master s
      ON s.kd_tindakan = c.kd_tindakan AND s.is_active
    JOIN lis.infinity_test_master i
      ON i.r_tests = c.r_tests AND i.is_active
    WHERE c.co_samples >= p_min_samples
      AND ROUND(100.0 * c.co_samples / NULLIF(kt.total_samples, 0), 2) >= p_min_confidence
  ),
  ins_mined AS (
    INSERT INTO lis.simrs_tindakan_infinity_map (
      kd_tindakan, r_tests, expected_qty, is_primary,
      status, mapping_source, confidence, notes
    )
    SELECT
      cand.kd_tindakan,
      cand.r_tests,
      1,
      true,
      'DRAFT',
      'AUTO_MINED',
      cand.confidence,
      'Auto-suggest ko-okurensi: ' || cand.co_samples || '/' || cand.total_samples || ' sampel'
    FROM candidates cand
    ON CONFLICT (kd_tindakan, r_tests) DO NOTHING
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_mined_cnt FROM ins_mined;

  RETURN v_direct_cnt + v_mined_cnt;
END
$fn$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER FUNCTION lis.fn_sync_infinity_test_master() OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_suggest_tindakan_infinity_map(numeric, integer) OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT EXECUTE
      ON FUNCTION
        lis.fn_sync_infinity_test_master(),
        lis.fn_suggest_tindakan_infinity_map(numeric, integer)
      TO lis_app;
  END IF;
END
$$;

COMMIT;
