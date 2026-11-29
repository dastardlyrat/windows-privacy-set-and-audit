# Complete profile target matrix

Values are source catalog DWORD targets, not observed effective states. `UNCHANGED` means the profile does not stage this setting. Recall actions are excluded by the build guard on Windows 11 build 22631.

| ID | Permissive | Casual | Nominal | Secure | Restrictive |
|---|---:|---:|---:|---:|---:|
| `diagnostics.policy.allow_diagnostic_data` | `3` | `1` | `1` | `0` | `0` |
| `diagnostics.policy.donotshowfeedbacknotifications` | `0` | `0` | `1` | `1` | `1` |
| `diagnostics.user.tailored_experiences` | `1` | `0` | `0` | `0` | `0` |
| `diagnostics.user.tailored_policy` | `0` | `0` | `1` | `1` | `1` |
| `general.advertising_id.policy` | `0` | `1` | `1` | `1` | `1` |
| `general.language_list_opt_out` | `0` | `0` | `1` | `1` | `1` |
| `general.app_launch_tracking` | `1` | `1` | `1` | `0` | `0` |
| `general.policy.consumer_features` | `0` | `0` | `1` | `1` | `1` |
| `clipboard.user.history` | `1` | `1` | `1` | `0` | `0` |
| `clipboard.policy.allow_history` | `1` | `1` | `1` | `1` | `0` |
| `clipboard.policy.cross_device` | `1` | `1` | `0` | `0` | `0` |
| `location.policy.disable_location` | `0` | `0` | `0` | `0` | `1` |
| `apppolicy.camera` | `0` | `0` | `0` | `0` | `2` |
| `apppolicy.microphone` | `0` | `0` | `0` | `0` | `2` |
| `apppolicy.location` | `0` | `0` | `0` | `0` | `2` |
| `cloud.delivery_optimization_download_mode` | `1` | `1` | `0` | `0` | `0` |
| `cloud.connected_devices_policy` | `1` | `1` | `1` | `0` | `0` |
| `cloud.widgets` | `1` | `1` | `0` | `0` | `0` |
| `edge.policy.personalizationreportingenabled` | `1` | `0` | `0` | `0` | `0` |
| `edge.policy.userfeedbackallowed` | `1` | `1` | `1` | `0` | `0` |
| `edge.policy.trackingprevention` | `1` | `2` | `2` | `3` | `3` |
| `edge.policy.blockthirdpartycookies` | `0` | `0` | `0` | `1` | `1` |
| `edge.policy.searchsuggestenabled` | `1` | `1` | `1` | `0` | `0` |
| `edge.policy.syncdisabled` | `0` | `0` | `0` | `1` | `1` |
| `ai.recall.disable_snapshots` | `UNCHANGED` | `UNCHANGED` | `UNCHANGED` | `1` | `1` |
