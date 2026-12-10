# Tooling index — beyond ipsw / Ghidra / Frida

The core 14-phase pipeline runs on a deliberately small toolchain
(`ipsw`, `otool`/`jtool2`, `radare2`/`rizin`, `Ghidra`, `Frida`,
`libimobiledevice`). This document catalogues additional tools that are
worth reaching for in specific situations.

Tools are grouped by activity, with a one-line description, license, and a
link. Skim the **"reach for it when …"** column to decide whether it earns
its place in your particular engagement.

> Not every tool below is sanctioned for every engagement. Tools that
> bypass DRM, system TLS validation, or process isolation must only be
> used on devices and apps you own or are explicitly authorised to test.

## Static analysis & disassembly

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`limneos/classdump-dyld`](https://github.com/limneos/classdump-dyld) | class-dump from binaries **inside the dyld shared cache** without full extraction | BSD | You only need ObjC headers from a system framework, not the whole DSC |
| [`devaukz/macho-kit`](https://github.com/devaukz/macho-kit) | C library for parsing Mach-O — backbone for custom tools | MIT | Building one-off Mach-O analysers in C/Swift |
| [`davidmurray/ios-reversed-headers`](https://github.com/davidmurray/ios-reversed-headers) | Hand-RE'd Objective-C headers for **private frameworks** (SpringBoard, MobileGestalt, CoreTelephony, …) | GPL-3.0 | You see private-framework symbols and want signatures (see `private-framework-headers.md`) |
| [`tobefuturer/restore-symbol`](https://github.com/tobefuturer/restore-symbol) | Rebuild stripped ObjC symtab from runtime metadata | unstated | Stripped binary + you want `b -[Class method]` in LLDB (see `restore-symbol-workflow.md`) |
| [`tobefuturer/app2dylib`](https://github.com/tobefuturer/app2dylib) | Convert decrypted PIE app Mach-O into a `.dylib` for `dlopen` | unstated | Want to call individual classes from a test harness (see `app2dylib-workflow.md`) |
| [`cxnder/bn-dyldsharedcache`](https://github.com/cxnder/bn-dyldsharedcache) | Binary Ninja plugin for dyld shared cache | open | You prefer Binary Ninja over Ghidra |
| [`jonpalmisc/ObjectiveNinja`](https://github.com/jonpalmisc/ObjectiveNinja) | Binary Ninja plugin: ObjC class/method recovery | open | Same; turns mangled selectors into typed methods |
| [`cellebrite-srl/ida_kernelcache`](https://github.com/cellebrite-srl/ida_kernelcache) | IDA loader/analyser for iOS kernelcache | open | Kernel / driver-level RE |

## Dynamic analysis & runtime introspection

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`facebook/chisel`](https://github.com/facebook/chisel) | LLDB command pack for iOS/macOS (UI introspection, breakpoint helpers) | BSD | You're already in `lldb` and want fewer typed commands (see `lldb-cheatsheet.md`) |
| [`4ch12dy/xia0LLDB`](https://github.com/4ch12dy/xia0LLDB) | Larger LLDB pack: ObjC inspection, register dump, `dumpdecrypted`, anti-anti-debug | unstated | Same, with a heavier RE focus |
| [`flipboard/FLEX`](https://github.com/flipboard/FLEX) | In-app runtime introspection (Objection-style) — view hierarchy, network, NSUserDefaults, FS | BSD | You can rebuild the app or embed FLEX as a debug-only dependency |
| [`chaitin/passionfruit`](https://github.com/chaitin/passionfruit) | Frida-based iOS app assessment with web UI | MIT | You want a GUI on top of Frida for less typing |
| [`sensepost/objection`](https://github.com/sensepost/objection) | Frida-on-rails: classes, methods, JB bypass, SSL bypass with one command | GPL-3.0 | Quick triage before writing custom Frida scripts |
| [`google/ios-webkit-debug-proxy`](https://github.com/google/ios-webkit-debug-proxy) | Bridge Safari Web Inspector to remote tools | BSD | Auditing a hybrid / WKWebView-heavy app |
| [`ios-control/ios-deploy`](https://github.com/ios-control/ios-deploy) | CLI install/launch/debug without Xcode UI | GPL-3.0 | Headless CI for app deployment |
| [`MobSF/Mobile-Security-Framework-MobSF`](https://github.com/MobSF/Mobile-Security-Framework-MobSF) | Automated static + dynamic mobile assessment (iOS support partial) | GPL-3.0 | Quick-and-dirty first-pass scan; pair with manual review |

## Network interception

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`mitmproxy`](https://mitmproxy.org/) | Scriptable HTTPS interception proxy | MIT | The default — works everywhere |
| [`proxymanapp/proxyman`](https://proxymanapp.com/) | macOS-first GUI HTTPS debugger | proprietary | You prefer GUI; nice multi-tab UI for live debugging |
| [`PortSwigger Burp Suite`](https://portswigger.net/burp) | Full intercept + scanner | proprietary | Your team already uses Burp |
| [`bettercap`](https://www.bettercap.org/) | MitM framework (ARP / DHCP / DNS) | GPL-3.0 | You're on the same network and want to intercept without an explicit proxy |
| [`nabla-c0d3/ssl-kill-switch2`](https://github.com/nabla-c0d3/ssl-kill-switch2) | Tweak that disables system TLS validation on jailbroken iOS | MIT | Apps with `NSURLSession`-only pinning that Frida can't catch from boot |

## Frida-adjacent

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`0xdea/frida-scripts`](https://github.com/0xdea/frida-scripts) | High-quality Frida script library (trace, enum, JB/pinning bypass, low-level hooks, Touch ID) | MIT | You want vetted templates for common tasks (see `frida-toolkit-index.md`) |
| [`suifei/fridare`](https://github.com/suifei/fridare) | Repacks Frida server with random name/port to evade common Frida detection | MIT | Target detects vanilla `frida-server` |
| [`ax/brida`](https://github.com/federicodotta/Brida) | Burp ↔ Frida bridge | n/a | Combining Burp scripting with Frida hooks |

## FairPlay decryption

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`londek/ipadecrypt`](https://github.com/londek/ipadecrypt) | End-to-end FairPlay decrypter: downloads from App Store, decrypts via mremap_encrypted thread hijack, packs IPA. No Frida. | MIT | **iOS 16–26**, or when you need to decrypt by bundle-id without pre-installing the app (see `ipadecrypt-integration.md`) |
| [`ChiChou/bagbak`](https://github.com/ChiChou/bagbak) | Frida-based decrypter; supports app extensions | MIT | iOS 14–17 with working Frida; preferred when you already have Frida on device |
| [`AloneMonkey/frida-ios-dump`](https://github.com/AloneMonkey/frida-ios-dump) | Decrypt App Store apps via Frida memory dump + SCP | open | Legacy fallback for iOS 11–15 |
| [`34306/TrollDecryptJB`](https://github.com/34306/TrollDecryptJB) | `task_for_pid` + `mach_vm_read` from a suspended spawn; same technique as ipadecrypt's helper | open | You want a simpler on-device-only tool without the App Store download pipeline |
| [`JohnCoates/flexdecrypt`](https://github.com/JohnCoates/flexdecrypt) | Pre-iOS-16 decrypter (stopped working on modern AMFI) | open | Historical reference; do not use on iOS 16+ |
| [`majd/ipatool`](https://github.com/majd/ipatool) | Download IPAs from the App Store (Apple Configurator impersonation) — no decryption | MIT | You only need to download the encrypted IPA (e.g. for metadata analysis) |

## Keychain & local storage helpers

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`ptoomey3/keychain-dumper`](https://github.com/ptoomey3/keychain-dumper) | Dump iOS keychain on jailbroken device | MIT | Verify what an app actually persists |

## Theming / hooking infrastructure

| Tool | One-liner | License | Reach for it when … |
|------|-----------|---------|----------------------|
| [`theos/theos`](https://github.com/theos/theos) | Cross-platform tweak / dylib build system | GPL-3.0 | Building actual `.dylib` tweaks (Phase 13) |
| [`akemin-dayo/AppSync`](https://github.com/akemin-dayo/AppSync) | Bypass installd code-signature check + `appinst` CLI | open | Installing modified/re-signed IPAs on jailbroken device (Phase 13, ipadecrypt) |
| [`asLody/whale`](https://github.com/asLody/whale) | Cross-platform inline-hook framework | Apache 2.0 | You need hooks without Frida's overhead |

## In-app network debug libraries (worth grepping for)

If you find any of these symbols in the binary, the developer left a debug
network panel inside the production build — scoop it up first.

- `pmusolino/Wormholy`
- `kasketis/netfox`
- `yagiz/Bagel`
- `square/PonyDebugger`

## Source-level obfuscators (background reading)

Knowing what the obfuscation tooling looks like helps you recognise its
output:

- [`rockbruno/swiftshield`](https://github.com/rockbruno/swiftshield) —
  source-level Swift name obfuscator using SourceKit. Produces a
  `conversionMap.txt`. ObjC names usually still readable; Swift names
  random. **License: GPL-3.0.** See `obfuscation-patterns.md`.
- Commercial: iXGuard, DexProtector iOS module, Jscrambler iOS — usually
  add control-flow flattening + string encryption + anti-debug + repacking
  detector. Catalogued in `obfuscation-patterns.md`.

## Awesome lists (when you need to go deeper)

- [`alphaSeclab/awesome-reverse-engineering`](https://github.com/alphaSeclab/awesome-reverse-engineering) — broadest RE list (English + Chinese sections)
- [`hack-different/apple-knowledge`](https://github.com/hack-different/apple-knowledge) — community wiki, rich `_data/*.yaml` (services / sandbox / SEP / mobile-gestalt)
- [`michalmalik/osx-re-101`](https://github.com/michalmalik/osx-re-101) — curated macOS-first reading list (most applies to iOS too)
- [`kpwn/iOSRE`](https://github.com/kpwn/iOSRE) — Mach/IOKit/AMFI primer (see `xnu-mach-iokit-primer.md`)

## Why this document exists

The pipeline ships with a fixed, small set of dependencies on purpose: it
must work in CI and on a fresh Linux box with no jailbroken device. The
tools above all extend that baseline in specific directions — choose them
by **need**, not by **availability**.
