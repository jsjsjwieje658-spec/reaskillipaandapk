#!/usr/bin/env bash
# audit-vulnerabilities.sh — static check for the most common iOS app
#                            vulnerability classes.
#
# Runs against an extracted .app bundle (post-decryption, post-extract-ipa).
# Generates a Markdown vulnerability report covering:
#   - ATS posture (NSAllowsArbitraryLoads, exception domains)
#   - URL-scheme handlers (CFBundleURLTypes)
#   - Universal Links (associated-domains entitlement)
#   - WebView misuse hints (UIWebView / WKWebView + javaScriptEnabled)
#   - Hard-coded secrets in plists / JSON (Firebase, AWS, GoogleService)
#   - Insecure local storage (sqlite, NSUserDefaults plists, CoreData)
#   - Logging of sensitive data (NSLog calls)
#   - Pasteboard / general pasteboard access
#   - Jailbreak detection symbols (so you know what to bypass)
#   - Outdated networking SDKs (heuristic version search)
#
# Usage:  audit-vulnerabilities.sh <path/to/Foo.app> [output-dir]
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: $0 <path/to/.app> [output-dir]" >&2
    exit 1
fi

APP="$1"
OUT="${2:-./vuln-audit-$(basename "${APP%.*}")}"
[[ ! -d "$APP" ]] && { echo "[!] Not a directory: $APP" >&2; exit 1; }
mkdir -p "$OUT"

REPORT="$OUT/vuln-audit.md"
NAME="$(basename "$APP" .app)"
MACHO="$APP/$NAME"
PLIST="$APP/Info.plist"

have() { command -v "$1" >/dev/null 2>&1; }

# Helper to read plist key in a portable way
plist_get() {
    local key="$1" file="$2"
    if have plutil; then
        plutil -extract "$key" raw -o - "$file" 2>/dev/null || true
    elif have plistutil; then
        plistutil -i "$file" -f xml 2>/dev/null \
          | awk -v k="<key>$key</key>" '$0 ~ k {getline; print; exit}' || true
    fi
}

{
  echo "# Vulnerability audit — $NAME"
  echo
  echo "- **App bundle:** \`$APP\`"
  echo "- **Audited:**    $(date -u +%FT%TZ)"
  echo
  echo "Static heuristics only. Each finding must be verified against source"
  echo "context and dynamic behaviour. False positives are expected."
} > "$REPORT"

# ---- 1. ATS posture -------------------------------------------------------
echo -e "\n## 1. App Transport Security (ATS)\n" >> "$REPORT"
if [[ -f "$PLIST" ]]; then
    if have plutil; then
        plutil -convert xml1 -o "$OUT/Info.plist.xml" "$PLIST" 2>/dev/null || cp "$PLIST" "$OUT/Info.plist.xml"
    elif have plistutil; then
        plistutil -i "$PLIST" -f xml -o "$OUT/Info.plist.xml" 2>/dev/null || cp "$PLIST" "$OUT/Info.plist.xml"
    else
        cp "$PLIST" "$OUT/Info.plist.xml"
    fi

    if grep -q 'NSAllowsArbitraryLoads' "$OUT/Info.plist.xml" 2>/dev/null; then
        if grep -A1 'NSAllowsArbitraryLoads</key>' "$OUT/Info.plist.xml" | grep -q '<true'; then
            echo "**FINDING:** \`NSAllowsArbitraryLoads = true\` — ATS disabled globally." >> "$REPORT"
        fi
    fi
    grep -E 'NSExceptionDomains|NSExceptionAllowsInsecureHTTPLoads|NSExceptionMinimumTLSVersion' "$OUT/Info.plist.xml" >> "$REPORT" 2>/dev/null \
      || echo "(no ATS exception keys)" >> "$REPORT"
else
    echo "_(no Info.plist found)_" >> "$REPORT"
fi

# ---- 2. URL schemes -------------------------------------------------------
echo -e "\n## 2. Custom URL schemes (CFBundleURLTypes)\n" >> "$REPORT"
echo '```' >> "$REPORT"
if [[ -f "$OUT/Info.plist.xml" ]]; then
    awk '/<key>CFBundleURLSchemes<\/key>/,/<\/array>/' "$OUT/Info.plist.xml" \
      | grep -oE '<string>[^<]+</string>' | sed 's/<[^>]*>//g' | sort -u >> "$REPORT" || echo "(none)" >> "$REPORT"
else
    echo "(no Info.plist)" >> "$REPORT"
fi
echo '```' >> "$REPORT"
echo "→ For each scheme, audit \`application:openURL:options:\` for input validation." >> "$REPORT"

# ---- 3. Universal Links ---------------------------------------------------
echo -e "\n## 3. Universal Links (associated-domains)\n" >> "$REPORT"
ENT="$OUT/entitlements.plist"
if have ldid; then
    ldid -e "$MACHO" > "$ENT" 2>/dev/null || true
elif have jtool2; then
    jtool2 --ent "$MACHO" > "$ENT" 2>/dev/null || true
elif have codesign; then
    codesign -d --entitlements - "$MACHO" > "$ENT" 2>/dev/null || true
fi
if [[ -s "$ENT" ]] && grep -q 'associated-domains' "$ENT"; then
    awk '/<key>com.apple.developer.associated-domains<\/key>/,/<\/array>/' "$ENT" \
      | grep -oE '<string>[^<]+</string>' | sed 's/<[^>]*>//g' >> "$REPORT" || true
else
    echo "_(none)_" >> "$REPORT"
fi

# ---- 4. WebView misuse ----------------------------------------------------
echo -e "\n## 4. WebView usage\n" >> "$REPORT"
{
  if have nm; then
      nm "$MACHO" 2>/dev/null | grep -E 'UIWebView|WKWebView|loadHTMLString|loadFileURL|evaluateJavaScript|javaScriptEnabled|allowFileAccessFromFileURLs|allowUniversalAccessFromFileURLs' \
        | sort -u | head -20
  fi
} >> "$REPORT" 2>/dev/null || echo "_(no WebView symbols found)_" >> "$REPORT"
grep -aoE 'WKWebView|UIWebView|javaScriptEnabled|allow(File|Universal)Access' "$MACHO" 2>/dev/null \
  | sort -u | head -10 >> "$REPORT" || true
echo "→ \`UIWebView\` is deprecated and insecure. \`allowFileAccessFromFileURLs=YES\` enables local-file XSS." >> "$REPORT"

# ---- 5. Hard-coded secrets in resources -----------------------------------
echo -e "\n## 5. Bundle secrets (Firebase, AWS, GoogleService, certificates)\n" >> "$REPORT"
echo '```' >> "$REPORT"
{
    find "$APP" -maxdepth 4 -type f \( \
        -iname 'GoogleService-Info.plist' -o \
        -iname 'firebase*.plist' -o \
        -iname 'firebase*adminsdk*.json' -o \
        -iname '*.p12' -o \
        -iname '*.pem' -o \
        -iname '*.cer' -o \
        -iname '*.pfx' -o \
        -iname 'awsconfiguration.json' -o \
        -iname 'cognitoidentity.plist' -o \
        -iname 'amplify*.json' -o \
        -iname 'aws-credentials*' \
        \) 2>/dev/null
    grep -RIE 'AKIA[0-9A-Z]{16}' "$APP" 2>/dev/null | head -5
    grep -RIE 'AIza[0-9A-Za-z_\-]{35}' "$APP" 2>/dev/null | head -5
    grep -RIE 'sk_live_[0-9a-zA-Z]{24,}' "$APP" 2>/dev/null | head -5
    grep -RIE 'xox[baprs]-[0-9a-zA-Z\-]{10,}' "$APP" 2>/dev/null | head -5
} >> "$REPORT"
echo '```' >> "$REPORT"

# ---- 6. Insecure local storage --------------------------------------------
echo -e "\n## 6. Local storage formats present in bundle\n" >> "$REPORT"
echo '```' >> "$REPORT"
find "$APP" -maxdepth 4 -type f \( -iname '*.sqlite' -o -iname '*.sqlite3' -o -iname '*.db' -o -iname '*.realm' -o -iname '*.cdm' -o -iname '*.momd' -o -iname '*.plist' \) 2>/dev/null \
  | head -30 >> "$REPORT"
echo '```' >> "$REPORT"
echo "→ Bundled DBs are read-only template seeds; runtime DBs live under \`Library/\`, \`Documents/\`. Inspect them on a real device." >> "$REPORT"

# ---- 7. Sensitive logging -------------------------------------------------
echo -e "\n## 7. Logging of potentially sensitive data\n" >> "$REPORT"
echo '```' >> "$REPORT"
if have nm; then
    nm "$MACHO" 2>/dev/null | grep -E 'NSLog|os_log' | head -5 >> "$REPORT" || true
fi
strings "$MACHO" 2>/dev/null \
  | grep -iE '(password|token|secret|cookie|session|jwt|otp|pin|pan|cvv).{0,40}=%' \
  | head -10 >> "$REPORT" || echo "(no obvious sensitive log format strings)" >> "$REPORT"
echo '```' >> "$REPORT"

# ---- 8. Pasteboard --------------------------------------------------------
echo -e "\n## 8. Pasteboard usage\n" >> "$REPORT"
echo '```' >> "$REPORT"
if have nm; then
    nm "$MACHO" 2>/dev/null | grep -E 'UIPasteboard|generalPasteboard|setString:|setItems:' | sort -u | head -10 >> "$REPORT" || echo "(no pasteboard symbols)" >> "$REPORT"
fi
echo '```' >> "$REPORT"

# ---- 9. Jailbreak detection (so you know what to bypass) ------------------
echo -e "\n## 9. Jailbreak-detection symbols / strings\n" >> "$REPORT"
echo '```' >> "$REPORT"
{
    strings "$MACHO" 2>/dev/null \
      | grep -E '/Applications/Cydia\.app|/Library/MobileSubstrate|/usr/sbin/sshd|/bin/bash|/etc/apt|/private/var/lib/apt|/private/var/stash|/private/var/tmp/cydia\.log|cydia://|sileo://|undecimus://' \
      | sort -u | head -20
    if have nm; then
        nm "$MACHO" 2>/dev/null | grep -iE 'jailbroken|jailbreak|isJailbroken|detectJailbreak|IOSSecuritySuite' | head -10
    fi
} >> "$REPORT"
echo '```' >> "$REPORT"
echo "→ See \`references/dynamic-instrumentation.md\` for Frida bypass patterns." >> "$REPORT"

# ---- 10. Outdated networking SDKs (heuristic) -----------------------------
echo -e "\n## 10. Networking SDK versions (heuristic)\n" >> "$REPORT"
echo '```' >> "$REPORT"
strings "$MACHO" 2>/dev/null \
  | grep -E '(AFNetworking|Alamofire|RestKit|MKNetworkKit|Moya)[ /]?[0-9]+\.[0-9]+(\.[0-9]+)?' \
  | sort -u | head -10 >> "$REPORT" || echo "(none detected)" >> "$REPORT"
echo '```' >> "$REPORT"
echo "→ Cross-check versions against CVE databases (see \`references/sdk-fingerprinting.md\`)." >> "$REPORT"

echo -e "\n---\n_Report generated by audit-vulnerabilities.sh_" >> "$REPORT"
echo "[+] Vulnerability audit complete: $REPORT"
