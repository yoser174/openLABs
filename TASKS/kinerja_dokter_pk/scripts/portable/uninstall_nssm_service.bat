@echo off
setlocal
rem Skrip helper untuk menghentikan dan menghapus Windows Service OpenLabKinerjaDokterPK (NSSM).
rem Jalankan dari Command Prompt "Run as Administrator".

net session >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Jalankan skrip ini sebagai Administrator ^(Run as Administrator^).
  exit /b 1
)

set "SERVICE_NAME=OpenLabKinerjaDokterPK"
set "APP_DIR=%~dp0"
if "%APP_DIR:~-1%"=="\" set "APP_DIR=%APP_DIR:~0,-1%"

set "NSSM=%APP_DIR%\nssm.exe"
if not exist "%NSSM%" (
  for %%F in (nssm.exe) do set "FOUND_NSSM=%%~$PATH:F"
  if defined FOUND_NSSM (
    set "NSSM=nssm.exe"
  ) else (
    echo [ERROR] nssm.exe tidak ditemukan di "%APP_DIR%" maupun PATH.
    exit /b 1
  )
)

"%NSSM%" stop "%SERVICE_NAME%" >nul 2>&1
"%NSSM%" remove "%SERVICE_NAME%" confirm
if errorlevel 1 (
  echo [ERROR] Gagal menghapus service "%SERVICE_NAME%".
  exit /b 1
)

echo [OK] Service "%SERVICE_NAME%" berhasil dihapus.
exit /b 0
