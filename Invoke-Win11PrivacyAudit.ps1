#requires -Version 5.1
<#
.SYNOPSIS
  Audit Windows 11 privacy settings; no configuration changes.
.DESCRIPTION
  Collects observed registry values, consent aggregates, policy-name inventory,
  services and tasks. OBSERVED does not guarantee effective privacy behavior.
  No app names, credential material, usage timestamps or network traffic recorded.
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$OutputDirectory = (Join-Path $env:LOCALAPPDATA ('Win11PrivacyAudit\Audit_' + (Get-Date -Format 'yyyyMMdd_HHmmss')))
)
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
if(-not [Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'Run using 64-bit Windows PowerShell 5.1.'
}
. (Join-Path $PSScriptRoot 'Core\PrivacyAudit.Core.ps1')
$catalogPath=Join-Path $PSScriptRoot 'PrivacyControls.json'
if(-not (Test-Path -LiteralPath $catalogPath -PathType Leaf)) {throw 'PrivacyControls.json missing.'}
$catalog=Get-Content -LiteralPath $catalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
if($catalog.Schema -ne 'win11-privacy-audit.catalog.v1') {throw 'Unsupported audit catalog.'}
$os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
$build=[int]$os.BuildNumber
if($build -lt 22000 -or $os.Caption -notmatch 'Windows 11') {throw 'Windows 11 is required.'}
$ubr='SENTINEL_UNRESOLVED';$displayVersion='SENTINEL_UNRESOLVED'
try {
    $key=Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
    if($key.GetValueNames() -contains 'UBR') {$ubr=[int]$key.GetValue('UBR')}
    if($key.GetValueNames() -contains 'DisplayVersion') {$displayVersion=[string]$key.GetValue('DisplayVersion')}
} catch { }

# Read-only collectors. No outputs are written until they have all completed.
$rows=@(Get-PrivacyAuditRows -Catalog $catalog -Build $build -Ubr $ubr)
$consents=@(Get-PrivacyConsentAggregates)
$policies=@(Get-PrivacyPolicyNames)
$services=@(Get-PrivacyServiceInventory)
$tasks=@(Get-PrivacyTaskInventory)

$base=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd([char[]]@('\','/'))
$destination=[IO.Path]::GetFullPath($OutputDirectory).TrimEnd([char[]]@('\','/'))
if($destination.Equals($base,[StringComparison]::OrdinalIgnoreCase) -or
   $destination.StartsWith(($base+'\'),[StringComparison]::OrdinalIgnoreCase)) {
    throw 'Private audit outputs must remain outside the public application folder.'
}
[void][IO.Directory]::CreateDirectory($destination)
$report=[ordered]@{
    Schema='win11-privacy-audit.report.v1';ReadOnly=$true
    GeneratedUtc=(Get-Date).ToUniversalTime().ToString('o')
    OS=[ordered]@{Caption=[string]$os.Caption;Build=$build;DisplayVersion=$displayVersion;UBR=$ubr}
    PrivacyLimits='Configuration observations are not proof of effective privacy, policy precedence, or network behavior.'
    Controls=$rows;CapabilityConsentAggregates=$consents;ObservedPolicyNames=$policies
    Services=$services;Tasks=$tasks
}
$reportPath=Join-Path $destination 'PrivacyAudit.json'
$report|ConvertTo-Json -Depth 9|Out-File -LiteralPath $reportPath -Encoding UTF8
$exports=@(
    @{Name='Controls.csv';Rows=$rows},
    @{Name='CapabilityConsentAggregates.csv';Rows=$consents},
    @{Name='PolicyNames.csv';Rows=$policies},
    @{Name='Services.csv';Rows=$services},
    @{Name='Tasks.csv';Rows=$tasks}
)
foreach($export in $exports) {
    @($export.Rows)|Export-Csv -LiteralPath (Join-Path $destination $export.Name) -NoTypeInformation -Encoding UTF8
}
[pscustomobject]@{
    OS=[string]$os.Caption;Build=$build;CuratedControls=$rows.Count
    ObservedControls=@($rows|Where-Object Status -eq 'OBSERVED').Count
    CapabilityGroups=$consents.Count;ReportPath=$reportPath;ReadOnly=$true
}
