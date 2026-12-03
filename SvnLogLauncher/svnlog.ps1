<#
.SYNOPSIS
  Handler for the svnlog: URL protocol. Opens TortoiseSVN's log dialog filtered by a Jira ticket key.

.DESCRIPTION
  Accepted link forms (the key is validated strictly, nothing else from the link reaches a command line):
    svnlog:HOR-181966?path=<url-encoded local folder>
                                       -> log window of that folder (the userscript's working copy list); it must be a
                                          folder on a local drive inside an SVN working copy, otherwise it is refused
    svnlog:HOR-181966?action=commit&path=<url-encoded local folder>&title=<url-encoded ticket title>
                                       -> commit window of that folder with the message "#HOR-181966" + new line + title
  path= is required; the Tampermonkey userscript always sends it.
  lv=<n> (also sent by the userscript) is the launcher version the script needs. When it is higher than $LauncherVersion
  below, the user is asked whether to update the launcher now (update.cmd downloads the new files from GitHub).
  The title is only ever written into a message file for TortoiseSVN, it never reaches a command line.
  -DryRun prints the TortoiseProc command line (and the commit message) instead of launching it.
  Every call is logged to %LOCALAPPDATA%\SvnLogLauncher\svnlog.log (the handler runs without a window).
#>
param(
    [Parameter(Position = 0)][string]$Uri = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# Version of this launcher. Raise it, together with NEEDS_LAUNCHER in svnlog.user.js, whenever the launcher files
# (svnlog.ps1 and friends) change in a way that colleagues must get; they are then offered the update on their next click.
$LauncherVersion = 1

function Write-Log([string]$Message) {
    try {
        $logDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
        if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir | Out-Null }
        $logFile = Join-Path $logDir 'svnlog.log'
        if ((Test-Path -LiteralPath $logFile) -and ((Get-Item -LiteralPath $logFile).Length -gt 200KB)) {
            Move-Item -LiteralPath $logFile -Destination ($logFile + '.old') -Force
        }
        Add-Content -LiteralPath $logFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $Message)
    } catch { }
}

function Show-Error([string]$Message) {
    if ($DryRun) { Write-Host "ERROR: $Message"; return }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show($Message, 'svnlog', 'OK', 'Error')
}

# Asks whether to update the launcher now. Returns $true when the update was started (the caller then stops,
# the user clicks the button in Jira again when the update window has finished). "No" is remembered for a day
# (per needed version), so the question does not come back on every click.
function Request-LauncherUpdate([int]$Needed) {
    $dir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
    $declined = Join-Path $dir 'update-declined.txt'
    $updateCmd = Join-Path $PSScriptRoot 'update.cmd'

    if ($DryRun) {
        Write-Host "Launcher update would be offered: the script needs v$Needed, this is v$LauncherVersion ($updateCmd)"
        return $false
    }

    if (Test-Path -LiteralPath $declined) {
        $parts = (Get-Content -LiteralPath $declined -Raw).Trim().Split('|')
        $until = [long]0
        if ($parts.Count -eq 2 -and $parts[0] -eq [string]$Needed -and [long]::TryParse($parts[1], [ref]$until) -and $until -gt [datetime]::UtcNow.Ticks) {
            return $false
        }
    }

    Add-Type -AssemblyName System.Windows.Forms
    $text = "The Jira script needs launcher version $Needed, but this PC has version $LauncherVersion.`n`n" +
            "Update now? A window opens and downloads the new files from GitHub; click the button in Jira again when it has finished.`n`n" +
            "No: carry on with the current launcher (you are asked again tomorrow)."
    $answer = [System.Windows.Forms.MessageBox]::Show($text, 'svnlog', 'YesNo', 'Question')
    if ($answer -eq 'Yes') {
        if (Test-Path -LiteralPath $updateCmd) {
            Start-Process -FilePath $updateCmd
            return $true
        }
        [void][System.Windows.Forms.MessageBox]::Show("update.cmd was not found next to the launcher ($PSScriptRoot). Download the new files from GitHub and run setup.cmd again.", 'svnlog', 'OK', 'Warning')
        return $false
    }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    [IO.File]::WriteAllText($declined, ('{0}|{1}' -f $Needed, (Get-Date).AddDays(1).ToUniversalTime().Ticks))
    return $false
}

try {
    Write-Log "Invoked: $Uri"

    $m = [regex]::Match($Uri.Trim(), '^svnlog:(?://)?(?<key>[A-Za-z][A-Za-z0-9]{1,9}-[0-9]{1,9})/?(?:\?(?<query>\S*))?$')
    if (-not $m.Success) { throw "Not a valid svnlog link: $Uri" }
    $key = $m.Groups['key'].Value.ToUpperInvariant()

    $params = @{}
    if ($m.Groups['query'].Success) {
        foreach ($pair in $m.Groups['query'].Value.Split('&')) {
            $kv = $pair.Split('=', 2)
            if ($kv.Count -eq 2) { $params[$kv[0]] = [Uri]::UnescapeDataString($kv[1]) }
        }
    }

    $action = 'log'
    if ($params.ContainsKey('action')) { $action = $params['action'].ToLowerInvariant() }
    if ($action -ne 'log' -and $action -ne 'commit') { throw "Unknown action '$action' (use log or commit)" }

    # The userscript says which launcher version it needs (lv=); offer the update when this launcher is older.
    $needed = 0
    if ($params.ContainsKey('lv') -and [int]::TryParse($params['lv'], [ref]$needed) -and $needed -gt $LauncherVersion) {
        if (Request-LauncherUpdate $needed) { Write-Log "Launcher update started (needed v$needed, this is v$LauncherVersion)"; exit 0 }
    }

    # The folder chosen in the userscript. Only a folder on a local drive that lies inside an SVN working copy is accepted
    # (no UNC paths, no quotes or wildcards), so a link cannot point TortoiseSVN at arbitrary places.
    if (-not $params.ContainsKey('path')) { throw 'The link names no working copy (path=). Use the buttons of the Tampermonkey userscript and keep at least one entry in its WORKING_COPIES list.' }
    $wcPath = $params['path'].Trim().TrimEnd('\')
    if ($wcPath -notmatch '^[A-Za-z]:\\[^"<>|*?\x00-\x1f]+$') { throw "Not a local folder path: $wcPath" }
    if (-not (Test-Path -LiteralPath $wcPath -PathType Container)) { throw "Working copy not found: $wcPath" }
    $probe = $wcPath
    $isWorkingCopy = $false
    while ($probe -and -not $isWorkingCopy) {
        $isWorkingCopy = Test-Path -LiteralPath (Join-Path $probe '.svn') -PathType Container
        $probe = Split-Path -Parent $probe
    }
    if (-not $isWorkingCopy) { throw "Not an SVN working copy: $wcPath" }

    $tp = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\TortoiseSVN' -Name ProcPath -ErrorAction SilentlyContinue).ProcPath
    if (-not $tp) { $tp = Join-Path $env:ProgramFiles 'TortoiseSVN\bin\TortoiseProc.exe' }
    if (-not (Test-Path -LiteralPath $tp)) { throw "TortoiseProc.exe not found: $tp" }

    $commitText = $null
    if ($action -eq 'commit') {
        # Commit window with the message "#KEY" + new line + ticket title, handed over as a UTF-8 (with BOM) file
        # so that Latvian letters survive. Message files older than a day are removed.
        $title = ''
        if ($params.ContainsKey('title')) { $title = ($params['title'] -replace '[\x00-\x1f]+', ' ').Trim() }
        $commitText = '#' + $key
        if ($title) { $commitText += "`r`n" + $title }

        $msgDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
        $msgFile = Join-Path $msgDir ('commitmsg-{0}-{1}.txt' -f $key, (Get-Date -Format 'yyyyMMddHHmmssfff'))
        $tpArgs = '/command:commit /path:"{0}" /logmsgfile:"{1}"' -f $wcPath, $msgFile
        if (-not $DryRun) {
            if (-not (Test-Path -LiteralPath $msgDir)) { New-Item -ItemType Directory -Path $msgDir | Out-Null }
            Get-ChildItem -LiteralPath $msgDir -Filter 'commitmsg-*.txt' |
                Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
                Remove-Item -Force -ErrorAction SilentlyContinue
            [IO.File]::WriteAllText($msgFile, $commitText, [Text.UTF8Encoding]::new($true))
        }
    } else {
        # Message filter, regex with word boundaries so HOR-18196 does not also match HOR-181960..9.
        # The log window's filter box then shows the regex (\bHOR-181966\b), not just the key.
        # For a plain-text filter use '/findtext' with $key as the filter instead (prefix matches then).
        $filter = '\b' + $key + '\b'
        $tpArgs = '/command:log /path:"{0}" /findstring:"{1}" /findregex /findtype:1' -f $wcPath, $filter
    }

    Write-Log "Launch: $tp $tpArgs"
    if ($DryRun) {
        Write-Host "$tp $tpArgs"
        if ($commitText) { Write-Host '--- commit message ---'; Write-Host $commitText }
    } else {
        Start-Process -FilePath $tp -ArgumentList $tpArgs
    }
} catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Show-Error $_.Exception.Message
    exit 1
}
