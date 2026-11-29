#requires -Version 5.1
<#
  Optional, guarded repository publisher for the public source package.
  Read-only unless -Publish is supplied. Requires git and GitHub CLI.
#>
[CmdletBinding()]
param([switch]$Publish)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo='dastardlyrat/windows-privacy-set-and-audit'
$root=$PSScriptRoot
if(-not (Get-Command git -ErrorAction SilentlyContinue)) {throw 'Git is required.'}
if(-not (Get-Command gh -ErrorAction SilentlyContinue)) {throw 'GitHub CLI is required.'}
if(Test-Path -LiteralPath (Join-Path $root '.git')) {throw 'A local .git folder already exists; refusing to overwrite repository history.'}
$manifest=Join-Path $root 'MANIFEST.sha256'
if(-not(Test-Path -LiteralPath $manifest)) {throw 'Missing manifest.'}
$rows=@(Get-Content -LiteralPath $manifest | Where-Object {$_ -and $_.Trim()})
$expected=New-Object 'System.Collections.Generic.List[string]'
foreach($line in $rows) {
    if($line -notmatch '^([0-9a-f]{64})  (.+)$') {throw ('Malformed manifest entry: '+$line)}
    $digest=$Matches[1];$name=$Matches[2]
    if([IO.Path]::IsPathRooted($name) -or $name.Contains('..') -or $name.Contains('\')) {throw 'Unsafe manifest path.'}
    $path=Join-Path $root $name
    if(-not(Test-Path -LiteralPath $path -PathType Leaf)) {throw ('Missing source: '+$name)}
    $actual=(Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant()
    if($actual -ne $digest) {throw ('Digest mismatch: '+$name)}
    $expected.Add($name)
}
$expected.Add('MANIFEST.sha256')
$actualFiles=@(Get-ChildItem -LiteralPath $root -Recurse -File | ForEach-Object {
    $_.FullName.Substring($root.Length+1).Replace('\','/')
})
$unexpected=@($actualFiles | Where-Object { -not $expected.Contains($_) })
if($unexpected.Count -gt 0) {throw ('Unexpected files in public source tree: '+($unexpected -join ', '))}
if(-not $Publish) {
    Write-Host ('Preflight: PASS; '+$rows.Count+' source files verified. No remote or local changes made.')
    Write-Host ('Target GitHub repository: '+$repo+' (PUBLIC). To publish, run with -Publish.')
    return
}
$identityJson=& gh api user --jq '{login: .login, id: .id}'
if($LASTEXITCODE -ne 0) {throw 'GitHub CLI authentication failed.'}
$identity=$identityJson | ConvertFrom-Json
if($identity.login -ne 'dastardlyrat') {throw ('Wrong GitHub identity: '+$identity.login)}
$existing=& gh repo view $repo --json nameWithOwner 2>$null
if($LASTEXITCODE -eq 0) {throw ('Repository already exists. Refusing to overwrite: '+$repo)}
$authorEmail=('{0}+{1}@users.noreply.github.com' -f $identity.id, $identity.login)
& git -C $root init -b main
if($LASTEXITCODE -ne 0) {throw 'Failed to initialize git.'}
$trackedFiles=$expected.ToArray()
& git -C $root add -- $trackedFiles
if($LASTEXITCODE -ne 0) {throw 'Failed to stage public source.'}
& git -C $root -c ('user.name='+$identity.login) -c ('user.email='+$authorEmail) commit -m 'Initial public-source import: Privacy Set and Audit v2.0'
if($LASTEXITCODE -ne 0) {throw 'Git commit failed.'}
& gh repo create $repo --public --source $root --remote origin --push --description 'Windows 11 privacy audit and guarded configuration setting with five profiles'
if($LASTEXITCODE -ne 0) {throw 'GitHub publication failed; inspect remote state before any retry.'}
Write-Host ('Published: https://github.com/'+$repo)
