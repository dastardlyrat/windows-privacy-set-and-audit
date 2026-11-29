# Security and privacy boundaries

This project inspects and can generate scripts that modify Windows privacy
policies. Treat generated scripts as privileged configuration changes.

- Run in audit/preview mode before considering any change.
- Do not disable Windows security components as a shortcut to privacy.
- Changes can be overwritten by Group Policy or MDM and affect accessibility,
  application permissions, account synchronization, or diagnostics.
- Generated plans and backups contain private machine identifiers. Base64 is
  not encryption. Do not upload these records to issues, commits, or releases.
- For a potential vulnerability, use GitHub private vulnerability reporting
  if available; do not post credentials or live machine audit reports publicly.

Windows runtime behavior has not been independently validated for this release.
