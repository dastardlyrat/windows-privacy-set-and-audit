#requires -Version 5.1
<#
  SAFE TEST: staged plan evaluation only. No registry writes, host identity, or network.
  Run with Windows PowerShell 5.1: .\tests\Test-PrivacyCore.ps1
#>
[CmdletBinding()]
param()
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Core\PrivacySet.Core.ps1')
$rules=Get-PrivacyChangeRules -DistributionRoot $root
$controlCatalog=Get-Content -LiteralPath (Join-Path $root 'PrivacyControls.json') -Raw -Encoding UTF8|ConvertFrom-Json
$fakeControls=@()
foreach($row in @($controlCatalog.Controls)) {
    $fakeControls += [pscustomobject]@{
        Id=[string]$row.Id;Group=[string]$row.Group;Path=[string]$row.Path
        Name=[string]$row.Name;Status='ABSENT_VALUE';CurrentValue='SENTINEL_ABSENT';RegistryKind='SENTINEL_ABSENT'
    }
}
$fake=[pscustomobject]@{
    Schema='win11-privacy-audit.report.v1';ReadOnly=$true
    OS=[pscustomobject]@{Build=22631;UBR=7711;DisplayVersion='23H2';Caption='Synthetic Windows 11 Education'}
    Controls=$fakeControls;CapabilityConsentAggregates=@();ObservedPolicyNames=@();Services=@();Tasks=@()
}
$presets=Get-Content -LiteralPath (Join-Path $root 'PrivacyPresets.json') -Raw -Encoding UTF8|ConvertFrom-Json
foreach($preset in @($presets.Profiles)) {
    $plan=Get-PrivacySetStages -Report $fake -Rules $rules -Targets @($preset.Targets)
    if($plan.Stages.Count -lt 24 -or $plan.Stages.Count -gt 25) {throw "Unexpected count in preset $($preset.Id)"}
    if(@($plan.Stages|Where-Object {$_.Id -eq 'ai.recall.disable_snapshots'}).Count -gt 0) {
        throw 'Recall control staged on unsupported build.'
    }
}
$bad=@([pscustomobject]@{Id='general.advertising_id.policy';Target=349})
$rejected=$false
try {Get-PrivacySetStages -Report $fake -Rules $rules -Targets $bad|Out-Null} catch {$rejected=$true}
if(-not $rejected) {throw 'Disallowed target was not rejected.'}
$altered=($fake|ConvertTo-Json -Depth 9|ConvertFrom-Json)
$match=@($altered.Controls|Where-Object {$_.Id -eq 'general.advertising_id.policy'})[0]
$match.Path='HKLM:\SOFTWARE\Unknown'
$rejected=$false
try {Get-PrivacySetStages -Report $altered -Rules $rules -Targets @([pscustomobject]@{Id='general.advertising_id.policy';Target=1})|Out-Null} catch {$rejected=$true}
if(-not $rejected) {throw 'Modified registry path was not rejected.'}
Write-Host 'PASS: all five synthetic profiles; Recall build guard; invalid value and path rejection.'
Write-Host 'No Windows settings were read or written by this test.'
