@echo off
setlocal
cd /d "%~dp0"
"%~dp0infinity-test-recap.exe" inspect-unregistered %*
