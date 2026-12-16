@echo off
setlocal
title Libreria Digital - Diagnostico de solo lectura
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0DiagnosticoWeb.ps1"
pause
