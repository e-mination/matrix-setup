@echo off
setlocal
cd /d "%~dp0"
echo Undoing Matrix look for Cmd...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\_files\Undo-Matrix.ps1" -Only Cmd %*
echo.
pause
