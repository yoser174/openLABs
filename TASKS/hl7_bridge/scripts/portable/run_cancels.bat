@echo off
setlocal
cd /d "%~dp0"
"%~dp0hl7-bridge.exe" run --mode cancels
