@echo off
rem ============================================================
rem  IPSwitcher.bat - launcher for IPSwitcher.ps1
rem  Double-click to start the IP switcher tool.
rem  IPSwitcher.ps1 asks for administrator rights (UAC) by itself.
rem  If UAC is declined, the tool opens in view-only mode.
rem
rem  - Put this file in the same folder as IPSwitcher.ps1
rem    (recommended: C:\Program Files\IPSwitcher\)
rem  - Keep this file ASCII-only with CRLF line endings.
rem ============================================================
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "SCRIPT=%~dp0IPSwitcher.ps1"

if exist "%SCRIPT%" goto run

echo [IPSwitcher] IPSwitcher.ps1 was not found next to this batch file:
echo   "%SCRIPT%"
echo Put IPSwitcher.bat and IPSwitcher.ps1 in the same folder.
echo If you opened them inside a ZIP file, extract the ZIP first.
echo.
pause
exit /b 1

:run
start "" "%PS%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%SCRIPT%"
exit /b 0
