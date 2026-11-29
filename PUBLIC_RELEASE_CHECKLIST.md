# Public release verification and publication checklist

- [x] Removed real audit snapshot and host-service/task inventories.
- [x] Split AUDIT and SET planning into separate reusable cores.
- [x] Kept five generic profile definitions and 25-control fixed allowlist.
- [x] No machine-specific generated plans, SIDs or backups packaged.
- [x] Audits, CSV exports, plans and backups default to user-local AppData.
- [x] GUI never automatically loads an audit on first launch.
- [x] Scripts reject output paths under the application folder.
- [x] Included source, profile matrix, test script and SHA-256 manifest.
- [x] Static PII/key/path scans and catalog/profile consistency checks.
- [ ] Run actual Windows PowerShell 5.1 parser tests on Windows.
- [ ] Smoke-test WinForms launch, new audit, open report, stage preset and export.
- [ ] Test a change in a disposable VM; verify backup, rollback, and policy precedence.
- [ ] Review software licensing/third-party notices and sign the binaries/scripts if distributing professionally.
- [x] Prepare a separate sanitized repository source package and publication instructions.
- [ ] Confirm remote repository creation and initial publication on GitHub.

**Release is PUBLIC-SOURCE / OFFLINE-VALIDATED, NOT Windows-runtime-certified.**
Machine-local reports, plans and backups must never be copied into a public upload.
