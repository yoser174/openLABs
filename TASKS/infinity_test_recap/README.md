# Infinity Test Recap (`infinity-test-recap`)

Task **terpisah** dari `TASKS/infinity_results`: menghitung jumlah test hasil laboratorium
Cobas Infinity per periode (`YYYYMM`) beserta instrumen pelaksananya, lalu menyimpan rekapnya ke
`lis.infinity_test_recap`, katalog alat ke `lis.infinity_instrument_master`, dan peta alat ↔ test
ke `lis.infinity_instrument_test_map` di OpenLab PostgreSQL.
Akses Infinity **strictly READ-ONLY** (guard `assert_readonly_sql`, `pyodbc(readonly=True)`, `%NOLOCK`).

---

## Efisiensi

| Aspek | Implementasi |
| :--- | :--- |
| **Pre-fetch 5 catalog kecil** | `tTests`, `tInstruments`, `tconTestMapping`, `thcaExportIETestMapping`, dan `tTestVersions` (`Status=1`) di-cache sekali per proses — query transaksi tidak lagi men-join tabel master/mapping |
| **Semua Instrumen (`ALL`)** | Default `RCP_RECAP_INSTRUMENT_IDS=` (kosong) menarik **seluruh instrumen** di Infinity; dapat dibatasi opsional lewat list dipisah koma (mis. `572\|\|1,572\|\|2`) |
| **Agregasi 1-tabel dulu + chunking** | `tResults` di-`GROUP BY (rOrderTests, rTestVersions, rInstruments)` dulu per potongan `RCP_RECAP_CHUNK_DAYS` (default 7 hari), baru di-join ke `tOrderTests` dan `tOrders` pada baris hasil yang sudah ringkas |
| **Index seek murni** | `r.RegisterDate >= ? AND r.RegisterDate < ?` (string ISO `'YYYY-MM-DD'`, tanpa `to_char`) memakai `IdxRegisterDate` + `%NOINDEX` pada `rTestVersions`/`rInstruments`/`Rerun`/`ValStatus` agar optimizer Caché tidak salah pilih indeks |
| **Join benar** | `tOrders o ON o.ID = ot.rOrders` (bukan tautologi) |
| **Beban Infinity minimal** | `%NOLOCK`, read-uncommitted, tanpa `ORDER BY`, dan tersedia `explain` / `inspect-indexes` untuk audit plan Caché |
| **Tulis PostgreSQL efisien** | Staging `TEMP TABLE` + `INSERT ... ON CONFLICT (periode, r_order_tests, instrument_id)` + prune anti-join dalam **1 transaksi**, plus auto-upsert master instrumen & `tconTestMapping` |
| **Idempotent** | Aman dijalankan berulang; hanya baris yang berubah yang di-update, serta mempertahankan edit manual pada master OpenLABs |

---

## Instalasi

```powershell
cd D:\Docs\GitHub\openLABs\TASKS\infinity_test_recap
uv sync

Copy-Item .env.example .env
# isi kredensial RCP_INFINITY_* dan RCP_OPENLAB_*
# default: RCP_RECAP_INSTRUMENT_IDS= (ALL instrumen) dan RCP_RECAP_EXPORT_HOST_CONFIG_ID=14
```

Terapkan migration sekali:

```powershell
uv run infinity-test-recap init-db
```

> **Task Scheduler berjalan sebagai SYSTEM**: DSN Windows yang dipakai harus **System DSN**
> (bukan User DSN), atau kosongkan `RCP_INFINITY_DSN` dan pakai mode DSN-less
> (`RCP_INFINITY_DRIVER`, `RCP_INFINITY_HOST`, `RCP_INFINITY_PORT`).

## Penggunaan

```powershell
# Verifikasi runtime + koneksi (read-only)
uv run infinity-test-recap check --connect

# Inspeksi indeks sumber & query plan optimizer Cache/IRIS (read-only)
uv run infinity-test-recap inspect-indexes
uv run infinity-test-recap explain --period 202611

# Analisis skema tabel QC, Kalibrasi, Reagen, Rerun/Alarm di Infinity (read-only -> .md & .json)
uv run infinity-test-recap inspect-schema --samples 2

# Uji baca Infinity saja, tanpa menulis PostgreSQL
uv run infinity-test-recap recap --period 202611 --dry-run

# Rekap bulan ini + bulan sebelumnya (default untuk scheduler)
uv run infinity-test-recap recap --period auto

# Rekap periode tertentu (boleh berulang / dipisah koma)
uv run infinity-test-recap recap --period 202611 --period 202610

# Backfill histori (inklusif)
uv run infinity-test-recap recap --backfill-from 202601 --backfill-to 202611

# Lihat status tabel rekap
uv run infinity-test-recap status
```

Log: `logs/infinity_test_recap.log` (+ `_error.log`), rotasi gzip 20 MB x 14.

## Jadwal harian 00:05

Dev install (dari folder task):

```bat
scripts\install_scheduler.bat
```

Portable (dari folder exe): `install_scheduler.bat`.

Keduanya membuat task `OpenLab Infinity Test Recap` -> `recap --period auto` setiap 00:05,
berjalan sebagai SYSTEM. Exit code non-zero jika gagal (terlihat di Task Scheduler).

## Skema tabel

```sql
lis.infinity_instrument_master (
  instrument_id   text PRIMARY KEY, -- tResults.rInstruments / tInstruments.ID
  instrument_name text,             -- tInstruments.Name
  group_id        integer,          -- FK -> lis.infinity_instrument_group (opsional di 0021)
  is_active       boolean,
  last_seen_at    timestamptz,
  updated_at      timestamptz
)

lis.infinity_instrument_test_map (
  id             bigint PRIMARY KEY,
  instrument_id  text,              -- FK -> lis.infinity_instrument_master
  r_tests        text,              -- FK -> lis.infinity_test_master
  source         varchar(16),       -- 'MANUAL' | 'RECAP' | 'INFINITY'
  is_active      boolean,
  UNIQUE (instrument_id, r_tests)
)

lis.infinity_test_recap (
  periode         varchar(6),   -- '202611'
  ext_sample_id   text,         -- tOrders.ExtSampleID (no_pendaftaran SIMRS)
  r_orders        text,         -- tOrderTests.rOrders
  r_order_tests   text,         -- tResults.rOrderTests
  r_tests         text,         -- tTestVersions.rTests
  instrument_id   text,         -- tResults.rInstruments ('' untuk input manual tanpa alat)
  instrument_name text,         -- tInstruments.Name atau 'Manual / Tanpa Alat'
  test_name       text,
  external_code   text,         -- thcaExportIETestMapping.ExternalCode
  jum             integer,      -- COUNT(*) hasil pada alat tsb
  refreshed_at    timestamptz,
  PRIMARY KEY (periode, r_order_tests, instrument_id)
)
```

## Verifikasi hasil

```sql
-- PostgreSQL: ringkasan per periode dan alat
SELECT periode, instrument_id, COALESCE(instrument_name, '-'), COUNT(*) AS rows, SUM(jum) AS total
FROM lis.infinity_test_recap
GROUP BY periode, instrument_id, instrument_name
ORDER BY periode DESC, total DESC;

-- Cek idempotensi: jalankan `recap --period 202611` dua kali,
-- jumlah rows & SUM(jum) harus sama.
```

## Test

```powershell
uv run pytest -v
```

## Build portable

```bat
build_portable.bat            rem onefile (disarankan)
build_portable.bat onedir
```

Output: `dist\infinity-test-recap-portable\` + `.zip` berisi exe, `.env.example`,
migration 0016, dan skrip `.bat` portable.
