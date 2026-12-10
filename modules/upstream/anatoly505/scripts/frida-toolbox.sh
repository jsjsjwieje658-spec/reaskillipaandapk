#!/usr/bin/env bash
# frida-toolbox.sh — generate ready-to-run Frida hook scripts for an iOS app
#
# This does NOT instrument anything by itself. It writes drop-in JavaScript
# files into <output-dir>/ that you then run with:
#     frida -U -f <bundle-id> -l <output-dir>/<script>.js --no-pause
#
# Generated scripts cover the most common reversing tasks:
#   - jailbreak-bypass.js    — neutralise common JB checks
#   - ssl-pinning-bypass.js  — defeat NSURLSession & AFNetworking pinning
#   - log-objc-calls.js      — auto-trace all ObjC methods of a class
#   - dump-classes.js        — list ObjC classes / methods at runtime
#   - hook-crypto.js         — log all CommonCrypto calls
#   - hook-keychain.js       — log all SecItemAdd/Copy/Update/Delete
#   - hook-urlsession.js     — log all NSURLSession requests + responses
#   - hook-pasteboard.js     — log every UIPasteboard read / write
#   - dump-decrypted-pages.js — dump decrypted Mach-O pages from memory
#
# Usage:  frida-toolbox.sh [output-dir]
set -euo pipefail
OUT="${1:-./frida-scripts}"
mkdir -p "$OUT"

write() {
    local f="$OUT/$1"; shift
    cat > "$f"
    echo "  + $f"
}

echo "[+] Writing Frida script bundle to $OUT/"

# ---------- jailbreak-bypass.js -------------------------------------------
write jailbreak-bypass.js <<'JS'
// Generic jailbreak-detection bypass. Hook the most common indicator APIs
// and lie about results. Tune the list to match the target.
//
// Run: frida -U -f <bundle> -l jailbreak-bypass.js --no-pause

if (ObjC.available) {
    // Common JB-detection paths
    const fakeMissing = [
        '/Applications/Cydia.app',
        '/Applications/Sileo.app',
        '/Library/MobileSubstrate/MobileSubstrate.dylib',
        '/usr/sbin/sshd', '/bin/bash', '/bin/sh',
        '/etc/apt', '/private/var/lib/apt',
        '/private/var/stash', '/private/var/tmp/cydia.log',
        '/usr/libexec/cydia/firmware.sh',
    ];

    // NSFileManager fileExistsAtPath:
    const FM = ObjC.classes.NSFileManager;
    const fileExists = FM['- fileExistsAtPath:'];
    Interceptor.attach(fileExists.implementation, {
        onEnter(args) { this.path = ObjC.Object(args[2]).toString(); },
        onLeave(retval) {
            if (fakeMissing.includes(this.path)) {
                console.log('[JB-bypass] hide ' + this.path);
                retval.replace(ptr('0x0'));
            }
        }
    });

    // canOpenURL: lying about cydia:// sileo:// undecimus:// ...
    const App = ObjC.classes.UIApplication;
    const can = App['- canOpenURL:'];
    Interceptor.attach(can.implementation, {
        onEnter(args) { this.url = ObjC.Object(args[2]).toString(); },
        onLeave(retval) {
            if (/^(cydia|sileo|undecimus|filza|zbra):/.test(this.url)) {
                console.log('[JB-bypass] hide URL ' + this.url);
                retval.replace(ptr('0x0'));
            }
        }
    });
}

// fork() / stat() — POSIX layer
['fork', 'system', 'access'].forEach(fn => {
    const ptrFn = Module.findExportByName(null, fn);
    if (ptrFn) {
        Interceptor.replace(ptrFn, new NativeCallback(function () {
            console.log('[JB-bypass] ' + fn + '() neutralised');
            return -1;
        }, 'int', []));
    }
});
JS

# ---------- ssl-pinning-bypass.js -----------------------------------------
write ssl-pinning-bypass.js <<'JS'
// Generic SSL/TLS pinning bypass for NSURLSession + AFNetworking + TrustKit.
// Combine with mitmproxy or Burp + your CA installed on the device.

if (ObjC.available) {
    // NSURLSession: force trustAllCertificates in challenge handler
    try {
        const NSURLSessionConfiguration = ObjC.classes.NSURLSessionConfiguration;
        const orig = NSURLSessionConfiguration['+ defaultSessionConfiguration'];
        // (no-op stub; placeholder for instance interception)
    } catch (e) {}

    // SecTrustEvaluate: always return success
    const evaluate = Module.findExportByName('Security', 'SecTrustEvaluate');
    if (evaluate) {
        Interceptor.replace(evaluate, new NativeCallback(function (trust, result) {
            Memory.writeU32(result, 1); // kSecTrustResultProceed
            return 0;                   // errSecSuccess
        }, 'int', ['pointer','pointer']));
    }

    // SecTrustEvaluateWithError: always return TRUE
    const evalErr = Module.findExportByName('Security', 'SecTrustEvaluateWithError');
    if (evalErr) {
        Interceptor.replace(evalErr, new NativeCallback(function () { return 1; },
            'int', ['pointer','pointer']));
    }

    // AFSecurityPolicy: validatesCertificateChain → NO; allowInvalidCertificates → YES
    const AF = ObjC.classes.AFSecurityPolicy;
    if (AF) {
        const policy = AF['+ defaultPolicy'].call(AF);
        policy.setAllowInvalidCertificates_(true);
        policy.setValidatesDomainName_(false);
        console.log('[SSL] AFSecurityPolicy patched');
    }

    // TrustKit
    const TK = ObjC.classes.TSKPinningValidator;
    if (TK) {
        const eval2 = TK['- evaluateTrust:forHostname:'];
        Interceptor.attach(eval2.implementation, {
            onLeave(r) { r.replace(ptr('0x0')); /* TSKTrustEvaluationSuccess */ }
        });
        console.log('[SSL] TrustKit patched');
    }
}
JS

# ---------- log-objc-calls.js --------------------------------------------
write log-objc-calls.js <<'JS'
// Auto-trace every method of a chosen Objective-C class.
// Set TARGET_CLASS to the class you want.
// Run:  frida -U -n <process> -l log-objc-calls.js

const TARGET_CLASS = 'YourClassName';   // <-- edit me

if (ObjC.available) {
    const klass = ObjC.classes[TARGET_CLASS];
    if (!klass) { console.log('[!] no class ' + TARGET_CLASS); }
    else {
        const methods = klass.$ownMethods;
        console.log('[+] hooking ' + methods.length + ' methods of ' + TARGET_CLASS);
        methods.forEach(m => {
            try {
                Interceptor.attach(klass[m].implementation, {
                    onEnter(args) { console.log('-> ' + TARGET_CLASS + ' ' + m); },
                    onLeave(rv)   { /* console.log('<- ' + m + ' = ' + rv); */ }
                });
            } catch (e) { /* skip */ }
        });
    }
}
JS

# ---------- dump-classes.js ----------------------------------------------
write dump-classes.js <<'JS'
// Print every ObjC class loaded by the target — runtime equivalent of
// class-dump. Pipe through grep to find what's interesting.

if (ObjC.available) {
    const all = ObjC.classes;
    Object.keys(all).sort().forEach(c => {
        // Skip obviously-Apple namespaces unless you want them.
        if (c.startsWith('NS') || c.startsWith('UI') || c.startsWith('CA') ||
            c.startsWith('CF') || c.startsWith('_')) return;
        console.log('@interface ' + c);
        try {
            all[c].$ownMethods.forEach(m => console.log('  ' + m));
        } catch (e) {}
        console.log('');
    });
}
JS

# ---------- hook-crypto.js ------------------------------------------------
write hook-crypto.js <<'JS'
// Log every call to CommonCrypto. Useful for finding key material at runtime.

['CCCryptorCreate', 'CCCryptorCreateWithMode', 'CCCrypt', 'CCHmac',
 'CCKeyDerivationPBKDF', 'CCSymmetricKeyWrap', 'CCSymmetricKeyUnwrap']
.forEach(fn => {
    const p = Module.findExportByName(null, fn);
    if (!p) return;
    Interceptor.attach(p, {
        onEnter(args) {
            console.log('[crypto] ' + fn);
            // CCCrypt(op, alg, opts, key, keyLen, iv, in, inLen, out, outLen, outMoved)
            if (fn === 'CCCrypt') {
                const keyLen = args[4].toInt32();
                if (keyLen > 0 && keyLen <= 64) {
                    console.log('  key=' + hexdump(args[3], { length: keyLen, ansi: true }));
                }
            }
        }
    });
});
JS

# ---------- hook-keychain.js ----------------------------------------------
write hook-keychain.js <<'JS'
// Log every Keychain operation — see what the app stores.

['SecItemAdd','SecItemCopyMatching','SecItemUpdate','SecItemDelete']
.forEach(fn => {
    const p = Module.findExportByName('Security', fn);
    if (!p) return;
    Interceptor.attach(p, {
        onEnter(args) {
            console.log('[keychain] ' + fn);
            try {
                const dict = new ObjC.Object(args[0]);
                console.log('  ' + dict.toString());
            } catch (_) {}
        }
    });
});
JS

# ---------- hook-urlsession.js --------------------------------------------
write hook-urlsession.js <<'JS'
// Log every NSURLSession dataTaskWithRequest:* call.

if (ObjC.available) {
    const Sess = ObjC.classes.NSURLSession;
    const sels = [
        '- dataTaskWithRequest:',
        '- dataTaskWithRequest:completionHandler:',
        '- dataTaskWithURL:',
        '- dataTaskWithURL:completionHandler:',
        '- uploadTaskWithRequest:fromData:',
        '- downloadTaskWithRequest:'
    ];
    sels.forEach(s => {
        if (!Sess[s]) return;
        Interceptor.attach(Sess[s].implementation, {
            onEnter(args) {
                const req = new ObjC.Object(args[2]);
                console.log('[net] ' + s + ' ' + req.toString());
                try { console.log('  headers=' + req.allHTTPHeaderFields()); } catch(_) {}
                try { console.log('  body='    + req.HTTPBody().bytes().readUtf8String()); } catch(_) {}
            }
        });
    });
}
JS

# ---------- hook-pasteboard.js --------------------------------------------
write hook-pasteboard.js <<'JS'
// Log every UIPasteboard read / write.

if (ObjC.available) {
    const PB = ObjC.classes.UIPasteboard;
    ['- string','- setString:','- items','- setItems:','- setValue:forPasteboardType:',
     '- valueForPasteboardType:'].forEach(s => {
        const m = PB[s]; if (!m) return;
        Interceptor.attach(m.implementation, {
            onEnter(args){
                console.log('[pasteboard] ' + s);
                if (s === '- setString:') console.log('  ' + new ObjC.Object(args[2]).toString());
            },
            onLeave(rv){
                if (s === '- string') console.log('  → ' + new ObjC.Object(rv).toString());
            }
        });
    });
}
JS

# ---------- dump-decrypted-pages.js ---------------------------------------
write dump-decrypted-pages.js <<'JS'
// Last-resort decryption dumper. Walks the Mach-O of the main executable
// and writes the decrypted __TEXT pages to /tmp on the device, where you
// can scp them back. Works only AFTER the OS has decrypted the pages
// (i.e. on a jailbroken device with the app actually running).
//
// Usage: frida -U -n <App> -l dump-decrypted-pages.js
//        scp root@device:/tmp/<App>.dec ./
//
// Adapted from public Frida snippets; see references/decryption-workflow.md.

const proc = Process.enumerateModules()[0];      // first module = main executable
const path = proc.path;
const base = proc.base;
const size = proc.size;

console.log('[+] Module: ' + path + ' base=' + base + ' size=' + size);

const out = '/tmp/' + path.split('/').pop() + '.dec';
const f = new File(out, 'wb');
f.write(Memory.readByteArray(base, size));
f.close();
console.log('[+] Dumped to ' + out);
JS

cat <<EOF

[+] Done. To use:

    # 1. List processes on connected device
    frida-ps -Uai

    # 2. Spawn target with a script attached
    frida -U -f com.example.app -l $OUT/jailbreak-bypass.js --no-pause

    # 3. Or attach to a running app
    frida -U -n MyApp -l $OUT/hook-urlsession.js

See references/dynamic-instrumentation.md for the full Frida primer.
EOF
