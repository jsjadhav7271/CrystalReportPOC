<#
.SYNOPSIS
    Regenerates the .rpt.def.txt review file for one report, or for every changed report.
.EXAMPLE
    .\scripts\Update-ReportDefinition.ps1 -Report reports\Invoice.rpt
    .\scripts\Update-ReportDefinition.ps1
#>
[CmdletBinding()]
param(
    [string]$Report,
    [string]$Exporter = $env:REPORT_EXPORTER
)
$ErrorActionPreference = 'Stop'

$root = (& git rev-parse --show-toplevel) -replace '/', '\'
if ($LASTEXITCODE -ne 0) { throw 'Run this script inside the repository.' }

if (-not $Exporter) {
    $Exporter = Join-Path $root 'tools\ReportDefinitionExport\bin\Release\net48\ReportDefinitionExport.exe'
}
if (-not (Test-Path -LiteralPath $Exporter)) {
    throw "Exporter not found at $Exporter. Build tools\ReportDefinitionExport or set REPORT_EXPORTER."
}

if ($Report) {
    $reports = @((Resolve-Path -LiteralPath $Report).Path)
}
else {
    Set-Location -LiteralPath $root
    $changed = @(& git -c core.quotepath=off diff --name-only --diff-filter=ACMR HEAD)
    $changed += @(& git -c core.quotepath=off ls-files --others --exclude-standard)
    $reports = @($changed | Where-Object { $_ -match '\.rpt$' } | Sort-Object -Unique | ForEach-Object { Join-Path $root $_ })
}

if ($reports.Count -eq 0) {
    Write-Host 'No changed reports found.'
    return
}

foreach ($item in $reports) {
    $target = "$item.def.txt"
    & $Exporter $item $target
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $item (exit $LASTEXITCODE)." }
    Write-Host "Updated $target"
}
