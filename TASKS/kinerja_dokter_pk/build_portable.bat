@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk kinerja-dokter-pk
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single exe)
rem   build_portable.bat onefile  -> single kinerja-dokter-pk.exe
rem   build_portable.bat onedir   -> folder kinerja-dokter-pk.exe + _internal\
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

set "MIGRATION_SQL=%~dp0..\..\db\migrations\0030_kinerja_dokter_pk_sync.sql"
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
if exist "dist\kinerja-dokter-pk-portable" rmdir /s /q "dist\kinerja-dokter-pk-portable"
if exist "dist\kinerja-dokter-pk-portable.zip" del /f /q "dist\kinerja-dokter-pk-portable.zip"

echo [3/4] Membundle kinerja-dokter-pk.exe ^(mode=%MODE%^)...
set "KDP_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw kinerja_dokter_pk.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\kinerja-dokter-pk-portable\ dan .zip...
mkdir "dist\kinerja-dokter-pk-portable"
mkdir "dist\kinerja-dokter-pk-portable\migrations"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\kinerja-dokter-pk.exe" (
    echo [ERROR] Output dist\_raw\kinerja-dokter-pk.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\kinerja-dokter-pk.exe" "dist\kinerja-dokter-pk-portable\kinerja-dokter-pk.exe" >nul
) else (
  if not exist "dist\_raw\kinerja-dokter-pk\kinerja-dokter-pk.exe" (
    echo [ERROR] Output dist\_raw\kinerja-dokter-pk\kinerja-dokter-pk.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\kinerja-dokter-pk\*" "dist\kinerja-dokter-pk-portable\" >nul
)

copy /Y ".env.example" "dist\kinerja-dokter-pk-portable\.env.example" >nul
copy /Y "%MIGRATION_SQL%" "dist\kinerja-dokter-pk-portable\migrations\0030_kinerja_dokter_pk_sync.sql" >nul
copy /Y "scripts\portable\*" "dist\kinerja-dokter-pk-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\kinerja-dokter-pk-portable\*' -DestinationPath 'dist\kinerja-dokter-pk-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\kinerja-dokter-pk-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\kinerja-dokter-pk-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\kinerja-dokter-pk-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0
