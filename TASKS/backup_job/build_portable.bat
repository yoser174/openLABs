@echo off
setlocal EnableDelayedExpansion
rem ============================================================================
rem Build paket portable Windows x64 untuk openlab-backup
rem Pemakaian:
rem   build_portable.bat          -> mode default: onefile (single exe)
rem   build_portable.bat onefile  -> single openlab-backup.exe
rem   build_portable.bat onedir   -> folder exe + _internal\
rem Catatan: pg_dump, Java, dan instalasi JRS TIDAK dibundel.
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

echo [1/4] Sync environment ^(dev + build^)...
call uv sync --group dev --group build
if errorlevel 1 exit /b 1

echo [2/4] Membersihkan build/dist sebelumnya...
if exist "build\pyinstaller" rmdir /s /q "build\pyinstaller"
if exist "dist\_raw" rmdir /s /q "dist\_raw"
if exist "dist\openlab-backup-portable" rmdir /s /q "dist\openlab-backup-portable"
if exist "dist\openlab-backup-portable.zip" del /f /q "dist\openlab-backup-portable.zip"

echo [3/4] Membundle openlab-backup.exe ^(mode=%MODE%^)...
set "BAK_BUILD_MODE=%MODE%"
call uv run --group build pyinstaller --noconfirm --clean --workpath build\pyinstaller --distpath dist\_raw openlab_backup.spec
if errorlevel 1 (
  echo [ERROR] PyInstaller gagal.
  exit /b 1
)

echo [4/4] Menyiapkan paket dist\openlab-backup-portable\ dan .zip...
mkdir "dist\openlab-backup-portable"

if /I "%MODE%"=="onefile" (
  if not exist "dist\_raw\openlab-backup.exe" (
    echo [ERROR] Output dist\_raw\openlab-backup.exe tidak ditemukan.
    exit /b 1
  )
  copy /Y "dist\_raw\openlab-backup.exe" "dist\openlab-backup-portable\openlab-backup.exe" >nul
) else (
  if not exist "dist\_raw\openlab-backup\openlab-backup.exe" (
    echo [ERROR] Output dist\_raw\openlab-backup\openlab-backup.exe tidak ditemukan.
    exit /b 1
  )
  xcopy /E /I /Y /Q "dist\_raw\openlab-backup\*" "dist\openlab-backup-portable\" >nul
)

copy /Y ".env.example" "dist\openlab-backup-portable\.env.example" >nul
copy /Y "README.md" "dist\openlab-backup-portable\README.md" >nul
copy /Y "scripts\portable\*" "dist\openlab-backup-portable\" >nul

powershell -NoProfile -Command "Compress-Archive -Path 'dist\openlab-backup-portable\*' -DestinationPath 'dist\openlab-backup-portable.zip' -Force"
if errorlevel 1 (
  echo [ERROR] Gagal membuat dist\openlab-backup-portable.zip
  exit /b 1
)

if exist "dist\_raw" rmdir /s /q "dist\_raw"

echo.
echo [OK] Build portable selesai ^(mode=%MODE%^):
powershell -NoProfile -Command "Get-ChildItem 'dist\openlab-backup-portable' | Select-Object Name, Length | Format-Table -AutoSize; Get-Item 'dist\openlab-backup-portable.zip' | Select-Object Name, Length | Format-Table -AutoSize"
exit /b 0