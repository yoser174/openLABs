@echo off
setlocal
"%~dp0openlab-backup.exe" check %*
exit /b %errorlevel%