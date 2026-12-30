# Helper commands for managing Crystal Reports templates in Perforce P4.
# Works in Windows PowerShell 5.1 and PowerShell 7.
#
# Layout inside the depot (default //reports):
#   //reports/dev/...   Developers edit and submit here. One editor per report.
#   //reports/main/...  Approved reports. Only reviewers can write here.

$ErrorActionPreference = 'Stop'

$script:Depot = if ($env:P4_REPORTS_DEPOT) { $env:P4_REPORTS_DEPOT.Trim('/') } else { 'reports' }
$script:TicketPattern = if ($env:P4_REPORTS_TICKET_PATTERN) { $env:P4_REPORTS_TICKET_PATTERN } else { '^[A-Za-z][A-Za-z0-9]*-\d+$' }

# ---------------------------------------------------------------- low level

function ConvertTo-NativeArgument([string]$Value) {
    if ($Value -and $Value -notmatch '[\s"]') { return $Value }
    $escaped = $Value -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    return '"' + $escaped + '"'
}

function Invoke-P4Raw {
    param([string[]]$Arguments, [string]$InputText)
    $p4 = Get-Command p4 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p4) { throw 'The p4 command was not found. Install the P4 command-line client and add it to PATH.' }

    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $p4.Source
    $info.Arguments = ($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
    $info.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $true
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $info.StandardOutputEncoding = $utf8
    $info.StandardErrorEncoding = $utf8

    # .NET Framework writes the console input encoding's byte order mark to redirected input.
    $previous = $null
    if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
        try { $previous = [Console]::InputEncoding; [Console]::InputEncoding = $utf8 } catch { $previous = $null }
    }
    try { $process = [System.Diagnostics.Process]::Start($info) }
    finally { if ($previous) { [Console]::InputEncoding = $previous } }
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    if ($InputText) {
        # Written as raw bytes so no byte order mark reaches the server.
        $bytes = $utf8.GetBytes($InputText + "`n")
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.BaseStream.Flush()
    }
    $process.StandardInput.Close()
    $process.WaitForExit()
    [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdout.Result; Error = $stderr.Result }
}

function Invoke-P4 {
    param([string[]]$Arguments, [string]$InputText)
    $result = Invoke-P4Raw -Arguments $Arguments -InputText $InputText
    if ($result.ExitCode -ne 0) { throw "p4 $($Arguments -join ' ') failed: $($result.Error)$($result.Output)".Trim() }
    return $result.Output
}

function Invoke-P4Json {
    # p4 often exits with 0 when it refuses an operation, so callers inspect the records.
    param([string[]]$Arguments)
    $result = Invoke-P4Raw -Arguments (@('-ztag', '-Mj') + $Arguments)
    $records = @(); $messages = @()
    foreach ($line in ($result.Output -split "`r?`n")) {
        if (-not $line.Trim()) { continue }
        $record = $line | ConvertFrom-Json
        if ($record.PSObject.Properties['data']) {
            if ($record.severity -ge 3) { throw "p4 $($Arguments -join ' ') failed: $($record.data)".Trim() }
            $messages += $record.data.Trim()
        }
        else { $records += $record }
    }
    if ($result.ExitCode -ne 0) { throw "p4 $($Arguments -join ' ') failed: $($result.Error) $($messages -join ' ')".Trim() }
    [pscustomobject]@{ Records = $records; Messages = ($messages -join ' ') }
}

function Get-P4Records([string[]]$Arguments) { (Invoke-P4Json $Arguments).Records }

function ConvertFrom-P4Time($Seconds) { [DateTimeOffset]::FromUnixTimeSeconds([long]$Seconds).LocalDateTime }

function Get-DevPath([string]$Report) { "//$script:Depot/dev/$Report" }
function Get-MainPath([string]$Report) { "//$script:Depot/main/$Report" }

function Get-P4Stat([string]$Path) {
    Get-P4Records @('fstat', '-Ol', $Path) | Select-Object -First 1
}

function Test-P4Exists($Stat) { [bool]($Stat -and $Stat.headAction -and $Stat.headAction -notmatch 'delete') }

function Get-P4Context {
    $info = Get-P4Records @('info') | Select-Object -First 1
    if (-not $info.clientRoot) { throw "Workspace '$($info.clientName)' does not exist. Run New-P4ReportWorkspace or set P4CLIENT." }
    $info
}

function Resolve-ReportName([string]$Report) {
    # Accepts Finance/Invoice.rpt, Finance\Invoice.rpt, a depot path, or a local path.
    $name = $Report -replace '\\', '/'
    $prefix = "//$script:Depot/"
    if ($name.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        $name = $name.Substring($prefix.Length) -replace '^(dev|main)/', ''
    }
    elseif ([IO.Path]::IsPathRooted($Report)) {
        $where = Get-P4Records @('where', $Report) | Select-Object -First 1
        if (-not $where) { throw "$Report is outside the current workspace." }
        return Resolve-ReportName $where.depotFile
    }
    else { $name = $name -replace '^(\./)?dev/', '' }
    if ($name -notmatch '\.rpt$') { throw "$Report is not a .rpt file." }
    if ($name -match '[#@%*]|\.\.\.|(^|/)\.\.(/|$)') { throw "Report paths cannot contain # @ % * or '..'." }
    $name
}

function Get-LocalPath([string]$DepotPath) {
    $where = Get-P4Records @('where', $DepotPath) | Select-Object -First 1
    if (-not $where) { throw "$DepotPath is not mapped in the current workspace." }
    $where.path
}

function Assert-Ticket([string]$Ticket) {
    if ($Ticket -notmatch $script:TicketPattern) { throw "Ticket '$Ticket' does not match $script:TicketPattern (for example CR-1234)." }
}

function Submit-P4Files([string[]]$Paths, [string]$Description) {
    $context = Get-P4Context
    $body = ($Description -split "`r?`n" | ForEach-Object { "`t$_" }) -join "`n"
    $files = ($Paths | ForEach-Object { "`t$_" }) -join "`n"
    $spec = "Change: new`nClient: $($context.clientName)`nUser: $($context.userName)`nStatus: new`nDescription:`n$body`nFiles:`n$files"
    $created = Invoke-P4 -Arguments @('change', '-i') -InputText $spec
    if ($created -notmatch 'Change (\d+) created') { throw "Could not create a changelist: $created" }
    $change = $Matches[1]
    try {
        $result = Invoke-P4Json @('submit', '-c', $change)
        $done = $result.Records | Where-Object { $_.submittedChange } | Select-Object -First 1
        if (-not $done) { throw "Submit failed: $($result.Messages)" }
        return [int]$done.submittedChange
    }
    catch {
        # Put the files back so the developer keeps the lock and the work.
        Invoke-P4Raw -Arguments (@('reopen', '-c', 'default') + $Paths) | Out-Null
        Invoke-P4Raw -Arguments @('change', '-d', $change) | Out-Null
        throw
    }
}

function Save-P4File([string]$Spec, [string]$Destination) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
    Invoke-P4 @('print', '-q', '-o', $Destination, $Spec) | Out-Null
    if (-not (Test-Path -LiteralPath $Destination)) { throw "Could not download $Spec." }
    (Get-Item -LiteralPath $Destination).IsReadOnly = $false
}

function Get-ReportPair([string]$Report) { @((Get-DevPath $Report), ((Get-DevPath $Report) + '.def.txt')) }

function Assert-NotHeldByOther($Stat, [string]$Report) {
    if ($Stat -and $Stat.otherOpen) { throw "$Report is checked out by $($Stat.otherOpen0). Wait until it is submitted or released." }
}

function Open-P4File([string]$Action, [string]$Path, [string]$Report) {
    $result = Invoke-P4Json @($Action, $Path)
    if (-not $result.Records) {
        Assert-NotHeldByOther (Get-P4Stat $Path) $Report
        throw "Could not $Action ${Report}: $($result.Messages)"
    }
}

function Get-Exporter([string]$Exporter) {
    if (-not $Exporter) { $Exporter = $env:REPORT_EXPORTER }
    if ($Exporter -and -not (Test-Path -LiteralPath $Exporter)) { throw "Exporter not found at $Exporter." }
    $Exporter
}

function Update-Definition([string]$Report, [string]$Exporter) {
    # Returns the depot path of the review file when one was written.
    $dev = Get-DevPath $Report
    $local = Get-LocalPath $dev
    $definition = "$dev.def.txt"
    $stat = Get-P4Stat $definition
    if (-not $Exporter) {
        if (Test-P4Exists $stat) { throw "$Report has a review file. Set REPORT_EXPORTER so it can be regenerated." }
        return
    }
    if ((Test-P4Exists $stat) -and -not $stat.action) { Open-P4File 'edit' $definition $Report }
    $target = "$local.def.txt"
    if (Test-Path -LiteralPath $target) { (Get-Item -LiteralPath $target).IsReadOnly = $false }
    if ($Exporter -like '*.ps1') { & $Exporter $local $target }
    else {
        $output = & $Exporter $local $target 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Export failed for $Report (exit $LASTEXITCODE): $output" }
    }
    if (-not (Test-P4Exists $stat) -and -not $stat.action) { Open-P4File 'add' $definition $Report }
    $definition
}

function Assert-CanApprove {
    $perm = (Get-P4Records @('protects', '-m', (Get-MainPath '...')) | Select-Object -First 1).permMax
    if ($perm -notin 'write', 'admin', 'super') { throw "Only reviewers can approve reports (your access to $(Get-MainPath '...') is '$perm')." }
}

# ---------------------------------------------------------------- setup

function Initialize-P4ReportDepot {
    <#
    .SYNOPSIS
        Creates the reports depot, the exclusive-checkout typemap, groups, and permissions.
        Safe to run again. Requires a P4 superuser.
    #>
    [CmdletBinding()]
    param(
        [string[]]$Developers = @(),
        [string[]]$Reviewers = @(),
        [string[]]$Deployers = @()
    )
    $depot = $script:Depot
    $user = (Get-P4Records @('info') | Select-Object -First 1).userName

    if (-not (Get-P4Records @('depots') | Where-Object { $_.name -eq $depot })) {
        Invoke-P4 -Arguments @('depot', '-i') -InputText "Depot: $depot`nOwner: $user`nDescription:`n`tCrystal Reports templates`nType: local`nMap: $depot/..." | Out-Null
        Write-Host "Created depot //$depot"
    }

    $wanted = @(
        "binary+l //$depot/....rpt", "binary+l //$depot/....RPT",
        "text+l //$depot/....rpt.def.txt", "text+l //$depot/....RPT.def.txt"
    )
    $existing = @(Get-SpecLines 'typemap' 'TypeMap')
    $missing = @($wanted | Where-Object { $existing -notcontains $_ })
    if ($missing) {
        $lines = (($existing + $missing) | ForEach-Object { "`t$_" }) -join "`n"
        Invoke-P4 -Arguments @('typemap', '-i') -InputText "TypeMap:`n$lines" | Out-Null
        Write-Host 'Enabled exclusive checkout for .rpt files'
    }

    $groups = [ordered]@{ 'report-developers' = $Developers; 'report-reviewers' = $Reviewers; 'report-deployers' = $Deployers }
    foreach ($group in $groups.Keys) {
        $members = @(Get-SpecLines $group 'Users' 'group')
        $members = @(($members + @($groups[$group])) | Where-Object { $_ } | Select-Object -Unique)
        $spec = (Invoke-P4 @('group', '-o', $group)) -split "`r?`n"
        $kept = @(); $inUsers = $false
        foreach ($line in $spec) {
            if ($line -match '^Users:') { $inUsers = $true; continue }
            if ($inUsers -and $line -match '^\S') { $inUsers = $false }
            if (-not $inUsers -and $line -notmatch '^#') { $kept += $line }
        }
        $text = ($kept -join "`n").TrimEnd() + "`nUsers:`n" + (($members | ForEach-Object { "`t$_" }) -join "`n")
        Invoke-P4 -Arguments @('group', '-i') -InputText $text | Out-Null
    }

    # Inserted first so that existing administrator entries stay last.
    $rules = @(
        "read group report-developers * //$depot/...",
        "write group report-developers * //$depot/dev/...",
        "write group report-reviewers * //$depot/...",
        "read group report-deployers * //$depot/main/..."
    )
    $current = @(Get-SpecLines 'protect' 'Protections')
    $missing = @($rules | Where-Object { $current -notcontains $_ })
    if ($missing) {
        $lines = (($missing + $current) | ForEach-Object { "`t$_" }) -join "`n"
        Invoke-P4 -Arguments @('protect', '-i') -InputText "Protections:`n$lines" | Out-Null
        Write-Host 'Added permissions for developers, reviewers, and deployers'
    }
    $broad = @($current | Where-Object { $_ -match '^(write|open|admin)\s+user\s+\*\s+\S+\s+//\.\.\.' })
    if ($broad) { Write-Warning "The protections table still contains '$($broad -join '; ')'. Remove it, or every user can write to //$depot/main." }
}

function Get-SpecLines([string]$Name, [string]$Field, [string]$Command) {
    $arguments = if ($Command) { @($Command, '-o', $Name) } else { @($Name, '-o') }
    $inside = $false
    foreach ($line in ((Invoke-P4 $arguments) -split "`r?`n")) {
        if ($line -match "^${Field}:") { $inside = $true; continue }
        if ($inside -and $line -match '^\S') { break }
        if ($inside -and $line.Trim()) { ($line.Trim() -replace '\s+', ' ') }
    }
}

function New-P4ReportWorkspace {
    <#
    .SYNOPSIS
        Creates a workspace for the current user and downloads the reports.
        The workspace root contains dev\ and main\ folders.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [string]$Name)
    $info = Get-P4Records @('info') | Select-Object -First 1
    if (-not $Name) { $Name = "$($info.userName)-$($info.clientHost)-$script:Depot" }
    $Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    $spec = "Client: $Name`nOwner: $($info.userName)`nRoot: $Root`n" +
        "Options: noallwrite noclobber nocompress locked nomodtime rmdir`n" +
        "SubmitOptions: submitunchanged`nLineEnd: local`nView:`n`t//$script:Depot/... //$Name/..."
    Invoke-P4 -Arguments @('client', '-i') -InputText $spec | Out-Null
    $env:P4CLIENT = $Name
    Invoke-P4Json @('sync', '-q') | Out-Null
    Write-Host "Workspace $Name is ready in $Root"
    $Name
}

# ---------------------------------------------------------------- developer

function Add-P4Report {
    <#
    .SYNOPSIS
        Adds a new report to //reports/dev. Pass -Source to copy a file into the workspace first.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report, [string]$Source, [string]$Exporter)
    $Report = Resolve-ReportName $Report
    $Exporter = Get-Exporter $Exporter
    $dev = Get-DevPath $Report
    $stat = Get-P4Stat $dev
    if (Test-P4Exists $stat) { throw "$Report already exists. Use Lock-P4Report to edit it." }
    Assert-NotHeldByOther $stat $Report
    $local = Get-LocalPath $dev
    if ($stat -and -not $stat.action) { Invoke-P4Json (@('sync', '-q') + (Get-ReportPair $Report)) | Out-Null }
    if ($Source) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $local) | Out-Null
        Copy-Item -LiteralPath $Source -Destination $local -Force
        (Get-Item -LiteralPath $local).IsReadOnly = $false
    }
    if (-not (Test-Path -LiteralPath $local)) { throw "Save the new report at $local first, or pass -Source." }
    if (-not $stat.action) { Open-P4File 'add' $dev $Report }
    try {
        Invoke-P4 @('reopen', '-t', 'binary+l', $dev) | Out-Null
        Update-Definition $Report $Exporter | Out-Null
    }
    catch {
        Invoke-P4Raw (@('revert') + (Get-ReportPair $Report)) | Out-Null
        throw
    }
    Write-Host "$Report is staged. Run Submit-P4Report to check it in."
}

function Lock-P4Report {
    <#
    .SYNOPSIS
        Downloads the latest version of a report and checks it out exclusively.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report)
    $Report = Resolve-ReportName $Report
    $pair = Get-ReportPair $Report
    $stat = Get-P4Stat $pair[0]
    if (-not (Test-P4Exists $stat)) { throw "$Report does not exist in $(Get-DevPath '')." }
    if ($stat.action) { Write-Host "$Report is already checked out by you."; return $stat.clientFile }
    Assert-NotHeldByOther $stat $Report

    Invoke-P4Json (@('sync', '-q') + $pair) | Out-Null
    Open-P4File 'edit' $pair[0] $Report
    try {
        # Someone may have submitted between the sync and the checkout.
        $stat = Get-P4Stat $pair[0]
        if ($stat.haveRev -ne $stat.headRev) { throw "$Report changed while it was being checked out. Try again." }
        if ($stat.type -notmatch '\+.*l') {
            Invoke-P4 @('reopen', '-t', 'binary+l', $pair[0]) | Out-Null
            Write-Warning "$Report was not marked for exclusive checkout. The setting is restored when you submit."
        }
        if (Test-P4Exists (Get-P4Stat $pair[1])) { Open-P4File 'edit' $pair[1] $Report }
    }
    catch {
        Invoke-P4Raw (@('revert') + $pair) | Out-Null
        throw
    }
    Write-Host "$Report (revision $($stat.headRev)) is checked out exclusively by you."
    $stat.clientFile
}

function Unlock-P4Report {
    <#
    .SYNOPSIS
        Discards local edits and releases the report.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][string]$Report)
    $Report = Resolve-ReportName $Report
    if ($PSCmdlet.ShouldProcess($Report, 'Discard local changes and release')) {
        $result = Invoke-P4Json (@('revert') + (Get-ReportPair $Report))
        if (-not $result.Records) { throw "$Report is not checked out by you." }
        Write-Host "$Report was released."
    }
}

function Submit-P4Report {
    <#
    .SYNOPSIS
        Checks one or more reports in to //reports/dev and releases their locks.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Report,
        [Parameter(Mandatory)][string]$Ticket,
        [Parameter(Mandatory)][string]$Description,
        [string]$Exporter
    )
    Assert-Ticket $Ticket
    $Exporter = Get-Exporter $Exporter
    $paths = @()
    foreach ($item in $Report) {
        $name = Resolve-ReportName $item
        $pair = Get-ReportPair $name
        $stat = Get-P4Stat $pair[0]
        if (-not $stat.action) { throw "$name is not checked out by you. Run Lock-P4Report first." }
        $paths += $pair[0]
        if ($stat.action -in 'add', 'edit') {
            $definition = Update-Definition $name $Exporter
            if ($definition) { $paths += $definition }
        }
        elseif ((Get-P4Stat $pair[1]).action) { $paths += $pair[1] }
    }
    $change = Submit-P4Files $paths "${Ticket}: $Description"
    Write-Host "Submitted changelist $change. It is now waiting for review."
    $change
}

function Remove-P4Report {
    <#
    .SYNOPSIS
        Marks a report for deletion. Submit-P4Report completes it.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][string]$Report)
    $Report = Resolve-ReportName $Report
    $pair = Get-ReportPair $Report
    $stat = Get-P4Stat $pair[0]
    if (-not (Test-P4Exists $stat)) { throw "$Report does not exist." }
    Assert-NotHeldByOther $stat $Report
    if ($PSCmdlet.ShouldProcess($Report, 'Mark for deletion')) {
        Invoke-P4Json (@('sync', '-q') + $pair) | Out-Null
        Open-P4File 'delete' $pair[0] $Report
        if (Test-P4Exists (Get-P4Stat $pair[1])) { Open-P4File 'delete' $pair[1] $Report }
        Write-Host "$Report is marked for deletion. Run Submit-P4Report to confirm."
    }
}

function Get-P4ReportLock {
    <#
    .SYNOPSIS
        Lists every report that is currently checked out.
    #>
    [CmdletBinding()]
    param()
    $prefix = Get-DevPath ''
    Get-P4Records @('opened', '-a', (Get-DevPath '...')) | Where-Object { $_.depotFile -match '\.rpt$' } | ForEach-Object {
        [pscustomobject]@{
            Report = $_.depotFile.Substring($prefix.Length); User = $_.user; Workspace = $_.client
            Action = $_.action; Revision = $_.rev
        }
    }
}

function Get-P4ReportHistory {
    <#
    .SYNOPSIS
        Shows the revision history of a report.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report, [switch]$Approved, [int]$Max = 20)
    $Report = Resolve-ReportName $Report
    $path = if ($Approved) { Get-MainPath $Report } else { Get-DevPath $Report }
    $log = Get-P4Records @('filelog', '-l', '-m', "$Max", $path) | Select-Object -First 1
    if (-not $log) { throw "No history found for $path." }
    for ($i = 0; $null -ne $log."rev$i"; $i++) {
        [pscustomobject]@{
            Revision = [int]$log."rev$i"; Changelist = [int]$log."change$i"; Action = $log."action$i"
            User = $log."user$i"; Date = ConvertFrom-P4Time $log."time$i"; Description = $log."desc$i".Trim()
        }
    }
}

function Get-P4ReportCopy {
    <#
    .SYNOPSIS
        Downloads a read-only copy of any revision for inspection, without checking it out.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report, [int]$Revision, [Parameter(Mandatory)][string]$Destination, [switch]$Approved)
    $Report = Resolve-ReportName $Report
    $path = if ($Approved) { Get-MainPath $Report } else { Get-DevPath $Report }
    if ($Revision) { $path = "$path#$Revision" }
    $Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    Save-P4File $path $Destination
    (Get-Item -LiteralPath $Destination).IsReadOnly = $true
    $Destination
}

function Undo-P4Pair([string]$Report, [int]$AfterChange, [int]$TargetRevision) {
    # Opens the report and its review file so that they return to an earlier state.
    $pair = Get-ReportPair $Report
    $stat = Get-P4Stat $pair[0]
    if ($stat.action) { throw "$Report is already checked out by you. Submit or release it first." }
    Assert-NotHeldByOther $stat $Report
    Invoke-P4Json (@('sync', '-q') + $pair) | Out-Null
    try {
        $ranges = @()
        if ($TargetRevision) {
            if ($TargetRevision -ge [int]$stat.headRev) { throw "$Report is already at revision $($stat.headRev)." }
            $target = Get-P4Stat "$($pair[0])#$TargetRevision"
            if (-not (Test-P4Exists $target)) { throw "Revision $TargetRevision of $Report is a deletion. Choose another revision." }
            $AfterChange = [int]$target.headChange
        }
        foreach ($path in $pair) {
            $head = Get-P4Stat $path
            if (-not $head -or [int]$head.headChange -le $AfterChange) { continue }
            $ranges += "$path@$($AfterChange + 1),@$($head.headChange)"
        }
        if (-not $ranges) { throw "$Report has no changes to undo." }
        foreach ($range in $ranges) {
            $result = Invoke-P4Json @('undo', $range)
            if (-not $result.Records) { throw "Could not restore ${Report}: $($result.Messages)" }
        }
    }
    catch {
        Invoke-P4Raw (@('revert') + $pair) | Out-Null
        throw
    }
}

function Restore-P4Report {
    <#
    .SYNOPSIS
        Restores an earlier revision as a new pending change. Submit-P4Report completes it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report, [Parameter(Mandatory)][int]$Revision)
    $Report = Resolve-ReportName $Report
    if (-not (Get-P4Stat (Get-DevPath $Report))) { throw "$Report does not exist." }
    Undo-P4Pair -Report $Report -TargetRevision $Revision
    Write-Host "$Report now has the content of revision $Revision. Run Submit-P4Report to save it as a new revision."
}

# ---------------------------------------------------------------- review

function Get-P4PendingApproval {
    <#
    .SYNOPSIS
        Lists reports in //reports/dev that differ from the approved copies in //reports/main.
    #>
    [CmdletBinding()]
    param()
    $devPrefix = Get-DevPath ''; $mainPrefix = Get-MainPath ''
    $seen = @{}
    foreach ($diff in (Get-P4Records @('diff2', '-q', (Get-MainPath '...'), (Get-DevPath '...')))) {
        $name = if ($diff.depotFile2) { $diff.depotFile2.Substring($devPrefix.Length) } else { $diff.depotFile.Substring($mainPrefix.Length) }
        $name = $name -replace '\.def\.txt$', ''
        if ($name -notmatch '\.rpt$' -or $seen[$name]) { continue }
        $seen[$name] = $true
        $dev = Get-P4Stat (Get-DevPath $name)
        $main = Get-P4Stat (Get-MainPath $name)
        $status = if (-not (Test-P4Exists $dev)) { 'Deleted' } elseif (-not (Test-P4Exists $main)) { 'Added' } else { 'Modified' }
        $last = Get-P4Records @('changes', '-m', '1', '-l', '-s', 'submitted', (Get-DevPath $name)) | Select-Object -First 1
        [pscustomobject]@{
            Report = $name; Status = $status; Changelist = [int]$last.change; Author = $last.user
            Date = ConvertFrom-P4Time $last.time; Description = $last.desc.Trim()
        }
    }
}

function Compare-P4Report {
    <#
    .SYNOPSIS
        Shows what changed between the approved report and the pending one.
        With -OutputDir, also downloads both .rpt files so they can be opened in Crystal Reports.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Report, [string]$OutputDir)
    $Report = Resolve-ReportName $Report
    $main = Get-MainPath $Report; $dev = Get-DevPath $Report
    $hasMain = Test-P4Exists (Get-P4Stat $main); $hasDev = Test-P4Exists (Get-P4Stat $dev)
    if ($OutputDir) {
        $OutputDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir)
        $leaf = Split-Path -Leaf $Report
        if ($hasMain) { Save-P4File $main (Join-Path $OutputDir "before\$leaf") }
        if ($hasDev) { Save-P4File $dev (Join-Path $OutputDir "after\$leaf") }
        Write-Host "Copies for inspection are in $OutputDir"
    }
    $mainDef = Test-P4Exists (Get-P4Stat "$main.def.txt"); $devDef = Test-P4Exists (Get-P4Stat "$dev.def.txt")
    if ($mainDef -and $devDef) { return Invoke-P4 @('diff2', '-du', "$main.def.txt", "$dev.def.txt") }
    if ($devDef) { return Invoke-P4 @('print', '-q', "$dev.def.txt") }
    if ($hasDev -and -not $hasMain) { return "$Report is new and has no review file. Use -OutputDir to inspect it." }
    if ($hasMain -and -not $hasDev) { return "$Report is marked for removal." }
    "$Report has no review file to compare. Use -OutputDir to inspect both versions."
}

function Get-P4Authors([string]$Report, [int]$UpTo) {
    # Everyone who changed the report in dev since it was last approved.
    $dev = Get-DevPath $Report; $main = Get-MainPath $Report
    $log = Get-P4Records @('filelog', "$dev@$UpTo") | Select-Object -First 1
    $authors = @()
    for ($i = 0; $log -and $null -ne $log."rev$i"; $i++) {
        $settled = $false
        for ($j = 0; $log."how$i,$j"; $j++) {
            # An earlier revision that was approved, or that a rejection reset to main.
            if ($log."file$i,$j" -eq $main -and $log."how$i,$j" -match '^(copy|branch|delete) (into|from)$') { $settled = $true }
        }
        if ($settled) { break }
        $authors += $log."user$i"
    }
    @($authors | Select-Object -Unique)
}

function Approve-P4Report {
    <#
    .SYNOPSIS
        Promotes reviewed reports from //reports/dev to //reports/main.
        -Changelist pins the exact state that was reviewed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Report,
        [Parameter(Mandatory)][int]$Changelist,
        [string]$Comment = 'Approved',
        [switch]$AllowSelfApproval
    )
    Assert-CanApprove
    $user = (Get-P4Context).userName
    $names = @($Report | ForEach-Object { Resolve-ReportName $_ })
    foreach ($name in $names) {
        $authors = Get-P4Authors $name $Changelist
        if (-not $AllowSelfApproval -and $authors -contains $user) {
            throw "$name includes your own changes. Another reviewer must approve it."
        }
    }
    $opened = @()
    try {
        foreach ($name in $names) {
            $copied = $false
            foreach ($suffix in '', '.def.txt') {
                $source = (Get-DevPath $name) + $suffix; $target = (Get-MainPath $name) + $suffix
                if (-not (Get-P4Stat "$source@$Changelist")) { continue }
                Invoke-P4Json @('sync', '-q', $target) | Out-Null
                $result = Invoke-P4Json @('copy', "$source@$Changelist", $target)
                if ($result.Records) { $opened += $target; $copied = $true }
                elseif ($result.Messages -notmatch 'up-to-date|no such file|no file') { throw "Could not approve ${name}: $($result.Messages)" }
            }
            if (-not $copied) { throw "$name has nothing to approve at changelist $Changelist." }
        }
        $change = Submit-P4Files $opened "Approved dev@$Changelist ($($names -join ', ')): $Comment"
    }
    catch {
        if ($opened) { Invoke-P4Raw (@('revert') + $opened) | Out-Null }
        throw
    }
    Write-Host "Approved in changelist $change."
    $change
}

function Deny-P4Report {
    <#
    .SYNOPSIS
        Rejects pending changes by returning //reports/dev to the last approved state.
        The rejected revisions stay in the history.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][string]$Report, [Parameter(Mandatory)][string]$Reason)
    Assert-CanApprove
    $Report = Resolve-ReportName $Report
    if (-not $PSCmdlet.ShouldProcess($Report, 'Reject pending changes')) { return }
    $pair = Get-ReportPair $Report
    $stat = Get-P4Stat $pair[0]
    if ($stat.action) { throw "$Report is already checked out by you." }
    Assert-NotHeldByOther $stat $Report
    Invoke-P4Json (@('sync', '-q') + $pair) | Out-Null
    $opened = @()
    try {
        foreach ($suffix in '', '.def.txt') {
            $dev = (Get-DevPath $Report) + $suffix; $main = (Get-MainPath $Report) + $suffix
            $hasDev = Test-P4Exists (Get-P4Stat $dev); $hasMain = Test-P4Exists (Get-P4Stat $main)
            if ($hasMain) { $result = Invoke-P4Json @('copy', $main, $dev) }
            elseif ($hasDev) { $result = Invoke-P4Json @('delete', $dev) }
            else { continue }
            if ($result.Records) { $opened += $dev }
            elseif ($result.Messages -notmatch 'up-to-date') { throw "Could not reject ${Report}: $($result.Messages)" }
        }
        if (-not $opened) { throw "$Report has no pending changes." }
        $change = Submit-P4Files $opened "Rejected ${Report}: $Reason"
    }
    catch {
        if ($opened) { Invoke-P4Raw (@('revert') + $opened) | Out-Null }
        throw
    }
    Write-Host "Rejected in changelist $change."
    $change
}

function Test-P4ReportDepot {
    <#
    .SYNOPSIS
        Audits the depot for reports that lost exclusive checkout or have a stale review file.
    #>
    [CmdletBinding()]
    param()
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("p4audit-" + [guid]::NewGuid())
    try {
        foreach ($file in (Get-P4Records @('files', '-e', "//$script:Depot/..."))) {
            if ($file.depotFile -notmatch '\.rpt$') { continue }
            if ($file.type -notmatch '^binary\+.*l') {
                [pscustomobject]@{ File = $file.depotFile; Problem = "File type is $($file.type); expected binary+l." }
            }
            if (Test-P4Exists (Get-P4Stat "$($file.depotFile).def.txt")) {
                Save-P4File $file.depotFile "$temp\r.rpt"
                $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$temp\r.rpt").Hash.ToLowerInvariant()
                $text = Invoke-P4 @('print', '-q', "$($file.depotFile).def.txt")
                if ($text -notmatch "(?m)^Source\.SHA256: $hash") {
                    [pscustomobject]@{ File = $file.depotFile; Problem = 'Review file does not match the report.' }
                }
            }
        }
    }
    finally { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } }
}

# ---------------------------------------------------------------- release

function Export-P4Release([string]$Root, [int]$Changelist, [string]$Destination) {
    $Root = $Root.TrimEnd('/') + '/'
    if ($Root -notmatch '^//[^/]+/main/$') { throw "Releases can only come from an approved //<depot>/main/ path, not $Root." }
    $files = @(Get-P4Records @('files', '-e', "$Root...@$Changelist") | Where-Object { $_.depotFile -match '\.rpt$' } | Sort-Object depotFile)
    if (-not $files) { throw "No approved reports found in $Root at changelist $Changelist." }
    foreach ($file in $files) {
        $relative = $file.depotFile.Substring($Root.Length)
        $local = Join-Path $Destination ($relative -replace '/', '\')
        Save-P4File "$($file.depotFile)#$($file.rev)" $local
        [pscustomobject]@{
            path = $relative; revision = [int]$file.rev
            sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $local).Hash.ToLowerInvariant()
        }
    }
}

function New-P4ReleaseManifest {
    <#
    .SYNOPSIS
        Writes a manifest that pins an approved P4 changelist. Commit it to GitHub.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [int]$Changelist)
    $root = Get-MainPath ''
    if (-not $Changelist) {
        $last = Get-P4Records @('changes', '-m', '1', '-s', 'submitted', "$root...") | Select-Object -First 1
        if (-not $last) { throw "No approved changes found in $root." }
        $Changelist = [int]$last.change
    }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("p4release-" + [guid]::NewGuid())
    try { $files = @(Export-P4Release $root $Changelist $temp) }
    finally { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } }
    $manifest = [ordered]@{ depotPath = $root; changelist = $Changelist; reports = $files }
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $json = (ConvertTo-Json -InputObject $manifest -Depth 5) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($Path, $json + "`n", (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Manifest for changelist $Changelist ($($files.Count) reports) written to $Path"
}

function Connect-P4Server {
    <#
    .SYNOPSIS
        Signs in for automation. The password is read from the P4_LOGIN_PASSWORD environment variable.
    #>
    [CmdletBinding()]
    param([string]$Fingerprint)
    # The pinned fingerprint is authoritative, so it replaces any cached one.
    if ($Fingerprint) { Invoke-P4 @('trust', '-f', '-i', $Fingerprint) | Out-Null }
    if (-not $env:P4_LOGIN_PASSWORD) { throw 'P4_LOGIN_PASSWORD is not set.' }
    $result = Invoke-P4Raw -Arguments @('login') -InputText $env:P4_LOGIN_PASSWORD
    if ($result.ExitCode -ne 0) { throw "P4 login failed: $($result.Error)".Trim() }
}

function Publish-P4Release {
    <#
    .SYNOPSIS
        Downloads the reports pinned in a manifest, verifies them, backs up the target, and deploys.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Manifest,
        [Parameter(Mandatory)][string]$TargetDir,
        [Parameter(Mandatory)][string]$BackupDir
    )
    $release = Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("p4release-" + [guid]::NewGuid())
    try {
        $actual = @{}
        foreach ($file in (Export-P4Release $release.depotPath ([int]$release.changelist) $temp)) { $actual[$file.path] = $file.sha256 }
        $expected = @($release.reports)
        if ($expected.Count -ne $actual.Count) { throw "Manifest lists $($expected.Count) reports but P4 has $($actual.Count)." }
        foreach ($file in $expected) {
            if ($actual[$file.path] -ne $file.sha256) { throw "Checksum mismatch for $($file.path)." }
        }

        New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
        $backup = Join-Path $BackupDir (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
        $null = robocopy $TargetDir $backup /E /R:2 /W:5 /NFL /NDL /NJH /NJS
        if ($LASTEXITCODE -ge 8) { throw "Backup failed ($LASTEXITCODE)." }
        $null = robocopy $temp $TargetDir *.rpt /MIR /R:2 /W:5 /NFL /NDL /NJH /NJS
        if ($LASTEXITCODE -ge 8) { throw "Deployment failed ($LASTEXITCODE). Restore from $backup." }
        [IO.File]::WriteAllText((Join-Path $TargetDir 'DEPLOYED_CHANGELIST.txt'), "$($release.depotPath)...@$($release.changelist)")
        $global:LASTEXITCODE = 0
        Write-Host "Deployed $($expected.Count) reports from changelist $($release.changelist) to $TargetDir"
    }
    finally { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } }
}

Export-ModuleMember -Function Initialize-P4ReportDepot, New-P4ReportWorkspace, Add-P4Report, Lock-P4Report,
    Unlock-P4Report, Submit-P4Report, Remove-P4Report, Get-P4ReportLock, Get-P4ReportHistory, Get-P4ReportCopy,
    Restore-P4Report, Get-P4PendingApproval, Compare-P4Report, Approve-P4Report, Deny-P4Report,
    Test-P4ReportDepot, New-P4ReleaseManifest, Connect-P4Server, Publish-P4Release
