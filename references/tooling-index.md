# Tooling Index (REA)

Install/choose any tool referenced by the pipeline. Linux notes included.

## 0. One-shot check

```bash
bash scripts/install-deps.sh              # no-sudo: installs everything into ~/.rea-tools
bash scripts/install-deps.sh --optional   # + frida, objection, mitmproxy, zsign, bundletool…
source "$HOME/.rea-tools/rea-env.sh"      # put tools on PATH for this shell
bash scripts/check-deps.sh                # detect (STATUS: OK when required tools present)
```

All installs are **root-free**: `install-deps.sh` uses pip, direct binary
downloads, and Debian `.deb` packages extracted to a local prefix — no `sudo`
needed. On a machine where you do have root, plain `apt install <tool>` also
works.

## Android core

| Tool | Install (Debian/Ubuntu) | Install (macOS) | Used in |
|---|---|---|---|
| apktool | `apt install apktool` | `brew install apktool` | decode/rebuild |
| jadx | `apt install jadx` (or GitHub release) | `brew install jadx` | readable Java |
| Android build-tools (zipalign, apksigner, aapt) | `sdkmanager "build-tools;35.0.0"` | same via SDK | align/sign/badging |
| keytool | any JDK (`default-jdk`) | `brew install openjdk` | keystore |
| adb | `apt install adb` | `brew install android-platform-tools` | install/logcat |
| bundletool | GitHub release jar | same | .apks/.aab |
| radare2 | `apt install radare2` | `brew install radare2` | native .so |
| Ghidra | ghidra-sre.org (needs JDK 17+) | same | decompile .so / Mach-O |

```bash
# aapt/apksigner path on Linux
export PATH=$PATH:$ANDROID_HOME/build-tools/35.0.0
```

## iOS core

| Tool | Linux | macOS | Used in |
|---|---|---|---|
| ipsw | GitHub release binary (see `scripts/install-deps.sh`) | `brew install blacktop/tap/ipsw` | class-dump, macho info, cryptid |
| unzip/zip | `apt install unzip zip` | built-in | IPA container |
| otool/nm/lipo/plutil/codesign | ❌ macOS-only (use ipsw fallbacks) | Xcode CLT | Mach-O inspect/sign |
| python3 plistlib | stdlib | stdlib | plist read/edit everywhere |
| ldid | `apt install ldid` / build | `brew install ldid` | fake-sign (jailbreak) |
| zsign | build from source | build from source | resign without Apple cert |
| restore-symbol | build (Go) | `go install` | rebuild stripped ObjC symtab |
| ideviceinstaller | `apt install libimobiledevice-utils` | `brew install libimobiledevice` | install IPA |
| rizin | `apt install rizin` | `brew install rizin` | disasm |

Linux reality check: static analysis of already-extracted artifacts works
fully; **code signing with Apple identities requires macOS or zsign**, and
FairPlay decryption requires a device (ipadecrypt/bagbak) regardless of OS.

## Dynamic analysis

| Tool | Install | Platform |
|---|---|---|
| frida-tools | `pip install frida-tools` | host |
| frida-server | GitHub releases → push to device, run as root | Android/iOS device |
| objection | `pip install objection` | host (wraps Frida) |
| mitmproxy | `pip install mitmproxy` or apt | host |
| LSPosed / Xposed modules | device (lab) | Android — bypass signature checks without repack |
| ipadecrypt | londek/ipadecrypt | iOS 16–26 decryption |
| bagbak / frida-ios-dump | GitHub | jailbroken iOS decryption |

## Deep analysis providers (morluto/rea style)

For native decompilation choose one: **Ghidra** (free, headless-scriptable),
**Hopper** (macOS GUI, good automation), **IDA** (commercial, strongest),
**r2/rizin** (scriptable, free). REA's MCP layer (`npx rea-agents setup`)
wraps these for agents — optional; this skill works without it.

## Choosing: quick reference

- Just read what an APK does → jadx (+ apktool for resources)
- Edit an APK → apktool only (smali), never jadx
- Read an IPA → ipsw class-dump + strings (+ ipsw for cryptid)
- Edit IPA binary → radare2/Ghidra at **file offsets** + re-sign
- See live behavior → Frida (+ mitmproxy for traffic)
- App won't run after edit → `references/troubleshooting.md`
