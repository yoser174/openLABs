-- Migrasi skema untuk sinkronisasi hasil Roche Cobas Infinity -> OpenLab PostgreSQL
-- (TASKS/infinity_results).
-- Menambahkan kolom method, kode_dokter, nama_dokter pada lis.result_detail,
-- melakukan deduplikasi aman + membuat unique index (id, test_cd) untuk UPSERT,
-- serta membuat tabel checkpoint watermark lis.infinity_results_state.

BEGIN;

SET search_path TO lis, public;

ALTER TABLE lis.result_detail
  ADD COLUMN IF NOT EXISTS method varchar(255),
  ADD COLUMN IF NOT EXISTS kode_dokter varchar(50),
  ADD COLUMN IF NOT EXISTS nama_dokter varchar(200);

-- Deduplikasi aman sebelum membuat unique index (id, test_cd):
-- Prioritaskan baris yang sudah memiliki jejak pelaporan nilai kritis (lapor_waktu),
-- lalu sys_date / tgl_validasi terbaru.
WITH ranked AS (
  SELECT
    ctid,
    ROW_NUMBER() OVER (
      PARTITION BY id, test_cd
      ORDER BY
        (lapor_waktu IS NOT NULL) DESC,
        sys_date DESC NULLS LAST,
        tgl_validasi DESC NULLS LAST,
        ctid DESC
    ) AS rn
  FROM lis.result_detail
)
DELETE FROM lis.result_detail rd
USING ranked r
WHERE rd.ctid = r.ctid
  AND r.rn > 1;

CREATE UNIQUE INDEX IF NOT EXISTS uq_result_detail_id_test_cd
  ON lis.result_detail (id, test_cd);

-- Indeks bantu untuk lookup/monitoring status_send & tgl_validasi oleh modul lain
CREATE INDEX IF NOT EXISTS idx_result_detail_status_send_tgl_val
  ON lis.result_detail (status_send, tgl_validasi DESC);

CREATE TABLE IF NOT EXISTS lis.infinity_results_state (
  stream_name        varchar(64) PRIMARY KEY,
  watermark_ts       timestamp NOT NULL,
  watermark_id       bigint NOT NULL DEFAULT 0,
  watermark_val_date date,
  watermark_val_sec  integer NOT NULL DEFAULT 0,
  rows_synced_total  bigint NOT NULL DEFAULT 0,
  last_batch_rows    integer NOT NULL DEFAULT 0,
  last_error         text,
  updated_at         timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.infinity_results_state OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE, DELETE
      ON TABLE lis.result_detail, lis.infinity_results_state
      TO lis_app;
  END IF;
END
$$;

COMMIT;
