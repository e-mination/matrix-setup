@echo off
setlocal
cd /d "%~dp0"
echo Applying Matrix look for UEStudio...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\_files\Apply-Matrix.ps1" -Only UEStudio %*
echo.
pause
