-- 0042_online_cprr_tab.sql
-- Jalur online production untuk 0042 (pra-agregat reagen/detail + index
-- parsial multi-row). Index dibuat CONCURRENTLY di luar transaksi; backfill
-- single-pass. Aman diulang.
--
-- Cara pakai (psql, JANGAN pakai -1):
--   psql -U postgres -d openlab -v ON_ERROR_STOP=1 -f db/tools/0042_online_cprr_tab.sql
--
-- Di pgAdmin/DBeaver: jalankan blok BEGIN..COMMIT di 0042 dulu, lalu jalankan
-- CREATE INDEX CONCURRENTLY di bagian akhir file secara terpisah.

\set ON_ERROR_STOP on

\echo '[0042-online] cek index multi-row yang mungkin INVALID...'
SELECT CASE
         WHEN to_regclass('lis.idx_cprr_fact_multi_periode') IS NULL THEN true
         ELSE (SELECT indisvalid FROM pg_index
               WHERE indexrelid = 'lis.idx_cprr_fact_multi_periode'::regclass)
       END AS idx_ok
\gset

\if :idx_ok
\else
\echo '[0042-online] index INVALID ditemukan, drop CONCURRENTLY...'
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_cprr_fact_multi_periode;
\endif

\echo '[0042-online] jalankan migrasi 0042...'
\ir ../migrations/0042_cprr_tab_speedup.sql

\echo '[0042-online] verifikasi...'
SELECT indexrelid::regclass AS index_name, indisvalid
FROM pg_index
WHERE indexrelid = 'lis.idx_cprr_fact_multi_periode'::regclass;

SELECT
  (SELECT count(*) FROM lis.cprr_period_reagent_fact) AS reagent_fact_rows,
  (SELECT count(*) FROM lis.cprr_period_detail_fact) AS detail_fact_rows;
