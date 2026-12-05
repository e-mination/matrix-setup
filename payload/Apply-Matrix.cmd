@echo off
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_files\Apply-Matrix.ps1" -Menu %*
echo.
pause
