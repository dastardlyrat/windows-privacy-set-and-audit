#requires -Version 5.1
<#
.SYNOPSIS
  Windows 11 Privacy Set and Audit v2: separate Audit and Set planning cores.
.DESCRIPTION
  Load/compare privacy inventory reports; inspect observed registry controls,
  consent-category aggregates, privacy-related services, tasks and policy names;
  open documented settings pages. An opt-in rescan invokes the bundled read-only
  Invoke-Win11PrivacyAudit.ps1 collector and saves its report locally.

  Default mode is read-only. A separate, explicit Change plan workflow can
  export a self-contained guarded PowerShell script, or launch that script
  visibly with -Apply after approval. No background silent settings changes.
.EXAMPLE
  .\Win11-PrivacyExplorer.ps1
.EXAMPLE
  .\Win11-PrivacyExplorer.ps1 -ReportPath 'C:\Audit\PrivacyAudit.json'
.NOTES
  Designed for Windows PowerShell 5.1 x64 and Windows 11.
  Static validation performed; Windows GUI runtime has not been tested here.
#>
[CmdletBinding()]
param([string]$ReportPath = '')

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitProcess) { throw 'Use 64-bit Windows PowerShell 5.1.' }
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Windows is required.' }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

. (Join-Path $PSScriptRoot 'Core\PrivacySet.Core.ps1')

$script:CurrentReport = $null
$script:CurrentPath = ''
$script:CompareReport = $null
$script:ComparePath = ''
$script:ScanProcess = $null
$script:ScanFolder = ''
$script:ScanTimer = $null
$script:Categories = @('All groups')
$script:ViewGrid = @{}
$script:SelectedData = @{}
$script:RowsByView = @{}
$script:SelectedView = 'Controls'
$script:ChangeCatalog = @{}
$script:PresetCatalog = @{}
$script:Staged = @{}
$script:LastExportedPlan = ''
$script:RowSpecs = @{
    Controls = @(
        @('Id','Control',310),@('Group','Group',140),@('Status','Status',156),
        @('CurrentValue','Current',110),@('Scope','Scope',100),@('Evidence','Evidence',156))
    Consents = @(
        @('Capability','Capability',185),@('Scope','Scope',96),@('TopLevel','Top level',150),
        @('Allowed','Allow entries',90),@('Denied','Deny entries',90),@('EntriesWithValue','Recorded',88),@('Status','Status',134))
    Services = @(
        @('Name','Service',260),@('Status','Status',150),@('State','State',150),@('StartMode','Start mode',135))
    Tasks = @(
        @('Task','Scheduled task',480),@('Status','Status',150),@('State','State',135))
    Policies = @(
        @('RegistryPath','Registry path',445),@('Name','Policy name',230),@('Status','Status',120),@('Value','Value',140))
    Changes = @(
        @('Area','Area',120),@('Id','Identity',300),@('Change','Change',120),
        @('Before','Baseline',210),@('After','Comparison',210))
    Plan = @(
        @('Id','Setting',320),@('Group','Group',128),@('Scope','Scope',95),
        @('ExpectedValue','Audit value',110),@('TargetLabel','Requested value',260),@('Impact','Impact',88))
}
$script:Tabs = @{}
$script:CurrentUrl = ''
$script:CurrentSettings = ''

function New-Label {
    param([string]$Text,[int]$Size=9,[bool]$Bold=$false)
    $o=New-Object System.Windows.Forms.Label
    $o.Text=$Text; $o.AutoSize=$false; $o.TextAlign='MiddleLeft'
    $style=[System.Drawing.FontStyle]::Regular
    if ($Bold) { $style=[System.Drawing.FontStyle]::Bold }
    $o.Font=New-Object System.Drawing.Font('Segoe UI',$Size,$style)
    return $o
}
function New-Button {
    param([string]$Text,[int]$Width=118)
    $o=New-Object System.Windows.Forms.Button
    $o.Text=$Text; $o.Width=$Width; $o.Height=32
    $o.Margin=New-Object System.Windows.Forms.Padding(4,4,2,3)
    $o.FlatStyle='System'; $o.UseVisualStyleBackColor=$true
    return $o
}
function Show-Error {
    param([string]$Message)
    [void][System.Windows.Forms.MessageBox]::Show($Message,'Privacy Set and Audit',
        [System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Error)
}
function Show-Info {
    param([string]$Message)
    [void][System.Windows.Forms.MessageBox]::Show($Message,'Privacy Set and Audit',
        [System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information)
}
function Set-Status {
    param([string]$Text)
    $script:StatusText.Text = $Text
}
function Assert-Report {
    param($Report)
    Assert-PrivacyAuditReport -Report $Report
}
function Read-ReportFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "File not found: $Path" }
    $obj = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Report -Report $obj
    return $obj
}
function Get-PropValue {
    param($Object,[string]$Property,[string]$Fallback='SENTINEL_UNRESOLVED')
    if ($null -eq $Object) { return $Fallback }
    if ($Object.PSObject.Properties.Name -notcontains $Property) { return $Fallback }
    if ($null -eq $Object.$Property) { return $Fallback }
    return [string]$Object.$Property
}
function Get-Rows {
    param([string]$View)
    if ($null -eq $script:CurrentReport) { return @() }
    switch ($View) {
        'Controls' { return @($script:CurrentReport.Controls) }
        'Consents' { return @($script:CurrentReport.CapabilityConsentAggregates) }
        'Services' { return @($script:CurrentReport.Services) }
        'Tasks'    { return @($script:CurrentReport.Tasks) }
        'Policies' { return @($script:CurrentReport.ObservedPolicyNames) }
        'Changes'  { return @($script:RowsByView.Changes) }
        'Plan'     { return @($script:Staged.Values | Sort-Object Id) }
    }
    return @()
}
function Get-SettingsRoute {
    param($Row,[string]$View)
    if ($null -eq $Row) { return 'ms-settings:privacy' }
    $id = (Get-PropValue $Row 'Id' '').ToLowerInvariant()
    $cap = (Get-PropValue $Row 'Capability' '').ToLowerInvariant()
    if ($View -eq 'Consents') {
        switch -Regex ($cap) {
            '^webcam$|^camera$'   { return 'ms-settings:privacy-webcam' }
            '^microphone$'        { return 'ms-settings:privacy-microphone' }
            '^location$'          { return 'ms-settings:privacy-location' }
            '^contacts$'          { return 'ms-settings:privacy-contacts' }
            '^calendar$'          { return 'ms-settings:privacy-calendar' }
            '^email$'             { return 'ms-settings:privacy-email' }
            '^pictureslibrary$'   { return 'ms-settings:privacy-pictures' }
            '^videoslibrary$'     { return 'ms-settings:privacy-videos' }
            '^documentslibrary$'  { return 'ms-settings:privacy-documents' }
            '^broadfilesystemaccess$' { return 'ms-settings:privacy-broadfilesystemaccess' }
            '^graphicscaptureprogrammatic$' { return 'ms-settings:privacy-graphicscaptureprogrammatic' }
            '^graphicscapturewithoutborder$' { return 'ms-settings:privacy-graphicscapturewithoutborder' }
            default { return 'ms-settings:privacy' }
        }
    }
    if ($View -eq 'Controls') {
        switch -Regex ($id) {
            '^edge\.'                       { return 'edge://settings/privacy' }
            '^diagnostics\.'                { return 'ms-settings:privacy-feedback' }
            '^typing\.|^speech\.'          { return 'ms-settings:privacy-speechtyping' }
            '^clipboard\.'                  { return 'ms-settings:clipboard' }
            '^location\.'                   { return 'ms-settings:privacy-location' }
            '^apppolicy\.camera$'           { return 'ms-settings:privacy-webcam' }
            '^apppolicy\.microphone$'       { return 'ms-settings:privacy-microphone' }
            '^apppolicy\.location$'         { return 'ms-settings:privacy-location' }
            '^apppolicy\.contacts$'         { return 'ms-settings:privacy-contacts' }
            '^apppolicy\.calendar$'         { return 'ms-settings:privacy-calendar' }
            '^apppolicy\.'                  { return 'ms-settings:privacy' }
            '^cloud\.delivery_'             { return 'ms-settings:delivery-optimization' }
            '^cloud\.onedrive\.'           { return 'ms-settings:appsfeatures' }
            '^cloud\.'                      { return 'ms-settings:privacy' }
            '^ai\.'                         { return 'SENTINEL_UNSUPPORTED_ROUTE' }
            default                          { return 'ms-settings:privacy' }
        }
    }
    return 'ms-settings:privacy'
}
function Start-SettingsPage {
    param([string]$Uri)
    if ($Uri -eq 'SENTINEL_UNSUPPORTED_ROUTE') {
        Show-Info 'This Windows AI/Recall control is not applicable to the audited build. No page was opened.'
        return
    }
    if ($Uri -notmatch '^(ms-settings:[a-z0-9-]+|edge://settings/privacy)$') {
        throw 'The requested Settings URI was not approved.'
    }
    if ($Uri -eq 'edge://settings/privacy') {
        Start-Process -FilePath 'msedge.exe' -ArgumentList 'edge://settings/privacy' | Out-Null
    } else {
        Start-Process -FilePath $Uri | Out-Null
    }
}
function Open-Documentation {
    param([string]$Url)
    try {
        $uri=[Uri]$Url
        if ($uri.Scheme -ne 'https' -or $uri.Host -notin @('learn.microsoft.com','support.microsoft.com')) {
            throw 'Only verified Microsoft documentation domains are opened.'
        }
        Start-Process -FilePath $uri.AbsoluteUri | Out-Null
    } catch { Show-Error $_.Exception.Message }
}
function Format-Details {
    param($Row,[string]$View)
    if ($null -eq $Row) { return "Select a row to inspect its recorded values.`r`n`r`nNo configuration changes are available in this interface." }
    $fields=@()
    switch ($View) {
        'Controls' { $fields=@('Id','Group','Scope','Status','CurrentValue','RegistryKind','Evidence','Semantics','Notes','Path','Name','Documentation') }
        'Consents' { $fields=@('Capability','Scope','Status','TopLevel','EntriesWithValue','Allowed','Denied','Other','NodesScanned') }
        'Services' { $fields=@('Name','Status','State','StartMode') }
        'Tasks'    { $fields=@('Task','Status','State') }
        'Policies' { $fields=@('RegistryPath','Name','Status','Value') }
        'Changes'  { $fields=@('Area','Id','Change','Before','After') }
        'Plan'     { $fields=@('Id','Group','Scope','ExpectedStatus','ExpectedValue','Target','TargetLabel','Impact','Notes') }
    }
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach($field in $fields) {
        $v=Get-PropValue $Row $field ''
        if ($v -ne '') { $lines.Add(('{0}: {1}' -f $field,$v)) }
    }
    $lines.Add('')
    $lines.Add('INTERPRETATION LIMITS')
    if ($View -eq 'Consents') {
        $lines.Add('These are aggregate stored consent records; not app identities or proof of current access.')
        $lines.Add('Desktop application permissions and policy precedence may not be represented completely.')
    } elseif($View -eq 'Controls') {
        $lines.Add('A value at a registry path does not prove its effective policy or observed network behavior.')
        $lines.Add('ABSENT_KEY and ABSENT_VALUE mean unspecified at this path, not blocked or allowed.')
    } elseif($View -eq 'Services') {
        $lines.Add('Running or stopped service state is not evidence of actual data transmission.')
    } elseif($View -eq 'Changes') {
        $lines.Add('A changed observation does not necessarily indicate changed effective behavior.')
    } elseif($View -eq 'Plan') {
        $lines.Add('STAGED ONLY. Exported scripts preview by default; -Apply is explicit.')
        $lines.Add('Plan execution verifies baseline before mutation and writes a recovery backup.')
    } else {
        $lines.Add('This is a snapshot of a configuration observation, not a privacy guarantee.')
    }
    return ($lines -join [Environment]::NewLine)
}
function Refresh-Details {
    param([string]$View)
    $grid=$script:ViewGrid[$View]
    $row=$null
    if ($grid.SelectedRows.Count -gt 0) { $row=$grid.SelectedRows[0].Tag }
    $script:SelectedData[$View]=$row
    $script:DetailsByView[$View].Text=Format-Details -Row $row -View $View
    if ($View -eq $script:SelectedView) {
        $script:CurrentSettings=Get-SettingsRoute -Row $row -View $View
        $script:CurrentUrl=''
        if ($View -eq 'Controls' -and $null -ne $row) { $script:CurrentUrl=Get-PropValue $row 'Documentation' '' }
        $script:ButtonDocs.Enabled=($script:CurrentUrl -match '^https://learn\.microsoft\.com/')
        $script:ButtonSettings.Enabled=($View -in @('Controls','Consents'))
        $script:ButtonStage.Enabled=($View -eq 'Controls' -and $null -ne $row -and $script:ChangeCatalog.ContainsKey([string](Get-PropValue $row 'Id' '')) -and (Get-PropValue $row 'Status' '') -in @('OBSERVED','ABSENT_KEY','ABSENT_VALUE'))
    }
}
function Update-Grid {
    param([string]$View)
    $grid=$script:ViewGrid[$View]
    $rows=@(Get-Rows -View $View)
    $search=$script:SearchBox.Text.Trim()
    $onlyAbsent=$script:OnlyAbsent.Checked
    $group='All groups'
    if ($null -ne $script:GroupList.SelectedItem) { $group=[string]$script:GroupList.SelectedItem }
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        foreach($r in $rows) {
            if($null -eq $r) { continue }
            if($View -eq 'Controls') {
                if($group -ne 'All groups' -and $r.Group -ne $group) { continue }
                if($onlyAbsent -and $r.Status -notin @('ABSENT_KEY','ABSENT_VALUE','READ_ERROR','UNKNOWN_PATCH_APPLICABILITY')) { continue }
            }
            if($search.Length -gt 0) {
                $matched=$false
                foreach($name in $r.PSObject.Properties.Name) {
                    if([string]$r.$name -like ('*'+$search+'*')) { $matched=$true;break }
                }
                if(-not $matched) { continue }
            }
            $values=New-Object 'System.Collections.Generic.List[object]'
            foreach($spec in $script:RowSpecs[$View]) { $values.Add((Get-PropValue -Object $r -Property $spec[0] -Fallback '')) }
            $i=$grid.Rows.Add($values.ToArray())
            $grid.Rows[$i].Tag=$r
            if($View -eq 'Controls') {
                $status=Get-PropValue $r 'Status' ''
                if ($status -in @('ABSENT_KEY','ABSENT_VALUE')) { $grid.Rows[$i].DefaultCellStyle.ForeColor=[System.Drawing.Color]::FromArgb(93,98,112) }
                if ($status -match '^(READ_ERROR|UNKNOWN_)') { $grid.Rows[$i].DefaultCellStyle.ForeColor=[System.Drawing.Color]::FromArgb(146,74,22) }
            }
        }
        $grid.ClearSelection()
    } finally { $grid.ResumeLayout() }
    $script:TabCount[$View].Text=('{0} displayed' -f $grid.RowCount)
    $script:DetailsByView[$View].Text=Format-Details -Row $null -View $View
}
function Update-Overview {
    if($null -eq $script:CurrentReport) {
        $script:OverviewText.Text='Open a PrivacyAudit.json file or run a fresh read-only audit.'
        return
    }
    $report=$script:CurrentReport
    $arr=@($report.Controls)
    $observed=@($arr | Where-Object {$_.Status -eq 'OBSERVED'}).Count
    $absent=@($arr | Where-Object {$_.Status -in @('ABSENT_KEY','ABSENT_VALUE')}).Count
    $na=@($arr | Where-Object {$_.Status -like 'NOT_APPLICABLE*'}).Count
    $werDisabled=@($arr | Where-Object {$_.Id -eq 'diagnostics.wer.disabled' -and $_.CurrentValue -eq '1'}).Count -gt 0
    $werConsent=@($arr | Where-Object {$_.Id -eq 'diagnostics.wer.consent' -and $_.CurrentValue -eq '4'}).Count -gt 0
    $loc=@($report.CapabilityConsentAggregates | Where-Object {$_.Scope -eq 'Device' -and $_.Capability -eq 'location'})
    $locDeny=@($loc | Where-Object {$_.TopLevel -eq 'Deny'}).Count -gt 0
    $notes=New-Object 'System.Collections.Generic.List[string]'
    $notes.Add('WINDOWS PRIVACY SET AND AUDIT  |  READ-ONLY UNTIL EXPLICIT APPLY')
    $notes.Add('')
    $notes.Add(('Host: {0}' -f $report.OS.Caption))
    $notes.Add(('Build: {0}  |  Release: {1}  |  UBR: {2}' -f $report.OS.Build,$report.OS.DisplayVersion,$report.OS.UBR))
    $notes.Add(('Collected (UTC): {0}' -f $report.GeneratedUtc))
    $notes.Add(('Source file: {0}' -f $script:CurrentPath))
    $notes.Add('')
    $notes.Add('CONFIGURATION COUNTS')
    $notes.Add(('  {0} catalog controls  |  {1} observed  |  {2} absent  |  {3} not applicable' -f $arr.Count,$observed,$absent,$na))
    $notes.Add(('  {0} consent-category observations  |  {1} services  |  {2} tasks  |  {3} policy-name records' -f @($report.CapabilityConsentAggregates).Count,@($report.Services).Count,@($report.Tasks).Count,@($report.ObservedPolicyNames).Count))
    $notes.Add('')
    $notes.Add('PRIORITY REVIEW')
    if ($werDisabled -and $werConsent) {
        $notes.Add('  [REVIEW] Windows Error Reporting is disabled, but stored default consent is 4.')
        $notes.Add('           Review consent before any future re-enabling of reporting.')
    }
    if ($locDeny) {
        $notes.Add('  [VERIFY] Device-level location consent is Deny; review user/app records in Settings.')
    }
    if ([int]$report.OS.Build -eq 22631) {
        $notes.Add('  [UPDATE] Windows 11 Education 23H2 reached end of servicing Nov 10, 2026.')
    }
    $notes.Add('  [CHECK] Compare Control and Consent tabs; absent keys are NOT automatic failures.')
    $notes.Add('')
    $notes.Add('AUDIT BOUNDARIES')
    $notes.Add('  * Registry and service observations do not establish effective privacy behavior.')
    $notes.Add('  * Stored consent aggregates do not identify applications or current access.')
    $notes.Add('  * Third-party desktop software and online-account privacy are not fully audited.')
    $notes.Add('  * Change plan is optional: fixed allowlist, preview, explicit apply, verified rollback.')
    $notes.Add('')
    $notes.Add('WORKFLOW')
    $notes.Add('  1. Browse Controls / Consents; use the search box and group selector.')
    $notes.Add('  2. Select a row and read its evidence and limitations below the table.')
    $notes.Add('  3. Open Microsoft documentation or the matching Windows Settings page.')
    $notes.Add('  4. Stage a supported control with a chosen target; inspect the Change plan tab.')
    $notes.Add('  5. Export a standalone PowerShell script (preview by default).')
    $notes.Add('  6. Optionally launch -Apply visibly and confirm; a backup is made before writes.')
    $notes.Add('')
    $notes.Add('Reports contain machine configuration data. Treat them as private.')
    $script:OverviewText.Text=($notes -join [Environment]::NewLine)
}
function Set-Categories {
    $old='All groups'
    if($null -ne $script:GroupList.SelectedItem) { $old=[string]$script:GroupList.SelectedItem }
    $script:GroupList.BeginUpdate()
    try {
        $script:GroupList.Items.Clear()
        [void]$script:GroupList.Items.Add('All groups')
        if($null -ne $script:CurrentReport) {
            foreach($g in @($script:CurrentReport.Controls | Select-Object -ExpandProperty Group -Unique | Sort-Object)) {
                [void]$script:GroupList.Items.Add([string]$g)
            }
        }
        $idx=$script:GroupList.Items.IndexOf($old)
        if ($idx -lt 0) { $idx=0 }
        $script:GroupList.SelectedIndex=$idx
    } finally { $script:GroupList.EndUpdate() }
}
function Load-PrimaryReport {
    param([string]$Path)
    $new=Read-ReportFile -Path $Path
    if($script:Staged.Count -gt 0) {
        $keep=[System.Windows.Forms.MessageBox]::Show('Opening a different primary report will clear the staged plan. Continue?', 'Clear old plan?', [System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning,[System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if($keep -ne [System.Windows.Forms.DialogResult]::Yes) {return}
    }
    $script:CurrentReport=$new
    $script:CurrentPath=[IO.Path]::GetFullPath($Path)
    $script:CompareReport=$null; $script:ComparePath=''; $script:RowsByView.Changes=@()
    $script:Staged=@{}
    $script:Subtitle.Text=('Report: {0}   |   Windows {1} ({2})' -f $new.GeneratedUtc,$new.OS.DisplayVersion,$new.OS.Build)
    Set-Categories
    foreach($view in @('Controls','Consents','Services','Tasks','Policies','Changes','Plan')) { Update-Grid -View $view }
    Update-Overview
    Set-Status ('Loaded {0} controls; {1} capabilities. No settings modified.' -f @($new.Controls).Count,@($new.CapabilityConsentAggregates).Count)
}
function Get-ComparableMap {
    param($Report,[string]$Area)
    $map=@{}
    $items=switch($Area) {
        'Controls' { @($Report.Controls) }
        'Consents' { @($Report.CapabilityConsentAggregates) }
        'Services' { @($Report.Services) }
        'Tasks'    { @($Report.Tasks) }
        'Policies' { @($Report.ObservedPolicyNames) }
    }
    foreach($x in @($items)) {
        if($null -eq $x) { continue }
        $id=''; $values=''
        switch($Area) {
            'Controls' {
                $id=(Get-PropValue $x 'Id')
                $values=(Get-PropValue $x 'Status')+' / '+(Get-PropValue $x 'CurrentValue')+' / '+(Get-PropValue $x 'RegistryKind')
            }
            'Consents' {
                $id=(Get-PropValue $x 'Scope')+' / '+(Get-PropValue $x 'Capability')
                $values=(Get-PropValue $x 'Status')+' / '+(Get-PropValue $x 'TopLevel')+' / Allow:'+(Get-PropValue $x 'Allowed')+' Deny:'+(Get-PropValue $x 'Denied')+' Other:'+(Get-PropValue $x 'Other')
            }
            'Services' {
                $id=(Get-PropValue $x 'Name')
                $values=(Get-PropValue $x 'Status')+' / '+(Get-PropValue $x 'State')+' / '+(Get-PropValue $x 'StartMode')
            }
            'Tasks' {
                $id=(Get-PropValue $x 'Task')
                $values=(Get-PropValue $x 'Status')+' / '+(Get-PropValue $x 'State')
            }
            'Policies' {
                $id=(Get-PropValue $x 'RegistryPath')+' / '+(Get-PropValue $x 'Name')
                $values=(Get-PropValue $x 'Status')+' / '+(Get-PropValue $x 'Value')
            }
        }
        if($id.Length -gt 0) { $map[$id]=$values }
    }
    return ,$map
}
function Compare-Reports {
    param($Before,$After)
    $changes=New-Object 'System.Collections.Generic.List[object]'
    foreach($area in @('Controls','Consents','Services','Tasks','Policies')) {
        $bm=Get-ComparableMap $Before $area
        $am=Get-ComparableMap $After $area
        $names=@($bm.Keys)+@($am.Keys) | Sort-Object -Unique
        foreach($key in $names) {
            $old='SENTINEL_NOT_IN_REPORT'; $new='SENTINEL_NOT_IN_REPORT'
            if($bm.ContainsKey($key)) { $old=$bm[$key] }
            if($am.ContainsKey($key)) { $new=$am[$key] }
            if($old -ne $new) {
                $change='MODIFIED'
                if(-not $bm.ContainsKey($key)) { $change='ADDED' }
                elseif(-not $am.ContainsKey($key)) { $change='REMOVED' }
                $changes.Add([pscustomobject]@{Area=$area;Id=[string]$key;Change=$change;Before=$old;After=$new})
            }
        }
    }
    return $changes.ToArray()
}
function Load-Comparison {
    param([string]$Path)
    if ($null -eq $script:CurrentReport) { throw 'Load a primary report before comparing.' }
    $new=Read-ReportFile $Path
    $script:CompareReport=$new
    $script:ComparePath=[IO.Path]::GetFullPath($Path)
    $script:RowsByView.Changes=@(Compare-Reports -Before $script:CurrentReport -After $new)
    Update-Grid -View 'Changes'
    $script:TabControl.SelectedTab=$script:Tabs.Changes
    Set-Status ('Comparison: {0} recorded differences. Before={1}; After={2}' -f @($script:RowsByView.Changes).Count,$script:CurrentReport.GeneratedUtc,$new.GeneratedUtc)
}
function Export-CurrentView {
    $view=$script:SelectedView
    if($view -eq 'Overview') { Show-Info 'Choose a table tab to export its displayed rows.';return }
    $grid=$script:ViewGrid[$view]
    if($grid.RowCount -eq 0) { Show-Info 'Nothing to export from this view.';return }
    $dlg=New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter='CSV file (*.csv)|*.csv';$dlg.DefaultExt='csv'
    $dlg.FileName=('PrivacyExplorer_'+$view+'.csv')
    $folder=Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\Exports'
    [void][IO.Directory]::CreateDirectory($folder)
    $dlg.InitialDirectory=$folder
    if($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $data=New-Object 'System.Collections.Generic.List[object]'
    foreach($r in $grid.Rows) {
        if($r.IsNewRow) {continue}
        $obj=[ordered]@{}
        foreach($spec in $script:RowSpecs[$view]) {
            $value=[string]$r.Cells[$spec[0]].Value
            # Protect recipients opening the CSV in a spreadsheet from formula evaluation.
            if($value -match '^[=+@\-\t\r]') { $value="'"+$value }
            $obj[$spec[0]]=$value
        }
        $data.Add([pscustomobject]$obj)
    }
    Assert-OutsideDistribution -Path $dlg.FileName
    $data | Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8
    Set-Status ('Exported {0} visible rows to {1}' -f $data.Count,$dlg.FileName)
}
function Pick-Report {
    param([bool]$Compare=$false)
    $dlg=New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title='Open PrivacyAudit.json'; $dlg.Filter='Privacy audit JSON (*.json)|*.json|All files (*.*)|*.*'
    if($script:CurrentPath.Length -gt 0) { $dlg.InitialDirectory=[IO.Path]::GetDirectoryName($script:CurrentPath) }
    if($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {return}
    try {
        if($Compare) { Load-Comparison -Path $dlg.FileName }
        else {Load-PrimaryReport -Path $dlg.FileName}
    } catch { Show-Error $_.Exception.Message }
}
function Find-InitialReport {
    # Public release: no real audit bundled and no implicit loading from user storage.
    # Opening private audit data requires an explicit -ReportPath or Open action.
    if(-not [string]::IsNullOrWhiteSpace($ReportPath)) { return $ReportPath }
    return ''
}
function Assert-OutsideDistribution {
    param([string]$Path)
    # Never write private reports/exports into the application installation directory.
    $base=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd([char[]]@('\','/'))
    $candidate=[IO.Path]::GetFullPath($Path).TrimEnd([char[]]@('\','/'))
    if($candidate.Equals($base,[StringComparison]::OrdinalIgnoreCase) -or
       $candidate.StartsWith(($base+'\'),[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Private exports must not be saved inside the public application folder. Choose a separate folder.'
    }
}
function Start-FreshAudit {
    $collector=Join-Path $PSScriptRoot 'Invoke-Win11PrivacyAudit.ps1'
    $catalog=Join-Path $PSScriptRoot 'PrivacyControls.json'
    if(-not (Test-Path -LiteralPath $collector) -or -not (Test-Path -LiteralPath $catalog)) {
        Show-Error 'Bundled collector or PrivacyControls.json not found.';return
    }
    if($null -ne $script:ScanProcess -and -not $script:ScanProcess.HasExited) {
        Show-Info 'A read-only audit is already running.';return
    }
    $decision=[System.Windows.Forms.MessageBox]::Show(
        'Start a read-only audit of the current Windows installation? The collector writes its report only to your local user profile.',
        'Run privacy audit', [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question)
    if($decision -ne [System.Windows.Forms.DialogResult]::Yes) {return}
    try {
        $folder=Join-Path $env:LOCALAPPDATA ('Win11PrivacyAudit\Audit_'+(Get-Date -Format 'yyyyMMdd_HHmmss'))
        [void][IO.Directory]::CreateDirectory($folder)
        $exe=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if(-not (Test-Path -LiteralPath $exe)) {throw 'Windows PowerShell 5.1 executable not found.'}
        # No ExecutionPolicy bypass, no privilege elevation, no profile execution.
        $args='-NoLogo -NoProfile -NonInteractive -File "'+$collector+'" -OutputDirectory "'+$folder+'"'
        $proc=Start-Process -FilePath $exe -ArgumentList $args -PassThru -WindowStyle Hidden
        $script:ScanProcess=$proc; $script:ScanFolder=$folder
        $script:ButtonScan.Enabled=$false
        Set-Status ('Read-only audit running. Output: '+$folder)
        $script:ScanTimer.Start()
    } catch {
        $script:ButtonScan.Enabled=$true
        Show-Error $_.Exception.Message
    }
}
function Finish-FreshAudit {
    if($null -eq $script:ScanProcess) {return}
    if(-not $script:ScanProcess.HasExited) {return}
    $script:ScanTimer.Stop()
    $script:ButtonScan.Enabled=$true
    $exitCode=$script:ScanProcess.ExitCode
    $path=Join-Path $script:ScanFolder 'PrivacyAudit.json'
    $script:ScanProcess.Dispose();$script:ScanProcess=$null
    if($exitCode -eq 0 -and (Test-Path -LiteralPath $path)) {
        try {
            if($null -ne $script:CurrentReport) { Load-Comparison -Path $path }
            else { Load-PrimaryReport -Path $path }
            Set-Status ('New read-only audit saved to '+$path)
        } catch {Show-Error $_.Exception.Message}
    } else {
        Show-Error ('The collector exited with code '+$exitCode+'. Report was not loaded. Folder: '+$script:ScanFolder+"`r`nCheck your PowerShell execution policy and collector output by running it manually.")
    }
}

function Load-ChangeCatalog {
    $script:ChangeCatalog=Get-PrivacyChangeRules -DistributionRoot $PSScriptRoot
}
function Load-PrivacyPresets {
    $path=Join-Path $PSScriptRoot 'PrivacyPresets.json'
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)) {throw 'PrivacyPresets.json missing; preset loading unavailable.'}
    $doc=Get-Content -LiteralPath $path -Encoding UTF8 -Raw | ConvertFrom-Json
    if($doc.Schema -ne 'win11-privacy-presets.v1') {throw 'Unsupported preset catalog.'}
    $script:PresetCatalog=@{}
    $expected=@('permissive','casual','nominal','secure','restrictive')
    foreach($profile in @($doc.Profiles)) {
        $slug=[string]$profile.Id
        if($expected -notcontains $slug -or $script:PresetCatalog.ContainsKey($slug)) {throw "Duplicate or unrecognized preset: $slug"}
        $seen=@{}
        foreach($target in @($profile.Targets)) {
            $id=[string]$target.Id
            if($seen.ContainsKey($id)) {throw "Duplicate control $id in preset $slug"}
            $seen[$id]=$true
            if(-not $script:ChangeCatalog.ContainsKey($id)) {throw "Non-allowlisted preset control: $id"}
            $choices=@($script:ChangeCatalog[$id].Choices | ForEach-Object {[int]$_.Value})
            if($choices -notcontains [int]$target.Target) {throw "Disallowed preset target: $slug / $id"}
        }
        if($seen.Count -lt 24) {throw "Incomplete preset $slug; expected all 24 common controls."}
        $script:PresetCatalog[$slug]=$profile
    }
    if($script:PresetCatalog.Count -ne 5) {throw 'Expected exactly five privacy presets.'}
    foreach($slug in $expected) {
        if(-not $script:PresetCatalog.ContainsKey($slug)) {throw "Missing preset: $slug"}
        [void]$script:PresetPicker.Items.Add([string]$script:PresetCatalog[$slug].Label)
    }
    $script:PresetPicker.SelectedIndex=2 # Nominal highlighted, not staged or applied
}
function Stage-Preset {
    if($null -eq $script:CurrentReport) {Show-Info 'Load a privacy report before selecting a preset.';return}
    if($script:PresetPicker.SelectedIndex -lt 0) {Show-Info 'Choose a privacy preset.';return}
    $slug=@('permissive','casual','nominal','secure','restrictive')[$script:PresetPicker.SelectedIndex]
    $profile=$script:PresetCatalog[$slug]
    $result=Get-PrivacySetStages -Report $script:CurrentReport -Rules $script:ChangeCatalog -Targets @($profile.Targets)
    if($result.Stages.Count -eq 0) {throw 'The selected preset contains no supported changes for this audit.'}
    $message="Load $($profile.Label) preset?`r`n`r`n$($profile.Description)`r`n`r`n$($profile.Warning)`r`n`r`nStage $($result.Stages.Count) settings ($($result.Skipped.Count) excluded)?`r`nNothing will be applied until you explicitly run a generated script with -Apply."
    $answer=[System.Windows.Forms.MessageBox]::Show($message,'Review privacy preset',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning,[System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes) {return}
    $script:Staged=@{}
    foreach($stage in @($result.Stages)) {$script:Staged[[string]$stage.Id]=$stage}
    Update-Grid -View 'Plan'
    $script:TabControl.SelectedTab=$script:Tabs.Plan
    Set-Status "SET: staged $($result.Stages.Count) $($profile.Label) controls; no settings changed."
    if($result.Skipped.Count -gt 0) {Show-Info ('Excluded controls:' + "`r`n" + ($result.Skipped -join "`r`n"))}
}

function Stage-SelectedControl {
    if($null -eq $script:CurrentReport) {Show-Info 'Load a privacy report first.';return}
    if($script:SelectedView -ne 'Controls') {Show-Info 'Select a row in Controls before staging a change.';return}
    $g=$script:ViewGrid.Controls
    if($g.SelectedRows.Count -eq 0) {Show-Info 'Select a control in the table.';return}
    $row=$g.SelectedRows[0].Tag
    $id=[string]$row.Id
    if(-not $script:ChangeCatalog.ContainsKey($id)) {Show-Info 'This control is inspection-only. No supported change rule is provided.';return}
    if($row.Status -notin @('OBSERVED','ABSENT_KEY','ABSENT_VALUE')) {
        Show-Info 'Only observed or explicitly absent DWORD controls can be staged.';return
    }
    $rule=$script:ChangeCatalog[$id]
    if($row.Path -cne $rule.Path -or $row.Name -cne $rule.Name) {
        throw 'This report control does not match the fixed change catalog. Refusing to stage.'
    }
    if($row.Status -eq 'OBSERVED' -and $row.RegistryKind -ne 'DWord') {
        Show-Info 'This registry value is not a DWORD. Staging is blocked.';return
    }
    $build=[int]$script:CurrentReport.OS.Build
    $ubr=[int]$script:CurrentReport.OS.UBR
    if($build -lt [int]$rule.MinBuild -or ($build -eq [int]$rule.MinBuild -and $ubr -lt [int]$rule.MinUBR)) {
        Show-Info 'This control is not supported on the audited Windows build.';return
    }
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='Stage a reviewed privacy setting'
    $dialog.ClientSize=New-Object System.Drawing.Size(650,340)
    $dialog.FormBorderStyle='FixedDialog';$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false
    $dialog.StartPosition='CenterParent';$dialog.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $heading=New-Label ([string]$rule.Label) 12 $true
    $heading.Location=New-Object System.Drawing.Point(20,14);$heading.Size=New-Object System.Drawing.Size(604,32)
    $meta=New-Label ("$id`r`nScope: $($rule.Scope)  |  Risk/impact: $($rule.Impact)`r`nAudit: $($row.Status) / $($row.CurrentValue)") 9
    $meta.Location=New-Object System.Drawing.Point(20,55);$meta.Size=New-Object System.Drawing.Size(602,65)
    $labelChoice=New-Label 'TARGET VALUE (CHOOSE EXPLICITLY)' 9 $true
    $labelChoice.Location=New-Object System.Drawing.Point(20,126);$labelChoice.Size=New-Object System.Drawing.Size(600,24)
    $choice=New-Object System.Windows.Forms.ComboBox
    $choice.DropDownStyle='DropDownList';$choice.Location=New-Object System.Drawing.Point(20,153)
    $choice.Size=New-Object System.Drawing.Size(602,31)
    foreach($c in @($rule.Choices)) { [void]$choice.Items.Add([string]$c.Label) }
    $choice.SelectedIndex=-1
    $note=New-Object System.Windows.Forms.TextBox
    $note.Multiline=$true;$note.ReadOnly=$true;$note.ScrollBars='Vertical'
    $note.Location=New-Object System.Drawing.Point(20,199);$note.Size=New-Object System.Drawing.Size(602,72)
    $note.Text="Impact: $($rule.Notes)`r`nThis stages a plan only. Exported scripts preview by default; applying requires confirmation."
    $ok=New-Button 'Stage value' 128
    $ok.Location=New-Object System.Drawing.Point(360,288);$ok.DialogResult='OK'
    $cancel=New-Button 'Cancel' 117
    $cancel.Location=New-Object System.Drawing.Point(501,288);$cancel.DialogResult='Cancel'
    $dialog.AcceptButton=$ok;$dialog.CancelButton=$cancel
    foreach($ctrl in @($heading,$meta,$labelChoice,$choice,$note,$ok,$cancel)) {[void]$dialog.Controls.Add($ctrl)}
    try {
        if($dialog.ShowDialog($script:Form) -ne [System.Windows.Forms.DialogResult]::OK) {return}
        if($choice.SelectedIndex -lt 0) {Show-Info 'No target value selected; nothing staged.';return}
        $chosen=@($rule.Choices)[$choice.SelectedIndex]
        # Use the identical staging verifier as bulk presets and CLI export.
        $result=Get-PrivacySetStages -Report $script:CurrentReport -Rules $script:ChangeCatalog -Targets @([pscustomobject]@{Id=$id;Target=[int]$chosen.Value})
        if($result.Stages.Count -ne 1) {throw ('Could not stage: '+($result.Skipped -join '; '))}
        $script:Staged[$id]=$result.Stages[0]
        Update-Grid -View 'Plan'
        Set-Status ("Staged $id => $($chosen.Value). No Windows settings modified. Plan: $($script:Staged.Count) item(s).")
    } finally {$dialog.Dispose()}
}
function Get-StagedPlanJson {
    if($null -eq $script:CurrentReport) {throw 'A privacy audit must be loaded.'}
    return (New-PrivacySetPlanJson -Report $script:CurrentReport -Rules $script:ChangeCatalog -Stages @($script:Staged.Values))
}
function Export-PlanScript {
    param([string]$Path)
    $json=Get-StagedPlanJson
    $written=Export-PrivacySetScript -PlanJson $json -OutputPath $Path -DistributionRoot $PSScriptRoot
    $script:LastExportedPlan=$written
    Set-Status ("SET: exported guarded plan: $written | $($script:Staged.Count) targets.")
    return $written
}
function Export-PlanDialog {
    $dlg=New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title='Export reviewed standalone PowerShell script'
    $dlg.Filter='PowerShell scripts (*.ps1)|*.ps1';$dlg.DefaultExt='ps1'
    $dlg.FileName='My-Win11-Privacy-Plan.ps1'
    $folder=Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\GeneratedPlans'
    [void][IO.Directory]::CreateDirectory($folder)
    $dlg.InitialDirectory=$folder
    if($dlg.ShowDialog($script:Form) -ne [System.Windows.Forms.DialogResult]::OK) {return}
    [void](Export-PlanScript -Path $dlg.FileName)
    Show-Info "PRIVATE MACHINE-BOUND FILE: do not redistribute. Saved $($script:Staged.Count) staged change(s) to:`r`n$($dlg.FileName)`r`n`r`nRunning the script without arguments previews only. Run it with -Apply to request actual changes."
}
function Remove-SelectedStage {
    $g=$script:ViewGrid.Plan
    if($g.SelectedRows.Count -eq 0) {Show-Info 'Select a staged setting in Change plan.';return}
    $id=[string]$g.SelectedRows[0].Tag.Id
    [void]$script:Staged.Remove($id)
    Update-Grid -View 'Plan'
    Set-Status "Removed $id from stage. No Windows settings modified."
}
function Start-VisiblePowerShell {
    param([string]$Path,[string[]]$Arguments,[bool]$Elevate=$false)
    $exe=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if(-not (Test-Path -LiteralPath $exe)) {throw 'Windows PowerShell 5.1 was not found.'}
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)) {throw 'Script to execute was not found.'}
    # Windows filenames cannot contain double quotes. Arguments consist only of approved flags and chosen paths.
    $argString='-NoExit -NoLogo -NoProfile -File "'+$Path+'"'
    foreach($a in $Arguments) {$argString+=' '+$a}
    if($Elevate) {
        Start-Process -FilePath $exe -ArgumentList $argString -Verb RunAs | Out-Null
    } else {
        Start-Process -FilePath $exe -ArgumentList $argString | Out-Null
    }
}
function Start-PlanApplication {
    if($script:Staged.Count -eq 0) {Show-Info 'Stage at least one supported control first.';return}
    $n=$script:Staged.Count
    $machine=@($script:Staged.Values | Where-Object {$_.Scope -eq 'Machine'}).Count -gt 0
    $risk=@($script:Staged.Values | Where-Object {$_.Impact -eq 'High'}).Count
    $prompt="Apply $n staged change(s) with the separate PowerShell engine?`r`n`r`nHigh-impact settings: $risk`r`nMachine-scope settings: $machine`r`n`r`nThe engine will verify the baseline and build, save a recovery backup, and ask for confirmation again. Some changes require administrator approval and may affect apps.`r`n`r`nProceed to a visible PowerShell window?"
    $answer=[System.Windows.Forms.MessageBox]::Show($prompt,'Apply reviewed change plan',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning,[System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes) {return}
    $folder=Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\GeneratedPlans'
    [void][IO.Directory]::CreateDirectory($folder)
    $file=Join-Path $folder ('PrivacyPlan_'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'_'+[Guid]::NewGuid().ToString('N')+'.ps1')
    [void](Export-PlanScript -Path $file)
    Start-VisiblePowerShell -Path $file -Arguments @('-Apply') -Elevate $machine
    Set-Status 'PowerShell change engine opened; no success is presumed. Review that window for results and backup path.'
}
function Start-BackupRestore {
    $dlg=New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title='Select a recovery backup created by the change engine'
    $dlg.Filter='Privacy Explorer backup (*.json)|*.json'
    $folder=Join-Path $env:LOCALAPPDATA 'Win11PrivacyExplorer\Backups'
    if(Test-Path -LiteralPath $folder -PathType Container) {$dlg.InitialDirectory=$folder}
    if($dlg.ShowDialog($script:Form) -ne [System.Windows.Forms.DialogResult]::OK) {return}
    $path=$dlg.FileName
    $backup=Get-Content -LiteralPath $path -Encoding UTF8 -Raw | ConvertFrom-Json
    if($backup.Schema -ne 'win11-privacy-plan.backup.v1') {throw 'This is not a Privacy Explorer change-engine backup.'}
    $machine=@($backup.Changes | Where-Object {$_.Scope -eq 'Machine'}).Count -gt 0
    $answer=[System.Windows.Forms.MessageBox]::Show("Open a visible recovery session for this backup?`r`n$path`r`n`r`nThe recovery engine refuses to overwrite values modified after the prior application. A confirmation is required.",'Restore privacy settings',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning,[System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes) {return}
    $template=Join-Path $PSScriptRoot 'Win11-PrivacyPlanTemplate.ps1'
    Start-VisiblePowerShell -Path $template -Arguments @('-RestorePath',('"'+$path+'"')) -Elevate $machine
    Set-Status 'Recovery session opened; outcome is shown in the PowerShell window.'
}

# User interface: TableLayoutPanel throughout; no splitter-distance assumptions.
$script:Form=New-Object System.Windows.Forms.Form
$script:Form.Text='Windows Privacy Set and Audit v2.0  |  AUDIT (read-only) + SET (guarded)'
$script:Form.StartPosition='CenterScreen'
$script:Form.ClientSize=New-Object System.Drawing.Size(1270,820)
$script:Form.MinimumSize=New-Object System.Drawing.Size(990,650)
$script:Form.Font=New-Object System.Drawing.Font('Segoe UI',9)
$script:Form.AutoScaleMode='Dpi'
$script:Form.KeyPreview=$true
$script:Form.BackColor=[System.Drawing.Color]::FromArgb(246,247,249)

$root=New-Object System.Windows.Forms.TableLayoutPanel
$root.Dock='Fill';$root.RowCount=4;$root.ColumnCount=1
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',80)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',48)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',30)))
[void]$root.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
$script:Form.Controls.Add($root)

$head=New-Object System.Windows.Forms.Panel
$head.Dock='Fill';$head.BackColor=[System.Drawing.Color]::FromArgb(27,41,57)
$title=New-Label 'WINDOWS PRIVACY SET AND AUDIT' 16 $true
$title.ForeColor=[System.Drawing.Color]::White
$title.Location=New-Object System.Drawing.Point(18,9)
$title.Size=New-Object System.Drawing.Size(720,34)
$script:Subtitle=New-Label 'AUDIT: inspect without changes   |   SET: stage, export, confirm, verify, restore' 9
$script:Subtitle.ForeColor=[System.Drawing.Color]::FromArgb(211,222,233)
$script:Subtitle.Location=New-Object System.Drawing.Point(20,46)
$script:Subtitle.Anchor='Top,Left,Right'
$script:Subtitle.Size=New-Object System.Drawing.Size(1160,23)
$head.Controls.Add($title);$head.Controls.Add($script:Subtitle)
$root.Controls.Add($head,0,0)

$toolbar=New-Object System.Windows.Forms.FlowLayoutPanel
$toolbar.Dock='Fill';$toolbar.FlowDirection='LeftToRight';$toolbar.WrapContents=$false
$toolbar.AutoScroll=$true;$toolbar.Padding=New-Object System.Windows.Forms.Padding(8,2,4,0)
$toolbar.BackColor=[System.Drawing.Color]::FromArgb(231,236,241)
$buttonOpen=New-Button 'Open report' 116
$script:ButtonScan=New-Button 'AUDIT: New snapshot' 171
$buttonCompare=New-Button 'Compare report' 136
$buttonExport=New-Button 'Export visible CSV' 149
$script:ButtonStage=New-Button 'SET: Stage control' 166
$script:ButtonSettings=New-Button 'Open Settings' 124
$script:ButtonDocs=New-Button 'Microsoft docs' 125
foreach($b in @($buttonOpen,$script:ButtonScan,$buttonCompare,$buttonExport,$script:ButtonStage,$script:ButtonSettings,$script:ButtonDocs)) {
    [void]$toolbar.Controls.Add($b)
}
$root.Controls.Add($toolbar,0,1)

$body=New-Object System.Windows.Forms.TableLayoutPanel
$body.Dock='Fill';$body.RowCount=1;$body.ColumnCount=2
[void]$body.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',240)))
[void]$body.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
[void]$body.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
$root.Controls.Add($body,0,2)

$left=New-Object System.Windows.Forms.TableLayoutPanel
$left.Dock='Fill';$left.RowCount=7;$left.ColumnCount=1
$left.Padding=New-Object System.Windows.Forms.Padding(10,10,9,10)
$left.BackColor=[System.Drawing.Color]::FromArgb(239,242,245)
foreach($h in @(25,38,35,25)) {[void]$left.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',$h)))}
[void]$left.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
[void]$left.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',40)))
[void]$left.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',130)))
[void]$left.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
$body.Controls.Add($left,0,0)

$searchLabel=New-Label 'SEARCH ALL FIELDS' 9 $true;$searchLabel.Dock='Fill'
$script:SearchBox=New-Object System.Windows.Forms.TextBox
$script:SearchBox.Dock='Fill';$script:SearchBox.Margin=New-Object System.Windows.Forms.Padding(0,3,0,8)
$script:SearchBox.Font=New-Object System.Drawing.Font('Segoe UI',10)
$searchHint=New-Label 'FILTER CONTROL GROUP' 9 $true;$searchHint.Dock='Fill'
$categoryHint=New-Label 'Select a group; other tabs remain visible.' 8
$categoryHint.Dock='Fill';$categoryHint.ForeColor=[System.Drawing.Color]::DimGray
$script:GroupList=New-Object System.Windows.Forms.ListBox
$script:GroupList.Dock='Fill';$script:GroupList.IntegralHeight=$false
$script:GroupList.BorderStyle='FixedSingle'
$script:GroupList.Font=New-Object System.Drawing.Font('Segoe UI',9)
$script:OnlyAbsent=New-Object System.Windows.Forms.CheckBox
$script:OnlyAbsent.Text='Show unresolved/absent only';$script:OnlyAbsent.Dock='Fill'
$script:OnlyAbsent.Checked=$false
$leftNote=New-Object System.Windows.Forms.TextBox
$leftNote.Multiline=$true;$leftNote.ReadOnly=$true;$leftNote.Dock='Fill'
$leftNote.BorderStyle='None';$leftNote.BackColor=$left.BackColor
$leftNote.Font=New-Object System.Drawing.Font('Segoe UI',8)
$leftNote.Text="AUDIT RULES`r`n`r`nAbsent is not Disabled.`r`nObserved is not Effective.`r`nA running service is not proof of data transmission.`r`n`r`nReports are private."
$left.Controls.Add($searchLabel,0,0);$left.Controls.Add($script:SearchBox,0,1)
$left.Controls.Add($searchHint,0,2);$left.Controls.Add($categoryHint,0,3)
$left.Controls.Add($script:GroupList,0,4);$left.Controls.Add($script:OnlyAbsent,0,5)
$left.Controls.Add($leftNote,0,6)

$script:TabControl=New-Object System.Windows.Forms.TabControl
$script:TabControl.Dock='Fill';$script:TabControl.Padding=New-Object System.Drawing.Point(13,6)
$script:TabControl.Margin=New-Object System.Windows.Forms.Padding(0,7,10,8)
$body.Controls.Add($script:TabControl,1,0)
$script:TabCount=@{}
# Use distinct identifiers for UI controls and script-scope collections.
$script:DetailsByView=@{}

$overview=New-Object System.Windows.Forms.TabPage
$overview.Text='Overview';$overview.Name='Overview';$overview.BackColor=[System.Drawing.Color]::White
$script:TabControl.TabPages.Add($overview)
$script:Tabs.Overview=$overview
$script:OverviewText=New-Object System.Windows.Forms.TextBox
$script:OverviewText.Dock='Fill';$script:OverviewText.Multiline=$true
$script:OverviewText.ReadOnly=$true;$script:OverviewText.ScrollBars='Vertical'
$script:OverviewText.BackColor=[System.Drawing.Color]::White
$script:OverviewText.BorderStyle='None';$script:OverviewText.Font=New-Object System.Drawing.Font('Consolas',10)
$script:OverviewText.Margin=New-Object System.Windows.Forms.Padding(14,14,14,14)
$overview.Controls.Add($script:OverviewText)

foreach($view in @('Controls','Consents','Services','Tasks','Policies','Changes','Plan')) {
    $page=New-Object System.Windows.Forms.TabPage
    $page.Text=switch($view) {'Controls'{'Controls'} 'Consents'{'App permissions'} 'Services'{'Services'} 'Tasks'{'Tasks'} 'Policies'{'Policies'} 'Changes'{'Comparison'} 'Plan'{'Change plan'}}
    $page.Name=$view;$page.BackColor=[System.Drawing.Color]::White
    $script:Tabs[$view]=$page
    [void]$script:TabControl.TabPages.Add($page)
    $layout=New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.RowCount= $(if($view -eq 'Plan'){4}else{3});$layout.ColumnCount=1
    if($view -eq 'Plan') {[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',46)))}
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',31)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',64)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',36)))
    [void]$layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
    $page.Controls.Add($layout)
    if($view -eq 'Plan') {
        $planToolbar=New-Object System.Windows.Forms.FlowLayoutPanel
        $planToolbar.Dock='Fill';$planToolbar.WrapContents=$false;$planToolbar.AutoScroll=$true
        $script:PresetPicker=New-Object System.Windows.Forms.ComboBox
        $script:PresetPicker.DropDownStyle='DropDownList'
        $script:PresetPicker.Width=148
        $script:PresetPicker.Height=28
        $script:PresetPicker.Margin=New-Object System.Windows.Forms.Padding(4,6,2,2)
        $script:ButtonPresetLoad=New-Button 'Load preset' 108
        $script:ButtonPlanExport=New-Button 'SET: Export script' 166
        $script:ButtonPlanApply=New-Button 'SET: Apply in PowerShell...' 210
        $script:ButtonPlanRemove=New-Button 'Remove selected' 132
        $script:ButtonPlanClear=New-Button 'Clear plan' 112
        $script:ButtonPlanRestore=New-Button 'Restore backup...' 150
        [void]$planToolbar.Controls.Add($script:PresetPicker)
        [void]$planToolbar.Controls.Add($script:ButtonPresetLoad)
        foreach($pb in @($script:ButtonPlanExport,$script:ButtonPlanApply,$script:ButtonPlanRemove,$script:ButtonPlanClear,$script:ButtonPlanRestore)) {[void]$planToolbar.Controls.Add($pb)}
        $layout.Controls.Add($planToolbar,0,0)
    }
    $sub=New-Label 'SELECT A ROW FOR DETAILS' 8 $true
    $sub.Dock='Fill';$sub.ForeColor=[System.Drawing.Color]::FromArgb(68,81,99)
    $sub.Padding=New-Object System.Windows.Forms.Padding(8,0,0,0)
    $rowOffset= $(if($view -eq 'Plan'){1}else{0})
    $layout.Controls.Add($sub,0,$rowOffset)
    $script:TabCount[$view]=$sub
    $grid=New-Object System.Windows.Forms.DataGridView
    $grid.Name=$view
    $grid.Dock='Fill';$grid.Margin=New-Object System.Windows.Forms.Padding(5,0,5,6)
    $grid.ReadOnly=$true;$grid.MultiSelect=$false
    $grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false
    $grid.AllowUserToResizeRows=$false;$grid.RowHeadersVisible=$false
    $grid.SelectionMode='FullRowSelect';$grid.AutoGenerateColumns=$false
    $grid.BackgroundColor=[System.Drawing.Color]::White
    $grid.BorderStyle='FixedSingle';$grid.ColumnHeadersHeightSizeMode='AutoSize'
    $grid.RowTemplate.Height=27
    $grid.EnableHeadersVisualStyles=$false
    $grid.ColumnHeadersDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(232,238,245)
    foreach($spec in $script:RowSpecs[$view]) {
        $column=New-Object System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name=[string]$spec[0];$column.HeaderText=[string]$spec[1]
        $column.Width=[int]$spec[2];$column.MinimumWidth=68
        $column.SortMode='Automatic'
        [void]$grid.Columns.Add($column)
    }
    $layout.Controls.Add($grid,0,(1+$rowOffset))
    $detailsTextBox=New-Object System.Windows.Forms.TextBox
    $detailsTextBox.Dock='Fill';$detailsTextBox.Multiline=$true;$detailsTextBox.ReadOnly=$true
    $detailsTextBox.ScrollBars='Vertical';$detailsTextBox.WordWrap=$true
    $detailsTextBox.BackColor=[System.Drawing.Color]::FromArgb(251,252,254)
    $detailsTextBox.BorderStyle='FixedSingle'
    $detailsTextBox.Margin=New-Object System.Windows.Forms.Padding(5,2,5,7)
    $detailsTextBox.Font=New-Object System.Drawing.Font('Consolas',9)
    $layout.Controls.Add($detailsTextBox,0,(2+$rowOffset))
    $script:ViewGrid[$view]=$grid
    $script:DetailsByView[$view]=$detailsTextBox
    # Per-control event uses the sender's stable Name, not a closed-over loop variable.
    $grid.Add_SelectionChanged({
        try { Refresh-Details -View ([string]$this.Name) }
        catch { Set-Status ('Could not render row details: '+$_.Exception.Message) }
    })
}

$footer=New-Object System.Windows.Forms.Panel
$footer.Dock='Fill';$footer.BackColor=[System.Drawing.Color]::FromArgb(27,41,57)
$script:StatusText=New-Label 'Ready - read-only; stage changes only after inspection.' 8
$script:StatusText.ForeColor=[System.Drawing.Color]::White
$script:StatusText.Dock='Fill'
$script:StatusText.Padding=New-Object System.Windows.Forms.Padding(12,0,0,0)
$footer.Controls.Add($script:StatusText);$root.Controls.Add($footer,0,3)

$buttonOpen.Add_Click({ Pick-Report })
$buttonCompare.Add_Click({ Pick-Report -Compare $true })
$buttonExport.Add_Click({ try { Export-CurrentView } catch { Show-Error $_.Exception.Message } })
$script:ButtonStage.Add_Click({try {Stage-SelectedControl} catch { Show-Error $_.Exception.Message }})
$script:ButtonPresetLoad.Add_Click({try {Stage-Preset} catch {Show-Error $_.Exception.Message}})
$script:ButtonPlanExport.Add_Click({try {Export-PlanDialog} catch { Show-Error $_.Exception.Message }})
$script:ButtonPlanApply.Add_Click({try {Start-PlanApplication} catch { Show-Error $_.Exception.Message }})
$script:ButtonPlanRemove.Add_Click({try {Remove-SelectedStage} catch { Show-Error $_.Exception.Message }})
$script:ButtonPlanClear.Add_Click({if($script:Staged.Count -gt 0 -and [System.Windows.Forms.MessageBox]::Show('Clear the staged plan?','Clear plan','YesNo','Question') -eq [System.Windows.Forms.DialogResult]::Yes) {$script:Staged=@{};Update-Grid -View 'Plan';Set-Status 'Staged plan cleared; no Windows settings modified.'}})
$script:ButtonPlanRestore.Add_Click({try {Start-BackupRestore} catch { Show-Error $_.Exception.Message }})
$script:ButtonScan.Add_Click({ Start-FreshAudit })
$script:ButtonSettings.Add_Click({
    try { Start-SettingsPage -Uri $script:CurrentSettings }
    catch { Show-Error $_.Exception.Message }
})
$script:ButtonDocs.Add_Click({Open-Documentation -Url $script:CurrentUrl})
$script:SearchBox.Add_TextChanged({ if($null -ne $script:CurrentReport) {foreach($v in @('Controls','Consents','Services','Tasks','Policies','Changes')) {Update-Grid -View $v}} })
$script:GroupList.Add_SelectedIndexChanged({ if($null -ne $script:CurrentReport) {Update-Grid -View 'Controls'} })
$script:OnlyAbsent.Add_CheckedChanged({if($null -ne $script:CurrentReport) {Update-Grid -View 'Controls'}})
$script:TabControl.Add_SelectedIndexChanged({
    $script:SelectedView=[string]$script:TabControl.SelectedTab.Name
    $script:ButtonSettings.Enabled=$false;$script:ButtonDocs.Enabled=$false;$script:ButtonStage.Enabled=$false
    $script:CurrentUrl='';$script:CurrentSettings=''
    if($script:SelectedView -ne 'Overview') {Refresh-Details -View $script:SelectedView}
})
$script:Form.Add_KeyDown({
    param($sender,$e)
    if($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::O) {Pick-Report;$e.Handled=$true}
    elseif($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::F) {$script:SearchBox.Focus();$e.Handled=$true}
    elseif($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::E) {Export-CurrentView;$e.Handled=$true}
    elseif($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) {Start-FreshAudit;$e.Handled=$true}
})
$script:ScanTimer=New-Object System.Windows.Forms.Timer
$script:ScanTimer.Interval=750
$script:ScanTimer.Add_Tick({ try {Finish-FreshAudit} catch {$script:ScanTimer.Stop();Show-Error $_.Exception.Message} })
$script:Form.Add_FormClosing({
    param($sender,$e)
    if($null -ne $script:ScanProcess -and -not $script:ScanProcess.HasExited) {
        $answer=[System.Windows.Forms.MessageBox]::Show(
            'The read-only collector is still running. Close the explorer and leave the collector running?',
            'Audit in progress',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Question)
        if($answer -ne [System.Windows.Forms.DialogResult]::Yes) { $e.Cancel=$true }
    }
})

$script:ButtonDocs.Enabled=$false;$script:ButtonSettings.Enabled=$false;$script:ButtonStage.Enabled=$false
try { Load-ChangeCatalog } catch { $script:ChangeCatalog=@{}; Show-Error ('Staging is unavailable, but auditing remains available: '+$_.Exception.Message) }
try { Load-PrivacyPresets } catch { $script:PresetCatalog=@{}; $script:ButtonPresetLoad.Enabled=$false; Show-Error ('Preset loading unavailable: '+$_.Exception.Message) }
Set-Categories
Update-Overview
try {
    $initial=Find-InitialReport
    if($initial) { Load-PrimaryReport -Path $initial }
} catch {
    Show-Error ('The initial report could not be loaded: '+$_.Exception.Message)
}
[void]$script:Form.ShowDialog()
$script:ScanTimer.Dispose()
$script:Form.Dispose()
