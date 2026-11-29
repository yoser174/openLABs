@echo off
setlocal
rem Skrip helper untuk memasang kinerja-dokter-pk.exe sebagai Windows Service (NSSM).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Jalankan skrip ini sebagai Administrator ^(Run as Administrator^).
  exit /b 1
)

set "SERVICE_NAME=OpenLabKinerjaDokterPK"
set "APP_DIR=%~dp0"
if "%APP_DIR:~-1%"=="\" set "APP_DIR=%APP_DIR:~0,-1%"
set "BIN_EXE=%APP_DIR%\kinerja-dokter-pk.exe"

if not exist "%BIN_EXE%" (
  echo [ERROR] "%BIN_EXE%" tidak ditemukan.
  exit /b 1
)

set "NSSM=%APP_DIR%\nssm.exe"
if not exist "%NSSM%" (
  for %%F in (nssm.exe) do set "FOUND_NSSM=%%~$PATH:F"
  if defined FOUND_NSSM (
    set "NSSM=nssm.exe"
  ) else (
    echo [ERROR] nssm.exe tidak ditemukan di "%APP_DIR%" maupun PATH.
    echo Letakkan nssm.exe di folder ini atau install ke PATH, atau gunakan install_scheduler.bat.
    exit /b 1
  )
)

if not exist "%APP_DIR%\logs" mkdir "%APP_DIR%\logs"

"%NSSM%" install "%SERVICE_NAME%" "%BIN_EXE%" "run"
if errorlevel 1 exit /b 1

"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%APP_DIR%"
"%NSSM%" set "%SERVICE_NAME%" DisplayName "OpenLab Kinerja Dokter PK Sync"
"%NSSM%" set "%SERVICE_NAME%" Description "Sinkronisasi Kinerja Dokter PK (Cobas Infinity READ-ONLY + OpenLab Worklist -> lis.tlyn_hsl_lab) terjadwal setiap tengah malam"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%APP_DIR%\logs\service_stdout.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%APP_DIR%\logs\service_stderr.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760
"%NSSM%" set "%SERVICE_NAME%" AppRestartDelay 5000

echo.
echo [OK] Service "%SERVICE_NAME%" berhasil dipasang ^(Start=Auto^).
echo Secara default service berjalan terjadwal setiap tengah malam ^(KDP_SCHEDULE_TIME=00:00^).
echo Jalankan service dengan:
echo   "%NSSM%" start %SERVICE_NAME%
echo Cek status service dengan:
echo   "%NSSM%" status %SERVICE_NAME%
exit /b 0
