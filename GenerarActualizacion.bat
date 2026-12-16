@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Actualizador\Ventas.ps1" -Modo Generar %1
set "resultado=%errorlevel%"
if "%resultado%"=="0" start "" "%~dp0Actualizaciones"
echo.
pause
exit /b %resultado%

