# Mach-O Internals — quick reference

Mach-O (Mach object) is the executable / dynamic-library format used by every
Apple platform (iOS, macOS, tvOS, watchOS). Understanding its layout is a
prerequisite for every other phase.

## File header

Magic numbers (first 4 bytes):

| Magic        | Meaning                                |
|--------------|----------------------------------------|
| `0xfeedface` | 32-bit Mach-O                          |
| `0xfeedfacf` | 64-bit Mach-O (most iOS apps today)    |
| `0xcafebabe` | FAT (multi-arch) — big-endian header   |
| `0xbebafeca` | FAT — little-endian header             |
| `0xcafebabf` | FAT64                                  |

Inspect with:

```bash
otool -h <macho>          # header
otool -f <macho>          # FAT header (per-arch)
ipsw macho info <macho>   # one-stop: header + load commands + sections
file  <macho>
```

## Load commands (the spine)

Every Mach-O is a header followed by a list of load commands that tell `dyld`
how to map and link the file. The load commands you care about most:

| Load command           | Why it matters                                              |
|------------------------|-------------------------------------------------------------|
| `LC_SEGMENT_64`        | Defines a memory segment (`__TEXT`, `__DATA`, `__LINKEDIT`) |
| `LC_LOAD_DYLIB`        | Linked dynamic library / framework dependency              |
| `LC_LOAD_WEAK_DYLIB`   | Weak / optional dependency                                  |
| `LC_RPATH`             | Runtime search path for `@rpath/`-relative loads            |
| `LC_ENCRYPTION_INFO_64`| FairPlay DRM info (`cryptid != 0` ⇒ encrypted)              |
| `LC_CODE_SIGNATURE`    | Embedded code signature blob                                |
| `LC_UUID`              | Unique build ID                                              |
| `LC_BUILD_VERSION`     | Min OS version + SDK version                                |
| `LC_MAIN`              | Entrypoint (offset into `__TEXT`)                           |

```bash
otool -l <macho>                    # all load commands
otool -L <macho>                    # just dependencies
ipsw macho info <macho>             # cleaner combined output
jtool2 -l <macho>                   # alternative
```

## Segments and sections

Standard segments and the sections you'll meet:

### `__TEXT` (read-only, executable)
- `__text` — actual machine code
- `__stubs`, `__auth_stubs` — PLT-style call stubs into other binaries
- `__cstring` — C string literals
- `__objc_methname`, `__objc_methtype`, `__objc_classname` — ObjC metadata strings
- `__objc_classlist`, `__objc_protolist`, `__objc_catlist` — ObjC class/protocol/category pointers
- `__swift5_types`, `__swift5_proto`, `__swift5_protos`, `__swift5_capture`, `__swift5_typeref`, `__swift5_reflstr`, `__swift5_assocty`, `__swift5_fieldmd`, `__swift5_builtin`, `__swift5_acfuncs` — **Swift metadata** (presence ⇒ Swift binary)
- `__info_plist` — sometimes embedded `Info.plist`
- `__entitlements` — sometimes embedded entitlements (CLI binaries)
- `__unwind_info` — exception unwind tables

### `__DATA` and `__DATA_CONST` (read-write data)
- `__objc_classrefs`, `__objc_selrefs`, `__objc_superrefs` — ObjC class / selector / super references (great xref targets)
- `__objc_const`, `__objc_data`, `__objc_ivar` — ObjC class structures
- `__got`, `__auth_got` — Global Offset Table (resolved external symbols)
- `__la_symbol_ptr`, `__nl_symbol_ptr` — lazy / non-lazy symbol pointers
- `__cfstring` — `CFString` literal table
- `__const` — constant data (often MIG subsystem tables — see below)

### `__LINKEDIT`
- Symbol table, dyld bind/rebase info, code signature blob, function starts

### `__RESTRICT` / `__restrict`
- Apple anti-tampering: presence prevents `DYLD_INSERT_LIBRARIES`-style injection on macOS. Pure indicator on iOS.

## Quick triage commands

| Goal                                | Command                                              |
|-------------------------------------|------------------------------------------------------|
| Architecture                        | `lipo -info <macho>` / `file <macho>`                |
| Thin a FAT                          | `lipo -thin arm64 <macho> -output thin.macho`        |
| Symbols (defined + undefined)       | `nm -arch arm64 <macho>` / `jtool2 -S <macho>`       |
| Strings                             | `strings -a <macho>` (or `ipsw macho strings`)       |
| Linked libs                         | `otool -L <macho>`                                   |
| Entitlements                        | `ldid -e <macho>` / `jtool2 --ent <macho>` / `ipsw macho info -e <macho>` |
| Encrypted (FairPlay)                | `otool -l <macho> \| grep -A4 LC_ENCRYPTION_INFO`   (look for `cryptid 1`) |
| MIG subsystems (Mach IPC)           | `jtool2 -d __DATA.__const <macho> \| grep MIG`       |
| Swift?                              | `otool -l <macho> \| grep __swift5_`                 |
| ObjC?                               | `otool -l <macho> \| grep __objc_classlist`          |
| Min OS / SDK                        | `otool -l <macho> \| grep -A3 LC_BUILD_VERSION`      |

## FairPlay encryption (FairPlay DRM)

Apps downloaded from the App Store are wrapped with FairPlay. Until you decrypt
them, the `__TEXT` segment will be unintelligible to a disassembler. See
`decryption-workflow.md` for `bagbak` / `frida-ios-dump` / `bfinject` /
`Clutch`.

## Code signature

Every binary that runs on iOS is signed. Inspect with:

```bash
codesign -dvvv --entitlements - <macho>      # macOS only
ldid -e <macho>                              # cross-platform
jtool2 --sig <macho>                         # detailed
ipsw macho info -s <macho>
```

The signature contains: code directory, entitlements blob, requirements,
embedded provisioning profile (for ad-hoc / dev builds).

## See also

- `dyld-shared-cache.md` — system frameworks live here, not on disk as
  individual `.dylib`s
- `swift-reversing.md` — Swift-specific Mach-O sections and demangling
- `ipc-mechanisms.md` — MIG / XPC / Mach IPC patterns
