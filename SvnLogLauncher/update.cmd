@echo off
rem Downloads the newest launcher files from GitHub, puts them into %LOCALAPPDATA%\SvnLogLauncher\app and registers the svnlog: protocol again.
rem The command, the pause and the exit are on one line on purpose: setup.ps1 replaces this very file while it runs, so cmd must not read anything after it.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -FromGitHub & pause & exit /b
