<#
.SYNOPSIS
  One-time setup of the svnlog: launcher for the current Windows user (no admin rights needed).

.DESCRIPTION
  1. Checks that TortoiseSVN is installed.
  2. Copies the launcher to %LOCALAPPDATA%\SvnLogLauncher\app (a fixed place, so the downloaded folder can be deleted afterwards).
  3. Registers the svnlog: URL protocol for your Windows user (install.ps1).
  4. Opens the userscript's install address (GitHub) in Chrome, so that Tampermonkey offers to install it. From then on
     Tampermonkey updates the script by itself, and the box in Jira shows an "Update" link when a newer version exists.

  Run it again after getting a newer version of the launcher files (svnlog.ps1 and friends; the userscript updates itself).
  Your working copies are set inside Jira with the small "wc" button next to the drop-down.

.PARAMETER NoBrowser
  Do not open the userscript's install address; the address is printed instead.
#>
[CmdletBinding()]
param(
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'

$scriptUrl = 'https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js'
$appDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher\app'

# --- 1. TortoiseSVN ----------------------------------------------------------------------------------
$tp = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\TortoiseSVN' -Name ProcPath -ErrorAction SilentlyContinue).ProcPath
if (-not $tp) { $tp = Join-Path $env:ProgramFiles 'TortoiseSVN\bin\TortoiseProc.exe' }
if (Test-Path -LiteralPath $tp) {
    Write-Host "TortoiseSVN found: $tp"
} else {
    Write-Warning "TortoiseSVN was not found ($tp). Install it first (the launcher looks it up in the registry or in Program Files)."
}

# --- 2. Copy the launcher to a fixed place -----------------------------------------------------------
New-Item -ItemType Directory -Force -Path $appDir | Out-Null
$files = 'svnlog.ps1', 'install.ps1', 'uninstall.ps1', 'svnlog.user.js', 'README.md'
if ((Resolve-Path -LiteralPath $PSScriptRoot).Path -ne (Resolve-Path -LiteralPath $appDir).Path) {
    foreach ($f in $files) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $appDir $f) -Force
    }
}
# Files from a downloaded zip carry a "from the internet" mark; remove it so nothing asks for confirmation.
Get-ChildItem -LiteralPath $appDir -File | Unblock-File
Write-Host "Launcher copied to: $appDir"

# --- 3. Register the svnlog: protocol ----------------------------------------------------------------
& (Join-Path $appDir 'install.ps1')

# --- 4. Userscript -------------------------------------------------------------------------------------
Write-Host ''
Write-Host 'Setup finished. Two things are left, both in Chrome:'
Write-Host '  1. Install the Tampermonkey extension (in its details page switch on "Allow user scripts"),'
Write-Host '     then open this address; Tampermonkey shows an install page, press Install:'
Write-Host "     $scriptUrl"
if ($NoBrowser) {
    Write-Host '     (Copy the address into Chrome.)'
} else {
    try { Start-Process -FilePath 'chrome.exe' -ArgumentList $scriptUrl } catch { Start-Process $scriptUrl }
    Write-Host '     (It is being opened now. If it opens in another browser, copy the address into Chrome.)'
}
Write-Host '     Without internet access: in Tampermonkey create a new script and paste the text of'
Write-Host "     $(Join-Path $appDir 'svnlog.user.js')"
Write-Host '  2. Open a ticket on https://vismahorizon.atlassian.net and click "SVN log".'
Write-Host '     When Chrome asks to open the app, tick "Always allow".'
Write-Host '     Your working copies: click the small "wc" button next to the drop-down to add, edit or remove them.'
