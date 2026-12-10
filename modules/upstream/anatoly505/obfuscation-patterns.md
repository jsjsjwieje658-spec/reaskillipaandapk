# Obfuscation patterns commonly seen in iOS apps

Obfuscation makes the binary harder to reverse but rarely makes the app
*safer* — most schemes are detectable from a small set of fingerprints, and
once detected you can usually neutralise them. This document covers the
patterns that turn up in real production iOS apps.

## 1. Symbol stripping

The mildest. `strip(1)` removes local symbol names and debug info; the
linker drops everything not exported. After stripping, function names look
like `sub_1000123ab`.

**Detect:**

```bash
nm -arch arm64 <macho> | wc -l                       # very low count
ipsw macho info <macho> | grep -i symbol             # mostly external
```

**Neutralise:** rely on:
- `__objc_classname`, `__objc_methname` → ObjC classes / selectors survive stripping
- `__swift5_reflstr` → Swift field names survive
- `__cstring` and `__cfstring` → all string literals
- Apple framework imports (`_CC_MD5`, `_SecKeyCreate*`, `_objc_msgSend`) →
  always present
- `class-dump` of an unstripped early build (sometimes shipped accidentally
  in a TestFlight)

## 2. Objective-C method swizzling

**What** Replacing one method's IMP with another's at runtime via the
Objective-C runtime. Common in legitimate code (analytics, logging,
crash reporting); also used by malware and obfuscators to redirect
behaviour without changing the original method.

**Fingerprints (symbols / imports):**

```text
method_exchangeImplementations
class_getInstanceMethod
class_getClassMethod
method_setImplementation
class_replaceMethod
method_getImplementation
```

**Detect (static):**

```bash
nm -arch arm64 <macho> | grep -E 'method_exchangeImplementations|class_(get|replace)Method|method_setImplementation'
ipsw macho info <macho> | grep -E 'method_exchange|class_replaceMethod'
```

Also use the Ghidra script
`${IOS_RE_SKILL_ROOT}/scripts/ghidra/SwizzlingDetector.py` (adapted from
LaurieWired/iOS_Reverse_Engineering, MIT-licensed) — it locates every
swizzling-API stub and lists every call site.

**Detect (dynamic):**

```javascript
// Frida: log every method swap as it happens
['method_exchangeImplementations',
 'method_setImplementation',
 'class_replaceMethod'].forEach(fn => {
    const ptr = Module.findExportByName(null, fn);
    if (ptr) Interceptor.attach(ptr, { onEnter(args) {
        console.log('[swizzle]', fn, args[0], args[1]);
    }});
});
```

## 3. Control-flow flattening (CFF)

**What** A compile-time transformation (LLVM-Obfuscator, Hikari,
Snake-Obfuscator) that breaks straight-line code into a state machine
driven by an opaque `switch (state)` dispatcher. The result: every basic
block looks the same; the original control flow is hidden in the state
variable updates.

**Fingerprints (Ghidra / Hopper):**

- A function with one giant `while (true) { switch (state) { ... } }`
  loop in the decompiled view.
- Many basic blocks all jumping back to the same dispatcher block.
- "State" stored in one local variable that gets repeatedly compared
  against constants like `0x6f1c2384`, `0x9bd58e10`, …
- The control-flow graph in IDA / Ghidra looks like a hub-and-spoke wheel.

**Neutralise:**
- Symbolic execution (angr, Triton, Manticore) can often re-recover the
  original CFG.
- Pattern-matching de-obfuscators exist for Hikari / OLLVM
  ([`pyhidra`](https://github.com/dragonfly-oss) plugins, IDA Sark, …).
- Ignore the control flow; trace the **data flow** of inputs to outputs
  with Frida / Stalker.

## 4. String encryption

**What** Sensitive strings (URLs, keys, error messages) are XOR-encoded /
RC4-encoded / AES-encoded and decrypted at runtime by a small helper
function.

**Fingerprints:**

- A function that returns a `char*` and is called everywhere with no
  arguments or with a small index argument.
- `__cstring` lacks the strings you would expect (no plain `https://...`
  or class names).
- A run-time decrypt routine touches `mmap`, `mprotect`, or simply XORs
  bytes against a key in `__data`.
- Heavy use of `objc_msgSend` to selectors built dynamically via
  `sel_registerName(decrypt(...))`.

**Detect:**

```bash
strings -a <macho> | wc -l                           # extremely low?
ipsw macho strings <macho> | head                    # ditto
rg -n 'sel_registerName|sel_getName' class-dump/     # dynamic selectors
```

**Neutralise:**

- Find the decrypt routine, hook it with Frida, log every (input, output)
  pair, then dump a string table.

```javascript
const decrypt = Module.findExportByName(null, '_decryptString');   // or its address
Interceptor.attach(decrypt, {
    onLeave(retval) {
        try { console.log('[str]', retval.readCString()); } catch (e) {}
    }
});
```

- For XOR with a known short key, recover the key from a known-plaintext
  pair (e.g. an `https://` URL prefix).

## 5. Anti-debugging / anti-tampering frameworks

### IOSSecuritySuite (open source, popular)

A Swift suite of checks bundled into many production apps. Detects
jailbreak, debugger, simulator, hooks (Frida / Cycript / Substrate), reverse
engineering tools, etc.

**Fingerprints:**

```bash
strings -a <macho> | grep -E 'IOSSecuritySuite|amIDebugged|amIJailbroken|amIRunningInEmulator|amIReverseEngineered|amIProxied'
```

Or look for the `IOSSecuritySuite` framework in `Frameworks/`.

**Neutralise:** hook each `amI*` to return `false`:

```javascript
['amIJailbroken', 'amIDebugged', 'amIReverseEngineered',
 'amIRunningInEmulator', 'amIProxied'].forEach(name => {
    const m = ObjC.classes.IOSSecuritySuite['+ ' + name];
    if (m) Interceptor.attach(m.implementation, {
        onLeave(rv) { rv.replace(ptr('0x0')); }
    });
});
```

### `ptrace`-based anti-debug

```text
ptrace(PT_DENY_ATTACH, 0, 0, 0);                 // classic, called via syscall(26, ...)
syscall(26, 31, 0, 0);                           // PT_DENY_ATTACH = 31
sysctl(... KERN_PROC_PID ...) → P_TRACED bit     // check
task_get_exception_ports(...)                     // check exception ports diverted
```

**Detect:**

```bash
nm -arch arm64 <macho> | grep -E '_ptrace|_syscall|_sysctl|_task_get_exception_ports'
```

**Neutralise:** Frida's `Interceptor.replace` returning success, or LLDB
breakpoint + `expression $x0 = 0; thread step-out`.

### Function-pointer scrambling / PAC

On `arm64e` (A12+), Apple uses Pointer Authentication (PAC). Function
pointers are signed; an attacker can't trivially substitute them. Tools
like Frida `arm64e` builds handle this transparently — but recognise the
`paciaz`, `autiaz`, `braa` / `blraa` instructions in disassembly.

## 6. Method dispatch indirection

Classes that wrap every call through a generic `forwardInvocation:` /
`methodSignatureForSelector:` pair. Lets the developer route messages
based on selector strings at runtime — and lets them encrypt the
selectors. Reverse by hooking `forwardInvocation:`:

```javascript
Interceptor.attach(ObjC.classes.MyClass['- forwardInvocation:'].implementation, {
    onEnter(args) {
        const inv = new ObjC.Object(args[2]);
        console.log('[fwd]', inv.selector().toString());
    }
});
```

## 7. Code transformations: opaque predicates, dead-code insertion

Inserts always-true / always-false predicates and never-reached code blocks
to confuse decompilers. Compiler optimisers usually leave fingerprints:

- Long sequences of `csel`, `cset`, `csinc` operating on values derived
  from constants.
- Functions that compute hashes / checksums and compare against a constant
  to gate execution.

**Neutralise:** symbolic execution; or simply hook past them via Frida and
patch with `nop`.

## 8. Re-packaging detectors (integrity checks)

Apps that compute a SHA over their own `__TEXT` or over the embedded
provisioning profile and refuse to run if it doesn't match.

**Fingerprints:**

```bash
nm -arch arm64 <macho> | grep -E '_CC_SHA(1|256)|_SecCodeCheckValidity|_dyld_get_image_header'
```

**Detect dynamically:**

```javascript
['CC_SHA1', 'CC_SHA256'].forEach(name => {
    const ptr = Module.findExportByName(null, name);
    if (ptr) Interceptor.attach(ptr, { onEnter(args) {
        console.log('[hash]', name, 'len=', args[1].toInt32());
    }});
});
```

## See also

- `anti-tampering-patterns.md` — broader catalogue scored by Phase 10
- `dynamic-instrumentation.md` — bypass via Frida hooks
- `binary-patching.md` — bypass via static patch
- `swift-reversing.md` — Swift-specific obfuscations
