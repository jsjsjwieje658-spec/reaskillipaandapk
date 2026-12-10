# Private framework headers — looking up signatures during RE

When you reverse a system daemon, an Apple-only API surface, or an app
that links a `PrivateFrameworks` dylib, you'll quickly hit selectors and
function names that aren't documented in Apple's SDK. The header was
private; only Apple was supposed to call it.

In practice the **interface signatures** for many of these private
classes have been recovered over the years and are mirrored on GitHub.
Treat these mirrors the same way you treat Wikipedia: a useful starting
point that needs to be cross-checked against the binary you're actually
analysing.

## Repositories worth bookmarking

| Mirror | Coverage | License | Notes |
|--------|----------|---------|-------|
| [`davidmurray/ios-reversed-headers`](https://github.com/davidmurray/ios-reversed-headers) | SpringBoardServices, MobileGestalt, CoreTelephony, MobileWiFi, BackBoardServices, BulletinBoard, CommunicationsFilter, MediaRemote, MobileInstallation, MobileIcons, TelephonyUI | **GPL-3.0** | Hand-RE'd; older iOS but most signatures still valid |
| [`nst/iOS-Runtime-Headers`](https://github.com/nst/iOS-Runtime-Headers) | Auto-generated via runtime introspection across many iOS versions | unstated | Largest single source; less curated |
| [`limneos/classdumps.github.io`](https://github.com/limneos/classdumps.github.io) | Class-dumps of every iOS framework, indexed | unstated | Browsable web index — mirrors classdump-dyld output |
| [`hack-different/apple-knowledge`](https://github.com/hack-different/apple-knowledge) `_data/services.yaml` | Mach service / launchd / sandbox names with descriptions | MIT | Use when a string in a binary looks like a Mach service |
| [`apple-oss-distributions`](https://github.com/apple-oss-distributions) | Apple's official open-source releases (`xnu`, `cctools`, `objc4`, `dyld`, `Security`, `CommonCrypto`, …) | APSL-2.0 | Authoritative when available — often only macOS counterparts |

## How to use them in RE

### 1. Recover the framework name

Run `otool -L` on the target binary:

```text
.../MyApp.app/MyApp:
    /System/Library/PrivateFrameworks/MobileGestalt.framework/MobileGestalt
    /System/Library/Frameworks/Foundation.framework/Foundation
    @rpath/AFNetworking.framework/AFNetworking
```

`MobileGestalt` is private. That's a candidate for header lookup.

### 2. Find the matching headers

```bash
ls /root/ios-re-research/davidmurray-headers/MobileGestalt/
# → MobileGestalt.h
```

Or search across mirrors:

```bash
git clone --depth 1 https://github.com/nst/iOS-Runtime-Headers
rg -l 'MobileGestalt' iOS-Runtime-Headers/PrivateFrameworks/
```

### 3. Cross-reference selectors against the binary

Pick a selector that looked interesting in the header:

```bash
strings -a MyApp | grep MGCopyAnswer
# → MGCopyAnswer
```

Now you know the app calls `MGCopyAnswer(CFStringRef)` from
MobileGestalt. You can also look up the typical query keys
(`UniqueDeviceID`, `SerialNumber`, `BluetoothAddress`, `WifiAddress`,
`ProductType`, …) — many are themselves recoverable from the framework's
strings dump.

### 4. (Optional) Use the header to define a Frida hook

```javascript
const fn = Module.findExportByName('MobileGestalt', 'MGCopyAnswer');
Interceptor.attach(fn, {
    onEnter(args) {
        try { console.log('MGCopyAnswer(' +
            new ObjC.Object(args[0]).toString() + ')'); } catch (_) {}
    }
});
```

## Health warnings

- **API drift** — selectors change between iOS versions. Always confirm
  against your *target* iOS version.
- **License** — `davidmurray/ios-reversed-headers` is GPL-3.0. Don't
  embed large excerpts in a permissively licensed deliverable; cite the
  upstream link instead.
- **`apple-oss-distributions`** ships APSL-2.0 source. Quoting small
  excerpts under fair use is fine; vendoring entire trees has license
  obligations.
- **Avoid relying on private APIs in shipped code** that you intend to
  submit to the App Store — Apple will reject. Headers are for
  *understanding*, not redistribution.

## Where in the pipeline

Phase 3 (analyse structure) and Phase 8 (deep binary reversing). The
moment you see a `PrivateFrameworks/...` entry in `otool -L`, this is the
document to consult.

## See also

- `references/macho-internals.md` — `otool -L` and load commands
- `references/ipc-mechanisms.md` — Mach service names like
  `com.apple.lockdown.host`
- `references/xnu-mach-iokit-primer.md` — when private framework calls
  cross into the kernel
