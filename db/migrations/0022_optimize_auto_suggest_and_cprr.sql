-- Optimasi performa fn_suggest_tindakan_infinity_map (Auto-Suggest) dan
-- v_infinity_recap_reconcile pada tabel lis.worklist_tindakan berukuran jutaan baris.

BEGIN;

SET search_path TO lis, public;

-- 1. Covering index agar lookup (no_pendaftaran -> kd_tindakan) memakai Index-Only Scan
CREATE INDEX IF NOT EXISTS idx_worklist_tindakan_nopend_kd
  ON lis.worklist_tindakan (no_pendaftaran, kd_tindakan);

-- 2. Optimasi Auto-Suggest: batasi scan worklist_tindakan hanya ke sampel yang muncul
--    pada 3 periode terakhir lis.infinity_test_recap memakai temp table terindeks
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
  v_recap_cnt  bigint  := 0;
BEGIN
  -- Rule 1: Kecocokan langsung r_tests = lis.test.kode (master kecil, < 5 ms)
  WITH ins_direct AS (
    INSERT INTO lis.test_infinity_map (
      test_id, r_tests, expected_qty, is_primary,
      status, mapping_source, confidence, notes
    )
    SELECT
      t.id,
      i.r_tests,
      1,
      true,
      'DRAFT',
      'AUTO_MINED',
      100.00,
      'Auto-suggest kecocokan langsung r_tests = lis.test.kode'
    FROM lis.test t
    JOIN lis.infinity_test_master i
      ON NULLIF(BTRIM(i.r_tests), '') IS NOT NULL
     AND UPPER(BTRIM(i.r_tests)) = UPPER(BTRIM(t.kode))
    WHERE t.aktif = 'Y'
      AND NULLIF(BTRIM(t.kode), '') IS NOT NULL
      AND i.is_active
    ON CONFLICT (test_id, r_tests) DO NOTHING
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_direct_cnt FROM ins_direct;

  -- Rule 2: Ko-okurensi sampel pada 3 periode recap terbaru
  DROP TABLE IF EXISTS tmp_as_wt_tests, tmp_as_samples, tmp_as_recap_pairs;

  CREATE TEMP TABLE tmp_as_recap_pairs (
    ext_sample_id text NOT NULL,
    r_tests       text NOT NULL
  ) ON COMMIT DROP;

  INSERT INTO tmp_as_recap_pairs (ext_sample_id, r_tests)
  SELECT DISTINCT r.ext_sample_id, r.r_tests
  FROM lis.infinity_test_recap r
  WHERE r.periode IN (
      SELECT DISTINCT periode
      FROM lis.infinity_test_recap
      ORDER BY periode DESC
      LIMIT 3
    )
    AND r.ext_sample_id IS NOT NULL AND r.ext_sample_id <> ''
    AND r.r_tests IS NOT NULL AND r.r_tests <> '';

  GET DIAGNOSTICS v_recap_cnt = ROW_COUNT;
  IF v_recap_cnt = 0 THEN
    DROP TABLE IF EXISTS tmp_as_recap_pairs;
    RETURN v_direct_cnt;
  END IF;

  CREATE INDEX ON tmp_as_recap_pairs (ext_sample_id);
  ANALYZE tmp_as_recap_pairs;

  CREATE TEMP TABLE tmp_as_samples (
    ext_sample_id text PRIMARY KEY
  ) ON COMMIT DROP;

  INSERT INTO tmp_as_samples (ext_sample_id)
  SELECT DISTINCT ext_sample_id
  FROM tmp_as_recap_pairs;

  ANALYZE tmp_as_samples;

  -- Index-Only Scan pada idx_worklist_tindakan_nopend_kd (menghindari Seq Scan 1,1 jt baris)
  CREATE TEMP TABLE tmp_as_wt_tests ON COMMIT DROP AS
  SELECT
    wt.no_pendaftaran,
    t.id AS test_id
  FROM tmp_as_samples s
  JOIN lis.worklist_tindakan wt
    ON wt.no_pendaftaran = s.ext_sample_id
  JOIN lis.test t
    ON t.kode = wt.kd_tindakan
   AND t.aktif = 'Y'
  GROUP BY wt.no_pendaftaran, t.id;

  CREATE INDEX ON tmp_as_wt_tests (no_pendaftaran);
  ANALYZE tmp_as_wt_tests;

  WITH test_totals AS (
    SELECT test_id, COUNT(*)::bigint AS total_samples
    FROM tmp_as_wt_tests
    GROUP BY test_id
  ),
  co_counts AS (
    SELECT
      w.test_id,
      rp.r_tests,
      COUNT(*)::bigint AS co_samples
    FROM tmp_as_wt_tests w
    JOIN tmp_as_recap_pairs rp
      ON rp.ext_sample_id = w.no_pendaftaran
    GROUP BY w.test_id, rp.r_tests
  ),
  candidates AS (
    SELECT
      c.test_id,
      c.r_tests,
      c.co_samples,
      tt.total_samples,
      ROUND(100.0 * c.co_samples / NULLIF(tt.total_samples, 0), 2) AS confidence
    FROM co_counts c
    JOIN test_totals tt
      ON tt.test_id = c.test_id
    JOIN lis.infinity_test_master i
      ON i.r_tests = c.r_tests
     AND i.is_active
    WHERE c.co_samples >= p_min_samples
      AND ROUND(100.0 * c.co_samples / NULLIF(tt.total_samples, 0), 2) >= p_min_confidence
  ),
  ins_mined AS (
    INSERT INTO lis.test_infinity_map (
      test_id, r_tests, expected_qty, is_primary,
      status, mapping_source, confidence, notes
    )
    SELECT
      cand.test_id,
      cand.r_tests,
      1,
      true,
      'DRAFT',
      'AUTO_MINED',
      cand.confidence,
      'Auto-suggest ko-okurensi: ' || cand.co_samples || '/' || cand.total_samples || ' sampel'
    FROM candidates cand
    ON CONFLICT (test_id, r_tests) DO NOTHING
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_mined_cnt FROM ins_mined;

  DROP TABLE IF EXISTS tmp_as_wt_tests, tmp_as_samples, tmp_as_recap_pairs;

  RETURN v_direct_cnt + v_mined_cnt;
END
$fn$;

-- 3. Hilangkan UPPER(BTRIM(...)) pada join v_infinity_recap_reconcile agar Index-Only Scan aktif
CREATE OR REPLACE VIEW lis.v_infinity_recap_reconcile AS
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
  COALESCE(grp.id, fb_grp.id) AS group_id,
  COALESCE(grp.group_code, fb_grp.group_code, '')::varchar(30) AS group_code,
  COALESCE(grp.group_name, fb_grp.group_name, 'Belum Dikelompokkan')::varchar(100) AS group_name,
  COALESCE(
    NULLIF(BTRIM(COALESCE(grp.vendor_name, fb_grp.vendor_name)), ''),
    '-'
  )::varchar(120) AS vendor_name,
  COALESCE(im.test_name, r.test_name) AS test_name,
  COALESCE(im.external_code, r.external_code) AS external_code,
  r.jum,
  GREATEST(r.jum - 1, 0) AS rerun_count,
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
  r.refreshed_at
FROM lis.infinity_test_recap r
LEFT JOIN lis.infinity_test_master im
  ON im.r_tests = r.r_tests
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
  WHERE grp.id IS NULL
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
    STRING_AGG(DISTINCT t.kode, ', ' ORDER BY t.kode ASC) AS matched_kd_list,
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

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER FUNCTION lis.fn_suggest_tindakan_infinity_map(numeric, integer) OWNER TO lis_owner;
    ALTER VIEW lis.v_infinity_recap_reconcile OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT EXECUTE ON FUNCTION lis.fn_suggest_tindakan_infinity_map(numeric, integer) TO lis_app;
    GRANT SELECT ON TABLE lis.v_infinity_recap_reconcile TO lis_app;
  END IF;
END
$$;

COMMIT;
