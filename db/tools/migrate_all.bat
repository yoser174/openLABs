@echo off
setlocal
rem Migrasi penuh MySQL -> PostgreSQL untuk openLABs.
rem
rem Sebelum menjalankan, set kredensial di environment (jangan tulis di file):
rem   set MYSQL_PWD=password_mysql
rem   set PGPASSWORD=password_postgres
rem   set PGHOST=127.0.0.1
rem   set PGPORT=5432
rem   set PGUSER=postgres
rem   set PGDATABASE=openlab
rem
rem REBUILD=1 akan DROP SCHEMA lis terlebih dahulu (hapus semua objek lis di database target).
rem
rem Contoh:
rem   set REBUILD=1
rem   db\tools\migrate_all.bat

if "%MYSQL_PWD%"=="" (
  echo ERROR: set MYSQL_PWD terlebih dahulu.
  exit /b 1
)
if "%PGPASSWORD%"=="" echo       PGPASSWORD kosong; memakai PGPASSFILE/pgpass libpq.
if "%PGHOST%"=="" set "PGHOST=127.0.0.1"
if "%PGPORT%"=="" set "PGPORT=5432"
if "%PGUSER%"=="" set "PGUSER=postgres"
if "%PGDATABASE%"=="" set "PGDATABASE=openlab"

set "PSQL=%ProgramFiles%\PostgreSQL\18\bin\psql.exe"
if not exist "%PSQL%" set "PSQL=D:\Program Files\PostgreSQL\18\bin\psql.exe"
if not exist "%PSQL%" set "PSQL=C:\Program Files\PostgreSQL\18\bin\psql.exe"
if not exist "%PSQL%" set "PSQL=psql"
if not exist "%PSQL%" (
  where psql >nul 2>nul || (
    echo ERROR: psql tidak ditemukan. Tambahkan folder bin PostgreSQL ke PATH.
    exit /b 1
  )
)
set "MIG=%~dp0..\migrations"
set "TESTS=%~dp0..\tests"

echo.
echo Target: %PGUSER%@%PGHOST%:%PGPORT%/%PGDATABASE%
echo.

echo [1/8] Menyiapkan database ...
"%PSQL%" -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"%PGDATABASE%\" ENCODING 'UTF8' TEMPLATE template0" 2>nul
if errorlevel 1 echo       database sudah ada, lanjut.

if "%REBUILD%"=="1" (
  echo [REBUILD] Menghapus schema lis ...
  "%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -c "DROP SCHEMA IF EXISTS lis CASCADE" || exit /b 1
)

echo [2/8] Membuat role, schema, pgcrypto ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0001_roles.sql" || exit /b 1

echo [3/8] Membuat tabel + memuat data MySQL ...
python "%~dp0migrate_mysql_to_pg.py" --pg-db "%PGDATABASE%" || exit /b 1

echo [4/8] Membuat fungsi penomoran ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0002_penomoran.sql" || exit /b 1

echo [5/8] Membuat helper range/umur/harga ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0003_helpers.sql" || exit /b 1

echo [6/8] Menambah organisasi_id + objek kompatibilitas ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0004_penomoran_org.sql" || exit /b 1
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0010_compat_objects.sql" || exit /b 1
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0011_mysql_compat.sql" || exit /b 1

echo [7/8] Memvalidasi foreign key ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%MIG%\0005_validate_fks.sql" || exit /b 1

echo [8/8] Menjalankan tes SQL ...
"%PSQL%" -d "%PGDATABASE%" -v ON_ERROR_STOP=1 -f "%TESTS%\all.sql" || exit /b 1

echo.
echo Selesai. Cek %~dp0..\generated\report.txt untuk ringkasan migrasi.
exit /b 0
