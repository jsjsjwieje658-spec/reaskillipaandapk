# iOS Inter-Process Communication (IPC) — what to look for

Most non-trivial iOS code talks to other processes: system daemons, app
extensions, sibling apps, helper helpers. Recognising the IPC primitives is
core to understanding what a binary does and to finding cross-boundary
attack surfaces.

## The IPC stack

```
┌────────────────────────────────────────────────────────────┐
│  NSDistributedNotificationCenter (rare on iOS)            │
│  CFMessagePort                                              │
│  XPC (libxpc, NSXPCConnection)         ← high-level today  │
│  MIG (Mach Interface Generator)         ← Apple frameworks │
│  Mach IPC (mach_msg_*, mach_port_*)     ← lowest level     │
└────────────────────────────────────────────────────────────┘
```

App-to-app IPC is mostly limited to URL schemes, Universal Links, the system
pasteboard, App Groups (shared Keychain / shared file containers), and Push.
Most "real" IPC is to system daemons over XPC / MIG.

## Mach IPC

The lowest level. Every iOS process has a Mach task port; messages are sent
between Mach ports with `mach_msg`.

Symbols to grep:

```text
mach_msg               mach_port_allocate            bootstrap_look_up
mach_msg_send          mach_port_insert_right        bootstrap_check_in
mach_msg_receive       mach_port_deallocate
```

You will rarely see raw `mach_msg` in a third-party app — but you will see it
in jailbreak detection, anti-debug, exploit code, and Apple frameworks.

## MIG (Mach Interface Generator)

MIG generates client / server stubs that wrap `mach_msg` so callers can
"just call a function". Apple uses MIG everywhere — `lockdownd`, `amfid`,
`tccd`, `installd`, `securityd`, `mediaserverd`, etc.

The fingerprint:

- Constant tables in `__DATA.__const` (or `__DATA_CONST.__const`)
- Stub functions whose names start with the subsystem name and end with a
  routine number

Find MIG subsystems in a Mach-O:

```bash
jtool2 -d __DATA.__const <macho> | grep -i MIG
ipsw macho info <macho> --string-tables | grep -i mig
```

You'll see lines like:

```
MIG subsystem 'com.apple.AFCConnection.Server' base 0x12340 routines 12
```

…which means the binary speaks 12 routines of that MIG subsystem. Cross-
reference the routine numbers against open-source headers (`afcMIG.defs`,
etc.) to know what each call does.

## XPC

XPC is the high-level Apple-supported IPC. Two flavours:

1. **C / libxpc API** — `xpc_connection_create_mach_service`,
   `xpc_dictionary_create`, `xpc_dictionary_set_string`,
   `xpc_connection_send_message`, `xpc_connection_set_event_handler`.
2. **Objective-C `NSXPCConnection`** — typed remote objects via protocols.

Recognise an XPC service from outside:

- The bundle has a `XPCServices/Foo.xpc/Contents/Info.plist` directory with
  `CFBundlePackageType = XPC!`.
- The hosting binary uses `xpc_connection_create_mach_service` with a
  service name (a plain string visible via `strings`) and the flag
  `XPC_CONNECTION_MACH_SERVICE_LISTENER (1 << 0)` if it's the listener side.

Recognise NSXPCConnection client / server:

```text
[NSXPCConnection initWithServiceName:]
[NSXPCConnection initWithMachServiceName:options:]
[NSXPCInterface interfaceWithProtocol:]
[NSXPCConnection setExportedInterface:]
[NSXPCConnection setRemoteObjectInterface:]
[NSXPCConnection resume]
[xpc_connection_set_event_handler:]
```

The Protocol passed to `interfaceWithProtocol:` defines the wire schema —
recover it from `class-dump` output.

### Tracing XPC at runtime

[`xpcspy`](https://github.com/hot3eed/xpcspy) is a Frida-based tool that
intercepts `xpc_connection_send_message` and pretty-prints the dictionaries:

```bash
pip install xpcspy
xpcspy -U -n MyApp -t '*' -r        # all XPC, two-way
xpcspy -U -n MyApp -t '*' -i com.apple.lockdown.host
```

## NSXPCConnection from a Frida script

```javascript
const NSXPCConnection = ObjC.classes.NSXPCConnection;
Interceptor.attach(NSXPCConnection['- initWithMachServiceName:options:'].implementation, {
    onEnter(args) {
        console.log('[xpc] connect →', new ObjC.Object(args[2]).toString());
    }
});
```

## CFMessagePort (rarely used today)

Low-cost named-port IPC. Symbols: `CFMessagePortCreateLocal`,
`CFMessagePortCreateRemote`, `CFMessagePortSendRequest`. If you find them in
a modern binary, look closely — it's an unusual choice.

## Notifications and `notify_post`

Apple's lightweight, name-only IPC. Two layers:

- `notify_post(name)` / `notify_register_dispatch(name, ...)`  — Darwin notification API
- `[NSNotificationCenter defaultCenter] postNotificationName:object:userInfo:` — in-process by default

Apps and daemons use `notify_post` to signal each other ("settings changed",
"bag updated"). Strings that look like reverse-DNS plus a verb
(`com.apple.accessibility.defaultrouteforcall`) are a giveaway.

Observe live with a dynamic tracer — historically `LibNotifyWatch` (limneos),
today a small Frida script:

```javascript
Interceptor.attach(Module.findExportByName(null, 'notify_post'), {
    onEnter(args) {
        console.log('[notify_post]', args[0].readCString());
    }
});
```

## App-to-app surface (third-party apps)

Limited intentionally; this is also where most third-party app vulnerabilities
live:

| Mechanism                   | Where to find it                                            |
|-----------------------------|-------------------------------------------------------------|
| Custom URL scheme           | `Info.plist → CFBundleURLTypes` + `application:openURL:options:` |
| Universal Link              | `apple-app-site-association` + `application:continueUserActivity:` |
| Pasteboard                  | `[UIPasteboard generalPasteboard]` getters                  |
| App Groups (shared Keychain)| `com.apple.security.application-groups` entitlement         |
| App Groups (shared FS)      | `containerURL(forSecurityApplicationGroupIdentifier:)`      |
| Push notifications          | APNs payload → `application:didReceiveRemoteNotification:`  |
| Document/Share Extension    | `Info.plist → NSExtensionAttributes` of the extension      |

Treat each of these as untrusted input — see `common-vulnerabilities.md`.

## Recipes

```bash
# Does this binary expose an XPC listener?
strings -a <macho> | grep -E 'xpc_connection_create_mach_service|com\.apple\.|com\.<vendor>\.'

# What MIG subsystems does it speak?
jtool2 -d __DATA.__const <macho> | grep -i MIG

# Custom URL schemes?
plutil -p Payload/MyApp.app/Info.plist | grep -A4 CFBundleURLSchemes

# Universal Link domains?
plutil -p Payload/MyApp.app/embedded.mobileprovision | grep -A2 com.apple.developer.associated-domains
```

## See also

- `common-vulnerabilities.md` — IPC-derived vulnerability classes
- `dynamic-instrumentation.md` — live tracing with Frida / Cycript
- `dyld-shared-cache.md` — to find the framework on the other end of a Mach call
