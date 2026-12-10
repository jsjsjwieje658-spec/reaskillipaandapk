# App-to-dylib — partial dynamic analysis from a test harness

[`tobefuturer/app2dylib`](https://github.com/tobefuturer/app2dylib)
converts a decrypted, position-independent app Mach-O into a `.dylib`
that you can `dlopen` from another process. Once loaded, you can:

- Instantiate the app's Objective-C classes (`NSClassFromString(@"…")`)
  inside a small test harness without launching the whole app
- Call individual functions / methods at known offsets (slide-aware)
- Run hooks against the app code from a controlled environment (a
  simulator, a CLI test runner, or another iOS app you own)

This is a *targeted* alternative to running the whole app under Frida
when you only care about a small subset of functionality (parsing,
crypto, business-logic functions).

## Prerequisites

| Requirement      | Why                                                            |
|------------------|----------------------------------------------------------------|
| **Decrypted** binary | Mach-O surgery requires readable code (see `decryption-workflow.md`) |
| **Position-independent (PIE)** | `MH_PIE` flag in Mach-O header must be set; otherwise `app2dylib` refuses |
| **Single architecture** | No fat binaries — `lipo -thin arm64 …` first |
| macOS + Xcode    | Build chain is `xcodebuild`                                     |
| `class-dump` submodule | `git clone --recursive` |

## Build (one-time)

```bash
git clone --recursive https://github.com/tobefuturer/app2dylib
cd app2dylib
make
# produces ./app2dylib
```

## Convert

```bash
lipo -thin arm64 MyApp -output MyApp.thin
./app2dylib -o /tmp/libMyApp.dylib MyApp.thin
codesign -f -s "iPhone Developer: …" /tmp/libMyApp.dylib
```

The Mach-O is now a dylib whose internal structure, ObjC metadata and
relative offsets match the original.

## Use from a harness

### Test harness: simple iOS app or CLI

```objc
#import <dlfcn.h>

void *h = dlopen("/path/to/libMyApp.dylib", RTLD_NOW);
if (!h) { NSLog(@"dlopen failed: %s", dlerror()); return; }

Class CryptoBox = NSClassFromString(@"MyApp.CryptoBox");
id box = [[CryptoBox alloc] init];
NSData *out = [box decryptData:input withKey:key];
NSLog(@"decrypted=%@", out);
```

### Calling C functions at known offsets

If you have an offset from Ghidra/IDA but no symbol, look up the dylib
slide and add it:

```c
void *h = dlopen("/tmp/libMyApp.dylib", RTLD_NOW);
intptr_t slide = (intptr_t)_dyld_get_image_vmaddr_slide(/* image-index */);
void *fn = (void *)(slide + 0x100012a40 - 0x100000000);
((int (*)(int))fn)(42);
```

> Calling raw C functions by offset is fragile across rebuilds and
> obfuscation. Prefer ObjC class lookup whenever the symbol survives.

## Limitations / pitfalls

| Issue                                                | Outcome                                                      |
|------------------------------------------------------|---------------------------------------------------------------|
| `app2dylib: not a position-independent executable`   | Binary is non-PIE (rare on modern iOS) — can't convert        |
| `app2dylib: only support thin macho file`            | Run `lipo -thin arm64 …` first                                |
| Crashes on `dlopen`                                  | Missing entitlements / unfulfilled framework dependencies; load required Apple frameworks first (`+[NSBundle bundleWithPath:].load`) |
| Class registration collides with another loaded image | ObjC runtime keeps first registration; load order matters     |
| Behaviour differs from real run                      | Singletons, app delegate state, `Info.plist` lookups missing — set them up in your harness |
| App uses `@_silgen_name` or PAC-protected pointers   | Calling raw functions by offset breaks; use only ObjC entrypoints |

## When to reach for app2dylib instead of full Frida

| Situation                                    | Pick                                |
|----------------------------------------------|-------------------------------------|
| Need to run the **whole** app and observe   | Frida (`frida-toolbox.sh`)          |
| Only need to call **one class / function** | `app2dylib` (faster, deterministic) |
| Target detects Frida very aggressively       | `app2dylib` in your own harness     |
| Need to fuzz a parser inside the app         | `app2dylib` + AFL / libFuzzer harness |
| Need the app's UI to authenticate / login    | Frida (you need real state)         |

## Where in the pipeline

Phase 11 (dynamic instrumentation), as a per-task alternative to Frida.

## See also

- `references/decryption-workflow.md` — required first
- `references/macho-internals.md` — what `MH_PIE` and rebases are
- `references/dynamic-instrumentation.md` — when full-app Frida is the
  right tool instead
