@echo off
setlocal
rem Entry point untuk Windows Task Scheduler (dev install).
rem CWD di-set ke folder task agar .env di folder ini yang dipakai.
cd /d "%~dp0.."

if not exist ".venv\Scripts\openlab-backup.exe" (
  echo ERROR: ".venv\Scripts\openlab-backup.exe" tidak ditemukan. Jalankan "uv sync" dulu.
  exit /b 1
)

".venv\Scripts\openlab-backup.exe" run
exit /b %errorlevel%