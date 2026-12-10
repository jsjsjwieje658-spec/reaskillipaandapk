# External reading list — canonical iOS / Mach-O / ARM references

This repository teaches *how* to drive a 14-phase pipeline. The canonical
*background* reading lives elsewhere. This document is the curated list:
everything below is worth bookmarking once and consulting whenever the
generated reports stop making sense.

> Links rot. If a link below 404s, search the title — most of these are
> mirrored widely.

## Mach-O format

- **Mach-O File Format Reference (Apple, archived)** —
  <https://developer.apple.com/library/archive/documentation/DeveloperTools/Conceptual/MachOTopics/0-Introduction/introduction.html>
- **`<mach-o/loader.h>`** (the source-of-truth header) —
  <https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h>
- **Mach-O internals (pewpewthespells PDF)** — single best long-form intro
- [`apple-oss-distributions/cctools`](https://github.com/apple-oss-distributions/cctools) — Apple's `otool`, `nm`, `lipo`, `ld` source

## ARM / AArch64

- **Arm Architecture Reference Manual for A-profile** —
  <https://developer.arm.com/documentation/ddi0487/latest>
- **Arm Procedure Call Standard (AAPCS64)** —
  <https://github.com/ARM-software/abi-aa/releases>
- **Arm A64 Instruction Set Architecture (quick reference)** —
  <https://developer.arm.com/documentation/102374/latest>
- **AArch64 Pointer Authentication (PAC) Whitepaper** — Qualcomm Triage
  paper, "Examining Pointer Authentication on the iPhone XS"
- See also: our `arm-assembly-primer.md`

## XNU kernel

- **Jonathan Levin, *MacOS and \*OS Internals*** — three volumes
  (Userland / Kernel / Security & Insecurity). The reference work.
- **`xnu` source on GitHub** —
  <https://github.com/apple-oss-distributions/xnu>
- [`kpwn/iOSRE`](https://github.com/kpwn/iOSRE) — community wiki on Mach,
  IOKit, AMFI, sandbox

## ObjC and Swift runtimes

- **`objc4` source** —
  <https://github.com/apple-oss-distributions/objc4>
- **Swift runtime** (esp. mangling, metadata) —
  <https://github.com/apple/swift/tree/main/docs>; the canonical doc on
  mangling is
  <https://github.com/apple/swift/blob/main/docs/ABI/Mangling.rst>
- **Mike Ash — Friday Q&A (selected)**: ObjC method dispatch, ARC, blocks
- See also: our `swift-reversing.md`

## Code signing, AMFI, sandbox

- **Apple — Code Signing Guide (archived)** —
  <https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Introduction/Introduction.html>
- **`security` (Apple) source** —
  <https://github.com/apple-oss-distributions/Security>
- [`kpwn/iOSRE` — Bypassing AMFI](https://github.com/kpwn/iOSRE) — historical
  attack chronology (illustrative, not actionable on modern iOS)

## IPC, XPC, Mach IPC

- **Apple — XPC Services Programming Guide** —
  <https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingXPCServices.html>
- **Apple — Distributed Objects (legacy but informative)**
- **Mach IPC primer** in Levin's vol. 1
- See also: our `ipc-mechanisms.md`

## Cryptography on Apple platforms

- **Apple — Cryptographic Services Guide** —
  <https://developer.apple.com/library/archive/documentation/Security/Conceptual/cryptoservices/Introduction/Introduction.html>
- **`CryptoKit` reference** (modern) —
  <https://developer.apple.com/documentation/cryptokit>
- **`CommonCrypto` source** —
  <https://github.com/apple-oss-distributions/CommonCrypto>

## Secure Enclave

- **Apple — Platform Security Guide** —
  <https://support.apple.com/guide/security/welcome/web>
- **`apple-knowledge/_data/sep.yaml`** —
  <https://github.com/hack-different/apple-knowledge/blob/main/_data/sep.yaml>

## Dyld and shared cache

- **`dyld` source** —
  <https://github.com/apple-oss-distributions/dyld>
- **dsc_extractor** (in dyld source tree)
- See also: our `dyld-shared-cache.md`

## OWASP Mobile Application Security

- **OWASP MASVS** — <https://mas.owasp.org/MASVS/>
- **OWASP MASTG** — <https://mas.owasp.org/MASTG/>
- **OWASP MASTG iOS test cases** — <https://github.com/OWASP/mastg/tree/master/tests/ios>
- See also: our `owasp-mastg-crosswalk.md`

## Vulnerability research and bug reports (case studies)

- **Project Zero blog** — <https://googleprojectzero.blogspot.com/> —
  best long-form iOS vulnerability writeups
- **Synacktiv blog** — <https://www.synacktiv.com/publications.html> —
  iOS / mobile pentest case studies
- **Pegasus / FORCEDENTRY analysis (Citizen Lab + Project Zero)** —
  exemplar of layered iOS exploitation research

## Communities and curated lists

- [`alphaSeclab/awesome-reverse-engineering`](https://github.com/alphaSeclab/awesome-reverse-engineering) — broadest awesome-list
- [`michalmalik/osx-re-101`](https://github.com/michalmalik/osx-re-101) — macOS-leaning RE primer (most applies to iOS too)
- [`hack-different/apple-knowledge`](https://github.com/hack-different/apple-knowledge) — community wiki + machine-readable YAML

## Books worth owning

- Jonathan Levin — *MacOS and \*OS Internals* (vols. 1–3)
- Kanagaraj — *iOS Application Security* (slightly dated; still useful)
- Ole Henry Halvorsen and Douglas Clarke — *Mac OS X & iOS Kernel
  Internals* (older, but the IOKit chapter is timeless)
- *iOS App Reverse Engineering* by Snake Wang (the
  [`iosre/iOSAppReverseEngineering`](https://github.com/iosre/iOSAppReverseEngineering)
  book PDF; English / 中文)

## Where in the pipeline

There is no automated phase that consumes this document. It is the
"why" behind the "how" of every other phase. When the LLM is asked
*why* a particular check matters, this is the bibliography it should be
able to point at.
