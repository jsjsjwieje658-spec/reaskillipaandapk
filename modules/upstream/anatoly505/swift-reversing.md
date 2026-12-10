# Reversing Swift binaries

Swift is the dominant language for new iOS code. It is interoperable with
Objective-C — many apps mix the two — but the dispatch model and metadata
layout are quite different. This document covers what changes when the binary
is Swift.

## Detecting Swift in a Mach-O

Swift binaries have one or more `__swift5_*` sections inside `__TEXT`:

```bash
otool -l <macho> | grep __swift5_
ipsw macho info <macho> | grep -E 'swift5|swift_proto'
```

Common sections:

| Section              | Contents                                             |
|----------------------|------------------------------------------------------|
| `__swift5_types`     | Type metadata descriptors                            |
| `__swift5_proto`     | Protocol conformance descriptors                     |
| `__swift5_protos`    | Protocol descriptors                                 |
| `__swift5_typeref`   | Demangling type references                           |
| `__swift5_reflstr`   | Reflection strings (field names!)                    |
| `__swift5_fieldmd`   | Field metadata (struct / class fields)               |
| `__swift5_capture`   | Closure capture info                                 |
| `__swift5_assocty`   | Associated-type witness tables                       |
| `__swift5_builtin`   | Builtin metadata                                     |
| `__swift5_acfuncs`   | Accessible functions                                 |

Even in stripped binaries `__swift5_reflstr` and `__swift5_fieldmd` usually
preserve **struct/class field names** — a major recovery aid.

## Swift name mangling

Swift mangled names look like:

```
_$s21ControlFlowFlattening11ContentViewVACycfC
```

That decodes to `ControlFlowFlattening.ContentView.init() -> ControlFlowFlattening.ContentView`.

Demangle one symbol on the command line:

```bash
xcrun swift-demangle '_$s21ControlFlowFlattening11ContentViewVACycfC'   # macOS
swift-demangle      '_$s21ControlFlowFlattening11ContentViewVACycfC'    # Linux (after installing Swift toolchain)
```

Compact / simplified output:

```bash
xcrun swift-demangle --simplified --compact '_$s...'
```

Bulk demangle every symbol:

```bash
nm -arch arm64 <macho> | awk '{print $NF}' | xcrun swift-demangle --compact > demangled.txt
```

## Automating in Ghidra

Use `${IOS_RE_SKILL_ROOT}/scripts/ghidra/SwiftNameDemangler.py` (adapted from
LaurieWired/iOS_Reverse_Engineering, MIT-licensed). It iterates every function
and label, demangles via the system `swift-demangle`, and renames in place
while leaving the original mangled name as a comment.

```bash
"$GHIDRA_INSTALL_DIR/support/analyzeHeadless" \
    /tmp/ghidra-proj proj \
    -import <macho> \
    -postScript SwiftNameDemangler.py \
    -scriptPath ${IOS_RE_SKILL_ROOT}/scripts/ghidra
```

## Dispatch differences

| Construct                          | Dispatch                            | RE consequence                           |
|------------------------------------|--------------------------------------|------------------------------------------|
| `final class` / `struct` method    | Static                               | Direct `bl func` — easy to follow         |
| Non-final class method             | Vtable (`class_metaclass + offset`)  | Indirect via `ldr x?, [x?, #N]`           |
| Protocol method (existential)      | Witness table                        | Indirect via PWT lookup                   |
| `@objc` method                     | Objective-C `objc_msgSend`           | Same as ObjC — selector strings visible   |
| Closure                            | Heap-allocated closure context       | Look for `swift_allocObject` patterns     |
| Generic function                   | Specialised by compiler when possible| Several copies of "the same" function     |

If you see `_objc_msgSend` from Swift code, it's because the developer marked
the method `@objc` — the selector is recoverable from `__objc_methname`.

## Useful runtime symbols

- `swift_allocObject`, `swift_release`, `swift_retain`, `swift_unknownObjectRetain`
- `swift_dynamicCast`, `swift_dynamicCastClass`
- `swift_getTypeName`, `swift_demangle` (yes, the demangler itself)
- `swift_beginAccess`, `swift_endAccess` — exclusive-access checks
- `swift_task_create_common`, `swift_task_run` — Swift Concurrency (`async`/`await`)
- `_$s10Foundation4DataV` — `Foundation.Data` type metadata reference

## Strings and `String` literals

Swift `String` literals are emitted as raw UTF-8 in `__cstring`, plus a small
`StringLiteralWithType` accessor. `strings -a` finds them; xrefs work as
normal.

For interpolated / built strings, look for calls to `String.init` family or
`Swift.print`.

## Codable / JSON

- `JSONDecoder.decode(_:from:)` and `JSONEncoder.encode(_:)` — entry points
- The decoded type name leaks as a `String` constant in the metatype reference
  passed to `_decode` — easy way to recover wire schemas.
- `CodingKeys` enums often appear as small classes with field-name strings in
  `__swift5_reflstr`.

## SwiftUI specifics

- App entry: `struct MyApp: App` with `@main`
- Views: `struct ContentView: View` with `var body: some View { ... }`
- State: `@State`, `@StateObject`, `@ObservedObject`, `@EnvironmentObject`
- Reactivity: `Combine` publishers + `.onReceive` / `Task { ... }`

In binary form SwiftUI views are heavy on opaque return types and thunks; the
`__swift5_reflstr` field names are usually the fastest path to "what does this
view actually do?"

## Pitfalls

- Heavy generic specialisation creates **many near-identical functions** —
  don't waste time reversing each. Rename one, leave the rest as
  `<demangled>_specialized_for_T`.
- Closures capture state in a heap object — what looks like "magic globals"
  is usually a captured value being read via `[x0, #offset]`.
- `try?` and `try!` get compiled to a thunk that calls
  `swift_willThrow` / `swift_errorRetain` — recognise the pattern, don't
  step into it.
- `inlinable` / `@_alwaysEmitIntoClient` functions can be inlined into every
  module that uses them — you'll see the "same code" repeatedly.

## See also

- `arm-assembly-primer.md`
- `reversing-tools-guide.md`
- `obfuscation-patterns.md` — Swift control-flow flattening
