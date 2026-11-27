# OpenLab Infinity Results Bridge (`infinity-results`)

Layanan sinkronisasi hasil laboratorium berkinerja tinggi dan **strictly READ-ONLY** dari **Roche Cobas Infinity (InterSystems Caché/IRIS ODBC)** ke **OpenLab PostgreSQL (`lis.result_detail`)**.

Folder ini terisolasi penuh dan tidak mengubah skrip lama di `TASKS/InfinityResults` maupun `TASKS/hl7_bridge`.

---

## Arsitektur & Peningkatan Performa

| Komponen | Implementasi | Manfaat |
| :--- | :--- | :--- |
| **Proteksi Infinity (READ-ONLY)** | `assert_readonly_sql` + `pyodbc(autocommit=True, readonly=True)` + `SQL_ATTR_ACCESS_MODE` + `SQL_TXN_READ_UNCOMMITTED` + `%NOLOCK` | Menolak segala query non-`SELECT` sebelum menyentuh ODBC; nol risiko write atau locking ke mesin produksi Infinity |
| **Seek Indeks Murni** | Pembatas indeks `r.RegisterDate >= watermark - 7d` (`IdxRegisterDate`) + `%NOINDEX` pada `ValStatus` & `SampleID LIKE` + `TS_TSDateTime` + tiebreaker `tResults.ID` | Memastikan optimizer Caché melakukan Index Seek (tidak memindai jutaan baris histori karena `TS_TSDateTime`/`ValDate` tidak terindeks) |
| **Master Catalog Cache** | `tTests`, `tTestVersions`, `trrp*` (`rrrpReport`), `tGroups`, `tInstruments`, `tDemographicValues` di-cache di RAM (default 10 menit) | Memangkas query hot-path dari 15 `LEFT JOIN` + `DISTINCT` menjadi hanya 4 tabel transaksional |
| **Batch Enrichment** | `tOrderDemographics` (`115, 116, 123, 124`) & `tComments` ditarik per batch `IN (...)` hanya jika ada hasil baru | Menghilangkan 4.000+ correlated subquery per 1.000 baris dan nol query ekstra saat idle |
| **Transformasi di Python** | Pembulatan `Decimal`, nilai kritis, `nilai_normal`, `HITUNG JENIS`, parsing tanggal/jam & sanitasi `NULL` dikerjakan lokal | Mengurangi beban CPU Infinity serta memperbaiki bug `CHARINDEX` & teks `'None'` |
| **Bulk PostgreSQL UPSERT** | 1 transaksi `INSERT ... SELECT * FROM UNNEST(...) ON CONFLICT (id, test_cd) DO UPDATE` (`psycopg3`) | Mengganti 2.000 koneksi/commit per 1.000 baris menjadi 1 round-trip, sekaligus **menjaga kolom pelaporan kritis (`lapor_*`)** |
| **Watermark Atomik** | Checkpoint tersimpan di `lis.infinity_results_state` dalam transaksi yang sama + cache RAM saat idle | Tidak ada hasil terlewat akibat tabrakan detik atau crash di tengah batch |
| **Lifecycle & Operasional** | Daemon berkelanjutan (NSSM) + backoff error eksponensial + `backlog_pause_ms` + rotasi log `.gz` | Stabil, mudah dipantau, serta hemat sumber daya pada kedua sisi server |

---

## Persiapan & Instalasi

### 1. Install Dependencies (`uv`)
Pastikan `Python >= 3.12` dan `uv` sudah terpasang, lalu jalankan di folder `TASKS/infinity_results`:

```powershell
cd D:\Docs\GitHub\openLABs\TASKS\infinity_results
uv sync
```

### 2. Siapkan Konfigurasi `.env`
Salin `.env.example` menjadi `.env` dan isi kredensial ODBC Cobas Infinity (read-only) serta OpenLab PostgreSQL:

```powershell
Copy-Item .env.example .env
```

Variabel penting di `.env`:
- **Cobas Infinity (Read-Only)**:
  - Pakai DSN Windows: `INF_INFINITY_DSN=infinity`, `INF_INFINITY_DATABASE=ACB`, `INF_INFINITY_PORT=1972`, `INF_INFINITY_USER=_SYSTEM`, `INF_INFINITY_PASSWORD=...`
  - Atau DSN-less: kosongkan `INF_INFINITY_DSN`, lalu isi `INF_INFINITY_DRIVER`, `INF_INFINITY_HOST`, `INF_INFINITY_PORT`, `INF_INFINITY_DATABASE`, `INF_INFINITY_USER`, `INF_INFINITY_PASSWORD`.
- **OpenLab PostgreSQL**: `INF_OPENLAB_HOST`, `INF_OPENLAB_PORT` (`5433`), `INF_OPENLAB_DB` (`openlab`), `INF_OPENLAB_USER` (`lis_app`), `INF_OPENLAB_PASSWORD`, `INF_OPENLAB_SCHEMA` (`lis`).
- **Mode Kursor & Indeks**: `INF_CURSOR_MODE=ts_datetime` (default) atau `val_datetime`, `INF_INDEX_DATE_COLUMN=RegisterDate` (atau `ValueResultDate` / `none`), `INF_INDEX_LOOKBACK_DAYS=7`, `INF_INFINITY_NOINDEX_HINTS=true`, `INF_INITIAL_WATERMARK`.

### 3. Terapkan Migrasi PostgreSQL
Jalankan sekali untuk menambahkan kolom `method`, `kode_dokter`, `nama_dokter` pada `lis.result_detail`, membuat unique index `(id, test_cd)`, serta tabel `lis.infinity_results_state`:

```powershell
uv run infinity-results init-db
```

*(File migrasi berada di `db/migrations/0014_infinity_results.sql`.)*

---

## Penggunaan CLI

- **Verifikasi runtime, driver, dan koneksi DB:**
  ```powershell
  uv run infinity-results check
  uv run infinity-results check --connect
  ```
- **Inspeksi indeks Cobas Infinity (read-only) untuk memverifikasi mode kursor optimal:**
  ```powershell
  uv run infinity-results inspect-indexes
  ```
- **Lihat query plan optimizer Cobas Infinity (`EXPLAIN SELECT` read-only):**
  ```powershell
  uv run infinity-results explain
  ```
- **Jalankan 1 siklus polling lalu berhenti (uji coba awal):**
  ```powershell
  uv run infinity-results run --once
  ```
- **Jalankan daemon penuh:**
  ```powershell
  uv run infinity-results run
  ```
- **Uji/tarik manual 1 nomor sampel (`SampleID`):**
  ```powershell
  uv run infinity-results sync-sample 312601010001 --dry-run
  uv run infinity-results sync-sample 312601010001
  ```
- **Backfill rentang waktu tertentu tanpa mengubah watermark daemon:**
  ```powershell
  uv run infinity-results backfill --from 2026-11-24T00:00:00 --to 2026-11-24T23:59:59 --dry-run
  uv run infinity-results backfill --from 2026-11-24T00:00:00 --to 2026-11-24T23:59:59
  ```
- **Cek status watermark & total tersinkronisasi:**
  ```powershell
  uv run infinity-results status
  ```

---

## Deployment Windows Service (NSSM) & Build Portable

- **Windows Service (mode `uv`):** jalankan `scripts\install_nssm_service.bat` sebagai Administrator, lalu `nssm start OpenLabInfinityResults`.
- **Build Portable (`.exe`):** jalankan `build_portable.bat` (menghasilkan `dist\infinity-results-portable\` dan `dist\infinity-results-portable.zip`).

---

## Pengujian Otomatis

Seluruh unit test berjalan secara *offline* tanpa koneksi Infinity maupun PostgreSQL produksi:

```powershell
uv run pytest -v
```
