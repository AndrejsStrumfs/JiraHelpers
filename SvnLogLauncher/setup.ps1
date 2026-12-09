<#
.SYNOPSIS
  Setup / update of the svnlog: launcher for the current Windows user (no admin rights needed).

.DESCRIPTION
  1. Checks that TortoiseSVN is installed.
  2. Puts the launcher files into %LOCALAPPDATA%\SvnLogLauncher\app (a fixed place, so the downloaded folder can be deleted
     afterwards): copied from this folder, or with -FromGitHub (that is what update.cmd does) downloaded from the GitHub repository.
  3. Registers the svnlog: URL protocol for your Windows user (install.ps1).
  4. Without -FromGitHub: opens the userscript's install address (GitHub) in Chrome, so that Tampermonkey offers to install it.
     The userscript then updates itself through Tampermonkey; only the launcher files need update.cmd.

  Your working copies are set inside Jira with the small "..." button next to the drop-down.

.PARAMETER FromGitHub
  Update: download the newest launcher files from GitHub instead of copying them from this folder. Leaves the browser alone.
  Nothing is replaced unless every file was downloaded and each .ps1 file parses as PowerShell.

.PARAMETER NoBrowser
  Do not open the userscript's install address; the address is printed instead.
#>
[CmdletBinding()]
param(
    [switch]$FromGitHub,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'

$baseUrl = 'https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/'
$scriptUrl = $baseUrl + 'svnlog.user.js'
$appDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher\app'
$files = 'svnlog.ps1', 'install.ps1', 'uninstall.ps1', 'setup.ps1', 'setup.cmd', 'update.cmd', 'svnlog.user.js', 'README.md'

# --- 1. TortoiseSVN ----------------------------------------------------------------------------------
$tp = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\TortoiseSVN' -Name ProcPath -ErrorAction SilentlyContinue).ProcPath
if (-not $tp) { $tp = Join-Path $env:ProgramFiles 'TortoiseSVN\bin\TortoiseProc.exe' }
if (Test-Path -LiteralPath $tp) {
    Write-Host "TortoiseSVN found: $tp"
} else {
    Write-Warning "TortoiseSVN was not found ($tp). Install it first (the launcher looks it up in the registry or in Program Files)."
}

# --- 2. Put the launcher files into a fixed place ---------------------------------------------------
New-Item -ItemType Directory -Force -Path $appDir | Out-Null
if ($FromGitHub) {
    # Everything is downloaded into a temporary folder first and only copied over when all files are fine.
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('svnlog-update-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        foreach ($f in $files) {
            Write-Host "Downloading $f ..."
            $dst = Join-Path $tmp $f
            Invoke-WebRequest -Uri ($baseUrl + $f) -OutFile $dst -UseBasicParsing
            if ((Get-Item -LiteralPath $dst).Length -eq 0) { throw "Downloaded file is empty: $f" }
            if ($f -like '*.ps1') {
                $tokens = $null
                $errs = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($dst, [ref]$tokens, [ref]$errs)
                if ($errs -and $errs.Count -gt 0) { throw "Downloaded file does not parse as PowerShell ($f): $($errs[0].Message)" }
            }
            if ($f -like '*.cmd') {   # batch files want Windows line ends
                $t = [IO.File]::ReadAllText($dst)
                [IO.File]::WriteAllText($dst, ($t -replace "`r?`n", "`r`n"), [Text.UTF8Encoding]::new($false))
            }
        }
        foreach ($f in $files) {
            Copy-Item -LiteralPath (Join-Path $tmp $f) -Destination (Join-Path $appDir $f) -Force
        }
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
} elseif ((Resolve-Path -LiteralPath $PSScriptRoot).Path -ne (Resolve-Path -LiteralPath $appDir).Path) {
    foreach ($f in $files) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $appDir $f) -Force
    }
}
# Files from a downloaded zip carry a "from the internet" mark; remove it so nothing asks for confirmation.
Get-ChildItem -LiteralPath $appDir -File | Unblock-File
Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'SvnLogLauncher\update-declined.txt') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'SvnLogLauncher\update-failed.txt') -Force -ErrorAction SilentlyContinue
Write-Host "Launcher files are in: $appDir"

# --- 3. Register the svnlog: protocol ----------------------------------------------------------------
& (Join-Path $appDir 'install.ps1')

# --- 4. Done -------------------------------------------------------------------------------------------
if ($FromGitHub) {
    $v = Select-String -LiteralPath (Join-Path $appDir 'svnlog.ps1') -Pattern '^\$LauncherVersion\s*=\s*(\d+)' | Select-Object -First 1
    Write-Host ''
    if ($v) { Write-Host "Launcher updated to version $($v.Matches[0].Groups[1].Value). Click the button in Jira again." }
    else { Write-Host 'Launcher updated. Click the button in Jira again.' }
    return
}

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
Write-Host '     Your working copies: click the small "..." button next to the drop-down to add, edit or remove them.'
Write-Host ''
Write-Host 'Later launcher updates happen by themselves on the next click in Jira (or run update.cmd in the folder above).'
