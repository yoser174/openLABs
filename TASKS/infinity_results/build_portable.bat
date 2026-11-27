@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk infinity-results
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single infinity-results.exe)
rem   build_portable.bat onefile  -> single infinity-results.exe
rem   build_portable.bat onedir   -> folder infinity-results.exe + _internal\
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

set "MIGRATION_SQL=%~dp0..\..\db\migrations\0014_infinity_results.sql"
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
if exist "dist\infinity-results-portable" rmdir /s /q "dist\infinity-results-portable"
if exist "dist\infinity-results-portable.zip" del /f /q "dist\infinity-results-portable.zip"

echo [3/4] Membundle infinity-results.exe ^(mode=%MODE%^)...
set "INF_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw infinity_results.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\infinity-results-portable\ dan .zip...
mkdir "dist\infinity-results-portable"
mkdir "dist\infinity-results-portable\migrations"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\infinity-results.exe" (
    echo [ERROR] Output dist\_raw\infinity-results.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\infinity-results.exe" "dist\infinity-results-portable\infinity-results.exe" >nul
) else (
  if not exist "dist\_raw\infinity-results\infinity-results.exe" (
    echo [ERROR] Output dist\_raw\infinity-results\infinity-results.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\infinity-results\*" "dist\infinity-results-portable\" >nul
)

copy /Y ".env.example" "dist\infinity-results-portable\.env.example" >nul
copy /Y "%MIGRATION_SQL%" "dist\infinity-results-portable\migrations\0014_infinity_results.sql" >nul
copy /Y "scripts\portable\*" "dist\infinity-results-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\infinity-results-portable\*' -DestinationPath 'dist\infinity-results-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\infinity-results-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\infinity-results-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\infinity-results-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0
