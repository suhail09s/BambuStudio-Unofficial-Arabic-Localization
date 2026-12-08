@echo off
set "SCRIPT="
if exist "%~dp0data\Uninstall-Arabic.ps1" set "SCRIPT=%~dp0data\Uninstall-Arabic.ps1"
if not defined SCRIPT if exist "%~dp0Uninstall-Arabic.ps1" set "SCRIPT=%~dp0Uninstall-Arabic.ps1"
if not defined SCRIPT goto :not_extracted
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
if "%~1"=="" (
    echo.
    pause
)
exit /b %RC%

:not_extracted
echo.
echo [!] Please extract all files from the ZIP archive first, then run Uninstall-Arabic.bat.
echo.
pause
exit /b 1
