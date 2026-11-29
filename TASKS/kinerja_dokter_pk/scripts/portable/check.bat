@echo off
setlocal
cd /d "%~dp0"
"%~dp0kinerja-dokter-pk.exe" check --connect %*
