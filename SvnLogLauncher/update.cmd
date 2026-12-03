@echo off
rem Downloads the newest launcher files from GitHub, puts them into %LOCALAPPDATA%\SvnLogLauncher\app and registers the svnlog: protocol again.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -FromGitHub
pause
