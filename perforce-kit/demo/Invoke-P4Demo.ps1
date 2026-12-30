<#
.SYNOPSIS
    Runs a guided demonstration of Crystal Reports version control with Perforce P4.
.DESCRIPTION
    Starts a private P4 server that listens only on this computer, creates three demo users,
    and walks through exclusive checkout, history, review, restore, and deployment.
    Passwords are turned off on this throwaway server. Never do that on a real server.
.PARAMETER P4Bin
    Folder containing p4.exe and p4d.exe. Defaults to PATH and C:\Program Files\Perforce.
.PARAMETER Interactive
    Waits for Enter before each step.
.PARAMETER KeepRunning
    Leaves the server running afterwards so you can explore it with the P4Reports commands or P4V.
.EXAMPLE
    .\Invoke-P4Demo.ps1 -Interactive
#>
[CmdletBinding()]
param(
    [string]$P4Bin,
    [string]$DemoRoot = (Join-Path $env:TEMP ('p4-reports-demo-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))),
    [int]$Port = 1667,
    [switch]$Interactive,
    [switch]$KeepRunning
)
$ErrorActionPreference = 'Stop'

function Find-P4Tool([string]$Tool) {
    $candidates = @()
    if ($P4Bin) { $candidates += Join-Path $P4Bin "$Tool.exe" }
    $found = Get-Command $Tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { $candidates += $found.Source }
    $candidates += "C:\Program Files\Perforce\$Tool.exe", "C:\Program Files\Perforce\Server\$Tool.exe"
    foreach ($candidate in $candidates) { if (Test-Path -LiteralPath $candidate) { return $candidate } }
    throw "$Tool.exe was not found. Install the P4 server and client, or pass -P4Bin."
}

$p4 = Find-P4Tool 'p4'
$p4d = Find-P4Tool 'p4d'
$module = Join-Path $PSScriptRoot '..\scripts\P4Reports.psm1'
Import-Module $module -Force

$saved = @{}
$names = 'PATH', 'P4PORT', 'P4USER', 'P4CLIENT', 'P4PASSWD', 'P4TICKETS', 'P4CONFIG', 'P4ENVIRO', 'REPORT_EXPORTER', 'P4_REPORTS_DEPOT'
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }

function Step([string]$Title, [string]$Explanation) {
    $script:step++
    Write-Host ''
    Write-Host "=== Step $($script:step): $Title ===" -ForegroundColor Cyan
    Write-Host $Explanation
    if ($Interactive) { Read-Host 'Press Enter to run this step' | Out-Null }
}
function Use-User([string]$User) {
    $env:P4USER = $User; $env:P4CLIENT = "$User-ws"
    Write-Host "[$User]" -ForegroundColor Yellow -NoNewline; Write-Host ' ' -NoNewline
}
function Show($Data) { Write-Host ($Data | Format-Table -AutoSize -Wrap | Out-String -Width 160).Trim() }
function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw "Demo check failed: $Message" } }
function Expect-Refusal([scriptblock]$Action) {
    try { & $Action | Out-Null }
    catch { Write-Host "Refused: $($_.Exception.Message)" -ForegroundColor Red; return }
    throw 'Demo check failed: the action was expected to be refused.'
}
function Invoke-Admin([string[]]$Arguments, [string]$InputText) {
    & (Get-Module P4Reports) { param($a, $i) Invoke-P4 -Arguments $a -InputText $i } $Arguments $InputText
}
function New-DemoReport([string]$Path, [string[]]$Fields) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    # The first eight bytes are the signature real .rpt files start with.
    $header = [byte[]](0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0, 0, 0, 0, 10)
    $body = [Text.Encoding]::ASCII.GetBytes(($Fields -join "`n") + "`n")
    [IO.File]::WriteAllBytes($Path, [byte[]]($header + $body))
}
function Edit-DemoReport([string]$Path, [string]$Old, [string]$New) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $text = [Text.Encoding]::ASCII.GetString($bytes, 13, $bytes.Length - 13).Replace($Old, $New)
    New-DemoReport $Path @($text.TrimEnd("`n"))
}
function Get-Hash([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash }

$script:step = 0
$server = $null
try {
    $serverRoot = Join-Path $DemoRoot 'server'
    New-Item -ItemType Directory -Force -Path $serverRoot | Out-Null
    $env:PATH = (Split-Path -Parent $p4) + ';' + $env:PATH
    $env:P4PORT = "127.0.0.1:$Port"
    $env:P4USER = 'p4admin'
    $env:P4CLIENT = $null
    $env:P4PASSWD = $null
    $env:P4CONFIG = $null
    $env:P4TICKETS = Join-Path $DemoRoot 'tickets'
    $env:P4ENVIRO = Join-Path $DemoRoot 'enviro'
    $env:P4_REPORTS_DEPOT = 'reports'
    $env:REPORT_EXPORTER = Join-Path $PSScriptRoot 'DemoExporter.ps1'

    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) { throw "Port $Port is in use. Pass another -Port." }
    $server = Start-Process -FilePath $p4d -ArgumentList "-r `"$serverRoot`" -p $env:P4PORT -L `"$DemoRoot\p4d.log`" -C1" -WindowStyle Hidden -PassThru

    Step 'Set up the server' 'An administrator creates the reports depot, turns on exclusive checkout for .rpt files, and assigns roles.'
    for ($i = 0; $i -lt 20; $i++) {
        try { Invoke-Admin @('info') | Out-Null; break } catch { Start-Sleep -Milliseconds 500 }
    }
    # A new server requires an administrator password before anything else.
    $password = 'Demo-' + [guid]::NewGuid().ToString('N') + '-A1'
    $secret = Join-Path $DemoRoot 'setup.tmp'
    try {
        [IO.File]::WriteAllText($secret, "$password`r`n$password`r`n")
        cmd /c "`"$p4`" passwd < `"$secret`" > nul 2>&1"
        cmd /c "`"$p4`" login < `"$secret`" > nul 2>&1"
    }
    finally { Remove-Item -LiteralPath $secret -Force -ErrorAction SilentlyContinue }
    Invoke-Admin @('protect', '-i') "Protections:`n`tsuper user p4admin * //..." | Out-Null
    Invoke-Admin @('configure', 'set', 'security=0') | Out-Null
    foreach ($user in 'alice', 'bob', 'carol') {
        Invoke-Admin @('user', '-f', '-i') "User: $user`nEmail: $user@example.com`nFullName: $user" | Out-Null
    }
    Initialize-P4ReportDepot -Developers alice, bob -Reviewers carol
    Write-Host 'alice and bob are developers. carol is the reviewer.'

    foreach ($user in 'alice', 'bob', 'carol') {
        Use-User $user
        New-P4ReportWorkspace -Root (Join-Path $DemoRoot $user) -Name "$user-ws" | Out-Null
    }

    Step 'Import the reports' 'alice imports two reports. carol approves them as the first baseline.'
    $invoice = 'Finance/Invoice.rpt'
    $stock = 'Operations/Stock.rpt'
    New-DemoReport "$DemoRoot\source\Invoice.rpt" @('Formula[Total]: {Orders.Amount}', 'Parameter[CustomerId]: Number', 'Section[Footer]: Thank you')
    New-DemoReport "$DemoRoot\source\Stock.rpt" @('Formula[OnHand]: {Stock.Qty}', 'Section[Header]: Stock levels')
    $original = Get-Hash "$DemoRoot\source\Invoice.rpt"
    Use-User 'alice'
    Add-P4Report -Report $invoice -Source "$DemoRoot\source\Invoice.rpt"
    Use-User 'alice'
    Add-P4Report -Report $stock -Source "$DemoRoot\source\Stock.rpt"
    Use-User 'alice'
    $c1 = Submit-P4Report -Report $invoice, $stock -Ticket 'CR-100' -Description 'Import existing reports'
    Use-User 'carol'
    Approve-P4Report -Report $invoice, $stock -Changelist $c1 -Comment 'Initial baseline' | Out-Null

    Step 'Check out a report' 'Reports are read-only on disk. alice checks out the invoice, and the server records her as the only editor.'
    Use-User 'alice'
    $local = "$DemoRoot\alice\dev\Finance\Invoice.rpt"
    Assert (Get-Item $local).IsReadOnly 'report should be read-only before checkout'
    Write-Host "Read-only before checkout: $((Get-Item $local).IsReadOnly)"
    Use-User 'alice'
    $local = Lock-P4Report -Report $invoice
    Show (Get-P4ReportLock)

    Step 'A second developer is blocked' 'bob tries to check out the same report. The P4 server refuses, whichever client he uses.'
    Use-User 'bob'
    Expect-Refusal { Lock-P4Report -Report $invoice }
    Use-User 'bob'
    Write-Host 'Trying the raw command "p4 edit":'
    Invoke-Admin @('sync', '-q') | Out-Null
    $raw = & (Get-Module P4Reports) { Invoke-P4Raw @('edit', '//reports/dev/Finance/Invoice.rpt') }
    Write-Host ($raw.Output + $raw.Error).Trim() -ForegroundColor Red
    Assert (($raw.Output + $raw.Error) -match 'exclusive') 'the server should refuse the raw checkout'
    Assert (@(Get-P4ReportLock | Where-Object User -eq 'bob').Count -eq 0) 'bob must not hold the lock'
    Use-User 'bob'
    Lock-P4Report -Report $stock | Out-Null
    Write-Host 'bob can still work on a different report at the same time.'
    Use-User 'bob'
    Unlock-P4Report -Report $stock -Confirm:$false

    Step 'Edit and submit' 'alice changes a formula and submits with a ticket number. The lock is released automatically.'
    Edit-DemoReport $local '{Orders.Amount}' '{Orders.Amount} + {Orders.Tax}'
    Use-User 'alice'
    $c2 = Submit-P4Report -Report $invoice -Ticket 'CR-101' -Description 'Include tax in the invoice total'
    Assert (@(Get-P4ReportLock).Count -eq 0) 'lock should be released after submit'
    Show (Get-P4ReportHistory -Report $invoice | Select-Object Revision, Changelist, Action, User, Description)

    Step 'Developers cannot approve their own work' 'alice tries to promote her change to the approved area. The server denies it.'
    Use-User 'alice'
    Expect-Refusal { Approve-P4Report -Report $invoice -Changelist $c2 }
    Use-User 'alice'
    Write-Host 'Trying the raw command "p4 copy":'
    $raw = & (Get-Module P4Reports) { Invoke-P4Raw @('copy', '//reports/dev/Finance/Invoice.rpt', '//reports/main/Finance/Invoice.rpt') }
    Write-Host ($raw.Output + $raw.Error).Trim() -ForegroundColor Red
    Assert (($raw.Output + $raw.Error) -match 'permission') 'the server should refuse the raw promotion'

    Step 'Review and approve' 'carol sees what is waiting, compares the design, and approves it.'
    Show (Get-P4PendingApproval | Select-Object Report, Status, Changelist, Author, Description)
    Use-User 'carol'
    Write-Host 'Comparing the approved and pending versions:'
    Write-Host (Compare-P4Report -Report $invoice).Trim()
    Use-User 'carol'
    Approve-P4Report -Report $invoice -Changelist $c2 -Comment 'Totals match the test data' | Out-Null

    Step 'Deploy from a GitHub manifest' 'A manifest pins the approved changelist and checksums. It is committed to GitHub and deployed by the pipeline.'
    $manifest = Join-Path $DemoRoot 'reports-manifest.json'
    New-P4ReleaseManifest -Path $manifest
    Write-Host (Get-Content $manifest -Raw)
    Publish-P4Release -Manifest $manifest -TargetDir "$DemoRoot\report-server" -BackupDir "$DemoRoot\backups"
    Assert ((Get-Hash "$DemoRoot\report-server\Finance\Invoice.rpt") -eq (Get-Hash $local)) 'deployed file should match'

    Step 'The next developer starts from the latest version' 'bob never refreshed his workspace. Checking out still gives him the version alice submitted.'
    Use-User 'bob'
    $bobFile = Lock-P4Report -Report $invoice
    Assert ((Get-Hash $bobFile) -eq (Get-Hash $local)) 'bob should receive the latest version'

    Step 'Reject a change' 'bob submits a mistake. carol rejects it, and the report returns to the approved state.'
    Edit-DemoReport $bobFile 'Thank you' 'Oops'
    Use-User 'bob'
    Submit-P4Report -Report $invoice -Ticket 'CR-102' -Description 'Update footer' | Out-Null
    Use-User 'carol'
    Deny-P4Report -Report $invoice -Reason 'Wrong footer text' -Confirm:$false | Out-Null
    Assert (@(Get-P4PendingApproval).Count -eq 0) 'nothing should be pending after rejection'

    Step 'Restore an earlier version' 'alice restores revision 1. It becomes a new revision, and the history is kept.'
    Use-User 'alice'
    Restore-P4Report -Report $invoice -Revision 1
    Use-User 'alice'
    $c3 = Submit-P4Report -Report $invoice -Ticket 'CR-103' -Description 'Restore the original invoice'
    Assert ((Get-Hash $local) -eq $original) 'restored content should match revision 1'
    Use-User 'carol'
    Approve-P4Report -Report $invoice -Changelist $c3 -Comment 'Rollback confirmed' | Out-Null
    Show (Get-P4ReportHistory -Report $invoice | Select-Object Revision, Changelist, Action, User, Description)

    Step 'Audit' 'The audit confirms every report still requires exclusive checkout and every review file is current.'
    $problems = @(Test-P4ReportDepot)
    Assert ($problems.Count -eq 0) 'audit should be clean'
    Write-Host 'No problems found.' -ForegroundColor Green
    Write-Host "`nDemo completed. Files are in $DemoRoot" -ForegroundColor Green
}
finally {
    if ($server -and $KeepRunning -and -not $server.HasExited) {
        Write-Host "The demo server is still running at $env:P4PORT (process $($server.Id))."
        Write-Host "Users: alice, bob, carol. Workspaces: alice-ws, bob-ws, carol-ws."
        Write-Host "Stop it with: Stop-Process -Id $($server.Id)"
    }
    else {
        if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force }
        foreach ($n in $names) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    }
}
