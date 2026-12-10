# Binary patching iOS apps

When an in-memory Frida / Cycript hook isn't enough — for example because
the check runs before you can attach, or because you want a persistent
distributable build — patch the Mach-O directly, repackage the IPA, and
re-sign.

Common reasons:

- Defeat a jailbreak detection that runs in `+initialize` or `viewDidLoad`
  of the first VC.
- Force a feature flag (`isProVersion`, `serverEnv = staging`) on at boot.
- Disable certificate pinning at the binary level.
- Inject `FridaGadget.dylib` for non-jailbroken instrumentation.

## Workflow at a glance

```
.ipa
 └─ unzip → Payload/MyApp.app/MyApp (Mach-O)
            ├─ thin out unwanted slices (lipo)
            ├─ patch instructions (Hopper / Ghidra / radare2)
            ├─ optional: insert_dylib FridaGadget.dylib
            └─ re-sign (codesign / ldid)
.ipa repackaged → Sideloadly / Cydia Impactor / TrollStore / Xcode
```

## Step 1 — Identify the patch

Use the disassembler of your choice:

- **Hopper**: select instruction → `⌥A` (*Modify → Assemble Instruction*)
- **Ghidra**: right-click instruction → *Patch Instruction*
- **IDA Pro**: *Edit → Patch Program*
- **radare2 / rizin**: `wa <instr>` (write assembly) at current address
- **rabin2 / ipsw macho disass**: read-only, you'll edit hex elsewhere

For each patch, confirm the surrounding logic — patching one instruction
inside a larger anti-tamper construct often just trips a different check.

## Step 2 — Apply the patch

### AArch64 idioms

| Goal                                | Patch                                                        |
|-------------------------------------|--------------------------------------------------------------|
| Always return 0                     | `mov w0, #0` then `ret`                                      |
| Always return 1                     | `mov w0, #1` then `ret`                                      |
| Always return non-zero pointer      | `mov x0, #1` then `ret` (or `mov x0, sp` if pointer-typed)   |
| NOP out one instruction (4 bytes)   | `nop` ⇒ hex `1F 20 03 D5`                                    |
| Force conditional branch always     | Replace `b.eq label` (`0x54000000 + …`) with `b label` (`0x14000000 + …`) — same offset encoding family |
| Skip a function call                | `nop` the `bl` (4 bytes)                                     |
| Convert `cset wN, eq` → const false | `mov wN, #0`                                                 |
| Convert `orr wN, wzr, #1` → false   | `mov wN, #0`                                                 |

The classical CoinZa-style jailbreak-detection bypass replaces both branches
of `isJailbroken`'s tail (`orr w20, wzr, #1` and `cset w20, eq`) with
`mov w20, #0`, making the function return `0` regardless of state.

### armv7 idioms

| Goal                          | Patch                                          |
|-------------------------------|------------------------------------------------|
| Always return 0               | `movs r0, #0` + `bx lr`                        |
| Always return 1               | `movs r0, #1` + `bx lr`                        |
| Force conditional → always    | Replace `bne` with `b` (or `beq`)              |
| NOP 16-bit Thumb              | `nop` ⇒ hex `00 BF`                             |
| NOP 32-bit ARM                | `nop` ⇒ hex `00 F0 20 E3` (legacy) or `1F 20 03 D5` (A64) |

## Step 3 — Repackage

After saving the new Mach-O (Hopper: *Produce New Executable*; Ghidra: *File
→ Export Program*; radare2: `wcj` to apply queued writes), drop it back into
the bundle and re-zip:

```bash
# replace the binary in the unpacked tree
cp patched_MyApp unpacked/Payload/MyApp.app/MyApp
chmod +x unpacked/Payload/MyApp.app/MyApp

# rezip preserving structure
( cd unpacked && zip -qry ../MyApp-patched.ipa Payload )
```

## Step 4 — Re-sign

The original Apple signature is now invalid. Pick the signing path that
matches your distribution target:

- **Jailbroken device, on-device** — `ldid -S` (no-CA pseudo signature):

  ```bash
  ldid -S unpacked/Payload/MyApp.app/MyApp
  ```

  Or with explicit entitlements:

  ```bash
  ldid -Sentitlements.xml unpacked/Payload/MyApp.app/MyApp
  ```

- **Personal sideload** (free Apple Dev account, 7-day cert) — Sideloadly,
  AltStore, Cydia Impactor.

- **TrollStore** (permasigned via CoreTrust bug) — supports stable
  `ldid`-pseudo-signed apps on supported iOS versions.

- **Enterprise / paid distribution** — `codesign -s "iPhone Distribution: …"
  --entitlements ents.xml` on macOS, then re-zip.

Always re-sign the **whole bundle**, including `Frameworks/*.dylib`,
`PlugIns/*.appex`, watch app, etc.:

```bash
codesign --force --sign - --entitlements ents.xml --deep unpacked/Payload/MyApp.app
```

(The `--sign -` ad-hoc form works only on jailbroken / TrollStore targets.)

## Step 5 — Install and verify

```bash
ideviceinstaller -i MyApp-patched.ipa
# or use Sideloadly / TrollStore / Xcode
```

Open the app on the device. Confirm:

1. The app launches (signature accepted)
2. The patched code path executes as intended
3. Side effects are absent (no crash, no anti-tamper alarm)

If the app crashes during launch with `SIGKILL (CODESIGNING)`, the bundle
isn't fully re-signed — repeat step 4 with `--deep`.

If the app launches but immediately self-destructs, you tripped a
**secondary** integrity check — do another disassembler pass looking for
hash / SHA / `_mh_execute_header` reads in startup paths.

## Hex-edit fallback

If you don't have the disassembler tooling at hand, simple patches can be
done with `xxd` / `printf`:

```bash
# overwrite bytes at offset 0x12345 with 4 bytes of nop (AArch64)
printf '\x1f\x20\x03\xd5' | dd of=MyApp bs=1 seek=$((0x12345)) count=4 conv=notrunc
```

Always check with `otool -d` or a fresh disasm that the bytes landed at the
intended instruction (alignment matters; 4-byte AArch64, 2- or 4-byte Thumb).

## See also

- `arm-assembly-primer.md` — instruction encodings and idioms
- `dynamic-instrumentation.md` — when patching is overkill, hook instead
- `anti-tampering-patterns.md` — what to expect when the app fights back
