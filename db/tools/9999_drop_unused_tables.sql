-- ============================================================================
-- 9999_drop_unused_tables.sql
-- Kandidat DROP untuk tabel lis.* yang TIDAK direferensikan kode openLABs.
--
-- File ini SENGAJA diletakkan di db/tools/ (bukan db/migrations/) sehingga
-- TIDAK ikut dijalankan oleh tools/migrate_all.bat.
--
-- Dasar analisa (2026-11-25, statis - tanpa menyentuh database):
--   * Scan seluruh SQL embedded di forms/*.pas, forms/*.dfm, units/*.pas,
--     units/*.dfm, utils/, TASKS/**/*.py, db/migrations/*.sql, db/tools/*.
--   * 35 tabel di bawah: 0 kemunculan nama tabel (word-boundary) di seluruh repo.
--   * schema lis tidak memiliki VIEW maupun FOREIGN KEY  -> urutan DROP bebas,
--     CASCADE hanya akan menghapus index milik tabel itu sendiri.
--   * Trigger yang ada hanya di tabel yang terpakai (kirim_hasil, nota, dst).
--
-- CAKUPAN YANG TIDAK BISA DIVERIFIKASI DARI REPO (wajib dicek manual):
--   * laporan JasperReports Server, query ad-hoc staf, aplikasi/SIMRS bridge lain
--   * tabel mapping interface (hosts, host_test_mapping*, vendor, lab_rujukan*)
--   * tabel audit/histori (log_*, *_old, order_detail_status_time) mungkin masih
--     dibutuhkan untuk penelusuran data lama walau tidak dibaca aplikasi.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- LANGKAH 0 (WAJIB): verifikasi di server PRODUKSI sebelum drop.
-- 0a. Estimasi isi & ukuran (jalankan di PG produksi):
-- ----------------------------------------------------------------------------
/*
SELECT relname,
       n_live_tup                                AS est_rows,
       pg_size_pretty(pg_total_relation_size(relid)) AS size
FROM   pg_stat_user_tables
WHERE  schemaname = 'lis'
AND    relname IN (
    'alat_test','dokter_harian','dokter_target','fisik','harga_baca',
    'harga_paket','harga_tmp','hasil_alat','hasil_lain','home_service_detail',
    'host_test_mapping','host_test_mapping_error','hosts','kelompok_test',
    'lab_rujukan','lab_rujukan_harga','log_edit_tipe_bayar','log_pasien',
    'order_baca','order_detail_status_time','order_glukometer','penomoran_ino',
    'qc_manual','reagen','reagen_out','ref_test_calculation',
    'result_detail_old','reward','tagihan_detail','telemarketing',
    'telemarketing_user','transaksi_reagen','vendor','worklist_detail',
    'worklist_tindakan_old')
ORDER BY pg_total_relation_size(relid) DESC;

-- 0b. Apakah pernah diakses sejak statistik terakhir di-reset?
--     seq_scan=0 AND idx_scan=0 AND last_idx_scan IS NULL  => tidak pernah dibaca.
SELECT relname, seq_scan, idx_scan, last_idx_scan, n_tup_ins, n_tup_upd
FROM   pg_stat_user_tables
WHERE  schemaname = 'lis'
AND    relname IN ( /* daftar sama seperti 0a */ );
*/

-- ----------------------------------------------------------------------------
-- LANGKAH 1: BACKUP tabel yang akan di-drop (jalankan di shell server PG).
-- Ganti -h/-p/-U sesuai server. Hasil: satu file .dump berisi semua tabel.
-- ----------------------------------------------------------------------------
/*
pg_dump -Fc -h 127.0.0.1 -p 5432 -U postgres -d openlab ^
  -t lis.alat_test -t lis.dokter_harian -t lis.dokter_target -t lis.fisik ^
  -t lis.harga_baca -t lis.harga_paket -t lis.harga_tmp -t lis.hasil_alat ^
  -t lis.hasil_lain -t lis.home_service_detail -t lis.host_test_mapping ^
  -t lis.host_test_mapping_error -t lis.hosts -t lis.kelompok_test ^
  -t lis.lab_rujukan -t lis.lab_rujukan_harga -t lis.log_edit_tipe_bayar ^
  -t lis.log_pasien -t lis.order_baca -t lis.order_detail_status_time ^
  -t lis.order_glukometer -t lis.penomoran_ino -t lis.qc_manual ^
  -t lis.reagen -t lis.reagen_out -t lis.ref_test_calculation ^
  -t lis.result_detail_old -t lis.reward -t lis.tagihan_detail ^
  -t lis.telemarketing -t lis.telemarketing_user -t lis.transaksi_reagen ^
  -t lis.vendor -t lis.worklist_detail -t lis.worklist_tindakan_old ^
  -f openlab_unused_tables_backup.dump
*/


-- ============================================================================
-- LANGKAH 2A (DIREKOMENDASIKAN, reversible): pindahkan ke schema "arsip".
-- Tidak menghapus data; aplikasi tetap tidak melihatnya. Bisa di-drop nanti.
--   CREATE SCHEMA IF NOT EXISTS arsip;
--   ALTER TABLE lis.<nama> SET SCHEMA arsip;
-- ============================================================================


-- ============================================================================
-- LANGKAH 2B: DROP. Uncomment blok di bawah HANYA setelah langkah 0 & 1 selesai.
-- DDL di PostgreSQL transaksional: jika ada error di tengah, seluruh blok batal.
-- ============================================================================

BEGIN;

SET search_path = lis;

-- --- Grup A: fitur yang tidak ada sama sekali di kode aplikasi -------------
DROP TABLE IF EXISTS alat_test              CASCADE;  -- mapping kode test per alat (fitur instrument tidak ada)
DROP TABLE IF EXISTS dokter_harian          CASCADE;  -- jadwal harian dokter
DROP TABLE IF EXISTS dokter_target          CASCADE;  -- target dokter per tahun
DROP TABLE IF EXISTS fisik                  CASCADE;  -- 92 kolom pemeriksaan fisik; form-nya tidak ada di repo
DROP TABLE IF EXISTS harga_baca             CASCADE;
DROP TABLE IF EXISTS harga_paket            CASCADE;  -- harga paket test per tipe pasien/urgency
DROP TABLE IF EXISTS harga_tmp              CASCADE;
DROP TABLE IF EXISTS hasil_alat             CASCADE;  -- hasil raw dari alat (bridge sekarang tulis result_detail)
DROP TABLE IF EXISTS hasil_lain             CASCADE;  -- hasil alat non-order / control
DROP TABLE IF EXISTS home_service_detail    CASCADE;  -- detail test home service
DROP TABLE IF EXISTS kelompok_test          CASCADE;  -- master kelompok test (laporan penjualan pakai string nama query saja)
DROP TABLE IF EXISTS order_baca             CASCADE;
DROP TABLE IF EXISTS order_glukometer       CASCADE;  -- tabel staging glukometer SIMRS
DROP TABLE IF EXISTS penomoran_ino          CASCADE;  -- penomoran gaya lama; sekarang pakai lis.penomoran
DROP TABLE IF EXISTS qc_manual              CASCADE;  -- QC manual (cobas IT 5000); modul QC tidak ada di repo
DROP TABLE IF EXISTS ref_test_calculation   CASCADE;
DROP TABLE IF EXISTS tagihan_detail         CASCADE;
DROP TABLE IF EXISTS worklist_detail        CASCADE;  -- tidak dipakai; worklist pakai worklist_tindakan

-- --- Grup B: tabel interface/mapping host (pastikan bridge lain tidak pakai) -
DROP TABLE IF EXISTS hosts                  CASCADE;
DROP TABLE IF EXISTS host_test_mapping      CASCADE;
DROP TABLE IF EXISTS host_test_mapping_error CASCADE;
DROP TABLE IF EXISTS vendor                 CASCADE;
DROP TABLE IF EXISTS lab_rujukan            CASCADE;
DROP TABLE IF EXISTS lab_rujukan_harga      CASCADE;

-- --- Grup C: reagen / inventori (modul stok tidak ada di kode) --------------
DROP TABLE IF EXISTS reagen                 CASCADE;
DROP TABLE IF EXISTS reagen_out             CASCADE;
DROP TABLE IF EXISTS transaksi_reagen       CASCADE;

-- --- Grup D: marketing / CRM ------------------------------------------------
DROP TABLE IF EXISTS telemarketing          CASCADE;
DROP TABLE IF EXISTS telemarketing_user     CASCADE;
DROP TABLE IF EXISTS reward                 CASCADE;

-- --- Grup E: AUDIT / HISTORI -- HATI-HATI: konfirmasi dulu apakah masih
--     dibutuhkan untuk penelusuran data lama. Isinya bisa besar.
DROP TABLE IF EXISTS log_pasien             CASCADE;  -- log tambah/ubah pasien
DROP TABLE IF EXISTS log_edit_tipe_bayar    CASCADE;  -- audit perubahan tipe bayar
DROP TABLE IF EXISTS order_detail_status_time CASCADE; -- riwayat waktu status detail order
DROP TABLE IF EXISTS result_detail_old      CASCADE;  -- backup result_detail sebelum migrasi
DROP TABLE IF EXISTS worklist_tindakan_old  CASCADE;  -- backup worklist_tindakan sebelum migrasi

COMMIT;
