<#
.SYNOPSIS
  Zips the files a colleague needs into dist\SvnLogLauncher.zip. Run it again after every change you want to hand out.
#>
$ErrorActionPreference = 'Stop'

$files = 'setup.cmd', 'setup.ps1', 'update.cmd', 'svnlog.ps1', 'install.ps1', 'uninstall.ps1', 'svnlog.user.js', 'README.md'

$out = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$zip = Join-Path $out 'SvnLogLauncher.zip'
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }

$paths = foreach ($f in $files) { Join-Path $PSScriptRoot $f }
Compress-Archive -LiteralPath $paths -DestinationPath $zip
Write-Host "Created $zip"
