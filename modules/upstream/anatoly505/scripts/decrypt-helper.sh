#!/usr/bin/env bash
# decrypt-helper.sh — wrapper to drive an iOS app decryption from the host
#
# Detects encryption status, then helps you run the appropriate tool
# (ipadecrypt / bagbak / frida-ios-dump / Clutch). It assumes you have:
#   - a jailbroken iOS device reachable via USB or network,
#   - the chosen decrypter installed (host-side or on the device).
#
# Usage:  decrypt-helper.sh <bundle-id-or-app-name> [output-dir]
# Example: decrypt-helper.sh com.example.app ./decrypted/
set -euo pipefail

BUNDLE="${1:-}"
OUT="${2:-./decrypted}"
[[ -z "$BUNDLE" ]] && { echo "Usage: $0 <bundle-id|app-name|app-store-url> [output-dir]" >&2; exit 1; }
mkdir -p "$OUT"

have() { command -v "$1" >/dev/null 2>&1; }

cat <<EOF
[*] Decryption helper
    Target bundle:  $BUNDLE
    Output dir:     $OUT

This script can drive several decryption back-ends. Pick the one matching
your device and iOS version. Make sure your jailbroken device is connected
and reachable (USB → iproxy 2222 22 → ssh root@127.0.0.1 -p 2222, or SSH
over Wi-Fi for ipadecrypt).

EOF

PS3="Choose a decryption back-end (q to quit) > "
options=(
    "ipadecrypt (end-to-end, iOS 14-26, downloads from App Store, SSH-driven)"
    "bagbak (Frida-based, iOS 14-17 with checkra1n/palera1n/Dopamine)"
    "frida-ios-dump (legacy Frida-based, iOS 11-15)"
    "Clutch (very old, iOS 9-10)"
    "Show ipadecrypt install instructions"
    "Show bagbak install instructions"
    "Show frida-ios-dump install instructions"
    "Quit"
)
select opt in "${options[@]}"; do
    case "$opt" in
        ipadecrypt*)
            if ! have ipadecrypt; then
                echo "[!] ipadecrypt not in PATH. Install with:"
                echo "    go install github.com/londek/ipadecrypt/cmd/ipadecrypt@latest"
                echo "    # or download from https://github.com/londek/ipadecrypt/releases"
                exit 1
            fi
            echo "[+] Running ipadecrypt — end-to-end decrypt (download + install + decrypt + pack)"
            echo "    Input can be: bundle-id, App Store ID, App Store URL, or local .ipa path"
            echo ""
            if [[ ! -f "$HOME/.ipadecrypt/config.json" ]]; then
                echo "[!] First-time setup required. Running bootstrap..."
                echo "    This will configure: Apple ID, SSH to device, prerequisites, helper."
                ipadecrypt bootstrap
            fi
            cd "$OUT"
            ipadecrypt decrypt "$BUNDLE"
            echo "[+] Done. Decrypted IPA in $OUT/"
            break
            ;;
        bagbak*)
            if ! have bagbak; then
                echo "[!] bagbak not in PATH on host. Install with:"
                echo "    npm install -g bagbak"
                exit 1
            fi
            echo "[+] Running bagbak — decrypted IPA will land in $OUT/"
            cd "$OUT"
            bagbak "$BUNDLE"
            echo "[+] Done. Look for *.ipa in $OUT/"
            break
            ;;
        frida-ios-dump*)
            if [[ ! -x ./dump.py && ! -x dump.py ]]; then
                echo "[!] dump.py (frida-ios-dump) not found in current dir."
                echo "    git clone https://github.com/AloneMonkey/frida-ios-dump"
                echo "    cd frida-ios-dump && pip install -r requirements.txt"
                exit 1
            fi
            echo "[+] Running frida-ios-dump"
            python3 ./dump.py -o "$OUT/${BUNDLE//./_}.ipa" "$BUNDLE"
            break
            ;;
        Clutch*)
            echo "[*] Clutch runs ON the device, not the host."
            echo "    On the jailbroken device (over SSH):"
            echo "      iproxy 2222 22 &"
            echo "      ssh root@127.0.0.1 -p 2222"
            echo "      Clutch -i               # list installed apps"
            echo "      Clutch -d <bundle-id>   # decrypt"
            echo "      # decrypted IPA lands in /var/mobile/Documents/Dumped/"
            echo "      scp -P 2222 root@127.0.0.1:/var/mobile/Documents/Dumped/*.ipa $OUT/"
            break
            ;;
        "Show ipadecrypt install instructions")
            cat <<'INNER'
Installation (one-time):

Host (macOS / Linux / Windows — anything with SSH):
  # Option A: go install
  go install github.com/londek/ipadecrypt/cmd/ipadecrypt@latest

  # Option B: prebuilt binary
  # Download from https://github.com/londek/ipadecrypt/releases/latest

Device (jailbroken, iOS 14-26, palera1n / Dopamine / checkra1n):
  Install via Sileo:
    - OpenSSH           (SSH server)
    - AppSync Unified   (add repo https://lukezgd.github.io/repo)
    - appinst           (installs modified IPAs)
    - zip               (packages the decrypted IPA)

First-time setup:
  ipadecrypt bootstrap
  # 1. Apple ID sign-in (handles 2FA; creds stay in ~/.ipadecrypt/config.json)
  # 2. Device SSH config (host / user / password)
  # 3. Prerequisites check (AppSync, appinst, zip)
  # 4. Helper upload (small arm64 binary → device)

Then:
  ipadecrypt decrypt <bundle-id|app-store-id|app-store-url|path-to-ipa>

How it works (no Frida needed!):
  1. Downloads the app from the App Store (Apple Configurator impersonation)
  2. Installs on device via appinst (AppSync bypasses signature check)
  3. On-device helper spawns target suspended via SpringBoard Services
  4. Uses mremap_encrypted (syscall 489) via thread hijack for decryption
  5. Patches cryptid=0, packs decrypted IPA, pulls back to host over SFTP

Advantages over Frida-based tools:
  - No Frida server required on device
  - Works on iOS 16-26 where Frida-based tools may break
  - Downloads apps automatically (no need to have the app installed)
  - Handles app extensions and plugins recursively
  - Single binary, no Python/Node.js dependencies
INNER
            ;;
        "Show bagbak install instructions")
            cat <<'INNER'
Installation (one-time):

Host:
  brew install node     # macOS
  apt install nodejs    # Linux
  npm install -g bagbak
  pip3 install frida-tools

Device (jailbroken):
  Install Frida server (Sileo: https://build.frida.re).
  Make sure the app is installed and visible: frida-ps -Uai

Then: bagbak <bundle-id>
INNER
            ;;
        "Show frida-ios-dump install instructions")
            cat <<'INNER'
Installation (one-time):

Host:
  pip3 install frida-tools
  git clone https://github.com/AloneMonkey/frida-ios-dump
  cd frida-ios-dump
  pip3 install -r requirements.txt

Device (jailbroken):
  Add Frida repo to Sileo/Cydia: https://build.frida.re
  Install: frida → frida-server runs at boot

USB tunnel: brew install libimobiledevice && iproxy 2222 22

Then: python3 dump.py <bundle-id>
INNER
            ;;
        Quit) break ;;
        *) echo "Invalid option" ;;
    esac
done

cat <<'EOF'

After decryption verify with:
    otool -l <decrypted>/Payload/<App>.app/<App> | grep -A4 LC_ENCRYPTION_INFO
    # cryptid 0 → success

Then proceed with normal pipeline:
    scripts/initial-probe.sh <decrypted-app>
    scripts/extract-ipa.sh   <decrypted-ipa>
EOF
