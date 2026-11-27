@echo off
setlocal EnableExtensions

rem db\tools\dump_openlab.bat [host] [port] [outfile]
rem Wajib : set PGPASSWORD=<password postgres sumber>
rem Default: 127.0.0.1 5433 D:\backup\pg\openlab.dump
rem Tutup aplikasi OpenLab sebelum dump agar data konsisten.

set "SRC_HOST=%~1"
if "%SRC_HOST%"=="" set "SRC_HOST=127.0.0.1"
set "SRC_PORT=%~2"
if "%SRC_PORT%"=="" set "SRC_PORT=5433"
set "OUTFILE=%~3"
if "%OUTFILE%"=="" set "OUTFILE=D:\backup\pg\openlab.dump"

set "PGBIN="
for %%P in ("%ProgramFiles%\PostgreSQL\18\bin" "D:\Program Files\PostgreSQL\18\bin" "C:\Program Files\PostgreSQL\18\bin") do (
  if not defined PGBIN if exist "%%~P\pg_dump.exe" set "PGBIN=%%~P"
)
if defined PGBIN (
  set "PGDUMP=%PGBIN%\pg_dump.exe"
) else (
  where pg_dump >nul 2>nul || (echo ERROR: pg_dump.exe tidak ditemukan. Tambahkan folder bin PostgreSQL ke PATH. & exit /b 1)
  set "PGDUMP=pg_dump"
)

if "%PGPASSWORD%"=="" echo WARNING: PGPASSWORD kosong; pg_dump akan memakai pgpass atau meminta password.

for %%F in ("%OUTFILE%") do set "OUTDIR=%%~dpF"
if not exist "%OUTDIR%" mkdir "%OUTDIR%" || (echo ERROR: tidak bisa membuat folder %OUTDIR% & exit /b 1)

echo Sumber : %SRC_HOST%:%SRC_PORT% / openlab
echo Target : %OUTFILE%
echo.

"%PGDUMP%" -h %SRC_HOST% -p %SRC_PORT% -U postgres -Fc -d openlab -f "%OUTFILE%"
if errorlevel 1 (
  echo.
  echo ERROR: dump gagal. Cek koneksi/versi PostgreSQL dan pastikan user postgres.
  del /q "%OUTFILE%" >nul 2>nul
  exit /b 1
)

for %%F in ("%OUTFILE%") do echo Selesai: %%~zF bytes
echo.
certutil -hashfile "%OUTFILE%" SHA256
echo.
echo Copy file ke server production, lalu jalankan restore_openlab.bat di sana:
echo   set PGPASSWORD=^<password postgres target^>
echo   set LISAPP_PWD=^<password lis_app^>
echo   db\tools\restore_openlab.bat ^<host^> ^<port^> "%OUTFILE%"
exit /b 0
