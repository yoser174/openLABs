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
