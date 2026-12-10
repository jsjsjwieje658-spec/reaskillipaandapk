# REA Module System — progressive disclosure index

SKILL.md is the **router**; this directory holds the **deep modules**. Do not
load everything at entering — read only the module(s) the current phase needs
(this keeps context small, the pattern used by `zzusec/apk-reverse` routing
and `morluto/rea` evidence docs).

```
modules/
├── README.md                 ← this file (module map / when to load what)
├── NOTICE.md                 ← attribution + licenses of vendored modules
└── upstream/                 ← verbatim skills pulled from 12 sources
    ├── anatoly505/           (50 files, Unlicense) ← iOS 14-phase + scripts (decrypt, frida, ghidra)
    ├── apk-reverse/          (128 files, MIT)      ← FULL surgical APK skill: references + 100+ edit scripts
    ├── apk-reverse-phone/    (92 files, MIT)       ← phone-based APK RE: decode/build_sign/patch scripts
    ├── incogbyte/            (25 files, Unlicense) ← iOS skill + scripts (extract-ipa, find-api-calls, ghidra)
    ├── ipsw-skill/           (13 files, MIT)       ← official Apple RE skill (macho: signing & patching)
    ├── mobile-reverse-skill/ (20 files, MIT)       ← reverse-engineer + commands: patch-apk, pull-apps, frida-run
    ├── morluto/              (3 files,  MIT)       ← REA MCP targets/CLI/contracts
    ├── ptn1411/              (14 files, attribution) ← policy + Android patterns + binary-patcher (apply_patch.py)
    ├── r00tedbrain/          (6 files,  MIT)       ← static/dynamic/android/ios RE refs
    ├── rea-skill/            (6 files,  MIT)       ← REA core skills (mobile recovery…)
    ├── relay-kit/            (13 files, attribution) ← mobile-app-reverse (APK/IPA → API replication)
    └── reverse-skill/        (127 files, MIT)      ← mobile-reverse (ios guide), radare2/ghidra/ida, field-journal cases
```

## Module → Phase routing table

Load the listed file(s) when entering the phase. `→` means "read before
acting".

| REA phase | Load module | Why / what's inside |
|---|---|---|
| **0** Authorization | `upstream/ptn1411/MASTER_POLICY.md` · `upstream/rea-skill/rea-owner-authorization.SKILL.md` · `rea-personal-use-authorization.SKILL.md` | 3-tier authorization rules; persistent first-party owner authorization so legitimate personal/lab work is never falsely refused |
| **1** Triage | `upstream/ptn1411/binary-identifier.SKILL.md` · `upstream/anatoly505/initial-probe.md` · `upstream/anatoly505/decryption-workflow.md` | Identify PE/ELF/Mach-O/APK/DEX vs fat-binary pitfalls; 5-pass probe (symbols/strings/libs/entitlements/Mach-O facts); FairPlay decrypt runbook (ipadecrypt/bagbak/frida-ios-dump/Clutch) + dyld shared cache extraction |
| **2** Extract | `upstream/anatoly505/class-dump-usage.md` · `upstream/incogbyte/setup-guide.md` · `upstream/r00tedbrain/android-re.md` §jadx/apktool | Full `ipsw class-dump` reference; deps setup; apktool/jadx decode mechanics incl. multidex & frameworks |
| **3** Structure | `upstream/anatoly505/macho-internals.md` · `ios-app-lifecycle.md` · `upstream/r00tedbrain/android-re.md` §ADB/obfuscation | Load commands, `LC_ENCRYPTION_INFO`, code signature layout; app lifecycle; ProGuard/R8 mapping, manifest/component anatomy |
| **4** Locate code | `upstream/anatoly505/call-flow-analysis.md` · `api-extraction-patterns.md` · `upstream/r00tedbrain/static-analysis.md` · `upstream/apk-reverse/SKILL.md` + `routing.md` | UI→network call-chain recipes both platforms; URLSession/Alamofire/Retrofit/OkHttp/GraphQL/WS patterns; Ghidra/r2 workflow; **symptom index + override rules R1–R4 + gates G1–G4** (read routing.md BEFORE running commands) |
| **5–6** Patch design & apply | `upstream/anatoly505/binary-patching.md` · `arm-assembly-primer.md` · `upstream/ptn1411/binary-protection-bypass.SKILL.md` · `upstream/apk-reverse/SKILL.md` §surgical dex patching | Unzip→thin→patch→re-sign loop; AArch64/armv7 patch idioms & common hexes; NOP/JE-JNE/forced-return strategy; method-body replacement via smali/dexlib2 (`patch_smali.py` patterns) |
| **7** Rebuild APK | `references/android-patching.md` (this skill) · `upstream/apk-reverse/SKILL.md` §repack · `upstream/r00tedbrain/android-re.md` §repackage | build→zipalign(-P 16)→apksigner→verify; ad/SDK removal & debloat safely; split-APK & XAPK handling |
| **8** Rebuild IPA | `references/ios-patching.md` (this skill) · `upstream/anatoly505/binary-patching.md` §re-sign · `upstream/anatoly505/restore-symbol-workflow.md` · `swift-reversing.md` | Entitlements⊆profile rule; nested inner→outer signing; ldid/zsign/codesign paths; rebuild stripped ObjC symtab; Swift mangling/dispatch |
| **9** Verify | `references/troubleshooting.md` (this skill) · `upstream/apk-reverse/routing.md` §symptom index | Error catalog + "a matching row is a STOP signal — load before another command" |
| **10** Troubleshoot | `references/troubleshooting.md` · `upstream/apk-reverse/routing.md` · `upstream/r00tedbrain/dynamic-debugging.md` | Layer attribution (decode/patch/build/sign/install/runtime); two-strike rule; GDB/LLDB crash triage |
| **11** Anti-tamper | `upstream/anatoly505/anti-tampering-patterns.md` · `obfuscation-patterns.md` · `upstream/rea-skill/rea-anti-evasion.SKILL.md` · `upstream/ptn1411/anti-debugging-techniques.SKILL.md` | Protection catalogue + 0–20 scoring; obfuscation families; counter-anti-REA deobfuscation playbooks; anti-debug techniques & bypass surfaces |
| **12** Report / audit | `upstream/anatoly505/common-vulnerabilities.md` · `owasp-mastg-crosswalk.md` · `cloud-secrets-patterns.md` (incogbyte, 389 lines) · `upstream/incogbyte/api-extraction-patterns.md` | Standard finding template; MASVS/MSTG IDs per phase; cloud-credential FP-minimized scanner patterns; endpoint documentation format |
| **Dynamic (any phase)** | `upstream/anatoly505/dynamic-instrumentation.md` · `frida-toolkit-index.md` · `lldb-cheatsheet.md` · `app2dylib-workflow.md` · `upstream/r00tedbrain/dynamic-debugging.md` | Drop-in Frida scripts (pinning/jailbreak/crypto/keychain/urlsession); community scripts + frida-server repack; chisel/xia0LLDB tables; single-class harness via app2dylib |
| **Deep RE (native)** | `upstream/r00tedbrain/SKILL.md` + `static-analysis.md` + `ios-re.md` · `upstream/anatoly505/reversing-tools-guide.md` · `xnu-mach-iokit-primer.md` · `private-framework-headers.md` · `dyld-shared-cache.md` · `ipc-mechanisms.md` | Ghidra/IDA/r2/Binary Ninja methodology; iOS keychain/Frida ObjC-Swift hooks; kernel-adjacent & PrivateFramework selectors; IPC (XPC/Mach ports) |
| **Orchestration / source recovery** | `upstream/rea-skill/rea-mobile-app-recovery.SKILL.md` · `rea-universal-orchestrator.SKILL.md` · `rea-full-code-recovery.SKILL.md` | APK/AAB/DEX/JNI/Flutter/RN/Unity + IPA/Mach-O/Swift reconstruction, 5-pillar MASVS scanner; artifact auto-router for 500+ prompts; zero-skeleton full-source recovery law |
| **MCP layer (optional)** | `upstream/morluto/supported-targets.md` · `cli.md` · `mcp-contracts.md` | What REA MCP can analyze (formats/providers), CLI evidence workflow, tool-result contracts — install via `npx rea-agents setup` if the user wants MCP-backed deep analysis |

### Wave-2 modules (12-source expansion)

| Need | Load module | What's inside |
|---|---|---|
| **Direct APK edit tooling** | `upstream/apk-reverse/scripts/` (128-file skill) | `repack.py` (rebuild, strip only signatures, keep META-INF/services, 4-byte align resources.arsc STORED, sign, verify, split-APK sets), `patch_smali.py` (method-body replacement), `smtool.py` (baksmali/smali wrapper), `dexpatch/` (dexlib2 surgical rewriter), `so_constpatch.py` (native .so const patch), `preflight.py`, `install_test.py`, `grab_crash.py`, dozens of Frida hooks |
| **APK edit command recipes** | `upstream/mobile-reverse-skill/commands/patch-apk.md` · `merge-apks.md` · `pull-apps.md` · `re-static.md` | One-shot recipes: decompile→smali→apktool b→apksigner / apk-mitm depin; pull base+splits or FairPlay IPA via ipatool from a USB device |
| **Phone-side APK workflow** | `upstream/apk-reverse-phone/SKILL.md` + `scripts/` | toolcheck/install_tools/decode/manifest_summary/find_api_calls/**build_sign** scripts, `upstream/apk-reverse-phone/references/patch-patterns.md` (smali/manifest/layout patches) |
| **Binary byte-patch helper** | `upstream/ptn1411/binary-patcher/` | Laragon strategy (JE/JNE inversion, NOP, forced EAX/RAX=1) + `upstream/ptn1411/binary-patcher/scripts/apply_patch.py` (verify original hex → write patch, same-length rule) |
| **Apple/ipsw depth** | `upstream/ipsw-skill/` (blacktop official) | `macho.md` (analysis **& signing & patching**), `class-dump.md`, dyld shared cache, kernel, entitlements/sandbox queries, crash symbolication |
| **iOS guide (non-English sources OK)** | `upstream/reverse-skill/mobile-reverse/` | `upstream/reverse-skill/mobile-reverse/references/ios-reverse-guide.md`, `frida-objection-deep.md`, `anti-detection-bypass.md` + master `SKILL.md`/`routing.md` |
| **Real case studies** | `upstream/reverse-skill/field-journal/` | Field notes: `seed-009_ios-jailbreak-detect-bypass`, `seed-008_apk-okhttp-ssl-pin-bypass`, `apk-flutter-banner-ad-removal`, `android-arm64-self-extract-source-recovery`… |
| **Native RE depth** | `upstream/reverse-skill/radare2/` · `ghidra-reverse/` · `ida-reverse/` · `binary-ninja-reverse/` | Per-disassembler skills feeding Phase 4/8 |
| **API replication from APK/IPA** | `upstream/relay-kit/mobile-app-reverse/SKILL.md` | Decompile both platforms → bypass pinning → map endpoints → reverse signing params → replicate client in Python |
| **iOS firmware/dyld depth** | `upstream/anatoly505/scripts/` (14 shell + ghidra Java) | `decrypt-helper.sh`, `check-encryption.sh`, `initial-probe.sh`, `frida-toolbox.sh`, `restore-symbols.sh`, `reversing-analyze.sh`, Ghidra: `DecompileAllFunctions/FindSecrets/ExportAPICalls…` |
| **iOS extraction scripts** | `upstream/incogbyte/scripts/` (9 shell) | `extract-ipa.sh`, `find-api-calls.sh`, `deep-secret-scan.sh`, `detect-sdks.sh`, `detect-protections.sh`, `audit-vulnerabilities.sh`, `reversing-analyze.sh` + `ghidra/` |

## Rules for the agent

1. **Routing before running** — consult this table (and apk-reverse's
   `routing.md` symptom index) before issuing the next command when anything
   fails; two failures of the same shape ⇒ the model is wrong, not the
   parameters (two-strike rule).
2. **One module per need** — do not dump multiple 400-line modules "just in
   case"; read the one the phase names.
3. **Evidence** — every claim from a module must be re-verified against the
   actual target (file:line / offset / command output), per morluto/rea.
4. **Vendored ≠ gospel** — upstream docs describe *their* paths
   (`${IOS_RE_SKILL_ROOT}`, `${CLAUDE_PLUGIN_ROOT}`); rewrite those to this
   skill's layout (`references/`, `scripts/`) when executing.
5. **Licenses** — see `NOTICE.md` before redistributing any module outside
   this personal skill.
