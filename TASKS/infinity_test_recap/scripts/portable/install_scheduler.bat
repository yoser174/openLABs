@echo off
setlocal
rem Daftarkan rekap harian 00:05 ke Windows Task Scheduler (paket portable).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo ERROR: jalankan skrip ini sebagai Administrator.
  exit /b 1
)

set "EXE=%~dp0infinity-test-recap.exe"
if not exist "%EXE%" (
  echo ERROR: "%EXE%" tidak ditemukan.
  exit /b 1
)

set "TASK_NAME=OpenLab Infinity Test Recap"

schtasks /Create /TN "%TASK_NAME%" /TR "\"%EXE%\" recap --period auto" /SC DAILY /ST 00:05 /RU SYSTEM /RL HIGHEST /F
if errorlevel 1 (
  echo ERROR: gagal membuat scheduled task.
  exit /b 1
)

echo.
echo [OK] Scheduled task "%TASK_NAME%" terpasang: setiap hari 00:05.
schtasks /Query /TN "%TASK_NAME%" /V /FO LIST | findstr /I "TaskName Status Next Last Result"
exit /b 0
