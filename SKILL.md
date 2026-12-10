---
name: rea
description: Unified Reverse Engineering & Authorized Modification skill for Android APK/XAPK/APKS and iOS IPA/.app/Mach-O. Use when the user wants to decompile an APK or IPA, understand app structure and architecture, locate the code implementing a specific feature (function/class/branch), plan and apply direct edits (smali, plist, resources, binary hex patches), rebuild and re-sign the package, and verify the modified app still runs. Covers the full loop: extract → understand → locate → patch → rebuild → sign → verify → troubleshoot. Only for apps the user owns or has explicit permission to modify.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash
---

# REA — Reverse Engineer Anything (Unified APK + IPA)

One skill that merges five upstream reverse-engineering skills into a single
end-to-end pipeline whose goal is not just *analysis* but **safe, verified
modification** of Android and iOS apps:

| Upstream | What was absorbed |
|---|---|
| `ptn1411/skill` | Authorization tiers & evidence policy, binary identification, binary patching methodology (branch inversion, NOP, forced return), Android APK pentest workflow |
| `smartworldarafath/REA_Skill` | "Reverse Engineer Anything" scope: decompile → recover structure → rebuild compilable understanding; anti-evasion awareness |
| `morluto/rea` | Evidence-driven investigation loop (ask → inspect → show evidence → build), multi-format coverage, MCP/CLI analysis mindset |
| `anatoly505/ios-reverse-skills` | 14-phase iOS methodology: triage/decryption, class-dump, call-flow tracing, dynamic instrumentation, binary patching (Phase 13) |
| `incogbyte/iOS-reverse-engineering-claude-skill` | IPA extraction, API/secret/security extraction, SDK fingerprinting, protection detection, vulnerability audit |

**Language rule:** instructions in English (agent-facing); the final summary
presented to the user must be in Vietnamese (or the user's language).

> 🧭 **Start here: [`FLOW.md`](FLOW.md)** — the A→Z operating manual: every
> step as *do → expected output → error→fix*, the master failure map, stop
> conditions, and two copy-paste walkthroughs (APK & IPA). Use this SKILL.md
> for depth; use FLOW.md to actually run the job.

---

## 0. Authorization Gate (MANDATORY — before any work)

Refuse to analyze or modify artifacts unless the user confirms **one** of:

1. They own the app / built it themselves;
2. It is an explicitly authorized lab target (e.g. OWASP UnCrackable, their own
   fork, a CTF asset, an employer engagement in writing);
3. Pure educational analysis of a copy that will **not** be redistributed.

Rules that always apply:

- Record the original file's SHA-256 before touching it; keep the original
  byte-identical as rollback.
- Never upload the target or private keys (.p12, .jks passwords, provisioning
  profiles) to any online service.
- Bypassing DRM/attestation of third-party commercial apps for redistribution
  is out of scope — say so and stop.
- Report every finding with evidence (file:line, offset, command output).
  No claim without evidence (morluto/rea "Evidence" rule).

If authorization is unclear, ask the user with `ask_user` before proceeding.

---

## 1. Toolchain

### Android (APK/XAPK/APKS)

| Tool | Purpose | Install |
|---|---|---|
| `apktool` | Decode resources + DEX → smali; rebuild | `apt install apktool` / apktool.org |
| `jadx` / `jadx-gui` | DEX → readable Java/Kotlin (read here, patch in smali) | `apt install jadx` |
| `apktool` + `aapt2` | Resource recompile | bundled / `--use-aapt2` flag |
| `zipalign` | 4-byte / 16KB-page alignment | Android SDK build-tools |
| `apksigner` | v1/v2/v3 signing + verify | Android SDK build-tools |
| `keytool` | Create your own keystore | any JDK |
| `adb` | Install / logcat / device control | Android platform-tools |
| `bundletool` | `.apks` (App Bundle) install | GitHub releases |
| `frida` + `frida-server` | Runtime hooking, pinning bypass, return-value forcing | `pip install frida-tools` |
| `objection` | Mobile exploration on top of Frida | `pip install objection` |
| `mitmproxy` | HTTPS traffic interception | `mitmproxy.org` |
| `Ghidra` / `radare2` | Native `.so` reversing | ghidra-sre.org / `apt install radare2` |

### iOS (IPA/.app/Mach-O)

| Tool | Purpose | Install |
|---|---|---|
| `ipsw` (blacktop) | class-dump, Mach-O info, entitlements, dyld cache — works on Linux+macOS | `brew install blacktop/tap/ipsw` |
| `unzip`/`zip` | IPA is a zip with `Payload/` | system |
| `otool`, `nm`, `lipo`, `plutil`, `codesign` | Mach-O inspection & signing | Xcode CLT (macOS only) |
| `ldid` | Fake-sign for jailbreak/sideload without Apple cert | `brew install ldid` |
| `plistlib` (python3) | plist read/edit cross-platform | stdlib |
| `radare2`/`rizin` + `Ghidra` | Disassembly / decompilation | as above |
| `restore-symbol` | Rebuild stripped ObjC symtab (huge time saver) | tobefuturer/restore-symbol |
| `frida` + `frida-ios-dump` / `bagbak` | Runtime hooks + FairPlay decryption (jailbroken device) | GitHub |
| `ipadecrypt` | FairPlay decrypt iOS 16-26, no Frida needed | londek/ipadecrypt |
| `zsign` | Cross-platform IPA re-sign (Linux/Windows) | GitHub |
| `ideviceinstaller` | Install IPA to device | `libimobiledevice` |

Run the dependency check first:

```bash
bash scripts/check-deps.sh            # prints INSTALL_REQUIRED:<dep> lines
bash scripts/check-deps.sh --install  # attempts install of missing required deps
```

---

## 2. The Pipeline (12 phases)

Phases are ordered by typical execution. Skip a phase only if its
precondition is already satisfied (e.g. a decrypted, already-extracted app
skips Phase 1–2).

### Phase 1 — Triage & classify the artifact

```bash
# Android
file target.apk                      # ZIP? then Android package
unzip -l target.apk | head           # classes*.dex, lib/, resources.arsc, META-INF/
aapt dump badging target.apk         # package, versionCode, sdk, permissions

# iOS
file target.ipa                      # ZIP with Payload/*.app
unzip -l target.ipa | grep '\.app/'
# Mach-O encryption check (cryptid 1 = FairPlay encrypted → must decrypt first)
ipsw macho info Payload/App.app/App 2>/dev/null | grep -i crypt
# or: check-encryption equivalent — read LC_ENCRYPTION_INFO cryptid
```

Decisions:
- `XAPK`/`APKS` → unpack: XAPK is a zip containing `base.apk` + splits +
  `manifest.json`; APKS must go through `bundletool install-apks`.
- IPA `cryptid 1` → **decrypt first** (Phase 1b) or static analysis of the
  main binary is impossible.
- Fat Mach-O → `lipo -thin arm64` (or `ipsw macho thin`) before analysis.

**Phase 1b — Decryption (iOS only, jailbroken device or ipadecrypt):**
recommended order: `ipadecrypt` (iOS 16-26, no Frida) → `bagbak` →
`frida-ios-dump` (legacy) → `Clutch` (ancient). Verify output: `cryptid 0`
after decryption. See `references/ios-patching.md`.

Record in the work log: original SHA-256, tool versions, artifact type.

### Phase 2 — Extract / decompile

```bash
# ---- Android: two parallel views ----
apktool d target.apk -o work/apk-src -f        # editable: smali + XML resources
jadx -d work/jadx target.apk                   # readable Java for understanding

# ---- iOS ----
mkdir -p work/ipa && unzip -q target.ipa -d work/ipa
APP=work/ipa/Payload/*.app
ipsw class-dump "$APP" > work/class-dump.txt   # ObjC/Swift class headers
python3 -c "import plistlib,sys;print(plistlib.load(open(sys.argv[1],'rb')))" \
  "$APP/Info.plist" > work/Info.plist.txt
ipsw macho info "$APP/App" > work/macho-info.txt   # load commands, flags
strings -a "$APP/App" | sort -u > work/strings.txt
```

Always do a **baseline round-trip** before editing (proves your rebuild
pipeline works even with zero edits):

```bash
apktool b work/apk-src -o work/baseline.apk && \
zipalign -P 16 -f 4 work/baseline.apk work/baseline-aligned.apk && \
apksigner sign --ks lab.jks --out work/baseline-signed.apk work/baseline-aligned.apk && \
apksigner verify --verbose work/baseline-signed.apk
```

If the baseline already fails, fix the pipeline *before* making edits —
otherwise you can never attribute crashes to your patch.

### Phase 3 — Understand the structure

Produce `STRUCTURE.md` answering:

**Android**
- `AndroidManifest.xml` (decoded): package, launcher activity, permissions,
  exported components, deep-link `intent-filters`, `networkSecurityConfig`,
  `debuggable`, backup flags.
- DEX layout: `smali_classes2/` = multidex; obfuscated `a.smali` = likely
  ProGuard/R8 — map package roots first (grep for your package name).
- Architecture: MVVM/MVP/MVC? Look for `*ViewModel`, `*Repository`,
  `*ApiClient`, `*Manager`.
- Native: `lib/*/` — which `.so` hold the real logic (JNI `native` methods)?
- Resources: `res/values/strings.xml` — user-visible text is the cheapest
  anchor for locating features.

**iOS**
- `Info.plist`: bundle id, min iOS, `CFBundleURLTypes` (schemes),
  `NSAppTransportSecurity`, background modes, usage descriptions.
- `entitlements.plist`: keychain groups, app groups, push, associated domains.
- class-dump output: find `*ViewController*`, `*API*`, `*Network*`,
  `*Service*`, `*Client*`, `*Manager*`, `*Repository*`.
- Frameworks: separate app code from Alamofire/Firebase/etc.
- Architecture pattern: MVC / MVVM / VIPER / Coordinator — this tells you
  where network calls and feature gates live.

### Phase 4 — Locate the code of the feature the user wants to change

This is the core "AI knows where things are" phase. Strategy ladder:

1. **Anchor on user-visible strings.** The feature's UI text → resource ID →
   who references it.
   ```bash
   # Android
   grep -rn "Upgrade to Pro" work/apk-src/res/values*/strings.xml
   # find the reference: resource id 0x7f0f00ab → grep smali for that const
   grep -rn "0x7f0f00ab" work/apk-src/smali*/ | head
   # iOS
   grep -rn "Upgrade to Pro" work/ipa/Payload/App.app/ | head
   ```
2. **Anchor on names.** From class-dump/jadx output grep the semantic names:
   `License`, `Premium`, `Subscription`, `verify`, `check`, `integrity`,
   `isPro`, `Signature`, `root`, `jailbreak`.
3. **Trace the call flow** (entry → feature):
   - iOS: `AppDelegate`/`@main App` → `viewDidLoad` → IBAction →
     ViewModel → Repository → API client → URLSession/Alamofire.
   - Android: launcher `Activity` → `onCreate` → click listener →
     ViewModel/Presenter → Repository → Retrofit/OkHttp.
   - Record every hop with `file:line` (evidence rule).
4. **Disassemble the native layer** when logic lives in `.so` / Mach-O:
   restore stripped ObjC symbols first (`restore-symbol`), then
   `radare2 -A` / Ghidra headless; search for the string xrefs.
5. **Confirm at runtime** with Frida when static evidence is ambiguous:
   ```bash
   # Android — log every call of the suspected gate
   frida -U -f com.example.app -l hook.js   # Java.use('com.x.License').check.implementation
   # iOS — hook the ObjC method
   frida -U -f com.example.app -l hook.js   # ObjC.classes['License'].check.implementation
   ```

Output: `PATCH-PLAN.md` — a table: *feature → file → function/method →
line/offset → current logic → intended change → risk*.

### Phase 5 — Choose the modification type

| User wants | Android lever | iOS lever |
|---|---|---|
| Change a text/label | `res/values/strings.xml` | `Info.plist` / `*.lproj/*.strings` / storyboard |
| Toggle a boolean feature gate | smali: force return | hex: `MOV W0,#1; RET` |
| Skip an error/anti-tamper branch | invert `if-eqz`→`if-nez`, or NOP jump | invert `B.EQ`→`B`, NOP the branch |
| Change a URL/API base | `strings.xml`, smali `const-string`, `network_security_config` | `Info.plist` ATS, `const` in binary, `strings` |
| Enable debug flags | manifest `android:debuggable`, remove `debuggable=false` | `get-task-allow` entitlement |
| Disable root/jailbreak/emulator check | force detector methods to return `false` | force `stat/fopen` hooks or detector → `false` |
| Remove a license screen | skip `startActivity`/`finish()` branch | skip `pushViewController` branch |
| Inject a runtime tool | add `FridaGadget.dylib` + re-sign | add `frida-server` / gadget + re-sign |

Patch idioms (full catalog in `references/`):

**Smali — force boolean true (returns `Z`):**
```smali
.method public static isPro()Z
    .registers 2
    const/4 v0, 0x1     # was: const/4 v0, 0x0
    return v0
.end method
```
**Smali — invert branch:** `if-eqz v0, :fail` → `if-nez v0, :fail`
**Never** change `.registers` count — wrong register count = instant crash.

**ARM64 Mach-O:**
```
force true : 20 00 80 52   (MOV W0, #0) → 20 00 80 52 is MOV W0,#0; true = 20 00 80 52? No:
MOV W0, #0  = 00 00 80 52
MOV W0, #1  = 20 00 80 52
RET         = C0 03 5F D6
NOP         = 1F 20 03 D5
B (uncond)  = xx xx 00 14
B.EQ/B.NE   = xx xx 00 54  (invert condition bits [4:0])
```
Always patch at **file offset**, not virtual address (convert RVA → file
offset via Mach-O `__TEXT,__text` fileoff, or `lief`/radare2 `iS`).

### Phase 6 — Apply the edits

- Edit the *decoded* form (smali, XML, plist, strings) — never hand-edit
  inside the binary container.
- Keep a patch journal: every file changed, before/after snippet.
- One logical change per rebuild cycle when debugging (so a crash points at
  exactly one edit).

### Phase 7 — Rebuild & sign (Android)

```bash
apktool b work/apk-src -o work/patched-unsigned.apk        # add --use-aapt2 if resource errors
zipalign -P 16 -f -v 4 work/patched-unsigned.apk work/patched-aligned.apk
# one-time: keytool -genkeypair -keystore lab.jks -alias lab -keyalg RSA -keysize 2048 -validity 10000
apksigner sign --ks lab.jks --ks-key-alias lab --out work/patched-signed.apk work/patched-aligned.apk
apksigner verify --verbose --print-certs work/patched-signed.apk   # MUST pass v1+v2(+v3)
adb uninstall com.example.app        # original signature ≠ yours → must uninstall
adb install work/patched-signed.apk
```

Order is non-negotiable: **build → zipalign → sign → verify**. Any byte
changed after `apksigner sign` invalidates the signature. `zipalign` after
signing is equally fatal.

### Phase 8 — Rebuild & re-sign (iOS)

```bash
cd work/ipa
rm -rf Payload/App.app/_CodeSignature
# 1) entitlements: extract what the app expects, strip what your profile lacks
ldid -e Payload/App.app/App > ent.plist            # or codesign -d --entitlements :- (macOS)
# 2) nested code FIRST (frameworks, then .appex extensions), outer app LAST
for f in Payload/App.app/Frameworks/*; do codesign -f -s "Apple Development: You (TEAM)" --timestamp=none "$f"; done
codesign -f -s "Apple Development: You (TEAM)" --timestamp=none --entitlements ent.plist Payload/App.app
# 3) repack (zip, Payload must be at archive root)
zip -qry work/patched.ipa Payload
# 4) verify
codesign --verify --deep --strict Payload/App.app && echo SIGN-OK
```

No Apple cert? Alternatives: `ldid -Sentitlements.plist` (jailbreak devices),
`zsign -p key.p12 -m profile.mobileprovision` (cross-platform), or sideload
tools (Sideloadly / AltStore / TrollStore). Free Apple ID ⇒ app expires in
**7 days**; entitlements not in your profile (push, iCloud, >3 app groups)
must be **stripped** or install/launch fails.

### Phase 9 — Verify the modified app actually works

Never claim success from "it installed". Run this checklist:

1. `apksigner verify` / `codesign --verify` — signature intact.
2. Cold launch, no crash (watch `adb logcat` / `idevicesyslog` /
   Xcode console for the first 10 s).
3. Navigate to the exact feature that was changed — observe the new behavior.
4. Regression pass: login, main flows, network calls still work
   (mitmproxy confirms requests still fire).
5. Confirm untouched features still behave (a smali edit can break a
   neighboring method via register reuse).

If any step fails → Phase 10.

### Phase 10 — Troubleshooting loop (most important for "app must still run")

| Symptom | Likely cause | Fix |
|---|---|---|
| APK: install `PARSE_FAILED_NO_CERTIFICATES` | unsigned / signed after align wrong order | rebuild → zipalign → apksigner → verify |
| APK: `UPDATE_INCOMPATIBLE` signatures | your key ≠ installed app's key | `adb uninstall` first (or test on separate device) |
| APK: installs, instant crash | wrong `.registers` in edited smali; bad smali syntax | revert last edit; re-check registers & syntax |
| APK: crash only when feature opens | your patch touched wrong method / missing `move-result` | re-locate via Phase 4; patch the *final boolean* instead of whole routine |
| APK: app detects modification | signature/DEX-CRC check | patch verifier to always-pass, or hook `PackageManager.getPackageInfo` (LSPosed/Frida) |
| APK: `apktool b` resource errors | framework mismatch / aapt1 vs aapt2 | `apktool empty-framework-dir --force`, retry `--use-aapt2` |
| IPA: install fails "invalid signature" | entitlements not in provisioning profile | strip unsupported entitlements from `ent.plist`, re-sign |
| IPA: crash on launch after resign | nested Frameworks/.appex not re-signed, or entitlement mismatch | sign inner-first-outer-last; match profile entitlements exactly |
| IPA: `Library Validation` crash (jailbreak) | injected dylib signed by different team | sign dylib with same identity as app |
| Both: feature unchanged after rebuild | edited the wrong copy (jadx output ≠ what's built) | edits go in **apktool smali** / IPA binary, not jadx listing |
| Both: works in debug, not release | build-type-only branch | grep `BuildConfig.DEBUG` / `#if DEBUG` equivalents |

Loop: reproduce → read crash log → identify phase of failure (decode,
patch, build, sign, install, runtime) → fix that layer only → rebuild →
re-verify from step 1. Keep `baseline` artifact to diff against.

### Phase 11 — Anti-tamper & attestation: set honest expectations

- **Self-signature checks / DEX CRC**: statically patchable (force the
  verifier's final boolean to pass).
- **Cert pinning**: static (edit `network_security_config.xml` /
  `NSAllowsArbitraryLoads`) or dynamic (Frida `ssl-pinning-bypass`).
- **Root/jailbreak/emulator/anti-Frida detectors**: patchable one-by-one;
  expect *layered* checks — fix them iteratively using Phase 4 ladder.
- **Play Integrity / App Attest / DeviceCheck**: verdicts are issued by
  Google/Apple servers bound to the *original* signing identity — a repacked
  app **cannot** obtain a valid verdict for the original identity. If the
  app's *server* requires it, static patching cannot fully bypass it; the
  honest outcomes are (a) feature is server-gated and out of scope, or
  (b) dynamic relay/hook on a lab device for research only. Say this
  explicitly to the user instead of promising a bypass.

### Phase 12 — Deliverables (final report)

Produce, in the user's language (Vietnamese by default):

1. `STRUCTURE.md` — what the app is: components, architecture, where each
   feature lives (with `file:line` evidence).
2. `PATCH-PLAN.md` — planned changes with risk assessment.
3. Patch journal — every edit, before/after.
4. The modified artifact + its SHA-256 + how to install it.
5. Verification results (checklist Phase 9, with command output).
6. Rollback instructions (original file + hash).

Report template:

```
✅ REA hoàn tất: phân tích + chỉnh sửa <tên app> (<ipa/apk>)

📍 Cấu trúc chính : <package/bundle id>, <kiến trúc>, <nơi chứa code cần sửa>
🛠️ Các chỉnh sửa : <danh sách file + thay đổi>
📂 File đầu ra    : <đường dẫn> (SHA-256: <hash>)
✔️ Kiểm tra       : sign OK · launch OK · feature OK · regression OK

▶ Hướng dẫn cài đặt: <adb install / sideload / TrollStore…>
↩️ Rollback: file gốc tại <path> (SHA-256: <hash>)
⚠️ Chỉ dùng trên app bạn sở hữu hoặc được phép sửa; không phân phối lại.
```

---

## 3. Anti-patterns

| Don't | Do |
|---|---|
| Edit jadx's Java output and expect it to rebuild | Read in jadx, patch in **smali** / binary |
| Change `.registers` while patching smali | Keep register count identical |
| Sign, then zipalign (or edit after signing) | build → **zipalign → sign → verify** |
| Patch at virtual address in the binary | Convert to **file offset** first |
| Claim "done" after `adb install` | Run the full Phase 9 checklist |
| Patch 10 things in one cycle | One logical change per rebuild when debugging |
| Skip the baseline round-trip | Prove the pipeline with zero edits first |
| Promise to bypass Play Integrity/App Attest server-side | Explain the attestation binding honestly |
| Modify without confirming authorization | Run Phase 0 gate first |

---

## 4. Module system (progressive disclosure)

Deep content lives in `modules/` — **7 upstream sources, 59 vendored files**
(~860 KB), not rewritten from scratch. SKILL.md is the router; read
`modules/README.md`'s phase→module table and load **only** the module the
current phase needs.

### 4a. First-party references (written for this skill)

| File | Read when |
|---|---|
| `references/android-patching.md` | Phase 2–7 Android: apktool/smali deep guide, split APKs, manifest edits |
| `references/ios-patching.md` | Phase 1–8 iOS: FairPlay decryption, Mach-O internals, resign deep guide |
| `references/locate-code.md` | Phase 4: string/class/call-flow/Frida ladder for both platforms |
| `references/troubleshooting.md` | Phase 10: full error catalog with fixes |
| `references/tooling-index.md` | Installing/choosing any tool in Section 1 |

### 4b. Vendored deep modules (`modules/upstream/…` — see `modules/README.md` for the routing table, `modules/NOTICE.md` for licenses)

**12 sources / ~500 files / ~5.8 MB, pulled as real files (tarball-extracted), not links.**

| Dir | Source | Load for |
|---|---|---|
| `anatoly505/` (50f, Unlicense) | 14-phase iOS methodology + scripts | binary-patching, ARM primer, call-flow, anti-tamper, decryption, Frida, MASG…; shell scripts (decrypt-helper, frida-toolbox, restore-symbols) + Ghidra Java |
| `incogbyte/` (25f, Unlicense) | iOS RE Claude skill | cloud-secrets (389 lines), setup, class-dump, API patterns; scripts: extract-ipa, find-api-calls, deep-secret-scan, detect-sdks/protections |
| `apk-reverse/` (128f, MIT) | zzusec surgical APK skill | **full `scripts/` for direct editing**: repack.py, patch_smali.py, smtool.py, dexpatch/, so_constpatch.py + routing.md symptom index (gates G1–G4, rules R1–R4) |
| `reverse-skill/` (127f, MIT) | zhaoxuya520 collection | mobile-reverse (ios-reverse-guide, frida-objection-deep), radare2/ghidra/ida skills, field-journal real cases, master routing |
| `apk-reverse-phone/` (92f, MIT) | xiaotianya14 phone skill | decode/build_sign/manifest_summary scripts, patch-patterns.md |
| `mobile-reverse-skill/` (20f, MIT) | alvinhayy Mobile-ReverseSkill | **commands/patch-apk.md, pull-apps.md, merge-apks.md, frida-run.md**, reverse-engineer + mobile-vuln-hunt skills |
| `ipsw-skill/` (13f, MIT) | blacktop official ipsw skill | macho.md (analysis **& signing & patching**), class-dump, dyld, kernel, entitlements |
| `ptn1411/` (14f) | Authorized Artifact Auditor | MASTER_POLICY (Phase 0), Android pentest patterns/scripts, **binary-patcher + apply_patch.py** |
| `morluto/` (3f, MIT) | REA MCP | supported-targets, CLI evidence workflow, MCP contracts |
| `rea-skill/` (6f, MIT) | REA_Skill core | mobile-app-recovery, orchestrator, anti-evasion, full-code-recovery, authorization |
| `r00tedbrain/` (6f, MIT) | Expert RE skill | static-analysis, dynamic-debugging, android-re, ios-re |
| `relay-kit/` (13f) | b0ydeptraj Relay-kit | mobile-app-reverse (APK/IPA → pinning bypass → API map → Python replication) |

Operating rules when using modules: routing-before-running, one module per
need, re-verify every claim as evidence, rewrite upstream path placeholders
to this skill's layout.

Scripts: `scripts/check-deps.sh`, `scripts/apk-rebuild.sh`,
`scripts/ipa-repack.sh`, `scripts/make-keystore.sh`.
