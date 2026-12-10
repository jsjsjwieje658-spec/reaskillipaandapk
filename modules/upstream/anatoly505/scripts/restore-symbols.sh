#!/usr/bin/env bash
# restore-symbols.sh — wrapper around `restore-symbol` (and `lipo`) that
# rebuilds the Objective-C symbol table of a stripped Mach-O binary.
#
# See ${IOS_RE_SKILL_ROOT}/references/restore-symbol-workflow.md
#
# Usage:  restore-symbols.sh <macho-or-app> [output] [arch]
#
# Examples:
#   restore-symbols.sh MyApp.app/MyApp
#   restore-symbols.sh MyApp.app/MyApp MyApp.symbols
#   restore-symbols.sh MyApp.app/MyApp MyApp.symbols arm64
#
# Requires:  lipo, restore-symbol (https://github.com/tobefuturer/restore-symbol)
# Optional:  codesign (only needed if you'll re-run on device)
set -euo pipefail

if [[ $# -lt 1 || $# -gt 3 ]]; then
    echo "Usage: $0 <macho-or-.app> [output] [arch]" >&2
    exit 1
fi

INPUT="$1"
ARCH="${3:-arm64}"

# Resolve actual Mach-O if given a bundle
if [[ -d "$INPUT" && "$INPUT" == *.app ]]; then
    name="$(basename "$INPUT" .app)"
    MACHO="$INPUT/$name"
elif [[ -f "$INPUT" ]]; then
    MACHO="$INPUT"
else
    echo "[!] Not a file or .app bundle: $INPUT" >&2
    exit 1
fi
[[ ! -r "$MACHO" ]] && { echo "[!] Cannot read $MACHO" >&2; exit 1; }

OUT="${2:-${MACHO}.symbols}"

have() { command -v "$1" >/dev/null 2>&1; }

if ! have restore-symbol; then
    cat <<'EOF' >&2
[!] `restore-symbol` is not in PATH.

    Install with:

        git clone --recursive https://github.com/tobefuturer/restore-symbol
        cd restore-symbol && make
        sudo ln -s "$PWD/restore-symbol" /usr/local/bin/restore-symbol

    Then re-run this script.
EOF
    exit 2
fi
if ! have lipo; then
    echo "[!] \`lipo\` not in PATH (install Xcode Command Line Tools on macOS)." >&2
    exit 2
fi

# ---- thin if needed -------------------------------------------------------
TMP_THIN=""
cleanup() { [[ -n "$TMP_THIN" && -f "$TMP_THIN" ]] && rm -f "$TMP_THIN"; }
trap cleanup EXIT

ARCHS="$(lipo -archs "$MACHO" 2>/dev/null || echo single)"
if [[ "$ARCHS" == "single" || "$(echo "$ARCHS" | wc -w)" -eq 1 ]]; then
    INPUT_THIN="$MACHO"
    echo "[+] $MACHO is already single-arch ($ARCHS)"
else
    if ! grep -qw "$ARCH" <<<"$ARCHS"; then
        echo "[!] arch '$ARCH' not present in $MACHO (have: $ARCHS)" >&2
        exit 1
    fi
    TMP_THIN="$(mktemp -t restore-symbols.XXXXXX)"
    INPUT_THIN="$TMP_THIN"
    echo "[+] Thinning $MACHO to $ARCH → $TMP_THIN"
    lipo -thin "$ARCH" "$MACHO" -output "$TMP_THIN"
fi

# ---- check encryption -----------------------------------------------------
if have otool; then
    CRYPTID="$(otool -l "$INPUT_THIN" 2>/dev/null \
        | grep -i cryptid | head -1 | awk '{print $NF}')"
    if [[ "$CRYPTID" == "1" ]]; then
        cat <<EOF >&2
[!] $INPUT_THIN is FairPlay-encrypted (cryptid=1).
    restore-symbol cannot read encrypted code. Decrypt first:

        bash ${IOS_RE_SKILL_ROOT:-skill}/scripts/decrypt-helper.sh <bundle-id>

    See references/decryption-workflow.md.
EOF
        exit 1
    fi
fi

# ---- run restore-symbol ---------------------------------------------------
echo "[+] Restoring symbols → $OUT"
restore-symbol "$INPUT_THIN" -o "$OUT"

# ---- summary --------------------------------------------------------------
if have nm; then
    BEFORE="$(nm "$INPUT_THIN" 2>/dev/null | wc -l)"
    AFTER="$(nm  "$OUT"        2>/dev/null | wc -l)"
    echo "[+] Symbol count: $BEFORE → $AFTER"
fi

cat <<EOF

[+] Done.
    Output: $OUT

    Next:
      - In LLDB:    b -[ClassName method:]
      - In Ghidra:  re-import $OUT, existing analysis is preserved
      - In Frida:   Module.findExportByName('$(basename "$OUT")', '-[Class method:]')

    See references/restore-symbol-workflow.md and references/lldb-cheatsheet.md.
EOF
