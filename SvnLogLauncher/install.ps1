<#
.SYNOPSIS
  Registers the svnlog: URL protocol for the current Windows user (HKCU, no admin rights needed).
  Re-run after moving this folder. Undo with uninstall.ps1.
#>
$ErrorActionPreference = 'Stop'

$script  = Join-Path $PSScriptRoot 'svnlog.ps1'
$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
$ps      = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# conhost --headless runs the console program without flashing a window.
$cmd = '"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" "%1"' -f $conhost, $ps, $script

$root = 'HKCU:\Software\Classes\svnlog'
New-Item -Path $root -Force | Out-Null
Set-Item -Path $root -Value 'URL:SVN log launcher'
New-ItemProperty -Path $root -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path "$root\shell\open\command" -Force | Out-Null
Set-Item -Path "$root\shell\open\command" -Value $cmd

Write-Host "Registered svnlog: -> $script"
Write-Host $cmd
