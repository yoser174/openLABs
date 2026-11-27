@echo off
setlocal
rem Daftarkan rekap harian 00:05 ke Windows Task Scheduler (dev install).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo ERROR: jalankan skrip ini sebagai Administrator.
  exit /b 1
)

set "APP_DIR=%~dp0.."
for %%I in ("%APP_DIR%") do set "APP_DIR=%%~fI"
set "TASK_NAME=OpenLab Infinity Test Recap"
set "TASK_BAT=%APP_DIR%\scripts\recap_task.bat"

if not exist "%TASK_BAT%" (
  echo ERROR: "%TASK_BAT%" tidak ditemukan.
  exit /b 1
)

schtasks /Create /TN "%TASK_NAME%" /TR "\"%TASK_BAT%\"" /SC DAILY /ST 00:05 /RU SYSTEM /RL HIGHEST /F
if errorlevel 1 (
  echo ERROR: gagal membuat scheduled task.
  exit /b 1
)

echo.
echo [OK] Scheduled task "%TASK_NAME%" terpasang: setiap hari 00:05.
schtasks /Query /TN "%TASK_NAME%" /V /FO LIST | findstr /I "TaskName Status Next Last Result"
exit /b 0
