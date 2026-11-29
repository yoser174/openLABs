# OpenLABs Auto Backup (`openlab-backup`)

Backup otomatis OpenLABs dalam **satu file zip** per run:

1. `pg_dump -Fc` seluruh database `openlab` → `openlab.dump`
2. Export repository JasperReports Server (`--everything`) → `jasperserver.zip`
3. Keystore JRS (`.jrsks`, `.jrsksp`) agar backup bisa direstore di server baru
4. `manifest.json` (SHA256, ukuran, durasi, versi tool, status per bagian)
5. `RESTORE_README.txt` (petunjuk restore)

Output default: `D:\backup\openlabs\openlab_backup_YYYYMMDD_HHMMSS.zip` + sidecar `.sha256`.

---

## Instalasi

```powershell
cd TASKS\backup_job
uv sync
Copy-Item .env.example .env    # isi kredensial
uv run openlab-backup check --connect
```

Prasyarat:

| Komponen | Kebutuhan |
| :--- | :--- |
| PostgreSQL | client tools 18 (`pg_dump`), DB target hidup |
| JasperReports Server | instalasi buildomatic + Java (bundled `JRS_HOME\java` dipakai otomatis) |
| Python | ≥ 3.12 + `uv` (untuk dev) |

`check` memeriksa `pg_dump`, Java, `buildomatic`, keystore, folder output, dan sisa disk. `--connect` menambah probe `pg_dump --schema-only -t lis.test` (read-only).

---

## Konfigurasi (`.env`, prefix `BAK_`)

```ini
# Database
BAK_DB_ENABLED=true
BAK_DB_HOST=127.0.0.1
BAK_DB_PORT=5433
BAK_DB_NAME=openlab
BAK_DB_USER=postgres
BAK_DB_PASSWORD=CHANGE_ME
# BAK_PG_DUMP=D:\Program Files\PostgreSQL\18\bin\pg_dump.exe
BAK_DB_TIMEOUT_SEC=3600
BAK_DB_COMPRESSION_LEVEL=6

# JasperReports Server
BAK_JASPER_ENABLED=true
BAK_JASPER_HOME=D:\Jaspersoft\jasperreports-server-cp-8.0.0
# BAK_JAVA_PATH=D:\Jaspersoft\jasperreports-server-cp-8.0.0\java\bin\java.exe
BAK_JASPER_TIMEOUT_SEC=1800
BAK_JASPER_INCLUDE_KEYSTORE=true
# BAK_JASPER_KEYSTORE_DIR=C:\Users\<user>   # default: dibaca dari keystore.init.properties

# Output & retensi
BAK_OUTPUT_DIR=D:\backup\openlabs
BAK_RETENTION_DAYS=14
BAK_KEEP_MIN=1
BAK_MIN_FREE_GB=2

# Logging
BAK_LOG_DIR=logs
BAK_LOG_LEVEL=INFO
```

`BAK_DB_USER` sebaiknya superuser (`postgres`) agar dump mencakup seluruh schema dan role. Password hanya dibaca dari env — tidak pernah ditulis ke log atau manifest.

---

## Penggunaan

```powershell
uv run openlab-backup check --connect     # verifikasi runtime + koneksi DB
uv run openlab-backup run                 # backup penuh -> satu bundle zip
uv run openlab-backup run --db-only       # hanya dump database
uv run openlab-backup run --jasper-only   # hanya export Jasper
uv run openlab-backup run --dry-run       # tampilkan perintah & target tanpa menulis
uv run openlab-backup list                # daftar bundle + status
uv run openlab-backup verify <bundle.zip> # cek integritas zip & sha256
uv run openlab-backup cleanup             # terapkan retensi sekarang
```

Exit code: `0` sukses penuh, `1` gagal/partial, `2` argumen salah.

### Perilaku saat gagal

- Satu bagian gagal → bundle tetap dibuat dengan akhiran `_PARTIAL`, manifest `status: partial`, exit `1`.
- Dua-duanya gagal → tidak ada bundle, exit `1`.
- File staging (`<OUTPUT>\.staging_*`) selalu dihapus, termasuk saat error.
- Retensi hanya berjalan setelah bundle berhasil dibuat dan selalu menyisakan `BAK_KEEP_MIN` bundle terbaru.

---

## Jadwal harian 01:00

Jalankan sebagai Administrator:

```bat
TASKS\backup_job\scripts\install_scheduler.bat
```

Task `OpenLab Auto Backup` berjalan `SYSTEM`, setiap hari **01:00**, memanggil `scripts\backup_task.bat` → `.venv\Scripts\openlab-backup.exe run`. Export Jasper tidak bergantung profil user karena keystore dibaca dari `buildomatic\build_conf\default\keystore.init.properties`.

Log: `TASKS\backup_job\logs\openlab_backup.log` (rotasi gzip) dan `openlab_backup_error.log`.

---

## Restore

### Database

```bat
set PGPASSWORD=<password postgres target>
set LISAPP_PWD=<password lis_app>
db\tools\restore_openlab.bat <host> <port> <hasil-ekstrak>\openlab.dump English_Indonesia.1252
```

`REPLACE=1` akan **DROP** database `openlab` yang ada — destruktif.

### JasperReports Server

1. Salin `jasper-keystore\.jrsks` dan `.jrsksp` ke folder keystore server (lihat `ks`/`ksp` di `buildomatic\build_conf\default\keystore.init.properties`).
2. Import:

```bat
cd <JRS_HOME>\buildomatic
java -cp "conf_source/ieCe;build_conf/default;conf_source/ieCe/lib/*;." -Xms128m -Xmx512m ^
  com.jaspersoft.jasperserver.export.ImportCommand import ^
  --input-zip <hasil-ekstrak>\jasperserver.zip --update --skip-user-update --broken-dependencies include
```

Tanpa keystore yang sama, resource terenkripsi (mis. password datasource) tidak bisa dibuka.

---

## Keamanan

- Bundle berisi dump database **dan keystore JRS** (padanan kunci enkripsi). Perlakukan folder `D:\backup\openlabs` seperti data produksi: batasi ACL, jangan unggah ke cloud publik.
- Jangan commit `.env` atau file backup ke Git.
- `BAK_JASPER_INCLUDE_KEYSTORE=false` mengecilkan risiko kebocoran kunci, tetapi backup Jasper menjadi tidak self-contained.

---

## Test

```powershell
cd TASKS\backup_job
uv run pytest -q
```

Test tidak memerlukan database/Jasper: `pg_dump`/Java di-mock.

## Build portable

```bat
TASKS\backup_job\build_portable.bat
```

Menghasilkan `dist\openlab-backup-portable.zip` berisi `openlab-backup.exe`, `.env.example`, dan skrip scheduler. `pg_dump`, Java, dan instalasi JRS tetap berasal dari mesin target (tidak dibundel).

## Troubleshooting

| Gejala | Penyebab / solusi |
| :--- | :--- |
| `pg_dump tidak ditemukan` | Set `BAK_PG_DUMP` atau tambahkan `PostgreSQL\18\bin` ke PATH |
| `password authentication failed` | Isi `BAK_DB_PASSWORD` di `.env`; user harus bisa dump seluruh DB |
| `keystore: FAIL` pada `check` | Set `BAK_JASPER_KEYSTORE_DIR` atau pastikan `.jrsks`/`.jrsksp` ada |
| Export Jasper gagal `index.xml tidak ada` | `BAK_JASPER_HOME` salah / repository kosong; cek log export di `logs\` |
| Bundle `_PARTIAL` | Cek baris `FAIL` pada output run dan `openlab_backup_error.log` |
| `verify` gagal sha256 | Bundle berubah/korup; gunakan backup lain |