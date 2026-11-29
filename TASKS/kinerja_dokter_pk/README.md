# Kinerja Dokter PK Sync (`kinerja-dokter-pk`)

Layanan sinkronisasi modern berkecepatan tinggi (**read-only Cobas Infinity ODBC** + **OpenLab PG `lis.worklist_header` & `lis.worklist_tindakan`** → **OpenLab PostgreSQL `lis.tlyn_hsl_lab`**), menggantikan script legacy berbasis MySQL (`pymysql`) + `.bat` loop 25 detik.

## Peningkatan Utama dibanding Script Legacy
- **Cukup 2 Koneksi Database (OpenLab Worklist sebagai Default)**: Secara default (`KDP_ORDER_SOURCE=worklist`, `KDP_SIMRS_ENABLED=false`), `tgl_tindakan` diambil langsung dari `lis.worklist_tindakan.tgl_tindakan` dan `tgl_daftar` dari `lis.worklist_header.tanggal_terima` lewat 1 query batch `ANY(:reg_nos)` berindeks tanpa membuka koneksi ke DB SIMRS `bridging_lis`. Bila sewaktu-waktu diperlukan fallback ke SIMRS PG, cukup aktifkan `KDP_SIMRS_ENABLED=true` dan `KDP_ORDER_SOURCE=worklist_then_simrs` (atau `simrs`) di `.env`.
- **Target langsung OpenLab PostgreSQL (`lis.tlyn_hsl_lab`)**: 100% bebas MySQL (`pymysql`), mendukung *atomic batch UPSERT* lewat `UNNEST ... ON CONFLICT (no_pendaftaran_lab, kd_tindakan_periksa)`.
- **Zero N+1 Connection Storm**: Memangkas 300+ koneksi/100 baris menjadi 1 query delta Infinity + 1 query batch demografi + 1 query batch `ANY(:reg_nos)` ke worklist OpenLab + 1 transaksi `UPSERT` ke PostgreSQL.
- **Query Infinity Berindeks & Read-Only Guard**: Menggunakan `%NOLOCK`, `RegisterDate >= watermark - lookback` (driving index `IdxRegisterDate`), serta meniadakan 4 *correlated subquery* `tOrderDemographics`.
- **Checkpoint Aman & Akurat**: `ORDER BY TS_TSDateTime ASC, ID ASC` dengan tiebreaker `(watermark_ts, watermark_id)` tersimpan atomik di tabel PostgreSQL `lis.kinerja_dokter_pk_state` (tidak mudah rusak/mundur seperti file `.ini`).
- **Kredensial Aman & Tanpa Socket Palsu**: Menghapus password hardcoded, menghapus koneksi sia-sia ke HL7 port `5605`, dan 100% *parameterized SQL* (aman terhadap apostrof seperti `Dr. Ma'ruf, SpPK`).

## Pemakaian Cepat (CLI / Paket Portabel)

```bat
:: 1. Terapkan migrasi 0030 ke OpenLab PostgreSQL (1x saja)
init_db.bat

:: 2. Cek koneksi read-only Infinity dan OpenLab PG (serta tabel worklist)
check.bat --connect

:: 3. Tarik data historis 1 Januari tahun ini s.d. hari terakhir (backfill YTD, aman & idempotent)
backfill_ytd.bat

:: 4. (Opsional) Uji 1 batch atau drain semua backlog sampai sekarang
run_once.bat
run_drain.bat

:: 5. Pasang sebagai Windows Service otomatis jalan setiap tengah malam (00:00)
install_nssm_service.bat
nssm start OpenLabKinerjaDokterPK

:: Atau alternatif tanpa NSSM via Windows Task Scheduler (pukul 00:00):
install_scheduler.bat
```

Paket portabel di `dist\kinerja-dokter-pk-portable\` sudah menyertakan `README.md` lengkap untuk end-user beserta seluruh skrip `.bat` installer.

## Stream Mikrobiologi (MK)

Stream kedua mengambil validasi mikrobiologi dari `tmicOrderTestsTS` (join `rOrderTests → tOrderTests.ID1`, kolom validasi `ValDDate/ValDHour/ValDUser`) dan menulis ke tabel target yang sama dengan watermark terpisah `lis.kinerja_dokter_pk_state.stream_name = kinerja_dokter_mk`.

Default **nonaktif**. Aktifkan hanya setelah verifikasi read-only di server:

```bat
:: Jalankan di host yang punya ODBC InterSystems + DSN infinity
uv run python scripts\verify_micro_kinerja.py --days 30
```

Hasil yang harus dicek: join `ID1` mengembalikan semua baris (join `ID` ~0), volume 30 hari wajar, dan coverage demografi 115/123/124. Setelah itu set `KDP_MK_ENABLED=true` di `.env`, lalu `run --once` untuk cek jumlah baris sebelum membiarkan jadwal harian berjalan. `backfill` dan `run --drain` mengerjakan **PK lalu MK dalam satu perintah** (masing-masing punya checkpoint sendiri); backfill menampilkan progres berlabel `[kinerja_dokter_pk]` / `[kinerja_dokter_mk]`.
