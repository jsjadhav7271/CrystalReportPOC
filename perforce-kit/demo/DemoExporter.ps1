# Stand-in for ReportDefinitionExport.exe, used only by the demo.
# It reads the text lines stored in the demo's placeholder .rpt files.
# For real reports, point REPORT_EXPORTER at ReportDefinitionExport.exe.
param([string]$InputFile, [string]$OutputFile)

$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $InputFile).Hash.ToLowerInvariant()
$text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($InputFile))
$fields = [regex]::Matches($text, '(?m)^(?:Formula|Parameter|Section)\[[^\r\n]+') | ForEach-Object { $_.Value }
$lines = @('# Demonstration review file generated from a placeholder report.', "Source.SHA256: $hash") + @($fields)
[IO.File]::WriteAllText($OutputFile, ($lines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding $false))
