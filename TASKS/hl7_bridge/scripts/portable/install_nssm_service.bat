@echo off
setlocal
rem Skrip helper untuk mendaftarkan hl7-bridge.exe portable sebagai Windows Service (NSSM).

set "SERVICE_NAME=OpenLabHL7Bridge"
set "APP_DIR=%~dp0"
if "%APP_DIR:~-1%"=="\" set "APP_DIR=%APP_DIR:~0,-1%"
set "BRIDGE_EXE=%APP_DIR%\hl7-bridge.exe"

if not exist "%BRIDGE_EXE%" (
  echo ERROR: "%BRIDGE_EXE%" tidak ditemukan.
  exit /b 1
)

set "NSSM=%APP_DIR%\nssm.exe"
if not exist "%NSSM%" (
  for %%F in (nssm.exe) do set "FOUND_NSSM=%%~$PATH:F"
  if defined FOUND_NSSM (
    set "NSSM=nssm.exe"
  ) else (
    echo ERROR: nssm.exe tidak ditemukan di "%APP_DIR%" maupun PATH.
    echo Letakkan nssm.exe di folder ini atau tambahkan ke PATH lalu jalankan ulang sebagai Administrator.
    exit /b 1
  )
)

if not exist "%APP_DIR%\logs" mkdir "%APP_DIR%\logs"

"%NSSM%" install "%SERVICE_NAME%" "%BRIDGE_EXE%" "run --mode all"
if errorlevel 1 exit /b 1

"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%APP_DIR%"
"%NSSM%" set "%SERVICE_NAME%" DisplayName "OpenLab HL7 Order & Cancel Bridge"
"%NSSM%" set "%SERVICE_NAME%" Description "Middleware bridging order lab SIMRS ke Roche Cobas Infinity dan OpenLab PostgreSQL"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%APP_DIR%\logs\service_stdout.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%APP_DIR%\logs\service_stderr.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760

echo Service "%SERVICE_NAME%" berhasil dipasang.
echo Jalankan dengan: "%NSSM%" start %SERVICE_NAME%
