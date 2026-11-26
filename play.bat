@echo off
rem ============================================================
rem  Pinball Battle launcher (ASCII only - safe for any codepage)
rem  Real logic lives in launcher.ps1 (UTF-8, Chinese messages)
rem ============================================================
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher.ps1"
if errorlevel 1 pause
