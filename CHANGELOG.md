# Changelog

## v2.0 — Project rename (2026-11-28)

- Project title: **Windows Privacy Set and Audit**.
- Proposed GitHub repository: `dastardlyrat/windows-privacy-set-and-audit`.
- Canonical launch entry point: `Launch-PrivacySetAndAudit.cmd`.
- Canonical GUI script: `Win11-PrivacySetAndAudit.ps1`.
- The original launch filenames remain as compatibility wrappers.
- Private application-data paths under `Win11PrivacyExplorer` remain unchanged for compatibility with existing plans and backups.
- No changes to the audit catalog, five presets, settings allowlist, or execution engine behavior.
- This is a renamed distributable, not evidence of a GitHub publication.


## v2.0 — Audit / Set refactor (2026-11-28)

- Split the original large audit collector into `Core/PrivacyAudit.Core.ps1` plus a short read-only `Invoke-Win11PrivacyAudit.ps1` entrypoint.
- Added `Core/PrivacySet.Core.ps1` for the common report validation, plan staging, allowlisted target validation, host-bound plan generation and parser-validated script export.
- Reused Set core in both GUI and standalone CLI exporter; removed duplicated bulk-profile plan construction.
- Added `New-Win11PrivacySetPlan.ps1` for one-profile, command-line plan generation.
- Kept the existing 89 observed privacy controls, 25 write allowlist entries, and five generic profiles.
- Recognized suffixed per-user service instances (`OneSyncSvc_*`) in the service audit, instead of reporting the unsuffixed name absent.
- Changed task-inventory exception status to `NOT_FOUND_OR_UNAVAILABLE` rather than conflating all exceptions with confirmed absence.
- Strengthened generated-script baseline checks: `ABSENT_KEY` and `ABSENT_VALUE` are now distinct; new plans are also bound to the observed Windows UBR update revision.
- Preserved the standalone execution engine's fixed registry path and value allowlist, explicit `-Apply`, confirmation, backup, read-back verification, and guarded restoration.
- Added native Windows PowerShell parser and synthetic plan test harnesses; added offline public data and source-boundary validation.
- Public package contains source/catalogs/tests only. No actual machine audit, local export or recovery backup included.

### Compatibility

Reads audit reports with schema `win11-privacy-audit.report.v1` (including the previously uploaded 89-control report). Existing generated scripts are not modified by this refactor. Regenerate them from a fresh audit to receive UBR and key-existence drift checks.

### Not yet verified

- PowerShell 5.1 AST parsing and GUI startup on a real Windows host
- Elevated registry application and rollback in a disposable Windows 11 VM
- All OS policy precedence and runtime-effective privacy claims

Do not describe this release as Windows-runtime-certified.
