@echo off
cd /d "%~dp0"
rem If an install is already running in another window, say so and stop here (no second admin prompt)
rem Full path on purpose: if PATH has a powershell.cmd/.bat wrapper first, cmd would jump into it and never come back
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\precheck.ps1"
if errorlevel 3 (pause & exit /b 0)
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
