@echo off
setlocal
rem Skrip helper untuk mendaftarkan hl7-bridge sebagai Windows Service menggunakan NSSM.
rem Pastikan nssm.exe sudah terpasang di PATH atau ganti variabel NSSM di bawah ini.

set "SERVICE_NAME=OpenLabHL7Bridge"
set "BRIDGE_DIR=%~dp0.."
for %%I in ("%BRIDGE_DIR%") do set "BRIDGE_DIR=%%~fI"
set "PYTHON_EXE=%BRIDGE_DIR%\.venv\Scripts\hl7-bridge.exe"
set "NSSM=nssm.exe"

if not exist "%PYTHON_EXE%" (
  echo ERROR: "%PYTHON_EXE%" tidak ditemukan. Jalankan "uv sync" terlebih dahulu di "%BRIDGE_DIR%".
  exit /b 1
)

where "%NSSM%" >nul 2>nul
if errorlevel 1 (
  echo ERROR: nssm.exe tidak ditemukan di PATH. Download dari https://nssm.cc lalu pasang di PATH.
  exit /b 1
)

"%NSSM%" install "%SERVICE_NAME%" "%PYTHON_EXE%" "run --mode all"
"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%BRIDGE_DIR%"
"%NSSM%" set "%SERVICE_NAME%" DisplayName "OpenLab HL7 Order & Cancel Bridge"
"%NSSM%" set "%SERVICE_NAME%" Description "Middleware bridging order lab SIMRS ke Roche Cobas Infinity dan OpenLab PostgreSQL"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%BRIDGE_DIR%\logs\service_stdout.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%BRIDGE_DIR%\logs\service_stderr.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760

echo Service "%SERVICE_NAME%" berhasil dipasang.
echo Jalankan dengan: nssm start %SERVICE_NAME%
