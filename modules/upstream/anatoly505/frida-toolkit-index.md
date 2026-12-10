# Frida toolkit index — community scripts and Frida-server packaging

Our `scripts/frida-toolbox.sh` writes a small bundle of generic hook
scripts (jailbreak bypass, SSL pinning bypass, URLSession / Keychain /
pasteboard / crypto loggers, decrypted-page dumper). For tasks beyond
that bundle, the community has produced a much larger ecosystem of
Frida scripts and supporting tools. This document catalogues the most
useful additions.

## 0xdea/frida-scripts (Marco Ivaldi)

[`0xdea/frida-scripts`](https://github.com/0xdea/frida-scripts) — MIT.

A high-quality, well-commented script library. The iOS ones are what we
recommend reaching for first; many will do for typical engagements
without writing fresh code.

### Top-level

| Script | Purpose |
|--------|---------|
| `raptor_frida_ios_trace.js` | Generic trace using `ApiResolver`. Pattern with a space → ObjC; pattern without → C function in a module. |
| `raptor_frida_ios_enum.js` | `enumAllClasses`, `findClasses`, method enumeration |

### `ios-snippets/`

| Script | Purpose |
|--------|---------|
| `raptor_frida_ios_bypass1.js` | SSL / cert pinning bypass — replace impl on a `CertPinning` method |
| `raptor_frida_ios_bypass2.js` | Jailbreak check bypass — `onLeave` return manipulation |
| `raptor_frida_ios_debug.js` | Single-method debugging template |
| `raptor_frida_ios_stalker.js` | `Stalker`-based trace helper |
| `raptor_frida_ios_call.js` | Call an ObjC method with custom arguments |
| `raptor_frida_ios_lowlevel1.js` | Hook `CCCrypt` in `libSystem.B` and log buffers |
| `raptor_frida_ios_lowlevel2.js` | Hook `open()` and capture backtrace |
| `raptor_frida_ios_autoIntercept.js` | Generate a generic ObjC interceptor from a `-[Class method:]` string; logs arg/ret types and values |
| `raptor_frida_ios_touchid.js` | LocalAuthentication / Touch ID bypass — the user must press *Cancel* in the UI |

### Run pattern

```bash
frida -U -f com.target.app -l ios-snippets/raptor_frida_ios_bypass1.js
frida -U -n MyApp           -l raptor_frida_ios_trace.js
```

> The README pins Frida to a specific version. If the community scripts
> stop working after a Frida update, check the upstream README before
> assuming the script is broken.

## SuiFei/fridare — Frida-server repacking

[`suifei/fridare`](https://github.com/suifei/fridare) — MIT.

Many production apps actively look for `frida-server`: they scan
`/proc/<pid>/cmdline`, `/Library/LaunchDaemons/re.frida.server.plist`,
default port 27042, and the literal string `"frida"` inside loaded
images. `fridare` repackages the official Frida `.deb` so:

- The binary is renamed (no longer `frida-server`)
- The default port is changed
- Most `"frida"` literals in the binary are hex-replaced

That's enough to defeat the simplest detectors. Sophisticated apps
(IOSSecuritySuite, custom pipelines) need additional work.

### Quick start

```bash
git clone https://github.com/suifei/fridare
cd fridare
./fridare.sh setup
./fridare.sh build -v 16.0.19 -p 8899 -y
# produces dist/frida_<random>_<port>.deb
scp dist/*.deb mobile@device:/var/root/
ssh mobile@device 'dpkg -i /var/root/*.deb'
# then on host:
frida -H <device-ip>:8899 -n <renamed-process>
```

### When *not* to use it

- Engagements where the rules of engagement forbid Frida-detection
  bypass (e.g. you're hired to evaluate the detection itself)
- Apps that use Apple's App Attest / DeviceCheck or remote attestation
  — server-side rejection happens regardless of how you hide Frida
  locally

## brida — Burp ↔ Frida bridge

[`federicodotta/Brida`](https://github.com/federicodotta/Brida) — open.

A Burp Suite extension that exposes a Frida session inside Burp. Useful
when:

- Your testing workflow already lives in Burp Repeater / Intruder
- You want to call Frida-injected helpers (e.g. an in-app encrypt /
  sign function) directly from a Burp request

## Composing the layers

The various Frida tools layer cleanly:

```text
  ┌──────────────────────────────────────────────────┐
  │  application code (target)                        │
  │                                                   │
  │  ┌── 0xdea snippet / frida-toolbox bundle ─────┐ │
  │  │  Interceptor.attach / replace / Stalker      │ │
  │  └─────────────────────────────────────────────┘ │
  │                                                   │
  │  ┌── frida-gadget / frida-server ──────────────┐ │
  │  │  (hidden by Fridare repacker)                │ │
  │  └─────────────────────────────────────────────┘ │
  │                                                   │
  │  ┌── transport ─────────────────────────────────┐ │
  │  │  USB (frida-server) or TCP (`-H ip:port`)    │ │
  │  └─────────────────────────────────────────────┘ │
  │                                                   │
  │  ┌── host driver ──────────────────────────────┐ │
  │  │  frida CLI / Brida (Burp) / passionfruit / │ │
  │  │  objection                                   │ │
  │  └─────────────────────────────────────────────┘ │
  └──────────────────────────────────────────────────┘
```

## Where in the pipeline

Phase 11 (dynamic instrumentation), as a layered alternative to our
`frida-toolbox.sh`:

| Need                                      | Reach for                          |
|-------------------------------------------|-------------------------------------|
| Drop-in hooks for the most common tasks  | `scripts/frida-toolbox.sh` (this repo) |
| Vetted templates with logging primitives | `0xdea/frida-scripts`               |
| App actively detects vanilla Frida       | `suifei/fridare` to repack server   |
| Iterate from Burp Repeater                | `federicodotta/Brida`               |
| GUI on top of Frida                       | `chaitin/passionfruit`              |
| One-liner classes / methods / bypasses    | `sensepost/objection`               |

## See also

- `references/dynamic-instrumentation.md` — Frida primer (what to do)
- `references/lldb-cheatsheet.md` — when to leave Frida and go full LLDB
- `references/tooling-index.md` — the broader tool catalogue
- `scripts/frida-toolbox.sh` — local script bundle
