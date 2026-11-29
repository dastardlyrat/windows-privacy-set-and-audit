#requires -Version 5.1
<# Parser and safe contract tests; no OS configuration writes. #>
[CmdletBinding()]
param()
Set-StrictMode -Version 2.0
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$files=@(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File -Recurse)
$errorsList=New-Object 'System.Collections.Generic.List[string]'
foreach($file in $files) {
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    foreach($issue in @($errors)) {
        $errorsList.Add(('{0}:{1}: {2}' -f $file.FullName,$issue.Extent.StartLineNumber,$issue.Message))
    }
}
$source=Get-Content -LiteralPath (Join-Path $root 'Win11-PrivacyPlanTemplate.ps1') -Raw -Encoding UTF8
$marker='__PLAN_JSON_BASE64__'
if($source.IndexOf($marker,[StringComparison]::Ordinal) -lt 0) {throw 'Plan payload marker missing.'}
$synthetic=[ordered]@{
    Schema='win11-privacy-change-plan.v1';HostName='PUBLIC_TEST_ONLY';UserSid='PUBLIC_TEST_ONLY'
    WindowsBuild=22631;WindowsUBR='7711';GeneratedUtc='SENTINEL_SYNTHETIC';Items=@()
}
$payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($synthetic|ConvertTo-Json -Depth 5 -Compress)))
$scriptText=$source.Replace($marker,$payload)
$tokens=$null;$errors=$null
[void][System.Management.Automation.Language.Parser]::ParseInput($scriptText,[ref]$tokens,[ref]$errors)
foreach($issue in @($errors)) {$errorsList.Add(('generated:{0}: {1}' -f $issue.Extent.StartLineNumber,$issue.Message))}
if($errorsList.Count -gt 0) {
    foreach($problem in $errorsList) {Write-Error $problem -ErrorAction Continue}
    throw ('PowerShell parser gate failed: '+$errorsList.Count+' issue(s)')
}
& (Join-Path $root 'tests\Test-PrivacyCore.ps1')
Write-Host ('PASS: parsed {0} .ps1 files and one synthetic generated plan. No configuration writes.' -f $files.Count)
