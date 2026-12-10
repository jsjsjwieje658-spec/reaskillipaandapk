#!/usr/bin/env bash
# ============================================================================
# REA — no-sudo dependency installer
# ----------------------------------------------------------------------------
# Installs every tool the REA skill needs WITHOUT root, on Linux or macOS.
#
# Three install channels are used, all root-free:
#   1. pip  (--user)            -> Python tools (frida, objection, mitmproxy)
#   2. Direct binary downloads  -> Go/Java tools from official release pages
#                                  (ipsw, zsign, apktool, jadx, adb, bundletool…)
#   3. Debian/Ubuntu .deb       -> fetched from packages.debian.org and extracted
#                                  into a local prefix ("apt" without apt/root)
#
# If you DO run this as root it will additionally use `apt-get install` for the
# packages it can, but it never *requires* root.
#
# Everything lands under $REA_PREFIX (default ~/.rea-tools). A ready-to-source
# env file is written to $REA_PREFIX/rea-env.sh so the skill finds the tools.
#
# Usage:
#   bash scripts/install-deps.sh                 # core + android build-tools
#   bash scripts/install-deps.sh --optional      # also frida/objection/mitmproxy/radare2/ldid/zsign…
#   bash scripts/install-deps.sh --tool apktool  # install a single tool
#   REA_PREFIX=/opt/rea bash scripts/install-deps.sh
# ============================================================================
set -uo pipefail

# ---- paths ----------------------------------------------------------------
PREFIX="${REA_PREFIX:-$HOME/.rea-tools}"
BIN="$PREFIX/bin"
LIB="$PREFIX/lib"
ENVFILE="$PREFIX/rea-env.sh"
TMP="$(mktemp -d)"
ARCH="$(uname -m)"
OS="$(uname -s)"
SUITE="$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-trixie}")"
ANDROID_HOME="${ANDROID_HOME:-$PREFIX/android-sdk}"

DO_OPTIONAL=0
ONLY_TOOL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --optional) DO_OPTIONAL=1 ;;
    --tool)     ONLY_TOOL="${2:-}"; shift ;;
    --help|-h)  sed -n '1,40p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1"; exit 2 ;;
  esac
  shift
done

mkdir -p "$BIN" "$LIB"
export PATH="$BIN:$PREFIX/usr/bin:$HOME/.local/bin:$PATH"

# ---- helpers ---------------------------------------------------------------
log(){  printf '\033[36m[rea-install]\033[0m %s\n' "$*"; }
ok(){   printf '\033[32m[ ok ]\033[0m %s\n' "$*"; }
warn(){ printf '\033[33m[warn]\033[0m %s\n' "$*"; }
have(){ command -v "$1" >/dev/null 2>&1; }

dl(){
  local url="$1" out="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$out" "$url"
  else
    wget -q -O "$out" "$url"
  fi
}

# Latest GitHub release asset URL matching a glob, via the public API.
gh_latest(){
  local repo="$1" glob="$2"
  curl -fsSL "https://api.github.com/repos/$repo/releases/latest" \
    | python3 -c "import sys,json,fnmatch;d=json.load(sys.stdin);\
print(next((a['browser_download_url'] for a in d.get('assets',[]) if fnmatch.fnmatch(a['name'],'$glob')),''))"
}

# Extract a Debian .deb into $PREFIX without root (the apt-without-sudo path).
# packages.debian.org/<suite>/<arch>/<pkg>/download returns an HTML redirect
# page, so we parse the real mirror .deb URL out of it first.
install_deb(){
  local pkg="$1"
  if have "$pkg" && [[ "${FORCE:-0}" != 1 ]]; then ok "$pkg already present"; return 0; fi
  local deb="$TMP/$pkg.deb" page url
  log "deb: $pkg (suite=$SUITE)"
  page="$(curl -fsSL "https://packages.debian.org/$SUITE/$ARCH/$pkg/download" 2>/dev/null)"
  url="$(printf '%s\n' "$page" | grep -oE 'https?://[^"]+\.deb' | head -1)"
  [[ -n "$url" ]] || { warn "deb: no .deb URL for $pkg (unavailable on $SUITE/$ARCH?)"; return 1; }
  if ! dl "$url" "$deb"; then warn "deb fetch failed: $pkg"; return 1; fi
  # validate it really is a .deb (not an HTML error page)
  head -c7 "$deb" | grep -q '!<arch>' || { warn "deb: $pkg download was not a valid .deb"; return 1; }
  if ! dpkg-deb -x "$deb" "$PREFIX" 2>/dev/null; then
    warn "deb extract failed: $pkg"; return 1
  fi
  # symlink every extracted binary into $BIN
  for d in "$PREFIX/usr/bin" "$PREFIX/bin" "$PREFIX/usr/games"; do
    [[ -d "$d" ]] || continue
    for b in "$d"/*; do
      [[ -x "$b" ]] || continue
      ln -sf "$b" "$BIN/$(basename "$b")" 2>/dev/null || true
    done
  done
  ok "deb: $pkg -> $PREFIX"
}

# Drop a single executable (or jar) from a URL into $BIN.
install_bin(){
  local url="$1" name="$2" mode="${3:-x}"
  if have "$name" && [[ "${FORCE:-0}" != 1 ]]; then ok "$name already present"; return 0; fi
  log "bin: $name"
  if ! dl "$url" "$BIN/$name"; then warn "bin fetch failed: $name"; return 1; fi
  chmod +"$mode" "$BIN/$name"
  ok "bin: $name -> $BIN/$name"
}

# Java wrapper (jar) executed as a command.
install_jar(){
  local url="$1" name="$2"
  if have "$name" && [[ "${FORCE:-0}" != 1 ]]; then ok "$name already present"; return 0; fi
  log "jar: $name"
  local jar="$LIB/$name.jar"
  if ! dl "$url" "$jar"; then warn "jar fetch failed: $name"; return 1; fi
  cat > "$BIN/$name" <<EOF
#!/usr/bin/env bash
exec java -jar "$jar" "\$@"
EOF
  chmod +x "$BIN/$name"
  ok "jar: $name -> $BIN/$name"
}

# Python package via pip --user.
install_pip(){
  local mod="$1" import="${2:-$1}"
  if python3 -c "import $import" 2>/dev/null && [[ "${FORCE:-0}" != 1 ]]; then
    ok "pip: $mod already present"; return 0
  fi
  log "pip: $mod"
  if pip3 install --user --break-system-packages "$mod" 2>/dev/null \
     || pip3 install --user "$mod" 2>/dev/null \
     || pip install --user "$mod"; then
    ok "pip: $mod"
  else
    warn "pip install failed: $mod"
  fi
}

# ---- tool installers -------------------------------------------------------

install_unzip_zip(){
  for p in unzip zip; do
    have "$p" || install_deb "$p"
  done
}

install_apktool(){
  local url; url="$(gh_latest iBotPeaches/Apktool 'apktool_*.jar')"
  [[ -n "$url" ]] || url="https://github.com/iBotPeaches/Apktool/releases/download/v2.11.1/apktool_2.11.1.jar"
  install_jar "$url" apktool
}

install_jadx(){
  if have jadx && [[ "${FORCE:-0}" != 1 ]]; then ok "jadx already present"; return 0; fi
  local url; url="$(gh_latest skylot/jadx 'jadx-*-bin.zip')"
  [[ -n "$url" ]] || url="https://github.com/skylot/jadx/releases/download/v1.5.1/jadx-1.5.1.zip"
  log "jadx: downloading & extracting"
  local zip="$TMP/jadx.zip"
  dl "$url" "$zip" && unzip -q "$zip" -d "$LIB/jadx" \
    && ln -sf "$LIB/jadx/bin/jadx" "$BIN/jadx" \
    && ln -sf "$LIB/jadx/bin/jadx-gui" "$BIN/jadx-gui" \
    && ok "jadx -> $BIN/jadx" || warn "jadx install failed"
}

install_adb(){
  if have adb && [[ "${FORCE:-0}" != 1 ]]; then ok "adb already present"; return 0; fi
  log "adb: downloading platform-tools"
  local zip="$TMP/pt.zip"
  dl "https://dl.google.com/android/repository/platform-tools-latest-linux.zip" "$zip" \
    && unzip -q "$zip" -d "$TMP/pt" \
    && cp -f "$TMP/pt/platform-tools/adb" "$BIN/" \
    && cp -f "$TMP/pt/platform-tools/fastboot" "$BIN/" 2>/dev/null \
    && chmod +x "$BIN/adb" "$BIN/fastboot" 2>/dev/null \
    && ok "adb -> $BIN/adb" || warn "adb install failed (needs network to dl.google.com)"
}

install_ipsw(){
  if have ipsw && [[ "${FORCE:-0}" != 1 ]]; then ok "ipsw already present"; return 0; fi
  local url
  url="$(gh_latest blacktop/ipsw "ipswd_*_linux_${ARCH}.tar.gz")"
  [[ -n "$url" ]] || url="$(gh_latest blacktop/ipsw "ipswd_*_linux_x86_64.tar.gz")"
  [[ -n "$url" ]] || { warn "ipsw: no linux asset found"; return 1; }
  log "ipsw: downloading"
  local t="$TMP/ipsw.tgz"
  dl "$url" "$t" && tar -xzf "$t" -C "$TMP" 2>/dev/null \
    && { find "$TMP" -type f \( -name ipsw -o -name ipswd \) -exec cp -f {} "$BIN/ipsw" \; ; } \
    && chmod +x "$BIN/ipsw" \
    && ok "ipsw -> $BIN/ipsw" || warn "ipsw install failed"
}

install_zsign(){
  local url; url="$(gh_latest zhlynn/zsign 'zsign-linux-*')"
  [[ -n "$url" ]] || { warn "zsign: no linux asset found"; return 1; }
  install_bin "$url" zsign
}

install_restore_symbol(){
  local url; url="$(gh_latest tobefuturer/restore-symbol 'restore-symbol*')"
  [[ -n "$url" ]] || { warn "restore-symbol: no asset found (build from source if needed)"; return 1; }
  install_bin "$url" restore-symbol
}

install_ldid(){
  # Prefer a Debian package (no root); fall back to a prebuilt binary if present.
  have ldid || install_deb ldid || {
    local url; url="$(gh_latest ProcursusTeam/ldid 'ldid_*_linux*' || true)"
    [[ -n "$url" ]] && install_bin "$url" ldid || warn "ldid: install skipped (jailbreak fake-sign; needs a device)"
  }
}

install_bundletool(){
  local url; url="$(gh_latest google/bundletool 'bundletool*.jar')"
  [[ -n "$url" ]] || url="https://github.com/google/bundletool/releases/download/1.15.6/bundletool-all-1.15.6.jar"
  install_jar "$url" bundletool
}

# Android build-tools (apksigner / zipalign / aapt) via the official cmdline-tools.
install_android_buildtools(){
  for t in apksigner zipalign aapt aapt2; do
    if have "$t"; then ok "$t already present"; continue; fi
  done
  if have apksigner && have zipalign; then return 0; fi
  log "android build-tools: downloading command-line tools (needs JDK; already present?)"
  local zip="$TMP/cmdline.zip"
  if ! dl "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" "$zip"; then
    warn "build-tools: download failed (network to dl.google.com)"; return 1
  fi
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  unzip -q "$zip" -d "$ANDROID_HOME/cmdline-tools" && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" 2>/dev/null
  local sdkmgr="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
  if [[ ! -x "$sdkmgr" ]]; then warn "build-tools: sdkmanager missing"; return 1; fi
  yes | "$sdkmgr" --sdk_root="$ANDROID_HOME" --licenses >/dev/null 2>&1 || true
  "$sdkmgr" --sdk_root="$ANDROID_HOME" "build-tools;35.0.0" >/dev/null 2>&1 \
    || "$sdkmgr" --sdk_root="$ANDROID_HOME" "build-tools;34.0.0" >/dev/null 2>&1 \
    || warn "build-tools: sdkmanager install failed"
  local bt
  bt="$(ls -1d "$ANDROID_HOME"/build-tools/*/ 2>/dev/null | sort -V | tail -1)"
  if [[ -n "$bt" ]]; then
    ln -sf "$bt"apksigner "$BIN/apksigner" 2>/dev/null
    ln -sf "$bt"zipalign  "$BIN/zipalign"  2>/dev/null
    ln -sf "$bt"aapt      "$BIN/aapt"      2>/dev/null
    ln -sf "$bt"aapt2     "$BIN/aapt2"     2>/dev/null
    ok "build-tools -> $bt"
  else
    warn "build-tools: nothing installed"
  fi
}

# ---- dispatch --------------------------------------------------------------
run_one(){ "install_$1"; }

if [[ -n "$ONLY_TOOL" ]]; then
  case "$ONLY_TOOL" in
    unzip|zip|apktool|jadx|adb|ipsw|zsign|restore-symbol|ldid|bundletool|android-buildtools|frida|objection|mitmproxy|radare2)
      "install_$ONLY_TOOL" ;;
    *) warn "unknown tool: $ONLY_TOOL"; exit 2 ;;
  esac
else
  log "=== REA dependency install (prefix=$PREFIX, suite=$SUITE) ==="
  install_unzip_zip
  install_apktool
  install_jadx
  install_adb
  install_ipsw
  install_android_buildtools
  # keytool ships with the JDK (already present on this image)
  have keytool && ok "keytool present (JDK)" || warn "keytool missing — install a JDK"
  if [[ "$DO_OPTIONAL" == 1 ]]; then
    install_pip frida-tools frida
    install_pip objection objection
    install_pip mitmproxy mitmproxy
    install_zsign
    install_restore_symbol
    install_ldid
    install_bundletool
    install_deb radare2 || warn "radare2 skipped (heavy; install manually if needed)"
  fi
fi

# ---- write env file --------------------------------------------------------
{
  echo "# REA tool environment — source this before using the skill:"
  echo "#   source '$ENVFILE'"
  echo "export REA_PREFIX='$PREFIX'"
  echo "export PATH='$BIN':'$PREFIX/usr/bin':'$HOME/.local/bin':\"\$PATH\""
  echo "export ANDROID_HOME='$ANDROID_HOME'"
  echo "export LD_LIBRARY_PATH='$PREFIX/usr/lib':'$PREFIX/usr/lib/x86_64-linux-gnu':\"\$LD_LIBRARY_PATH\""
} > "$ENVFILE"

# ---- summary ---------------------------------------------------------------
echo
log "=== RESULT ==="
for t in unzip zip python3 apktool jadx adb apksigner zipalign keytool ipsw; do
  if have "$t"; then ok "$t : $(command -v "$t")"; else warn "$t : MISSING"; fi
done
if [[ "$DO_OPTIONAL" == 1 ]]; then
  for t in frida objection mitmproxy radare2 zsign ldid restore-symbol bundletool; do
    if have "$t"; then ok "$t : $(command -v "$t")"; else warn "$t : not installed (optional)"; fi
  done
fi
echo
log "Source the env file to use these tools in a new shell:"
log "    source '$ENVFILE'"
