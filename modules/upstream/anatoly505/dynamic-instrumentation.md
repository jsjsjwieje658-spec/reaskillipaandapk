# Dynamic instrumentation — Frida, Cycript, LLDB

Static analysis tells you what *might* happen; dynamic instrumentation tells
you what *actually* happens. Three tools matter on iOS:

- **Frida** — modern, scriptable, cross-platform
- **Cycript** — interactive Objective-C / JavaScript hybrid REPL (legacy but
  still powerful for ObjC apps)
- **LLDB + debugserver** — full-fidelity debugging, breakpoints, register
  inspection

All require either a jailbroken device, a sideloaded build with
`FridaGadget.dylib` injected, or a Corellium / virtual device.

## Frida

### Install (host)

```bash
pip install frida-tools             # CLI: frida, frida-ps, frida-trace, frida-ls-devices
```

### Install (device — jailbroken)

In Cydia / Sileo / Zebra:

```
Sources → https://build.frida.re
Search → frida → install
```

Verify:

```bash
iproxy 2222:22 &
ssh -p 2222 root@localhost
ps aux | grep frida-server         # should be running
exit
frida-ps -U                         # list device processes from host
```

### Sideloaded (no jailbreak): FridaGadget

Inject `FridaGadget.dylib` into the IPA and re-sign:

```bash
unzip MyApp.ipa -d unpacked
cp FridaGadget.dylib unpacked/Payload/MyApp.app/Frameworks/
insert_dylib --strip-codesig --inplace \
    '@executable_path/Frameworks/FridaGadget.dylib' \
    unpacked/Payload/MyApp.app/MyApp
zip -qry MyApp-frida.ipa unpacked/Payload
# resign with Sideloadly / Cydia Impactor / your dev cert
```

Then use `frida -U Gadget` instead of the bundle id.

### The fast path: `frida-trace`

Auto-generate JS stub handlers for any matching function and tail-watch them.

```bash
frida-trace -U -n MyApp -m '*[* sign*]'              # ObjC class methods matching sign*
frida-trace -U -n MyApp -i '*lockdown*'              # C functions
frida-trace -U -n MyApp -m '*[NSURLRequest *]'       # all NSURLRequest methods
```

Generated handlers live under `__handlers__/` — edit them to add custom
logging or to alter return values via `retval.replace(...)`.

### Common patterns

#### Override a method's return value

```javascript
// Force [Utils isJailbroken] to return NO
const Utils = ObjC.classes.Utils;
Interceptor.attach(Utils['+ isJailbroken'].implementation, {
    onLeave(retval) {
        retval.replace(ptr('0x0'));
    }
});
```

#### Walk live instances of a class

```javascript
ObjC.choose(ObjC.classes.UIAlertController, {
    onMatch(alert) {
        console.log('[+] alert:', alert);
        alert.dismissViewControllerAnimated_completion_(true, NULL);
        return 'stop';
    },
    onComplete() { console.log('done'); }
});
```

#### Replace an implementation entirely

```javascript
const orig = ObjC.classes.Wallet['- balance'].implementation;
ObjC.classes.Wallet['- balance'].implementation = ObjC.implement(
    ObjC.classes.Wallet['- balance'],
    function (handle, sel) {
        return 1_000_000;
    });
```

#### Intercept a C export

```javascript
Interceptor.attach(Module.findExportByName(null, 'SecKeyRawSign'), {
    onEnter(args) { console.log('[SecKeyRawSign] padding=', args[1].toInt32()); },
    onLeave(retval) { console.log('[SecKeyRawSign] →', retval.toInt32()); }
});
```

#### Read / write process memory

```javascript
const ptr0 = Module.findExportByName(null, '_dyld_get_image_name');
console.log(Memory.readCString(ptr0));
Memory.writeByteArray(addr, [0x90, 0x90, 0x90, 0x90]);   // small in-place patch
```

#### Stalker (instruction-level tracing)

```javascript
Stalker.follow(Process.getCurrentThreadId(), {
    events: { call: true, ret: false, exec: false },
    onCallSummary(summary) {
        for (const t in summary) console.log(t, summary[t]);
    }
});
```

### Saving state

Run a script attached to a process:

```bash
frida -U -l hooks.js -n MyApp                  # interactive
frida -U -l hooks.js --no-pause -f com.example.MyApp   # spawn fresh
frida-trace -U -l hooks.js -n MyApp           # combine trace + custom JS
```

## Cycript (Objective-C REPL)

Old but still excellent for poking at running ObjC apps.

### Attach

On a jailbroken device:

```bash
ssh root@iphone
cycript -p MyApp
# or
cycript -p $(pgrep MyApp)
```

Or via `bfinject`:

```bash
bash bfinject -P MyApp -L cycript
# pop up tells you which port; on host:
cycript -r <device-ip>:1337
```

### Useful incantations

```javascript
choose(UIAlertController)                       // all live instances
var alert = choose(UIAlertController)[0]
[alert dismissViewControllerAnimated:YES completion:nil]

// Replace a class method
Utils.constructor.prototype['isJailbroken'] = function () { return NO; }
[Utils isJailbroken]                            // → NO

// Replace an instance method
Wallet.prototype['balance'] = function () { return 1000000; }

// Build and present a fresh view controller
var sb = [UIStoryboard storyboardWithName:@"Main" bundle:[NSBundle mainBundle]]
var vc = [sb instantiateViewControllerWithIdentifier:@"InitialViewController"]
var nav = [[UINavigationController alloc] initWithRootViewController:vc]
var app = [UIApplication sharedApplication]
app.delegate.window.rootViewController = nav
```

## LLDB + debugserver

Full debugger. Slower to set up than Frida but unbeatable for register-level
work, watchpoints, and following code paths through Apple frameworks.

### Setup (jailbroken device)

1. Install `debugserver` from Cydia (`com.bigboss.debugserver`) or copy from
   Xcode (`Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/DeviceSupport/<ver>/DeveloperDiskImage.dmg`).
2. Sign it with `task_for_pid-allow` entitlement using `ldid -S<ents>.xml`.
3. Forward its port over USB:

```bash
iproxy 1234:1234 &
```

### Attach to a running app

On device:

```bash
debugserver *:1234 -a "MyApp"
```

On host:

```bash
lldb
(lldb) platform select remote-ios
(lldb) process connect connect://localhost:1234
(lldb) image list -o -f         # base address of every loaded image
(lldb) br set -n '-[Foo bar:]'
(lldb) c
```

### Spawn-and-attach

```bash
debugserver *:1234 /var/containers/Bundle/Application/<UUID>/MyApp.app/MyApp
```

### Useful commands

```text
br set -a 0x100123abc                   # break at address (slide-aware)
br set -n -[ClassName method:]
br set -r 'pattern'                     # regex on symbol
register read x0 x1 x2                  # read args
po (id)$x0                              # Objective-C print object
mem read -fc -s4 -c64 $sp               # 64 bytes of stack
expression -- (void)NSLog(@"hi")        # call into the runtime
disassemble -p                          # disasm at current PC
thread step-inst                        # single instruction step
image lookup -a 0x...                   # symbolicate an address
```

## When to use what

| Task                                    | Tool                |
|-----------------------------------------|---------------------|
| Hook one Objective-C method, log args   | **Frida**           |
| Bulk trace a whole subsystem            | **frida-trace**     |
| One-off "what does this UIAlert do?"    | **Cycript**         |
| Find the value of `r3` at a crash       | **LLDB**            |
| Step through Apple framework internals  | **LLDB**            |
| Sniff XPC traffic                       | **xpcspy** (Frida)  |
| Hook before app finishes initial setup  | `frida -f` (spawn)  |
| Persist a hook across launches          | Frida CodeShare /   |
|                                         | tweak via Theos     |

## See also

- `decryption-workflow.md` — pre-step for App Store apps
- `binary-patching.md` — when an in-memory hook isn't enough
- `ipc-mechanisms.md` — XPC / Mach IPC sniffing
- `common-vulnerabilities.md` — what to hook for what bugs
