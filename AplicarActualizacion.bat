@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Actualizador\Ventas.ps1" -Modo Aplicar
set "resultado=%errorlevel%"
echo.
pause
exit /b %resultado%
