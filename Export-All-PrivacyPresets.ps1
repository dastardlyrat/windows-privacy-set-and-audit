#requires -Version 5.1
<# Five-profile SET exporter. Planning only; no privacy settings are applied. #>
[CmdletBinding()]
param(
    [string]$ReportPath='',
    [string]$OutputDirectory=(Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\GeneratedPlans')
)
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
if([string]::IsNullOrWhiteSpace($ReportPath)) {
    $auditRoot=Join-Path $env:LOCALAPPDATA 'Win11PrivacyAudit'
    if(Test-Path -LiteralPath $auditRoot -PathType Container) {
        $latest=Get-ChildItem -LiteralPath $auditRoot -File -Filter 'PrivacyAudit.json' -Recurse -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if($null -ne $latest) {$ReportPath=$latest.FullName}
    }
}
if([string]::IsNullOrWhiteSpace($ReportPath)) {throw 'No report supplied or found; run AUDIT first.'}
foreach($name in @('Permissive','Casual','Nominal','Secure','Restrictive')) {
    $target=Join-Path $OutputDirectory ('Privacy-'+$name.ToLowerInvariant()+'.ps1')
    & (Join-Path $PSScriptRoot 'New-Win11PrivacySetPlan.ps1') -Profile $name -ReportPath $ReportPath -OutputPath $target
}
Write-Host 'All five profiles were generated. No Windows settings were modified.'
