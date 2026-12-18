-- 0041_online_cprr_preagg.sql
-- Jalur online production untuk 0041 (pra-agregat group + index parsial
-- worklist_tindakan). Index dibuat CONCURRENTLY di luar transaksi; backfill
-- single-pass. Aman diulang.
--
-- Cara pakai (psql, JANGAN pakai -1):
--   psql -U postgres -d openlab -v ON_ERROR_STOP=1 -f db/tools/0041_online_cprr_preagg.sql
--
-- Di pgAdmin/DBeaver: jalankan blok BEGIN..COMMIT di 0041 dulu, lalu jalankan
-- CREATE INDEX CONCURRENTLY di bagian akhir file secara terpisah.

\set ON_ERROR_STOP on

\echo '[0041-online] cek index worklist_tindakan yang mungkin INVALID...'
SELECT CASE
         WHEN to_regclass('lis.idx_worklist_tindakan_tgl_null') IS NULL THEN true
         ELSE (SELECT indisvalid FROM pg_index
               WHERE indexrelid = 'lis.idx_worklist_tindakan_tgl_null'::regclass)
       END AS idx_ok
\gset

\if :idx_ok
\else
\echo '[0041-online] index INVALID ditemukan, drop CONCURRENTLY...'
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_worklist_tindakan_tgl_null;
\endif

\echo '[0041-online] jalankan migrasi 0041...'
\ir ../migrations/0041_cprr_preagg_speedup.sql

\echo '[0041-online] verifikasi...'
SELECT indexrelid::regclass AS index_name, indisvalid
FROM pg_index
WHERE indexrelid = 'lis.idx_worklist_tindakan_tgl_null'::regclass;

SELECT count(*) AS group_fact_rows
FROM lis.cprr_period_group_fact;
