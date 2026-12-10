#!/usr/bin/env bash
# REA — iOS IPA pipeline: unpack → [user edits] → strip old sig → resign → repack → verify
#
# Usage:
#   ipa-repack.sh unpack  <app.ipa> [work_dir]
#   ipa-repack.sh sign    <work_dir> <out.ipa>          # re-sign + repack + verify
#   ipa-repack.sh ldid    <work_dir> <out.ipa>          # fake-sign (jailbreak) path
#
# Sign mode env:
#   IDENTITY   e.g. "Apple Development: You (TEAMID)"   (codesign, macOS)
#   ENTITLEMENTS  path to entitlements.plist           (optional)
#   PROFILE    path to .mobileprovision                (optional)
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing tool: $1"; }

find_app() {
  local root="$1" app
  app=$(find "$root/Payload" -maxdepth 1 -name '*.app' | head -1)
  [[ -n "$app" ]] || die "no Payload/*.app inside $root"
  echo "$app"
}

strip_signatures() {
  local root="$1"
  find "$root" -type d -name _CodeSignature -exec rm -rf {} + 2>/dev/null || true
  find "$root" -name 'embedded.mobileprovision' -delete 2>/dev/null || true
}

sign_nested() {   # inner first: Frameworks, then PlugIns/.appex, then app
  local app="$1" ident="$2" ents="${3:-}"
  local f
  if [[ -d "$app/Frameworks" ]]; then
    for f in "$app"/Frameworks/*; do
      [[ -e "$f" ]] || continue
      codesign -f -s "$ident" --timestamp=none "$f"
    done
  fi
  if [[ -d "$app/PlugIns" ]]; then
    for f in "$app"/PlugIns/*.appex; do
      [[ -e "$f" ]] || continue
      codesign -f -s "$ident" --timestamp=none --entitlements "${ents:-ent.plist}" "$f"
    done
  fi
  if [[ -n "$ents" ]]; then
    codesign -f -s "$ident" --timestamp=none --entitlements "$ents" "$app"
  else
    codesign -f -s "$ident" --timestamp=none "$app"
  fi
}

repack() {   # $1=workdir $2=out.ipa
  ( cd "$1" && zip -qry "$2" Payload )
}

cmd="${1:-}"; shift || true
case "$cmd" in
  unpack)
    IN=${1:?usage: unpack <app.ipa> [work_dir]}; WORK=${2:-"${IN%.ipa}-work"}
    need unzip
    rm -rf "$WORK"; mkdir -p "$WORK"
    unzip -q "$IN" -d "$WORK"
    APP=$(find_app "$WORK")
    echo "UNPACKED -> $WORK"
    echo "APP: $APP"
    echo "Binary: $APP/$(basename "${APP%.app}")"
    echo "Edit plist with: python3 -c \"import plistlib;...\"  (see references/ios-patching.md)"
    echo "Next: ipa-repack.sh sign $WORK <out.ipa>"
    ;;
  sign)
    WORK=${1:?usage: sign <work_dir> <out.ipa>}; OUT=${2:?missing out.ipa}
    need codesign; need zip
    [[ -n "${IDENTITY:-}" ]] || die "set IDENTITY (security find-identity -v -p codesigning)"
    APP=$(find_app "$WORK")
    strip_signatures "$WORK"
    if [[ -n "${PROFILE:-}" ]]; then
      cp "$PROFILE" "$APP/embedded.mobileprovision"
    fi
    ENT=""
    if [[ -n "${ENTITLEMENTS:-}" ]]; then ENT="$ENTITLEMENTS"
    else
      # extract current entitlements as starting point
      if codesign -d --entitlements :- "$APP" > "$WORK/ent.plist" 2>/dev/null; then
        ENT="$WORK/ent.plist"; echo "entitlements extracted -> $ENT (strip unsupported keys!)"
      fi
    fi
    sign_nested "$APP" "$IDENTITY" "$ENT"
    codesign --verify --deep --strict "$APP" && echo "SIGN-VERIFY: OK"
    repack "$WORK" "$OUT"
    echo "IPA -> $OUT"
    ;;
  ldid)
    WORK=${1:?usage: ldid <work_dir> <out.ipa>}; OUT=${2:?missing out.ipa}
    need ldid; need zip
    APP=$(find_app "$WORK")
    BIN="$APP/$(basename "${APP%.app}")"
    strip_signatures "$WORK"
    if [[ -n "${ENTITLEMENTS:-}" ]]; then ldid -S"${ENTITLEMENTS}" "$BIN"; else ldid -S "$BIN"; fi
    # fake-sign nested dylibs too if ldid sees them
    if [[ -d "$APP/Frameworks" ]]; then
      find "$APP/Frameworks" -type f -perm -u+x -exec ldid -S {} \; 2>/dev/null || true
    fi
    ldid -e "$BIN" >/dev/null 2>&1 && echo "LDID-SIGN: OK"
    repack "$WORK" "$OUT"
    echo "IPA -> $OUT (jailbreak fake-sign; install via TrollStore/AppSync/ideviceinstaller)"
    ;;
  *)
    sed -n '2,12p' "$0"; exit 2 ;;
esac
