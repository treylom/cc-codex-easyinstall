@echo off
cd /d "%~dp0"
echo ============================================
echo   Tofukyung Lecture - Installer
echo ============================================
echo.
echo  A Windows "User Account Control" window will
echo  pop up next. Please click [Yes] to continue.
echo  (Administrator rights are required to install.)
echo.
pause
rem Pass the script path in quotes so folder names with spaces work, e.g. a ZIP downloaded twice
set "BOOTSTRAP=%~dp0windows\bootstrap.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',([char]34 + $env:BOOTSTRAP + [char]34)"
