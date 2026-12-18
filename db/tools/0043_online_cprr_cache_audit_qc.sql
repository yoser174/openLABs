-- 0043_online_cprr_cache_audit_qc.sql
-- Jalur online untuk production: menjalankan migrasi 0043 dengan index audit
-- dibuat CONCURRENTLY di luar transaksi dan backfill/pre-warm yang sudah
-- disederhanakan.
--
-- Cara pakai (psql, JANGAN pakai -1 / single-transaction):
--   psql -U postgres -d openlab -v ON_ERROR_STOP=1 -f db/tools/0043_online_cprr_cache_audit_qc.sql
--
-- Jika memakai pgAdmin/DBeaver SQL editor: jangan jalankan seluruh file dalam
-- satu eksekusi. Jalankan blok BEGIN..COMMIT di 0043, lalu jalankan statement
-- CREATE INDEX CONCURRENTLY di bagian akhir file secara terpisah.
--
-- Aman diulang. lock_timeout di file 0043 membuat DDL gagal cepat (10 dtk)
-- bila sedang antre lock, bukan menggantung menunggu transaksi lain.

\set ON_ERROR_STOP on

\echo '[0043-online] cek index audit yang mungkin tertinggal INVALID...'
SELECT CASE
         WHEN to_regclass('lis.idx_cprr_fact_audit_order') IS NULL THEN true
         ELSE (SELECT indisvalid FROM pg_index
               WHERE indexrelid = 'lis.idx_cprr_fact_audit_order'::regclass)
       END AS idx_ok
\gset

\if :idx_ok
\else
\echo '[0043-online] index INVALID ditemukan, drop CONCURRENTLY...'
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_cprr_fact_audit_order;
\endif

\echo '[0043-online] jalankan migrasi 0043 (transaksi + index CONCURRENTLY)...'
\ir ../migrations/0043_cprr_cache_audit_qc_speedup.sql

\echo '[0043-online] verifikasi...'
SELECT indexrelid::regclass AS index_name, indisvalid
FROM pg_index
WHERE indexrelid = 'lis.idx_cprr_fact_audit_order'::regclass;

SELECT count(*) AS qc_patient_fact_rows
FROM lis.cprr_period_qc_patient_fact;

\echo '[0043-online] selesai. Cache SIMRS akan terisi otomatis saat periode pertama dibuka.'
