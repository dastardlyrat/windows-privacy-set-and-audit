#requires -Version 5.1
<#
.SYNOPSIS
  SET: export a single verified privacy profile as a self-contained script.
.DESCRIPTION
  Planning/export ONLY, no Windows configuration writes. Generated script
  previews by default and requires explicit -Apply and confirmation to write.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('Permissive','Casual','Nominal','Secure','Restrictive')]
    [string]$Profile,
    [Parameter(Mandatory=$true)][string]$ReportPath,
    [string]$OutputPath=''
)
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
if(-not [Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'Plan export requires 64-bit Windows PowerShell.'
}
. (Join-Path $PSScriptRoot 'Core\PrivacySet.Core.ps1')
$report=Get-Content -LiteralPath $ReportPath -Raw -Encoding UTF8 | ConvertFrom-Json
$rules=Get-PrivacyChangeRules -DistributionRoot $PSScriptRoot
$presets=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'PrivacyPresets.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if($presets.Schema -ne 'win11-privacy-presets.v1') {throw 'Unsupported preset schema.'}
$selection=@($presets.Profiles|Where-Object {[string]$_.Id -eq $Profile.ToLowerInvariant()})
if($selection.Count -ne 1) {throw 'Preset not found or ambiguous.'}
$stages=Get-PrivacySetStages -Report $report -Rules $rules -Targets @($selection[0].Targets)
if($stages.Stages.Count -eq 0) {throw 'No applicable, resolvable controls in this preset.'}
$json=New-PrivacySetPlanJson -Report $report -Rules $rules -Stages @($stages.Stages)
if([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath=Join-Path (Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\GeneratedPlans') ('Privacy-'+$Profile.ToLowerInvariant()+'.ps1')
}
$written=Export-PrivacySetScript -PlanJson $json -OutputPath $OutputPath -DistributionRoot $PSScriptRoot
Write-Host ('SET: Generated {0} verified target(s): {1}' -f $stages.Stages.Count,$written)
foreach($reason in @($stages.Skipped)) {Write-Host ('SKIPPED '+$reason)}
Write-Host 'No Windows settings changed. Run the script without arguments to preview, then -Apply only after review.'
[pscustomobject]@{ScriptPath=$written;Profile=$Profile;Items=$stages.Stages.Count;Skipped=$stages.Skipped.Count;Executed=$false}
