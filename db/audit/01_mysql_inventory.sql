-- Jalankan di MySQL live (database openlab) sebelum migrasi.
-- Dump lengkap yang dibutuhkan:
--   mysqldump -u root -p --routines --triggers --events --single-transaction \
--     --default-character-set=utf8mb4 --hex-blob openlab > openlab_full.sql
-- Jangan pakai --skip-comments; komentar dump membantu audit.

SET SESSION group_concat_max_len = 1000000;

-- 1. Inventaris tabel
SELECT table_name, engine, table_collation, table_rows
FROM information_schema.tables
WHERE table_schema = DATABASE()
ORDER BY table_name;

-- 2. Nilai penomoran yang harus dikonversi ke template
SELECT organisasi_id,
       pf1_nolab, pf2_nolab, nolab_length, nolab_max, reset_nolab, last_nolab,
       pf1_NoNota, pf2_NoNota, NoNota_length, NoNota_max, reset_nonota, last_nonota,
       pf1_noreg, pf2_noreg, noreg_length, noreg_max, reset_noreg, last_noreg
FROM penomoran;

SELECT DISTINCT pf1_nolab, pf2_nolab FROM penomoran;
SELECT DISTINCT pf1_NoNota, pf2_NoNota FROM penomoran;
SELECT DISTINCT pf1_noreg, pf2_noreg FROM penomoran;

-- 3. Tipe kolom penomoran + tabel inti (dasar penulisan function PG)
SELECT table_name, column_name, column_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND table_name IN ('penomoran', 'order_header', 'order_detail', 'pembayaran',
                     'nilai_normal', 'satuan_umur', 'harga', 'test', 'pasien',
                     'dokter', 'order_pengiriman_hasil', 'order_interview')
ORDER BY table_name, ordinal_position;

-- 4. Kolom tanggal/waktu, termasuk yang disimpan sebagai varchar
SELECT table_name, column_name, column_type, is_nullable
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND (data_type IN ('date', 'datetime', 'timestamp', 'time')
       OR column_name REGEXP '(tgl|tanggal|date|waktu|jam)')
ORDER BY table_name, ordinal_position;

-- 5. Trigger (termasuk penulis result_detail / worklist)
SELECT trigger_name, event_manipulation, event_object_table,
       action_timing, action_statement
FROM information_schema.triggers
WHERE trigger_schema = DATABASE()
ORDER BY event_object_table, trigger_name;

SELECT trigger_name, event_object_table, action_statement
FROM information_schema.triggers
WHERE trigger_schema = DATABASE()
  AND (action_statement LIKE '%result_detail%'
       OR action_statement LIKE '%worklist%');

-- 6. Routine tersimpan
SELECT routine_name, routine_type, dtd_identifier
FROM information_schema.routines
WHERE routine_schema = DATABASE()
ORDER BY routine_type, routine_name;

SELECT routine_name, routine_type
FROM information_schema.routines
WHERE routine_schema = DATABASE()
  AND (routine_definition LIKE '%result_detail%'
       OR routine_definition LIKE '%worklist%'
       OR routine_definition LIKE '%LOCK TABLES%');

-- 7. Event scheduler
SELECT event_name, status, interval_value, interval_field, last_executed
FROM information_schema.events
WHERE event_schema = DATABASE();

-- 8. Index (dasar keyset pagination)
SELECT table_name, index_name, non_unique,
       GROUP_CONCAT(column_name ORDER BY seq_in_index) AS cols
FROM information_schema.statistics
WHERE table_schema = DATABASE()
GROUP BY table_name, index_name, non_unique
ORDER BY table_name, index_name;

-- 9. Kolom user/password (hash MySQL password() vs hash lain)
SELECT table_name, column_name, column_type
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND table_name IN ('aguser', 'user', 'users', 'pengguna')
ORDER BY table_name, ordinal_position;

SELECT user_name, LEFT(`password`, 10) AS hash_prefix, LENGTH(`password`) AS hash_len
FROM aguser;

-- 10. Bukti lock tables / multi-statement di data konfigurasi
SELECT table_name, column_name, column_type
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND (data_type IN ('text', 'mediumtext', 'longtext', 'varchar')
       AND (column_name LIKE '%parameter%' OR column_name LIKE '%query%'
            OR column_name LIKE '%sql%'));
