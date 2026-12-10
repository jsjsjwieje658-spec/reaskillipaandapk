#!/usr/bin/env bash
# REA — Android APK pipeline: decode → [user edits] → build → align → sign → verify
#
# Usage:
#   apk-rebuild.sh decode  <app.apk> [out_dir]
#   apk-rebuild.sh build   <decoded_dir> <out.apk>     # build + align + sign + verify
#   apk-rebuild.sh all     <app.apk> <out_signed.apk>  # baseline round-trip (no edits)
#   apk-rebuild.sh verify  <signed.apk>
#
# Env: KEYSTORE (default ./lab.jks), KS_ALIAS (default lab)
set -euo pipefail

KEYSTORE=${KEYSTORE:-lab.jks}
KS_ALIAS=${KS_ALIAS:-lab}

die() { echo "ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing tool: $1"; }

find_tool() {  # locate build-tools binaries on PATH or in SDK
  local n="$1"
  if command -v "$n" >/dev/null 2>&1; then command -v "$n"; return; fi
  local c
  c=$(ls -1 "${ANDROID_HOME:-/opt/android-sdk}"/build-tools/*/"$n" 2>/dev/null | sort -V | tail -1 || true)
  [[ -n "$c" ]] && { echo "$c"; return; }
  die "$n not found (install Android SDK build-tools)"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  decode)
    IN=${1:?usage: decode <app.apk> [out_dir]}; OUT=${2:-"${IN%.apk}-src"}
    need apktool
    apktool d "$IN" -o "$OUT" -f
    echo "DECODED -> $OUT"
    echo "Next: edit smali/resources, then: apk-rebuild.sh build $OUT <out.apk>"
    ;;
  build)
    SRC=${1:?usage: build <decoded_dir> <out_signed.apk>}; OUT=${2:?missing out.apk}
    need apktool; ZIPALIGN=$(find_tool zipalign); APKSIGNER=$(find_tool apksigner)
    if [[ ! -f "$KEYSTORE" ]]; then
      echo "keystore $KEYSTORE not found — creating (lab key)"
      keytool -genkeypair -keystore "$KEYSTORE" -alias "$KS_ALIAS" \
        -keyalg RSA -keysize 2048 -validity 10000 \
        -storepass labpass -keypass labpass \
        -dname "CN=REA Lab,O=REA,C=US"
    fi
    TMP_U="${OUT%.apk}-unsigned.apk"; TMP_A="${OUT%.apk}-aligned.apk"
    apktool b "$SRC" -o "$TMP_U" || apktool b "$SRC" -o "$TMP_U" --use-aapt2
    "$ZIPALIGN" -P 16 -f -v 4 "$TMP_U" "$TMP_A"
    "$APKSIGNER" sign --ks "$KEYSTORE" --ks-key-alias "$KS_ALIAS" \
      --ks-pass pass:labpass --key-pass pass:labpass --out "$OUT" "$TMP_A"
    "$APKSIGNER" verify --verbose --print-certs "$OUT"
    rm -f "$TMP_U" "$TMP_A"
    echo "SIGNED -> $OUT"
    ;;
  all)
    IN=${1:?usage: all <app.apk> <out_signed.apk>}; OUT=${2:?missing out.apk}
    WORK=$(mktemp -d /tmp/rea-baseline.XXXXXX)
    echo "baseline workdir: $WORK"
    apktool d "$IN" -o "$WORK/src" -f
    KEYSTORE=$KEYSTORE "$0" build "$WORK/src" "$OUT"
    echo "BASELINE ROUND-TRIP OK (proves pipeline before you edit)"
    ;;
  verify)
    IN=${1:?usage: verify <signed.apk>}
    $(find_tool apksigner) verify --verbose --print-certs "$IN"
    ;;
  *)
    sed -n '2,10p' "$0"; exit 2 ;;
esac
