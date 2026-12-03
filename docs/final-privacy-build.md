# Final build recipe: max local privacy, no cloud sharing, voice kept working

This branch (`final/privacy-voice-clipboard`) is `feature/standalone-voice-in-incognito`
plus nothing code-wise — every patch here already defaults to the config below. This
file just pins down and documents that config as the intended final build, so it isn't
lost or second-guessed next time this gets rebuilt against a newer Gboard.

## The goal

- Gboard keeps learning new words from your own typing (on-device, as normal).
- Nothing about that learning — or anything else — is sent to or trained on by Google.
- Ads, analytics, and tracking hosts are blocked.
- Voice typing and clipboard-paste keep working, including in fields that request
  incognito on their own (browser incognito tabs, password fields, etc).

## Patch options (all defaults — nothing to change)

| Patch | Setting | Why |
|---|---|---|
| **Always incognito mode** | **OFF** (leave default) | This is the one patch you must *not* turn on. It disables Gboard's local personalization/learning entirely — the opposite of "keeps learning." Nothing else here depends on it being on. |
| **Disable telemetry & federated learning** | ON (default) | Force-kills `brella`, `brella_clearcut_log`, `enable_training_cache_metrics_processors` — Gboard's "Improve Gboard" / usage-stats / federated-learning flags — at startup regardless of in-app settings. This is the actual "no sharing to Google" switch; it doesn't touch your local learned dictionary. |
| **Network privacy** | ON, level = `Block ads & telemetry` (`LEVEL_LOCKDOWN`, default) | Redirects the ad/analytics/federated-learning host list to `0.0.0.0`. Deliberately does *not* touch voice typing's hosts (`speechs3proto2-pa.googleapis.com` etc.), GIF search, stickers, or translation — those keep working. |
| **Block tracking and analytics** | ON (default) | A second, narrower tracking/analytics blocklist, same reasoning. |
| **Enable voice typing & clipboard in incognito** | ON (default, from this branch) | Keeps voice/dictation/clipboard working in any field that requests incognito on its own, independent of the "Always incognito" toggle above. |
| **Remove promotional banners** | ON (default) | Cosmetic only — hides nag banners, doesn't touch features. |
| **Toggle feature flags** | ON, curated defaults (default) | See main README's "Toggle feature flags" section — unrelated to privacy/voice, left as shipped. |
| **Change package name** | ON, `d.gboard.himadri` (default) | Needed to sideload next to a preinstalled system Gboard. Unrelated to privacy/voice. |

## Build

Nothing special — just don't pass any flag that would flip "Always incognito mode" on:

```sh
./dboard-build.sh gboard-18.6.9.apk --continue-on-error
```

(or `gboard-18.0.3.apk`, the originally fingerprint-verified version, if 18.6.9 drops a
patch in `build/patch-report.json` you actually need.)

If you're using the `.mpp` bundle through Morphe Manager instead, just leave "Always
incognito mode" switched off in the per-install options screen — everything else can
stay at its shipped default.
