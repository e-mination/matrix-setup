@echo off
setlocal
cd /d "%~dp0"
echo Undoing Matrix look for NotepadPlusPlus...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\_files\Undo-Matrix.ps1" -Only NotepadPlusPlus %*
echo.
pause
