# LLDB cheat sheet for iOS reversing

`lldb` is the full-fidelity counterpart to Frida: when you need real
breakpoints, register inspection, source-line stepping, or to follow code
into Apple system frameworks. It's also indispensable for reversing apps
that detect `frida-server`.

This document is the smallest practical reference for using LLDB on iOS,
plus a curated table of the best third-party LLDB extensions
(**chisel** and **xia0LLDB**).

## Setup

LLDB ships with Xcode (macOS). The remote part lives on the iOS device:

- `debugserver` — Apple's LLDB stub. Re-sign with `task_for_pid-allow` /
  `get-task-allow` entitlements to debug arbitrary processes on a
  jailbroken device:

  ```bash
  ldid -Sent.xml /usr/bin/debugserver
  # ent.xml:
  # <plist><dict>
  #   <key>com.apple.springboard.debugapplications</key><true/>
  #   <key>get-task-allow</key><true/>
  #   <key>run-unsigned-code</key><true/>
  #   <key>task_for_pid-allow</key><true/>
  # </dict></plist>
  ```

- USB tunnel: `iproxy 1234 1234` (libimobiledevice).

On the device:

```bash
debugserver *:1234 -a <pid-or-bundle-id>
```

On the host:

```bash
lldb
(lldb) process connect connect://127.0.0.1:1234
```

## Core commands you'll always use

| What you want                              | Command                                            |
|--------------------------------------------|-----------------------------------------------------|
| Break on a function symbol                 | `b symbol_name`                                     |
| Break on an Objective-C method             | ``b -[ClassName method:]``                          |
| Break on a Swift method                    | `b ModuleName.ClassName.method` (use `image lookup -rn` to find it) |
| Break on every method of a class           | `breakpoint set -r '^-\[ClassName .*\]$'`           |
| Break at an absolute address               | `b 0x10004C5D0`                                     |
| Break at IDA / Ghidra address (with slide) | `b -[lookup file address] $aslr`                    |
| Continue / step                            | `c` / `n` / `s` / `finish`                          |
| Print register / arg                       | `register read`, `po $x0`, `po $arg1`               |
| Print object                               | `po <expr>`, `p (id)<expr>`                         |
| Get class of object                        | `po [<expr> class]`                                 |
| Print method list of a class               | `expr -l objc -O -- [ClassName _ivarDescription]`   |
| Hex-dump memory                            | `memory read -fx -c 256 0x100000000`                |
| Disassemble around PC                      | `disassemble --pc -c 16`                            |
| Get image / module info                    | `image list`, `image lookup -a 0x100123456`         |
| Search loaded code for a string            | `image lookup -rn 'partial.regex'`                  |
| Modify memory (patch)                      | `memory write 0x100... 0x1F 0x20 0x03 0xD5`         |
| Modify register                            | `register write x0 0x0`                             |
| Force a return value                       | `thread return 0`                                   |
| Backtrace                                  | `bt`                                                |
| Quit cleanly without killing the process   | `process detach`                                    |

## Useful patterns

### Bypass a check function from the prompt

```text
(lldb) b -[Utils isJailbroken]
(lldb) c
# breakpoint hits
(lldb) thread return 0
(lldb) c
```

### Log every call without modifying behaviour

```text
(lldb) br set -n -[NetworkClient sendRequest:]
(lldb) br command add 1
> po $arg2
> bt 2
> continue
> DONE
(lldb) c
```

### Watch a variable for writes

```text
(lldb) watchpoint set expression -- 0x100c0a000
```

### Inspect ObjC instance properties without symbols

```text
(lldb) expr -l objc -O -- [<id> _shortMethodDescription]
(lldb) expr -l objc -O -- [<id> _ivarDescription]
```

## chisel — Facebook's LLDB pack

Install:

```bash
brew install chisel
echo "command script import /opt/homebrew/opt/chisel/libexec/fblldb.py" >> ~/.lldbinit
```

License: BSD. Live commands you'll actually use:

| Command          | What it does                                                |
|------------------|-------------------------------------------------------------|
| `pviews`         | Print the view hierarchy of the key window (UIKit)          |
| `pvc`            | Print the view-controller hierarchy                         |
| `presponder <v>` | Walk the responder chain                                    |
| `vs <view>`      | Visualise a view (saves PNG)                                |
| `flicker`        | Briefly flash all views — find an element on screen         |
| `bmessage`       | Set breakpoint on an arbitrary `-[Class method]` in one go  |
| `pbcopy <expr>`  | Copy result of expression to **device** clipboard           |
| `psjson`         | Pretty-print a `JSON-encoded NSString`                      |
| `fa11y`          | Toggle the on-device accessibility inspector                |

## xia0LLDB — extended pack focused on RE

Install:

```bash
git clone https://github.com/4ch12dy/xia0LLDB ~/.lldb-xia0
bash ~/.lldb-xia0/install.sh
```

License: see upstream (no `LICENSE` file at the time of writing — treat as
research-only).

| Command                   | What it does                                                 |
|---------------------------|--------------------------------------------------------------|
| `mload <dylib>`           | `dlopen` a dylib into the current process                    |
| `rr`                      | Dump key ARM64 registers (x0–x9, x16, pc, lr, sp)            |
| `pwindow`                 | UIKit `recursiveDescription` of the key window               |
| `xi <addr>`               | Disassemble a small window around an address                 |
| `dfuc <addr>`             | Disassemble a whole function                                  |
| `pclass <expr>`           | Print `-class` of an ObjC object                              |
| `pbcopy` / `pbpaste <s>`  | Read / write the iOS pasteboard from LLDB                     |
| `data <NSData*>`          | Memory-read raw bytes of an `NSData`                          |
| `wpc`                     | Write `pc` (transfer control flow)                            |
| `ivars` / `methods`       | ObjC ivar / method dump                                       |
| `croc`                    | Drop into BackBoard pre-launch env where LLDB attach is permitted |
| `sbt`                     | Smart backtrace — restore ObjC names on stack frames; pair with `restore-symbol` |
| `sbt -f block_json`       | Same plus block-symbol JSON (e.g. produced by IDA scripts)    |
| `choose <Class>`          | List **live instances** of a class (Cycript-style)            |
| `xbr`                     | Universal breakpoint setter (ObjC method, IDA addr+slide, raw addr, `main`, `+load`, every method of a class) |
| `debugme`                 | Anti-anti-debug: patch `ptrace` and inline-patch `svc` in `__TEXT` |
| `info`                    | Resolve a module/address/function (gives symbol + base + path) |
| `dumpdecrypted`           | In-process decrypt and dump Mach-O images                     |
| `patcher`                 | Patch running code: `nop` / `ret` / `mov0` / `mov1` / raw bytes |
| `freshxlldb`              | Reload the Python pack after editing                          |

## Combining LLDB with our pipeline

| Pipeline output                                                        | LLDB use                                                        |
|------------------------------------------------------------------------|------------------------------------------------------------------|
| `class-dump/` headers (Phase 2)                                        | `b -[ClassName method]` straight from the header                 |
| Strings / xrefs from Ghidra (Phase 8)                                  | `b 0xADDR + $aslr` or `image lookup -s "string"`                |
| `vuln-audit.md` finding "JB-detection at `+ isJailbroken`" (Phase 12)  | Bypass with `thread return 0` instead of patching the binary     |
| `restore-symbol`-enriched binary (`restore-symbol-workflow.md`)        | `sbt` shows ObjC names in backtraces                             |
| `references/binary-patching.md` patch idea (Phase 13)                   | Verify in LLDB with `memory write` before re-signing             |

## See also

- `references/dynamic-instrumentation.md` — Frida (parallel layer)
- `references/restore-symbol-workflow.md` — make stripped binaries usable in LLDB
- `references/binary-patching.md` — persistent equivalents of LLDB tricks
