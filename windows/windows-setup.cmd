@echo off
setlocal
rem Double-click opens the menu. Explicit options bypass it.
rem Options can be added, for example:  windows-setup.cmd -check
if not "%~1"=="" goto options
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows-setup.ps1" -menu
set "setupResult=%errorlevel%"
pause
exit /b %setupResult%
:options
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows-setup.ps1" %*
set "setupResult=%errorlevel%"
if /i "%~1"=="-check" pause
if /i "%~1"=="-guide" pause
exit /b %setupResult%
