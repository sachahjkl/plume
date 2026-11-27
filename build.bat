@echo off
rem Shortcut: build.bat [release] is plumetool build.
rem Every other step: odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -- <command> (help lists them).
cd /d "%~dp0"
if not exist build mkdir build
odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -keep-executable -- build %*
