# OpenLABs — Laboratory Information System

**OpenLABs** adalah sistem informasi laboratorium (LIS) berbasis **Delphi 10.3 + FMSoft UniGUI + FireDAC** dengan backend **PostgreSQL 18**, pelaporan **JasperReports**, serta modul integrasi Python (**Roche Cobas Infinity** & **SIMRS**).

---

## Fitur Utama & Struktur Menu

| Grup Menu | Submenu / Form | Class Frame | Keterangan |
| :--- | :--- | :--- | :--- |
| **Front Office** | Worklist, Pendaftaran, Penerimaan Sampel | `TUniFOWorklist`, `TUniFODaftarMainWin`, `TuniSampleReceive` | Alur pendaftaran pasien, worklist order, dan penerimaan spesimen |
| **Viewer Hasil Lab** | Hasil By No MR, Kirim Email, Monitoring Kritis | `TUniVHasilByMR`, `TUniVKirimEmail`, `TUniViewerCriticalMon` | Penayangan hasil lab, pengiriman email, dan pantauan nilai kritis |
| **Administrations** | Test, Akun | `TUniAdmTests`, `TUniUsers` | Pengaturan master pemeriksaan (`lis.test`), nilai normal, & hak akses user |
| **Administrations** | **Mapping SIMRS - Infinity** | `TUniMapTindakanInfinity` | Mapping 1 `lis.test` ↔ banyak kode internal Infinity (`r_tests`) & master reagen |
| **Administrations** | **Group Instrument** | `TUniAdmInstrumentGroup` | Master kelompok alat & vendor penyedia (Kimia & Imunologi, Hematologi, Koagulasi, dll.) |
| **Administrations** | **Master Instrument** | `TUniAdmInstrument` | Daftar alat Cobas Infinity, assignment ke Group/Vendor, dan mapping test alat ↔ `r_tests` |
| **Reports** | **Laporan CPRR Infinity** | `TUniRepCprrInfinity` | Laporan CPRR bulanan: perbandingan Order SIMRS vs Test Terpakai Infinity, konsumsi reagen, pengulangan (`rerun_count` & `% Ulang`), audit selisih, filter per Group/Vendor & Alat, serta export PDF/Excel (Jasper) & CSV |
| **Mikrobiologi** | Program TB | `TUniProgramTB` | Pencatatan dan pelaporan mikrobiologi TB |

---

## Arsitektur Rekonsiliasi & CPRR (Cobas Infinity ↔ SIMRS)

```
  [Roche Cobas Infinity ODBC - READ-ONLY]
       │  (tResults + tOrderTests + tOrders + tTests + tInstruments + tconTestMapping)
       ▼
  TASKS/infinity_test_recap
       ├──▶ lis.infinity_test_recap       (per periode, r_order_tests, instrument_id)
       ├──▶ lis.infinity_instrument_master (katalog alat Infinity)
       └──▶ lis.infinity_instrument_test_map (peta alat <-> r_tests)

  [SIMRS / OpenLABs]
       lis.worklist_header ──▶ lis.worklist_tindakan (kd_tindakan)
                                     │
                                     ▼ (BTRIM(kd_tindakan) = BTRIM(lis.test.kode))
                                 lis.test ◀──▶ lis.test_infinity_map ◀──▶ lis.infinity_test_master
                                                                               │ (reagent_code, reagent_per_test)
                                                                               ▼
                                                   lis.v_infinity_recap_reconcile & fn_cprr_monthly_*
                                                   (Reportable, Total Run, Reagen, Rerun & %, Filter Group/Alat)
```

- **Master Single Source of Truth:** Mapping SIMRS mengacu langsung ke **`lis.test`** (`lis.test_infinity_map`, mendukung **1-to-many** 1 item `lis.test` ↔ banyak `r_tests` Infinity) dan mengabaikan `external_code` pada pencocokan.
- **Anti Double-Counting:** View `lis.v_infinity_recap_reconcile` menjaga kardinalitas 1:1 per item recap (`(periode, r_order_tests, instrument_id)`).
- **Multi-Instrument & Group Vendor:** `reportable_tests` dihitung unik (`COUNT(DISTINCT r_order_tests)`), `total_runs = SUM(jum)`, `rerun_count = GREATEST(SUM(jum) - COUNT(DISTINCT r_order_tests), 0)`, dan `% Ulang = ROUND(100.0 * rerun_count / NULLIF(total_runs, 0), 2)`. Laporan dapat difilter per **Group Instrument / Vendor** (`lis.infinity_instrument_group`) dan per **Alat**.

---

## Persiapan Environment Development (dari nol sampai siap coding)

Panduan ini menyiapkan mesin developer Windows dari kosong sampai aplikasi bisa dibuild, dijalankan, dan siap dikoding.

### 1. Software yang harus terpasang

| Komponen | Kebutuhan | Catatan |
| :--- | :--- | :--- |
| **Windows** | 10/11 x64 | Semua tooling (Delphi, PG, task Python) diuji di x64 |
| **Delphi** | RAD Studio 20.0 (Delphi 10.3.3) | `build.bat` memakai `C:\Program Files (x86)\Embarcadero\Studio\20.0`; sesuaikan `BDS=` bila lokasi lain |
| **FMSoft UniGUI** | Paket VCL `uniGUI21VCL`, `uniGUIMainModule`, `uniGUIServerModule` | Project terdiri dari `TUniFrame`; install lewat GetIt/installer FMSoft dan pastikan package terdaftar di IDE |
| **PostgreSQL** | 18 x64 + client tools (`psql`, `pg_restore`, `libpq.dll`) | Dev memakai port **5433** (produksi 5432); tooling di `db/tools` mencari `PostgreSQL\18\bin` |
| **Git** | versi apa pun | Akses ke repo `openLABs` |
| **Python + uv** | Python ≥ 3.12 dan `uv` | Untuk modul bridging/rekap di `TASKS/*` |
| **Jaspersoft Studio + JasperReports Server 8** | opsional | Hanya bila mengerjakan laporan `.jrxml` |
| **ODBC InterSystems** | opsional | Hanya bila menjalankan task yang membaca Roche Cobas Infinity |

Verifikasi cepat di PowerShell:

```powershell
git --version
python --version
uv --version
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" --version
Test-Path "C:\Program Files (x86)\Embarcadero\Studio\20.0\bin\rsvars.bat"
```

### 2. Clone repo & aturan file rahasia

```powershell
git clone https://github.com/yoser174/openLABs.git
cd openLABs
```

- **Jangan commit** `OpenLab.ini`, `.env`, `TASKS/HL7_ORDER/*.ini`, dan `files/qz-tray-cert.js` (sudah masuk `.gitignore`).
- Kredensial DB/service selalu lewat environment variable atau file `.env` lokal (lihat `.env.example` tiap task).
- Folder legacy `TASKS/HL7_ORDER`, `TASKS/HASIL_SIMRS`, `TASKS/InfinityResults` di-ignore karena berisi DSN/kredensial tertanam; penggantinya `TASKS/hl7_bridge`, `TASKS/infinity_results`, `TASKS/infinity_test_recap`.

### 3. Database `openlab` (pilih salah satu)

**Opsi A — restore dump PostgreSQL (paling cepat).** Butuh PostgreSQL 18+ dan dump dari server sumber:

```bat
set PGPASSWORD=<password superuser postgres>
set LISAPP_PWD=<password baru untuk role lis_app>
db\tools\restore_openlab.bat 127.0.0.1 5433 D:\backup\pg\openlab.dump English_Indonesia.1252
```

`REPLACE=1` akan **DROP** database `openlab` yang sudah ada (destruktif). Verifikasi: ±117 tabel pada schema `lis`, `worklist_header` ±347 ribu baris, login `lis_app` berhasil.

**Opsi B — migrasi dari MySQL produksi.** Set kredensial lewat environment (jangan tulis di file), lalu jalankan:

```bat
set MYSQL_PWD=<password MySQL lisUsr>
set MYSQL_HOST=127.0.0.1
set MYSQL_PORT=3306
set MYSQL_USER=lisUsr
set MYSQL_DB=openlab
set PGPASSWORD=<password postgres>
set PGHOST=127.0.0.1
set PGPORT=5433
set PGUSER=postgres
set PGDATABASE=openlab
db\tools\migrate_all.bat
```

`migrate_all.bat` hanya menjalankan `0001`, load data, `0002`–`0004`, `0010`, `0011`, `0005`, lalu `db/tests/all.sql`. Migrasi berikut **wajib dijalankan manual berurutan** (semua idempoten, `IF NOT EXISTS`):

```powershell
$env:PGPASSWORD = "<password postgres>"
$psql = "C:\Program Files\PostgreSQL\18\bin\psql.exe"
$conn = @("-h", "127.0.0.1", "-p", "5433", "-U", "postgres", "-d", "openlab", "-v", "ON_ERROR_STOP=1")
Get-ChildItem db\migrations\*.sql |
  Where-Object { $_.Name -ge "0012" } |
  Sort-Object Name |
  ForEach-Object {
    Write-Host "==> $($_.Name)"
    & $psql @conn -f $_.FullName
    if ($LASTEXITCODE -ne 0) { throw "Migrasi gagal: $($_.Name)" }
  }
```

Setelah semua migrasi (sampai `0026`), rapikan:

```powershell
& $psql @conn -c "ALTER DATABASE openlab SET timezone TO 'Asia/Jakarta'"
& $psql @conn -c "ALTER ROLE lis_app PASSWORD '<password lis_app>'"
& $psql @conn -c "ANALYZE"
& $psql @conn -f db\tests\all.sql
```

> Urutan migrasi tidak boleh acak: `0016` (tabel recap) → `0017` (master mapping) → `0018` (fungsi CPRR) → `0019`–`0021` (penyederhanaan mapping, instrument group) → `0022`–`0026` (optimasi & fair billing).

### 4. Konfigurasi aplikasi (`OpenLab.ini`)

Salin [OpenLab.ini.example](file:///d:/Docs/GitHub/openLABs/OpenLab.ini.example) menjadi `Win64\Release\OpenLab.ini`, lalu isi:

```ini
[Db]
Host=127.0.0.1
Port=5433
Database=openlab
User=lis_app
Password=<password lis_app>
VendorLib=D:\Program Files\PostgreSQL\18\bin\libpq.dll

[Settings]
JasperMode=rest
JasperUrl=http://localhost:8080/jasperserver
JasperUser=jasperadmin
JasperPassword=<password jasper>
```

`VendorLib` harus menunjuk `libpq.dll` milik PostgreSQL 18 yang sama dengan server DB.

### 5. Build & jalankan aplikasi

1. **Matikan** `OpenLab.exe` yang sedang berjalan (build ke `Win64\Release` akan gagal `F2039 Could not create output file` bila exe terkunci).
2. Build dari root repo:

   ```bat
   build.bat
   ```

   `build.bat` memanggil `rsvars.bat` lalu `msbuild OpenLab.dproj /p:Config=Release /p:Platform=Win64`; output `Win64\Release\OpenLab.exe`.
3. Jalankan `Win64\Release\OpenLab.exe`, buka `http://localhost:88` (uniGUI standalone), login dengan user aplikasi.
4. Log server: `Win64\Release\log\openlab_exe\A<YYYY-MM-DD>.log` — error FireDAC/libpq (mis. `relation "..." does not exist`) muncul di sini.
5. Setiap restart server = semua sesi browser invalid (`HTTP/1.1 404`); cukup Ctrl+F5 lalu login ulang, bukan bug.

### 6. Setup task Python (`TASKS/*`, opsional sesuai modul)

| Task | Prefix env | Fungsi |
| :--- | :--- | :--- |
| `TASKS/hl7_bridge` | `HL7_` | Bridge order/batal SIMRS → Infinity & OpenLab |
| `TASKS/infinity_results` | `INF_` | Stream hasil tervalidasi Infinity → `lis.result_detail` |
| `TASKS/infinity_test_recap` | `RCP_` | Rekap jumlah test Infinity per periode → `lis.infinity_test_recap` |
| `TASKS/backup_job` | `BAK_` | Backup harian: `pg_dump` + export JasperReports → satu bundle zip + retensi |

Pola setup semua task:

```powershell
cd TASKS\infinity_test_recap
uv sync
Copy-Item .env.example .env    # isi kredensial
uv run infinity-test-recap check
uv run pytest -q               # unit test
```

Build paket portable Windows: `build_portable.bat` di folder task (menghasilkan `dist\<nama>-portable.zip`). Instalasi service memakai `scripts\install_scheduler.bat` / `scripts\portable\install_nssm_service.bat` (butuh Administrator).

### 7. Laporan Jasper (opsional)

Compile `reports/jasper/laporan_cprr_infinity.jrxml` di Jaspersoft Studio menjadi `.jasper`, deploy ke folder `/reports/OPENLAB/` di JasperReports Server. Parameter dan alur detail: [README_CPRR_JASPER.md](file:///d:/Docs/GitHub/openLABs/reports/jasper/README_CPRR_JASPER.md).

### 8. Checklist "siap programming"

- [ ] Delphi membuka `OpenLab.dproj` tanpa missing package (UniGUI/FireDAC) dan `build.bat` sukses.
- [ ] PostgreSQL 5433 hidup, database `openlab` ada, schema `lis` lengkap (±117 tabel).
- [ ] `db\tests\all.sql` lulus tanpa error.
- [ ] `OpenLab.exe` melayani `http://localhost:88` dan login berhasil.
- [ ] (Bila mengerjakan integrasi) `uv run <task> check` OK dan `uv run pytest -q` lulus.

### 9. Troubleshooting umum

| Gejala | Penyebab | Solusi |
| :--- | :--- | :--- |
| `F2039 Could not create output file` | `OpenLab.exe` masih berjalan / file terkunci | Hentikan exe, build ulang |
| `HTTP/1.1 404` setelah restart | uniGUI invalidates semua sesi | Ctrl+F5, login ulang |
| `relation "..." does not exist` | Migrasi belum lengkap | Jalankan `0012`–`0026` berurutan |
| `psql` / `pg_restore` tidak ditemukan | Folder `bin` PostgreSQL belum di PATH | Tambahkan `PostgreSQL\18\bin` ke PATH |
| `libpq.dll` tidak ditemukan saat start | `VendorLib` di `OpenLab.ini` salah | Arahkan ke `libpq.dll` PG 18 |
| Package UniGUI tidak ditemukan | UniGUI belum terpasang / versi beda | Install paket UniGUI untuk Delphi 10.3, cek Library Path IDE |

---

## Setup & Deployment Cepat

### 1. Database PostgreSQL (`db/migrations/`)
Jalankan migrasi berurutan pada database `openlab` schema `lis` (utama untuk fitur Infinity Recap, Mapping, Instrument Group, & CPRR):
1. `0016_infinity_test_recap.sql` — Skema `lis.infinity_test_recap`, `lis.infinity_instrument_master`, `lis.infinity_instrument_test_map`.
2. `0017_tindakan_infinity_mapping.sql` — Master `lis.infinity_test_master`, fungsi sync & view rekonsiliasi dasar.
3. `0018_cprr_report.sql` — Kolom reagen pada `infinity_test_master`, fungsi CPRR bulanan (`fn_cprr_monthly_*`), dan registrasi menu `Laporan CPRR Infinity`.
4. `0019_simplify_mapping_ignore_extcode.sql` — Penyederhanaan alur mapping langsung `kode` ↔ `r_tests` tanpa `external_code`.
5. `0020_test_master_mapping_and_instruments.sql` — Relasi berbasis `lis.test` (`lis.test_infinity_map`), join `worklist_header` + `worklist_tindakan`, & multi-instrument CPRR.
6. `0021_instrument_group_and_mapping.sql` — `lis.infinity_instrument_group` (Vendor), mapping alat ↔ `r_tests`, filter `p_group_code`, dan registrasi menu **Group Instrument** & **Master Instrument**.

Uji SQL terisolasi (`ROLLBACK`) tersedia di [db/tests/](file:///d:/Docs/GitHub/openLABs/db/tests).

### 2. Konfigurasi Aplikasi (`Win64\Release\OpenLab.ini`)
Buat file `OpenLab.ini` lokal di sebelah `OpenLab.exe` (jangan di-commit ke Git):
```ini
[Db]
Host=127.0.0.1
Port=5433
Database=openlab
User=lis_app
Password=CHANGE_ME_PASSWORD
VendorLib=D:\Program Files\PostgreSQL\18\bin\libpq.dll

[Settings]
JasperMode=rest
JasperUrl=http://localhost:8080/jasperserver
JasperUser=jasperadmin
JasperPassword=CHANGE_ME_JASPER_PASSWORD
JasperReportFolder=/reports/OPENLAB/
JasperResultFolder=/reports/INFINITY/
```

### 3. Build Aplikasi Delphi (Win64 Release)
```bat
build.bat
```
Menghasilkan `Win64\Release\OpenLab.exe` (server UniGUI HTTP default port konfigurasi aplikasi).

### 4. JasperReports CPRR (`reports/jasper/`)
- Compile [laporan_cprr_infinity.jrxml](file:///d:/Docs/GitHub/openLABs/reports/jasper/laporan_cprr_infinity.jrxml) di Jaspersoft Studio menjadi `.jasper` dan deploy ke `/reports/OPENLAB/laporan_cprr_infinity`.
- Parameter: `PARAM1` (periode `YYYYMM`), `PARAM2` (filter reagen), `PARAM3` (filter status), `PARAM4` (kode group/vendor), `PARAM5` (ID alat). Detail panduan di [README_CPRR_JASPER.md](file:///d:/Docs/GitHub/openLABs/reports/jasper/README_CPRR_JASPER.md).

### 5. Background Task Rekap Cobas Infinity (`TASKS/infinity_test_recap`)
```powershell
cd TASKS\infinity_test_recap
uv sync
Copy-Item .env.example .env
uv run infinity-test-recap check --connect
uv run infinity-test-recap recap --period auto
```
- Default `RCP_RECAP_INSTRUMENT_IDS=` (kosong) menarik **semua instrumen** dari Cobas Infinity secara strictly READ-ONLY dan otomatis mengisi `lis.infinity_instrument_master` & `lis.infinity_instrument_test_map`.
- Untuk membuat paket portable Windows x64 (`dist\infinity-test-recap-portable.zip`), jalankan `TASKS\infinity_test_recap\build_portable.bat`.
- Dokumentasi lengkap: [TASKS/infinity_test_recap/README.md](file:///d:/Docs/GitHub/openLABs/TASKS/infinity_test_recap/README.md).
