# Windows Privacy Set and Audit — change matrix (legacy v1.2 rules) — change matrix

The 89-entry read-only audit is broader than the **25-entry controlled write allowlist**. Each entry below requires an explicit target value; none are applied by default.

| ID | Scope | Impact | Allowed values |
|---|---|---|---|
| `diagnostics.policy.allow_diagnostic_data` | Machine | High | 0 / 1 / 3 |
| `diagnostics.policy.donotshowfeedbacknotifications` | Machine | Low | 0 / 1 |
| `diagnostics.user.tailored_experiences` | Current user | Low | 0 / 1 |
| `diagnostics.user.tailored_policy` | Current user | Low | 1 / 0 |
| `general.advertising_id.policy` | Machine | Low | 1 / 0 |
| `general.language_list_opt_out` | Current user | Low | 1 / 0 |
| `general.app_launch_tracking` | Current user | Low | 0 / 1 |
| `general.policy.consumer_features` | Machine | Low | 1 / 0 |
| `clipboard.user.history` | Current user | Medium | 0 / 1 |
| `clipboard.policy.allow_history` | Machine | Medium | 0 / 1 |
| `clipboard.policy.cross_device` | Machine | Medium | 0 / 1 |
| `location.policy.disable_location` | Machine | High | 1 / 0 |
| `apppolicy.camera` | Machine | High | 0 / 2 |
| `apppolicy.microphone` | Machine | High | 0 / 2 |
| `apppolicy.location` | Machine | High | 0 / 2 |
| `cloud.delivery_optimization_download_mode` | Machine | Medium | 0 / 1 |
| `cloud.connected_devices_policy` | Machine | Medium | 0 / 1 |
| `cloud.widgets` | Machine | Low | 0 / 1 |
| `edge.policy.personalizationreportingenabled` | Machine | Low | 0 / 1 |
| `edge.policy.userfeedbackallowed` | Machine | Low | 0 / 1 |
| `edge.policy.trackingprevention` | Machine | Medium | 1 / 2 / 3 |
| `edge.policy.blockthirdpartycookies` | Machine | Medium | 0 / 1 |
| `edge.policy.searchsuggestenabled` | Machine | Low | 0 / 1 |
| `edge.policy.syncdisabled` | Machine | Medium | 1 / 0 |
| `ai.recall.disable_snapshots` | Machine | High | 1 |

## Not managed automatically

- **WER and crash reporting:** retained as read-only because changes could obscure failure diagnostics and the supplied snapshot has WER disabled with automatic-consent level 4.
- **Service start modes and scheduled tasks:** read-only, no service optimization by blanket disabling.
- **Internal Capabilities/ConsentStore records:** not edited. Camera/microphone/location changes use documented machine policy, not arbitrary user-consent record mutations.
- **Recall on Windows build 22631:** present in catalog for later build, but is blocked by build guard.
- **Legacy or obsolete Edge MetricsReportingEnabled:** no write rule.
- **Undocumented ContentDeliveryManager switches:** read-only until individually verified.
- **Antivirus, firewall, BitLocker, UAC, Windows Update, AppX removal:** deliberately excluded.

## Execution semantics

- Absent key/value is a distinct observed state, not an assumption that a feature is off.
- If any recorded baseline differs from the current registry, a staged script stops without making changes.
- A complete backup precedes the first write. Each change gets a read-back verification.
- Only one fixed DWORD value per selected ID; no arbitrary path, type, data, or command expression is permitted in plans.
- Restores are guarded by host, user, path, and current value to avoid overwriting later administrative changes.


**v1.3:** Five named presets in `PrivacyPresets.json`. Every preset is validated against this unchanged allowlist before staging and before export.
