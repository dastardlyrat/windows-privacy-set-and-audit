#requires -Version 5.1
<#
  PrivacySet.Core.ps1 — plan construction and script export ONLY.
  Does not write to the registry, services, tasks, or policy providers.
  The generated standalone Win11-PrivacyPlanTemplate.ps1 is the separate
  guarded execution boundary and contains a fixed, executable allowlist.
#>
Set-StrictMode -Version 2.0

function Assert-PrivacyAuditReport {
    param([Parameter(Mandatory=$true)]$Report)
    if($null -eq $Report -or $Report.Schema -ne 'win11-privacy-audit.report.v1' -or
       $Report.ReadOnly -ne $true) {throw 'Expected a read-only win11-privacy-audit.report.v1 report.'}
    foreach($key in @('OS','Controls','CapabilityConsentAggregates','ObservedPolicyNames','Services','Tasks')) {
        if($Report.PSObject.Properties.Name -notcontains $key) {throw "Audit report lacks $key."}
    }
    if([int]$Report.OS.Build -lt 22000) {throw 'Audit report is not for Windows 11.'}
    $seen=@{}
    foreach($row in @($Report.Controls)) {
        $id=[string]$row.Id
        if([string]::IsNullOrWhiteSpace($id) -or $seen.ContainsKey($id)) {throw "Duplicate/empty audit control: $id"}
        $seen[$id]=$true
    }
}

function Get-PrivacyChangeRules {
    param([Parameter(Mandatory=$true)][string]$DistributionRoot)
    $path=Join-Path $DistributionRoot 'PrivacyChangeCatalog.json'
    $document=Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if($document.Schema -ne 'win11-privacy-change-catalog.v1') {throw 'Unsupported change catalog.'}
    $rules=@{}
    foreach($entry in @($document.Entries)) {
        $id=[string]$entry.Id
        if([string]::IsNullOrWhiteSpace($id) -or $rules.ContainsKey($id)) {throw "Duplicate/empty change ID: $id"}
        if([string]$entry.Kind -ne 'DWord' -or [string]$entry.Path -notmatch '^HK(LM|CU):\\') {
            throw "Unsupported change rule: $id"
        }
        $values=@($entry.Choices|ForEach-Object {[int]$_.Value})
        if($values.Count -eq 0 -or @($values|Select-Object -Unique).Count -ne $values.Count) {
            throw "Invalid target choices: $id"
        }
        $rules[$id]=$entry
    }
    return $rules
}

function Get-PrivacySetStages {
    param(
        [Parameter(Mandatory=$true)]$Report,
        [Parameter(Mandatory=$true)][hashtable]$Rules,
        [Parameter(Mandatory=$true)][object[]]$Targets
    )
    Assert-PrivacyAuditReport -Report $Report
    $controls=@{};foreach($c in @($Report.Controls)) {$controls[[string]$c.Id]=$c}
    $results=New-Object 'System.Collections.Generic.List[object]'
    $skipped=New-Object 'System.Collections.Generic.List[string]'
    $seen=@{}
    $build=[int]$Report.OS.Build
    $ubrNumber=0
    $knownUbr=[int]::TryParse([string]$Report.OS.UBR,[ref]$ubrNumber)
    foreach($choice in $Targets) {
        $id=[string]$choice.Id
        if($seen.ContainsKey($id)) {throw "Duplicate target ID: $id"};$seen[$id]=$true
        if(-not $Rules.ContainsKey($id) -or -not $controls.ContainsKey($id)) {throw "Unknown control ID: $id"}
        $rule=$Rules[$id];$row=$controls[$id]
        if([string]$row.Path -cne [string]$rule.Path -or [string]$row.Name -cne [string]$rule.Name) {
            throw "Audit/catalog path mismatch: $id"
        }
        $target=0
        if(-not [int]::TryParse([string]$choice.Target,[ref]$target)) {throw "Non-integer target for $id"}
        $valid=@($rule.Choices|Where-Object {[int]$_.Value -eq $target})
        if($valid.Count -ne 1) {throw "Disallowed value for $id"}
        if($build -lt [int]$rule.MinBuild -or
          ($build -eq [int]$rule.MinBuild -and (-not $knownUbr -or $ubrNumber -lt [int]$rule.MinUBR))) {
            $skipped.Add("$id - unsupported or unverified Windows build")
            continue
        }
        if([string]$row.Status -notin @('OBSERVED','ABSENT_KEY','ABSENT_VALUE') -or
           ([string]$row.Status -eq 'OBSERVED' -and [string]$row.RegistryKind -ne 'DWord')) {
            $skipped.Add("$id - unresolved/unsupported audit observation: $($row.Status)")
            continue
        }
        $results.Add([pscustomobject]@{
            Id=$id;Group=[string]$row.Group;Scope=[string]$rule.Scope
            ExpectedStatus=[string]$row.Status;ExpectedValue=[string]$row.CurrentValue
            Target=$target;TargetLabel=[string]$valid[0].Label
            Impact=[string]$rule.Impact;Notes=[string]$rule.Notes
        })
    }
    return [pscustomobject]@{Stages=@($results.ToArray());Skipped=@($skipped.ToArray())}
}

function New-PrivacySetPlanJson {
    param(
        [Parameter(Mandatory=$true)]$Report,
        [Parameter(Mandatory=$true)][hashtable]$Rules,
        [Parameter(Mandatory=$true)][object[]]$Stages
    )
    Assert-PrivacyAuditReport -Report $Report
    if($Stages.Count -eq 0) {throw 'No changes staged.'}
    if(-not [Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'Export real host-bound plans using 64-bit Windows PowerShell.'
    }
    $hostOs=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    if($hostOs.Caption -notmatch 'Windows 11' -or [int]$hostOs.BuildNumber -ne [int]$Report.OS.Build) {
        throw 'Audit and current Windows host build disagree; run a fresh audit.'
    }
    $controlled=@{};foreach($row in @($Report.Controls)) {$controlled[[string]$row.Id]=$row}
    $used=@{};$items=New-Object 'System.Collections.Generic.List[object]'
    foreach($stage in @($Stages|Sort-Object Id)) {
        $id=[string]$stage.Id
        if($used.ContainsKey($id) -or -not $Rules.ContainsKey($id) -or -not $controlled.ContainsKey($id)) {
            throw "Invalid or duplicate stage ID: $id"
        }
        $used[$id]=$true;$rule=$Rules[$id];$row=$controlled[$id]
        if([string]$row.Path -cne [string]$rule.Path -or [string]$row.Name -cne [string]$rule.Name) {
            throw "Untrusted audit path/name for $id"
        }
        if([string]$stage.ExpectedStatus -cne [string]$row.Status -or
           [string]$stage.ExpectedValue -cne [string]$row.CurrentValue) {
            throw "Staging baseline changed for $id"
        }
        if($row.Status -notin @('OBSERVED','ABSENT_KEY','ABSENT_VALUE') -or
          ($row.Status -eq 'OBSERVED' -and $row.RegistryKind -ne 'DWord')) {throw "Unsupported audit status for $id"}
        $target=[int]$stage.Target
        if(@($rule.Choices|Where-Object {[int]$_.Value -eq $target}).Count -ne 1) {
            throw "Disallowed target for $id"
        }
        $items.Add([pscustomobject]@{Id=$id;Target=$target;
            ExpectedStatus=[string]$row.Status;ExpectedValue=[string]$row.CurrentValue})
    }
    $plan=[ordered]@{
        Schema='win11-privacy-change-plan.v1'
        HostName=$env:COMPUTERNAME
        UserSid=([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
        WindowsBuild=[int]$Report.OS.Build
        WindowsUBR=[string]$Report.OS.UBR
        GeneratedUtc=[string]$Report.GeneratedUtc
        ExportedUtc=(Get-Date).ToUniversalTime().ToString('o')
        Items=@($items.ToArray())
    }
    return ($plan|ConvertTo-Json -Depth 8 -Compress)
}

function Export-PrivacySetScript {
    param(
        [Parameter(Mandatory=$true)][string]$PlanJson,
        [Parameter(Mandatory=$true)][string]$OutputPath,
        [Parameter(Mandatory=$true)][string]$DistributionRoot
    )
    $base=[IO.Path]::GetFullPath($DistributionRoot).TrimEnd([char[]]@('\','/'))
    $path=[IO.Path]::GetFullPath($OutputPath)
    if($path.Equals($base,[StringComparison]::OrdinalIgnoreCase) -or
       $path.StartsWith(($base+'\'),[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Machine-bound scripts must not be exported inside the public application directory.'
    }
    $templatePath=Join-Path $DistributionRoot 'Win11-PrivacyPlanTemplate.ps1'
    $template=Get-Content -LiteralPath $templatePath -Raw -Encoding UTF8
    $marker='__PLAN_JSON_BASE64__'
    if($template.IndexOf($marker,[StringComparison]::Ordinal) -lt 0) {throw 'Plan template missing payload marker.'}
    $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($PlanJson))
    $scriptText=$template.Replace($marker,$encoded)
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseInput($scriptText,[ref]$tokens,[ref]$errors)
    if($null -ne $errors -and $errors.Count -gt 0) {
        throw ('Generated script failed the PowerShell parser: '+$errors[0].Message)
    }
    $parent=[IO.Path]::GetDirectoryName($path)
    [void][IO.Directory]::CreateDirectory($parent)
    [IO.File]::WriteAllText($path,$scriptText,[Text.UTF8Encoding]::new($true))
    return $path
}
