@echo off
setlocal
rem ============================================================
rem OpenLABs Win64 Release build - self-contained
rem ============================================================

set BDS=C:\Program Files (x86)\Embarcadero\Studio\20.0
set fmsoft=C:\Program Files (x86)\FMSoft\Framework

cd /d "%~dp0"

if not exist "%BDS%\bin\rsvars.bat" echo [ERROR] rsvars.bat tidak ditemukan: "%BDS%\bin"
if not exist "%BDS%\bin\rsvars.bat" exit /b 1

call "%BDS%\bin\rsvars.bat"

set PLATFORM=Win64
if /I "%~1"=="Win32" set PLATFORM=Win32

msbuild OpenLab.dproj /t:Build /p:Config=Release /p:Platform=%PLATFORM%
if errorlevel 1 goto :failed

if exist files\img (
  if not exist %PLATFORM%\Release\files\img mkdir %PLATFORM%\Release\files\img
  xcopy /Y /Q files\img\*.* %PLATFORM%\Release\files\img\ >nul
)

echo [OK] build %PLATFORM% Release selesai
endlocal
exit /b 0

:failed
echo [ERROR] build gagal
exit /b 1
