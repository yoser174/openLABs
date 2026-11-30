-- 0035_online_widen_nm_pelaksana.sql
-- Jalur ZERO-DOWNTIME untuk produksi: perlebar lis.tlyn_hsl_lab.nm_pelaksana
-- dan lis.order_glukometer.nm_pelaksana ke varchar(150) tanpa rebuild indeks
-- di bawah lock ACCESS EXCLUSIVE.
--
-- Cara pakai:
--   psql -U postgres -d openlab -v ON_ERROR_STOP=1 -f db/tools/0035_online_widen_nm_pelaksana.sql
--
-- File ini KHUSUS psql (memakai meta-command \set, \if, \ir). Kalau dijalankan
-- lewat SQL editor GUI (pgAdmin/DBeaver), meta-command akan dikirim ke server
-- dan muncul "syntax error at or near \" — untuk GUI jalankan 5 langkah manual
-- yang tertulis di komentar blok masing-masing (atau gunakan migrasi 0035 biasa).
--
-- PENTING:
--   * JANGAN dijalankan dengan -1 / single-transaction: CREATE INDEX CONCURRENTLY
--     tidak boleh berada di dalam blok transaksi.
--   * Aman diulang. Bila ALTER gagal karena lock_timeout, ulangi script; perulangan
--     pertama hanya melewati langkah yang sudah selesai.
--   * Selama langkah index rebuild (hitungan detik) laporan kinerja tetap jalan,
--     hanya sementara memakai sequential scan.
--
-- Urutan: drop index -> migrasi 0035 (view + ALTER instan + fungsi + grant)
--          -> rebuild index CONCURRENTLY -> verifikasi.

\set ON_ERROR_STOP on
SET lock_timeout = '10s';

\echo '[0035-online] cek lebar kolom saat ini...'
SELECT CASE WHEN a.atttypmod = 154 THEN 'yes' ELSE 'no' END AS col_ok
FROM pg_attribute a
WHERE a.attrelid = 'lis.tlyn_hsl_lab'::regclass
  AND a.attname = 'nm_pelaksana'
\gset

\if :col_ok
\echo '[0035-online] kolom sudah varchar(150): lewati drop/rebuild index.'
\else
\echo '[0035-online] 1/3 drop index yang memuat nm_pelaksana (CONCURRENTLY)...'
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_tlyn_hsl_lab_nm_pelaksana;
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_tlyn_hsl_lab_pelaksana_hasil;
\endif

\echo '[0035-online] 2/3 migrasi 0035: drop/recreate view + ALTER kolom + fungsi + grant...'
\ir ../migrations/0035_widen_nm_pelaksana.sql

\if :col_ok
\echo '[0035-online] index lama tetap dipakai (tidak ada perubahan tipe).'
\else
\echo '[0035-online] 3/3 rebuild index (CONCURRENTLY, tanpa blokir tulis)...'
-- Drop-if-exists menjaga sisa index INVALID bila percobaan sebelumnya terputus.
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_tlyn_hsl_lab_nm_pelaksana;
DROP INDEX CONCURRENTLY IF EXISTS lis.idx_tlyn_hsl_lab_pelaksana_hasil;
CREATE INDEX CONCURRENTLY idx_tlyn_hsl_lab_nm_pelaksana
  ON lis.tlyn_hsl_lab USING btree (nm_pelaksana);
CREATE INDEX CONCURRENTLY idx_tlyn_hsl_lab_pelaksana_hasil
  ON lis.tlyn_hsl_lab USING btree (nm_pelaksana, tgl_hasil);
\endif

\echo '[0035-online] verifikasi...'
SELECT table_name, character_maximum_length AS width
FROM information_schema.columns
WHERE table_schema = 'lis'
  AND column_name = 'nm_pelaksana'
  AND table_name IN ('tlyn_hsl_lab', 'order_glukometer')
ORDER BY table_name;

SELECT indexrelid::regclass AS index_name, indisvalid
FROM pg_index
WHERE indexrelid IN (
  'lis.idx_tlyn_hsl_lab_nm_pelaksana'::regclass,
  'lis.idx_tlyn_hsl_lab_pelaksana_hasil'::regclass
)
ORDER BY 1;

\echo '[0035-online] selesai.'