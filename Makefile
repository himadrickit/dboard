# Two build depths, same as Messengram's workflow:
#   make morphe    just the patch bundle (.mpp) — for Morphe Manager, or for
#                   anyone who'd rather patch on-device themselves.
#   make build     the full pipeline: fetch tools, apply the bundle to a real
#                   Gboard APK you provide, sign, output Dboard.apk. Test/throwaway
#                   signing unless DBOARD_KEYSTORE_PASS is set.
#   make release   same as build, but requires DBOARD_KEYSTORE_PASS (refuses to
#                   produce a throwaway-signed "release"). Use this for anything
#                   you intend to actually keep installed/update later.
#
# Both the patch bundle's own default AND dboard-build.sh (used by build/release)
# install "Change package name" (clone) unconditionally: see ChangePackageNamePatch.kt
# and dboard-build.sh's header comment for why — most phones ship Gboard
# preinstalled as a system app, which a sideloaded, user-installed APK can't
# overwrite without root.
#
# No Docker: JDK 21 + Gradle + Android SDK build-tools (for apksigner/aapt2) +
# platform-tools (for adb), all via `nix develop`. Secrets come from .env
# (cp .env.example .env and fill it in); exporting them in your shell instead
# works too, .env is just the convenience path.
#
#   make tools      fetch the Morphe CLI + APKEditor jars into tools/ (gitignored)
#   make morphe     build the .mpp bundle only (output in out/)
#   make build      full pipeline -> Dboard.apk (GBOARD_APK=path required)
#   make release    same, but requires DBOARD_KEYSTORE_PASS set
#   make output     show where the built bundle/APK ended up
#   make install    adb install -r the built Dboard.apk
#   make clean      remove Gradle build output + the built APK/bundle
#   make nuke       clean + stop any stuck Gradle daemon
#   make status     GITHUB_TOKEN/GITHUB_ACTOR/DBOARD_KEYSTORE_PASS/.env/tools state

OUT_DIR    ?= out

VERSION_LITE ?= v18.6.10~lite
GBOARD_APK_LITE ?= gboard-$(VERSION_LITE)_armeabi-v7a.apk
DBOARD_APK_LITE ?= dboard-$(VERSION_LITE)_armeabi-v7a.apk

VERSION ?= v18.6.9
GBOARD_APK_64 ?= gboard-$(VERSION)_arm64-v8a.apk
GBOARD_APK_ARM ?= gboard-$(VERSION)_armeabi-v7a.apk
DBOARD_APK_64 ?= dboard-$(VERSION)_arm64-v8a.apk
DBOARD_APK_ARM ?= dboard-$(VERSION)_armeabi-v7a.apk

BUILD_FLAGS ?=

# Load .env if present. Each KEY=VALUE line becomes a make variable AND is
# exported to child processes (gradlew, dboard-build.sh), same as
# `export GITHUB_TOKEN=...` in your shell — .env just saves retyping it.
ifneq (,$(wildcard .env))
include .env
export
endif

# settings.gradle.kts reads gpr.user/gpr.key gradle properties, falling back
# to GITHUB_ACTOR/GITHUB_TOKEN env vars. A not-logged-in `gh` can print an
# error as JSON on stdout instead of failing cleanly, which would otherwise
# leak into GITHUB_ACTOR — so only accept output that looks like a plain
# GitHub username.
export GITHUB_ACTOR := $(if $(GITHUB_ACTOR),$(GITHUB_ACTOR),$(shell gh api user -q .login 2>/dev/null | grep -Ex '[A-Za-z0-9-]+'))

NIX_RUN = nix develop -c

.PHONY: help morphe build release output install clean distclean nuke status check-token check-apk check-release-sig tools keystore

help:
	@sed -n '2,29p' Makefile | sed 's/^# \{0,1\}//'

check-token:
	@if [ -z "$$GITHUB_TOKEN" ]; then \
		echo "Missing GITHUB_TOKEN: export GITHUB_TOKEN=<classic PAT with read:packages>, or put it in .env" >&2; \
		echo "(the Morphe Gradle plugin lives on GitHub Packages and needs it to resolve)" >&2; \
		exit 1; \
	fi

check-apk-64:
	@if [ ! -f "$(GBOARD_APK_64)" ]; then \
		echo "Missing $(GBOARD_APK_64): download a Gboard APK (e.g. from APKMirror) and point" >&2; \
		echo "  GBOARD_APK at it: make build GBOARD_APK=path/to/gboard.apk" >&2; \
		exit 1; \
	fi

check-apk-arm:
	@if [ ! -f "$(GBOARD_APK_ARM)" ]; then \
		echo "Missing $(GBOARD_APK_ARM): download a Gboard APK (e.g. from APKMirror) and point" >&2; \
		echo "  GBOARD_APK at it: make build GBOARD_APK=path/to/gboard.apk" >&2; \
		exit 1; \
	fi

check-apk-lite:
	@if [ ! -f "$(GBOARD_APK_LITE)" ]; then \
		echo "Missing $(GBOARD_APK_LITE): download a Gboard APK (e.g. from APKMirror) and point" >&2; \
		echo "  GBOARD_APK at it: make build GBOARD_APK=path/to/gboard.apk" >&2; \
		exit 1; \
	fi

check-release-sig:
	@if [ -z "$$DBOARD_KEYSTORE_PASS" ]; then \
		echo "Missing DBOARD_KEYSTORE_PASS: 'make release' refuses to ship a throwaway-signed" >&2; \
		echo "  build. Set it in .env, or use 'make build' for a test build instead." >&2; \
		exit 1; \
	fi

# Fetches the two jars dboard-build.sh needs and can't build itself: the
# Morphe CLI (the actual patcher) and APKEditor (only needed if GBOARD_APK is
# a split .apkm/.xapk/.apks bundle rather than a plain .apk). Both are public
# GitHub releases; GITHUB_TOKEN just avoids the unauthenticated API rate limit.
tools: check-token
	@mkdir -p tools
	$(NIX_RUN) gh release download -R MorpheApp/morphe-cli --pattern '*.jar' -D tools --clobber
	$(NIX_RUN) gh release download -R REAndroid/APKEditor --pattern '*.jar' -D tools --clobber
	@ls -la tools/

morphe: check-token
	$(NIX_RUN) ./gradlew :patches:buildAndroid --no-daemon
	@mkdir -p $(OUT_DIR)
	@cp patches/build/libs/*.mpp $(OUT_DIR)/ 2>/dev/null || true
	@$(MAKE) --no-print-directory output

build-64: check-token check-apk-64
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_64)" $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

release-64: check-token check-apk-64 check-release-sig keystore
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_64)" --shrink $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

build-arm: check-token check-apk-arm
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_ARM)" $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

release-arm: check-token check-apk-arm check-release-sig keystore
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_ARM)" --shrink $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

build-lite: check-token check-apk-lite
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_LITE)" $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

release-lite: check-token check-apk-lite check-release-sig keystore
	@ls tools/morphe-cli-*.jar tools/morphe-desktop-*.jar >/dev/null 2>&1 || $(MAKE) --no-print-directory tools
	chmod +x dboard-build.sh
	./dboard-build.sh "$(GBOARD_APK_LITE)" --shrink $(BUILD_FLAGS)
	@$(MAKE) --no-print-directory output

# Self-signed PKCS12 keystore for `release`. Generated once and reused for
# every future release so updates install in place instead of needing an
# uninstall — back this file up (it's gitignored, like .env). 10000 days
# (~27 years) validity, same practical lifetime an Android release key needs.
keystore: check-release-sig
	@if [ -f dboard.keystore ]; then \
		echo "dboard.keystore already exists, reusing it."; \
	else \
		$(NIX_RUN) keytool -genkeypair -v \
			-keystore dboard.keystore -storetype PKCS12 \
			-alias dboard -keyalg RSA -keysize 2048 -validity 10000 \
			-storepass "$$DBOARD_KEYSTORE_PASS" \
			-keypass "$${DBOARD_KEY_PASS:-$$DBOARD_KEYSTORE_PASS}" \
			-dname "CN=Dboard, OU=Dboard, O=Dboard, L=, ST=, C=US"; \
		echo "Generated dboard.keystore — back this up, you need the same one for every future release."; \
	fi

output:
	@if [ -f "$(DBOARD_APK_64)" ]; then \
		echo "APK ready: $(DBOARD_APK_64) ($$(du -h "$(DBOARD_APK_64)" | cut -f1))"; \
	elif [ -f "$(DBOARD_APK_ARM)" ]; then \
		echo "APK ready: $(DBOARD_APK_ARM) ($$(du -h "$(DBOARD_APK_ARM)" | cut -f1))"; \
	elif [ -f "$(DBOARD_APK_LITE)" ]; then \
		echo "APK ready: $(DBOARD_APK_LITE) ($$(du -h "$(DBOARD_APK_LITE)" | cut -f1))"; \
	fi
	@if ls $(OUT_DIR)/*.mpp >/dev/null 2>&1; then \
		echo "Bundle ready:"; ls -la $(OUT_DIR)/*.mpp; \
		echo "Add this repo as a Morphe Manager patch source, or import the .mpp directly."; \
	fi
	@if [ ! -f Dboard.apk ] && ! ls $(OUT_DIR)/*.mpp >/dev/null 2>&1; then \
		echo "Nothing built yet: make morphe (bundle only) or make build GBOARD_APK=... (full APK)"; \
	fi

install:
	@test -f Dboard.apk || { echo "No Dboard.apk yet: make build" >&2; exit 1; }
	adb install -r Dboard.apk

status:
	@echo ".env file:            $$( [ -f .env ] && echo 'found, loaded' || echo 'not found (cp .env.example .env)' )"
	@echo "GITHUB_ACTOR:         $${GITHUB_ACTOR:-<unset>}"
	@echo "GITHUB_TOKEN:         $$( [ -n "$$GITHUB_TOKEN" ] && echo '<set>' || echo '<unset>' )"
	@echo "DBOARD_KEYSTORE_PASS: $$( [ -n "$$DBOARD_KEYSTORE_PASS" ] && echo '<set> (make release available)' || echo '<unset> (make release will refuse)' )"
	@echo "tools/:               $$( ls tools/*.jar >/dev/null 2>&1 && echo 'jars present' || echo 'empty, run: make tools' )"

clean:
	rm -rf patches/build $(OUT_DIR) build/patch-report.json Dboard.apk

distclean: clean
	rm -rf build tools

nuke: clean
	-$(NIX_RUN) ./gradlew --stop
