OpenLab Infinity Results Bridge (Portable Edition - Windows x64)
================================================================

Paket ini bersifat portable dan sudah menyertakan Python 3.12 runtime, driver
PostgreSQL bawaan (psycopg binary + libpq/OpenSSL), pyodbc untuk koneksi
READ-ONLY ke Roche Cobas Infinity, serta file migrasi 0014_infinity_results.sql
di dalam infinity-results.exe.

Prasyarat di Server Target:
- Driver ODBC InterSystems Cache/IRIS (atau DSN Windows "infinity") harus
  terpasang untuk koneksi read-only ke Cobas Infinity.

Langkah Deployment di Server:
1. Copy seluruh folder ini ke server Windows 64-bit, misalnya D:\Services\infinity_results\.
2. Salin .env.example menjadi .env lalu sesuaikan kredensial Cobas Infinity
   (DSN atau INF_INFINITY_HOST/PORT/DATABASE/USER/PASSWORD) dan OpenLab PostgreSQL.
3. Uji runtime dan koneksi kedua database:
     check.bat
     infinity-results.exe check --connect
4. Jalankan migrasi skema PostgreSQL OpenLab (cukup sekali):
     init_db.bat
5. Opsional: cek index & query plan Cobas Infinity (read-only) untuk memastikan Index Seek aktif:
     inspect_indexes.bat
     explain.bat
6. Uji 1 siklus terlebih dahulu:
     infinity-results.exe run --once
7. Jalankan terus-menerus:
   - Langsung di terminal: run.bat
   - Atau sebagai Windows Service (jalankan Command Prompt as Administrator):
     install_nssm_service.bat
     nssm start OpenLabInfinityResults
