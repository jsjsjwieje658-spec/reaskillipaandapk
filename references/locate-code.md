# Locating the Code Behind a Feature (both platforms)

REA Phase 4 in depth. Goal: given "make X do Y", produce a
`PATCH-PLAN.md` row: *file → function → line/offset → current logic →
intended change → risk*.

## The ladder (cheapest rung first)

### Rung 1 — User-visible string → code

The UI text of the feature is the strongest anchor.

```bash
# ANDROID
grep -rn "Go Premium" work/apk-src/res/values/strings.xml
# → name="premium_cta" (0x7f110042 — resolve via aapt or grep smali for the id)
grep -rn "0x7f110042" work/apk-src/smali*/ | head
# or search the literal in smali (hardcoded strings bypass resources):
grep -rn "Go Premium" work/apk-src/smali*/ | head

# iOS
grep -rn "Go Premium" work/ipa/Payload/MyApp.app/ | head
grep -rn "Go Premium" work/class-dump.txt     # unlikely (headers lack strings)
# binary strings + xrefs:
strings -a "$BIN" | grep -n "Go Premium"
r2 -qc '/ Go Premium; axt @ hit*' "$BIN"
```

From the referencing method, read upward: who calls it? That's your entry.

### Rung 2 — Semantic names

```bash
# jadx output / class-dump
grep -rniE "license|premium|subscription|entitlement|isPro|unlock" work/jadx/sources/ | head -50
grep -niE "license|premium|verify|integrity|attest" work/class-dump.txt | head -50

# Android smali (method sigs)
grep -rn "\.method.*[Vv]erif" work/apk-src/smali*/ | head -30
grep -rn "\.method.*is[A-Z]" work/apk-src/smali*/ | grep -iE "pro|valid|licen" | head
```

Signature patterns by feature type:

| Feature | Typical names |
|---|---|
| Paid gate | `isPro`, `hasSubscription`, `isPremium`, `canAccess`, `entitlement` |
| Integrity | `verifySignature`, `checkIntegrity`, `validate`, `assertNotTampered` |
| Root/JB detect | `isRooted`, `isJailbroken`, `isDeviceCompromised` |
| Network | `*Api`, `*Service`, `*Client`, `*Repository`, `*Manager` |
| Feature toggle | `*FeatureFlag`, `*Experiment`, `*Config` |

### Rung 3 — Call-flow tracing

Start at the entry point and walk to the effect, recording each hop:

**iOS:** `application(_:didFinishLaunchingWithOptions:)` / `@main App`
→ `viewDidLoad` → `@IBAction`/button target → ViewModel/Presenter →
Repository/Service → API client → URLSession/Alamofire/Moya.
DI containers (Swinject), singletons (`shared`, `.default`, `.instance`)
reveal where services are built.

**Android:** launcher `Activity.onCreate` → click listener
(`setOnClickListener` / ViewBinding) → ViewModel method → Repository →
Retrofit interface / OkHttp call.
Grep route: `startActivity`, `setOnClickListener`, `@OnClick`,
`viewModel.` usage sites.

Keep the chain as evidence: `A.java:120 → B.kt:44 → C.smali:810`.

### Rung 4 — Native layer (`.so` / Mach-O)

When Java/ObjC only forwards to native:

```bash
# Android: find JNI bridges
grep -rn "native " work/jadx/sources/ | head         # Java native decls
grep -rn "\.method.*native" work/apk-src/smali*/ | head
# then inside the .so:
r2 -A lib/arm64-v8a/libnative.so -qc 'iz~keyword; axt @ str.keyword'

# iOS: symbol restore → Ghidra/radare2
restore-symbol "$BIN" -o "$BIN.sym"
analyzeHeadless . out -postScript FindSecrets.java     # Ghidra headless
r2 -A "$BIN" -qc 'iz~license; axt @ str.license'
```

If symbols are stripped and strings are obfuscated: find the *decryption*
routine first (string refs near a XOR loop), decrypt strings, re-anchor.

### Rung 5 — Runtime confirmation (Frida)

Static ambiguity → dynamic truth. Two canonical needs:

1. **Is this method the gate?** Hook and log/force it:
```javascript
// Android
Java.perform(() => {
  const L = Java.use('com.app.License');
  L.check.overload('java.lang.String').implementation = function (s) {
    console.log('check(' + s + ') called from:\n' + Java.use('java.lang.Exception').$new().getStackTrace());
    return true;                 // force pass (lab only)
  };
});
// iOS
ObjC.classes['License'].check.implementation = new NativeCallback(function (s) {
  console.log('check called');
  return 1;                      // force pass
}, 'int', ['pointer']);
```
2. **What does it actually send/return?** `hook-urlsession` /
   OkHttp interceptor logging, `hook-crypto` for key material.

Stack traces from the hook tell you the *caller chain* — instant Rung 3.

### Rung 6 — Network side (when feature talks to a server)

```bash
mitmproxy -p 8080            # + device proxy / system CA (Android 7+: system store)
frida -U -f com.app -l ssl-unpinning.js
```
If the toggle is server-enforced, the client patch alone won't stick —
report that honestly (see SKILL Phase 11).

## Deliverable format

```markdown
### Feature: <name>
- **User-visible anchor**: "<string>" → res id / string offset
- **Entry**: com.app.MainActivity.onCreate (MainActivity.kt:41)
- **Chain**: MainActivity → PaywallViewModel.check → LicenseManager.verify → (native) libgate.so:0x1a40
- **Gate point**: LicenseManager.verify returns Z — currently `const/4 v0, 0x0; return v0`
- **Planned patch**: smali `0x0 → 0x1` at work/src/smali/com/app/LicenseManager.smali:112
- **Risk**: callers cache the result → may also need cache invalidation or patch at caller
- **Runtime evidence**: frida hook log (attached)
```
