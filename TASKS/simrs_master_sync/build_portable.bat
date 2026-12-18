@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk simrs-master-sync (tanpa install Python/uv)
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single exe)
rem   build_portable.bat onefile  -> single simrs-master-sync.exe
rem   build_portable.bat onedir   -> folder exe + _internal\ (startup lebih cepat)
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

set "MIGRATION_36=%~dp0..\..\db\migrations\0036_simrs_master.sql"
set "MIGRATION_37=%~dp0..\..\db\migrations\0037_ward_unit_hierarchy.sql"
if not exist "%MIGRATION_36%" (
  echo [ERROR] File migrasi tidak ditemukan: "%MIGRATION_36%"
  exit /b 1
)
if not exist "%MIGRATION_37%" (
  echo [ERROR] File migrasi tidak ditemukan: "%MIGRATION_37%"
  exit /b 1
)

echo [1/4] Sync environment ^(dev + build^)...
call uv sync --group dev --group build
if errorlevel 1 exit /b 1

echo [2/4] Membersihkan build/dist sebelumnya...
if exist "build\pyinstaller" rmdir /s /q "build\pyinstaller"
if exist "dist\_raw" rmdir /s /q "dist\_raw"
if exist "dist\simrs-master-sync-portable" rmdir /s /q "dist\simrs-master-sync-portable"
if exist "dist\simrs-master-sync-portable.zip" del /f /q "dist\simrs-master-sync-portable.zip"

echo [3/4] Membundle simrs-master-sync.exe ^(mode=%MODE%^)...
set "MST_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw simrs_master_sync.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\simrs-master-sync-portable\ dan .zip...
mkdir "dist\simrs-master-sync-portable"
mkdir "dist\simrs-master-sync-portable\migrations"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\simrs-master-sync.exe" (
    echo [ERROR] Output dist\_raw\simrs-master-sync.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\simrs-master-sync.exe" "dist\simrs-master-sync-portable\simrs-master-sync.exe" >nul
) else (
  if not exist "dist\_raw\simrs-master-sync\simrs-master-sync.exe" (
    echo [ERROR] Output dist\_raw\simrs-master-sync\simrs-master-sync.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\simrs-master-sync\*" "dist\simrs-master-sync-portable\" >nul
)

copy /Y ".env.example" "dist\simrs-master-sync-portable\.env.example" >nul
copy /Y "%MIGRATION_36%" "dist\simrs-master-sync-portable\migrations\0036_simrs_master.sql" >nul
copy /Y "%MIGRATION_37%" "dist\simrs-master-sync-portable\migrations\0037_ward_unit_hierarchy.sql" >nul
copy /Y "scripts\portable\*" "dist\simrs-master-sync-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\simrs-master-sync-portable\*' -DestinationPath 'dist\simrs-master-sync-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\simrs-master-sync-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\simrs-master-sync-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\simrs-master-sync-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0
