# ARM / ARM64 Assembly — primer for iOS reversing

iOS binaries are ARM. Older 32-bit apps target `armv7` / `armv7s` (Thumb-2
mixed). All current devices and App Store builds are `arm64` / `arm64e`
(AArch64). You only need to read assembly fluently enough to follow a
decompiler when it gets confused; this primer covers the patterns you'll see
99% of the time.

## Registers

### AArch64 (`arm64` / `arm64e`)

| Register   | Width  | Role                                                       |
|------------|--------|------------------------------------------------------------|
| `x0`–`x7`  | 64-bit | Argument / return registers (AAPCS64)                      |
| `w0`–`w7`  | 32-bit | Low half of `x0`–`x7`                                      |
| `x8`       | 64-bit | Indirect result register (large struct return)             |
| `x9`–`x15` | 64-bit | Caller-saved scratch                                        |
| `x16`,`x17`| 64-bit | Linker scratch (`IP0`, `IP1`)                              |
| `x18`     | 64-bit  | Reserved on Apple platforms                                |
| `x19`–`x28`| 64-bit | Callee-saved                                                |
| `x29` / `fp`| 64-bit| Frame pointer                                               |
| `x30` / `lr`| 64-bit| Link register (return address)                             |
| `sp`      | 64-bit  | Stack pointer                                              |
| `xzr`/`wzr`| —     | Zero register (reads as 0, writes discarded)               |
| `pc`      | 64-bit  | Program counter (not directly addressable)                 |

For Objective-C: `x0` = `self`, `x1` = `_cmd` (selector), `x2`+ = method args.

### armv7 (legacy)

`r0`–`r3` arg/return, `r4`–`r11` callee-saved, `r12`/`ip` scratch, `r13`/`sp`
stack, `r14`/`lr` link, `r15`/`pc` program counter.

For Objective-C: `r0` = `self`, `r1` = `_cmd`, `r2`+ = args.

## Condition codes

Set by the flags in the PSTATE/CPSR (`N` negative, `Z` zero, `C` carry, `V`
overflow). Used as instruction suffixes (`B.EQ`, `CSEL …, EQ`, etc.) and in
`CSET`/`CSINC`/`CSINV`/`CSNEG`.

| Code   | Meaning                                          |
|--------|--------------------------------------------------|
| `EQ`   | Equal (`Z == 1`)                                 |
| `NE`   | Not equal                                        |
| `CS`/`HS` | Unsigned ≥ (carry set)                        |
| `CC`/`LO` | Unsigned <  (carry clear)                     |
| `MI`   | Negative                                         |
| `PL`   | Non-negative                                     |
| `VS`   | Overflow                                         |
| `VC`   | No overflow                                      |
| `HI`   | Unsigned >                                       |
| `LS`   | Unsigned ≤                                       |
| `GE`   | Signed ≥                                         |
| `LT`   | Signed <                                         |
| `GT`   | Signed >                                         |
| `LE`   | Signed ≤                                         |
| `AL`   | Always (default)                                 |

## Common AArch64 instructions

```text
; Data movement
mov   x0, x1            ; x0 = x1
mov   x0, #42           ; x0 = 42 (small immediates)
movz  x0, #0x1234, lsl #16   ; x0 = 0x12340000
movk  x0, #0xABCD       ; preserves rest, overwrites bottom 16 bits
ldr   x0, [x1]          ; x0 = *x1
ldr   x0, [x1, #8]      ; x0 = *(x1 + 8)
ldp   x0, x1, [sp]      ; load pair
str   x0, [sp, #-16]!   ; pre-index store
stp   x29, x30, [sp, #-16]!  ; classic prologue (save fp/lr)

; Arithmetic
add   x0, x1, x2        ; x0 = x1 + x2
add   x0, x1, #16       ; x0 = x1 + 16
sub   x0, x1, x2
mul   x0, x1, x2

; Compare & branch
cmp   x0, #0            ; flags = x0 - 0
cbz   x0, label         ; branch if x0 == 0
cbnz  x0, label         ; branch if x0 != 0
b.eq  label             ; branch if equal
b     label             ; unconditional
bl    func              ; branch with link (call)
ret                     ; return (b lr)
br    x16               ; indirect branch
blr   x16               ; indirect call

; Conditional select (replaces small if/else)
csel  x0, x1, x2, eq    ; x0 = (cond) ? x1 : x2
cset  x0, eq            ; x0 = (cond) ? 1 : 0
csinc x0, x1, x2, ne    ; x0 = (cond) ? x1 : (x2 + 1)

; Address generation
adrp  x0, sym@PAGE      ; x0 = base of 4 KiB page containing sym
add   x0, x0, sym@PAGEOFF   ; x0 = sym (full address)
```

### `adrp` + `add` / `ldr` pair

The classic AArch64 way to materialise a 64-bit address:

```text
adrp  x8, _objc_msgSend@PAGE
add   x8, x8, _objc_msgSend@PAGEOFF
```

When you see this pattern in a decompiler, it's just a constant pointer.

## Objective-C calling convention recognition

```text
adrp  x0, OBJC_CLASSLIST_REFERENCES_$_NSString@PAGE
ldr   x0, [x0, OBJC_CLASSLIST_REFERENCES_$_NSString@PAGEOFF]   ; self = NSString
adrp  x1, _OBJC_SELECTOR_$_stringWithFormat_@PAGE
ldr   x1, [x1, _OBJC_SELECTOR_$_stringWithFormat_@PAGEOFF]     ; _cmd = @selector(stringWithFormat:)
adrp  x2, cf_HelloWorld@PAGE                                    ; arg 1 = @"Hello %@"
add   x2, x2, cf_HelloWorld@PAGEOFF
mov   x3, ...                                                   ; arg 2
bl    _objc_msgSend
```

Decompiles to `[NSString stringWithFormat:@"Hello %@", arg2]`.

## Function prologue / epilogue (clang -O0 .. -O2)

```text
; Prologue
sub   sp, sp, #0x40           ; allocate frame
stp   x29, x30, [sp, #0x30]   ; save fp, lr
add   x29, sp, #0x30          ; set up frame pointer

; …function body…

; Epilogue
ldp   x29, x30, [sp, #0x30]   ; restore
add   sp, sp, #0x40
ret
```

Leaf functions (no calls) often skip the prologue entirely.

## Stack canary

```text
adrp  x16, ___stack_chk_guard@PAGE
ldr   x16, [x16, ___stack_chk_guard@PAGEOFF]
str   x16, [sp, #LOCAL_CANARY]
…
ldr   x1,  [sp, #LOCAL_CANARY]
adrp  x16, ___stack_chk_guard@PAGE
ldr   x16, [x16, ___stack_chk_guard@PAGEOFF]
cmp   x16, x1
b.ne  ___stack_chk_fail
```

## armv7 / Thumb quick notes

- `bx lr` instead of `ret`
- Conditional execution suffixes on most instructions (`addeq`, `movne`, …)
- `it` block (`it eq` / `itte ne`) gates the next 1–4 instructions on a condition
- 16-bit Thumb instructions interleave with 32-bit; bit 0 of the address
  indicates Thumb (`pc | 1`)

## Patching (for binary-patching phase)

Idempotent ways to neutralise a check:

| Goal                          | Patch                                              |
|-------------------------------|----------------------------------------------------|
| Always return 0 (false)       | `mov w0, #0` then `ret`                            |
| Always return 1 (true)        | `mov w0, #1` then `ret`                            |
| NOP an instruction            | `0x1F2003D5` (little-endian `nop`)                 |
| Force a branch always taken   | Replace `b.cond` with `b` (same encoding family)   |
| Skip a call                   | NOP the `bl` (4 bytes)                             |

Patch with Hopper's *Modify → Assemble Instruction*, Ghidra's
*Patch Instruction*, `radare2` `wa` / `wao nop`, or by direct hex edit + `lipo
-create` + re-sign with `ldid` / `codesign`.

## See also

- `binary-patching.md` — full patch-and-resign workflow
- `reversing-tools-guide.md` — disassembler-specific tricks
- `swift-reversing.md` — Swift function/method dispatch differences
