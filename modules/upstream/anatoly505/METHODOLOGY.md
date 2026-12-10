# iOS Reverse Engineering — Methodology

Model-agnostic, **14-phase** workflow (Phase 0 → Phase 13) for extracting and
analyzing iOS IPA files, `.app` bundles, Mach-O binaries, dynamic libraries,
and frameworks. This document is the **source of truth** for any LLM-driven
coding agent (Claude Opus / Code, Cursor, Qwen Coder, MiniMax, OpenAI Codex /
GPT-5, Aider, Cline, generic ChatGPT-style assistants, etc.).

> Originally derived from `incogbyte/iOS-reverse-engineering-claude-skill`
> (Unlicense, public domain). Methodology, references and tooling expanded by
> `anatoly505/ios-reverse-skills` based on the classical book
> `iosre/iOSAppReverseEngineering`, the Ghidra/Frida primer
> `GhidraEnjoyr/iOS-Reverse-Engineering`, the 5-module course
> `ivRodriguezCA/RE-iOS-Apps`, and the obfuscation/swizzling reference
> `LaurieWired/iOS_Reverse_Engineering`. See `NOTICE.md` for full attribution
> and license details.

## Conventions

- All paths in this document use `${IOS_RE_SKILL_ROOT}` to point at the
  `skill/` directory of this repository (the directory that contains
  `scripts/`, `references/`, and this file). Each per-agent adapter under
  `agents/<name>/` rewrites this variable to whatever convention that agent
  uses (for example, Claude Code uses `${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering`).
- All scripts are plain `bash` and have **no agent-specific dependencies**.
  They work standalone from any shell.
- Exports are deterministic Markdown / plaintext / JSON so that any LLM can
  read and reason over them without runtime tool access.

## Prerequisites

Required: `ipsw` (`brew install blacktop/tap/ipsw`), `otool`, `strings`,
`unzip`. Recommended: `plutil`/`plistutil`, `codesign`, `radare2`/`rizin`,
`Ghidra` (with `GHIDRA_INSTALL_DIR` set). Optional: `frida`, `jtool2`,
`swift-demangle`, `lipo`, `nm`, `libimobiledevice`.

macOS gives you most of these via Xcode Command Line Tools. Linux works for
**static analysis of already-extracted artifacts** only.

Verify with:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/check-deps.sh
```

## The 14 Phases

The pipeline grew from the original 10 (Phases 1–10) to 14 by inserting one
zero-th phase ("triage / decryption") and three terminal phases that cover
the dynamic, vulnerability-classification and patching activities most apps
actually need. Phases are ordered by typical execution but can be skipped or
re-ordered when the artifact already satisfies their preconditions.

### Phase 0 — Triage and (if needed) Decryption

Before doing **anything** else, classify the artifact:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/initial-probe.sh <macho-or-app>
bash ${IOS_RE_SKILL_ROOT}/scripts/check-encryption.sh <macho-or-app-or-ipa>
```

`initial-probe.sh` runs the five-pass triage from
`${IOS_RE_SKILL_ROOT}/references/initial-probe.md` (symbols, strings, libs,
entitlements, Mach-O facts) and writes a Markdown summary the LLM can read in
one go. `check-encryption.sh` reads the `cryptid` field of
`LC_ENCRYPTION_INFO[_64]`:

- `cryptid 0` ⇒ static analysis can proceed straight to Phase 2
- `cryptid 1` ⇒ FairPlay-encrypted; you **must** decrypt first

For decryption use:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/decrypt-helper.sh <bundle-id>
```

It supports `bagbak` (modern, recommended), `frida-ios-dump` (legacy), and
`Clutch` (very old iOS). All require a jailbroken device. See
`${IOS_RE_SKILL_ROOT}/references/decryption-workflow.md` for the full guide,
including how to verify the decrypted output and how to extract individual
frameworks from the dyld shared cache (see also
`${IOS_RE_SKILL_ROOT}/references/dyld-shared-cache.md`).

### Phase 1 — Verify and Install Dependencies

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/check-deps.sh
```

The script emits machine-readable lines:

- `INSTALL_REQUIRED:<dep>` — must be installed before continuing
- `INSTALL_OPTIONAL:<dep>` — recommended, not blocking

For each missing required dep, install with:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/install-dep.sh <dep>
```

The installer auto-detects the OS / package manager and falls back to GitHub
releases (installed under `~/.local/share/`, symlinked into `~/.local/bin/`).
On failure, it prints exact manual instructions and exits 2 — surface these to
the user.

### Phase 2 — Extract and Dump Classes

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/extract-ipa.sh [OPTIONS] <file>
```

Accepts `.ipa`, `.app`, raw Mach-O binaries, `.dylib`, `.framework`. For IPA:
unzips, locates `Payload/*.app`, identifies the main Mach-O, runs
`ipsw class-dump`, extracts `Info.plist`, entitlements, frameworks, strings.

Options: `-o <dir>`, `--no-classdump`, `--thin <arch>`, `--swift-demangle`.

See `${IOS_RE_SKILL_ROOT}/references/class-dump-usage.md` for the full ipsw
class-dump reference.

### Phase 3 — Analyze Structure

Read the extracted output to understand the app:

1. **`Info.plist`** — bundle id, min iOS version, URL schemes (`CFBundleURLTypes`),
   ATS settings (`NSAppTransportSecurity`), background modes, privacy strings.
2. **`entitlements.plist`** — keychain groups, app groups, push entitlement,
   associated domains.
3. **`class-dump/`** — find `*ViewController*`, `*API*`, `*Network*`, `*Service*`,
   `*Client*`, `*Manager*`, `*Repository*`. Distinguish app code from framework
   code. Identify architecture (MVC / MVVM / VIPER / Coordinator).
4. **`frameworks/`** — third-party frameworks (Alamofire, AFNetworking,
   Firebase, etc.) and custom frameworks.

### Phase 4 — Trace Call Flows

Follow execution from UI down to the network layer:

- `AppDelegate.application(_:didFinishLaunchingWithOptions:)` or `@main App`
  for HTTP client / DI setup.
- `viewDidLoad()` → IBAction → ViewModel/Presenter → Repository/Service →
  API client → URLSession/Alamofire.
- Find DI: Swinject containers, init parameters, singletons (`shared`,
  `default`, `instance`).
- For mangled Swift symbols, use the strings dump and class-dump headers as
  anchors (protocol conformances and property names usually survive
  optimization).

See `${IOS_RE_SKILL_ROOT}/references/call-flow-analysis.md`.

### Phase 5 — Extract and Document APIs

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/find-api-calls.sh <output>/ \
    --context 3 --dedup --report report.md
```

Targeted flags: `--urlsession`, `--alamofire`, `--graphql`, `--websocket`,
`--auth`, `--urls`, `--swift-concurrency`, `--security`.

Document each endpoint:

```markdown
### `METHOD /path`
- **Source**: `MyApp.APIService` (class-dump header or strings reference)
- **Base URL**: `https://api.example.com/v1`
- **Path params**: `id` (String)
- **Query params**: `page` (Int), `limit` (Int)
- **Headers**: `Authorization: Bearer <token>`
- **Request body**: `{ "email": "string", "password": "string" }`
- **Response**: `Codable struct User`
- **Called from**: `LoginViewController → LoginViewModel → AuthService → APIClient`
```

See `${IOS_RE_SKILL_ROOT}/references/api-extraction-patterns.md`.

### Phase 6 — Security Analysis

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/find-api-calls.sh <output>/ --security --context 3
```

Flag: ATS exceptions (`NSAllowsArbitraryLoads`, `NSExceptionDomains`),
disabled cert pinning, hardcoded secrets, jailbreak detection bypasses, weak
crypto (MD5, ECB, hardcoded IV/key, `CC_MD5`), keychain misuse
(`kSecAttrAccessibleAlways`), debug artifacts, pasteboard/clipboard snooping.

### Phase 7 — Deep Secret & Credential Scan

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/deep-secret-scan.sh <output>/ --report secrets-report.md
```

Targeted scans: `--firebase`, `--aws`, `--gcp`, `--azure`, `--payments`,
`--messaging`, `--analytics`, `--jwt`, `--severity high`.

For every finding, the LLM should:

1. **Classify** — service and credential type
2. **Assess client-safety** — Firebase API keys and Stripe publishable keys are
   intended to be client-visible; secret keys are not
3. **Determine blast radius** — what an attacker could do
4. **Estimate false-positive likelihood** — example values, doc strings, tests
5. **Suggest validation** — safe commands to test if active
6. **Recommend remediation** — rotate, restrict, move server-side, env config

```markdown
### [SEVERITY] Service — Credential Type
- **Value**: `[first 4]...[last 4]` (redacted)
- **Location**: `file:line`
- **Client-safe**: Yes / No
- **Impact**: …
- **False-positive likelihood**: Low / Medium / High
- **Validation**: …
- **Remediation**: …
```

See `${IOS_RE_SKILL_ROOT}/references/cloud-secrets-patterns.md`.

### Phase 8 — Deep Binary Reversing

Before opening the binary in Ghidra/IDA/Hopper, restore stripped
Objective-C symbols (one-time, hours saved):

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/restore-symbols.sh <main-binary>
```

Then run the disassembler driver:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/reversing-analyze.sh <main-binary> -o <output>/reversing
```

Variants: `--quick`, `--secrets`, `--network`, `--crypto`, `--auth`,
`--decompile <symbol>`, `--decompile-pattern <regex>`, `--xrefs <symbol>`,
`--callgraph <symbol>`, `--entropy`, `--tool ghidra`.

When `--tool ghidra` is used, the included Java scripts under
`${IOS_RE_SKILL_ROOT}/scripts/ghidra/` run automatically:

- `DecompileAllFunctions.java` — decompile to pseudo-C (with `--security-only`
  variant)
- `FindSecrets.java` — credential / API key scan against decompiled code
- `ExportAPICalls.java` — networking symbols, callers, URLs
- `ExportCryptoUsage.java` — crypto callers, weak-pattern flagging
- `ExportStringXrefs.java` — strings + xrefs categorized

After the run, the LLM reads:

- `functions-secrets.txt`, `functions-network.txt`, `functions-crypto.txt`,
  `functions-auth.txt`
- `xrefs-security.txt`, `xrefs-network.txt`
- `classes-interesting.txt`, `strings-interesting.txt`

…and uses `--decompile` / `--callgraph` on interesting targets.

Look for hardcoded crypto inputs, auth-bypass conditions, secrets in
`UserDefaults` or logs, cert-pinning bypass surfaces, jailbreak-detection
logic, obfuscated string-decryption routines.

For interactive work, switch to LLDB. See
`${IOS_RE_SKILL_ROOT}/references/lldb-cheatsheet.md` for the full command
reference (incl. `chisel` and `xia0LLDB`). When the target is a single
class or function (not the whole app), consider converting the Mach-O to
a dylib and calling it from a small harness:
`${IOS_RE_SKILL_ROOT}/references/app2dylib-workflow.md`.

If the target binary links a **`PrivateFrameworks`** dylib, look up its
selectors against header mirrors —
`${IOS_RE_SKILL_ROOT}/references/private-framework-headers.md`. If the
target is a daemon / Network Extension / kext-adjacent code, switch to
`${IOS_RE_SKILL_ROOT}/references/xnu-mach-iokit-primer.md`.

See `${IOS_RE_SKILL_ROOT}/references/reversing-tools-guide.md` for the
core tools, `${IOS_RE_SKILL_ROOT}/references/restore-symbol-workflow.md`
for the symbol-restoration step, and
`${IOS_RE_SKILL_ROOT}/references/tooling-index.md` for additional tools
beyond the core set.

### Phase 9 — SDK & Framework Fingerprinting

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/detect-sdks.sh <output>/ --check-cves --report sdks-report.md
```

Detects SDKs by framework names, `otool -L`, class prefixes (`FIR*`, `STP*`),
SDK-specific strings, symbols. Categories: Networking, Analytics,
Advertising, Auth, Payments, Push, Maps, Social, Database, Cloud Storage,
UI/UX, Security, Messaging, Crash Reporting, A/B Testing, Deep Linking,
AR/ML.

LLM assesses: attack surface, outdated versions vs CVE database, client-safe
vs server-only keys, data flow / privacy compliance, unused SDKs.

See `${IOS_RE_SKILL_ROOT}/references/sdk-fingerprinting.md`.

### Phase 10 — Protection & Anti-Tampering Detection

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/detect-protections.sh <output>/ --report protections-report.md
# or, with direct binary access:
bash ${IOS_RE_SKILL_ROOT}/scripts/detect-protections.sh <output>/ \
    --binary <macho> --report protections-report.md
```

Targeted: `--obfuscation`, `--debugger`, `--injection`, `--integrity`,
`--jailbreak`, `--encryption`.

Outputs a **0–20 protection score**:

| Score | Level                |
| ----- | -------------------- |
| 15-20 | Heavily protected    |
| 10-14 | Well protected       |
|  5-9  | Moderately protected |
|  1-4  | Lightly protected    |
|   0   | Unprotected          |

LLM evaluates layering vs single-point-of-failure, bypass difficulty,
detection-vs-response (crash? phone home? graceful degrade?), obfuscation
coverage, presence of server-side attestation (App Attest / DeviceCheck).

See `${IOS_RE_SKILL_ROOT}/references/anti-tampering-patterns.md` and the
broader catalogue in `${IOS_RE_SKILL_ROOT}/references/obfuscation-patterns.md`.

### Phase 11 — Dynamic Instrumentation

Static analysis stops where runtime decisions begin. For every assumption
that needs runtime confirmation — actual HTTP requests, real keychain
contents, decrypted strings, reached-or-not branches — generate Frida
hooks and run them on a device or simulator.

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/frida-toolbox.sh <output>/frida-scripts
```

The script writes a drop-in bundle: `jailbreak-bypass.js`,
`ssl-pinning-bypass.js`, `log-objc-calls.js`, `dump-classes.js`,
`hook-crypto.js`, `hook-keychain.js`, `hook-urlsession.js`,
`hook-pasteboard.js`, `dump-decrypted-pages.js`. Run them with:

```bash
frida -U -f <bundle-id> -l <output>/frida-scripts/<script>.js --no-pause
```

For tasks that go beyond the toolbox (custom function tracing, native
breakpoints, complex argument inspection), use Frida's `frida-trace`,
`Stalker`, `ObjC.choose`, `Interceptor.attach`, or fall back to
`lldb` + `debugserver`. For vetted community Frida scripts (incl.
`0xdea/frida-scripts`) and for repacking `frida-server` to evade
detection (Fridare), see
`${IOS_RE_SKILL_ROOT}/references/frida-toolkit-index.md`. For LLDB usage
(incl. `chisel` and `xia0LLDB`) see
`${IOS_RE_SKILL_ROOT}/references/lldb-cheatsheet.md`. See
`${IOS_RE_SKILL_ROOT}/references/dynamic-instrumentation.md` for the
overall primer.

The LLM's job in this phase is to:

1. Read the static findings from Phases 5–10.
2. For each assumption that affects severity, propose a hook script.
3. Interpret captured logs (URLs, keys, plaintexts, control-flow taken).
4. Update the report with confirmed-vs-suspected status per finding.

### Phase 12 — Vulnerability-Class Audit

Translate raw findings into the classical iOS vulnerability classes so that
findings are communicated in industry-standard language:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/audit-vulnerabilities.sh <output>/Payload/<App>.app
```

Coverage:

- **URL-scheme injection** (XSS / open-redirect / command injection inside
  `application:openURL:options:` handlers)
- **WebView misuse** — deprecated `UIWebView`, `loadHTMLString:` with
  attacker-controlled input, `allowFileAccessFromFileURLs`, missing CSP,
  JS bridge over-exposure
- **Hard-coded secrets / certificates / credentials** in the bundle
  (Firebase admin SDK keys, Stripe `sk_live_*`, AWS `AKIA*`, GCP `AIza*`,
  pinned cert private keys, SQLCipher passphrase, embedded JWTs)
- **Transport security** — ATS bypass, missing pinning, outdated networking
  SDKs (e.g. AFNetworking 2.5.x cert-validation bypass)
- **Insecure local storage** — plaintext SQLite, plaintext `NSUserDefaults`,
  Keychain with `kSecAttrAccessibleAlways`
- **Sensitive logging** — credentials / PII in `NSLog`/`os_log`
- **Pasteboard snooping / leaking**
- **Client-side feature gating** — `isProVersion` returned from
  client-only code; subscription checks bypassable by patching
- **Jailbreak detection bypass surfaces** — single-point checks vs
  layered detection, lying APIs (`fileExistsAtPath:`, `canOpenURL:`,
  `fork()`, `stat()`)
- **Insecure deep-link / Universal Link handling** — token hijacking,
  account-takeover via attacker-controlled link

Each finding follows the standard report template in
`${IOS_RE_SKILL_ROOT}/references/common-vulnerabilities.md` (severity,
component, evidence, exploit prerequisites, recommended remediation), and
should cite the relevant **OWASP MASTG** test ID(s) — see
`${IOS_RE_SKILL_ROOT}/references/owasp-mastg-crosswalk.md` for the
mapping between phases, MASVS categories and `MSTG-…` IDs.

The LLM should also produce a short textual **risk narrative** —
"How a remote attacker could turn finding A + finding B + finding C into a
realistic attack chain" — because individual findings are often more
dangerous when chained.

### Phase 13 — Binary Patching (optional, **only when authorised**)

Static patching of a Mach-O is the persistent, no-Frida-needed equivalent
of the Phase 11 hooks. Use it for:

- Removing client-side feature gates / license checks (e.g. forcing
  `isProVersion` to return `true`)
- Neutralising jailbreak / debugger / integrity checks
- Stubbing out telemetry that pollutes dynamic analysis traces
- Inserting `FridaGadget.dylib` so Frida works on non-jailbroken devices

`${IOS_RE_SKILL_ROOT}/references/binary-patching.md` documents the AArch64
and armv7 patch idioms, the unzip → thin → patch → re-sign loop and the
re-signing options (`ldid`, `codesign`, Sideloadly, Cydia Impactor,
TrollStore). Helper references:

- `${IOS_RE_SKILL_ROOT}/references/macho-internals.md` — load commands,
  segments, `LC_ENCRYPTION_INFO`, code signature
- `${IOS_RE_SKILL_ROOT}/references/arm-assembly-primer.md` — instruction
  patterns, function prologue/epilogue, condition codes, common patch
  hexes
- `${IOS_RE_SKILL_ROOT}/references/swift-reversing.md` — Swift name
  mangling, dispatch differences (the demangler script
  `${IOS_RE_SKILL_ROOT}/scripts/ghidra/SwiftDemangler.java` makes the
  rest of the workflow readable)

> ⚠ **Patching must only be performed against software you own or have
> explicit written permission to modify.** Bypassing copy protection or
> tampering with App Store apps for distribution is illegal in most
> jurisdictions.

## Final Deliverable

At the end of a full run, the agent produces:

 1. Triage summary + decryption status (Phase 0)
 2. Extracted app contents under `<output>/` (Phase 2)
 3. Architecture summary — classes, design pattern, frameworks (Phase 3)
 4. Call flow map — UI → network for key features and auth (Phase 4)
 5. API documentation — all endpoints in the canonical format (Phase 5)
 6. Security findings — ATS, pinning, secrets, crypto, keychain (Phase 6)
 7. Cloud credential report (Phase 7)
 8. Deep binary analysis (Phase 8)
 9. SDK inventory with CVE matches (Phase 9)
10. Protection assessment with score (Phase 10)
11. Dynamic-instrumentation log + confirmed/refuted findings (Phase 11)
12. Vulnerability-class audit + attack-chain narrative (Phase 12)
13. Patch set + patched binary, when authorised (Phase 13)

`--report report.md` is supported on `find-api-calls.sh`,
`deep-secret-scan.sh`, `detect-sdks.sh`, and `detect-protections.sh` for
auto-generated structured Markdown reports. The Phase 0 / 11 / 12 helpers
emit Markdown summaries by default.

## References

Foundational:

- `${IOS_RE_SKILL_ROOT}/references/setup-guide.md`
- `${IOS_RE_SKILL_ROOT}/references/initial-probe.md`
- `${IOS_RE_SKILL_ROOT}/references/macho-internals.md`
- `${IOS_RE_SKILL_ROOT}/references/arm-assembly-primer.md`
- `${IOS_RE_SKILL_ROOT}/references/ios-app-lifecycle.md`
- `${IOS_RE_SKILL_ROOT}/references/swift-reversing.md`
- `${IOS_RE_SKILL_ROOT}/references/ipc-mechanisms.md`
- `${IOS_RE_SKILL_ROOT}/references/dyld-shared-cache.md`
- `${IOS_RE_SKILL_ROOT}/references/xnu-mach-iokit-primer.md`
- `${IOS_RE_SKILL_ROOT}/references/private-framework-headers.md`
- `${IOS_RE_SKILL_ROOT}/references/external-reading.md`

Per-phase deep-dives:

- `${IOS_RE_SKILL_ROOT}/references/decryption-workflow.md` (Phase 0)
- `${IOS_RE_SKILL_ROOT}/references/class-dump-usage.md` (Phase 2)
- `${IOS_RE_SKILL_ROOT}/references/call-flow-analysis.md` (Phase 4)
- `${IOS_RE_SKILL_ROOT}/references/api-extraction-patterns.md` (Phase 5)
- `${IOS_RE_SKILL_ROOT}/references/cloud-secrets-patterns.md` (Phase 7)
- `${IOS_RE_SKILL_ROOT}/references/reversing-tools-guide.md` (Phase 8)
- `${IOS_RE_SKILL_ROOT}/references/restore-symbol-workflow.md` (Phase 8)
- `${IOS_RE_SKILL_ROOT}/references/lldb-cheatsheet.md` (Phase 8 / 11)
- `${IOS_RE_SKILL_ROOT}/references/app2dylib-workflow.md` (Phase 8 / 11)
- `${IOS_RE_SKILL_ROOT}/references/sdk-fingerprinting.md` (Phase 9)
- `${IOS_RE_SKILL_ROOT}/references/anti-tampering-patterns.md` (Phase 10)
- `${IOS_RE_SKILL_ROOT}/references/obfuscation-patterns.md` (Phase 10)
- `${IOS_RE_SKILL_ROOT}/references/dynamic-instrumentation.md` (Phase 11)
- `${IOS_RE_SKILL_ROOT}/references/frida-toolkit-index.md` (Phase 11)
- `${IOS_RE_SKILL_ROOT}/references/common-vulnerabilities.md` (Phase 12)
- `${IOS_RE_SKILL_ROOT}/references/owasp-mastg-crosswalk.md` (Phase 12, reporting)
- `${IOS_RE_SKILL_ROOT}/references/binary-patching.md` (Phase 13)

Tooling:

- `${IOS_RE_SKILL_ROOT}/references/tooling-index.md` — additional tools
  beyond the core toolchain
