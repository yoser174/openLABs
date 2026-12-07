@echo off
setlocal
cd /d "%~dp0"
rem Read-only: ukur gap glukometer bulanan Infinity vs lis.tlyn_hsl_lab
rem Contoh: verify_gap.bat --month 2026-11
"%~dp0kinerja-dokter-pk.exe" verify-gap %*
