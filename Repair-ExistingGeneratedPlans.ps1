#requires -Version 5.1
<#
.SYNOPSIS
  Repair the confirmed PowerShell interpolation/parser defect in generated privacy plans.
.DESCRIPTION
  Preview-only by default. With -Fix, creates a per-file backup then changes exactly
  one known faulty warning line. Does not run scripts or modify Windows settings.
.EXAMPLE
  .\Repair-ExistingGeneratedPlans.ps1
.EXAMPLE
  .\Repair-ExistingGeneratedPlans.ps1 -Fix
.EXAMPLE
  .\Repair-ExistingGeneratedPlans.ps1 -Path 'C:\path\to\PrivacyPlan_....ps1' -Fix
#>
[CmdletBinding()]
param(
    [string]$Directory=(Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\GeneratedPlans'),
    [string]$Path='',
    [switch]$Fix
)
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
$old='Write-Warning "SKIP $id: current value differs from applied value."'
$new='Write-Warning "SKIP ${id}: current value differs from applied value."'
$files=@()
if(-not [string]::IsNullOrWhiteSpace($Path)) {
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)) {throw 'Specified generated plan file not found.'}
    $files=@(Get-Item -LiteralPath $Path -ErrorAction Stop)
} else {
    if(-not (Test-Path -LiteralPath $Directory -PathType Container)) {throw 'Generated plans folder not found. Specify -Path for an exported script.'}
    $files=@(Get-ChildItem -LiteralPath $Directory -File -Filter '*.ps1' |
        Where-Object {$_.Name -like 'PrivacyPlan_*.ps1' -or $_.Name -like 'Privacy-*.ps1'})
}
if($files.Count -eq 0) {Write-Host 'No generated plans found.';return}
$affected=0
foreach($f in $files) {
    $contents=Get-Content -LiteralPath $f.FullName -Encoding UTF8 -Raw -ErrorAction Stop
    if(-not $contents.Contains("`$planEncoded = '")) {
        Write-Warning ('SKIP non-plan file: {0}' -f $f.FullName)
        continue
    }
    $matches=([regex]::Matches($contents,[regex]::Escape($old))).Count
    if($matches -eq 0) {Write-Host ('UNCHANGED (already fixed or unaffected): {0}' -f $f.FullName);continue}
    if($matches -ne 1) {Write-Warning ('SKIP unexpected duplicate faulty line: {0}' -f $f.FullName);continue}
    $replacement=$contents.Replace($old,$new)
    $parserTokens=$null; $parserErrors=$null
    [void][System.Management.Automation.Language.Parser]::ParseInput($replacement,[ref]$parserTokens,[ref]$parserErrors)
    if($null -ne $parserErrors -and $parserErrors.Count -gt 0) {
        Write-Warning ('SKIP script with further syntax errors after repair: {0}' -f $f.FullName)
        continue
    }
    $affected++
    if(-not $Fix) {Write-Host ('WOULD REPAIR: {0}' -f $f.FullName);continue}
    $backup=$f.FullName+'.before-parser-fix-'+[guid]::NewGuid().ToString('N')+'.bak'
    Copy-Item -LiteralPath $f.FullName -Destination $backup -ErrorAction Stop
    $temp=Join-Path $f.DirectoryName ('.'+$f.Name+'.fix-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try {
        [IO.File]::WriteAllText($temp,$replacement,[Text.UTF8Encoding]::new($true))
        if(-not (Test-Path -LiteralPath $backup -PathType Leaf)) {throw 'Backup creation could not be verified.'}
        Move-Item -LiteralPath $temp -Destination $f.FullName -Force -ErrorAction Stop
        Write-Host ('REPAIRED: {0}' -f $f.FullName)
        Write-Host ('BACKUP:   {0}' -f $backup)
    } finally {
        if(Test-Path -LiteralPath $temp -PathType Leaf) {Remove-Item -LiteralPath $temp -Force}
    }
}
if(-not $Fix) {Write-Host ('PREVIEW ONLY: {0} repairable plan(s). Rerun with -Fix after review.' -f $affected)}
else {Write-Host ('Repair operation finished; {0} applicable plan(s). No Windows settings applied.' -f $affected)}
