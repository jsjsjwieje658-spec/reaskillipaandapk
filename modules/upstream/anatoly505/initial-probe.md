# Initial probe — the first 5 minutes with a Mach-O

Before you fire up Ghidra, before you write a Frida script, before you grep
for secrets, do this systematic probe. It takes minutes, costs nothing, and
tells you whether the file is even worth the deeper phases.

The pattern is borrowed from GhidraEnjoyr/iOS-Reverse-Engineering and
generalised here.

## The five passes

### 1. Symbols

```bash
ipsw macho info <macho> --symbols          # or:
nm    -arch arm64 <macho>
jtool2 -S <macho>
```

**What to look for:**

- Imports (`U _foo` from `nm`) reveal which **APIs** the binary depends on.
  Strong tells:
  - `_xpc_*` → speaks XPC
  - `_mach_msg`, `_mach_port_*` → raw Mach IPC
  - `_sandbox_init`, `_sandbox_extension_*` → uses the sandbox
  - `_SecKey*`, `_CC_*`, `_AES*` → does crypto
  - `_kqueue`, `_dispatch_*` → event loop / GCD
  - `_lockdown_*`, `_AFC*` → device-services / file conduit
  - `_curl_*`, `_SSL_*` → bundled OpenSSL / curl
- Defined exports (`T _foo`) tell you what **this** binary exposes —
  meaningful for libraries / frameworks, less for apps.
- Mostly missing names → stripped; rely on metadata sections instead.

### 2. Strings

```bash
strings -a <macho> | head -100
strings -a <macho> | grep -E 'http(s)?://|\.com/|\.io/|api\.'
strings -a <macho> | grep -E 'token|password|secret|key|api_key|bearer|jwt' -i
ipsw macho strings <macho>
```

The strings dump is usually the **single most informative** pass. You'll
find:

- URLs / hostnames → backend endpoints
- Plaintext API keys / tokens → instant findings
- Format strings (`%s failed: %d`) → log messages naming the function
- Embedded `Info.plist` (XML) → identifier, entitlements
- Class / selector / method names (ObjC) → architecture hints
- File paths → bundle layout, system directories accessed
- Error messages → behaviour clues even when functions are stripped
- Localisable strings → user-facing features

### 3. Library dependencies

```bash
otool -L <macho>
jtool2 -L <macho>
```

Each entry is a load-time link. Categorise:

| Library / framework prefix              | Implication                                         |
|-----------------------------------------|-----------------------------------------------------|
| `/usr/lib/libSystem.B.dylib`            | libc — irrelevant baseline                          |
| `/System/Library/Frameworks/...`        | Public Apple framework                              |
| `/System/Library/PrivateFrameworks/...` | **Private API usage** — interesting                 |
| `@rpath/...` or `@executable_path/...`  | Bundled framework — extract and analyse separately  |
| `/usr/lib/swift/...`                    | Swift binary                                        |
| Anything else                           | Custom dylib — extract and analyse                  |

Bundled frameworks often hide the most interesting code (HTTP clients,
crypto wrappers, third-party SDKs). Don't forget to recurse into
`Frameworks/*.framework/<binary>` and `PlugIns/*.appex/<binary>`.

### 4. Entitlements

```bash
codesign -d --entitlements - <macho>            # macOS only
ldid    -e <macho>
jtool2  --ent <macho>
ipsw macho info -e <macho>
```

Entitlements grant **capabilities**. The interesting ones:

| Entitlement                                              | Capability                                  |
|----------------------------------------------------------|---------------------------------------------|
| `aps-environment`                                        | Push notifications                          |
| `com.apple.security.application-groups`                  | Shared keychain / file container with sibling apps |
| `com.apple.developer.associated-domains`                 | Universal Links / Web credentials           |
| `com.apple.developer.icloud-services`                    | iCloud APIs                                 |
| `com.apple.developer.networking.HotspotConfiguration`    | Wi-Fi config — privileged                  |
| `com.apple.developer.networking.networkextension`        | NetworkExtension (VPN / content filter) — *very* privileged |
| `com.apple.developer.usernotifications.communication`    | Communication Notifications                 |
| `com.apple.private.*`                                    | Private entitlements — usually Apple-only    |
| `task_for_pid-allow`, `get-task-allow`                   | Debug-related — should not be in production builds |
| `com.apple.developer.kernel.increased-memory-limit`      | Heavy app                                   |

`get-task-allow = true` in a production build = **debuggable in production**
= a finding by itself.

### 5. Make assumptions, then probe

Combine the four passes into a hypothesis. Examples (from the GhidraEnjoyr
`afcd` walkthrough generalised):

> "This binary imports `_xpc_connection_create_mach_service` and the
> string `com.example.myapp.helper` appears verbatim. Hypothesis: it
> exposes an XPC service called `com.example.myapp.helper`. Next step:
> open in Ghidra, find the call site, identify the event handler block."

> "Library list contains `Frameworks/AFNetworking.framework/AFNetworking`.
> Strings include `AFNetworking 2.5.1`. Hypothesis: vulnerable to
> CVE-2015-1949 (cert validation bypass). Next step: phase 9 SDK / CVE
> matrix; phase 6 ATS posture."

> "The `_sandbox_init` import + the embedded sandbox profile name
> `com.apple.afc.root` + the `__RESTRICT` segment suggest a hardened
> launcher. Hypothesis: anti-injection. Next step: phase 10 protection
> scan."

## Bash one-liner

`${IOS_RE_SKILL_ROOT}/scripts/initial-probe.sh <macho> [output-dir]`
runs all five passes and writes a Markdown summary you (or the LLM) can
read in one go.

## See also

- `macho-internals.md` — what the load commands and segments mean
- `ipc-mechanisms.md` — interpreting XPC / MIG / Mach symbols
- `common-vulnerabilities.md` — turning hypotheses into findings
- `reversing-tools-guide.md` — moving from probe into Ghidra / IDA / r2
