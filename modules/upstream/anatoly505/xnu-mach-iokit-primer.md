# XNU / Mach / IOKit primer for app reversers

The standard 14-phase pipeline in this repo focuses on *userland*
applications (`.ipa` / `.app`). Sometimes the target sits closer to the
kernel — a daemon, a Network Extension, a `.systemextension`, an audio
driver, or a private framework that talks to a kext. This document is a
short primer so an app-focused reverser can navigate kernel-adjacent code
without getting lost.

> Primary inspiration: [`kpwn/iOSRE`](https://github.com/kpwn/iOSRE).
> Suggested next reading: Jonathan Levin's *MacOS and \*OS Internals*
> series.

## XNU at a glance

XNU is the iOS / macOS kernel. It is a hybrid:

```text
┌─────────────────────────────────────────────────────────────┐
│                          XNU                                 │
│                                                             │
│  ┌─────────────────┐  ┌────────────────┐  ┌──────────────┐  │
│  │  Mach (OSF/CMU) │  │  BSD (FreeBSD) │  │  IOKit (C++) │  │
│  │  tasks, ports,  │  │  POSIX, syscalls│  │  drivers,   │  │
│  │  IPC, VM        │  │  files, sockets │  │  kexts      │  │
│  └─────────────────┘  └────────────────┘  └──────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

Two fundamentally different abstractions live in the same kernel:

- **Mach** — primitive units of execution (`task`, `thread`),
  inter-process messaging via **ports** (capabilities), virtual memory
  primitives (`vm_allocate`, `mach_make_memory_entry`)
- **BSD** — POSIX syscalls (`open`, `read`, `fork`, `kqueue`),
  filesystems (HFS+/APFS), sockets, signals, processes (PIDs)

A `task` (Mach) is the same thing as a `process` (BSD); they're indexed
differently. Most iOS apps speak BSD by default and only touch Mach when
they call into Apple frameworks (XPC, NotificationCenter…) which
themselves sit on Mach IPC.

### Practical implications for RE

- An app you're reversing might call `mach_msg`, `mach_port_*`,
  `task_for_pid`, `vm_*` directly — these are **Mach** symbols. They
  imply IPC or memory tricks beyond what BSD / Cocoa expose.
- **`task_for_pid_allow`** is a powerful entitlement: holders can grab a
  port to another process and read/write its memory. Apple-only in
  practice; presence of this entitlement is a finding by itself.
- When an app talks to a daemon via XPC, the underlying transport is a
  Mach port (the daemon's bootstrap-registered port). See
  `ipc-mechanisms.md`.

## IOKit and C++ in the kernel

Apple's driver model (IOKit) is C++. Each driver registers classes whose
constructors call `OSMetaClass::OSMetaClass(…)` — a recognisable pattern
in the kernelcache:

```c
// Pseudocode produced by Ghidra
__cxa_pure_virtual …
sub_8003a000(meta, "AppleAudio2DSoundCard", "IOService", 0x130);
//          ↑      ↑                       ↑           ↑
//         self    class name              parent      instance size
```

Recovering driver names from these calls (search for
`OSMetaClass::OSMetaClass` xrefs) is the standard first step for IDA /
Ghidra plugins like
[`cellebrite-srl/ida_kernelcache`](https://github.com/cellebrite-srl/ida_kernelcache)
or [`0x36/ghidra_kernelcache`](https://github.com/0x36/ghidra_kernelcache).

IOKit also exposes **user-clients** to userland apps via
`IOServiceOpen` / `IOConnectCallMethod`. If you see those imports in an
app, a kext is likely the real attack surface. Cross-reference selector
numbers against the kext's `IOConnectMethodDispatch` table.

## Code signing and AMFI

iOS code signing has multiple layers; the userland-visible piece is just
the tip:

1. **`LC_CODE_SIGNATURE`** in the Mach-O — superblob with code-directory
   hashes, requirement DSL, embedded entitlements
2. **AMFI** (`AppleMobileFileIntegrity`) — kernel extension that mediates
   `mmap` / `mprotect` of executable pages and dyld's
   `sniffLoadCommands` / `crashIfInvalidSignature` paths
3. **`amfid`** — userland helper AMFI delegates to for cert-chain
   validation
4. **`launchd`** + entitlements — gates which entitlements your binary is
   actually allowed to claim
5. **AppleMobileFileIntegrity sandbox profile** — additional MAC-policy
   checks

Why an app reverser cares:

- Re-signing for analysis (Phase 13) requires understanding which
  entitlements you can keep without triggering AMFI rejection.
- Apps often sniff for things like `/usr/lib/MobileSubstrate.dylib`
  themselves — but at the kernel, AMFI is what actually prevents
  unsigned `dyld` images from loading on stock iOS.
- Bypassing AMFI is the classic post-jailbreak primitive — historically
  via segment-name tricks, more recently via patches to the kernel
  itself. See `kpwn/iOSRE/wiki/Bypassing-AMFI.md` for the long history.

## Process and bootstrap

```text
launchd (PID 1)
  ├── SpringBoard (UI shell)
  │     └── apps you launch here
  ├── amfid           (signature checks)
  ├── sandboxd        (MAC policy)
  ├── cfprefsd        (user defaults)
  ├── distnoted       (NSDistributedNotificationCenter)
  ├── lockdownd       (USB / pairing)
  └── … many more
```

Every system service registers a **Mach bootstrap port** under a known
name (`com.apple.afc`, `com.apple.lockdown.host`, …). Apps reach them by
asking `launchd` to look the name up. Knowing this:

- Helps interpret strings like `"com.apple.lockdown.host"` in a binary
  (it's an XPC / Mach service the app talks to)
- Explains why imports like `bootstrap_look_up`, `xpc_connection_create_mach_service`
  and `mach_ports_lookup` are common in privileged apps

`hack-different/apple-knowledge` ships YAML data on these services
(`_data/services.yaml`, `_data/sandbox.yaml`) — useful when you need to
identify what an unfamiliar service name does.

## Sandbox

iOS apps run inside per-bundle sandbox profiles enforced by the **TrustedBSD
MACF** layer of XNU. App entitlements (Phase 0 / Phase 3 in our pipeline)
extend or restrict the sandbox.

Useful starting points when you suspect sandbox-relevant behaviour:

- `Info.plist` keys: `NSAppTransportSecurity`, `LSApplicationQueriesSchemes`,
  `UIBackgroundModes`, `NSCameraUsageDescription`, …
- Entitlements keys (`codesign -d --entitlements - <macho>` or
  `jtool2 --ent`):
  - `com.apple.security.application-groups`
  - `com.apple.developer.associated-domains`
  - `com.apple.developer.networking.networkextension`
  - `com.apple.developer.icloud-services`
- `references/ipc-mechanisms.md` — the Mach / XPC layer the sandbox sits
  on top of

## Tools when you cross into kernel territory

| Tool | Purpose |
|------|---------|
| `ipsw extract --kernel` | Pull kernelcache out of an IPSW |
| [`cellebrite-srl/ida_kernelcache`](https://github.com/cellebrite-srl/ida_kernelcache) | IDA loader/analyser for iOS kernelcache |
| [`0x36/ghidra_kernelcache`](https://github.com/0x36/ghidra_kernelcache) | Ghidra equivalent |
| [`Siguza/iometa`](https://github.com/Siguza/iometa) | Recover IOKit C++ class hierarchies |
| Levin's *MacOS and \*OS Internals* (vol. 1–3) | Single best long-form reference |

## Where in the pipeline

This is **not** a default phase. Trigger it when:

- The "app" you're reversing is actually a daemon / Network Extension /
  XPC service.
- You see imports like `IOServiceOpen`, `mach_msg`, `bootstrap_look_up`,
  `task_for_pid` and you need to follow the call into the kernel side.
- You're chasing a vuln (or auditing a defence) that sits in a kext or
  in `amfid`.

When that happens, treat the kernelcache or the system daemon as a new
target binary and re-enter the pipeline at Phase 0 with the appropriate
tools above.

## See also

- `references/macho-internals.md` — `LC_CODE_SIGNATURE`, `__RESTRICT`
- `references/ipc-mechanisms.md` — Mach / XPC at the userland boundary
- `references/dyld-shared-cache.md` — extracting system frameworks for analysis
- [`kpwn/iOSRE`](https://github.com/kpwn/iOSRE) — original wiki this
  primer is distilled from
- [`hack-different/apple-knowledge`](https://github.com/hack-different/apple-knowledge) — services / sandbox / SEP YAML data
