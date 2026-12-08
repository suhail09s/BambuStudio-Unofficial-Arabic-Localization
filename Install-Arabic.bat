@echo off
set "SCRIPT="
if exist "%~dp0data\Install-Arabic.ps1" if exist "%~dp0data\BambuStudio.mo" set "SCRIPT=%~dp0data\Install-Arabic.ps1"
if not defined SCRIPT if exist "%~dp0Install-Arabic.ps1" if exist "%~dp0translations\BambuStudio.mo" set "SCRIPT=%~dp0Install-Arabic.ps1"
if not defined SCRIPT goto :not_extracted
if not "%~1"=="" goto :console
start "" powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%SCRIPT%"
exit /b 0

:console
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
exit /b %ERRORLEVEL%

:not_extracted
echo.
echo [!] Please extract all files from the ZIP archive first, then run Install-Arabic.bat.
echo.
pause
exit /b 1
