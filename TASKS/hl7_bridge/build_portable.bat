@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk hl7-bridge (tanpa perlu install Python/uv)
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single hl7-bridge.exe)
rem   build_portable.bat onefile  -> single hl7-bridge.exe
rem   build_portable.bat onedir   -> folder hl7-bridge.exe + _internal\ (startup lebih cepat)
rem ============================================================================

cd /d "%~dp0"

set "MODE=%~1"
if "%MODE%"=="" set "MODE=onefile"

if /I not "%MODE%"=="onefile" if /I not "%MODE%"=="onedir" (
  echo [ERROR] Mode tidak dikenal: "%MODE%". Gunakan "onefile" atau "onedir".
  exit /b 1
)

where uv >nul 2>nul
if errorlevel 1 (
  echo [ERROR] uv tidak ditemukan di PATH.
  exit /b 1
)

set "MIGRATION_SQL=%~dp0..\..\db\migrations\0012_hl7_bridge.sql"
if not exist "%MIGRATION_SQL%" (
  echo [ERROR] File migrasi tidak ditemukan: "%MIGRATION_SQL%"
  exit /b 1
)

echo [1/4] Sync environment ^(dev + build^)...
call uv sync --group dev --group build
if errorlevel 1 exit /b 1

echo [2/4] Membersihkan build/dist sebelumnya...
if exist "build\pyinstaller" rmdir /s /q "build\pyinstaller"
if exist "dist\_raw" rmdir /s /q "dist\_raw"
if exist "dist\hl7-bridge-portable" rmdir /s /q "dist\hl7-bridge-portable"
if exist "dist\hl7-bridge-portable.zip" del /f /q "dist\hl7-bridge-portable.zip"

echo [3/4] Membundle hl7-bridge.exe ^(mode=%MODE%^)...
set "HL7_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw hl7_bridge.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\hl7-bridge-portable\ dan .zip...
mkdir "dist\hl7-bridge-portable"
mkdir "dist\hl7-bridge-portable\migrations"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\hl7-bridge.exe" (
    echo [ERROR] Output dist\_raw\hl7-bridge.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\hl7-bridge.exe" "dist\hl7-bridge-portable\hl7-bridge.exe" >nul
) else (
  if not exist "dist\_raw\hl7-bridge\hl7-bridge.exe" (
    echo [ERROR] Output dist\_raw\hl7-bridge\hl7-bridge.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\hl7-bridge\*" "dist\hl7-bridge-portable\" >nul
)

copy /Y ".env.example" "dist\hl7-bridge-portable\.env.example" >nul
copy /Y "scripts\simrs_recommended_indexes.sql" "dist\hl7-bridge-portable\simrs_recommended_indexes.sql" >nul
copy /Y "scripts\simrs_readonly_schema_audit.sql" "dist\hl7-bridge-portable\simrs_readonly_schema_audit.sql" >nul
copy /Y "%MIGRATION_SQL%" "dist\hl7-bridge-portable\migrations\0012_hl7_bridge.sql" >nul
copy /Y "scripts\portable\*" "dist\hl7-bridge-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\hl7-bridge-portable\*' -DestinationPath 'dist\hl7-bridge-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\hl7-bridge-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\hl7-bridge-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\hl7-bridge-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0
