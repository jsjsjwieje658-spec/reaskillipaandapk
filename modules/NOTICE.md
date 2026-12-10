# NOTICE — attribution & licenses of vendored modules

The files under `modules/upstream/` are **verbatim copies** pulled from their
upstream repositories on 2026-12-10, kept as-is so this skill carries the
original deep content instead of a paraphrase. Path placeholders inside them
(`${IOS_RE_SKILL_ROOT}`, `${CLAUDE_PLUGIN_ROOT}`, `scripts/...`) refer to the
*upstream* layouts — rewrite them to this skill's paths when executing.

| Source | Upstream | License | Files vendored |
|---|---|---|---|
| iOS 14-phase methodology (METHODOLOGY.md + references/) | [anatoly505/ios-reverse-skills](https://github.com/anatoly505/ios-reverse-skills) (itself derived from incogbyte, Unlicense) | **Unlicense** (public domain) | 28 reference docs (binary-patching, arm-assembly-primer, call-flow-analysis, anti-tampering, api-extraction, decryption, frida, masg crosswalk, macho-internals, swift-reversing, …) |
| iOS RE Claude skill (references/) | [incogbyte/iOS-reverse-engineering-claude-skill](https://github.com/incogbyte/iOS-reverse-engineering-claude-skill) | **Unlicense** | 8 docs (cloud-secrets-patterns 389 lines, setup-guide, class-dump, call-flow, api-extraction, anti-tampering, reversing-tools, sdk-fingerprinting) |
| Authorized Artifact Auditor (policy + Android patterns + related skills) | [ptn1411/skill](https://github.com/ptn1411/skill) | No LICENSE file in repo → **personal-use reference only, full credit to ptn1411**; do not redistribute these 5 files | MASTER_POLICY.md, android_pentest_patterns.md, binary-protection-bypass/SKILL.md, anti-debugging-techniques/SKILL.md, binary-identifier/SKILL.md |
| REA MCP (docs) | [morluto/rea](https://github.com/morluto/rea) | **MIT** | supported-targets.md, cli.md, mcp-contracts.md |
| REA_Skill core skills | [smartworldarafath/REA_Skill](https://github.com/smartworldarafath/REA_Skill) | **MIT** | rea-mobile-app-recovery, rea-universal-orchestrator, rea-anti-evasion, rea-full-code-recovery, rea-owner-authorization, rea-personal-use-authorization (SKILL.md) |
| Expert RE methodology modules | [r00tedbrain-backup/skills](https://github.com/r00tedbrain-backup/skills) | **MIT** | SKILL.md, static-analysis.md, dynamic-debugging.md, android-re.md, ios-re.md |
| Surgical APK patch skill (FULL) | [zzusec/apk-reverse](https://github.com/zzusec/apk-reverse) (fork of newliver666/apk-reverse) | **MIT** | entire skill dir: SKILL.md, references/, **128 files incl. scripts/ (repack.py, patch_smali.py, smtool.py, so_constpatch.py, dexpatch/, frida hooks…)** |
| Official ipsw skill (Apple RE) | [blacktop/ipsw-skill](https://github.com/blacktop/ipsw-skill) | **MIT** | `ipsw/` skill: SKILL.md + references (class-dump, macho incl. **signing & patching**, dyld, kernel, entitlements) |
| Mobile RE collection (APK+IPA) | [zhaoxuya520/reverse-skill](https://github.com/zhaoxuya520/reverse-skill) | **MIT** | selected: `mobile-reverse/` (incl. **ios-reverse-guide.md**, frida-objection-deep, anti-detection-bypass), `apk-reverse/`, `reverse-engineering/`, `radare2/`, `ghidra-reverse/`, `ida-reverse/`, `field-journal/` (real case studies), master routing |
| Phone-based APK RE skill | [xiaotianya14/apk-reverse-skill](https://github.com/xiaotianya14/apk-reverse-skill) | **MIT** | SKILL.md, scripts/ (decode/build_sign/manifest_summary/find_api_calls + frida), references/ (patch-patterns.md) |
| Mobile reverse + patch commands | [alvinhayy/Mobile-ReverseSkill](https://github.com/alvinhayy/Mobile-ReverseSkill) | **MIT** | `reverse-engineer/` (APK+IPA static), `mobile-vuln-hunt/`, commands/ (**patch-apk.md**, pull-apps.md, merge-apks.md, frida-run.md, re-static.md…) |
| Mobile app reverse (replication) | [b0ydeptraj/Relay-kit](https://github.com/b0ydeptraj/Relay-kit) | No LICENSE file → **personal-use reference only, credit b0ydeptraj** | `mobile-app-reverse/SKILL.md` (APK/IPA decompile, pinning bypass, signing replication), `mmo-mobile-app-automation/SKILL.md` |

Additionally, SKILL.md and `references/` were informed by (not copied from):
apktool official docs & FAQ, HackTricks "Smali — Decompiling, Modifying,
Compiling", Cywarx "APK Code Tampering & Smali Patching", apklint "Controlled
Lab Workflow", apklint/golinuxcloud apktool tutorials, AltStore/Sideloadly/
fastlane re-signing guides, OWASP MASTG/MASVS.

Originals remain © their authors under the licenses above. This aggregation
is for the user's personal skill; if you redistribute it, keep this NOTICE
intact and honor the MIT/Unlicense/attribution terms.
