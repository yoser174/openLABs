@echo off
setlocal
"%~dp0openlab-backup.exe" %*
exit /b %errorlevel%