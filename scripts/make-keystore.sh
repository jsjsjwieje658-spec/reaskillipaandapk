#!/usr/bin/env bash
# REA — create a disposable lab keystore for APK signing (never for production)
# Usage: bash make-keystore.sh [out.jks]
set -euo pipefail
OUT=${1:-lab.jks}
command -v keytool >/dev/null 2>&1 || { echo "keytool not found (install a JDK)"; exit 1; }
[[ -f "$OUT" ]] && { echo "$OUT already exists — refusing to overwrite"; exit 1; }
keytool -genkeypair -keystore "$OUT" -alias lab \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -storepass labpass -keypass labpass \
  -dname "CN=REA Lab,O=REA,C=US"
echo "Created $OUT (storepass/keypass: labpass, alias: lab) — lab use only."
echo "Use: KEYSTORE=$OUT apk-rebuild.sh build <decoded_dir> <out.apk>"
