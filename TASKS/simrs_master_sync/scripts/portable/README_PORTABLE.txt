SIMRS MASTER SYNC (portable)
============================

Isi paket:
  simrs-master-sync.exe        aplikasi (tanpa perlu install Python)
  .env.example                 contoh konfigurasi -> salin jadi .env
  migrations\0036_simrs_master.sql
  migrations\0037_ward_unit_hierarchy.sql
  check.bat / init_db.bat / sync.bat / status.bat / inspect_unit.bat
  install_task.bat             daftarkan sync harian 02:30 (Task Scheduler)

Langkah deploy:
  1. Salin folder ini ke server (mis. D:\apps\simrs_master_sync).
  2. copy .env.example .env  lalu isi kredensial SIMRS & OpenLab.
     - SIMRS WAJIB user read-only (mis. user_lis).
     - OpenLab: user lis_app.
  3. check.bat            -> semua harus OK (read_only=on untuk SIMRS).
  4. init_db.bat          -> 0036 + 0037: buat lis.mst_ruangan & lis.mst_unit_lab,
                             kolom parent_kd_unit (ruangan -> unit), seed 451 IGD.
  5. sync.bat --dry-run   -> lihat rekap sebelum menulis.
  6. sync.bat             -> upsert master; kode unit tak dikenal ditandai
                             NEEDS REVIEW (isi nm_unit manual setelahnya).
                             Induk tiap ruangan diambil dari unit dengan order
                             terbanyak; parent_kd_unit yang sudah ada tak ditimpa.
  7. inspect_unit.bat 400143156
                          -> analisa read-only: distribusi reg_unit + ward,
                             tindakan/dokter teratas, penjamin, tren bulanan.
  8. install_task.bat     -> opsional, sync harian 02:30.

Catatan:
  * Bridge/service lain tidak disentuh; semua akses SIMRS berjalan dalam
    transaksi READ ONLY (default_transaction_read_only=on).
  * nm_ruangan / nm_unit / parent_kd_unit TIDAK pernah ditimpa oleh sync;
    hanya diisi bila masih NULL. Aman dikoreksi manual.
  * MST_RECAP_DAYS=365 secara default; 0 = seluruh riwayat (lebih berat).
