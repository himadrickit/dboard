{
  description = ''
    Dboard build environment: JDK 21, Android SDK build-tools (for apksigner/
    aapt2) + platform-tools (for adb), and the CLI tools dboard-build.sh needs
    (curl, unzip, zip, jq, git, python3, gh). One `nix develop` gives you the
    whole pipeline — no Docker, no Android Studio.

    Two things this flake builds for you:
      - `make morphe`: just the patch bundle (patches/build/libs/*.mpp), via
        the Morphe Gradle plugin. Needs only JDK + a GitHub token (the plugin
        lives on GitHub Packages).
      - `make build` / `make release`: the full pipeline — fetches the Morphe
        CLI jar, applies the bundle to a real Gboard APK you provide, signs
        it, and writes out Dboard.apk. Needs the Android SDK pieces above too
        (apksigner to sign, aapt2 for --shrink, adb for --install).

    Usage:
      cp .env.example .env    # fill in GITHUB_TOKEN once (and DBOARD_KEYSTORE_PASS for `release`)
      nix develop
      make morphe              # just the patch bundle
      make build GBOARD_APK=gboard.apk    # full pipeline -> Dboard.apk

    Or one-shot without entering a shell:
      nix develop -c make build GBOARD_APK=gboard.apk
  '';

  inputs = {
    nixpkgs.url = "git+https://github.com/NixOS/nixpkgs?ref=nixos-unstable&shallow=1";
    flake-utils.url = "git+https://github.com/numtide/flake-utils?shallow=1";
    android-nixpkgs = {
      url = "git+https://github.com/tadfisher/android-nixpkgs?shallow=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-compat.url = "git+https://github.com/edolstra/flake-compat?shallow=1";
  };

  outputs = { self, nixpkgs, flake-utils, android-nixpkgs, flake-compat }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };

        # Only build-tools (apksigner, aapt2) and platform-tools (adb) are
        # actually needed here — this build never compiles against a
        # platform SDK, it only signs/inspects/installs an already-patched
        # APK, so there's no `platforms-android-*` package to pin.
        androidSdk = android-nixpkgs.sdk.${system} (sdkPkgs: with sdkPkgs; [
          cmdline-tools-latest
          platform-tools
          build-tools-36-0-0
        ]);
      in
      {
        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.temurin-bin-21
            androidSdk
            pkgs.gh   # fetches the Morphe CLI / APKEditor jars from GitHub releases; also an optional GITHUB_TOKEN fallback
            pkgs.curl
            pkgs.unzip
            pkgs.zip
            pkgs.jq
            pkgs.git
            pkgs.python3
          ];

          ANDROID_HOME = "${androidSdk}/share/android-sdk";
          ANDROID_SDK_ROOT = "${androidSdk}/share/android-sdk";
          JAVA_HOME = "${pkgs.temurin-bin-21}";

          shellHook = ''
            # Shared across every Gradle project on this machine: the Gradle
            # distribution and dependencies get downloaded once, not per project.
            export GRADLE_USER_HOME="$HOME/.gradle"
            mkdir -p "$GRADLE_USER_HOME"
            if [ ! -w "$GRADLE_USER_HOME" ]; then
              echo "nix develop: $GRADLE_USER_HOME (your shared Gradle cache) is not writable."
              echo "  fix once with: sudo chown -R $(id -u):$(id -g) \"$GRADLE_USER_HOME\""
              return 1
            fi

            # .env isn't just a `make` convenience: load it here too so
            # GITHUB_TOKEN/DBOARD_KEYSTORE_PASS are already set if you run
            # ./gradlew or dboard-build.sh by hand inside this shell instead
            # of going through the Makefile.
            if [ -f .env ]; then
              set -a
              . ./.env
              set +a
            fi

            echo "Dboard dev shell: JDK 21 + Android SDK build-tools 36 ready."
            echo "ANDROID_HOME=$ANDROID_HOME"
            if [ -n "$GITHUB_TOKEN" ]; then
              echo "GITHUB_TOKEN loaded from .env."
            else
              echo "No GITHUB_TOKEN yet: cp .env.example .env and fill it in."
            fi
            echo "make morphe (bundle only) | make build GBOARD_APK=gboard.apk (full APK, always cloned)"
          '';
        };
      });
}
