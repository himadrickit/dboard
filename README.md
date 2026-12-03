# Dboard

An ungoogled, no-telemetry Gboard. A trimmed fork of
[Entree3k/Morning-Entree-Patches](https://github.com/Entree3k/Morning-Entree-Patches) keeping
only its Gboard patches (and the shared code they depend on), rebranded, with the defaults set
so the result is "least Google" out of the box without breaking the features you actually use.

Built with [Morphe](https://morphe.software): patch the official Gboard APK, don't run a
pre-rooted ROM fork or a separate microG stack. No Docker — just a JDK and Gradle, run through
Nix.

## What's in it

Six patches, carried over unmodified in behavior from upstream (only their default on/off state
and a couple of option defaults were changed — see below):

| Patch | Dboard default | What it does |
|---|---|---|
| **Network privacy** | ✅ on, level = "Block ads & telemetry" | Redirects a wide deny-list of ad/analytics/federated-learning hosts to `0.0.0.0`. Voice typing, GIF search, stickers and translation keep working — their hosts are never touched. |
| **Disable telemetry & federated learning** | ✅ on | Forces Gboard's "Improve Gboard" / usage-stats and federated-learning flags off at startup, regardless of in-app settings. |
| **Block tracking and analytics** | ✅ on | A second, narrower host blocklist (tracking/analytics/ads specifically) redirected to `0.0.0.0`. |
| **Remove promotional banners** | ✅ on | Hides the in-keyboard "try this feature" nag banners. Doesn't touch the features themselves. |
| **Toggle feature flags** | ✅ on, see below | Per-feature switches. Dboard ships this patch *enabled* with curated defaults (next section) instead of upstream's all-off. |
| **Always incognito mode** | ⬜ off (opt-in) | Forces Gboard to always run in incognito: no typing-history or personalization, ever. Off by default — it's a bigger UX trade-off than a privacy one, since it also means Gboard never learns new words, and none of Dboard's other privacy patches depend on it. Turn it on yourself if you want it. |
| **Change package name** | ✅ on, package = `d.gboard.himadri`, label = "Dboard" | Installs as a clone next to stock Gboard, under a fixed package id instead of a `.clone` suffix on Gboard's own id, with the visible app name changed too (see below). On by default: most phones ship Gboard preinstalled as a system app, which a sideload can't overwrite without root. |

### Toggle feature flags — curated defaults

Upstream ships every switch off by default (you had to opt in to keep anything). Dboard flips
the ordinary, non-AI typing features on by default and leaves exactly one thing off:

- **Off:** AI writing tools (`enable_writing_tools_v2`) — the one deliberately excluded flag.
- **Off:** Email suggestions from device accounts (`enable_email_provider_completion`) — this is
  specifically autocomplete pulled from the email addresses on accounts registered on the
  device, which is more than UI polish, so it's left opt-in. It is **not** the same thing as
  Gboard learning your own typing: as long as "Always incognito mode" stays off (the Dboard
  default), Gboard's ordinary personal/learned dictionary still picks up email addresses you
  type, exactly the same mechanism it uses to learn any other word — no separate flag needed for
  that, it already works.
- **On:** Android Autofill, number row, fast access bar, grammar checker, multilingual typing,
  settings search, Emojify, semantic emoji search, **Proactive Emoji Kitchen**, expression-moment
  stickers, sticker predictions, dynamic art stickers, **trending GIFs**, CJK text conversion,
  split keyboard.

Every switch is still a normal toggle in Morphe Manager after patching — change any of them per
device.

**Android Autofill + Proton Pass:** the "Android Autofill" switch surfaces the standard Android
Autofill framework as keyboard suggestions. It's provider-agnostic — it shows whatever app is set
as your system Autofill service, so Proton Pass works exactly like any other provider as long as
it's set as the system Autofill service in Android Settings → Passwords (or Proton Pass's own
settings) — Gboard's side of this isn't Proton-Pass-specific at all. This wasn't verified against
a live device/emulator in building this; if it doesn't show up, the first thing to check is
whether Proton Pass is actually the active system Autofill provider.

### What this does *not* touch

Telemetry that Gboard routes through Google Play Services itself (not Gboard's own network
calls) isn't affected by host-blocking — that's a Play Services-level thing, outside what an
APK patch can reach. If you're running Play Services at all, consider a privacy-respecting
replacement (e.g. microG) alongside this; that's a separate concern from Gboard itself.

## Building

No Docker — Nix gives you JDK 21, the Android SDK's `apksigner`/`aapt2`/`adb`, and everything
else via `nix develop`. Two depths, same as a normal Morphe workflow:

- **`make morphe`** — just builds the patch bundle (`.mpp`). Hand it to Morphe Manager on your
  phone and patch there yourself.
- **`make build` / `make release`** — the full "open the APK, apply the patch, compile" pipeline:
  takes a real Gboard APK you provide, applies the bundle with the Morphe CLI, signs the result,
  and writes out `Dboard.apk` — a finished, installable app, no on-device patching step at all.

```sh
cp .env.example .env   # fill in GITHUB_TOKEN (classic PAT, read:packages scope)
nix develop
make morphe                              # just the bundle, out/*.mpp
# — or —
make build GBOARD_APK=gboard.apk         # full pipeline, test/throwaway-signed Dboard.apk
# — or, for a build you'll actually keep installed and update later —
echo "DBOARD_KEYSTORE_PASS=pick-one" >> .env
make release GBOARD_APK=gboard.apk       # same, but real-signed; refuses to run without the password
```

Or one-shot: `nix develop -c make build GBOARD_APK=gboard.apk`.

Get the Gboard APK yourself (e.g. from [APKMirror](https://www.apkmirror.com/apk/google-inc/gboard/));
`make build`/`make release` also accept a split `.apkm`/`.xapk`/`.apks` bundle (merged into one
universal APK automatically via APKEditor, same as Messengram does for Instagram).

**Always cloned.** Both `make morphe`'s bundle (its "Change package name" patch defaults to on —
see `ChangePackageNamePatch.kt`) and `dboard-build.sh` (used by `build`/`release`) install Dboard
under package name **`d.gboard.himadri`** — a fixed id of its own, not stock Gboard's package
(`com.google.android.inputmethod.latin`) with a suffix tacked on — and the app's visible name is
changed to **"Dboard"** too (same patch, `appLabel` option), so it shows up under its own name in
your launcher and in Settings → Apps instead of looking like a second, identical "Gboard" entry.
The icon itself is unchanged — still Gboard's icon, just a different package id and label under
it. Both the package name and the label are configurable options on the same patch if you'd
rather use something else (`packageName` / `appLabel` in `ChangePackageNamePatch.kt`, or as
per-install fields in Morphe Manager when using the `.mpp` bundle).

Almost every phone ships Gboard preinstalled as a system app, which a sideloaded APK can't
overwrite without root — so cloning the package is what makes a plain install actually work,
instead of failing with an install-conflict error. If your device genuinely has no built-in
Gboard, you can turn the clone off per-install from Morphe Manager's own toggle when using the
`.mpp` bundle; the `build`/`release` script path doesn't expose a flag for it (see
`dboard-build.sh`'s header comment for why).

**`make release` also needs a signing key.** The first `make release` call generates
`dboard.keystore` via `make keystore` (gitignored, like `.env`) — **back that file up**, along
with `DBOARD_KEYSTORE_PASS`: every future release has to reuse the exact same keystore, or Android
treats it as a different app and future updates won't install over the old one. `make build`
skips all of this and signs with a disposable test key instead — fine to try things out, not for
anything you intend to keep.

`make tools` fetches the two jars the pipeline needs (Morphe CLI, APKEditor) from their GitHub
releases into `tools/` (gitignored) — `build`/`release` call it automatically the first time.
`make status` shows `.env`/token/keystore-password/tools state at a glance. `make install`
`adb install -r`s the last built `Dboard.apk`.

## Project layout

```
flake.nix, shell.nix        Nix dev shell (JDK 21, Android SDK build-tools/platform-tools, gh/curl/jq/unzip)
.env.example                  copy to .env: GITHUB_TOKEN, optional DBOARD_KEYSTORE_PASS (gitignored)
dboard-build.sh               the full "open APK, apply patch, compile" pipeline (make build/release)
Makefile                      morphe / build / release / tools / keystore / install / status
settings.gradle.kts           Gradle root; wires up the Morphe patches plugin
patches/build.gradle.kts       patch bundle metadata (name, description, license)
patches/src/main/kotlin/
  morningentree/morphe/patches/google/gboard/   the six patches above
  morningentree/morphe/patches/shared/misc/hosts/   shared host-blocking engine
  morningentree/morphe/util/                         bytecode/resource/XML helpers
  util/PatchListGenerator.kt                          generates the patch list for the bundle
```

The Kotlin package names (`morningentree.morphe.*`) are kept as-is from upstream to avoid
rewriting cross-file imports; only the Gradle project name, patch-bundle metadata, and the
defaults above are Dboard's own.

## License

GPL-3.0, same as upstream. See `LICENSE` and `NOTICE` (which also carries Morphe's own
project-name restriction and Dboard's fork attribution).
