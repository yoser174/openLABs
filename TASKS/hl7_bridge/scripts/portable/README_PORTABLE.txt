OpenLab HL7 Bridge (Portable Edition - Windows x64)
====================================================

Paket ini bersifat portable dan sudah menyertakan Python 3.12 runtime, driver
PostgreSQL bawaan (psycopg binary + libpq/OpenSSL) untuk koneksi SIMRS maupun
OpenLab PostgreSQL, serta file migrasi 0012_hl7_bridge.sql di dalam hl7-bridge.exe
(100% bebas install Python, uv, MySQL, maupun ODBC Driver di server).

Langkah Deployment di Server:
1. Copy seluruh folder ini (atau cukup hl7-bridge.exe + .env) ke server
   Windows 64-bit, misalnya ke D:\Services\hl7_bridge\.
2. Salin .env.example menjadi .env lalu sesuaikan kredensial PostgreSQL SIMRS
   (schema bridging_lis), OpenLab PostgreSQL (schema lis), dan host/port
   Cobas Infinity.
   - Jika pembatalan SIMRS masih memakai tabel terpisah ordered_item_batal,
     ubah HL7_SIMRS_CANCEL_TABLE=ordered_item_batal di .env (default: ordered_item).
   - Jika Cobas Infinity tidak membalas MLLP ACK, set HL7_MLLP_REQUIRE_ACK=false.
   - Untuk mode OpenLab-only tanpa koneksi TCP ke Cobas Infinity (ON/OFF):
     set HL7_INFINITY_ENABLED=false di .env, atau jalankan:
       hl7-bridge.exe run --mode all --no-infinity
     (Antrean kirim_order & retry_queue otomatis dijeda sampai Infinity ON lagi.)
3. Uji runtime dan koneksi database:
     check.bat
     hl7-bridge.exe check --connect
4. Jalankan migrasi skema PostgreSQL OpenLab (cukup sekali):
     init_db.bat
   (File 0012_hl7_bridge.sql sudah tertanam di dalam hl7-bridge.exe dan juga
    disertakan di subfolder migrations\.)
5. Uji 1 siklus terlebih dahulu:
     hl7-bridge.exe run --mode all --once
6. Jalankan terus-menerus:
   - Langsung di terminal: run_all.bat
   - Atau sebagai Windows Service (jalankan Command Prompt as Administrator):
     install_nssm_service.bat
     nssm start OpenLabHL7Bridge
