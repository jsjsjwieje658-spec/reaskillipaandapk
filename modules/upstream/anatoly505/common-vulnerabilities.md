# Common iOS application vulnerability classes

Catalogued from real-world bug bounty research and security audits. For each
class: how it looks in source, how it looks in a binary, the static
detection pattern, and the dynamic confirmation step. Use this as a
checklist after Phase 5 (API extraction) and before Phase 7 (deep secret
scan).

> Classes here are derived from the open ivRodriguezCA/RE-iOS-Apps course
> (MIT-licensed). Detection patterns generalised for any app.

## 1. Custom URL scheme injection

**What** Apps register URL schemes (`myapp://...`) via `Info.plist
CFBundleURLTypes`. Anything that arrives in `application:openURL:options:`
or `scene:openURLContexts:` is **untrusted input**, but is frequently
treated as a trusted command channel.

**Detect (static):**

```bash
plutil -p Payload/MyApp.app/Info.plist | grep -A3 CFBundleURLSchemes
rg -n 'application:openURL:|scene\(_:openURLContexts:|application\(_:open:options:' class-dump/
```

In the disassembly, look at the implementation. Any of these is a smell:

- Loading `r1 = url.host` / `url.path` / `url.query` directly into:
  - a `WKWebView` / `UIWebView` `loadHTMLString:baseURL:` /
    `loadRequest:` / `evaluateJavaScript:`
  - an `NSURLRequest` whose URL is built by string-concatenation
  - an SQL query
  - file-system path operations (`stringByAppendingPathComponent:`,
    `URL(fileURLWithPath:)`)
- A direct `objc_msgSend` of a selector named after a string parsed from
  the URL (deep-link-as-RPC anti-pattern).

**Confirm (dynamic):** `xcrun simctl openurl booted 'myapp://news/<payload>'` on the simulator, or open the URL from Mobile Safari on a real device.

**Common payloads:**
- `myapp://news/<html-with-<script>...>` — XSS in WebView
- `myapp://open?url=https://attacker.example/...` — open-redirect
- `myapp://exec?cmd=rm`

## 2. WebView script-injection / local-file exfiltration

**What** Once an attacker can inject HTML/JS into a `WKWebView`, the
`baseURL` determines what files the JS can read. If the base URL is
`file:///.../Documents/`, JavaScript can `XMLHttpRequest('sqlite.db')` and
exfiltrate it.

**Detect:**

```bash
rg -nE 'loadHTMLString:|loadHTMLString\(|loadFileURL\(' class-dump/
rg -nE '(WKWebViewConfiguration|WKPreferences).*javaScriptEnabled' class-dump/
rg -nE 'allowFileAccess|allowFileAccessFromFileURLs|allowUniversalAccessFromFileURLs' class-dump/
```

Look for any path where attacker-controlled HTML reaches `loadHTMLString:`
without an HTTP(S) `baseURL`.

**Confirm (dynamic):** craft an HTML payload that does
`new XMLHttpRequest(); xhr.open('GET', './sqlcipher.db'); ... xhr.send()`,
POST the result somewhere you control. Burp Collaborator works well.

## 3. Hardcoded crypto keys / secrets in the bundle

**What** Developers ship config files into the App Bundle (it's "shipped
to the user") not realising the user is now the attacker. Anything inside
the IPA is plaintext after one decryption pass.

**Where to look:**

| File pattern                                           | What you'll find                          |
|--------------------------------------------------------|-------------------------------------------|
| `Info.plist`                                            | `SQLCIPHER_KEY`, API base URLs, env flags |
| `*-firebase-adminsdk-*.json`                           | **Firebase service-account private key**  |
| `GoogleService-Info.plist`                             | Firebase web client config (often safe-ish) but check for `current_key` |
| `*-info.plist`, `Settings.bundle/Root.plist`           | Custom config keys                        |
| `Frameworks/*/Info.plist`                              | SDK versions (for CVE matching)           |
| `*.cer`, `*.p12`, `*.key`, `*.pem`, `*.crt`            | Certificates / private keys for pinning or auth |
| `*.mobileconfig`, `*.mobileprovision`                  | Profiles, embedded entitlements           |
| `embedded.mobileprovision`                             | Real entitlements + dev team identity     |
| `*.json`, `*.yml`, `*.toml`                            | Anything goes                             |

Use Phase 7 (`deep-secret-scan.sh`) for the heavy regex pass. This list is
the manual triage shortlist.

## 4. Weak / disabled TLS

**What** ATS (App Transport Security) blocks plain HTTP and weak TLS by
default. Disabling it widens MitM exposure.

```bash
plutil -p Payload/MyApp.app/Info.plist | grep -A20 NSAppTransportSecurity
```

Bad smells:

- `NSAllowsArbitraryLoads = true`
- `NSExceptionDomains.<host>.NSExceptionAllowsInsecureHTTPLoads = true`
- `NSExceptionDomains.<host>.NSExceptionMinimumTLSVersion = TLSv1.0`

Cross-reference with bundled SDKs — older `AFNetworking` (< 2.5.2),
`Alamofire` < 4.7.x, `OkHttp`-style ports, etc., have known cert-validation
CVEs (e.g. CVE-2015-1949 for AFNetworking 2.5.0–2.5.1). Phase 9
(`detect-sdks.sh --check-cves`) automates the SDK→CVE mapping.

**Confirm (dynamic):** bettercap or `mitmproxy` ARP-spoof / DNS-spoof,
serve a fake cert. If the app accepts: vulnerable.

## 5. Missing certificate pinning

**What** Even with strict ATS, an attacker who installs a custom CA on the
device (or controls the network with one) can MitM unpinned apps. Pinning
shifts trust from "any CA in the system store" to "one specific cert / pub
key".

**Detect:**

```bash
rg -nE 'pinned|pinningPolicy|AFSecurityPolicy|TrustKit|SSLPinningMode|publicKeyHashes|serverTrustPolicy' class-dump/
```

If you find none of these patterns, pinning is almost certainly not in
use. Some apps also pin via raw `SecTrustEvaluateWithError` callbacks —
look for `URLSession:didReceiveChallenge:` overrides that don't simply
call `disposition(.performDefaultHandling, nil)`.

**Confirm:** install a CA + proxy on the device, see whether HTTPS calls
succeed. If yes, pinning is absent or broken.

## 6. Client-side feature gating

**What** "Premium" features guarded by an `if isProVersion` check that
reads from `NSUserDefaults`, the bundle `Info.plist`, or a local file.
Trivially bypassable.

**Detect:**

```bash
rg -nE 'isProVersion|isPremium|hasSubscription|isAdmin|debugMode|stagingEnv' class-dump/
rg -nE 'standardUserDefaults.*boolForKey:|UserDefaults.*\.bool\(forKey:' class-dump/
```

**Confirm (dynamic) — Frida one-liner:**

```javascript
const ud = ObjC.classes.NSUserDefaults.standardUserDefaults();
ud.setBool_forKey_(true, 'isProVersion');
```

…or set it from Cycript, or patch the binary (`mov w0, #1; ret` on the
getter).

## 7. Jailbreak detection bypass surface

Apps that detect jailbreak typically:

- Read paths that exist on JB devices (`/Applications/Cydia.app`,
  `/usr/sbin/sshd`, `/var/lib/apt`, `/etc/apt`, `/private/var/stash`,
  `/private/var/lib/cydia`, `/private/var/mobile/Library/SBSettings/Themes`)
- `fork()` then check `errno`
- Open `/private/jailbreak.txt` for write
- Read `/bin/bash`, `/usr/sbin/sshd`
- `dyld_get_image_name()` looking for `MobileSubstrate`,
  `SubstrateLoader`, `frida-gum`, `cynject`
- `task_for_pid(0)` returning `KERN_SUCCESS`
- Test url scheme `cydia://`

Detection is easy; the value lies in finding the **return surface** so it
can be patched / hooked. See `binary-patching.md` and
`dynamic-instrumentation.md` for the bypass.

## 8. Insecure local storage

| Storage                       | Default behaviour                | Watch out for                                                |
|-------------------------------|----------------------------------|--------------------------------------------------------------|
| `NSUserDefaults`              | Plaintext plist in `Library/Preferences/` | Auth tokens, PII                                          |
| `Documents/`                  | Backed up to iCloud / iTunes     | Anything sensitive that shouldn't leave the device           |
| Core Data (SQLite under hood) | Plaintext SQLite                  | Credentials, message content                                 |
| Keychain                      | Encrypted                         | But check `kSecAttrAccessible` — `…AlwaysThisDeviceOnly` is good; `…Always` is bad (deprecated)|
| `tmp/`                        | Not backed up                    | Tokens persisted "temporarily" forever                       |

**Detect:**

```bash
rg -nE 'standardUserDefaults|UserDefaults\.standard|kSecAttrAccessibleAlways[^TD]' class-dump/
rg -nE 'NSSearchPathForDirectoriesInDomains.*0x9' reversing/   # Documents dir hardcoded
```

CoreData models (`*.mom`, `*.momd`) decompile with [`momdec`](https://github.com/atomicbird/momdec) into `xcdatamodel` to read the schema.

## 9. Logging of sensitive data

`NSLog`, `os_log`, `print(...)`, `Logger.default.log(...)` can leak secrets
to the system log (visible to anyone with a Mac and `Console.app`).

```bash
rg -nE 'NSLog\(|os_log_(debug|info|error|fault)|print\(|Logger.*\.log\(|debugPrint\(' class-dump/
```

Inspect the format strings — anything containing `%@` near "token", "key",
"password", "auth", "credit", "ssn" deserves attention.

## 10. Pasteboard snooping

`UIPasteboard.general.string` is read on every cold launch by some apps to
"helpfully" capture phone numbers / URLs / OTP codes the user copied
elsewhere. Apple now warns the user, but old code paths persist.

```bash
rg -n 'UIPasteboard|generalPasteboard' class-dump/
```

## 11. Insecure deep-link / Universal Link handling

Universal Links validate domain ownership via
`apple-app-site-association`. Custom schemes do not. Look at:

- The list of associated domains in `embedded.mobileprovision`:
  `com.apple.developer.associated-domains`
- The handler `application:continueUserActivity:restorationHandler:`
- `scene:continueUserActivity:`

Same pitfalls as URL schemes: parsing `userActivity.webpageURL` and
treating its components as trusted commands.

## 12. Outdated third-party SDKs (CVEs)

Phase 9 enumerates the SDK list with `detect-sdks.sh --check-cves`. Pay
particular attention to:

- AFNetworking 2.5.0 / 2.5.1 (CVE-2015-1949, MitM)
- AFNetworking ≤ 2.5.2 SSL host-verification regression
- `Alamofire` < 4.0 (TLS bypass surfaces in older releases)
- `Realm` pre-10.x / `realm-cocoa` older with file format issues
- `Firebase` < 6.x (multiple)
- `JSPatch` (fully blocked by Apple but still found in some old builds —
  remote code execution by design)
- `Kony`, `Cordova`, `Ionic` shells (surface area = entire web stack)

## Reporting template

For each finding:

```markdown
### [SEVERITY] <Class name>
- **Class**: e.g. `URL Scheme Injection — XSS in WKWebView`
- **Location (static)**: `path/to/file.h:line` or `<address>` in `<Class.method>`
- **Trigger**: `myapp://news/<encoded payload>`
- **Impact**: arbitrary JS in WebView with file:// base → local file read
- **Confidence**: High / Medium / Low (based on dynamic confirmation)
- **Reproduction**: …
- **Suggested fix**: validate / encode / use HTTPS baseURL / drop the feature
```

## See also

- `api-extraction-patterns.md` — found endpoints feed into vuln triage
- `dynamic-instrumentation.md` — confirm with Frida / Cycript
- `binary-patching.md` — bypass / fix locally for testing
- `cloud-secrets-patterns.md` — Phase 7 deep secret scan
