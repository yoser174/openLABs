@echo off
setlocal
rem Entry point untuk Windows Task Scheduler (dev install).
rem CWD di-set ke folder task agar .env di folder ini yang dipakai.
cd /d "%~dp0.."

if not exist ".venv\Scripts\infinity-test-recap.exe" (
  echo ERROR: ".venv\Scripts\infinity-test-recap.exe" tidak ditemukan. Jalankan "uv sync" dulu.
  exit /b 1
)

".venv\Scripts\infinity-test-recap.exe" recap --period auto
exit /b %errorlevel%
