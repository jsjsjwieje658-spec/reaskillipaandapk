# dyld shared cache — extracting system frameworks

Since iOS 8, Apple no longer ships individual `.dylib` / `.framework` files
for system frameworks. Everything is concatenated into one giant pre-linked
file, the **dyld shared cache** (DSC). When an app calls
`[NSURLSession sharedSession]`, dyld resolves it against the cache, not
against an on-disk `Foundation.framework`.

So if you want to reverse a system framework you have to crack the cache
open first.

## Where the cache lives

| Location                                                                          | When                                  |
|-----------------------------------------------------------------------------------|---------------------------------------|
| `/System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64e`                  | On a live (jailbroken) device         |
| Inside the IPSW: largest `.dmg` → `/System/Library/Cryptexes/OS/System/Library/dyld/` (iOS 16+) or `/System/Library/Caches/com.apple.dyld/` (older) | From an IPSW you downloaded            |

Modern iOS splits the cache into several files
(`dyld_shared_cache_arm64e`, `…_arm64e.01`, `…_arm64e.symbols`, etc.) — keep
them together.

## Sourcing the cache from an IPSW

```bash
# 1. Download the IPSW for the device + version you want to reverse
ipsw download ipsw -d iPhone15,2 -v 17.5.1

# 2. Extract the dyld shared cache directly from the IPSW (no mount needed)
ipsw extract -d iPhone15,2_17.5.1_*.ipsw --dyld

# Output: 17F75__iPhone15,2/dyld_shared_cache_arm64e[, .01, ...]
```

If `ipsw extract --dyld` is unavailable for your version, fall back to
manually mounting the largest DMG and copying:

```bash
unzip iPhone15,2_17.5.1_*.ipsw -d ipsw-contents/
# Linux:
apfs-fuse -o allow_other ipsw-contents/<largest>.dmg /mnt/ios
# macOS:
hdiutil attach ipsw-contents/<largest>.dmg
cp -r /mnt/ios/System/Library/Caches/com.apple.dyld/ ./dsc/
umount /mnt/ios   # or hdiutil detach
```

## Inspecting the cache

```bash
ipsw dsc info dyld_shared_cache_arm64e               # version, arch, image count
ipsw dsc image  dyld_shared_cache_arm64e | head      # list embedded images
ipsw dsc info -V dyld_shared_cache_arm64e            # verbose, with branch info
```

## Extracting a single framework / dylib

```bash
ipsw dsc macho dyld_shared_cache_arm64e -e libafc.dylib            -o ./extracted/
ipsw dsc macho dyld_shared_cache_arm64e -e CoreFoundation          -o ./extracted/
ipsw dsc macho dyld_shared_cache_arm64e -e MobileKeyBag            -o ./extracted/
ipsw dsc macho dyld_shared_cache_arm64e -e PrivateFrameworks/foo.framework/foo
```

The output is a stand-alone Mach-O suitable for dropping into Ghidra / IDA /
Hopper / radare2. (The text segment will be re-based to a clean address.)

## Extracting *everything*

```bash
ipsw dsc split dyld_shared_cache_arm64e -o ./split/
```

This produces a directory tree mirroring the on-device layout (`System/Library/...`,
`usr/lib/...`). It can take a while and consume tens of GB.

## Loading the *whole* cache in Ghidra

Ghidra's macOS / iOS loader can ingest the cache directly. It is **slow**
(hours) and produces a multi-GB project, but every cross-reference between
frameworks is preserved. Recommended only when you genuinely need the global
view; otherwise extract the one image you care about.

## Per-image symbol resolution

Inside the cache, exported symbols are resolved across images at build time —
so when you `strings` an extracted dylib you may see imports referring to
opaque addresses. To resolve them:

```bash
ipsw dsc symaddr dyld_shared_cache_arm64e _CFBundleGetMainBundle
ipsw dsc xrefs   dyld_shared_cache_arm64e -i CoreFoundation _CFBundleGetMainBundle
```

## Common reasons to extract

- A third-party app calls a framework function whose behaviour is not
  documented. Extract the framework, decompile the function.
- The app links against a `PrivateFramework`. Apple won't document it, but
  the cache contains the implementation.
- Reversing iOS itself — `lockdownd`, `installd`, `securityd`, `tccd`, etc.
- Hunting for kernel-userspace boundaries (MIG subsystem definitions, XPC
  service names).

## See also

- `macho-internals.md` — how an extracted image is laid out
- `ipc-mechanisms.md` — many extracted dylibs are IPC clients
- `reversing-tools-guide.md` — Ghidra / IDA / Hopper specifics
