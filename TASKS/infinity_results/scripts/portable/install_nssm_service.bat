@echo off
setlocal
rem Skrip helper untuk mendaftarkan infinity-results.exe portable sebagai Windows Service (NSSM).

set "SERVICE_NAME=OpenLabInfinityResults"
set "APP_DIR=%~dp0"
if "%APP_DIR:~-1%"=="\" set "APP_DIR=%APP_DIR:~0,-1%"
set "BIN_EXE=%APP_DIR%\infinity-results.exe"

if not exist "%BIN_EXE%" (
  echo ERROR: "%BIN_EXE%" tidak ditemukan.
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

"%NSSM%" install "%SERVICE_NAME%" "%BIN_EXE%" "run"
if errorlevel 1 exit /b 1

"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%APP_DIR%"
"%NSSM%" set "%SERVICE_NAME%" DisplayName "OpenLab Infinity Results Bridge"
"%NSSM%" set "%SERVICE_NAME%" Description "Sinkronisasi hasil lab READ-ONLY dari Roche Cobas Infinity ke OpenLab PostgreSQL"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%APP_DIR%\logs\service_stdout.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%APP_DIR%\logs\service_stderr.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760

echo Service "%SERVICE_NAME%" berhasil dipasang.
echo Jalankan dengan: "%NSSM%" start %SERVICE_NAME%
