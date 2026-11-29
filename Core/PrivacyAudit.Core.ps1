#requires -Version 5.1
<#
  PrivacyAudit.Core.ps1 — READ ONLY. Reusable collectors for Windows 11.
  Requires a 64-bit Windows PowerShell host. Never invoked by Set engine.
  Any registry, service, or task observations may be incomplete or overridden.
#>
Set-StrictMode -Version 2.0

function Get-RegistryObservation {
  param([string]$Path, [string]$Name)
  $r = [ordered]@{Status='SENTINEL_UNRESOLVED';Kind='SENTINEL_UNRESOLVED';Value='SENTINEL_UNRESOLVED'}
  try {
    if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) {
      $r.Status = 'ABSENT_KEY'; $r.Kind='SENTINEL_ABSENT'; $r.Value='SENTINEL_ABSENT'
      return [pscustomobject]$r
    }
    $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($key.GetValueNames() -notcontains $Name) {
      $r.Status = 'ABSENT_VALUE'; $r.Kind='SENTINEL_ABSENT'; $r.Value='SENTINEL_ABSENT'
      return [pscustomobject]$r
    }
    $kind = [string]$key.GetValueKind($Name)
    $raw = $key.GetValue($Name,'SENTINEL_UNRESOLVED', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $r.Kind = $kind
    if ($kind -in @('DWord','QWord')) { $r.Value = [string]$raw }
    elseif ($kind -in @('String','ExpandString')) {
      # Only curated settings are collected; suppress unusually long strings.
      if ([string]$raw -and ([string]$raw).Length -le 150) { $r.Value=[string]$raw }
      else { $r.Value='SENTINEL_STRING_SUPPRESSED' }
    }
    else { $r.Value = 'SENTINEL_NONSCALAR_SUPPRESSED' }
    $r.Status = 'OBSERVED'
  } catch {
    $r.Status = 'READ_ERROR'; $r.Kind='SENTINEL_UNREADABLE'; $r.Value='SENTINEL_UNREADABLE'
  }
  return [pscustomobject]$r
}

$rows = New-Object 'System.Collections.Generic.List[object]'
foreach ($item in @($catalog.Controls)) {
  if ($build -lt [int]$item.MinBuild) {
    $obs = [pscustomobject]@{Status='NOT_APPLICABLE_BUILD';Kind='SENTINEL_NOT_APPLICABLE';Value='SENTINEL_NOT_APPLICABLE'}
  } elseif (($build -eq [int]$item.MinBuild) -and ($item.PSObject.Properties.Name -contains 'MinUbr') -and ($ubr -is [int]) -and ($ubr -lt [int]$item.MinUbr)) {
    $obs = [pscustomobject]@{Status='NOT_APPLICABLE_PATCH';Kind='SENTINEL_NOT_APPLICABLE';Value='SENTINEL_NOT_APPLICABLE'}
  } elseif (($build -eq [int]$item.MinBuild) -and ($item.PSObject.Properties.Name -contains 'MinUbr') -and ($ubr -isnot [int])) {
    $obs = [pscustomobject]@{Status='UNKNOWN_PATCH_APPLICABILITY';Kind='SENTINEL_UNRESOLVED';Value='SENTINEL_UNRESOLVED'}
  } else {
    $obs = Get-RegistryObservation -Path $item.Path -Name $item.Name
  }
  $rows.Add([pscustomobject][ordered]@{
    Id=$item.Id;Group=$item.Group;Scope=$item.Scope;Status=$obs.Status
    CurrentValue=$obs.Value;RegistryKind=$obs.Kind;Path=$item.Path;Name=$item.Name
    Evidence=$item.Evidence;Semantics=$item.Semantics;Notes=$item.Notes
    Documentation=$item.Documentation
  })
}

function Get-ConsentState {
  param([string]$Path)
  $v = Get-RegistryObservation -Path $Path -Name 'Value'
  if ($v.Status -ne 'OBSERVED') { return 'SENTINEL_NOT_RECORDED' }
  switch -Regex ([string]$v.Value) {
    '^Allow$' { return 'Allow' }
    '^Deny$'  { return 'Deny' }
    default   { return 'Other' }
  }
}

function Get-PrivacyAuditRows {
    param($Catalog,[int]$Build,$Ubr)
$rows = New-Object 'System.Collections.Generic.List[object]'
foreach ($item in @($catalog.Controls)) {
  if ($build -lt [int]$item.MinBuild) {
    $obs = [pscustomobject]@{Status='NOT_APPLICABLE_BUILD';Kind='SENTINEL_NOT_APPLICABLE';Value='SENTINEL_NOT_APPLICABLE'}
  } elseif (($build -eq [int]$item.MinBuild) -and ($item.PSObject.Properties.Name -contains 'MinUbr') -and ($ubr -is [int]) -and ($ubr -lt [int]$item.MinUbr)) {
    $obs = [pscustomobject]@{Status='NOT_APPLICABLE_PATCH';Kind='SENTINEL_NOT_APPLICABLE';Value='SENTINEL_NOT_APPLICABLE'}
  } elseif (($build -eq [int]$item.MinBuild) -and ($item.PSObject.Properties.Name -contains 'MinUbr') -and ($ubr -isnot [int])) {
    $obs = [pscustomobject]@{Status='UNKNOWN_PATCH_APPLICABILITY';Kind='SENTINEL_UNRESOLVED';Value='SENTINEL_UNRESOLVED'}
  } else {
    $obs = Get-RegistryObservation -Path $item.Path -Name $item.Name
  }
  $rows.Add([pscustomobject][ordered]@{
    Id=$item.Id;Group=$item.Group;Scope=$item.Scope;Status=$obs.Status
    CurrentValue=$obs.Value;RegistryKind=$obs.Kind;Path=$item.Path;Name=$item.Name
    Evidence=$item.Evidence;Semantics=$item.Semantics;Notes=$item.Notes
    Documentation=$item.Documentation
  })
}

    return $rows.ToArray()
}

function Get-PrivacyConsentAggregates {
# Enumerate capabilities actually present, including unknown/new capability names.
# Never output package family names, desktop executable paths, or usage timestamps.
$consentSummary = New-Object 'System.Collections.Generic.List[object]'
foreach ($scope in @(
    [pscustomobject]@{Name='CurrentUser';Base='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'},
    [pscustomobject]@{Name='Device';Base='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'}
  )) {
  try {
    if (-not (Test-Path -LiteralPath $scope.Base -ErrorAction Stop)) {
      $consentSummary.Add([pscustomobject]@{Scope=$scope.Name;Capability='SENTINEL_ABSENT_STORE';Status='ABSENT_STORE';TopLevel='SENTINEL_ABSENT';EntriesWithValue=0;Allowed=0;Denied=0;Other=0;NodesScanned=0})
      continue
    }
    $capabilities = @(Get-ChildItem -LiteralPath $scope.Base -ErrorAction Stop)
  } catch {
    $consentSummary.Add([pscustomobject]@{Scope=$scope.Name;Capability='SENTINEL_UNREADABLE_STORE';Status='READ_ERROR';TopLevel='SENTINEL_UNREADABLE';EntriesWithValue=0;Allowed=0;Denied=0;Other=0;NodesScanned=0})
    continue
  }
  foreach ($cap in $capabilities) {
    $allow=0; $deny=0; $other=0; $seen=0; $scanned=0; $scanStatus='OBSERVED'
    $top = Get-ConsentState -Path $cap.PSPath
    $queue = New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue([pscustomobject]@{Path=$cap.PSPath;Depth=0})
    # Fixed upper bound protects against an unexpectedly large registry tree.
    while ($queue.Count -gt 0 -and $scanned -lt 12000) {
      $node = $queue.Dequeue(); $scanned++
      if ($node.Depth -gt 0) {
        $s = Get-ConsentState -Path $node.Path
        if ($s -ne 'SENTINEL_NOT_RECORDED') {
          $seen++
          switch ($s) {
            'Allow' { $allow++ }
            'Deny' { $deny++ }
            default { $other++ }
          }
        }
      }
      if ($node.Depth -lt 8) {
        try {
          foreach ($child in @(Get-ChildItem -LiteralPath $node.Path -ErrorAction Stop)) {
            $queue.Enqueue([pscustomobject]@{Path=$child.PSPath;Depth=($node.Depth+1)})
          }
        } catch { $scanStatus='PARTIAL_READ_ERROR' }
      }
    }
    if ($queue.Count -gt 0) { $scanStatus='PARTIAL_SCAN_LIMIT' }
    $consentSummary.Add([pscustomobject][ordered]@{
      Scope=$scope.Name;Capability=$cap.PSChildName;Status=$scanStatus;TopLevel=$top
      EntriesWithValue=$seen;Allowed=$allow;Denied=$deny;Other=$other;NodesScanned=$scanned
    })
  }
}

    return $consentSummary.ToArray()
}

function Get-PrivacyPolicyNames {
# Observe policy names without revealing free-form policy data or package lists.
$policyInventory = New-Object 'System.Collections.Generic.List[object]'
foreach ($path in @(
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy',
    'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Privacy',
    'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Experience',
    'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\System',
    'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\WindowsAI',
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
  )) {
  try {
    if (-not (Test-Path -LiteralPath $path -ErrorAction Stop)) {
      $policyInventory.Add([pscustomobject]@{RegistryPath=$path;Name='SENTINEL_ABSENT_KEY';Status='ABSENT_KEY';Value='SENTINEL_ABSENT'})
      continue
    }
    $key=Get-Item -LiteralPath $path -ErrorAction Stop
    foreach ($name in @($key.GetValueNames())) {
      if ($name -match '^(PSPath|PSParentPath|PSChildName|PSDrive|PSProvider)$') { continue }
      $kind = [string]$key.GetValueKind($name)
      $val='SENTINEL_VALUE_SUPPRESSED'
      if ($kind -in @('DWord','QWord')) { $val = [string]$key.GetValue($name) }
      $policyInventory.Add([pscustomobject]@{RegistryPath=$path;Name=$name;Status='OBSERVED';Value=$val})
    }
  } catch {
    $policyInventory.Add([pscustomobject]@{RegistryPath=$path;Name='SENTINEL_UNREADABLE';Status='READ_ERROR';Value='SENTINEL_UNREADABLE'})
  }
}

    return $policyInventory.ToArray()
}

function Get-PrivacyServiceInventory {
$services = New-Object 'System.Collections.Generic.List[object]'
$serviceNames = @(
  'DiagTrack','dmwappushservice','WerSvc','DoSvc','lfsvc','camsvc',
  'SensorService','SensorDataService','WSearch','CDPSvc','OneSyncSvc',
  'WinDefend','WdNisSvc','SecurityHealthService','BFE','mpssvc',
  'WpnService','MapsBroker','WaaSMedicSvc','UsoSvc','wuauserv','BITS',
  'RemoteRegistry','TermService','Spooler','FrameServer'
)
foreach ($name in $serviceNames) {
  try {
    if ($name -eq 'OneSyncSvc') {
      # Per-user services are suffixed by Windows; the unsuffixed template
      # is not the actual instance and must not be called absent.
      $found = @(Get-CimInstance Win32_Service -Filter "Name LIKE 'OneSyncSvc%'" -ErrorAction Stop |
        Where-Object { $_.Name -eq $name -or $_.Name -like 'OneSyncSvc_*' })
    } else {
      $found = @(Get-CimInstance Win32_Service -Filter "Name='$name'" -ErrorAction Stop)
    }
    if ($found.Count -eq 0) {
      $services.Add([pscustomobject]@{Name=$name;Status='ABSENT';State='SENTINEL_NOT_INSTALLED';StartMode='SENTINEL_NOT_INSTALLED'})
    } else {
      foreach ($s in $found) {
        $services.Add([pscustomobject]@{Name=$s.Name;Status='OBSERVED';State=[string]$s.State;StartMode=[string]$s.StartMode})
      }
    }
  } catch {
    $services.Add([pscustomobject]@{Name=$name;Status='READ_ERROR';State='SENTINEL_UNREADABLE';StartMode='SENTINEL_UNREADABLE'})
  }
}

    return $services.ToArray()
}

function Get-PrivacyTaskInventory {
$taskNames = @(
  'Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
  'Microsoft\Windows\Application Experience\ProgramDataUpdater',
  'Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
  'Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
  'Microsoft\Windows\Feedback\Siuf\DmClient',
  'Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload',
  'Microsoft\Windows\Windows Error Reporting\QueueReporting',
  'Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
  'Microsoft\Windows\Maps\MapsUpdateTask'
)
$tasks = New-Object 'System.Collections.Generic.List[object]'
foreach ($taskFull in $taskNames) {
  $i = $taskFull.LastIndexOf('\')
  $taskPath = '\' + $taskFull.Substring(0,$i) + '\'
  $taskName = $taskFull.Substring($i+1)
  try {
    $hits=@(Get-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction Stop)
    if ($hits.Count -eq 0) {
      $tasks.Add([pscustomobject]@{Task=$taskFull;Status='ABSENT';State='SENTINEL_NOT_INSTALLED'})
    } else {
      foreach ($t in $hits) { $tasks.Add([pscustomobject]@{Task=$taskFull;Status='OBSERVED';State=[string]$t.State}) }
    }
  } catch {
    $tasks.Add([pscustomobject]@{Task=$taskFull;Status='NOT_FOUND_OR_UNAVAILABLE';State='SENTINEL_UNRESOLVED'})
  }
}

    return $tasks.ToArray()
}

