# Windows Privacy Set and Audit — Audit / Set architecture (v2)

## Separation of responsibility

| Layer | Files | Authority | Output |
| --- | --- | --- | --- |
| `AUDIT` entrypoint | `Invoke-Win11PrivacyAudit.ps1` | Read configured values, never change host settings | Private JSON/CSV under `%LOCALAPPDATA%` |
| `AUDIT` core | `Core/PrivacyAudit.Core.ps1` | Registry observations; consent aggregation; policy-name, service and task discovery | In-memory records |
| `SET` planning core | `Core/PrivacySet.Core.ps1` | Validate report, catalog IDs, paths, target values, build support; export a script | Private host-bound `.ps1` |
| `SET` CLI | `New-Win11PrivacySetPlan.ps1`, `Export-All-PrivacyPresets.ps1` | Construct plans using shared core | Private scripts; no registry modifications |
| `SET` execution engine | `Win11-PrivacyPlanTemplate.ps1` | Fixed 25-rule allowlist, recheck registry baseline, confirm, back up, apply, verify, restore | Explicit Windows registry writes *only under -Apply or -RestorePath* |
| GUI composition | `Win11-PrivacySetAndAudit.ps1` | Expose AUDIT, compare, stage SET, preview and launch explicit execution | No direct registry writes |

The **Audit → Set** boundary is data, not code. The audit report is an observation and is not trusted to supply registry paths for execution. The set catalog is informational to the GUI; the standalone execution engine maintains its own fixed rule table. The static test suite verifies these agree.

## Behavioral contract

1. An absent registry key or value is **not** evidence that the privacy feature is off. Distinguish `ABSENT_KEY`, `ABSENT_VALUE`, `OBSERVED`, `READ_ERROR`, and build inapplicability.
2. Changes to user privacy controls may be superseded by domain policy, MDM, application state, or service behavior. The software cannot assert effective network privacy from registry reads.
3. Profiles are *proposals* and some intentionally relax restrictions; merely opening a profile makes no changes.
4. Generated scripts contain the local computer name and user SID (base64 **encoding**, not encryption). Store them privately.
5. Preview is default. Apply requires `-Apply`, Windows identity/build checks, a drift check, a saved backup, confirmation, and read-back verification. Administrative rights are required for machine changes.
6. Restoration is guarded against overwriting values changed since application; keys created by application are not automatically deleted.
7. Applying multiple entries is **not transactionally atomic**: failure can leave an applied prefix. Backups are generated before the first change. The script stops and indicates how to restore.
8. No security-control shutdown (Defender, Firewall, UAC, Windows Update) is included in the write catalog.

## Stable schemas

- Audit catalog `win11-privacy-audit.catalog.v1` → report `win11-privacy-audit.report.v1`
- Writable catalog `win11-privacy-change-catalog.v1`
- Presets `win11-privacy-presets.v1`
- Generated plan `win11-privacy-change-plan.v1`
- Recovery backup `win11-privacy-plan.backup.v1`

No schema migrations are required to read previous v1 audit reports. New plans also include `WindowsUBR`, used to reject stale plans after an OS update; older plans without this field remain readable but should be regenerated.

## Verification

- Offline `python validate_public.py`: package composition, schema, catalog invariants, source boundaries, privacy scan, generated-plan rendering and tests.
- On 64-bit Windows PowerShell 5.1, `./Test-PublicPackage.ps1`: parser checks for all `.ps1` files and synthetic plan; runs synthetic plan-stage contract tests without changing settings.
- Windows GUI and actual registry modifications require separate user-host acceptance tests. No such runtime execution has been carried out here.

## Scope

The 89 observed controls are a curated catalog, **not an exhaustive machine privacy inspection**. Application consent categories are aggregated without collecting application identities. Edge browser runtime preferences and actual network behavior remain outside the collector.
