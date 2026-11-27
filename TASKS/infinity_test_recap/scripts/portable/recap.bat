@echo off
setlocal
cd /d "%~dp0"
"%~dp0infinity-test-recap.exe" recap --period auto %*
exit /b %errorlevel%
