<#
.SYNOPSIS
    Restores an earlier version of a locked report and its review file into the working tree.
.EXAMPLE
    .\scripts\Restore-Report.ps1 -Report reports\Invoice.rpt -Revision v1.4.0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Report,
    [Parameter(Mandatory = $true)][string]$Revision
)
$ErrorActionPreference = 'Stop'

$root = (& git rev-parse --show-toplevel) -replace '/', '\'
if ($LASTEXITCODE -ne 0) { throw 'Run this script inside the repository.' }

$fullPath = [IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Report))
if ([IO.Path]::IsPathRooted($Report)) { $fullPath = $Report }
Set-Location -LiteralPath $root
$path = $fullPath.Substring($root.Length + 1) -replace '\\', '/'

$locks = (& git lfs locks --verify --json) -join "`n"
if ($LASTEXITCODE -ne 0) { throw 'Could not read locks.' }
$mine = @(($locks | ConvertFrom-Json).ours | Where-Object { $_.path -eq $path })
if ($mine.Count -eq 0) { throw "Lock $path before restoring it." }

& git restore --source=$Revision -- $path
if ($LASTEXITCODE -ne 0) { throw "Could not restore $path from $Revision." }

$definition = "$path.def.txt"
if (& git ls-tree --name-only $Revision -- $definition) {
    & git restore --source=$Revision -- $definition
    if ($LASTEXITCODE -ne 0) { throw "Could not restore $definition from $Revision." }
}
else {
    Write-Warning "No review file existed at $Revision. Regenerate $definition before committing."
}

Write-Host "Restored $path from $Revision. Review, commit and open a pull request."
