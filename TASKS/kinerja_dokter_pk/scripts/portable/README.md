# Panduan Pengguna — OpenLab Kinerja Dokter PK Sync (`kinerja-dokter-pk`)

Paket **Portable Edition (Windows 64-bit)** ini menyinkronkan data validasi dokter Patologi Klinik (SpPK) secara **READ-ONLY** dari **Roche Cobas Infinity** + **OpenLab Worklist (`lis.worklist_header` & `lis.worklist_tindakan`)** ke tabel tujuan **OpenLab PostgreSQL (`lis.tlyn_hsl_lab`)** — tanpa MySQL dan tanpa membuka koneksi ke database SIMRS secara default.

---

## 1. Isi Paket

| File / Folder | Fungsi |
|---|---|
| `kinerja-dokter-pk.exe` | Aplikasi utama (Python runtime + driver PostgreSQL + pyodbc + migrasi SQL sudah tertanam). |
| `.env.example` | Contoh file konfigurasi. Salin menjadi `.env` sebelum menjalankan aplikasi. |
| `migrations\0030_kinerja_dokter_pk_sync.sql` | Script migrasi database OpenLab (index unik & tabel checkpoint `lis.kinerja_dokter_pk_state`). |
| `init_db.bat` | Menjalankan migrasi `0030` ke OpenLab PostgreSQL (cukup dijalankan **1 kali**). |
| `check.bat` | Mengecek file `.env`, driver ODBC/PostgreSQL, dan mengetes koneksi live ke database. |
| `backfill_ytd.bat` | Menarik seluruh data dari **1 Januari tahun ini s.d. hari terakhir** untuk stream PK (dan MK bila `KDP_MK_ENABLED=true`), atau rentang `--from` / `--to`. |
| `run_once.bat` | Menjalankan 1 batch sinkronisasi lalu keluar (cocok untuk uji coba awal). |
| `run_drain.bat` | Menguras semua batch tertunda hingga waktu sekarang lalu keluar. |
| `run.bat` | Menjalankan service/daemon secara langsung di terminal (mengikuti `KDP_SCHEDULE_MODE`). |
| `status.bat` | Menampilkan posisi *watermark* terakhir, jumlah baris tersinkron, dan error terakhir (jika ada). |
| `verify_gap.bat` | **Read-only**: mengukur selisih hasil (default glukometer `ExtTestID=1997`) di Cobas Infinity vs `lis.tlyn_hsl_lab` untuk 1 bulan, termasuk baris yang dilewati karena *sample prefix* dikecualikan. Tidak menulis apa pun. |
| `set_watermark.bat` | Mengubah posisi *watermark* secara manual (misalnya `--ts 20260101000000`). |
| `install_nssm_service.bat` | Memasang aplikasi sebagai **Windows Service** (`OpenLabKinerjaDokterPK`) menggunakan NSSM. |
| `uninstall_nssm_service.bat` | Menghentikan dan menghapus Windows Service `OpenLabKinerjaDokterPK`. |
| `install_scheduler.bat` | Alternatif tanpa NSSM: mendaftarkan tugas harian pukul **00:00** ke **Windows Task Scheduler**. |
| `README.md` | Panduan penggunaan ini. |

---

## 2. Prasyarat Server Target

1. Windows 64-bit (Windows Server / Windows 10 / 11).
2. **Driver ODBC InterSystems Caché / IRIS (`InterSystems ODBC`)** atau DSN Windows (default `infinity`) sudah terpasang di server untuk akses **READ-ONLY** ke Cobas Infinity.
3. Akses jaringan ke:
   - **Cobas Infinity** (port default `1972`, DB `ACB`).
   - **OpenLab PostgreSQL** (port default `5433`, DB `openlab`, schema `lis`).
4. **Database SIMRS tidak diperlukan secara default** (`KDP_SIMRS_ENABLED=false`, `KDP_ORDER_SOURCE=worklist`).

---

## 3. Instalasi Awal (Langkah demi Langkah)

1. Ekstrak seluruh isi folder ini ke direktori permanen di server, misalnya:
   ```text
   D:\Services\kinerja_dokter_pk\
   ```
2. Salin `.env.example` menjadi `.env`, lalu buka dengan Notepad/editor dan sesuaikan nilai konfigurasi:
   - **Cobas Infinity**: `KDP_INFINITY_DSN` (atau `HOST`/`PORT`/`DATABASE`), `KDP_INFINITY_USER`, `KDP_INFINITY_PASSWORD`.
   - **OpenLab PostgreSQL**: `KDP_OPENLAB_HOST`, `KDP_OPENLAB_PORT`, `KDP_OPENLAB_DB`, `KDP_OPENLAB_USER`, `KDP_OPENLAB_PASSWORD`.
   - Biarkan `KDP_ORDER_SOURCE=worklist` dan `KDP_SIMRS_ENABLED=false` agar seluruh timestamp order dibaca langsung dari `lis.worklist_header` dan `lis.worklist_tindakan`.
3. Buka **Command Prompt** di folder tersebut lalu uji koneksi database:
   ```bat
   check.bat
   ```
   Pastikan baris berikut tampil **`OK`**:
   - `Infinity (read-only): OK`
   - `SIMRS PG  : disabled (using OpenLab worklist_header + worklist_tindakan)`
   - `OpenLab PG (...): OK`
   - `Worklist tables     : OK`
4. Terapkan migrasi skema database OpenLab (**cukup sekali** pada instalasi pertama):
   ```bat
   init_db.bat
   ```

---

## 4. Menarik Data 1 Januari Tahun Ini s.d. Hari Terakhir (Backfill YTD)

Aplikasi sudah mendukung penarikan historis cepat dengan jendela tanggal terindeks (`KDP_INDEX_WINDOW_DAYS=7`) agar beban Cobas Infinity tetap ringan dan tidak ada data terlewat. Karena target `lis.tlyn_hsl_lab` memakai *UPSERT atomik*, proses backfill **aman dijalankan ulang (tidak akan membuat data ganda)**.

- **Tarik penuh dari 1 Januari tahun berjalan (`YYYY-01-01 00:00:00`) s.d. sekarang:**
  ```bat
  backfill_ytd.bat
  ```
- **Tarik dengan rentang tanggal tertentu:**
  ```bat
  kinerja-dokter-pk.exe backfill --from 2026-01-01 --to 2026-11-29
  ```
- **Melanjutkan backfill jika sempat terputus (tanpa mengulang dari 1 Januari):**
  ```bat
  backfill_ytd.bat --resume
  ```
- **Cek progres / posisi terakhir:**
  ```bat
  status.bat
  ```

> **Tip:** Sangat disarankan menjalankan `backfill_ytd.bat` **satu kali sebelum** menyalakan Windows Service rutin tengah malam, agar seluruh data tahun berjalan sudah lengkap terlebih dahulu.

Backfill berjalan **per stream**: stream PK (`kinerja_dokter_pk`) dikuras lebih dulu, lalu stream MK (`kinerja_dokter_mk`) bila diaktifkan. Setiap stream punya *watermark* sendiri di tabel `lis.kinerja_dokter_pk_state`, jadi salah satu stream boleh di-reset/diulang tanpa mengganggu stream lain. Output diawali label `[kinerja_dokter_pk]` / `[kinerja_dokter_mk]`.

---

## 4b. Verifikasi Gap Read-Only (tanpa menulis apa pun)

Mengukur selisih hasil bulanan antara Cobas Infinity dan `lis.tlyn_hsl_lab`, sekaligus memisahkan baris yang dilewati karena *sample prefix* dikecualikan (`KDP_EXCLUDED_SAMPLE_PREFIXES`) atau karena syarat demographic (dokter 115 + req 123/124) tidak terpenuhi. Berguna sebelum menjalankan backfill koreksi.

```bat
verify_gap.bat --month 2026-11
```

- Fokus default glukometer `--test 1997`; pembanding default Excel `--excel-total 14497`, DB `--db-total 13192` (bisa diubah).
- Semua statement melewati guard **read-only**: tidak ada INSERT/UPDATE/DELETE.
- Output `[4b]` menampilkan sebaran `TS_TSDateTime` baris yang bisa direcover → dipakai menentukan batas `--to` backfill agar tidak menyeret data bulan berikutnya.
- **Rekonsiliasi per kode pemeriksaan (`--all-tests`):** pecah sisa selisih bulanan per `ExtTestID` — membandingkan set kunci Infinity vs `tlyn_hsl_lab` untuk bulan tersebut, lalu menandai mana yang masih *missing*, berapa yang ada di `worklist_tindakan`, dan berapa yang TS-nya melewati *watermark*:
  ```bat
  verify_gap.bat --month 2026-11 --all-tests
  ```

---

## 4a. Stream Mikrobiologi (MK) — Opsional

Stream MK menarik validasi mikrobiologi dari tabel Infinity `tmicOrderTestsTS` dan menulis ke `lis.tlyn_hsl_lab` yang sama, dengan *watermark* terpisah. **Default nonaktif.**

1. Verifikasi dulu query MK ke Infinity (read-only). Di paket ini cukup jalankan:
   ```bat
   check.bat
   ```
   dengan `KDP_MK_ENABLED=true` di `.env`; baris `MK query : OK (probe rows=...)` harus muncul tanpa `FAIL`.
2. Aktifkan sinkronisasi MK di `.env`:
   ```env
   KDP_MK_ENABLED=true
   KDP_MK_STREAM_NAME=kinerja_dokter_mk
   KDP_MK_INITIAL_WATERMARK=ytd
   ```
3. Tarik data historis MK (sekaligus dengan PK):
   ```bat
   backfill_ytd.bat
   ```
   Atau resume bila terputus: `backfill_ytd.bat --resume`.
4. Setelah aktif, `run.bat` / service harian otomatis mengerjakan **PK dan MK dalam satu proses** (satu kali jalan, dua checkpoint).
5. Cek posisi kedua stream: `status.bat` (menampilkan dua blok `Stream`).

---

## 5. Instalasi sebagai Service (Jalan Otomatis Setiap Tengah Malam `00:00`)

Secara default di konfigurasi:
- `KDP_SCHEDULE_MODE=daily`
- `KDP_SCHEDULE_TIME=00:00` (format 24 jam waktu lokal server)
- `KDP_RUN_ON_START=false`

Saat berjalan dalam mode `daily`, service akan standby hampir tanpa memakai CPU, lalu otomatis bangun tepat pukul **00:00** setiap malam untuk menguras semua data hasil baru sejak *watermark* terakhir.

Pilih **salah satu** dari dua cara pemasangan berikut:

### Opsi A — Windows Service via NSSM (Direkomendasikan)
1. Letakkan `nssm.exe` (64-bit) di folder `D:\Services\kinerja_dokter_pk\` (atau pastikan `nssm.exe` sudah ada di `PATH` Windows).
2. Klik kanan Command Prompt → **Run as Administrator**, lalu masuk ke folder aplikasi dan jalankan:
   ```bat
   install_nssm_service.bat
   ```
3. Jalankan service:
   ```bat
   nssm start OpenLabKinerjaDokterPK
   nssm status OpenLabKinerjaDokterPK
   ```
4. Log output service tersimpan di `logs\service_stdout.log` dan `logs\kinerja_dokter_pk.log`.
5. Untuk menghapus service bila diperlukan:
   ```bat
   uninstall_nssm_service.bat
   ```

> **Catatan `KDP_RUN_ON_START`:** Default bernilai `false`, sehingga ketika service baru di-start di siang hari, service langsung menunggu pukul `00:00` berikutnya. Jika ingin service juga langsung melakukan sync sekali sesaat setelah komputer reboot/service start, ubah `KDP_RUN_ON_START=true` di `.env` lalu restart service.

### Opsi B — Windows Task Scheduler (Tanpa `nssm.exe`)
Jika tidak menggunakan NSSM, buka Command Prompt **Run as Administrator** dan jalankan:
```bat
install_scheduler.bat
```
Skrip ini akan membuat tugas Windows **Task Scheduler** bernama `OpenLab Kinerja Dokter PK` yang menjalankan `kinerja-dokter-pk.exe run --drain` setiap hari pukul **00:00** dengan akun `SYSTEM`.

---

## 6. Kustomisasi & Troubleshooting

- **Mengubah jam jalan harian (misalnya menjadi pukul `00:15` atau `23:30`):**
  Ubah `KDP_SCHEDULE_TIME=00:15` di `.env` lalu restart service `OpenLabKinerjaDokterPK`.
- **Ingin sinkronisasi real-time setiap N detik (bukan hanya tengah malam):**
  Ubah di `.env`:
  ```env
  KDP_SCHEDULE_MODE=interval
  KDP_POLL_INTERVAL_SEC=10
  ```
- **Mengaktifkan fallback ke DB SIMRS `bridging_lis` (opsional):**
  Isi kredensial `KDP_SIMRS_*` di `.env`, lalu ubah:
  ```env
  KDP_SIMRS_ENABLED=true
  KDP_ORDER_SOURCE=worklist_then_simrs
  ```
- **Cek status checkpoint kapan saja:**
  Jalankan `status.bat` untuk melihat `Watermark TS`, `Rows Synced Total`, dan `Last Error` (bila ada gangguan jaringan/ODBC).
