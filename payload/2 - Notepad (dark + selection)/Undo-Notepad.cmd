@echo off
setlocal
cd /d "%~dp0"
echo Undoing Matrix look for Notepad...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\_files\Undo-Matrix.ps1" -Only Notepad %*
echo.
pause
