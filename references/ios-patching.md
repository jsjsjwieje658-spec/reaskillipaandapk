# iOS Patching Deep Guide (IPA / .app / Mach-O)

Covers REA phases 1–8 for iOS. Read for FairPlay decryption, Mach-O editing
mechanics, and re-signing so the modified app actually launches.

## 1. IPA anatomy

```
target.ipa                     (zip)
└── Payload/
    └── MyApp.app/
        ├── MyApp                       ← main Mach-O binary (the patch target)
        ├── Info.plist                  ← bundle id, schemes, ATS
        ├── embedded.mobileprovision    ← profile (resign replaces this)
        ├── _CodeSignature/             ← CodeResources (resign deletes/rebuilds)
        ├── Frameworks/*.framework      ← nested Mach-Os (must re-sign too)
        ├── PlugIns/*.appex             ← extensions (own profile + entitlements)
        ├── PlugIns/*.appex             ← ...
        ├── Assets.car, storyboards, .lproj/*.strings
        └── PrivacyInfo.xcprivacy
```

## 2. Triage & decryption (cryptid)

```bash
unzip -q target.ipa -d work/ipa
BIN=work/ipa/Payload/MyApp.app/MyApp
ipsw macho info "$BIN" | grep -iA2 crypt     # cryptid 0 = clear; 1 = FairPlay
file "$BIN"                                   # also shows "encrypted"
```

- `cryptid 0` → proceed to static analysis.
- `cryptid 1` → **must decrypt first** (strings/class-dump of the main
  binary are garbage otherwise):

| Method | Requirement | Notes |
|---|---|---|
| `ipadecrypt` | iOS 16–26, can fetch from App Store by bundle-id | Recommended modern path; mremap_encrypted thread-hijack, no Frida server |
| `bagbak` | Jailbroken device + Frida | Modern, recommended classic path |
| `frida-ios-dump` | Jailbroken + Frida | Legacy |
| `Clutch` | Very old iOS | Ancient only |
| Development/AdHoc IPA | none | Often already decrypted (`cryptid 0`) |

Verify after decrypt: `cryptid 0` and `strings` shows readable UI text.
**FairPlay-encrypted App Store IPAs cannot be re-signed for other devices**
even after decryption — decrypted output is for *analysis*; distribution/
sideload requires an app you build or an unsigned/dev-signed artifact.

Fat binaries: `lipo -thin arm64 "$BIN" -o "$BIN.arm64"` (or
`ipsw macho thin`) before patching.

## 3. Structure & class dumping

```bash
ipsw class-dump work/ipa/Payload/MyApp.app > work/class-dump.txt
# per-file headers also land in class-dump/ dir depending on version
python3 - <<'EOF'
import plistlib
print(plistlib.load(open('work/ipa/Payload/MyApp.app/Info.plist','rb')))
EOF
ipsw macho info "$BIN" > work/macho-info.txt     # load commands, flags, fileoff
otool -L "$BIN"                                  # linked dylibs (macOS)
otool -l "$BIN" | grep -A4 LC_CODE_SIGNATURE     # signature layout (macOS)
```

Swift symbols: mangled — `strings` + class-dump headers give anchors
(property/protocol names survive optimization). Restore stripped ObjC
symbols **before** deep reversing:

```bash
restore-symbol "$BIN" -o "$BIN.sym"     # rebuilds symtab → hours saved in Ghidra
```

## 4. Locating feature code

Ladder (details in `locate-code.md`):

1. UI strings → `grep -r "Upgrade" Payload/MyApp.app/` (also `.lproj/*.strings`,
   storyboard XML if not compiled, `Assets.car` for image names).
2. class-dump names → `grep -iE "license|premium|verify|integrity" class-dump.txt`
3. Call flow: AppDelegate/`@main` → VC `viewDidLoad` → action →
   ViewModel → Service → URLSession/Alamofire.
4. String xrefs in the binary: `radare2 -qc 'axt @ str.YourString' "$BIN"`,
   or Ghidra headless (`references/` scripts: FindSecrets, ExportStringXrefs).
5. Runtime: Frida `ObjC.choose` / `Interceptor.attach`, `frida-trace`.

## 5. Mach-O patch mechanics

- **Patch at file offset, not virtual address.**
  RVA → file offset: `fileoff = RVA - (segment.vmaddr - segment.fileoff)` —
  for `__TEXT` of arm64 binaries typically RVA ≈ file offset + 0 (verify
  with `ipsw macho info` / radare2 `iS`). Always read back the bytes you
  expect before writing.
- **Same-size rule:** every patch replaces equal byte counts (padding with
  NOP). Inserting bytes shifts everything and destroys signature + offsets.
- ARM64 idioms:

| Goal | Bytes |
|---|---|
| `MOV W0, #0` (false) | `00 00 80 52` |
| `MOV W0, #1` (true) | `20 00 80 52` |
| `RET` | `C0 03 5F D6` |
| `NOP` | `1F 20 03 D5` |
| `B` unconditional | `xx xx 00 14` (offset-dependent) |
| `B.EQ` / `B.NE` | `xx xx 00 54` / `xx xx 01 54` — invert cond by flipping bit 0 of the 5-bit condition field |
| `CBZ W0, loc` | invert → `CBNZ` (toggle bit 24 of the 32-bit word) |

Typical gate: function ends `CMP W0,#0; B.EQ fail` → patch `B.EQ`→`B.NE`,
or overwrite the function tail with `MOV W0,#1; RET` (`20 00 80 52 C0 03 5F D6`).

- Where the gate is a **bool property getter** (`isProVersion`), patching the
  getter's `RET` value covers all callers at once — preferred.
- Tooling options for applying byte patches: `xxd`+`dd`, Python
  (`open(...,'r+b')`), `radare2` `wx`, or a small script that verifies the
  original hex before writing (mirror of `apply_patch.py` from ptn1411).

## 6. Re-sign so it launches

### 6.1 With Apple certificate (macOS / zsign)

```bash
cd work/ipa
rm -rf Payload/MyApp.app/_CodeSignature
find . -type d -name _CodeSignature -exec rm -rf {} +    # nested too

# entitlements: start from what the app has, strip what your profile lacks
ldid -e Payload/MyApp.app/MyApp > ent.plist     # or: codesign -d --entitlements :- Payload/MyApp.app
# strip: aps-environment (push), icloud, associated-domains, >3 app-groups...

cp your.mobileprovision Payload/MyApp.app/embedded.mobileprovision

# INNER FIRST, OUTER LAST
for f in Payload/MyApp.app/Frameworks/*; do
  codesign -f -s "Apple Development: You (TEAMID)" --timestamp=none "$f"
done
for x in Payload/MyApp.app/PlugIns/*.appex; do
  codesign -f -s "Apple Development: You (TEAMID)" --timestamp=none \
    --entitlements ent-appex.plist "$x"
done
codesign -f -s "Apple Development: You (TEAMID)" --timestamp=none \
  --entitlements ent.plist Payload/MyApp.app

zip -qry ../patched.ipa Payload
codesign --verify --deep --strict Payload/MyApp.app && echo SIGN-OK
security find-identity -v -p codesigning     # list exact cert names
```

Cross-platform alternative: `zsign -p cert.p12 -m profile.mobileprovision -o out.ipa in.ipa`.

### 6.2 Without Apple cert

- Jailbroken device: `ldid -Sentitlements.plist Payload/MyApp.app/MyApp`
  (fake signature accepted by jailbreak kernel) then rezip.
- Sideload tools do the resign for you: Sideloadly, AltStore (free Apple
  ID, **7-day expiry**), TrollStore (persistent, coretrust bugs, specific
  iOS versions).
- Frida on non-jailbroken device: inject `FridaGadget.dylib` as
  `Frameworks/`, add to binary's load commands (`optool` / `insert_dylib`),
  re-sign — then `frida -U Gadget`.

### 6.3 Entitlement mismatch — the #1 launch-crash cause

App requests `aps-environment=production` (push) but your free profile has
no push capability → install may succeed, **crash or feature loss at
runtime**. Rule: `ent.plist` ⊆ profile's entitlements. Strip and re-sign.

## 7. Install & verify

```bash
ideviceinstaller install patched.ipa          # verb-first syntax on new versions
# or: Xcode → Devices, Sideloadly, AltStore, scp+AppSync (jailbreak)
```

Verify: `codesign --verify --deep --strict`, cold launch, exercise the
patched feature, watch `idevicesyslog` for crash reports. Free Apple ID:
re-sign every 7 days or the app refuses to launch.
