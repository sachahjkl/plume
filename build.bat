@echo off
rem Shortcut: build.bat [debug|release] is plumetool build.
rem Every other step: build\plumetool.exe <command> (help lists them).
cd /d "%~dp0"
if not exist build mkdir build
formula build --emit obj --target windows --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools\plumetool -o build\plumetool.obj
if errorlevel 1 exit /b 1
lld-link build\plumetool.obj kernel32.lib user32.lib advapi32.lib shell32.lib ws2_32.lib bcrypt.lib ole32.lib winhttp.lib shlwapi.lib ntdll.lib /SUBSYSTEM:CONSOLE /OUT:build\plumetool.exe
if errorlevel 1 exit /b 1
del /q build\plumetool.obj
build\plumetool.exe build %*
