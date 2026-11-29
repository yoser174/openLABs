-- 0030_kinerja_dokter_pk_sync.sql
-- Migrasi skema untuk sinkronisasi kinerja dokter PK (Cobas Infinity -> OpenLab PostgreSQL lis.tlyn_hsl_lab).
-- 1. Deduplikasi historis aman pada lis.tlyn_hsl_lab (keeping highest id per (no_pendaftaran_lab, kd_tindakan_periksa))
-- 2. Unique index (no_pendaftaran_lab, kd_tindakan_periksa) untuk atomic batch UPSERT
-- 3. Sinkronisasi sequence identity lis.tlyn_hsl_lab.id ke MAX(id)
-- 4. Tabel checkpoint watermark lis.kinerja_dokter_pk_state

BEGIN;

SET search_path TO lis, public;

WITH ranked AS (
  SELECT
    ctid,
    ROW_NUMBER() OVER (
      PARTITION BY no_pendaftaran_lab, kd_tindakan_periksa
      ORDER BY id DESC, ctid DESC
    ) AS rn
  FROM lis.tlyn_hsl_lab
)
DELETE FROM lis.tlyn_hsl_lab t
USING ranked r
WHERE t.ctid = r.ctid
  AND r.rn > 1;

CREATE UNIQUE INDEX IF NOT EXISTS uq_tlyn_hsl_lab_lab_kd
  ON lis.tlyn_hsl_lab (no_pendaftaran_lab, kd_tindakan_periksa);

SELECT setval(
  pg_get_serial_sequence('lis.tlyn_hsl_lab', 'id'),
  GREATEST(COALESCE((SELECT MAX(id) FROM lis.tlyn_hsl_lab), 1), 1),
  true
);

CREATE TABLE IF NOT EXISTS lis.kinerja_dokter_pk_state (
  stream_name        varchar(64) PRIMARY KEY,
  watermark_ts       timestamp   NOT NULL,
  watermark_id       bigint      NOT NULL DEFAULT 0,
  rows_synced_total  bigint      NOT NULL DEFAULT 0,
  last_batch_rows    integer     NOT NULL DEFAULT 0,
  last_skipped_simrs integer     NOT NULL DEFAULT 0,
  last_error         text,
  updated_at         timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.kinerja_dokter_pk_state OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE lis.tlyn_hsl_lab, lis.kinerja_dokter_pk_state
      TO lis_app;
    GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA lis TO lis_app;
  END IF;
END
$$;

COMMIT;
