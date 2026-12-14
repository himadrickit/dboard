#!/usr/bin/env bash
# Prints the Gboard APK path for the current ARCH (64|arm|lite, default 64).
# VERSION/VERSION_LITE come from mise's [env] (see mise.toml).
set -euo pipefail
case "${ARCH:-64}" in
  64)   echo "${GBOARD_APK_64:-gboard-${VERSION}_arm64-v8a.apk}" ;;
  arm)  echo "${GBOARD_APK_ARM:-gboard-${VERSION}_armeabi-v7a.apk}" ;;
  lite) echo "${GBOARD_APK_LITE:-gboard-${VERSION_LITE}_armeabi-v7a.apk}" ;;
  *) echo "Unknown ARCH=${ARCH:-64} (use 64, arm or lite)" >&2; exit 1 ;;
esac
