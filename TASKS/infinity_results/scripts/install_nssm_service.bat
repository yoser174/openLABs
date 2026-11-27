@echo off
setlocal
rem Skrip helper untuk mendaftarkan infinity-results sebagai Windows Service menggunakan NSSM.
rem Pastikan nssm.exe sudah terpasang di PATH atau ganti variabel NSSM di bawah ini.

set "SERVICE_NAME=OpenLabInfinityResults"
set "APP_DIR=%~dp0.."
for %%I in ("%APP_DIR%") do set "APP_DIR=%%~fI"
set "BIN_EXE=%APP_DIR%\.venv\Scripts\infinity-results.exe"
set "NSSM=nssm.exe"

if not exist "%BIN_EXE%" (
  echo ERROR: "%BIN_EXE%" tidak ditemukan. Jalankan "uv sync" terlebih dahulu di "%APP_DIR%".
  exit /b 1
)

where "%NSSM%" >nul 2>nul
if errorlevel 1 (
  echo ERROR: nssm.exe tidak ditemukan di PATH. Download dari https://nssm.cc lalu pasang di PATH.
  exit /b 1
)

if not exist "%APP_DIR%\logs" mkdir "%APP_DIR%\logs"

"%NSSM%" install "%SERVICE_NAME%" "%BIN_EXE%" "run"
"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%APP_DIR%"
"%NSSM%" set "%SERVICE_NAME%" DisplayName "OpenLab Infinity Results Bridge"
"%NSSM%" set "%SERVICE_NAME%" Description "Sinkronisasi hasil lab READ-ONLY dari Roche Cobas Infinity ke OpenLab PostgreSQL"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%APP_DIR%\logs\service_stdout.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%APP_DIR%\logs\service_stderr.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760

echo Service "%SERVICE_NAME%" berhasil dipasang.
echo Jalankan dengan: nssm start %SERVICE_NAME%
