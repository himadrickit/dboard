#!/usr/bin/env bash
#
# Dboard build pipeline.
#
#   ./dboard-build.sh <gboard.apk|.apkm|.xapk|.apks> [--install] [--shrink] [--continue-on-error]
#
# Builds the patch bundle (.mpp) from the Gradle project, then applies it to the
# given Gboard APK with the local Morphe CLI, producing ./Dboard.apk.
#
#   The "Change package name" (clone) patch defaults to ON in the bundle
#   itself (patches/.../ChangePackageNamePatch.kt), not just as a CLI flag
#   here: almost every phone ships Gboard preinstalled as a system app, and
#   a patched, user-installed APK can't overwrite a system app without root,
#   so this script always leaves it at that default — nothing to pass, it's
#   already on. If you know your device has no built-in Gboard to collide
#   with and want a non-cloned build, rebuild the bundle with that patch's
#   default flipped to false (or use Morphe Manager's per-install toggle
#   instead of this script, which doesn't expose a disable flag — the
#   Morphe CLI's exact syntax for excluding a default-on patch wasn't
#   something this script could verify, so it isn't guessed at here).
#
#   --install   install the result on the connected ADB device
#   --shrink    drop native libraries for every ABI except DBOARD_KEEP_ABI
#               (default: arm64-v8a), trim resource densities, AND strip
#               locales not listed in dboard-locales.cfg (DBOARD_LOCALES_FILE
#               to override the path) — all via aapt2. Same reasoning as
#               Messengram's build.sh: a device only ever loads the one ABI
#               it matches and the one density bucket it needs, and you only
#               ever read the keyboard's UI in your own languages, so the
#               rest is dead weight, especially from an APKMirror "universal"
#               bundle. resources.arsc is usually the single biggest thing
#               left after ABI/density trimming on an app like Gboard that
#               ships 100+ languages, so the locale list is where most of the
#               remaining size comes from — see dboard-locales.cfg's own
#               header for its keep/strip convention.
#               Requires DBOARD_KEYSTORE_PASS: it edits the APK after the
#               Morphe CLI step, which invalidates the CLI's own throwaway
#               signature, so --shrink always finishes by signing with
#               apksigner, same as a normal keystore-backed build.
#   --continue-on-error
#               Don't abort the whole build if one patch's fingerprint fails
#               to match (usually because the Gboard version you're patching
#               changed the exact code a patch looks for). That one patch is
#               skipped — check build/patch-report.json afterward.
#
# Split bundles: an APKMirror .apkm (or .xapk/.apks) is a zip of base.apk plus
# split APKs. The Morphe CLI patches one APK, so those are merged into a single
# universal APK with APKEditor (tools/APKEditor-*.jar) before patching. The merge
# is cached under build/merged/ and reused while it is newer than the bundle.
#
# Signing: set DBOARD_KEYSTORE_PASS (and optionally DBOARD_KEY_PASS) to sign
# with dboard.keystore. That keystore is PKCS12, which the Morphe CLI cannot
# read (it expects BKS), so the APK is built unsigned and signed with the
# Android SDK's apksigner. Override the keystore/alias with DBOARD_KEYSTORE /
# DBOARD_KEY_ALIAS. Without a keystore password the CLI signs with a
# throwaway key (fine for testing with `make build`, not for `make release`).
set -euo pipefail

source .env
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The CLI jar was renamed morphe-cli-* -> morphe-desktop-* upstream at 1.11; accept both.
CLI="$(ls -t "$DIR"/tools/morphe-cli-*.jar "$DIR"/tools/morphe-desktop-*.jar 2>/dev/null | head -1 || true)"
OUT="$DIR/$(basename "$1" | sed 's/^gboard-/dboard-/')"

if [ -d "/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home" ]; then
    export JAVA_HOME="/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home"
fi

# The patcher dependency lives on GitHub Packages. Credentials come from
# ~/.gradle/gradle.properties (gpr.user/gpr.key) or .env; otherwise fall back
# to the GitHub CLI token if available (needs the read:packages scope).
if [ -z "${GITHUB_TOKEN:-}" ] && command -v gh >/dev/null 2>&1; then
    export GITHUB_TOKEN="$(gh auth token 2>/dev/null || true)"
    export GITHUB_ACTOR="${GITHUB_ACTOR:-$(gh api user --jq .login 2>/dev/null || true)}"
fi

if [ -z "${ANDROID_HOME:-}" ]; then
    for sdk in "$HOME/Library/Android/sdk" "$HOME/Android/Sdk" \
        "/opt/homebrew/share/android-commandlinetools" "/usr/local/share/android-commandlinetools" \
        "${ANDROID_SDK_ROOT:-}"; do
        if [ -n "$sdk" ] && { [ -d "$sdk/platform-tools" ] || [ -d "$sdk/build-tools" ]; }; then
            export ANDROID_HOME="$sdk"
            break
        fi
    done
fi

JAVA_BIN="${JAVA_HOME:+$JAVA_HOME/bin/java}"
JAVA_BIN="${JAVA_BIN:-java}"

KEYSTORE="${DBOARD_KEYSTORE:-$DIR/dboard.keystore}"
KEY_ALIAS="${DBOARD_KEY_ALIAS:-dboard}"
APKSIGNER=""
if [ -n "${ANDROID_HOME:-}" ]; then
    APKSIGNER="$(ls -t "$ANDROID_HOME"/build-tools/*/apksigner 2>/dev/null | head -1 || true)"
fi

APK=""
INSTALL=0
SHRINK=0
CONTINUE_ON_ERROR=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --shrink) SHRINK=1 ;;
        --continue-on-error) CONTINUE_ON_ERROR=1 ;;
        *) APK="$arg" ;;
    esac
done

if [ -z "$APK" ] || [ ! -f "$APK" ]; then
    echo "usage: ./dboard-build.sh <gboard.apk|.apkm|.xapk|.apks> [--install] [--shrink] [--continue-on-error]" >&2
    exit 1
fi
if [ "$SHRINK" -eq 1 ] && [ -z "${DBOARD_KEYSTORE_PASS:-}" ]; then
    echo "Error: --shrink requires DBOARD_KEYSTORE_PASS (it needs to re-sign the APK" >&2
    echo "       with apksigner after editing it; see dboard-build.sh's header comment)." >&2
    exit 1
fi
if [ -z "$CLI" ]; then
    echo "Error: Morphe CLI not found under tools/ (morphe-cli-*.jar / morphe-desktop-*.jar)." >&2
    echo "       Run: make tools" >&2
    exit 1
fi

case "$APK" in
    *.apkm | *.xapk | *.apks)
        EDITOR="$(ls -t "$DIR"/tools/APKEditor-*.jar 2>/dev/null | head -1 || true)"
        if [ -z "$EDITOR" ]; then
            echo "Error: $(basename "$APK") is a split bundle and needs APKEditor to merge." >&2
            echo "       Run: make tools" >&2
            exit 1
        fi
        MERGED="$DIR/build/merged/$(basename "${APK%.*}").apk"
        if [ -f "$MERGED" ] && [ "$MERGED" -nt "$APK" ]; then
            echo "==> [0/3] Reusing merged bundle: $(basename "$MERGED")"
        else
            echo "==> [0/3] Merging splits from $(basename "$APK")"
            mkdir -p "$(dirname "$MERGED")"
            if ! "$JAVA_BIN" -Xmx4g -jar "$EDITOR" m -f -i "$APK" -o "$MERGED" > "$MERGED.log" 2>&1; then
                echo "Error: APKEditor failed to merge $(basename "$APK")." >&2
                echo "       Log: $MERGED.log" >&2
                exit 1
            fi
            echo "    merged: $MERGED"
        fi
        APK="$MERGED"
        ;;
esac

echo "==> [1/3] Building patch bundle (.mpp)"
"$DIR/gradlew" -p "$DIR" :patches:build
MPP="$(ls -t "$DIR"/patches/build/libs/patches-*[0-9].mpp 2>/dev/null | grep -v -- '-sources\|-javadoc' | head -1 || true)"
if [ -z "$MPP" ]; then
    echo "Error: no .mpp produced under patches/build/libs/" >&2
    exit 1
fi
echo "    bundle: $MPP"

echo "==> [2/3] Applying to $(basename "$APK")"
REPORT="$DIR/build/patch-report.json"
mkdir -p "$DIR/build"
ARGS=(-jar "$CLI" patch -p "$MPP" -f -r "$REPORT" -o "$OUT")
# No -e/-d for "Change package name" needed here: it defaults to on in the
# bundle itself (see the header comment above), so leaving it unmentioned
# already means "always clone."
[ "$CONTINUE_ON_ERROR" -eq 1 ] && ARGS+=(--continue-on-error)

SIGN_WITH_APKSIGNER=0
if [ -n "${DBOARD_KEYSTORE_PASS:-}" ]; then
    if [ ! -f "$KEYSTORE" ]; then
        echo "Error: keystore not found: $KEYSTORE" >&2
        exit 1
    fi
    if [ -z "$APKSIGNER" ]; then
        echo "Error: apksigner not found under \$ANDROID_HOME/build-tools." >&2
        echo "       Install the Android SDK build-tools, or unset DBOARD_KEYSTORE_PASS" >&2
        echo "       to sign with a throwaway key (testing only)." >&2
        exit 1
    fi
    SIGN_WITH_APKSIGNER=1
    ARGS+=(--unsigned)
fi
ARGS+=("$APK")
"$JAVA_BIN" "${ARGS[@]}"

if [ "$SHRINK" -eq 1 ]; then
    echo "==> [2.5/3] Shrinking $(basename "$OUT")"
    BEFORE=$(du -h "$OUT" | cut -f1)

    IFS=',' read -ra KEEP_ABIS <<< "${DBOARD_KEEP_ABI:-arm64-v8a}"
    ALL_ABIS=(armeabi-v7a arm64-v8a x86 x86_64)
    DROP_PATTERNS=()
    DROPPED_NAMES=()
    for abi in "${ALL_ABIS[@]}"; do
        keep=0
        for k in "${KEEP_ABIS[@]}"; do [ "$abi" = "$k" ] && keep=1; done
        if [ "$keep" -eq 0 ]; then
            DROP_PATTERNS+=("lib/$abi/*")
            DROPPED_NAMES+=("$abi")
        fi
    done
    if [ "${#DROP_PATTERNS[@]}" -gt 0 ] && unzip -l "$OUT" 2>/dev/null | grep -q "lib/"; then
        zip -q -d "$OUT" "${DROP_PATTERNS[@]}" || [ $? -eq 12 ]
        IFS=','; echo "    dropped native libs for: ${DROPPED_NAMES[*]}"; unset IFS
    fi

    # dboard-locales.cfg: lines are "<code> -- <Name>"; commented-out (# xx --
    # Name) lines are KEPT, everything else is dropped. Blank lines and
    # comment-only/header lines (no leading locale code) are ignored.
    LOCALES_FILE="${DBOARD_LOCALES_FILE:-$DIR/dboard-locales.cfg}"
    KEEP_LOCALES=""
    if [ "${DBOARD_SKIP_LOCALE_TRIM:-0}" = "1" ]; then
        echo "    DBOARD_SKIP_LOCALE_TRIM=1 set, leaving locales untouched (debugging escape hatch)"
    elif [ -f "$LOCALES_FILE" ]; then
        KEEP_LOCALES="$(grep -E '^#[[:space:]]*[A-Za-z]{2,3}(-r[A-Za-z]{2})?[[:space:]]+--[[:space:]]' "$LOCALES_FILE" \
            | sed -E 's/^#[[:space:]]*([A-Za-z]{2,3}(-r[A-Za-z]{2})?)[[:space:]]+--.*/\1/' | paste -sd, -)"
    fi

    AAPT2="$(ls -t "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | head -1 || true)"
    if [ -n "$AAPT2" ]; then
        OPTIMIZED="$OUT.optimized"
        AAPT2_ARGS=(optimize --target-densities "${DBOARD_KEEP_DENSITY:-xxhdpi}")
        [ -n "$KEEP_LOCALES" ] && AAPT2_ARGS+=(-c "$KEEP_LOCALES")
        AAPT2_ARGS+=(-o "$OPTIMIZED" "$OUT")
        if "$AAPT2" "${AAPT2_ARGS[@]}" 2>"$DIR/build/aapt2-optimize.log"; then
            mv "$OPTIMIZED" "$OUT"
            echo "    trimmed resource densities to: ${DBOARD_KEEP_DENSITY:-xxhdpi}"
            if [ -n "$KEEP_LOCALES" ]; then
                echo "    trimmed locales, kept: $KEEP_LOCALES (see $LOCALES_FILE)"
            else
                echo "    note: no locales marked 'keep' in $LOCALES_FILE (or file missing) — locales untouched"
            fi
        else
            echo "    note: aapt2 optimize failed, keeping all densities/locales (see build/aapt2-optimize.log)"
            rm -f "$OPTIMIZED"
        fi
    else
        echo "    note: aapt2 not found under \$ANDROID_HOME/build-tools, skipping density/locale trim"
    fi

    echo "    size: $BEFORE -> $(du -h "$OUT" | cut -f1)"
fi

if [ "$SIGN_WITH_APKSIGNER" -eq 1 ]; then
    echo "    signing with apksigner ($(basename "$KEYSTORE"), alias $KEY_ALIAS)"
    "$APKSIGNER" sign \
        --ks "$KEYSTORE" \
        --ks-key-alias "$KEY_ALIAS" \
        --ks-pass "pass:$DBOARD_KEYSTORE_PASS" \
        --key-pass "pass:${DBOARD_KEY_PASS:-$DBOARD_KEYSTORE_PASS}" \
        --v1-signing-enabled true \
        --v2-signing-enabled true \
        --v3-signing-enabled true \
        --v4-signing-enabled false \
        "$OUT"
    rm -f "$OUT.idsig"
    "$APKSIGNER" verify --print-certs "$OUT" 2>/dev/null \
        | grep -i "SHA-256" | head -1 | sed 's/^/    cert /' || true
fi

if [ -f "$REPORT" ] && command -v python3 >/dev/null 2>&1; then
    python3 - "$REPORT" <<'PY' || true
import json, sys

with open(sys.argv[1]) as f:
    report = json.load(f)

if isinstance(report, dict):
    for key, label in (("appliedPatches", "ok"), ("failedPatches", "FAIL")):
        for patch in report.get(key, []):
            if isinstance(patch, dict):
                print(f"    {label} {patch.get('name', patch)}")
            else:
                print(f"    {label} {patch}")
else:
    print(f"    Report: {report}")
PY
fi

echo "==> [3/3] Output: $OUT"
echo "    cloned package (default on, installs alongside any built-in Gboard)"
if [ "$INSTALL" -eq 1 ]; then
    echo "    installing on device..."
    adb install -r "$OUT"
fi
