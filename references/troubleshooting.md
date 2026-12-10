# Troubleshooting Catalog (REA Phase 10)

Read when anything fails between "edit applied" and "modified app runs".
Rule: identify the **layer** that failed (decode → patch → build → sign →
install → runtime → feature) and fix only that layer.

## A. Android — build layer

| Error | Cause | Fix |
|---|---|---|
| `apktool b` resource/`brut.androlib` error | framework or aapt version mismatch | `apktool empty-framework-dir --force`, re-decode, retry build with `--use-aapt2` |
| `Couldn't find android-XX target` | missing SDK platform for targetSdk | `sdkmanager "platforms;android-35"` (match `targetSdkVersion`) |
| `method too large` | usually a **warning**, not fatal | proceed; if fatal, reduce smali (split method) |
| `resource ID is invalid` | stale framework-res | `apktool empty-framework-dir --force` then full re-decode |
| `Invalid signature` from apktool about apktool.yml | decoded with different version | re-decode with current apktool |

## B. Android — sign/install layer

| Error | Cause | Fix |
|---|---|---|
| `INSTALL_PARSE_FAILED_NO_CERTIFICATES` | unsigned, or v1-only on Android 11+ | align → `apksigner sign` (not jarsigner) → verify |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` (signatures) | your key ≠ installed key | `adb uninstall <pkg>` first (warn: wipes data) |
| `INSTALL_FAILED_VERSION_DOWNGRADE` | versionCode lower than installed | uninstall first, or bump `versionCode` in manifest |
| `INSTALL_FAILED_INVALID_APK` | bad alignment/sign order | rebuild → zipalign → sign → verify (exact order) |
| `Failure [INSTALL_PARSE_FAILED_NOT_APK]` | wrong output file / truncated zip | check `unzip -t` integrity |

## C. Android — runtime layer

| Symptom | Cause | Fix |
|---|---|---|
| Instant crash, `VerifyError` / `NoSuchMethodError` | smali syntax or **wrong `.registers`** | revert last edit; registers count must match original |
| Crash when feature opens | patched wrong method; missing `move-result`; broken register reuse | re-locate (locate-code.md); patch final boolean, not whole routine |
| App detects modification | self-signature / DEX-CRC check | force verifier's final boolean true; or runtime hook `PackageManager.getPackageInfo` |
| Works once, then crashes | patched a method that also configures later state | inspect callers; patch at caller instead |
| Network calls fail after patch | you touched `network_security_config` or base URL | diff your manifest/res changes |
| UI unchanged after install | edited jadx output (not built) or old APK installed | verify patch inside signed APK (`apktool d` → grep); check `adb shell pm path <pkg>` |

Debug loop:
```bash
adb logcat --pid=$(adb shell pidof com.example.app)   # filter to app
# reproduce → read Fatal Exception stack → map to smali file → fix → rebuild
```

## D. iOS — build/sign layer

| Error / symptom | Cause | Fix |
|---|---|---|
| Install: "invalid signature" | entitlements ⊄ provisioning profile | strip unsupported keys from `ent.plist`, re-sign |
| Install: profile/device mismatch | profile lacks your device UDID / wrong team | regenerate profile covering bundle-id + device |
| Crash on launch: `0x8badf00d`/exit code 3 | watchdog or early crash — often entitlement | compare `ent.plist` vs original; strip push/iCloud/app-groups >3 |
| Crash: library validation (jailbreak) | injected dylib signed by different team | re-sign dylib with same identity as the app |
| Crash: missing provisioning | `embedded.mobileprovision` not replaced | copy your profile in before zipping |
| `codesign` says "resource fork, Finder information" | macOS quarantine attrs | `xattr -cr Payload/MyApp.app` |
| Free Apple ID: won't open after 7 days | profile expiry | re-sign (Sideloadly/AltStore refresh) |
| Extensions (`.appex`) crash | not re-signed or wrong profile per-extension | sign each appex with its own matching profile, inner→outer |

## E. iOS — patch layer

| Symptom | Cause | Fix |
|---|---|---|
| Binary won't load / `KERN_INVALID_ADDRESS` | patched VA instead of file offset; or wrong slice | recompute file offset; patch the arm64 slice actually executed |
| Feature unchanged | patched dead code / wrong branch (debug path) | confirm with Frida that the patched function is the one executing |
| App immediately shows tamper alert | integrity check detects edited `__TEXT` | locate the check (string xrefs) and patch it too; honest limit: server-side attestation can't be fixed statically |
| Crash after byte patch | changed instruction length/alignment | restore original bytes; re-apply NOP-padded same-size patch |

## F. Cross-platform decision tree

```
Modified app fails
├─ won't install      → SIGN layer (A/B or D): verify command order & profiles
├─ installs, dies instantly → BUILD/PATCH layer: registers, offsets, entitlements
├─ runs, feature unchanged → LOCATE layer: wrong target; re-run Phase 4 ladder
├─ runs, feature changed but app complains → ANTI-TAMPER layer: patch verifier
│                                            or explain attestation limit (Phase 11)
└─ runs, feature changed, other flow broken → REGRESSION: revert, re-apply
                                              as one change per cycle
```

## G. When to stop and tell the user honestly

- Server-enforced gates (Play Integrity verdict, App Attest, license API
  that validates remotely): client patch cannot fully satisfy them.
- Hardware-backed attestation / TEE keys: cannot be cloned.
- Split APK resource conflicts you can't resolve: prefer code-only edits.
Say what *is* possible (UI, client logic, local checks, network config) and
what is not, with evidence.
