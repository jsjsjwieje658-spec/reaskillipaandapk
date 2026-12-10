#!/usr/bin/env bash
# check-encryption.sh — detect FairPlay encryption in a Mach-O binary
#
# Reports the value of the cryptid field from LC_ENCRYPTION_INFO[_64].
#   cryptid 0 → not encrypted, ready for static analysis
#   cryptid 1 → FairPlay-encrypted (App Store IPAs); needs decryption
#               (see references/decryption-workflow.md).
#
# Usage:  check-encryption.sh <macho-or-app-or-ipa>
# Exit code: 0 = not encrypted; 1 = encrypted; 2 = unknown / error
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 <macho|.app|.ipa>" >&2
    exit 2
fi

INPUT="$1"
TMP=""
cleanup() { [[ -n "$TMP" && -d "$TMP" ]] && rm -rf "$TMP"; }
trap cleanup EXIT

# ---- resolve input to a Mach-O --------------------------------------------
if [[ -f "$INPUT" && "$INPUT" == *.ipa ]]; then
    TMP="$(mktemp -d)"
    unzip -q "$INPUT" -d "$TMP"
    APP="$(find "$TMP/Payload" -maxdepth 1 -type d -name '*.app' | head -1)"
    [[ -z "$APP" ]] && { echo "[!] No .app inside $INPUT" >&2; exit 2; }
    name="$(basename "$APP" .app)"
    MACHO="$APP/$name"
elif [[ -d "$INPUT" && "$INPUT" == *.app ]]; then
    name="$(basename "$INPUT" .app)"
    MACHO="$INPUT/$name"
elif [[ -f "$INPUT" ]]; then
    MACHO="$INPUT"
else
    echo "[!] Not an IPA / .app / Mach-O: $INPUT" >&2
    exit 2
fi

[[ ! -r "$MACHO" ]] && { echo "[!] Cannot read $MACHO" >&2; exit 2; }

# ---- inspect LC_ENCRYPTION_INFO -------------------------------------------
have() { command -v "$1" >/dev/null 2>&1; }

if have otool; then
    OUT="$(otool -l "$MACHO" 2>/dev/null | grep -A4 LC_ENCRYPTION_INFO || true)"
elif have jtool2; then
    OUT="$(jtool2 -l "$MACHO" 2>/dev/null | grep -A4 LC_ENCRYPTION_INFO || true)"
elif have ipsw; then
    OUT="$(ipsw macho info --loads "$MACHO" 2>/dev/null | grep -A4 ENCRYPTION || true)"
else
    echo "[!] Need otool, jtool2, or ipsw to inspect load commands." >&2
    exit 2
fi

if [[ -z "$OUT" ]]; then
    echo "[?] No LC_ENCRYPTION_INFO load command found in $MACHO"
    echo "    (very old or non-iOS binary?)"
    exit 2
fi

CRYPTID=$(echo "$OUT" | grep -i cryptid | head -1 | awk '{print $NF}')

case "$CRYPTID" in
    0)
        echo "[+] $MACHO  cryptid=0  ⇒  NOT encrypted (ready for analysis)"
        exit 0
        ;;
    1)
        echo "[!] $MACHO  cryptid=1  ⇒  FairPlay-ENCRYPTED"
        echo
        echo "    To analyse statically you must decrypt first:"
        echo "      ipadecrypt decrypt <bundle-id> (iOS 14-26, no Frida needed)"
        echo "      bagbak <bundle-id>             (Frida-based, iOS 14-17)"
        echo "      frida-ios-dump <bundle-id>     (Frida-based, iOS 11-15)"
        echo "      Clutch -d <bundle-id>          (legacy, iOS 9-10)"
        echo
        echo "    See ${IOS_RE_SKILL_ROOT:-skill}/references/decryption-workflow.md"
        exit 1
        ;;
    *)
        echo "[?] Unable to parse cryptid value (got: '$CRYPTID')"
        echo "$OUT"
        exit 2
        ;;
esac
