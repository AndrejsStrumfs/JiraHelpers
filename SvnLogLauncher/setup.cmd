@echo off
rem Double-click to run the one-time setup (the PowerShell policy is bypassed for this script only).
rem Options need PowerShell instead, e.g.:  .\setup.ps1 -NoBrowser
rem The command and the pause are on one line on purpose: nothing is read from this file after the command has run.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %* & if "%~1"=="" pause
