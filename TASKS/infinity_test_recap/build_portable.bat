@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk infinity-test-recap
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single exe)
rem   build_portable.bat onefile  -> single infinity-test-recap.exe
rem   build_portable.bat onedir   -> folder exe + _internal\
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

set "MIGRATION_SQL=%~dp0..\..\db\migrations\0016_infinity_test_recap.sql"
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
if exist "dist\infinity-test-recap-portable" rmdir /s /q "dist\infinity-test-recap-portable"
if exist "dist\infinity-test-recap-portable.zip" del /f /q "dist\infinity-test-recap-portable.zip"

echo [3/4] Membundle infinity-test-recap.exe ^(mode=%MODE%^)...
set "RCP_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw infinity_test_recap.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\infinity-test-recap-portable\ dan .zip...
mkdir "dist\infinity-test-recap-portable"
mkdir "dist\infinity-test-recap-portable\migrations"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\infinity-test-recap.exe" (
    echo [ERROR] Output dist\_raw\infinity-test-recap.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\infinity-test-recap.exe" "dist\infinity-test-recap-portable\infinity-test-recap.exe" >nul
) else (
  if not exist "dist\_raw\infinity-test-recap\infinity-test-recap.exe" (
    echo [ERROR] Output dist\_raw\infinity-test-recap\infinity-test-recap.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\infinity-test-recap\*" "dist\infinity-test-recap-portable\" >nul
)

copy /Y ".env.example" "dist\infinity-test-recap-portable\.env.example" >nul
copy /Y "%MIGRATION_SQL%" "dist\infinity-test-recap-portable\migrations\0016_infinity_test_recap.sql" >nul
copy /Y "scripts\portable\*" "dist\infinity-test-recap-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\infinity-test-recap-portable\*' -DestinationPath 'dist\infinity-test-recap-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\infinity-test-recap-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\infinity-test-recap-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\infinity-test-recap-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0
