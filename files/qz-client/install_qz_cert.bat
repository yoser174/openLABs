@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Installer Sertifikat QZ Tray Client untuk OpenLABs
rem Klik kanan file ini -> "Run as administrator"
rem ============================================================================

net session >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Hak akses Administrator diperlukan untuk menyalin sertifikat ke Program Files.
  echo         Jalankan file ini dengan klik kanan ^-^> "Run as administrator".
  pause
  exit /b 1
)

set "CERT_SRC=%~dp0override.crt"
if not exist "%CERT_SRC%" (
  echo [ERROR] File override.crt tidak ditemukan di folder: "%~dp0"
  pause
  exit /b 1
)

set "QZ_DIR=%~1"
if "%QZ_DIR%"=="" (
  if exist "%ProgramFiles%\QZ Tray\qz-tray.jar" (
    set "QZ_DIR=%ProgramFiles%\QZ Tray"
  ) else if exist "%ProgramFiles%\QZ Tray\qz-tray.exe" (
    set "QZ_DIR=%ProgramFiles%\QZ Tray"
  ) else if exist "%ProgramFiles(x86)%\QZ Tray\qz-tray.jar" (
    set "QZ_DIR=%ProgramFiles(x86)%\QZ Tray"
  ) else if exist "%ProgramFiles(x86)%\QZ Tray\qz-tray.exe" (
    set "QZ_DIR=%ProgramFiles(x86)%\QZ Tray"
  )
)

if "%QZ_DIR%"=="" (
  echo [ERROR] Folder instalasi QZ Tray tidak ditemukan.
  echo         Install QZ Tray terlebih dahulu, atau jalankan:
  echo         install_qz_cert.bat "C:\Path\Ke\QZ Tray"
  pause
  exit /b 1
)

echo [1/4] Menghentikan QZ Tray sementara...
taskkill /F /IM qz-tray.exe >nul 2>&1
timeout /t 2 /nobreak >nul

echo [2/4] Menyalin override.crt ke "%QZ_DIR%\override.crt"...
copy /Y "%CERT_SRC%" "%QZ_DIR%\override.crt" >nul
if errorlevel 1 (
  echo [ERROR] Gagal menyalin override.crt ke "%QZ_DIR%".
  pause
  exit /b 1
)

echo [3/4] Memperbarui "%QZ_DIR%\qz-tray.properties"...
set "PROP_FILE=%QZ_DIR%\qz-tray.properties"
set "OVERRIDE_TARGET=%QZ_DIR%\override.crt"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$propPath = $env:PROP_FILE; " ^
  "$certPath = ($env:OVERRIDE_TARGET -replace '\\', '/'); " ^
  "$lines = @(); " ^
  "if (Test-Path $propPath) { $lines = Get-Content -Path $propPath -Encoding UTF8 }; " ^
  "$updated = $false; " ^
  "$out = foreach ($line in $lines) { " ^
  "  if ($line -match '^\s*authcert\.override\s*=') { $updated = $true; 'authcert.override=' + $certPath } else { $line } " ^
  "}; " ^
  "if (-not $updated) { $out += ('authcert.override=' + $certPath) }; " ^
  "[System.IO.File]::WriteAllLines($propPath, [string[]]$out, (New-Object System.Text.UTF8Encoding($false)))"
if errorlevel 1 (
  echo [ERROR] Gagal memperbarui "%PROP_FILE%".
  pause
  exit /b 1
)

echo [4/4] Menjalankan ulang QZ Tray...
if exist "%QZ_DIR%\qz-tray.exe" (
  start "" "%QZ_DIR%\qz-tray.exe"
)

echo.
echo [OK] Sertifikat QZ Tray berhasil dipasang di: "%QZ_DIR%\override.crt"
echo      Subject : *.simpleflow.id (Flow Expert / OpenLABs)
echo      Catatan : Saat pertama kali print dari OpenLABs, centang "Remember this decision" lalu klik "Allow".
echo.
pause
exit /b 0
