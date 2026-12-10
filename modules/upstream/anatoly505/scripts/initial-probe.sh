#!/usr/bin/env bash
# initial-probe.sh — five-pass triage of a Mach-O binary
#
# Runs in seconds, costs nothing, tells you whether the binary is worth
# the deeper phases. See references/initial-probe.md.
#
# Usage:  initial-probe.sh <macho-or-app-or-framework> [output-dir]
# Output: <output-dir>/initial-probe.md  (Markdown summary)
#         <output-dir>/{symbols,strings,libs,entitlements}.txt
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: $0 <macho|.app|.framework|.ipa|bundle-id> [output-dir]" >&2
    exit 1
fi

INPUT="$1"
OUT="${2:-./probe-$(basename "${INPUT%.*}")}"

have() { command -v "$1" >/dev/null 2>&1; }

# If INPUT looks like a bundle-id (reverse-DNS, no file extension, not a path)
# and ipadecrypt is available, offer to download + decrypt automatically.
if [[ ! -e "$INPUT" && "$INPUT" =~ ^[a-zA-Z0-9]+([\.\-][a-zA-Z0-9]+){2,}$ && ! "$INPUT" =~ \.(app|ipa|framework|dylib)$ ]]; then
    echo "[*] '$INPUT' looks like a bundle identifier (not a local file)."
    if have ipadecrypt; then
        echo "[+] ipadecrypt available — attempting download + decrypt..."
        FETCH_DIR="./fetched-${INPUT//\./_}"
        mkdir -p "$FETCH_DIR"
        if (cd "$FETCH_DIR" && ipadecrypt decrypt "$INPUT"); then
            IPA_FILE="$(find "$FETCH_DIR" -name '*.ipa' -type f | head -1)"
            if [[ -n "$IPA_FILE" ]]; then
                echo "[+] Decrypted IPA: $IPA_FILE"
                TMP_EXTRACT="$(mktemp -d)"
                unzip -q "$IPA_FILE" -d "$TMP_EXTRACT"
                INPUT="$(find "$TMP_EXTRACT/Payload" -maxdepth 1 -type d -name '*.app' | head -1)"
                echo "[+] Extracted to: $INPUT"
            fi
        else
            echo "[!] ipadecrypt failed. Ensure 'ipadecrypt bootstrap' was run."
            echo "    See references/ipadecrypt-integration.md"
            exit 1
        fi
    else
        echo "[!] No local file found and ipadecrypt not in PATH."
        echo "    Either provide a local .app/.ipa/.framework path, or install ipadecrypt:"
        echo "      go install github.com/londek/ipadecrypt/cmd/ipadecrypt@latest"
        echo "    See references/ipadecrypt-integration.md"
        exit 1
    fi
fi

# If INPUT is an IPA, extract it first
if [[ -f "$INPUT" && "$INPUT" == *.ipa ]]; then
    echo "[*] Extracting IPA..."
    TMP_EXTRACT="$(mktemp -d)"
    unzip -q "$INPUT" -d "$TMP_EXTRACT"
    INPUT="$(find "$TMP_EXTRACT/Payload" -maxdepth 1 -type d -name '*.app' | head -1)"
    [[ -z "$INPUT" ]] && { echo "[!] No .app found inside IPA" >&2; exit 1; }
    echo "[+] Using: $INPUT"
fi

# Resolve actual Mach-O if given a bundle
if [[ -d "$INPUT" && "$INPUT" == *.app ]]; then
    name="$(basename "$INPUT" .app)"
    MACHO="$INPUT/$name"
elif [[ -d "$INPUT" && "$INPUT" == *.framework ]]; then
    name="$(basename "$INPUT" .framework)"
    MACHO="$INPUT/$name"
elif [[ -f "$INPUT" ]]; then
    MACHO="$INPUT"
else
    echo "[!] Not a file, .app, or .framework: $INPUT" >&2
    exit 1
fi

[[ ! -r "$MACHO" ]] && { echo "[!] Cannot read $MACHO" >&2; exit 1; }

mkdir -p "$OUT"
REPORT="$OUT/initial-probe.md"

# ---- helpers --------------------------------------------------------------
header() { printf '\n## %s\n\n' "$1" >> "$REPORT"; }
fence_open() { printf '```\n' >> "$REPORT"; }
fence_close() { printf '```\n' >> "$REPORT"; }

# ---- begin report ---------------------------------------------------------
{
  echo "# Initial probe — $(basename "$MACHO")"
  echo
  echo "- **Source:** \`$INPUT\`"
  echo "- **Mach-O:**  \`$MACHO\`"
  echo "- **Size:**    $(stat -c%s "$MACHO" 2>/dev/null || stat -f%z "$MACHO") bytes"
  echo "- **Type:**    $(file -b "$MACHO" 2>/dev/null | head -1)"
  echo "- **Probed:**  $(date -u +%FT%TZ)"
} > "$REPORT"

# ---- pass 1: symbols ------------------------------------------------------
header "1. Symbols (imports / exports)"
{
  if have ipsw; then
    ipsw macho info --symbols "$MACHO" 2>/dev/null | head -200
  elif have nm; then
    nm -arch all "$MACHO" 2>/dev/null | head -200
  else
    echo "[!] no ipsw or nm available"
  fi
} > "$OUT/symbols.txt" || true

fence_open
head -80 "$OUT/symbols.txt" >> "$REPORT" 2>/dev/null || true
fence_close
echo "_(full output: \`symbols.txt\`)_" >> "$REPORT"

# Capability hints
header "Capability hints (from imports)"
fence_open
{
  grep -E ' _xpc_'                   "$OUT/symbols.txt" | head -5  | sed 's/^/[XPC]    /' || true
  grep -E ' _mach_(msg|port_)'       "$OUT/symbols.txt" | head -5  | sed 's/^/[Mach]   /' || true
  grep -E ' _sandbox_'               "$OUT/symbols.txt" | head -5  | sed 's/^/[Sbox]   /' || true
  grep -E ' _(SecKey|CC_|AES|Sec)'   "$OUT/symbols.txt" | head -10 | sed 's/^/[Crypto] /' || true
  grep -E ' _ptrace'                 "$OUT/symbols.txt" | head -3  | sed 's/^/[AntiD]  /' || true
  grep -E ' _(curl_|SSL_|CFNetwork)' "$OUT/symbols.txt" | head -5  | sed 's/^/[Net]    /' || true
  grep -E ' _kqueue| _dispatch_'     "$OUT/symbols.txt" | head -5  | sed 's/^/[Disp]   /' || true
} >> "$REPORT" 2>/dev/null || echo "(none detected)" >> "$REPORT"
fence_close

# ---- pass 2: strings ------------------------------------------------------
header "2. Strings (top 100 + interesting)"
strings -a "$MACHO" > "$OUT/strings.txt" 2>/dev/null || true

fence_open
head -100 "$OUT/strings.txt" >> "$REPORT" 2>/dev/null || true
fence_close
echo "_(full output: \`strings.txt\` — $(wc -l < "$OUT/strings.txt" 2>/dev/null || echo 0) lines)_" >> "$REPORT"

header "URLs & hostnames"
fence_open
grep -oE 'https?://[A-Za-z0-9._/?=&%+\-]+' "$OUT/strings.txt" 2>/dev/null \
  | sort -u | head -30 >> "$REPORT" || echo "(none)" >> "$REPORT"
fence_close

header "Possible secrets (heuristic)"
fence_open
grep -iE '(password|passwd|pwd|secret|token|api[_-]?key|bearer|client[_-]?secret|access[_-]?key|aws[_-]?key|jwt|private[_-]?key)' "$OUT/strings.txt" 2>/dev/null \
  | grep -vE '^(.{0,3})$' | head -20 >> "$REPORT" || echo "(none)" >> "$REPORT"
fence_close

# ---- pass 3: libraries ----------------------------------------------------
header "3. Linked libraries / frameworks"
{
  if have otool; then
    otool -L "$MACHO" 2>/dev/null
  elif have ipsw; then
    ipsw macho info --loads "$MACHO" 2>/dev/null | grep -E '(LC_LOAD_DYLIB|name )'
  elif have jtool2; then
    jtool2 -L "$MACHO" 2>/dev/null
  fi
} > "$OUT/libs.txt" || true

fence_open
cat "$OUT/libs.txt" >> "$REPORT" 2>/dev/null || true
fence_close

header "Bundled / @rpath libraries (interesting)"
fence_open
grep -E '(@rpath|@executable_path)' "$OUT/libs.txt" 2>/dev/null | sort -u | head -20 >> "$REPORT" || echo "(none)" >> "$REPORT"
fence_close

header "Private-framework usage (interesting)"
fence_open
grep -E 'PrivateFrameworks' "$OUT/libs.txt" 2>/dev/null | sort -u >> "$REPORT" || echo "(none)" >> "$REPORT"
fence_close

# ---- pass 4: entitlements -------------------------------------------------
header "4. Entitlements"
{
  if have ldid; then
    ldid -e "$MACHO" 2>/dev/null
  elif have jtool2; then
    jtool2 --ent "$MACHO" 2>/dev/null
  elif have ipsw; then
    ipsw macho info -e "$MACHO" 2>/dev/null
  elif have codesign; then
    codesign -d --entitlements - "$MACHO" 2>/dev/null
  fi
} > "$OUT/entitlements.txt" || true

fence_open
cat "$OUT/entitlements.txt" >> "$REPORT" 2>/dev/null || true
fence_close

if grep -q 'get-task-allow' "$OUT/entitlements.txt" 2>/dev/null && grep -q '<true' "$OUT/entitlements.txt" 2>/dev/null; then
    echo "**FINDING:** \`get-task-allow=true\` in this build → debuggable in production." >> "$REPORT"
fi

# ---- pass 5: encryption / Swift / arch ------------------------------------
header "5. Mach-O quick facts"
fence_open
file -b "$MACHO" >> "$REPORT" 2>/dev/null || true
echo >> "$REPORT"

if have otool; then
    otool -l "$MACHO" 2>/dev/null | grep -A4 LC_ENCRYPTION_INFO | head -20 >> "$REPORT" || true
elif have jtool2; then
    jtool2 -l "$MACHO" 2>/dev/null | grep -A4 LC_ENCRYPTION_INFO | head -20 >> "$REPORT" || true
fi

# Swift detection
if have otool && otool -lV "$MACHO" 2>/dev/null | grep -q '__swift5_'; then
    echo "→ Contains __swift5_* sections: **Swift binary**." >> "$REPORT"
elif have jtool2 && jtool2 -l "$MACHO" 2>/dev/null | grep -q '__swift5_'; then
    echo "→ Contains __swift5_* sections: **Swift binary**." >> "$REPORT"
fi
fence_close

# ---- closing summary ------------------------------------------------------
{
  echo
  echo "## Next steps"
  echo
  echo "1. If \`cryptid 1\` above → run \`scripts/check-encryption.sh\` and read \`references/decryption-workflow.md\`."
  echo "2. If interesting libraries / frameworks found → run \`scripts/extract-ipa.sh\` and recurse."
  echo "3. If interesting strings (URLs / secrets) → run \`scripts/deep-secret-scan.sh\` and \`scripts/find-api-calls.sh\`."
  echo "4. Open \`$MACHO\` in Ghidra / Hopper / IDA — start at \`application:didFinishLaunchingWithOptions:\` (see \`ios-app-lifecycle.md\`)."
} >> "$REPORT"

echo "[+] Initial probe complete: $REPORT"
