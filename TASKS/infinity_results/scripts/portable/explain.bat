@echo off
setlocal
cd /d "%~dp0"
"%~dp0infinity-results.exe" explain %*
