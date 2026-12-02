# Windows Privacy Set and Audit

**Public discovery:** [Research directory](https://dastardlyrat.github.io/research.html) · [Machine index](https://dastardlyrat.github.io/machine.html) · [Component map](https://dastardlyrat.github.io/repositories/windows-privacy-set-and-audit/index.json). Reference-only navigation; no execution or production authority.

**Refactor v2.0 — Windows 11 privacy auditing and controlled setting changes**

A Windows PowerShell 5.1 / WinForms desktop utility for observing privacy-relevant Windows 11 configuration, staging explicit choices, exporting self-contained guarded scripts, and restoring prior settings from backups.

## Two separate operations

**AUDIT** is read-only. It inventories 89 curated privacy controls, consent-category aggregates, selected policy names, services, and scheduled tasks. It saves private JSON/CSV files in the user's local profile, not the application directory.

**SET** accepts an audit report and a reviewed control target or one of five declarative profiles. It validates control IDs, registry paths, permitted DWORD values, Windows build applicability and the observation's status. It **generates a private standalone `.ps1`**; no system modifications occur during export. The standalone script previews by default, and requires `-Apply` to request changes and a pre-change backup. Restore is separate.

Both workflows share tested routines: `Core/PrivacyAudit.Core.ps1` and `Core/PrivacySet.Core.ps1`. Details: [ARCHITECTURE.md](ARCHITECTURE.md).

### Project name and compatibility

Project title: **Windows Privacy Set and Audit**. Proposed public repository: `dastardlyrat/windows-privacy-set-and-audit`.

The primary launcher is `Launch-PrivacySetAndAudit.cmd`. The prior `Launch-PrivacyExplorer.cmd`
and `Win11-PrivacyExplorer.ps1` are retained as compatibility entry points. Local plan,
backup and audit storage continues to use the historic `Win11PrivacyExplorer` application-data
folder. This avoids orphaning existing private recovery material and is not an embedded user identity.

### Requirements

- Windows 11, 64-bit Windows PowerShell 5.1 with .NET Framework WinForms.
- Administrator privileges *only* when applying machine-scoped settings. Reading all keys and tasks may also require elevated permissions on some systems.
- No third-party PowerShell modules needed for the GUI or basic collector.

### GUI

Extract the public package into a dedicated directory and launch `Launch-PrivacySetAndAudit.cmd`. **No audit runs and no settings change on launch.** From the GUI, run a read-only audit (F5) or load a report, compare snapshots, inspect each setting, then select the SET plan tab for staging and export. The GUI can launch generated scripts visibly; success is never assumed from launching.

### Command line

```powershell
# AUDIT - reads settings and saves a private report under LOCALAPPDATA
.\Invoke-Win11PrivacyAudit.ps1

# SET - generate one guarded script (no system changes)
.\New-Win11PrivacySetPlan.ps1 -Profile Nominal -ReportPath 'C:\Private\PrivacyAudit.json'

# Alternative - export all five profiles to the user's private GeneratedPlans directory
.\Export-All-PrivacyPresets.ps1 -ReportPath 'C:\Private\PrivacyAudit.json'

# Preview the script
& "$env:LOCALAPPDATA\Win11PrivacyExplorer\GeneratedPlans\Privacy-nominal.ps1"

# Explicit apply after reviewing its contents; Windows may ask for admin rights
& "$env:LOCALAPPDATA\Win11PrivacyExplorer\GeneratedPlans\Privacy-nominal.ps1" -Apply

# Dry-run of apply
& "$env:LOCALAPPDATA\Win11PrivacyExplorer\GeneratedPlans\Privacy-nominal.ps1" -Apply -WhatIf
```

Preview always comes before actual modification. Use a script's printed recovery backup and `-RestorePath` to attempt guarded restoration. Multiple writes are not atomic, so review impact and make an independent Windows system backup when appropriate.

### Five profiles

Permissive, Casual, Nominal, Secure and Restrictive are **different policy targets, not security guarantees**. Permissive relaxes restrictions. Restrictive can interfere with camera, microphone, location, clipboard and app functionality. They only stage controls present in the public 25-setting write allowlist. Unsupported build entries are skipped.

### Privacy boundaries

- The **public release contains no real audit report**, machine identifiers, application names, generated host-bound scripts, or backups.
- User-created reports, exported plans and backups are **private**. Encoded plan data is base64, **not encryption**.
- A registry value alone does not establish actual data transmission, effective consent, or policy precedence. Absent is not the same as off.
- No changes are made to Defender, Firewall, UAC, or Windows Update services.
- An older audit should be refreshed after a Windows update or a policy change. The engine validates baseline drift and host identity.

### Verification

```powershell
# Native PowerShell parser and synthetic staging tests (Windows)
.\Test-PublicPackage.ps1
```

`python validate_public.py` runs offline structural tests and checks the public bundle for accidentally included private data. **Static checks are not Windows runtime verification.** Neither actual Windows registry writes nor GUI startup were tested in the artifact-building environment.

### Scope and support

The 89-curated-control inventory is not an exhaustive audit of every Windows, browser, Microsoft account, or application privacy feature. The observed build support is version-dependent; consult the Microsoft documentation linked in the catalogs. See [ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md), and [PUBLIC_RELEASE_CHECKLIST.md](PUBLIC_RELEASE_CHECKLIST.md).

No software license has been selected yet; see `LICENSE_STATUS.md` before redistribution under an open-source license.
