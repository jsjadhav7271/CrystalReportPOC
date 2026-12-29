<#
.SYNOPSIS
    Locks a Crystal Reports template and confirms the local copy matches main.
.EXAMPLE
    .\scripts\Start-ReportEdit.ps1 -Report reports\Invoice.rpt
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Report,
    [string]$BaseBranch = 'main'
)
$ErrorActionPreference = 'Stop'

function Invoke-Git {
    $output = & git @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed (exit $LASTEXITCODE)." }
    return $output
}

$fullPath = (Resolve-Path -LiteralPath $Report).Path
$root = (Invoke-Git rev-parse --show-toplevel) -replace '/', '\'
Set-Location -LiteralPath $root
$path = $fullPath.Substring($root.Length + 1) -replace '\\', '/'

Invoke-Git lfs lock $path | Out-Host

try {
    Invoke-Git fetch origin $BaseBranch | Out-Null
    $remoteEntry = Invoke-Git ls-tree "origin/$BaseBranch" -- $path
    if (-not $remoteEntry) {
        throw "$path does not exist on origin/$BaseBranch."
    }
    $localEntry = Invoke-Git ls-tree HEAD -- $path
    if ($remoteEntry -ne $localEntry) {
        throw "$path differs from origin/$BaseBranch. Update your branch from origin/$BaseBranch and try again."
    }
}
catch {
    & git lfs unlock $path | Out-Null
    throw
}

Write-Host "$path is locked by you and matches origin/$BaseBranch. You can edit it now."
