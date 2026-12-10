# REA Unified — Skill gộp 1-cho-2 (APK + IPA)

Skill hợp nhất từ **5 skill reverse engineering** trên GitHub, với mục tiêu
mà các skill gốc chưa đáp ứng trọn vẹn: **không chỉ phân tích mà còn
*chỉnh sửa trực tiếp* IPA/APK rồi dựng lại thành app vẫn chạy được.**

---

## 1. Phân tích 5 skill nguồn — mỗi skill làm gì, mạnh ở đâu

### ① `ptn1411/skill` — "Authorized Artifact Auditor" (337★, tiếng Việt)
- **Mục tiêu:** Bộ công cụ audit artifact *có ủy quyền*: phân loại mục tiêu
  theo 3 tầng quyền (Passive / `--authorized --active` / `--allow-write`),
  thu thập bằng chứng (`findings.json`), báo cáo kiểm chứng được.
- **AI biết làm gì:** điều phối chuỗi skill (`full_assess.py`,
  `orchestrate.py`), nhận diện binary (`binary-identifier`), vá binary
  (`binary-patcher`: NOP, JE/JNE inversion, forced return — chiến lược
  "Laragon"), pentest APK (`android-apk-pentester`: emulator, mitmproxy,
  Frida hooks), + ~20 skill phụ (web/API/CVE/SBOM…).
- **Điểm mạnh:** kỷ luật bằng chứng + chính sách ủy quyền rõ nhất trong 5,
  phương pháp vá binary cụ thể (offset, hex, anti-pattern).
- **Điểm yếu:** mảng mobile nghiêng về *pentest tĩnh*, chưa có pipeline
  dựng lại app hoàn chỉnh cho iOS; vá binary nặng về Windows/PE.

### ② `smartworldarafath/REA_Skill` — "Reverse Engineer Anything" (96★)
- **Mục tiêu:** 549 SKILL.md / 42 category: decompile PE/ELF/Mach-O/APK/IPA,
  khôi phục **nguồn 100% biên dịch lại được** (cấm `// TODO`), audit bảo
  mật, anti-evasion, 500+ prompt.
- **AI biết làm gì:** đọc skill theo tình huống (bug-fix, artifact-format,
  anti-evasion, unpack webpack/Unity/Electron…), dùng chung với REA MCP.
- **Điểm mạnh:** độ phủ format cực rộng, triết lý "rebuild source thật".
- **Điểm yếu:** *rất* to (549 file) — nhiễu, không có pipeline sửa-IPA/APK
  liền mạch; thiếu bước ký lại (sign) và kiểm thử sau sửa.

### ③ `morluto/rea` — REA MCP (495k★, chuẩn ngành)
- **Mục tiêu:** "See a feature you like → understand it to binary level →
  build a version." Agent nối vào Hopper/Ghidra/IDA qua MCP, trả về **Evidence**
  (mã, địa chỉ, điều chưa biết) cho mỗi kết luận.
- **AI biết làm gì:** đặt câu hỏi về app/game/web → REA mở disassembler,
  truy vết code sau tính năng, chứng minh bằng evidence, rồi dựng lại
  tính năng cho dự án của bạn (case study: Dino game, Notion clipboard,
  Aegis TOTP…).
- **Điểm mạnh:** vòng lặp *hỏi → xem → chứng minh → dựng lại* hay nhất;
  evidence-first.
- **Điểm yếu:** là **công cụ MCP** chứ không phải skill pipeline — không
  hướng dẫn vá/repack/sign; lệ thuộc tool trả phí (Hopper/IDA).

### ④ `anatoly505/ios-reverse-skills` — 14-phase iOS methodology (21★)
- **Mục tiêu:** Workflow **14 phase** model-agnostic cho iOS:
  0 triage/giải mã FairPlay → 2 extract/class-dump → 3 cấu trúc →
  4 call-flow → 5 API → 6-7 security/secrets → 8 đảo ngược sâu
  (restore-symbol, Ghidra headless) → 9 SDK fingerprint → 10 protection
  score 0-20 → 11 dynamic (Frida) → 12 audit lỗ hổng → **13 binary
  patching (chỉ khi được phép)**.
- **AI biết làm gì:** chạy script theo phase, đọc report Markdown, đưa ra
  patch set + app đã vá.
- **Điểm mạnh:** phase 13 vá Mach-O (AArch64 idioms, vòng unzip→patch→
  re-sign) + decryption (ipadecrypt/bagbak) — **gần nhất với yêu cầu của bạn**.
- **Điểm yếu:** *chỉ iOS*; Phase 13 mỏng — thiếu troubleshooting khi app
  crash sau sửa; không có Android.

### ⑤ `incogbyte/iOS-reverse-engineering-claude-skill` (140★, Unlicense)
- **Mục tiêu:** Skill Claude Code trích xuất & phân tích IPA/.app/Mach-O:
  class-dump, trace call-flow ViewController→mạng, trích API, scan secret
  cloud (giảm false-positive), fingerprint SDK + CVE, phát hiện anti-tamper,
  audit 14類 lỗ hổng iOS.
- **AI biết làm gì:** 10 phase chạy script `extract-ipa.sh`,
  `find-api-calls.sh`, `deep-secret-scan.sh`, `detect-protections.sh`…
- **Điểm mạnh:** pha trích API/secret/SDK chi tiết nhất; anti-pattern rõ.
- **Điểm yếu:** **không có phase sửa đổi** (dừng ở phân tích/báo cáo).

### Bảng so sánh nhanh

| | ptn1411 | REA_Skill | morluto/rea | anatoly505 | incogbyte |
|---|---|---|---|---|---|
| Android APK | ✅ (pentest) | ✅ (decompile) | ✅ (qua MCP) | ❌ | ❌ |
| iOS IPA | ❌ | ✅ | ✅ (qua MCP) | ✅ | ✅ |
| Hiểu cấu trúc/call-flow | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Vá (patch) code** | ✅ PE | ❌ | ❌ | ✅ Mach-O | ❌ |
| **Dựng lại + ký lại** | ⚠️ một phần | ❌ | ❌ | ⚠️ mô tả | ❌ |
| **Kiểm thử app sau sửa** | ❌ | ❌ | ❌ | ❌ | ❌ |
| Chính sách ủy quyền | ✅ | ✅ | ✅ | ✅ | ✅ |

**Khoảng trống chung:** không skill nào có **vòng kín**
*phân tích → tìm đúng code → sửa → dựng lại → ký → cài → kiểm app còn chạy
→ xử lý crash*. Đó chính là gì skill REA này lấp.

---

## 2. Skill gộp: cấu trúc

```
rea/
├── SKILL.md                      ← skill chính (pipeline 12 phase, 2 nền tảng)
├── FLOW.md                       ← ⭐ FLOW A→Z: từng bước do→expected→error/fix + 2 walkthrough
├── README.md                     ← file này
├── references/                   ← docs viết riêng cho skill này
│   ├── android-patching.md       ← apktool/smali từ A→Z, split APK, manifest
│   ├── ios-patching.md           ← FairPlay, Mach-O patch, re-sign đủ cặn kẽ
│   ├── locate-code.md            ← thang 6 nấc tìm code theo tính năng
│   ├── troubleshooting.md        ← catalog lỗi: build/sign/install/runtime
│   └── tooling-index.md          ← cài đặt + chọn công cụ (Linux/macOS)
├── modules/                      ← HỆ THỐNG MODULE (tải thẳng từ 12 nguồn)
│   ├── README.md                 ← bảng routing: phase → module nào cần load
│   ├── NOTICE.md                 ← bản quyền + license từng nguồn
│   └── upstream/                 ← 497 file / ~5.8MB, file thật không link
│       ├── anatoly505/         (50f, Unlicense)  ← iOS 14-phase + scripts
│       ├── apk-reverse/        (128f, MIT)       ← FULL skill APK + 100 script sửa
│       ├── apk-reverse-phone/  (92f, MIT)        ← decode/build_sign/patch theo phone
│       ├── incogbyte/          (25f, Unlicense)  ← iOS scripts (extract-ipa, ghidra)
│       ├── ipsw-skill/         (13f, MIT)        ← Apple chính chủ (macho ký+vá)
│       ├── mobile-reverse-skill/(20f, MIT)       ← commands: patch-apk, pull-apps
│       ├── morluto/            (3f, MIT)         ← REA MCP docs
│       ├── ptn1411/            (14f)             ← policy + binary-patcher
│       ├── r00tedbrain/        (6f, MIT)         ← static/dynamic/android/ios
│       ├── rea-skill/          (6f, MIT)         ← REA core skills
│       ├── relay-kit/          (13f)             ← mobile-app-reverse
│       └── reverse-skill/      (127f, MIT)       ← mobile/radare2/ghidra/ida + cases
└── scripts/
    ├── check-deps.sh             ← kiểm tra/cài dependency 2 nền tảng
    ├── apk-rebuild.sh            ← decode → build → zipalign → sign → verify
    ├── ipa-repack.sh             ← unpack → strip sig → codesign/ldid → zip
    └── make-keystore.sh          ← tạo keystore lab
```

**Vòng lặp chính (SKILL.md):**
`Phase 0 gate ủy quyền → 1 triage (cryptid/APKS) → 2 extract + baseline
round-trip → 3 hiểu cấu trúc (STRUCTURE.md) → 4 tìm code (thang 6 nấc,
PATCH-PLAN.md) → 5 chọn loại patch → 6 sửa → 7 dựng+ký APK → 7/8 ký IPA →
9 checklist "app còn chạy" → 10 vòng troubleshooting → 11 ranh giới
attestation trung thực → 12 báo cáo tiếng Việt`

## 3. Đã bổ sung gì từ nghiên cứu mạng (skill gốc thiếu)

1. **Thứ tự vàng của APK:** `apktool b → zipalign (-P 16) → apksigner sign
   → verify` — sửa sau khi ký = hỏng chữ ký (nguồn: apktool.org, HackTricks,
   apklint lab workflow).
2. **Baseline round-trip:** dựng lại *trước khi sửa* để nếu app crash thì
   biết lỗi ở pipeline hay ở patch (nguồn: apklint controlled lab).
3. **Lỗi kinh điển sau sửa:** sai `.registers` = crash tức thì; sửa nhầm
   jadx output (không được build lại); `UPDATE_INCOMPATIBLE` → phải
   `adb uninstall`; APK v1-only bị Android 11+ từ chối.
4. **Ký lại IPA đủ bước:** ghi đè `embedded.mobileprovision`, **ký trong
   trước (Frameworks/.appex) ký ngoài sau**, entitlements ⊆ profile
   (thiếu push/iCloud → crash launch), free Apple ID hết hạn 7 ngày;
   đường thay thế: `ldid`/`zsign`/Sideloadly/AltStore/TrollStore.
5. **Chống tamper trung thực:** self-signature/CRC vá được tĩnh;
   pinning vá được (config hoặc Frida); **Play Integrity/App Attest gắn với
   danh tính ký gốc — repack không thể lấy verdict hợp lệ phía server**;
   skill buộc AI phải nói thẳng giới hạn này thay vì hứa bypass.
6. **Baseline evidence-first** (morluto) + **công tắc ủy quyền 3 tầng**
   (ptn1411) → đưa vào Phase 0 bắt buộc.

## 3b. Hệ thống module — deep content từ 12 nguồn (tải thẳng file, không chỉ link)

Skill **kéo thẳng file thật** (tarball → giải nén, 497 file / ~5.8MB) từ
**12 nguồn** vào `modules/upstream/`, rồi nối vào pipeline bằng bảng routing
(`modules/README.md`): agent chỉ load module đúng phase cần thiết:

| Nguồn | Đóng góp |
|---|---|
| **anatoly505** (50 file, Unlicense) | 28 docs iOS (binary-patching, ARM primer, call-flow, anti-tamper, decryption, MASG…) + **14 script shell** (decrypt-helper, frida-toolbox, restore-symbols, initial-probe) + Ghidra Java + METHODOLOGY.md |
| **incogbyte** (25 file, Unlicense) | 8 docs (cloud-secrets 389 dòng) + **9 script**: extract-ipa.sh, find-api-calls.sh, deep-secret-scan.sh, detect-sdks/protections, audit-vulnerabilities + ghidra/ + commands/ |
| **apk-reverse** zzusec (128 file, MIT) | **Bộ sửa APK trực tiếp**: SKILL.md + routing + `scripts/` 100+ file: `repack.py`, `patch_smali.py`, `smtool.py`, `dexpatch/` (dexlib2), `so_constpatch.py`, preflight/install_test/grab_crash + hàng chục Frida hook |
| **reverse-skill** zhaoxuya520 (127 file, MIT) | `mobile-reverse/` (ios-reverse-guide, frida-objection-deep, anti-detection), `apk-reverse/`, `radare2/`, `ghidra-reverse/`, `ida-reverse/`, `field-journal/` (case thật: ios-jailbreak-bypass, okhttp-ssl-pin-bypass, flutter ad-removal) + master routing |
| **apk-reverse-phone** xiaotianya14 (92 file, MIT) | Skill APK theo điện thoại: decode.sh, build_sign.sh, manifest_summary, find_api_calls, frida/, `modules/upstream/apk-reverse-phone/references/patch-patterns.md` |
| **mobile-reverse-skill** alvinhayy (20 file, MIT) | `reverse-engineer` (APK+IPA tĩnh), `mobile-vuln-hunt`, commands: **`patch-apk.md`** (decompile→smali→build→sign hoặc apk-mitm depin), `pull-apps.md` (kéo APK/IPA từ thiết bị qua ipatool), `merge-apks`, `frida-run` |
| **ipsw-skill** blacktop (13 file, MIT) | Skill Apple chính chủ: `macho.md` (phân tích **& ký & vá**), class-dump, dyld cache, kernel, entitlements |
| **ptn1411** (14 file) | MASTER_POLICY + android patterns + **`binary-patcher/`** (chiến lược Laragon JE/JNE/NOP + `apply_patch.py`) + scripts pentest APK |
| **morluto/rea** (3 file, MIT) | supported-targets, cli (Evidence), mcp-contracts |
| **REA_Skill** (6 file, MIT) | rea-mobile-app-recovery, orchestrator, anti-evasion, full-code-recovery, authorization |
| **r00tedbrain** (6 file, MIT) | static-analysis (352 dòng), dynamic-debugging (363), android-re (351), ios-re (309) |
| **relay-kit** b0ydeptraj (13 file) | `mobile-app-reverse` (APK/IPA → bypass pin → map API → replicate client Python) |

Cách agent dùng: vào phase → mở `modules/README.md` → chỉ load 1-2 file
được chỉ định. Bản quyền ghi đầy đủ trong `modules/NOTICE.md`.

## 4. Cài đặt & dùng

```bash
# 1. Đặt skill vào thư mục skills của agent (Claude Code / compatible)
cp -r rea ~/.claude/skills/rea          # hoặc đường dẫn skills của agent bạn

# 2. Kiểm tra công cụ
bash rea/scripts/check-deps.sh --install

# 3. Ví dụ: sửa APK
bash rea/scripts/apk-rebuild.sh decode app.apk work/src
#    … sửa smali theo PATCH-PLAN.md …
bash rea/scripts/apk-rebuild.sh build work/src patched-signed.apk
adb uninstall com.example.app && adb install patched-signed.apk

# 4. Ví dụ: sửa IPA
bash rea/scripts/ipa-repack.sh unpack app.ipa work/ipa
#    … sửa Info.plist / vá hex binary …
IDENTITY="Apple Development: You (TEAMID)" PROFILE=your.mobileprovision \
  ENTITLEMENTS=ent.plist bash rea/scripts/ipa-repack.sh sign work/ipa out.ipa
```

Sau đó gọi agent: *"Dùng skill rea phân tích app.apk này, tìm code chức
năng premium, bật nó, dựng lại và kiểm tra app vẫn chạy"*.

## 5. Ranh giới sử dụng

Skill chỉ chạy khi bạn **sở hữu app hoặc có quyền sửa rõ ràng** (Phase 0
bắt buộc; các skill nguồn cũng đều có cảnh báo này). Mục đích hợp lệ: app
của bạn, lab (OWASP UnCrackable/CTF), engagement được ủy quyền, nghiên cứu
học thuật trên bản sao không phân phối. Bypass DRM/attestation của app
thương mại để phân phối nằm ngoài phạm vi.

### Ghi công
- `ptn1411/skill`, `smartworldarafath/REA_Skill` (MIT), `morluto/rea` (MIT),
  `anatoly505/ios-reverse-skills` (Unlicense, kế thừa
  `incogbyte/iOS-reverse-engineering-claude-skill`), `incogbyte` (Unlicense).
- Bổ sung từ: apktool documentation, HackTricks smali, Cywarx APK tampering
  guide, apklint controlled lab, quy trình re-sign IPA (AltStore/Sideloadly/
  fastlane), OWASP MASTG.
