@echo off
setlocal EnableExtensions

rem db\tools\restore_openlab.bat [host] [port] [dumpfile] [locale]
rem Wajib di server target:
rem   set PGPASSWORD=<password superuser postgres>
rem   set LISAPP_PWD=<password untuk role lis_app>   (wajib bila role lis_app belum ada)
rem   set REPLACE=1   untuk DROP database openlab yang sudah ada (DESTRUKTIF)
rem Default: 127.0.0.1 5433 D:\backup\pg\openlab.dump English_Indonesia.1252

set "PG_HOST=%~1"
if "%PG_HOST%"=="" set "PG_HOST=127.0.0.1"
set "PG_PORT=%~2"
if "%PG_PORT%"=="" set "PG_PORT=5433"
set "DUMPFILE=%~3"
if "%DUMPFILE%"=="" set "DUMPFILE=D:\backup\pg\openlab.dump"
set "LOCALE=%~4"
if "%LOCALE%"=="" set "LOCALE=English_Indonesia.1252"
if defined LISAPP_PWD set "LISAPP_PWD_SQL=%LISAPP_PWD:'=''%"

set "PGBIN="
for %%P in ("%ProgramFiles%\PostgreSQL\18\bin" "D:\Program Files\PostgreSQL\18\bin" "C:\Program Files\PostgreSQL\18\bin") do (
  if not defined PGBIN if exist "%%~P\psql.exe" set "PGBIN=%%~P"
)
if defined PGBIN (
  set "PSQL=%PGBIN%\psql.exe"
  set "CREATEDB=%PGBIN%\createdb.exe"
  set "DROPDB=%PGBIN%\dropdb.exe"
  set "PGRESTORE=%PGBIN%\pg_restore.exe"
) else (
  where psql >nul 2>nul || (echo ERROR: psql.exe tidak ditemukan. Tambahkan folder bin PostgreSQL ke PATH. & exit /b 1)
  set "PSQL=psql"
  set "CREATEDB=createdb"
  set "DROPDB=dropdb"
  set "PGRESTORE=pg_restore"
)

if not exist "%DUMPFILE%" (echo ERROR: dump tidak ditemukan: %DUMPFILE% & exit /b 1)
if "%PGPASSWORD%"=="" echo WARNING: PGPASSWORD kosong; psql akan memakai pgpass atau meminta password.

set "CONN=-h %PG_HOST% -p %PG_PORT% -U postgres"

echo Target : %PG_HOST%:%PG_PORT% / openlab
echo Dump   : %DUMPFILE%
echo.

for /f "delims=" %%V in ('call "%PSQL%" %CONN% -d postgres -tAc "select current_setting($$server_version_num$$)" 2^>nul') do set "VER=%%V"
if not defined VER (
  echo ERROR: tidak bisa konek ke PostgreSQL target sebagai superuser postgres.
  exit /b 1
)
if %VER% LSS 180000 (
  echo ERROR: server target versi %VER%, minimal 18.0 ^(180000^). Upgrade PostgreSQL target dulu.
  exit /b 1
)

for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d postgres -tAc "select count(*) from pg_available_extensions where name=$$pgcrypto$$" 2^>nul') do set "HAS_PGCRYPTO=%%C"
if not "%HAS_PGCRYPTO%"=="1" (
  echo ERROR: extension pgcrypto tidak tersedia di server target.
  exit /b 1
)

for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d postgres -tAc "select count(*) from pg_database where datname=$$openlab$$" 2^>nul') do set "DB_EXISTS=%%C"
if "%DB_EXISTS%"=="1" (
  if not "%REPLACE%"=="1" (
    echo ERROR: database openlab sudah ada di target.
    echo Jalankan ulang dengan: set REPLACE=1   ^(database lama akan DIHAPUS^)
    exit /b 1
  )
  echo [1/5] Menghapus database openlab lama ...
  "%DROPDB%" %CONN% --if-exists --force openlab || exit /b 1
) else (
  echo [1/5] Database openlab belum ada, lanjut membuat.
)

echo [2/5] Menyiapkan role lis_owner / lis_app ...
for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d postgres -tAc "select count(*) from pg_roles where rolname=$$lis_owner$$" 2^>nul') do set "HAS_OWNER=%%C"
if "%HAS_OWNER%"=="0" "%PSQL%" %CONN% -d postgres -c "CREATE ROLE lis_owner NOLOGIN" || exit /b 1

for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d postgres -tAc "select count(*) from pg_roles where rolname=$$lis_app$$" 2^>nul') do set "HAS_APP=%%C"
if "%HAS_APP%"=="0" (
  if "%LISAPP_PWD%"=="" (echo ERROR: role lis_app belum ada; set LISAPP_PWD dulu. & exit /b 1)
  "%PSQL%" %CONN% -d postgres -c "CREATE ROLE lis_app LOGIN PASSWORD '%LISAPP_PWD_SQL%'" || exit /b 1
) else (
  if not "%LISAPP_PWD%"=="" "%PSQL%" %CONN% -d postgres -c "ALTER ROLE lis_app PASSWORD '%LISAPP_PWD_SQL%'" || exit /b 1
)

"%PSQL%" %CONN% -d postgres -c "ALTER ROLE lis_app SET search_path TO lis, pg_catalog" >nul || exit /b 1
"%PSQL%" %CONN% -d postgres -c "ALTER ROLE lis_app SET timezone TO 'Asia/Jakarta'" >nul || exit /b 1
"%PSQL%" %CONN% -d postgres -c "ALTER ROLE lis_owner SET timezone TO 'Asia/Jakarta'" >nul || exit /b 1

echo [3/5] Membuat database openlab (locale %LOCALE%) ...
"%CREATEDB%" %CONN% -T template0 -E UTF8 --lc-collate=%LOCALE% --lc-ctype=%LOCALE% openlab
if errorlevel 1 (
  echo.
  echo ERROR: createdb gagal. Bila penyebabnya locale %LOCALE% tidak ada,
  echo jalankan ulang dengan argumen ke-4: C
  exit /b 1
)

echo [4/5] Restore data (paralel 4) ...
"%PGRESTORE%" %CONN% -d openlab --no-tablespaces -j 4 "%DUMPFILE%"
if errorlevel 1 echo WARNING: pg_restore melaporkan error/warning di atas; cek sebelum cutover.

echo [5/5] Setting database, ANALYZE, verifikasi ...
"%PSQL%" %CONN% -d openlab -c "ALTER DATABASE openlab SET timezone TO 'Asia/Jakarta'" -c "ANALYZE" >nul || exit /b 1

for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d openlab -tAc "select count(*) from information_schema.tables where table_schema=$$lis$$" 2^>nul') do set "N_TABLES=%%C"
for /f "delims=" %%C in ('call "%PSQL%" %CONN% -d openlab -tAc "select count(*) from lis.worklist_header" 2^>nul') do set "N_WL=%%C"
echo   tabel schema lis : %N_TABLES%  (harusnya 117)
echo   worklist_header   : %N_WL%  (harusnya sekitar 347000)

if not "%LISAPP_PWD%"=="" (
  set "PGPASSWORD=%LISAPP_PWD%"
  "%PSQL%" -h %PG_HOST% -p %PG_PORT% -U lis_app -d openlab -tAc "select count(*) from lis.worklist_header" >nul 2>&1
  if errorlevel 1 (
    echo   peringatan: login lis_app gagal; cek password/GRANT.
  ) else (
    echo   login lis_app     : OK
  )
)

echo.
echo Selesai. Set [Db] di OpenLab.ini PC client:
echo   Host=%PG_HOST%  Port=%PG_PORT%  Database=openlab  User=lis_app
echo   Password=^<LISAPP_PWD^>  VendorLib=^<path libpq.dll di PC itu^>
exit /b 0
