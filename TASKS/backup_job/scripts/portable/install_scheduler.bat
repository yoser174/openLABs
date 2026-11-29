@echo off
setlocal
rem Daftarkan backup harian 01:00 ke Windows Task Scheduler (paket portable).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo ERROR: jalankan skrip ini sebagai Administrator.
  exit /b 1
)

set "EXE=%~dp0openlab-backup.exe"
if not exist "%EXE%" (
  echo ERROR: "%EXE%" tidak ditemukan.
  exit /b 1
)

set "TASK_NAME=OpenLab Auto Backup"

schtasks /Create /TN "%TASK_NAME%" /TR "\"%EXE%\" run" /SC DAILY /ST 01:00 /RU SYSTEM /RL HIGHEST /F
if errorlevel 1 (
  echo ERROR: gagal membuat scheduled task.
  exit /b 1
)

echo.
echo [OK] Scheduled task "%TASK_NAME%" terpasang: setiap hari 01:00.
schtasks /Query /TN "%TASK_NAME%" /V /FO LIST | findstr /I "TaskName Status Next Last Result"
exit /b 0