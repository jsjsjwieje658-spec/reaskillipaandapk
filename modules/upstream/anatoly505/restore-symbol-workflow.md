# Restoring stripped Objective-C symbols

Production iOS apps almost always ship with a stripped symbol table. This
breaks the productivity of LLDB, Frida, and any decompiler that relies on
function names. Fortunately, Objective-C metadata survives stripping —
class names, selector names and method↔IMP mappings are preserved in
`__objc_classlist`, `__objc_classname`, `__objc_methname` and friends.

[`tobefuturer/restore-symbol`](https://github.com/tobefuturer/restore-symbol)
walks that runtime metadata and **rewrites** the Mach-O symbol table so
that:

```text
sub_100012a40
```

becomes:

```text
-[NetworkClient sendRequest:completion:]
```

…and `b -[NetworkClient sendRequest:completion:]` then works in LLDB.

> The technique only restores Objective-C method symbols. Swift symbols
> are restored by demangling (see `swift-reversing.md` and the Ghidra
> `SwiftDemangler.java` script). Plain C functions remain anonymous.

## Prerequisites

- macOS with Xcode (the tool is built with `xcodebuild`)
- A **single-architecture, decrypted** Mach-O (universal binaries must be
  thinned with `lipo` first; encrypted binaries must be decrypted first —
  see `decryption-workflow.md`)
- Optional: `codesign` to re-sign the modified binary if you intend to run
  it back on a device

## Build (one-time)

```bash
git clone --recursive https://github.com/tobefuturer/restore-symbol
cd restore-symbol
make
# produces ./restore-symbol
```

The `--recursive` is important — `restore-symbol` uses `class-dump` as a
git submodule.

## Workflow

### 1. Thin the binary

```bash
lipo -archs MyApp                                 # see what's in there
lipo -thin arm64 MyApp -output MyApp.thin         # strip everything except arm64
```

### 2. Run restore-symbol

```bash
./restore-symbol MyApp.thin -o MyApp.symbols
```

That's the entire happy path. The output `MyApp.symbols` is a Mach-O with
the rewritten symbol table.

### 3. (Optional) Add custom symbols from JSON

If you have additional addresses you want named — for example, blocks
extracted by an IDA script (`tobefuturer/restore-symbol`'s
`search_oc_block/ida_search_block.py`) — pass them via `-j`:

```bash
./restore-symbol MyApp.thin -o MyApp.symbols -j blocks.json
```

`blocks.json` shape:

```json
[
  { "address": "0x100012a40", "name": "block_loginCompletion" },
  { "address": "0x10001abf0", "name": "block_responseHandler" }
]
```

### 4. Replace the binary in the app bundle

```bash
cp MyApp.symbols MyApp.app/MyApp
```

### 5. Re-sign

If you'll run the app on a device:

```bash
codesign -f -s "iPhone Developer: …" \
         --entitlements MyApp.app.xcent \
         MyApp.app
```

For pure static analysis (Ghidra / IDA / lldb on macOS) re-signing is
optional.

## Using the result

### In LLDB

```text
(lldb) b -[NetworkClient sendRequest:completion:]
Breakpoint 1: where = MyApp`-[NetworkClient sendRequest:completion:] at ...
```

Pair with `xia0LLDB`'s `sbt` — backtraces will now contain readable ObjC
frames (see `lldb-cheatsheet.md`).

### In Ghidra / Hopper / IDA

Re-import `MyApp.symbols` and the function list will become legible.
Existing analyses survive: only the symtab is rewritten, not the code.

### In Frida

```javascript
const fn = Module.findExportByName('MyApp', '-[NetworkClient sendRequest:completion:]');
Interceptor.attach(fn, { onEnter(args){ console.log('->', args[2]); } });
```

## Common pitfalls

| Problem                                            | Fix                                                                 |
|----------------------------------------------------|----------------------------------------------------------------------|
| `error: only support thin macho file`              | Run `lipo -thin arm64 …` first                                       |
| `cryptid 1` in `LC_ENCRYPTION_INFO`                | Decrypt first (`decrypt-helper.sh` / `bagbak` / `frida-ios-dump`)    |
| Restored binary crashes on launch                  | Check entitlements and re-sign with the correct profile               |
| Symbols restored but **Swift** code still mangled  | Use `SwiftDemangler.java` in Ghidra or `swift-demangle` (see `swift-reversing.md`) |
| Want to **also** allow dylib injection in the same pass | Pass `--replace-restrict` (modifies the `__RESTRICT` segment — verify behaviour) |
| Want to skip ObjC detection and only inject JSON   | Pass `--disable-oc-detect`                                            |

## Helper script

`${IOS_RE_SKILL_ROOT}/scripts/restore-symbols.sh` wraps the lipo +
restore-symbol + (optional) codesign flow so the LLM can drive the whole
pass with one command:

```bash
bash ${IOS_RE_SKILL_ROOT}/scripts/restore-symbols.sh <macho> [output] [arch]
```

## Where in the pipeline

Phase 8 (deep binary reversing) — between class-dump and opening the
binary in your disassembler. Doing this **once** at the start of an
engagement saves hours later.

## See also

- `references/decryption-workflow.md` — needed if `cryptid 1`
- `references/swift-reversing.md` — for Swift, not ObjC
- `references/lldb-cheatsheet.md` — what to do with the result
- `references/macho-internals.md` — what `LC_SYMTAB` and `LC_DYSYMTAB` are
