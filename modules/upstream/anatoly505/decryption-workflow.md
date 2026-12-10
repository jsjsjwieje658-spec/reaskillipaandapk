# Decrypting App Store apps (FairPlay)

Apps downloaded from the App Store are wrapped with FairPlay DRM. Until you
decrypt them, the `__TEXT` segment of the main Mach-O looks like noise to a
disassembler, and `class-dump` returns nothing useful. **Decryption requires
a jailbroken iOS device** (or a paid-for static decryption service).

Detect FairPlay-encrypted Mach-O:

```bash
otool -l <macho> | grep -A4 LC_ENCRYPTION_INFO
# cryptid 1   → encrypted
# cryptid 0   → plaintext (already decrypted, or sideloaded build)
```

You only need to decrypt apps you obtained yourself from the App Store on
your own device. Apps you build with Xcode, sideload via TestFlight outside
the App Store, or receive as `.ipa` files from the developer are usually
plaintext to begin with.

## Tools — pick one

### ipadecrypt (end-to-end, recommended for iOS 16+)

Author: londek. **The most modern approach** — works on iOS 14 through **iOS
26**. Does not require Frida. Single Go binary on the host, communicates
with the device over SSH only.

Requirements on host: Go 1.25+ (to build) or a prebuilt binary.
Requirements on device: OpenSSH, AppSync Unified, `appinst`, `zip`.

```bash
# Install
go install github.com/londek/ipadecrypt/cmd/ipadecrypt@latest

# First-time setup (Apple ID + device SSH + prereqs + helper upload)
ipadecrypt bootstrap

# Decrypt — accepts bundle-id, App Store ID, URL, or local .ipa
ipadecrypt decrypt com.example.app
ipadecrypt decrypt 123456789
ipadecrypt decrypt https://apps.apple.com/app/id123456789
ipadecrypt decrypt ./local-app.ipa
```

Key advantages:
- **No Frida** — avoids Frida-detection and iOS-version breakage
- **Downloads from App Store** — you don't need the app pre-installed
- **Handles extensions** — recursively decrypts `PlugIns/*.appex` and
  `Extensions/*.appex`
- **Single binary** — no Python/Node.js/npm dependency chain
- **Cross-platform host** — macOS, Linux, Windows

How it works internally:
1. Downloads the encrypted IPA from Apple's CDN (Apple Configurator
   impersonation, similar to `ipatool`)
2. Installs on-device via `appinst` (AppSync bypasses code-signature check)
3. On-device helper spawns target suspended via SpringBoard Services (SBS)
4. Acquires task port via `task_for_pid` (entitlements: `task_for_pid-allow`,
   `com.apple.private.cs.debugger`)
5. Uses **`mremap_encrypted`** (syscall 489) via **thread hijack** into the
   target process — the target's code-signing context satisfies AMFI's
   `text_crypter_create_hook` gate, which the helper's own context cannot
6. On page fault after `mremap_encrypted`, kernel routes through
   `apple_protect_pager` → `fairplayd` → plaintext page delivered
7. Reads decrypted pages via `mach_vm_read_overwrite`
8. Patches `cryptid=0` in the Mach-O header, thins fat binaries if needed
9. Packages the result as a clean IPA and pulls it back over SFTP

See also: `references/ipadecrypt-integration.md` for a full setup guide.

### bagbak (Frida-based, good for iOS 14-17)

Author: ChiChou. Works on iOS 8 / 11 / 12 / 13+, with `checkra1n`,
`palera1n`, `Dopamine`, etc. **Decrypts App Extensions too**, unlike older
tools.

Requirements: Node.js LTS on the host, Frida server on the device, USB or
network connection.

```bash
npm install -g bagbak
bagbak -l                                # list installed apps
bagbak <bundle id or App name>           # decrypt; output in ./dump/
bagbak --uuid <device-uuid> <bundle>     # pick a device when multiple
bagbak --host 192.168.x.y <bundle>       # network Frida
```

### frida-ios-dump

Python script that drives Frida to dump from memory and pulls the IPA back
over SCP. Good fallback for iOS 11 / 12.

```bash
git clone https://github.com/AloneMonkey/frida-ios-dump
cd frida-ios-dump
pip install -r requirements.txt
# Edit dump.py to set device password / SSH port
./dump.py -l                             # list apps
./dump.py <bundle id>                    # produces <App>.ipa next to dump.py
```

### bfinject (iOS 11.x only)

Bundled with LiberiOS / Electra; works only on those exact jailbreaks.

```bash
ssh root@iphone
cd /jb/bfinject
bash bfinject -P <App display name> -L decrypt
# decrypted IPA lands in /private/var/mobile/Containers/Bundle/Application/<UUID>/Documents/
scp -P 2222 root@localhost:/.../decrypted-app.ipa ~/Desktop/
```

### Clutch (iOS 10 and earlier)

Last-resort historical tool.

```bash
ssh root@iphone
Clutch -i                                # list installed apps
Clutch -d <index>                        # output in /private/var/mobile/Documents/Dumped/
```

### dumpdecrypted (manual, classic)

The original. Compile against the iOS SDK matching the device, then:

```bash
DYLD_INSERT_LIBRARIES=dumpdecrypted.dylib /var/containers/Bundle/Application/<UUID>/<App>.app/<App>
```

Produces a decrypted Mach-O in the current working directory.

## Choosing the right tool

| iOS version | Recommended tool | Reason |
|-------------|-----------------|--------|
| iOS 16–26   | **ipadecrypt**  | Frida-based tools often break on newer iOS; mremap_encrypted approach is reliable |
| iOS 14–17   | ipadecrypt or bagbak | Both work; ipadecrypt if you lack Frida, bagbak if you lack Go |
| iOS 11–13   | bagbak or frida-ios-dump | Mature Frida support on these versions |
| iOS 9–10    | Clutch          | Legacy only |

## The mremap_encrypted technique (deep dive)

Modern FairPlay decryption (iOS 16+) relies on `mremap_encrypted` — kernel
syscall #489. This is the same mechanism `dyld` uses at process startup to
request plaintext pages from `fairplayd`.

**Why Frida-based approaches struggle on iOS 16+:**
- AMFI policy changes restrict which processes can invoke FairPlay-related
  kernel hooks
- The decrypter's own code-signing context often lacks the required
  entitlements
- Frida server injection changes the process's CS flags

**How ipadecrypt solves this:**
1. The target app is spawned (not attached to) — its CS context is pristine
2. The helper uses `task_for_pid` to get a task port (requires
   `task_for_pid-allow` entitlement, granted by `ldid` on jailbreak)
3. A thread in the target is hijacked to call `mremap_encrypted` — the
   kernel checks the **caller's** CS context, which is the target's own
4. After the syscall, a page fault triggers `apple_protect_pager` →
   `fairplayd` → kernel delivers plaintext into the target's address space
5. The helper reads decrypted pages cross-task via `mach_vm_read_overwrite`

This is the same fundamental approach used by
[TrollDecryptJB](https://github.com/34306/TrollDecryptJB), but ipadecrypt
adds the full App Store download pipeline and automated IPA packaging.

Required entitlements on the helper binary:
```xml
<key>task_for_pid-allow</key>        <true/>
<key>com.apple.private.cs.debugger</key> <true/>
<key>platform-application</key>      <true/>
<key>com.apple.private.security.no-sandbox</key> <true/>
<key>com.apple.private.security.no-container</key> <true/>
<key>com.apple.springboard.launchapplications</key> <true/>
```

## Sanity-checking the result

After decryption:

```bash
unzip -q <decrypted>.ipa -d /tmp/dec
ls /tmp/dec/Payload/*.app/
otool -l /tmp/dec/Payload/*.app/<binary> | grep -A4 LC_ENCRYPTION_INFO
# cryptid 0   → success
```

Then run `class-dump` / your favourite disassembler against the binary.

## Network / connectivity setup

All tools above assume you can talk to the device. Two paths:

- **USB** (recommended): use [`libimobiledevice`](https://libimobiledevice.org/)
  and `iproxy` to forward arbitrary TCP ports over the USB cable.

  ```bash
  iproxy 2222:22 &           # local 2222 → device port 22 (SSH)
  ssh -p 2222 root@localhost # default password: alpine (CHANGE IT)
  ```

- **Wi-Fi**: device and host on the same LAN; just use the device's IP.

Frida-based tools (`bagbak`, `frida-ios-dump`) auto-discover USB devices via
`frida-ps -U`.

## App Extensions

App Extensions live under `Payload/MyApp.app/PlugIns/*.appex` and **each has
its own encrypted Mach-O**. Older tools may decrypt only the host. `bagbak`
decrypts extensions too. If you used a tool that didn't, run that tool again
against each extension's bundle id (e.g. `com.example.MyApp.ShareExtension`).

## Once decrypted

Continue with **Phase 2** of the methodology (`extract-ipa.sh`) — the
unencrypted IPA goes through the same pipeline as any sideloaded build.

## See also

- `ipadecrypt-integration.md` — full setup guide for ipadecrypt
- `dynamic-instrumentation.md` — Frida / Cycript / LLDB on the same device
- `macho-internals.md` — `LC_ENCRYPTION_INFO` and FairPlay
- `setup-guide.md` — iproxy / SSH / device prep
- `xnu-mach-iokit-primer.md` — Mach VM, task ports, kernel syscalls
