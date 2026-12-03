@echo off
rem Double-click to run the one-time setup (the PowerShell policy is bypassed for this script only).
rem Options need PowerShell instead, e.g.:  .\setup.ps1 -WorkingCopy 'D:\Work\Source','D:\Work\upgrade'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
if "%~1"=="" pause
