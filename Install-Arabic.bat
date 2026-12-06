@echo off
chcp 65001 >nul
if not exist "%~dp0Install-Arabic.ps1" goto :not_extracted
if not exist "%~dp0BambuStudio.mo" if not exist "%~dp0translations\BambuStudio.mo" goto :not_extracted
if not "%~1"=="" goto :console
if not exist "%~dp0Install-Arabic.vbs" goto :console
wscript.exe //nologo "%~dp0Install-Arabic.vbs"
exit /b %ERRORLEVEL%

:console
powershell -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Arabic.ps1" %*
exit /b %ERRORLEVEL%

:not_extracted
echo.
echo [!] يرجى فك ضغط الملف (Extract All) أولاً ثم تشغيل Install-Arabic.bat من المجلد المستخرج.
echo [!] Please extract all files from the ZIP archive first, then run Install-Arabic.bat.
echo.
pause
exit /b 1
