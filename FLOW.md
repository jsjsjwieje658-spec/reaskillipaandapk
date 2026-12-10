# REA — A→Z Working Flow (the one-page operating manual)

This is the **single end-to-end flow** the agent follows for every job:
from a raw `.apk`/`.ipa` in hand to a verified, modified package. Each step
lists: **do → expected output → if it fails (error → fix)**. Deep detail is
one load away (routing in `modules/README.md`).

```
A. GATE ─▶ B. TRIAGE ─▶ C. EXTRACT ─▶ D. UNDERSTAND ─▶ E. LOCATE
                                                              │
G. REPORT ◀── F. VERIFY ◀── G. REBUILD+SIGN ◀── H. PATCH ◀────┘
     ▲                                                        │
     └───────────── loop back on any failure ◀───────────────┘
```

---

## Step A — Authorization gate (skip = refuse)

**Do:** confirm the target is the user's own app, an explicit lab target
(OWASP UnCrackable/CTF), or an engagement in writing. Record
`sha256sum target.*` of the original; never overwrite it.

| If | Fix |
|---|---|
| Ownership/permission unclear | Ask the user (`ask_user`). No answer → stop. |
| User wants to redistribute a patched commercial app | Out of scope — say no, offer analysis-only. |

## Step B — Triage & classify

**Do:**
```bash
file target.apk && unzip -l target.apk | head          # APK?
aapt dump badging target.apk                            # pkg/version/sdk (if aapt present)
file target.ipa && unzip -l target.ipa | grep '\.app/'  # IPA?
# iOS only — encryption check:
ipsw macho info Payload/App.app/App | grep -i crypt     # cryptid 0|1
```
**Expected:** artifact type + package/bundle id + (iOS) cryptid.

| Error / symptom | Fix |
|---|---|
| `.xapk` / `.apks` / `.aab` not installable | XAPK = zip → take `base.apk`+splits; APKS → `bundletool install-apks`; AAB → `bundletool build-apks --mode=universal` (load `upstream/apk-reverse/SKILL.md`) |
| `cryptid 1` (FairPlay) | Must decrypt first → `anatoly505/scripts/decrypt-helper.sh` (ipadecrypt→bagbak→frida-ios-dump) — see `references/ios-patching.md` §2 |
| Fat Mach-O / universal | `lipo -thin arm64` or `ipsw macho thin` before analysis |

## Step C — Extract / decompile (both views)

**Do — APK:**
```bash
apktool d target.apk -o work/src -f     # editable smali + XML   ← PATCH TARGET
jadx -d work/jadx target.apk            # readable Java          ← READ ONLY
```
**Do — IPA:**
```bash
unzip -q target.ipa -d work/ipa
ipsw class-dump work/ipa/Payload/App.app > work/class-dump.txt
strings -a work/ipa/Payload/App.app/App | sort -u > work/strings.txt
```
**Expected:** smali tree / class-dump + strings on disk.

**MANDATORY baseline round-trip (before any edit):**
```bash
apktool b work/src -o work/b.apk && zipalign -P 16 -f 4 work/b.apk work/b-al.apk && \
apksigner sign --ks lab.jks --out work/b-signed.apk work/b-al.apk && \
apksigner verify --verbose work/b-signed.apk
```

| Error / symptom | Fix |
|---|---|
| `apktool d` fails ("Magic APK") | Update apktool nightly; `apktool empty-framework-dir --force`; retry |
| `apktool b` resource/`brut.androlib` error | Re-run with `--use-aapt2`; install SDK platform matching targetSdk |
| `Couldn't find android-XX target` | `sdkmanager "platforms;android-XX"` |
| Baseline already broken | **STOP** — fix pipeline first; never edit on a broken baseline (else crashes are unattributable) |
| ipsw/class-dump missing | `bash scripts/check-deps.sh --install` |

## Step D — Understand structure

**Do:** write `STRUCTURE.md` (evidence: file:line everywhere).
- APK: manifest (launcher activity, exported components, deep links,
  `networkSecurityConfig`, debuggable) · architecture (MVC/MVVM…) ·
  multidex layout · which `.so` holds JNI logic.
- IPA: `Info.plist` (schemes, ATS) · entitlements · class-dump survey
  (`*ViewController* *API* *Service* *Manager*`) · frameworks inventory.

| Symptom | Fix |
|---|---|
| Obfuscated `a.smali` everywhere | Locate real package: `grep -rl "com/your/pkg" smali*/ \| head`, map from jadx output |
| Swift symbols mangled | Use property/protocol names as anchors (`anatoly505/scripts/restore-symbols.sh` before deep RE) |

## Step E — Locate the exact code (the 6-rung ladder)

**Do** (details `references/locate-code.md`): string anchor → semantic
names → call-flow trace → native `.so`/Mach-O (r2/Ghidra) → Frida hook
(stack trace = caller chain) → network side (mitmproxy).
**Output:** `PATCH-PLAN.md` — *feature → file → function → line/offset →
current logic → planned change → risk*.

| Symptom | Fix |
|---|---|
| Grep returns nothing | Try user-visible UI strings (`res/values/strings.xml`, `.lproj`), then jadx-only readable names |
| Logic is native | `grep -rn "native " jadx/` → hook JNI bridge with Frida → confirm before patching |
| Two failures same shape | **Two-strike rule** (`upstream/apk-reverse/routing.md`): your model of the code is wrong — re-read, don't retry variants |

## Step F — Apply the patch (one logical change per cycle)

**Do — APK (smali):** edit `work/src/smali/...` only — NEVER jadx output.
```smali
const/4 v0, 0x0  →  const/4 v0, 0x1     # force true (keep .registers count!)
if-eqz v0, :fail →  if-nez v0, :fail     # invert branch
```
Tools: `upstream/apk-reverse/scripts/patch_smali.py` (method-body replace),
`smtool.py`, `upstream/ptn1411/binary-patcher/scripts/apply_patch.py`
(hex, same-length, verify-original-first).

**Do — IPA:** edit decoded plists / binary **at file offsets, same byte
length** (ARM64: `MOV W0,#1=20 00 80 52`, `RET=C0 03 5F D6`,
`NOP=1F 20 03 D5`). Guide: `upstream/anatoly505/binary-patching.md`.

| Error / symptom | Fix |
|---|---|
| Instant crash after smali edit | Wrong `.registers` or syntax → revert; registers must stay identical |
| Patch seems applied but feature unchanged | You edited jadx output or a dead branch → re-locate (Step E), patch the **final boolean** before the error path |
| Hex patch crashes at load | Patched VA not file offset, or wrong slice → recompute (`ipsw macho info` fileoff), patch executed arm64 slice |
| String replacement breaks dex | Preserve `string_ids` ordering — use `patch_smali.py`/`dexpatch`, never raw byte-edit strings in-place |

## Step G — Rebuild & sign

**APK (order is law: build → align → sign → verify):**
```bash
apktool b work/src -o work/patched.apk           # --use-aapt2 on resource errors
zipalign -P 16 -f -v 4 work/patched.apk work/al.apk
apksigner sign --ks lab.jks --out work/signed.apk work/al.apk
apksigner verify --verbose --print-certs work/signed.apk
# or: scripts/apk-rebuild.sh build work/src work/signed.apk
```
**IPA (inner first, outer last):**
```bash
rm -rf work/ipa/Payload/App.app/_CodeSignature
# entitlements ⊆ your profile (strip push/iCloud/>3 app-groups if free ID)
for f in work/ipa/Payload/App.app/Frameworks/*; do codesign -f -s "$ID" --timestamp=none "$f"; done
codesign -f -s "$ID" --timestamp=none --entitlements ent.plist work/ipa/Payload/App.app
(cd work/ipa && zip -qry ../patched.ipa Payload)
codesign --verify --deep --strict work/ipa/Payload/App.app
# or: scripts/ipa-repack.sh sign work/ipa patched.ipa
```

| Error / symptom | Fix |
|---|---|
| `INSTALL_PARSE_FAILED_NO_CERTIFICATES` | unsigned or wrong order → align→apksigner (not jarsigner) → verify |
| `UPDATE_INCOMPATIBLE` signatures | your key ≠ installed key → `adb uninstall <pkg>` first (data loss — warn user) |
| `apktool b` "method too large" | warning, not fatal — continue |
| META-INF stripped → app dies naming unrelated library | **Don't blanket-delete META-INF** — use `upstream/apk-reverse/scripts/repack.py` (keeps `META-INF/services/`, strips only signatures) |
| IPA install "invalid signature" | entitlements ⊄ profile → strip unsupported keys, re-sign |
| IPA crash on launch after resign | nested Frameworks/.appex not re-signed, or entitlement mismatch → inner→outer, profile-matched ents |
| Jailbreak: `Library Validation` crash | dylib signed by different team → re-sign dylib with same identity |
| Signed OK but every request rejected | client derives request-signing key from its **original** cert → see `upstream/relay-kit/mobile-app-reverse` (this is a server-bound case — report honestly) |

## Step H — Verify it actually works (never claim success from "installed")

```bash
# 1 signature     → apksigner verify / codesign --verify --deep --strict
# 2 cold launch   → adb logcat --pid=$(adb shell pidof <pkg>) / idevicesyslog, no FATAL
# 3 feature       → exercise the patched feature, observe new behavior
# 4 regression    → login + main flows + network calls still fire (mitmproxy)
# 5 proof of edit → re-decode output, grep the patch: apktool d signed.apk → grep
```
Any failure → back to the matching step (table below), rebuild, re-verify
**from step 1**. Keep the baseline artifact to diff against.

---

## Master error → fix map (when something breaks, jump here)

| Layer | Signature of failure | First fix to try | Deep ref |
|---|---|---|---|
| Decode | apktool/ipsw refuses the file | tool version, `--force`, framework cache | `references/android-patching.md` §2 |
| Locate | grep empty / patch has no effect | re-run 6-rung ladder; two-strike ⇒ rethink | `references/locate-code.md` |
| Patch | crash immediately | registers / file-offset / same-length rules | `references/android-patching.md` §4, `upstream/anatoly505/binary-patching.md` |
| Build | apktool b resource errors | `--use-aapt2`, platform install | `references/troubleshooting.md` A |
| Sign/install | certificate/parse errors | exact order + key rules | `references/troubleshooting.md` B/D |
| Runtime | FATAL in logcat/syslog | map stack → smali/Mach-O file, revert last edit | `references/troubleshooting.md` C/E |
| Anti-tamper | app detects modification | patch verifier's final boolean; or honest attestation limit (Step I) | `upstream/anatoly505/anti-tampering-patterns.md` |
| Unknown | anything | **load `upstream/apk-reverse/routing.md` symptom index BEFORE next command**; two-strike rule | routing.md |

**Stop conditions (tell the user honestly, don't thrash):**
1. Two failures of the same shape → model wrong, re-analyze (not retry).
2. Server-side gate (Play Integrity / App Attest / license API / request
   signing bound to original cert) → client patch cannot satisfy it —
   state the limit with evidence.
3. Hardware-backed attestation / TEE keys → not cloneable.

## Step I — Deliver (Vietnamese report)

```
✅ REA hoàn tất: <tên app> (<ipa/apk>)
📍 Cấu trúc : <pkg/bundle id>, kiến trúc, nơi chứa code đã sửa (file:line)
🛠️ Chỉnh sửa: <danh sách từng patch>
📂 Output   : <path> (SHA-256: <hash>)
✔️ Verify   : sign OK · launch OK · feature OK · regression OK
▶ Cài đặt   : <adb install / Sideloadly / TrollStore…>
↩️ Rollback : <original path + hash>
⚠️ Chỉ dùng trên app bạn sở hữu/được phép sửa; không phân phối lại.
```

---

## The two full worked walkthroughs

### APK A→Z (copy-paste skeleton)

```bash
sha256sum app.apk > app.orig.sha256                 # A: gate + rollback
aapt dump badging app.apk | head -5                  # B: package/version
apktool d app.apk -o src -f && jadx -d jadx app.apk  # C: two views
# C: baseline
apktool b src -o b.apk && zipalign -P 16 -f 4 b.apk b-al.apk && \
apksigner sign --ks lab.jks --out b-signed.apk b-al.apk && apksigner verify b-signed.apk
# D/E: write STRUCTURE.md + PATCH-PLAN.md (grep strings → jadx → smali)
$EDITOR src/smali/com/app/License.smali              # F: one change (const/4 v0 0x0→0x1)
# G
apktool b src -o p.apk && zipalign -P 16 -f 4 p.apk p-al.apk && \
apksigner sign --ks lab.jks --out p-signed.apk p-al.apk && apksigner verify --print-certs p-signed.apk
# H
adb uninstall com.app && adb install p-signed.apk
adb logcat --pid=$(adb shell pidof com.app) &         # no FATAL
# …open the feature, verify new behavior, test login/other flows…
```

### IPA A→Z (copy-paste skeleton)

```bash
sha256sum app.ipa > app.orig.sha256                  # A
unzip -q app.ipa -d ipa && ipsw macho info ipa/Payload/App.app/App | grep -i crypt   # B (cryptid 0?)
ipsw class-dump ipa/Payload/App.app > class-dump.txt # C
# D/E: STRUCTURE.md + PATCH-PLAN.md (strings grep → class-dump names → call flow)
# F: patch binary at FILE OFFSET, same length (or edit Info.plist via plistlib)
# G (macOS; ID="Apple Development: You (TEAM)"; or ldid/zsign — see ipa-repack.sh)
cd ipa && rm -rf Payload/App.app/_CodeSignature
for f in Payload/App.app/Frameworks/*; do codesign -f -s "$ID" --timestamp=none "$f"; done
codesign -f -s "$ID" --timestamp=none --entitlements ent.plist Payload/App.app
zip -qry ../p.ipa Payload && codesign --verify --deep --strict Payload/App.app
# H: install (ideviceinstaller/Sideloadly/TrollStore) → cold launch → feature → regression
```

That's the whole job: **A→B→C→D→E→F→G→H→I**, loop on failure using the
master map, and load deep modules only when a step says so.
