#!/usr/bin/env python3
"""Offline public-release validation; never reads actual user audit reports."""
from pathlib import Path
import base64, hashlib, json, re, zipfile

root=Path(__file__).resolve().parent
read=lambda p:(root/p).read_text(encoding='utf-8-sig')
observations=json.loads(read('PrivacyControls.json'))
changes=json.loads(read('PrivacyChangeCatalog.json'))
presets=json.loads(read('PrivacyPresets.json'))
assert observations['Schema']=='win11-privacy-audit.catalog.v1'
assert changes['Schema']=='win11-privacy-change-catalog.v1'
assert presets['Schema']=='win11-privacy-presets.v1'
controls=observations['Controls'];rules=changes['Entries'];profiles=presets['Profiles']
assert len(controls)==89 and len(rules)==25 and len(profiles)==5
assert len({c['Id'] for c in controls})==len(controls)
assert len({c['Id'] for c in rules})==len(rules)
control_map={c['Id']:c for c in controls}
engine=read('Win11-PrivacyPlanTemplate.ps1')
for row in rules:
    rid=row['Id']
    assert rid in control_map
    assert row['Kind']=='DWord'
    assert (row['Path'],row['Name'])==(control_map[rid]['Path'],control_map[rid]['Name'])
    allowed=[c['Value'] for c in row['Choices']]
    assert len(allowed)>0 and len(set(allowed))==len(allowed)
    assert all(type(v) is int and 0<=v<2**31 for v in allowed)
    assert "$rules['"+rid+"']=New-Rule" in engine, rid
expected=['permissive','casual','nominal','secure','restrictive']
assert [p['Id'] for p in profiles]==expected
rules_map={r['Id']:r for r in rules}
for profile in profiles:
    assert len(profile['Targets']) in (24,25)
    assert len({t['Id'] for t in profile['Targets']})==len(profile['Targets'])
    for t in profile['Targets']:
        assert t['Id'] in rules_map
        assert t['Target'] in [x['Value'] for x in rules_map[t['Id']]['Choices']]
    assert (root/'PresetDefinitions'/(profile['Id'].title()+'.json')).is_file()

source_audit=read('Invoke-Win11PrivacyAudit.ps1')
core_audit=read('Core/PrivacyAudit.Core.ps1')
core_set=read('Core/PrivacySet.Core.ps1')
ui=read('Win11-PrivacySetAndAudit.ps1')
export_all=read('Export-All-PrivacyPresets.ps1')
export_one=read('New-Win11PrivacySetPlan.ps1')
assert "Core\\PrivacyAudit.Core.ps1" in source_audit
assert "Core\\PrivacySet.Core.ps1" in ui
assert "Core\\PrivacySet.Core.ps1" in export_one
assert 'New-Win11PrivacySetPlan.ps1' in export_all
assert 'New-PrivacySetPlanJson' in ui and 'New-PrivacySetPlanJson' in export_one
assert 'Export-PrivacySetScript' in ui and 'Export-PrivacySetScript' in export_one
assert 'Get-PrivacySetStages' in ui and 'Get-PrivacySetStages' in export_one
assert 'New-ItemProperty' not in core_set and 'Set-ItemProperty' not in core_set
assert 'New-ItemProperty' not in core_audit and 'Set-ItemProperty' not in core_audit
assert 'New-ItemProperty' not in source_audit and 'Set-ItemProperty' not in source_audit
assert 'Write-Warning "SKIP ${id}:' in engine
assert 'KeyExists=$false' in engine and 'KeyExists=$true' in engine
assert "ParameterSetName -ne 'Apply'" in engine
assert 'Check-Ownership -Data $plan -Os $os' in engine
assert 'New-ItemProperty' in engine and 'Remove-ItemProperty' in engine
assert '[System.Management.Automation.Language.Parser]::ParseInput' in core_set
assert 'OneSyncSvc_*' in core_audit
assert 'Win11-PrivacySetAndAudit.ps1' in read('Launch-PrivacySetAndAudit.cmd')
assert 'Launch-PrivacySetAndAudit.cmd' in read('Launch-PrivacyExplorer.cmd')
assert 'Win11-PrivacySetAndAudit.ps1' in read('Win11-PrivacyExplorer.ps1')
assert 'WindowsUBR' in core_set and 'WindowsUBR' in engine
assert 'Microsoft Windows 11' not in core_set  # no embedded actual machine baseline
assert 'Test-PrivacyCore.ps1' in read('Test-PublicPackage.ps1')

# Validate the inert source engine as it would be exported. No execution.
assert engine.count("$planEncoded = '__PLAN_JSON_BASE64__'")==1
synthetic={'Schema':'win11-privacy-change-plan.v1','HostName':'PUBLIC_TEST_ONLY',
           'UserSid':'PUBLIC_TEST_ONLY','WindowsBuild':22631,'WindowsUBR':'7711',
           'GeneratedUtc':'SENTINEL_SYNTHETIC', 'Items':[
           {'Id':rules[0]['Id'],'Target':rules[0]['Choices'][0]['Value'],
            'ExpectedStatus':'ABSENT_VALUE','ExpectedValue':'SENTINEL_ABSENT'}]}
payload=base64.b64encode(json.dumps(synthetic).encode()).decode('ascii')
compiled=engine.replace('__PLAN_JSON_BASE64__',payload)
assert '__PLAN_JSON_BASE64__' not in compiled
assert json.loads(base64.b64decode(payload))==synthetic
for f in sorted(root.rglob('*.ps1')):
    text=f.read_text(encoding='utf-8-sig')
    # A delimiter count is a weak smoke check, NOT a PowerShell parse.
    assert text.count('{')==text.count('}'),f
    assert text.count('(')==text.count(')'),f
    assert text.count('[')==text.count(']'),f

# Actual machine-derived data must not be committed in this public package.
forbidden={'PrivacyAudit.json','HostInventory.json','Controls.csv','CapabilityConsentAggregates.csv',
           'Services.csv','Tasks.csv','PolicyNames.csv'}
for f in root.rglob('*'):
    if not f.is_file():continue
    assert f.name not in forbidden,f
    assert not re.match(r'(?i)^(PrivacyPlan_|Backup_).+\.(?:ps1|json)$',f.name),f
    assert not any(d in f.parts for d in ('GeneratedPlans','Backups','AuditSnapshots','PrivateData')),f
    if f.suffix.lower() in ('.ps1','.json','.md','.cmd','.csv','.txt','.py'):
        text=f.read_text(encoding='utf-8-sig')
        assert not re.search(r'(?i)privateuser[-_]\d+',text),f
        assert not re.search(r'(?i)C:\\Users\\(?:privateuser|[^\\\s"\']+)',text),f
        assert not re.search(r'(?i)S-1-5-21-(?:\d+-){2}\d+',text),f
        assert not re.search(r'(?i)[\w.%-]+@[\w.-]+\.[a-z]{2,}',text),f

# Manifest compares every byte, except itself. Manifest generated at packaging time.
manifest=root/'MANIFEST.sha256'
if manifest.is_file():
    lines=[x.split('  ',1) for x in manifest.read_text(encoding='ascii').splitlines() if x.strip()]
    listed={f:sha for sha,f in lines}
    actual={str(f.relative_to(root)).replace('\\','/'):hashlib.sha256(f.read_bytes()).hexdigest()
            for f in root.rglob('*') if f.is_file() and f!=manifest and '__pycache__' not in f.parts}
    assert listed==actual, 'SHA-256 manifest mismatch'
print(f'PASS: {len(controls)} audit controls, {len(rules)} write allowlist rules, {len(profiles)} profiles')
print('PASS: audit/set separation, catalog agreement, private-data exclusion, synthetic export')
print('LIMIT: native Windows PowerShell parsing, WinForms GUI, and registry I/O untested here.')
