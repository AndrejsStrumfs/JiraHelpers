<#
.SYNOPSIS
  Removes the svnlog: URL protocol registration for the current Windows user.
#>
$root = 'HKCU:\Software\Classes\svnlog'
if (Test-Path -Path $root) {
    Remove-Item -Path $root -Recurse -Force
    Write-Host 'Removed svnlog: protocol registration.'
} else {
    Write-Host 'svnlog: protocol was not registered.'
}
