#!/usr/bin/env bash
# REA — dependency checker (both platforms)
# Usage:
#   bash check-deps.sh              # report only; exit 1 if required missing
#   bash check-deps.sh --install    # attempt to install missing required deps
set -uo pipefail

INSTALL=0
[[ "${1:-}" == "--install" ]] && INSTALL=1

REQUIRED=(unzip zip python3 apktool jadx adb apksigner zipalign keytool ipsw)
OPTIONAL=(jadx-gui frida objection mitmproxy radare2 ghidra r2 zsign ldid
          ideviceinstaller bundletool restore-symbol aapt aapt2)

MISSING_REQ=0
MISSING_OPT=0

have() { command -v "$1" >/dev/null 2>&1; }

report() {  # $1=kind $2=tool
  if [[ "$1" == req ]]; then
    echo "INSTALL_REQUIRED:$2"; MISSING_REQ=$((MISSING_REQ+1))
  else
    echo "INSTALL_OPTIONAL:$2"; MISSING_OPT=$((MISSING_OPT+1))
  fi
}

for t in "${REQUIRED[@]}"; do have "$t" || report req "$t"; done
for t in "${OPTIONAL[@]}"; do have "$t" || report opt "$t"; done

# --- install attempts (required only, --install) ---
if [[ $INSTALL -eq 1 && $MISSING_REQ -gt 0 ]]; then
  echo "--- attempting installs ---"
  PKG_MGR=""
  have apt-get && PKG_MGR=apt
  have brew && PKG_MGR=brew
  for t in "${REQUIRED[@]}"; do
    have "$t" && continue
    case "$t" in
      ipsw)
        if [[ "$PKG_MGR" == brew ]]; then brew install blacktop/tap/ipsw
        else
          echo "IPSW_MANUAL: download from https://github.com/blacktop/ipsw/releases"
        fi ;;
      apksigner|zipalign|aapt|aapt2)
        if [[ "$PKG_MGR" == apt ]]; then
          sudo apt-get install -y android-sdk-build-tools 2>/dev/null \
            || sudo apt-get install -y apksigner zipalign aapt 2>/dev/null \
            || echo "ANDROID_SDK_MANUAL: sdkmanager \"build-tools;35.0.0\""
        elif [[ "$PKG_MGR" == brew ]]; then
          brew install android-platform-tools 2>/dev/null \
            || echo "ANDROID_SDK_MANUAL: install Android Studio cmdline-tools"
        fi ;;
      adb)
        [[ "$PKG_MGR" == apt ]] && sudo apt-get install -y adb \
          || brew install android-platform-tools ;;
      apktool|jadx)
        [[ "$PKG_MGR" == apt ]] && sudo apt-get install -y "$t" || brew install "$t" ;;
      keytool)
        [[ "$PKG_MGR" == apt ]] && sudo apt-get install -y default-jdk || brew install openjdk ;;
      unzip|zip|python3)
        [[ "$PKG_MGR" == apt ]] && sudo apt-get install -y "$t" ;;
    esac
  done
  echo "--- re-check ---"
  MISSING_REQ=0
  for t in "${REQUIRED[@]}"; do have "$t" || { echo "INSTALL_REQUIRED:$t"; MISSING_REQ=$((MISSING_REQ+1)); }; done
fi

echo "---"
echo "required_missing=$MISSING_REQ optional_missing=$MISSING_OPT"
if [[ $MISSING_REQ -gt 0 ]]; then
  echo "STATUS: NOT_READY — install required deps before Phase 2"
  exit 1
fi
echo "STATUS: OK"
exit 0
