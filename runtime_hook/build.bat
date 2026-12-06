@echo off
setlocal
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if errorlevel 1 exit /b 1

mkdir "%~dp0build" 2>nul
cd /d "%~dp0build"

cl /nologo /O2 /MT /EHsc /std:c++20 /DWIN32_LEAN_AND_MEAN /DNOMINMAX /LD ^
  "%~dp0src\dbgeng_proxy.cpp" ^
  "%~dp0src\bambu_hook.cpp" ^
  "%~dp0src\native_fonts.cpp" ^
  "%~dp0src\hook_discovery.cpp" ^
  "%~dp0src\arabic_shaper.cpp" ^
  "%~dp0third_party\minhook\buffer.c" ^
  "%~dp0third_party\minhook\hook.c" ^
  "%~dp0third_party\minhook\trampoline.c" ^
  "%~dp0third_party\minhook\hde\hde64.c" ^
  /Fe:"%~dp0build\dbgeng.dll" ^
  /link gdi32.lib gdiplus.lib user32.lib /DEF:"%~dp0src\dbgeng.def"

if errorlevel 1 exit /b 1
echo Built "%~dp0build\dbgeng.dll" successfully.

cl /nologo /O2 /MT /EHsc /std:c++20 /utf-8 /DWIN32_LEAN_AND_MEAN /DNOMINMAX ^
  "%~dp0tests\test_arabic_runtime.cpp" ^
  "%~dp0src\hook_discovery.cpp" ^
  "%~dp0src\arabic_shaper.cpp" ^
  /Fe:"%~dp0build\test_arabic_runtime.exe"

if errorlevel 1 exit /b 1
"%~dp0build\test_arabic_runtime.exe" || exit /b 1

cl /nologo /O2 /MT /EHsc /std:c++20 /utf-8 /DWIN32_LEAN_AND_MEAN /DNOMINMAX /LD ^
  "%~dp0tests\native_font_outside_caller.cpp" /Fe:"%~dp0build\native_font_outside_caller.dll" /link gdi32.lib
if errorlevel 1 exit /b 1
cl /nologo /O2 /MT /EHsc /std:c++20 /utf-8 /DWIN32_LEAN_AND_MEAN /DNOMINMAX ^
  "%~dp0tests\test_native_fonts.cpp" ^
  "%~dp0src\native_fonts.cpp" ^
  "%~dp0third_party\minhook\buffer.c" ^
  "%~dp0third_party\minhook\hook.c" ^
  "%~dp0third_party\minhook\trampoline.c" ^
  "%~dp0third_party\minhook\hde\hde64.c" ^
  /Fe:"%~dp0build\test_native_fonts.exe" /link gdi32.lib gdiplus.lib user32.lib
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\tests\run_native_fonts.ps1"
if errorlevel 1 exit /b 1
