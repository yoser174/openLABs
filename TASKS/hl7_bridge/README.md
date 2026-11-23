# OpenLab HL7 Order & Cancel Bridge (`hl7-bridge`)

Implementasi ulang modul bridging order & pembatalan laboratorium (`HL7 OML^O21`) berkinerja tinggi untuk **SIMRS PostgreSQL (`bridging_lis`) → Roche Cobas Infinity (MLLP TCP) & OpenLab PostgreSQL (`schema lis`)**.

Folder ini terisolasi penuh dan tidak mengubah skrip lama di `TASKS/HL7_ORDER`.

---

## Arsitektur & Peningkatan Performa

| Komponen | Implementasi | Manfaat |
| :--- | :--- | :--- |
| **Lifecycle & Drain** | Daemon berkelanjutan (`DaemonRunner` + NSSM) + *Zero-Sleep Backlog Drain* | Tidak ada overhead restart; saat antrian penuh, batch berikutnya langsung ditarik dengan jeda `0 ms` |
| **Database Pooling** | `SQLAlchemy 2.0` (`pool_size=3`, `prepare_threshold=1`) | Memangkas handshake TCP/Auth & memanfaatkan server-side prepared statements PostgreSQL |
| **Penarikan SIMRS** | Pure B-Tree Index Seek (`sysdatetime >= wm` + `HAVING`) & batch 2-query | Menghilangkan `OR` lintas tabel & query `N+1` ([`simrs_recommended_indexes.sql`](scripts/simrs_recommended_indexes.sql)) |
| **Penulisan OpenLab** | **Single Batch Transaction** (`psycopg3` Pipeline Mode) | 100 order disimpan dalam 1 transaksi (1 commit + agregasi counter dokter + 1 update watermark) |
| **Kirim Ulang Instan** | PostgreSQL `LISTEN / NOTIFY` (`hl7_kirim_order`) | Respon `< 10 ms` saat tombol Kirim Ulang ditekan di Front Office; **0 query** polling `kirim_order` saat idle |
| **Zero-Query Idle** | Watermark & gate `next_retry_at` di RAM + *safety recheck* berkala | 0 transaksi ke OpenLab saat idle (kecuali refresh keamanan periodik) |
| **Jadwal Dokter SpPK** | `ValidatorRouter` dengan *in-memory TTL cache* (5 menit) | Hampir 0 query berulang ke `dokter_jaga` / `dokter_dpjp` |
| **Komunikasi HL7** | `MLLPClient` persistent + *zero-alloc* `recv_into` + cek `MSA\|AA` + `hl7_retry_queue` | Kegagalan jaringan flush prefix sukses & tahan watermark; NACK masuk retry backoff |
| **Logging** | `structlog` + rotasi file terkompresi `.gz` + silent saat idle | Log bersih (`bridge.log`, `bridge_error.log`), dilengkapi *heartbeat* berkala |

---

## Persiapan & Instalasi

### 1. Install Dependencies (`uv`)
Pastikan `Python >= 3.12` dan `uv` sudah terpasang, lalu jalankan di folder `TASKS/hl7_bridge`:

```powershell
cd D:\Docs\GitHub\openLABs\TASKS\hl7_bridge
uv sync
```

### 2. Siapkan Konfigurasi `.env`
Salin `.env.example` menjadi `.env` dan isi kredensial database serta endpoint Cobas Infinity:

```powershell
Copy-Item .env.example .env
```

Variabel penting di `.env`:
- `HL7_SIMRS_HOST`, `HL7_SIMRS_PORT` (`5432`), `HL7_SIMRS_DB` (`bridging_lis`), `HL7_SIMRS_USER`, `HL7_SIMRS_PASSWORD`, `HL7_SIMRS_SCHEMA` (`bridging_lis`), `HL7_SIMRS_CANCEL_TABLE` (`ordered_item`).
- `HL7_OPENLAB_HOST`, `HL7_OPENLAB_PORT` (`5433`), `HL7_OPENLAB_DB`, `HL7_OPENLAB_USER`, `HL7_OPENLAB_PASSWORD`.
- `HL7_INFINITY_ENABLED` (`true`), `HL7_INFINITY_HOST`, `HL7_INFINITY_ORDER_PORT` (`5601`), `HL7_INFINITY_CANCEL_PORT` (`5603`), `HL7_MLLP_REQUIRE_ACK` (`true`).
  - Set `HL7_INFINITY_ENABLED=false` (atau gunakan flag CLI `--no-infinity`) jika ingin menarik order/batal ke OpenLab PostgreSQL saja tanpa membuka koneksi TCP ke Cobas Infinity. Antrean resend (`kirim_order`) dan retry (`hl7_retry_queue`) otomatis dijeda sampai Infinity diaktifkan kembali.
- `HL7_INITIAL_WATERMARK`: titik awal penarikan saat tabel `lis.hl7_bridge_state` masih kosong.

### 3. Terapkan Migrasi PostgreSQL
Jalankan sekali untuk membuat tabel state, counter validator, retry queue, serta unique index `lis.worklist_tindakan`:

```powershell
uv run hl7-bridge init-db
```

*(File migrasi berada di `db/migrations/0012_hl7_bridge.sql`.)*

---

## Penggunaan CLI

Seluruh operasional dan *troubleshooting* dijalankan melalui satu CLI `hl7-bridge`:

- **Menjalankan daemon penuh (Order Baru + Resend `kirim_order` + Batal):**
  ```powershell
  uv run hl7-bridge run --mode all
  ```
- **Menjalankan tanpa koneksi Cobas Infinity (override sementara `--no-infinity` / `--infinity`):**
  ```powershell
  uv run hl7-bridge run --mode all --no-infinity
  uv run hl7-bridge send-one 012309190447 --no-infinity
  ```
- **Menjalankan 1 siklus lalu berhenti (cocok untuk uji coba awal):**
  ```powershell
  uv run hl7-bridge run --mode all --once
  ```
- **Menjalankan worker spesifik (`orders` atau `cancels`):**
  ```powershell
  uv run hl7-bridge run --mode orders
  uv run hl7-bridge run --mode cancels
  ```
- **Simulasi 1 nomor pendaftaran tanpa mengirim ke alat/DB (`--dry-run`):**
  ```powershell
  uv run hl7-bridge send-one 012309190447 --dry-run
  uv run hl7-bridge send-one 012309190447 --cancel --dry-run
  ```
- **Kirim manual 1 nomor pendaftaran (order baru atau batal):**
  ```powershell
  uv run hl7-bridge send-one 012309190447
  uv run hl7-bridge send-one 012309190447 --cancel
  ```
- **Cek status watermark, counter dokter hari ini, dan antrian retry:**
  ```powershell
  uv run hl7-bridge status
  ```
- **Lihat / aktifkan ulang antrian gagal (`DEAD` → `PENDING`):**
  ```powershell
  uv run hl7-bridge retries
  uv run hl7-bridge retries --requeue-dead
  ```

---

## Struktur File Log (`logs/`)

- `logs/bridge.log`: Log operasional `INFO` ke atas (ringkas 1 baris per order + *heartbeat* berkala, tanpa spam saat idle). Rotasi otomatis tiap 20 MB dengan kompresi `.gz`.
- `logs/bridge_error.log`: Khusus `WARNING` & `ERROR` untuk pemantauan insiden.
- `logs/hl7_wire.log`: Aktif hanya jika `HL7_LOG_HL7_PAYLOADS=true` untuk audit raw payload HL7 keluar & ACK masuk.

---

## Deployment sebagai Windows Service (NSSM)

1. Pastikan `uv sync`, `.env`, dan `uv run hl7-bridge init-db` sudah selesai dan teruji.
2. Pastikan `nssm.exe` tersedia di `PATH`.
3. Jalankan sebagai **Administrator**:
   ```cmd
   scripts\install_nssm_service.bat
   nssm start OpenLabHL7Bridge
   ```

---

## Build Portable (`.exe` Tanpa Install)

Untuk menyalin dan menjalankan `hl7-bridge` di server Windows 64-bit tanpa perlu menginstall Python, `uv`, atau dependensi apa pun:

```cmd
build_portable.bat
```

*(Gunakan `build_portable.bat onedir` bila ingin mode folder tanpa ekstraksi startup single-file.)*

Hasil build tersimpan di:
- `dist\hl7-bridge-portable\hl7-bridge.exe` beserta helper `.bat`, `.env.example`, dan `migrations\0012_hl7_bridge.sql` (juga tertanam di dalam `.exe`).
- `dist\hl7-bridge-portable.zip` siap disalin ke server.

Di server tujuan:
1. Ekstrak folder `hl7-bridge-portable` (atau cukup copy `hl7-bridge.exe` + `.env`).
2. Salin `.env.example` menjadi `.env` lalu isi koneksi PostgreSQL SIMRS (`bridging_lis`), OpenLab PostgreSQL (`lis`), dan Cobas Infinity (driver `psycopg` sudah tertanam di dalam `.exe`, tanpa ODBC/MySQL).
3. Verifikasi runtime & koneksi dengan `hl7-bridge.exe check` (atau `hl7-bridge.exe check --connect`), lalu jalankan `init_db.bat` dan `run_all.bat` (atau `install_nssm_service.bat`).

---

## Pengujian Otomatis

Seluruh unit test dan integrasi loopback TCP MLLP berjalan secara *offline* tanpa koneksi database produksi:

```powershell
uv run pytest -v
```
