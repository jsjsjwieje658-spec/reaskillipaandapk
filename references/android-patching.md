# Android Patching Deep Guide (APK / XAPK / APKS)

Covers REA phases 2–7 for Android. Read when you need the exact mechanics of
decoding, editing smali, and rebuilding a working APK.

## 1. Artifact types

| Type | What it is | How to handle |
|---|---|---|
| `.apk` | Monolithic package | Direct `apktool d` |
| `.xapk` | APKPure wrapper: zip with `base.apk`, splits, `manifest.json`, icon | Unzip, treat `base.apk` + `split_config.*.apk` together |
| `.apks` | bundletool output for App Bundles | `bundletool install-apks --apks=app.apks`; to patch: extract the **universal** APK or patch `base.apk` **and** matching splits consistently |
| `.aab` | Google Play App Bundle | Cannot install directly; build a universal APK: `bundletool build-apks --bundle=app.aab --output=app.apks --mode=universal` |

Modern apps are often split APKs. Patching only `base.apk` while leaving
`split_config.*.apk` untouched is fine for **code** edits (splits carry
resources/native libs per-density/ABI) but resource-ID mismatches can occur if
you add/remove resources — prefer code-only edits on split apps.

## 2. Decode

```bash
apktool d target.apk -o work/src -f
# -f overwrites existing dir. Output:
#   AndroidManifest.xml      (decoded XML — editable)
#   res/                     (decoded resources)
#   smali/  smali_classes2/  ...   (DEX per multidex index)
#   lib/                     (native .so, per ABI — untouched by apktool)
#   assets/                  (raw assets)
#   apktool.yml              (do NOT edit unless you know why)
```

Gotchas:
- **"Magic APKs"** (OEM-modified build tools) may fail to decode → try
  latest apktool nightly; if resources fail to build, re-decode with
  `--use-aapt2`.
- After upgrading apktool, clear stale frameworks: `apktool empty-framework-dir --force`.
- Obfuscated apps have thousands of `a.smali`, `b1.smali` at smali root.
  Locate real package: `grep -rl "com/your/package" smali*/ | head`.

## 3. Read side: jadx vs apktool

- **jadx** → readable Java/Kotlin for *understanding* call flows, finding
  feature logic, reading string usage. Its output CANNOT be recompiled.
- **apktool smali** → the *patch target*. smali round-trips losslessly:
  assemble → DEX → disassemble → identical smali.

Workflow: find the logic in jadx (class + method + surrounding code), then
locate the same method in smali by class path + method signature:

```bash
grep -rn "\.method.*isPro" work/src/smali*/ | head
# jadx:  public final boolean isPro() { ... }
# smali: .method public final isPro()Z
```

## 4. Smali patch catalog

### 4.1 Force a boolean return

```smali
.method public final isPro()Z
    .registers 2          # NEVER change this number
    const/4 v0, 0x0       # ← change to 0x1 for "true"
    return v0
.end method
```

### 4.2 Invert / neutralize a branch

```smali
# original                              # patched
if-eqz v0, :cond_error                  if-nez v0, :cond_error
# or make it never jump:
goto :cond_ok                            goto :cond_ok   (replace the if-* line)
```

A no-op replacement that keeps bytecode size stable: replace the `if-*`
instruction with `nop` (smali supports `nop`).

### 4.3 Force a method to do nothing (void)

Replace body with `return-void` only if the method's side effects are
exactly the check you want to disable. If the method also sets fields other
code reads, instead patch its *return value* at the caller.

### 4.4 Kill a call at the caller

```smali
invoke-static {v1, v2}, Lcom/app/Security;->verify()Z
move-result v0          # keep both lines; patch the callee instead
```
Safer rule: **patch the final comparison before the error path**, not the
whole verification routine (fewer side effects, less register juggling).

### 4.5 String / URL changes

```smali
const-string v0, "https://api.old.example.com"
# →
const-string v0, "https://api.new.example.com"
```
Warning: `const-string` length limits (string must fit the MUTF-8 item —
apktool re-assembles fine for any length, but keep allocations in mind if
register usage changes). Prefer `res/values/strings.xml` for UI text.

### 4.6 Manifest edits (decoded XML)

```xml
<application android:debuggable="true" ...>       # debug build
<application android:networkSecurityConfig="@xml/ns">  # trust user CA for MITM
```
Add `res/xml/network_security_config.xml` with a `trust-anchors` entry for
`user` certs when you need HTTPS interception on Android 7+.

### 4.7 Common detection bypasses (authorized lab only)

| Check | Locate via | Patch |
|---|---|---|
| Root detection | `RootDetector`, strings `magisk`, `su`, `test-keys` | force `isRooted()` → `0x0` (false) |
| Emulator detection | `Build.FINGERPRINT`, `goldfish`, `ranchu`, `ro.kernel.qemu` | force detector → false |
| Anti-Frida | port `27042` string, `frida` string | force check → false |
| Signature self-check | `GET_SIGNING_CERTIFICATES`, `getPackageInfo`, `MessageDigest` | force final boolean → true, **or** hook at runtime |
| Installer check | `com.android.vending`, `getInstallerPackageName` | force → true |

If checks are in **native .so**: `jadx` won't show them. Use `radare2`/Ghidra
on `lib/armeabi-v7a|arm64-v8a/*.so`, or hook the JNI bridge with Frida
(`Java.use('...').nativeCheck.implementation = () => false`).

## 5. Rebuild, align, sign

```bash
apktool b work/src -o work/unsigned.apk          # add --use-aapt2 on resource errors
zipalign -P 16 -f -v 4 work/unsigned.apk work/aligned.apk
apksigner sign --ks lab.jks --ks-key-alias lab --out work/signed.apk work/aligned.apk
apksigner verify --verbose --print-certs work/signed.apk
```

- `zipalign -P 16`: aligns uncompressed `.so` to 16 KB page boundaries
  (required for Android 15+ devices with 16 KB pages; harmless on 4 KB).
- **Order: build → align → sign → verify.** Editing after sign = invalid.
- v1 (JAR) alone is rejected on Android 11+ (`INSTALL_PARSE_FAILED_NO_CERTIFICATES`);
  apksigner default gives v1+v2+v3.
- `--copy-original` (apktool) only helps pure-v1 legacy apps — not a general
  solution.

Keystore creation (once):

```bash
keytool -genkeypair -keystore lab.jks -alias lab \
  -keyalg RSA -keysize 2048 -validity 10000
```

## 6. Install

```bash
adb uninstall com.example.app     # REQUIRED: your key ≠ developer's key
adb install work/signed.apk
# keep data (only works if same signing key — usually not our case):
adb install -r work/signed.apk
```

`-r` does **not** bypass certificate mismatch. Uninstalling wipes app data —
warn the user first; on a lab emulator it doesn't matter.

## 7. Verification of the edit itself

```bash
# prove the smali change is in the built APK
apktool d work/signed.apk -o work/verify -f
grep -n "const/4 v0, 0x1" work/verify/smali/.../License.smali
```

Then runtime proof: `adb logcat -s <tag>` / the feature's observable behavior.
