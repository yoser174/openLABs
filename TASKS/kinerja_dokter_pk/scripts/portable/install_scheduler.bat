@echo off
setlocal
rem Daftarkan sinkronisasi harian pukul 00:00 ke Windows Task Scheduler (tanpa NSSM).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Jalankan skrip ini sebagai Administrator ^(Run as Administrator^).
  exit /b 1
)

set "APP_DIR=%~dp0"
if "%APP_DIR:~-1%"=="\" set "APP_DIR=%APP_DIR:~0,-1%"
set "EXE=%APP_DIR%\kinerja-dokter-pk.exe"
if not exist "%EXE%" (
  echo [ERROR] "%EXE%" tidak ditemukan.
  exit /b 1
)

set "TASK_NAME=OpenLab Kinerja Dokter PK"

schtasks /Create /TN "%TASK_NAME%" /TR "\"%EXE%\" run --drain" /SC DAILY /ST 00:00 /RU SYSTEM /RL HIGHEST /F
if errorlevel 1 (
  echo [ERROR] Gagal membuat scheduled task "%TASK_NAME%".
  exit /b 1
)

echo.
echo [OK] Scheduled task "%TASK_NAME%" terpasang: berjalan setiap hari pukul 00:00.
schtasks /Query /TN "%TASK_NAME%" /V /FO LIST | findstr /I "TaskName Status Next Last Result"
exit /b 0
