<#
.SYNOPSIS
  Handler for the svnlog: URL protocol. Opens TortoiseSVN's log dialog filtered by a Jira ticket key.

.DESCRIPTION
  Accepted link forms (the key is validated strictly, nothing else from the link reaches a command line):
    svnlog:HOR-181966?path=<url-encoded local folder>
                                       -> log window of that folder, fetching $LogLimit messages at once (the userscript's working copy list); it must be a
                                          folder on a local drive inside an SVN working copy, otherwise it is refused
    svnlog:HOR-181966?action=commit&path=<url-encoded local folder>&title=<url-encoded ticket title>
                                       -> commit window of that folder with the message "#HOR-181966" + new line + title; changed
                                          build output and Delphi-rewritten files (.dproj, _Build .res/.bpl/.dll/.groupproj,
                                          FTG20DB.ini) are first put into the ignore-on-commit changelist, so they are listed unchecked
    svnlog:HOR-181966?action=merge&from=685&wcs=<url-encoded 685=C:\wc\Source_685|690=...|trunk=C:\wc\Source|upgrade=C:\wc\upgrade>&title=..&status=..&fix=..
                                       -> a console window that merges the ticket's trunk commits into every working copy whose
                                          version is 685 or higher (version = the release number, "trunk" marks a trunk working
                                          copy, several are allowed; "upgrade" marks the upgrade scripts working copy, whose
                                          VerNNN folders get the ticket's upgrade steps as new Solis-NNN folders, copied
                                          not merged, one release back), asks for a
                                          confirmation first and never commits (see Invoke-MergeJob below)
  path= is required for log and commit; the Tampermonkey userscript always sends it.
  lv=<n> (also sent by the userscript) is the launcher version the script needs. When it is higher than $LauncherVersion
  below, an installed launcher (running from %LOCALAPPDATA%\SvnLogLauncher\app) updates itself without asking: it runs
  setup.ps1 -FromGitHub hidden and then starts the new svnlog.ps1 with the same link. Any other copy (a development folder)
  asks first and starts update.cmd. A failed silent update is logged, the click is handled by the current launcher and the
  next attempt waits an hour. Launchers older than version 5 always ask.
  The title is only ever written into a message file for TortoiseSVN, it never reaches a command line.
  -DryRun prints the TortoiseProc command line (and the commit message) instead of launching it. For action=merge it runs
  the read-only part (finds the ticket's commits and what is still to merge) in the current window and stops before any change.
  -MergeJob <file> is used internally: the merge window runs the job the handler wrote into that file.
  Every call is logged to %LOCALAPPDATA%\SvnLogLauncher\svnlog.log (the handler runs without a window).
#>
param(
    [Parameter(Position = 0)][string]$Uri = '',
    [string]$MergeJob = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# Version of this launcher. Raise it, together with NEEDS_LAUNCHER in svnlog.user.js, whenever the launcher files
# (svnlog.ps1 and friends) change in a way that colleagues must get; from version 5 on the installed launcher then updates
# itself silently on the next click (older launchers ask first).
$LauncherVersion = 6

# How many log messages the SVN log window fetches at once (TortoiseSVN's own default is 100, and the filter only looks at
# what has been fetched, so an older commit showed an empty list until "Next 100" had been pressed several times).
# 1000 reaches back about five months of trunk; fetched messages are cached by TortoiseSVN. Change the number here.
$LogLimit = 1000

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

# Silent launcher update, used only when this launcher runs from the installed app folder (a development copy elsewhere is
# never replaced): setup.ps1 -FromGitHub downloads and checks the new files, replaces the installed ones and registers the
# protocol again; then the new svnlog.ps1 is started with the same link, so the click that asked for the update is not lost.
# Returns $true when the new launcher has been started (the caller then stops). On any failure it returns $false, the reason
# goes to the log, the click is handled by the current launcher and the next attempt waits an hour.
function Update-LauncherSilently([int]$Needed, [string]$Uri) {
    $dir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
    $backoff = Join-Path $dir 'update-failed.txt'
    $setup = Join-Path $PSScriptRoot 'setup.ps1'
    $launcher = Join-Path $PSScriptRoot 'svnlog.ps1'
    try {
        if (-not (Test-Path -LiteralPath $setup)) { throw 'setup.ps1 was not found next to the launcher' }
        if ($Uri -match '["\x00-\x1f]') { throw 'the link contains characters that cannot be passed on' }
        if (Test-Path -LiteralPath $backoff) {
            $parts = (Get-Content -LiteralPath $backoff -Raw).Trim().Split('|')
            $until = [long]0
            if ($parts.Count -eq 2 -and $parts[0] -eq [string]$Needed -and [long]::TryParse($parts[1], [ref]$until) -and $until -gt [datetime]::UtcNow.Ticks) { return $false }
        }
        Write-Log "Silent launcher update: needed v$Needed, this is v$LauncherVersion"
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $setup), '-FromGitHub') -WindowStyle Hidden -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "setup.ps1 -FromGitHub failed (exit code $($p.ExitCode))" }
        $line = Select-String -LiteralPath $launcher -Pattern '^\$LauncherVersion\s*=\s*(\d+)' | Select-Object -First 1
        $newVersion = 0
        if ($line) { $newVersion = [int]$line.Matches[0].Groups[1].Value }
        if ($newVersion -le $LauncherVersion) { throw "the update brought version $newVersion, this is $LauncherVersion" }
        Remove-Item -LiteralPath $backoff -Force -ErrorAction SilentlyContinue
        Write-Log "Launcher updated to v$newVersion, starting it with the same link"
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $launcher), ('"{0}"' -f $Uri)) -WindowStyle Hidden
        return $true
    } catch {
        Write-Log "Silent launcher update failed, carrying on with v${LauncherVersion}: $($_.Exception.Message)"
        try {
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
            [IO.File]::WriteAllText($backoff, ('{0}|{1}' -f $Needed, (Get-Date).AddHours(1).ToUniversalTime().Ticks))
        } catch { }
        return $false
    }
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

# ---- Merge of a ticket from trunk into the release branches (action=merge) --------------------------------------------
# The userscript sends the release number from the ticket's Fix version (from=) and its working copy list with versions
# (wcs=<version>=<folder>|...; the version "trunk" marks the trunk working copy). Every branch working copy whose version is
# that number or higher gets the ticket's trunk commits merged (685 -> 685 and 690). It runs in its own console window
# (-MergeJob <job file>) because it asks for a confirmation. Nothing is committed: the TortoiseSVN commit dialog is opened
# for each merged working copy, with the message TortoiseSVN's own merge writes ("Merged revision(s) ... from Apvarsnis/trunk:"
# followed by the commit messages of the merged revisions).

function Find-Svn {
    $cmd = Get-Command 'svn.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    $tp = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\TortoiseSVN' -Name ProcPath -ErrorAction SilentlyContinue).ProcPath
    $candidates = @()
    if ($tp) { $candidates += (Join-Path (Split-Path -Parent $tp) 'svn.exe') }
    $candidates += (Join-Path $env:ProgramFiles 'TortoiseSVN\bin\svn.exe')
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
    throw 'svn.exe (the command-line client of TortoiseSVN) was not found. Reinstall TortoiseSVN with the command line client tools, or put svn.exe on the PATH.'
}

function Find-TortoiseProc {
    $tp = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\TortoiseSVN' -Name ProcPath -ErrorAction SilentlyContinue).ProcPath
    if (-not $tp) { $tp = Join-Path $env:ProgramFiles 'TortoiseSVN\bin\TortoiseProc.exe' }
    if (-not (Test-Path -LiteralPath $tp)) { throw "TortoiseProc.exe not found: $tp" }
    return $tp
}

# Runs svn and returns its output lines; the exit code is left in $script:SvnExit. Error text of svn goes straight to the window.
function Invoke-Svn([string[]]$SvnArgs) {
    $out = & $script:Svn @SvnArgs
    $script:SvnExit = $LASTEXITCODE
    $out
}

# Runs svn and shows its output as it comes; the exit code is left in $script:SvnExit.
function Invoke-SvnLive([string[]]$SvnArgs) {
    & $script:Svn @SvnArgs | ForEach-Object { Write-Host $_ }
    $script:SvnExit = $LASTEXITCODE
}

# One item of "svn info" (url, wc-root, repos-root-url, revision) or $null when svn could not tell.
function Get-SvnItem([string]$Item, [string]$Target) {
    $r = @(Invoke-Svn @('info', '--show-item', $Item, $Target))
    if ($script:SvnExit -ne 0 -or $r.Count -eq 0) { return $null }
    return ([string]$r[0]).Trim()
}

function Read-YesNo([string]$Question) {
    $a = Read-Host ('{0} [Y/N]' -f $Question)
    return ($a -match '^\s*(y|yes)\s*$')
}

function Format-Revs($Revs) {
    return ((@($Revs) | ForEach-Object { 'r' + $_ }) -join ', ')
}

# Commits on trunk whose message names the ticket (word boundaries, so HOR-18196 does not match HOR-181960), oldest first.
function Get-TicketRevisions([string]$TrunkUrl, [string]$Key, [int]$Low) {
    $xmlLines = @(Invoke-Svn @('log', '--xml', '--search', $Key, '-r', ('HEAD:{0}' -f $Low), $TrunkUrl))
    if ($script:SvnExit -ne 0) { throw "svn log failed on $TrunkUrl" }
    $doc = [xml]($xmlLines -join "`n")
    $re = '\b' + [regex]::Escape($Key) + '\b'
    $list = New-Object System.Collections.ArrayList
    foreach ($e in $doc.log.logentry) {
        if (-not $e) { continue }
        $msg = [string]$e.msg
        if ([regex]::IsMatch($msg, $re, 'IgnoreCase')) {
            [void]$list.Add([pscustomobject]@{ Rev = [int]$e.revision; Author = [string]$e.author; Date = (([string]$e.date) + '          ').Substring(0, 10).Trim(); Msg = $msg })
        }
    }
    return @($list | Sort-Object Rev)
}

# Trunk revisions that the branch working copy has not got yet ("svn mergeinfo --show-revs eligible"), as numbers.
function Get-EligibleRevisions([string]$TrunkUrl, [string]$WcPath, [int]$LowRev) {
    $lines = @(Invoke-Svn @('mergeinfo', '--show-revs', 'eligible', '-r', ('{0}:HEAD' -f $LowRev), $TrunkUrl, $WcPath))
    if ($script:SvnExit -ne 0) {
        $lines = @(Invoke-Svn @('mergeinfo', '--show-revs', 'eligible', $TrunkUrl, $WcPath))
        if ($script:SvnExit -ne 0) { throw "svn mergeinfo failed for $WcPath" }
    }
    $revs = @()
    foreach ($l in $lines) {
        if (([string]$l) -match '^r(\d+)\s*$') { $revs += [int]$Matches[1] }
    }
    return $revs
}

# Number of locally changed items and of conflicted items in a working copy (unversioned files are ignored).
function Get-WcState([string]$WcPath) {
    $xmlLines = @(Invoke-Svn @('status', '--xml', '-q', $WcPath))
    if ($script:SvnExit -ne 0) { throw "svn status failed for $WcPath" }
    $doc = [xml]($xmlLines -join "`n")
    $changed = 0
    $conflicts = 0
    foreach ($en in $doc.status.target.entry) {
        if (-not $en) { continue }
        $ws = $en.'wc-status'
        $item = [string]$ws.item
        $props = [string]$ws.props
        $tree = [string]$ws.'tree-conflicted'
        if ($item -in @('external', 'unversioned', 'ignored', 'none')) { continue }
        if ($item -eq 'normal' -and ($props -in @('none', 'normal')) -and $tree -ne 'true') { continue }
        $changed++
        if ($item -eq 'conflicted' -or $props -eq 'conflicted' -or $tree -eq 'true') { $conflicts++ }
    }
    return [pscustomobject]@{ Changed = $changed; Conflicts = $conflicts }
}

# One thing to do: a merge into a branch working copy of Source (Kind 'merge'), or new step folders in a VerNNN folder of the
# upgrade working copy (Kind 'copy', no svn merge involved).
# Title is shown in the plan, Path is the folder merged into / added to (and committed), SourceUrl/SourceRel are the address
# merged from (SourceRel = the same without the leading ^/, as TortoiseSVN writes it in the message), Log = the ticket's commits
# that the commit message is made from, Extra = more than one step back (upgrade only), TargetUrl and Steps = the address of the
# VerNNN folder and the step folders to create there (upgrade only).
function New-PlanItem([string]$Title, [string]$Path, [int]$Number, [string]$SourceUrl, [string]$SourceRel, [string]$Problem) {
    return [pscustomobject]@{
        Title = $Title; Number = $Number; Path = $Path; SourceUrl = $SourceUrl; SourceRel = $SourceRel; Problem = $Problem
        Note = ''; Revs = @(); Skipped = @(); Local = 0; Log = @(); Extra = $false
        Kind = 'merge'; TargetUrl = ''; Steps = @()
    }
}

# Is there anything to do for this plan item?
function Test-ItemHasWork($Item) {
    if ($Item.Problem) { return $false }
    if ($Item.Kind -eq 'copy') { return (@($Item.Steps).Count -gt 0) }
    return (@($Item.Revs).Count -gt 0)
}

# Address of a working copy folder inside its repository without the leading ^/ (Apvarsnis/trunk).
function Get-RepoPath([string]$Path, [string]$Url) {
    $rel = Get-SvnItem 'relative-url' $Path
    if ($rel) { return ($rel -replace '^\^/', '').Trim('/') }
    $root = Get-SvnItem 'repos-root-url' $Path
    if ($root -and $Url.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { return $Url.Substring($root.Length).Trim('/') }
    return $Url
}

# Commits in the upgrade repository whose message names the ticket (whole word), oldest first. Versions = the plain VerNNN folders
# (numbers) the commit changed, Files = the files it changed there (Ver, Path inside the repository, Action).
# IsMerge marks merge commits ("Merged revision(s) ..."): they copy the original message, key included.
function Get-UpgradeRevisions([string]$UpgradeUrl, [string]$UpgradeRel, [string]$Key, [int]$Low) {
    $xmlLines = @(Invoke-Svn @('log', '--xml', '-v', '--search', $Key, '-r', ('HEAD:{0}' -f $Low), $UpgradeUrl))
    if ($script:SvnExit -ne 0) { throw "svn log failed on $UpgradeUrl" }
    $doc = [xml]($xmlLines -join "`n")
    $re = '\b' + [regex]::Escape($Key) + '\b'
    $verRe = '^' + [regex]::Escape('/' + $UpgradeRel.Trim('/')) + '/Ver(\d{2,5})(?:/|$)'
    $list = New-Object System.Collections.ArrayList
    foreach ($e in $doc.log.logentry) {
        if (-not $e) { continue }
        $msg = [string]$e.msg
        if (-not [regex]::IsMatch($msg, $re, 'IgnoreCase')) { continue }
        $versions = @()
        $files = @()
        foreach ($p in @($e.paths.path)) {
            if ($null -eq $p) { continue }
            $pathText = [string]$p.InnerText
            $m = [regex]::Match($pathText, $verRe, 'IgnoreCase')
            if (-not $m.Success) { continue }
            $v = [int]$m.Groups[1].Value
            if ($versions -notcontains $v) { $versions += $v }
            if ([string]$p.GetAttribute('kind') -eq 'file') {
                $files += [pscustomobject]@{ Ver = $v; Path = $pathText; Action = [string]$p.GetAttribute('action') }
            }
        }
        $isMerge = (($msg -replace ('^' + [char]0xFEFF + '+'), '').TrimStart() -match '^Merged revision')
        [void]$list.Add([pscustomobject]@{
            Rev = [int]$e.revision; Author = [string]$e.author; Date = (([string]$e.date) + '          ').Substring(0, 10).Trim()
            Msg = $msg; Versions = $versions; Files = $files; IsMerge = [bool]$isMerge
        })
    }
    return @($list | Sort-Object Rev)
}

# Entries of a repository folder listing (svn list --xml): Name (a relative path with -Recursive) and Kind (file or dir).
# svn's exit code is left in $script:SvnExit (the result is empty then).
function Get-SvnList([string]$Url, [switch]$Recursive) {
    $a = @('list', '--xml', '--non-interactive')
    if ($Recursive) { $a += '-R' }
    $a += $Url
    $xmlLines = @(Invoke-Svn $a)
    if ($script:SvnExit -ne 0) { return @() }
    $doc = [xml]($xmlLines -join "`n")
    $out = @()
    foreach ($en in $doc.lists.list.entry) {
        if ($null -eq $en) { continue }
        $out += [pscustomobject]@{ Name = [string]$en.name; Kind = [string]$en.kind }
    }
    return $out
}

# Address of a file or folder below Base; every path segment is URL-encoded.
function Join-SvnUrl([string]$Base, [string[]]$Segments) {
    $u = $Base.TrimEnd('/')
    foreach ($seg in $Segments) { $u += '/' + [Uri]::EscapeDataString($seg) }
    return $u
}

# Highest step number (Solis-NNN) in a VerNNN folder: in the repository (HEAD) and in the working copy folder, where
# folders that are only local so far count too.
function Get-MaxStep([string]$VerUrl, [string]$VerPath) {
    $max = 0
    $list = @(Get-SvnList $VerUrl)
    if ($script:SvnExit -ne 0) { throw "svn list failed for $VerUrl" }
    foreach ($en in $list) {
        if ($en.Kind -eq 'dir' -and $en.Name -match '^Solis-(\d+)') { $max = [Math]::Max($max, [int]$Matches[1]) }
    }
    if (Test-Path -LiteralPath $VerPath -PathType Container) {
        foreach ($d in @(Get-ChildItem -LiteralPath $VerPath -Directory)) {
            if ($d.Name -match '^Solis-(\d+)') { $max = [Math]::Max($max, [int]$Matches[1]) }
        }
    }
    return $max
}

# The upgrade scripts of the ticket. All releases are folders (Ver685, Ver690, ...) inside the one upgrade working copy, so the
# targets come from its directory structure. This does not use svn merge: the ticket's commits are grouped by the plain VerNNN
# folder they changed (the source release), the step folders (Solis-NNN) whose files they touched are looked at, and for each
# release folder older than the source and not older than the Fix version release ($From) the plan is one NEW step folder per
# source step, numbered after the highest Solis-NNN there and keeping the part of the name after the number, with the touched
# files copied into it. The nearest older release is the normal target; any release further back is flagged Extra: it is only
# done after a typed confirmation, because putting upgrade steps more than one step back is strongly discouraged. A release folder
# that already has commits of the ticket (the original ones or an earlier copy) is not touched again.
# Returns Items (plan items) and Info (lines for the plan).
function Get-UpgradePlan([string]$UpPath, [string]$Key, [int]$From, [int]$Low) {
    $items = @()
    $info = @()
    $problem = ''
    $upUrl = $null
    if (-not (Test-Path -LiteralPath $UpPath -PathType Container)) {
        $problem = 'the folder does not exist on this PC'
    } else {
        $upUrl = Get-SvnItem 'url' $UpPath
        $root = Get-SvnItem 'wc-root' $UpPath
        if (-not $upUrl) { $problem = 'not an SVN working copy' }
        elseif ($root -and ($root.TrimEnd('\') -ine $UpPath.TrimEnd('\'))) { $problem = "not the root of its working copy (the root is $root)" }
    }
    $numbers = @()
    if (-not $problem) {
        $numbers = @(Get-ChildItem -LiteralPath $UpPath -Directory | Where-Object { $_.Name -match '^Ver\d{2,5}$' } |
            ForEach-Object { [int]$_.Name.Substring(3) } | Sort-Object -Descending)
        if ($numbers.Count -eq 0) { $problem = 'no release folders (Ver685, Ver690, ...) found in it' }
    }
    if ($problem) {
        $items += New-PlanItem 'upgrade' $UpPath 0 '' '' $problem
        return [pscustomobject]@{ Items = $items; Info = $info }
    }

    $upUrl = $upUrl.TrimEnd('/')
    $upRel = Get-RepoPath $UpPath $upUrl
    $found = @(Get-UpgradeRevisions $upUrl $upRel $Key $Low)
    $mergeCommits = @($found | Where-Object { $_.IsMerge })
    $own = @($found | Where-Object { -not $_.IsMerge })
    $plain = @($own | Where-Object { $_.Versions.Count -gt 0 })
    $other = @($own | Where-Object { $_.Versions.Count -eq 0 })
    if ($found.Count -eq 0) { $info += ('No commit of {0} in the upgrade repository (r{1} to HEAD).' -f $Key, $Low) }
    if ($mergeCommits.Count -gt 0) { $info += ('Upgrade merge commits that mention {0} are not used as a source: {1}' -f $Key, (Format-Revs ($mergeCommits | ForEach-Object { $_.Rev }))) }
    if ($other.Count -gt 0) { $info += ('Commits of {0} that changed no plain VerNNN folder are left alone: {1}' -f $Key, (Format-Revs ($other | ForEach-Object { $_.Rev }))) }

    $sources = @($plain | ForEach-Object { $_.Versions } | Sort-Object -Unique)
    foreach ($s in $sources) {
        $group = @($plain | Where-Object { $_.Versions -contains $s })
        $info += ('Upgrade commits of {0} in Ver{1}: {2}' -f $Key, $s, (Format-Revs ($group | ForEach-Object { $_.Rev })))

        # The files the commits changed in Ver<s>, per step folder; files outside the Solis steps (reports, data_add, ...) are only listed.
        $stepRe = '^' + [regex]::Escape(('/{0}/Ver{1}/' -f $upRel, $s)) + '(Solis-\d+[^/]*)/(.+)$'
        $touched = [ordered]@{}
        $outside = @()
        foreach ($c in $group) {
            foreach ($f in @($c.Files | Where-Object { $_.Ver -eq $s -and $_.Action -ne 'D' })) {
                $m = [regex]::Match([string]$f.Path, $stepRe, 'IgnoreCase')
                if ($m.Success) {
                    $stepName = $m.Groups[1].Value
                    $rel = $m.Groups[2].Value
                    if (-not $touched.Contains($stepName)) { $touched[$stepName] = @() }
                    if ($touched[$stepName] -notcontains $rel) { $touched[$stepName] += $rel }
                } elseif ($outside -notcontains $f.Path) {
                    $outside += $f.Path
                }
            }
        }
        if ($outside.Count -gt 0) { $info += ('Files of {0} in Ver{1} outside the Solis step folders are not copied: {2}' -f $Key, $s, ($outside -join ', ')) }

        # Only files that still exist in the repository are copied (current content).
        $srcSteps = @()
        $stepNames = @($touched.Keys | Sort-Object { [int]([regex]::Match($_, '^Solis-(\d+)').Groups[1].Value) })
        foreach ($stepName in $stepNames) {
            $stepUrl = Join-SvnUrl ('{0}/Ver{1}' -f $upUrl, $s) @($stepName)
            $headFiles = @(Get-SvnList $stepUrl -Recursive)
            if ($script:SvnExit -ne 0) { $info += ('{0} in Ver{1} could not be listed (deleted?), left out.' -f $stepName, $s); continue }
            $exist = @{}
            foreach ($h in $headFiles) { if ($h.Kind -eq 'file') { $exist[$h.Name.ToLowerInvariant()] = $h.Name } }
            $files = @()
            foreach ($rel in $touched[$stepName]) {
                if ($exist.ContainsKey($rel.ToLowerInvariant())) { $files += $exist[$rel.ToLowerInvariant()] }
            }
            if ($files.Count -eq 0) { $info += ('{0} in Ver{1}: none of the files the commits touched exist any more, left out.' -f $stepName, $s); continue }
            $suffix = ''
            if ($stepName -match '^Solis-\d+(.*)$') { $suffix = $Matches[1] }
            $srcSteps += [pscustomobject]@{ From = $stepName; Suffix = $suffix; Files = $files }
        }
        if ($srcSteps.Count -eq 0) {
            $info += ('Ver{0}: the commits changed no step file that could be copied.' -f $s)
            continue
        }

        $older = @($numbers | Where-Object { $_ -lt $s })
        $made = 0
        for ($i = 0; $i -lt $older.Count; $i++) {
            $n = $older[$i]
            if ($n -lt $From) { break }
            $item = New-PlanItem ('upgrade Ver{0}' -f $n) (Join-Path $UpPath ('Ver{0}' -f $n)) $n ('{0}/Ver{1}' -f $upUrl, $s) ('{0}/Ver{1}' -f $upRel, $s) ''
            $item.Kind = 'copy'
            $item.TargetUrl = ('{0}/Ver{1}' -f $upUrl, $n)
            $item.Note = ('from Ver{0}' -f $s)
            $item.Log = $group
            $item.Extra = ($i -gt 0)
            $item.Revs = @($group | ForEach-Object { $_.Rev })
            $present = @($found | Where-Object { $_.Versions -contains $n })
            if ($present.Count -gt 0) {
                $item.Skipped = @($present | ForEach-Object { $_.Rev })
            } else {
                $max = Get-MaxStep $item.TargetUrl $item.Path
                $steps = @()
                foreach ($st in $srcSteps) {
                    $max++
                    $steps += [pscustomobject]@{ From = $st.From; Suffix = $st.Suffix; Files = $st.Files; Preview = ('Solis-{0:D3}{1}' -f $max, $st.Suffix) }
                }
                $item.Steps = $steps
            }
            $item.Local = (Get-WcState $item.Path).Changed
            $items += $item
            $made++
        }
        if ($made -eq 0) { $info += ('Ver{0}: no older release folder from release {1} upwards, nothing to copy back.' -f $s, $From) }
    }
    return [pscustomobject]@{ Items = $items; Info = $info }
}

# Creates the new step folders of a copy item in its VerNNN folder (called after svn update): the number is the highest in the
# folder plus one (checked again here), the files are exported from the repository exactly as stored (their current content)
# and the new folders are added to the working copy; then the commit dialog opens, with the original messages of the ticket's
# commits as the message. Returns the result line for the final summary.
function Invoke-CopySteps($Item, [string]$Key, [string]$TortoiseProc, [string]$MsgDir) {
    $max = Get-MaxStep $Item.TargetUrl $Item.Path
    $made = @()
    foreach ($st in @($Item.Steps)) {
        $max++
        $name = 'Solis-{0:D3}{1}' -f $max, $st.Suffix
        $dir = Join-Path $Item.Path $name
        Write-Host ('new step folder {0}  <-  {1}' -f $name, $st.From)
        [void](New-Item -ItemType Directory -Path $dir)
        foreach ($rel in @($st.Files)) {
            $dst = Join-Path $dir ($rel -replace '/', '\')
            $dstDir = Split-Path -Parent $dst
            if (-not (Test-Path -LiteralPath $dstDir -PathType Container)) { [void](New-Item -ItemType Directory -Path $dstDir -Force) }
            $srcUrl = Join-SvnUrl $Item.SourceUrl (@($st.From) + @($rel -split '/'))
            Write-Host ('  {0}' -f $rel)
            Invoke-SvnLive @('export', '--force', '--non-interactive', $srcUrl, $dst)
            if ($script:SvnExit -ne 0) {
                Write-Host ('Exporting {0} failed, see above. Check the working copy before going on.' -f $rel) -ForegroundColor Red
                return ('{0}: copying {1} failed, check the working copy' -f $Item.Title, $rel)
            }
        }
        Invoke-SvnLive @('add', '--non-interactive', $dir)
        if ($script:SvnExit -ne 0) {
            Write-Host ('svn add of {0} failed, see above. Check the working copy before going on.' -f $name) -ForegroundColor Red
            return ('{0}: svn add of {1} failed, check the working copy' -f $Item.Title, $name)
        }
        $made += $name
    }
    Write-Log "Added $($made -join ', ') to $($Item.Path) for $Key"

    $texts = @()
    foreach ($c in @($Item.Log)) {
        $t = ([string]$c.Msg -replace ('^' + [char]0xFEFF + '+'), '').Trim()
        if ($t) {
            $t = $t -replace "`r?`n", "`r`n"
            if ($texts -notcontains $t) { $texts += $t }
        }
    }
    $text = ($texts -join "`r`n`r`n") + "`r`n"
    $msgFile = Join-Path $MsgDir ('mergemsg-{0}-{1}-{2}.txt' -f $Key, ($Item.Title -replace '[^A-Za-z0-9]+', '-'), (Get-Date -Format 'yyyyMMddHHmmssfff'))
    [IO.File]::WriteAllText($msgFile, $text, [Text.UTF8Encoding]::new($false))
    Write-Host ('Added {0} new step folder(s): {1}. The commit dialog is opening.' -f $made.Count, ($made -join ', ')) -ForegroundColor Green
    Start-Process -FilePath $TortoiseProc -ArgumentList ('/command:commit /path:"{0}" /logmsgfile:"{1}"' -f $Item.Path, $msgFile)
    return ('{0}: {1} new step folder(s) added ({2}), commit dialog opened' -f $Item.Title, $made.Count, ($made -join ', '))
}

function Invoke-MergeJob($Job) {
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $key = ([string]$Job.key).ToUpperInvariant()
    $from = [int]$Job.from
    $title = [string]$Job.title
    $status = [string]$Job.status
    $fix = [string]$Job.fix
    $entries = @($Job.wcs)
    $script:Svn = Find-Svn
    Write-Log "Merge: $key from release $from"

    Write-Host ''
    Write-Host ('Merge of {0} into the release branches' -f $key) -ForegroundColor Cyan
    if ($title) { Write-Host "Title:         $title" }
    if ($fix) { Write-Host "Fix versions:  $fix  (merging into release $from and higher)" }
    else { Write-Host "Merging into release $from and higher" }
    if ($status) {
        Write-Host "Jira status:   $status"
        if ($status -notmatch '^\s*waiting to merge\s*$') {
            Write-Host "WARNING: the ticket is not in the status 'Waiting to Merge'." -ForegroundColor Yellow
        }
    }

    # The trunk working copy (version "trunk"): only its address is used, as the source of the merge. Several folders may be
    # marked trunk; the first usable one is taken (the userscript sends the one chosen in the drop-down first).
    $trunks = @($entries | Where-Object { $_.version -eq 'trunk' })
    if ($trunks.Count -eq 0) { throw 'The working copy list needs an entry with the version "trunk" (set it with the "..." button in Jira).' }
    $upgrades = @($entries | Where-Object { $_.version -eq 'upgrade' })
    if ($upgrades.Count -gt 1) { throw 'The working copy list has more than one entry with the version "upgrade"; keep it on one (set it with the "..." button in Jira).' }
    $trunkPath = $null
    $trunkUrl = $null
    $trunkProblems = @()
    foreach ($tw in $trunks) {
        $candidate = [string]$tw.path
        $candidateUrl = Get-SvnItem 'url' $candidate
        if (-not $candidateUrl) { $trunkProblems += "$candidate is not an SVN working copy"; continue }
        if ($candidateUrl -notmatch '/trunk/?$') { $trunkProblems += "$candidate does not come from a trunk address ($candidateUrl)"; continue }
        $trunkPath = $candidate
        $trunkUrl = $candidateUrl.TrimEnd('/')
        break
    }
    if (-not $trunkPath) { throw ('No usable trunk working copy: ' + ($trunkProblems -join '; ')) }
    $trunkRoot = Get-SvnItem 'repos-root-url' $trunkPath
    # Address of trunk inside the repository without the leading ^/ (Apvarsnis/trunk), as TortoiseSVN writes it in merge messages.
    $trunkRel = Get-RepoPath $trunkPath $trunkUrl
    $head = Get-SvnItem 'revision' $trunkUrl
    if (-not $head -or $head -notmatch '^\d+$') { throw "Could not read the head revision of $trunkUrl" }
    Write-Host "Source:        $trunkUrl"
    if ($trunks.Count -gt 1) { Write-Host ("               (working copy {0}; {1} folders are marked trunk, the first usable one is used)" -f $trunkPath, $trunks.Count) }

    # Targets: branch working copies with version >= from, lowest first.
    $branches = @($entries | Where-Object { ([string]$_.version) -match '^\d+$' } | Sort-Object { [int]$_.version })
    $targets = @($branches | Where-Object { [int]$_.version -ge $from })
    $below = @($branches | Where-Object { [int]$_.version -lt $from })
    if ($targets.Count -eq 0 -and $upgrades.Count -eq 0) { throw "The working copy list has no entry with version $from or higher (set versions with the `"...`" button in Jira)." }
    if ($targets.Count -eq 0) { Write-Host "No branch working copy with version $from or higher in the list; only the upgrade folders are handled." -ForegroundColor Yellow }

    $plan = @()
    foreach ($t in $targets) {
        $item = New-PlanItem ([string]$t.version) ([string]$t.path) ([int]$t.version) $trunkUrl $trunkRel ''
        if (-not (Test-Path -LiteralPath $item.Path -PathType Container)) {
            $item.Problem = 'the folder does not exist on this PC'
        } else {
            $url = Get-SvnItem 'url' $item.Path
            $root = Get-SvnItem 'wc-root' $item.Path
            if (-not $url) { $item.Problem = 'not an SVN working copy' }
            elseif ($root -and ($root.TrimEnd('\') -ine $item.Path.TrimEnd('\'))) { $item.Problem = "not the root of its working copy (the root is $root)" }
            elseif ((Get-SvnItem 'repos-root-url' $item.Path) -ne $trunkRoot) { $item.Problem = 'belongs to another repository than the trunk' }
            elseif ($url -match '/Source_(\d+)/?$' -and [int]$Matches[1] -ne $item.Number) { $item.Problem = "its address ($url) says release $($Matches[1]), but the list says $($item.Number)" }
        }
        $plan += $item
    }

    # The ticket's commits on trunk. Only the last revisions are searched first (the whole history is slow).
    $window = 40000
    $low = [Math]::Max(1, [int]$head - $window)
    Write-Host ''
    Write-Host ('Searching the trunk log for {0} (r{1} to HEAD) ...' -f $key, $low)
    $revs = @(Get-TicketRevisions $trunkUrl $key $low)
    if ($revs.Count -eq 0 -and $low -gt 1) {
        if (Read-YesNo ("No commit message of the last $window revisions mentions $key. Search the whole history?")) {
            $low = 1
            $revs = @(Get-TicketRevisions $trunkUrl $key $low)
        }
    }
    if ($revs.Count -eq 0) {
        # A ticket may only have upgrade scripts; with an upgrade working copy in the list that is fine.
        if ($upgrades.Count -eq 0) { throw "No commit message on trunk mentions $key." }
        Write-Host ''
        Write-Host "No commit message on trunk mentions $key (only the upgrade folders are looked at)." -ForegroundColor Yellow
    } else {
        Write-Host ''
        Write-Host ('Commits of {0} on trunk ({1}):' -f $key, $revs.Count)
        foreach ($r in $revs) {
            $first = (([string]$r.Msg) -split "`r?`n")[0].Trim()
            if ($first.Length -gt 70) { $first = $first.Substring(0, 70) + '...' }
            Write-Host ('  r{0}  {1}  {2}  {3}' -f $r.Rev, $r.Date, $r.Author, $first)
        }
        $lowRev = [int](($revs | Measure-Object -Property Rev -Minimum).Minimum)

        foreach ($item in $plan) {
            if ($item.Problem) { continue }
            $eligible = @(Get-EligibleRevisions $trunkUrl $item.Path $lowRev)
            $item.Log = $revs
            $item.Revs = @($revs | Where-Object { $eligible -contains $_.Rev } | ForEach-Object { $_.Rev })
            $item.Skipped = @($revs | Where-Object { $eligible -notcontains $_.Rev } | ForEach-Object { $_.Rev })
            $item.Local = (Get-WcState $item.Path).Changed
        }
    }

    # The upgrade scripts: the VerNNN folders of the working copy marked "upgrade".
    $upInfo = @()
    if ($upgrades.Count -eq 1) {
        Write-Host ''
        Write-Host ('Searching the upgrade log for {0} (r{1} to HEAD) ...' -f $key, $low)
        $up = Get-UpgradePlan ([string]$upgrades[0].path) $key $from $low
        $plan += @($up.Items)
        $upInfo = @($up.Info)
    }

    Write-Host ''
    Write-Host 'Plan:' -ForegroundColor Cyan
    foreach ($item in $plan) {
        $text = '  {0}  {1}' -f $item.Title, $item.Path
        if ($item.Note) { $text += ('  ({0})' -f $item.Note) }
        Write-Host $text
        if ($item.Problem) {
            Write-Host ('       SKIPPED: {0}' -f $item.Problem) -ForegroundColor Yellow
        } elseif ($item.Kind -eq 'copy') {
            if (@($item.Steps).Count -eq 0) {
                if ($item.Skipped.Count -gt 0) {
                    Write-Host ('       nothing to add: this release folder already has commits of the ticket ({0})' -f (Format-Revs $item.Skipped))
                } else {
                    Write-Host '       nothing to add'
                }
            } else {
                foreach ($stp in @($item.Steps)) {
                    Write-Host ('       new step folder {0}  <-  {1}: {2}' -f $stp.Preview, $stp.From, (@($stp.Files) -join ', '))
                }
                Write-Host '       (no svn merge: the step files are copied as they are in the repository now; the number is checked again after svn update)'
                if ($item.Extra) {
                    Write-Host '       MORE THAN ONE STEP BACK: adding upgrade steps this far back is strongly discouraged. It is only done if you confirm it below.' -ForegroundColor Yellow
                }
            }
        } elseif ($item.Revs.Count -eq 0) {
            Write-Host '       nothing to merge: every commit is already merged or older than the branch'
        } else {
            Write-Host ('       to merge: {0}' -f (Format-Revs $item.Revs))
            if ($item.Skipped.Count -gt 0) { Write-Host ('       not needed (already merged or older than the branch): {0}' -f (Format-Revs $item.Skipped)) }
        }
        if (-not $item.Problem -and $item.Local -gt 0) {
            Write-Host ('       WARNING: the working copy has {0} local change(s); they stay as they are and show up in the commit dialog next to the merge.' -f $item.Local) -ForegroundColor Yellow
        }
    }
    if ($below.Count -gt 0) {
        Write-Host ('  Not touched (version below {0}): {1}' -f $from, (($below | ForEach-Object { $_.version }) -join ', '))
    }
    foreach ($line in $upInfo) { Write-Host ('  ' + $line) }

    $toDo = @($plan | Where-Object { (Test-ItemHasWork $_) -and -not $_.Extra })
    $extras = @($plan | Where-Object { (Test-ItemHasWork $_) -and $_.Extra })
    if ($DryRun) {
        Write-Host ''
        if ($toDo.Count + $extras.Count -eq 0) { Write-Host 'Nothing to merge.' }
        Write-Host 'Dry run: nothing was changed.'
        return
    }
    # Upgrade steps more than one release back need their own typed confirmation (the release number), never a plain Y.
    foreach ($x in $extras) {
        Write-Host ''
        Write-Host ('{0} is more than one step back from the release the upgrade steps were committed to. Adding upgrade steps that far back is strongly discouraged.' -f $x.Title) -ForegroundColor Yellow
        $answer = Read-Host ('Type {0} to add the new step folder(s) to {1} anyway, or just press Enter to skip it' -f $x.Number, $x.Title)
        if ($answer.Trim() -eq [string]$x.Number) { $toDo += $x } else { Write-Host ('Skipped {0}.' -f $x.Title) }
    }
    if ($toDo.Count -eq 0) { Write-Host ''; Write-Host 'Nothing to merge.'; return }

    Write-Host ''
    if (-not (Read-YesNo ('Update the {0} working copy(ies) above to HEAD and merge / add the steps?' -f $toDo.Count))) {
        Write-Host 'Cancelled, nothing was changed.'
        return
    }

    $tp = Find-TortoiseProc
    $msgDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
    if (-not (Test-Path -LiteralPath $msgDir)) { New-Item -ItemType Directory -Path $msgDir | Out-Null }
    $results = @()
    foreach ($item in $toDo) {
        Write-Host ''
        Write-Host ('=== {0}  {1}' -f $item.Title, $item.Path) -ForegroundColor Cyan

        $st = Get-WcState $item.Path
        if ($st.Changed -gt 0) {
            Write-Host ('WARNING: the working copy has {0} local change(s). They stay as they are and will be listed in the commit dialog together with the merge, so pick the files to commit with care.' -f $st.Changed) -ForegroundColor Yellow
        }

        Write-Host 'svn update ...'
        Invoke-SvnLive @('update', '--non-interactive', $item.Path)
        if ($script:SvnExit -ne 0) {
            Write-Host 'SKIPPED: svn update failed.' -ForegroundColor Red
            $results += ('{0}: skipped, svn update failed' -f $item.Title)
            continue
        }

        if ($item.Kind -eq 'copy') {
            $results += (Invoke-CopySteps $item $key $tp $msgDir)
            continue
        }

        Write-Host ('svn merge {0} ...' -f (Format-Revs $item.Revs))
        Invoke-SvnLive @('merge', '--non-interactive', '--accept', 'postpone', '-c', ($item.Revs -join ','), $item.SourceUrl, $item.Path)
        if ($script:SvnExit -ne 0) {
            Write-Host 'The merge reported an error, see above. Check the working copy before going on.' -ForegroundColor Red
            $results += ('{0}: svn merge failed, check the working copy' -f $item.Title)
            continue
        }
        Write-Log "Merged $(Format-Revs $item.Revs) of $key into $($item.Path)"

        $after = Get-WcState $item.Path
        # The message TortoiseSVN's own merge writes: "Merged revision(s) 1, 2 from Apvarsnis/trunk:", then the commit message
        # of each merged revision (oldest first) followed by a line of dots.
        $lines = @('Merged revision(s) ' + ($item.Revs -join ', ') + ' from ' + $item.SourceRel + ':')
        foreach ($rev in $item.Revs) {
            $c = $item.Log | Where-Object { $_.Rev -eq $rev } | Select-Object -First 1
            $lines += (([string]$c.Msg -replace ('^' + [char]0xFEFF + '+'), '').Trim() -replace "`r?`n", "`r`n")
            $lines += '........'
        }
        $text = ($lines -join "`r`n") + "`r`n"
        $msgFile = Join-Path $msgDir ('mergemsg-{0}-{1}-{2}.txt' -f $key, ($item.Title -replace '[^A-Za-z0-9]+', '-'), (Get-Date -Format 'yyyyMMddHHmmssfff'))
        [IO.File]::WriteAllText($msgFile, $text, [Text.UTF8Encoding]::new($false))

        if ($after.Conflicts -gt 0) {
            Write-Host ('{0} conflict(s). Resolve them in the "Check for modifications" window that opens (right click > Edit conflicts), then commit with this message:' -f $after.Conflicts) -ForegroundColor Yellow
            Write-Host $text
            Start-Process -FilePath $tp -ArgumentList ('/command:repostatus /path:"{0}"' -f $item.Path)
            $results += ('{0}: merged with {1} conflict(s), resolve them, then commit' -f $item.Title, $after.Conflicts)
        } else {
            Write-Host ('Merged, {0} changed item(s) in the working copy now ({1} were there before). The commit dialog is opening.' -f $after.Changed, $st.Changed) -ForegroundColor Green
            Start-Process -FilePath $tp -ArgumentList ('/command:commit /path:"{0}" /logmsgfile:"{1}"' -f $item.Path, $msgFile)
            $results += ('{0}: merged, commit dialog opened' -f $item.Title)
        }
    }

    Write-Host ''
    Write-Host 'Result (nothing was committed by this window):' -ForegroundColor Cyan
    foreach ($r in $results) { Write-Host ('  ' + $r) }
}

if ($MergeJob) {
    $mergeExit = 0
    try {
        $job = Get-Content -LiteralPath $MergeJob -Raw -Encoding UTF8 | ConvertFrom-Json
        Invoke-MergeJob $job
    } catch {
        Write-Log "ERROR (merge): $($_.Exception.Message)"
        Write-Host ''
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        $mergeExit = 1
    }
    Write-Host ''
    [void](Read-Host 'Press Enter to close')
    exit $mergeExit
}

# ---- Commit window: build output and files that Delphi rewrites stay unchecked --------------------------------------------
# TortoiseSVN's reserved changelist "ignore-on-commit" keeps a changed file in the commit list but unchecked; you can still tick
# it by hand. Before the commit window opens, the changed files that match these rules are put into that changelist; every other
# changed file keeps the normal default (checked), so sources (.pas, .dfm, .dpr, .dpk, .ms, ...) need no list of their own.
# Only a changelist (metadata of the working copy) is set, no file is touched. New files that are not in SVN yet stay unchecked,
# as TortoiseSVN always does.
$CommitNoiseRules = @(
    '(?i)\.dproj$',                                   # rewritten by Delphi; only the .dpr and .dpk files are committed
    '(?i)(^|/)_Build/.*\.(res|bpl|dll|groupproj)$',   # generated by the build
    '(?i)(^|/)FTG20DB\.ini$'                          # local settings
)

# Changed (modified) files below the folder that match the rules and are not in a changelist yet.
function Get-CommitNoiseFiles([string]$WcPath) {
    $xmlLines = @(Invoke-Svn @('status', '--xml', '-q', $WcPath))
    if ($script:SvnExit -ne 0) { throw 'svn status failed' }
    $doc = [xml]($xmlLines -join "`n")
    $found = @()
    # Entries that are already in a changelist are listed under <changelist>, not under <target>, so they are left alone.
    foreach ($target in @($doc.status.target)) {
        if ($null -eq $target) { continue }
        foreach ($en in @($target.entry)) {
            if ($null -eq $en) { continue }
            if ([string]$en.'wc-status'.item -ne 'modified') { continue }
            $full = [string]$en.path
            $norm = $full.Replace('\', '/')
            foreach ($rule in $CommitNoiseRules) {
                if ($norm -match $rule) { $found += $full; break }
            }
        }
    }
    return $found
}

# Puts those files into the ignore-on-commit changelist and returns how many.
function Set-CommitNoise([string]$WcPath) {
    $script:Svn = Find-Svn
    $files = @(Get-CommitNoiseFiles $WcPath)
    if ($files.Count -eq 0) { return 0 }
    $list = Join-Path $env:TEMP ('svnlog-noise-{0}.txt' -f [Guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($list, ($files -join "`n"), [Text.UTF8Encoding]::new($false))
    try {
        [void](Invoke-Svn @('changelist', '--non-interactive', 'ignore-on-commit', '--targets', $list))
        if ($script:SvnExit -ne 0) { throw 'svn changelist failed' }
    } finally {
        Remove-Item -LiteralPath $list -Force -ErrorAction SilentlyContinue
    }
    return $files.Count
}

# Reads a text parameter of the link: control characters removed, cut to a maximum length.
function Get-TextParam($Params, [string]$Name, [int]$Max) {
    if (-not $Params.ContainsKey($Name)) { return '' }
    $v = ([string]$Params[$Name] -replace '[\x00-\x1f]+', ' ').Trim()
    if ($v.Length -gt $Max) { $v = $v.Substring(0, $Max) }
    return $v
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
    if ($action -ne 'log' -and $action -ne 'commit' -and $action -ne 'merge') { throw "Unknown action '$action' (use log, commit or merge)" }

    # The userscript says which launcher version it needs (lv=); offer the update when this launcher is older.
    $needed = 0
    if ($params.ContainsKey('lv') -and [int]::TryParse($params['lv'], [ref]$needed) -and $needed -gt $LauncherVersion) {
        # Installed launcher (app folder): update silently and carry out this click with the new launcher.
        # Any other copy (a development folder): ask, as before.
        $appDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher\app'
        $inApp = (Test-Path -LiteralPath $appDir) -and ((Resolve-Path -LiteralPath $PSScriptRoot).Path.TrimEnd('\') -ieq (Resolve-Path -LiteralPath $appDir).Path.TrimEnd('\'))
        if ($inApp -and -not $DryRun) {
            if (Update-LauncherSilently $needed $Uri.Trim()) { exit 0 }
        } elseif (Request-LauncherUpdate $needed) {
            Write-Log "Launcher update started (needed v$needed, this is v$LauncherVersion)"
            exit 0
        }
    }

    if ($action -eq 'merge') {
        # Everything from the link is validated here; the job (also the title) travels in a file, never on a command line.
        if (-not $params.ContainsKey('from') -or $params['from'] -notmatch '^\d{2,5}$') { throw 'The link names no release number (from=).' }
        $wcs = @()
        if ($params.ContainsKey('wcs')) {
            foreach ($item in $params['wcs'].Split('|')) {
                if (-not $item.Trim()) { continue }
                $kv = $item.Split('=', 2)
                if ($kv.Count -ne 2) { throw "Not a valid working copy entry in the link: $item" }
                $wcVersion = $kv[0].Trim().ToLowerInvariant()
                $wcFolder = $kv[1].Trim().TrimEnd('\')
                if ($wcVersion -notmatch '^(?:\d{2,5}|trunk|upgrade)$') { throw "Not a valid version in the link: $wcVersion" }
                if ($wcFolder -notmatch '^[A-Za-z]:\\[^"<>|*?\x00-\x1f]+$') { throw "Not a local folder path: $wcFolder" }
                $wcs += [pscustomobject]@{ version = $wcVersion; path = $wcFolder }
            }
        }
        if ($wcs.Count -eq 0 -or $wcs.Count -gt 30) { throw 'The link names no working copies with versions (wcs=). Set the versions with the "..." button in Jira.' }

        $job = [pscustomobject]@{
            key    = $key
            from   = [int]$params['from']
            status = (Get-TextParam $params 'status' 80)
            fix    = (Get-TextParam $params 'fix' 200)
            title  = (Get-TextParam $params 'title' 300)
            wcs    = $wcs
        }

        if ($DryRun) { Invoke-MergeJob $job; exit 0 }

        $jobDir = Join-Path $env:LOCALAPPDATA 'SvnLogLauncher'
        if (-not (Test-Path -LiteralPath $jobDir)) { New-Item -ItemType Directory -Path $jobDir | Out-Null }
        Get-ChildItem -LiteralPath $jobDir -File | Where-Object { $_.Name -like 'merge-*.json' -or $_.Name -like 'mergemsg-*.txt' } |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
            Remove-Item -Force -ErrorAction SilentlyContinue
        $jobFile = Join-Path $jobDir ('merge-{0}-{1}.json' -f $key, (Get-Date -Format 'yyyyMMddHHmmssfff'))
        [IO.File]::WriteAllText($jobFile, ($job | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($true))
        Write-Log "Merge window: $jobFile"
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-MergeJob', ('"{0}"' -f $jobFile))
        exit 0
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
        # Commit window with the message "#KEY" + new line + ticket title, handed over as a UTF-8 file. No BOM: TortoiseSVN
        # reads the file as UTF-8 (Latvian letters survive) but keeps a BOM as a character at the start of the commit
        # message (seen in a real commit message). Message files older than a day are removed.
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
            [IO.File]::WriteAllText($msgFile, $commitText, [Text.UTF8Encoding]::new($false))
        }

        # Build output and Delphi-rewritten files go to the ignore-on-commit changelist (listed, unchecked). Never blocks the window.
        try {
            if ($DryRun) {
                $script:Svn = Find-Svn
                $noise = @(Get-CommitNoiseFiles $wcPath)
                Write-Host ('--- {0} changed file(s) would be put into the ignore-on-commit changelist (shown unchecked) ---' -f $noise.Count)
                $noise | Select-Object -First 15 | ForEach-Object { Write-Host $_ }
                if ($noise.Count -gt 15) { Write-Host ('... and {0} more' -f ($noise.Count - 15)) }
            } else {
                $marked = Set-CommitNoise $wcPath
                Write-Log "Put $marked changed file(s) into ignore-on-commit in $wcPath"
            }
        } catch {
            Write-Log "Left the commit list as it is: $($_.Exception.Message)"
        }
    } else {
        # Message filter, regex with word boundaries so HOR-18196 does not also match HOR-181960..9.
        # The log window's filter box then shows the regex (\bHOR-181966\b), not just the key.
        # For a plain-text filter use '/findtext' with $key as the filter instead (prefix matches then).
        $filter = '\b' + $key + '\b'
        $tpArgs = '/command:log /path:"{0}" /findstring:"{1}" /findregex /findtype:1 /limit:{2}' -f $wcPath, $filter, $LogLimit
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
