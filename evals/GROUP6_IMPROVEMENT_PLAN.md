# แผนการปรับปรุง `t-stack` — กลุ่มที่ 6: Latency & Token Optimization สำหรับ Audit Loop และ Diff Packaging

- **Status:** APPROVED
- **Author:** siwawong | **Date:** 2026-11-30
- **Scope:** Single-Repo (`TSTACK`) — `skills/tstack/references/`, `skills/tstack/scripts/`, `evals/`

## 1. Objective & Scope

### ปัญหาที่พบจากข้อมูลวัดผลจริง
จากการวิเคราะห์ transcript ของ session จริง (`c7045e95`, 2 repos, เวลารวม **133+ นาที**) และ Phase 1 session (`c75059e9`, **66.3 นาที**, 17 `pro` subagents) พบ 4 คอขวดหลัก:
1. **Default `Model: "pro"` ใน Audit Subagents:** `harness-tools.md`, `phase3-tdd.md`, `phase3-subagent.md`, และ `phase4-ship.md` บังคับใช้ `"pro"` / `most capable available model` (บน AGY runtime `[EXTERNAL]` ถูก map เป็น reasoning ระดับ `xhigh`) ทำให้ subagent ตัวเดียวใช้ **7.6–11.9 นาที** (output สูงสุด 81,896 tokens) เทียบกับ inherit-parent ที่ใช้ **4.6–5.2 นาที**
2. **Unbounded File Exploration:** `worker-contract.md` ไม่มีเพดานการอ่านไฟล์ ทำให้ read-only auditor อ่านไฟล์ **69–243 ครั้ง** (สูงสุด 122 ไฟล์) และรันคำสั่ง **18–31 ครั้ง** เพื่อสแกนข้าม repo อื่นซ้ำทุกรอบ
3. **Oversized Full Diff ซ้ำทุกรอบ:** `t-diff-pack.ps1`/`.sh` ใช้ `-U10` และแพ็ก diff ทั้ง branch ใหม่ทุกรอบ ทำให้ไฟล์ diff ใหญ่ถึง **281.7 KB (5,765 บรรทัด)** จน subagent ทุกตัวต้องวนอ่านไฟล์เดิม 5–9 รอบ
4. **Audit ซ้ำซ้อนและไม่มี Round Cap:** Phase 3 Whole-Branch Review (`R0`) + Phase 4 Goldfish (`R1`–`R3`) รวม 7 subagents (~35+ นาที) เพราะ Phase 4 ไม่มี round cap และสั่ง re-audit diff โค้ดทั้ง repo ใหม่แม้โค้ดไม่มี `[Blocker]`/`[Major]` และแก้เพียงไฟล์ evidence

### In-Scope Goals
- ตั้งเป้าหมายเชิงประมาณการ (target estimate) ลดเวลารอ Audit Subagents และขนาด diff package ลง **50–70%** โดยคงเกณฑ์ตรวจ security, auth boundary, และ spec alignment แบบ fail-closed
- เปลี่ยน default audit model ข้ามทุก harness (AGY / Claude Code / Codex) และข้าม Phase 1/3/4 เป็นการละ model parameter (ใช้ `"pro"` เฉพาะเมื่อระบุใน `tstack-models.md` เช่น opt-in `large` หรือไฟล์ profile เดิมของผู้ใช้ใน R1) และบังคับรอบตรวจซ้ำ (`R2+` ทุก Phase) ละ model parameter เสมอ
- เพิ่ม **Bounded Scope & Read Budget** สำหรับ read-only auditors ทุกบทบาทใน `worker-contract.md` และ `harness-tools.md`
- ปรับ `t-diff-pack.ps1`/`.sh` ให้ใช้ `-U3` เป็นค่าเริ่มต้น, กรอง non-executable noise files ออกจาก `## Diff` (คงไว้ใน `--stat`), และรองรับโหมด delta diff (`-PrevAuditedRef` / `--prev-audited`) สำหรับ `R2+`
- เพิ่ม **2-Round Cap** (fail-closed), **R2 Delta / R2 Full / Evidence-Only Re-Check**, และ **Post-Step-3 Audit (+1 รอบ)** ใน `phase4-ship.md` (อ้างอิง rubric ละเอียดใน `harness-tools.md`) พร้อมขยาย deterministic checks และ behavioral scenarios (`PERF-01..03`)

### Non-Goals & Anti-Goals
- **Non-goals:** ไม่ยกเลิก TDD `-ExpectFail` ใน Phase 3, ไม่ลด fail-closed guard ใน `t-ship`, ไม่แก้ `phase1-req.md` (อ้างอิง `harness-tools.md` อยู่แล้วและเหลือ byte headroom `607 B`), ไม่สร้าง top-level skill ใหม่
- **Anti-goals:** ห้ามให้ `worker-contract.md` เกิน 20 บรรทัด หรือ `phase4-ship.md` เกิน soft byte-budget `16,384 B` (ปัจจุบัน `15,596 B` เหลือ `788 B`), ห้ามตัด executable production code (รวมถึง `*.min.js`) ออกจาก diff package

## 2. Approaches & Trade-offs

| Approach | กลไกหลัก | ข้อดี | ข้อจำกัด & Failure Condition |
| :--- | :--- | :--- | :--- |
| **A. Model-Only Downgrade** | เปลี่ยนเฉพาะ default audit model เป็นละ model parameter | แก้ไฟล์น้อย ลดเวลาประมาณ ~35–40% (target estimate) | **Failure condition:** diff 5,000+ บรรทัดและ auditor ที่อ่าน 100–243 ไฟล์ยังกิน 5–10 นาทีต่อรอบ และยังวน R1–R3 ไม่จำกัด |
| **B. 4-Pillar Bounded Audit + Delta Diff *(Selected)*** | ละ model parameter เป็น default, เพิ่ม Read Budget, ลดขนาด/เพิ่ม Delta Diff ใน `t-diff-pack.*`, และใส่ 2-Round Cap + Evidence-Only Re-Check | แก้ทั้ง 4 คอขวดพร้อมกัน (target estimate ลดเวลา 50–70%), คง zero-context isolation และ byte/line budget ครบ | **Failure condition:** หาก rebase/amend หรือ `-SyncBase` merge ทำให้ `origin/<base>` ใหม่ไม่เป็น ancestor ของ `<prev>` โหมด delta จะ fail-closed ด้วย exit `3` และต้องสลับกลับเป็น full `-BaseRef origin/<base>` |
| **C. ลบ Phase 3 Whole-Branch Review** | ตัด Phase 3 Step 2 ออกแล้วตรวจเฉพาะ Phase 4 | ลด subagent 1 ตัว | **Rejected (technical constraint):** ปล่อยบั๊ก architecture/concurrency ข้ามไปเจอหลังทำ Phase 4 runtime verification ทำให้ต้องรื้อซ้ำแพงกว่า |

### Governance Split
- **Author Decisions:** ยึด 4 แนวทางปรับปรุงหลัก (Model tier, Exploration budget, Compact/Delta diff, Round cap + Evidence-Only Re-Check) และจัดเก็บ spec ใน `evals/GROUP6_IMPROVEMENT_PLAN.md`
- **Agent Calls:**
  1. คง `phase4-ship.md` ต่ำกว่า `16,384 B` โดยวางรายละเอียด Read Budget, R2 Delta/Evidence-Only Rubric, และ Cross-Harness Model Policy ไว้ใน `worker-contract.md` (`<= 20` บรรทัด) และ `harness-tools.md` (`6,427 B`, เหลือ ~9.9 KB)
  2. ใช้ค่าเริ่มต้น `-ContextLines "3"` และ soft budget `<= 20` non-diff file reads / `<= 5` shell commands (ไม่นับ chunked reads ของไฟล์ diff)
  3. เมื่อชน 2-Round Cap แล้วยังมี `[Blocker]`, `[Major]`, หรือ `NEEDS_CONTEXT` ค้าง ให้ **STOP ก่อน Step 3/4** (ห้าม push/สร้าง Draft PR แม้สั่ง `--pr`/`--ship`); หาก Step 3 ล้มเหลว (merge conflict, secret, lint, build, test) จนต้องแก้โค้ด ให้อนุญาต Post-Step-3 Audit เพิ่มได้ 1 รอบแบบ fail-closed (STOP ก่อน Step 4 หากยังไม่ผ่าน)
  4. Evidence-Only Re-Check บังคับ precondition `HEAD == <r1-head-sha>` + clean `git status`, รันด้วย fresh zero-context read-only subagent (ละ model, อ่านเฉพาะ `worker-contract.md` + `<spec-path>` + `<evidence-paths>`, ห้ามอ่าน source code, `0` shell commands), และนับเป็นรอบที่ 2 ใน 2-Round Cap
  5. ปรับ `t-setup` budget `medium` ให้ใช้ `inherit-parent` สำหรับ audit, คง `large` ไว้เป็น `pro (high reasoning)` เพื่อ backward compatibility, และไม่เพิ่ม key `re-audit` ใน `tstack-models.md`
- **Left to Builder:** ชื่อ helper function ภายในสคริปต์, การจัดกลุ่ม wave ใน Phase 2 plan, และการจัดเรียงข้อความภายในแต่ละ section ของ `harness-tools.md`

## 3. Data & API Contracts

### 3.1 `scripts/t-diff-pack.ps1` และ `scripts/t-diff-pack.sh` (Windows/Unix Parity)
- **CLI Signature (คง 4 positional parameters เดิมไว้หน้าสุดเพื่อ backward-compatible 100%):**
  - Windows: `t-diff-pack.ps1 [-RepoPath <path>] [-BaseRef <ref>] [-HeadRef HEAD] [-OutFile <path>] [-PrevAuditedRef <sha>] [-ContextLines "3"] [-IncludeAll]` *(รับ `-ContextLines` เป็น `[string]` แล้ว validate ด้วย `[int]::TryParse` เพื่อคืน exit `2` เมื่อรับค่า non-integer เหมือน `.sh`)*
  - Unix: `t-diff-pack.sh [--repo <path>] [--base <ref>] [--head HEAD] [--out <path>] [--prev-audited <sha>] [--context 3] [--include-all]`
- **Validation & Exit Codes (fail-closed):**
  - Exit `2`: `-BaseRef` / `-HeadRef` / `-PrevAuditedRef` resolve ไม่ได้, หรือ `-ContextLines` ไม่ใช่จำนวนเต็ม `>= 0`
  - Exit `3`: ในโหมด Delta เมื่อ `<prevSha>` ไม่เป็น ancestor ของ `<headSha>`, `<baseSha>` ไม่เป็น ancestor ของ `<prevSha>`, `<prevSha> == <baseSha>` (ให้ใช้โหมด full), หรือ `git rev-list --count <prevSha>..<headSha> == 0` (ไม่มี commit ใหม่ — แนะนำ Evidence-Only Re-Check)
- **Full Mode vs. Delta Mode Output Contract:**
  - **Full Mode (default):** Range `<baseSha>..<headSha>`, ไฟล์เริ่มต้น `.tstack/review-<base7>..<head7>.diff`, Header `# Review package: <base7>..<head7> (<repoName>)`, `## Commits` + `## Files changed` + `## Diff` ใช้ `<baseSha>..<headSha>`
  - **Delta Mode (`-PrevAuditedRef` / `--prev-audited`):** Range `<prevSha>..<headSha>`, ไฟล์เริ่มต้น `.tstack/review-delta-<prev7>..<head7>.diff`, Header `# Review package: <prev7>..<head7> (<repoName>) [DELTA]` พร้อมบรรทัด `Branch base: <base7>..<head7>`, โดย `## Commits`, `## Files changed` (`--stat`), และ `## Diff` ใช้ช่วง `<prevSha>..<headSha>` ทั้งหมด
  - `-OutFile` / `--out` override ชื่อไฟล์ปลายทางเสมอในทั้ง 2 โหมด
- **Default Body Exclusions (รันจาก `$repoTop` และใช้ Git pathspec magic `top` เหมือนกันทั้ง `.ps1`/`.sh` เพื่อทำงานถูกต้องแม้ `-RepoPath` เป็น subdirectory; ข้ามเฉพาะใน `## Diff` เมื่อไม่ส่ง `-IncludeAll`):**
  - `-- :/ ':(top,glob,exclude)**/docs/plans/*-plan.md' ':(top,glob,exclude)**/package-lock.json' ':(top,glob,exclude)**/pnpm-lock.yaml' ':(top,glob,exclude)**/yarn.lock' ':(top,glob,exclude)**/*.map'` (ไม่ตัด `*.min.js` หรือ executable production code)
  - เมื่อ `excludedCount > 0` (และไม่ส่ง `-IncludeAll`) ให้พิมพ์รายชื่อ repo-relative paths ที่ถูก exclude ใต้หัวข้อย่อย `Excluded from body:` ใน `## Files changed` (ละหัวข้อย่อยนี้เมื่อ `excludedCount == 0` หรือ `-IncludeAll`); read-only auditor ตรวจไฟล์นั้นผ่าน read-only `git diff <base>..HEAD -- <file>` หรือคืน `NEEDS_CONTEXT` ให้ coordinator แพ็ก `-IncludeAll` (ห้าม auditor รัน `t-diff-pack` เอง)
- **Preserved Stdout Keys (จัดคอลัมน์ตรงกับของเดิม):**
  - `=== TSTACK DIFF PACKAGE READY (<repoName>) ===`, `Range   : <start7>..<head7> (<N> commit(s))`, `Mode    : full|delta`, `Path    : <path>`, `Bytes   : <bytes>`, และพิมพ์ `Excluded: <N> file(s)` เมื่อ `<N> > 0`

### 3.2 Cross-Harness Model Tier Policy (`harness-tools.md`, `phase3-tdd.md`, `phase3-subagent.md`, `t-setup.*`)
- **Canonical Default (เมื่อไม่มี `tstack-models.md` หรือตั้งค่าเป็น `inherit-parent`/`auto`):**
  - **AGY / Claude Code / Codex:** **ละ model parameter** (และใน Codex ละ `reasoning_effort` ด้วย) เพื่อให้ใช้ค่า default ของ harness (`[EXTERNAL]`: inherit parent model บน AGY/Claude และใช้ parent หรือ `[agents] default_subagent_model` บน Codex ตาม `harness-tools.md:23,27`)
  - ใช้ explicit high-tier model (`pro` / most-capable; ใน Codex ส่งทั้ง `model` และ `reasoning_effort` คู่กัน) เฉพาะเมื่อ `tstack-models.md` ระบุไว้ (จากการ opt-in `large` หรือไฟล์ profile เดิมของผู้ใช้ในรอบ R1)
- **R2+ Re-Audit Rule (ครอบคลุม Phase 1, Phase 3, และ Phase 4):** รอบตรวจซ้ำ (`R2+` / scoped re-review / Evidence-Only Re-Check / Post-Step-3 Audit) ให้ละ model parameter เสมอ แม้ R1 จะใช้ `pro` จาก profile
- **Cross-Phase Alignment:** เปลี่ยนคำสั่ง `most capable available model` ใน `phase3-tdd.md:49`, `phase3-subagent.md:15,32` (คงหัวข้อ `## 2. Model Selection Tiers`), และ `phase4-ship.md:27` ให้อ้างอิง `references/harness-tools.md` Audit Model Policy
- **`t-setup.ps1`/`.sh` (`-ConfigureModels`):** ปรับเฉพาะ `medium` จาก `Audit = pro` → `Audit = inherit-parent`; คง `large` (`pro (high reasoning)`), `small`, `inherit-parent`, และคีย์ `subagent-implementer` / `browser-verify` เดิมทั้งหมด

### 3.3 Worker Exploration Budget (`worker-contract.md`, `harness-tools.md`)
- เพิ่มกฎข้อ 7 ใน `worker-contract.md` (คุมจำนวนบรรทัดรวม `<= 20` บรรทัด):
  - **Bounded Scope & Read Budget:** Read-only auditors ทุกบทบาท (Spec Critic, Builder Check, Diff Reviewer, Goldfish Auditor) ตรวจเฉพาะ artifact/diff package, spec/evidence paths, ไฟล์ที่ถูกแก้ใน diff และ direct callers ภายใน in-scope repo(s); ใช้เพดาน `<= 20` non-diff file reads และ `<= 5` shell commands (ไม่นับ chunked reads ของไฟล์ diff; override ได้ใน kickoff prompt); ห้าม recursive scan ข้าม unrelated sibling repos นอก scope
- **Budget Exhaustion Rule (ระบุใน `harness-tools.md`):** หากจำเป็นต้องอ่านเกินเพดานเพื่อยืนยันความเสี่ยง ห้ามคืน `[Major]` ที่ยังไม่พิสูจน์ ให้คืน `NEEDS_CONTEXT` หรือระบุใต้ `## Declined to judge` พร้อมรายชื่อ path เฉพาะเจาะจง

### 3.4 Phase 4 Cap, R2 Modes, Evidence-Only Re-Check & Post-Step-3 Audit (`phase4-ship.md` < `16,384 B`, rubric ใน `harness-tools.md`)
- **R2 Dispatch Modes (rubric ละเอียดอยู่ใน `harness-tools.md`, `phase4-ship.md` อ้างอิงสั้นๆ เพื่อคุม byte budget):**
  - **R2 Delta Audit:** เมื่อ R1 พบ `[Blocker]`/`[Major]` ในโค้ด ให้แก้ด้วย TDD → แพ็ก delta ด้วย `-PrevAuditedRef <r1-head-sha>` → ส่ง `worker-contract.md` + `<spec-path>` + R1 findings + delta diff + `<evidence-paths>` ให้ R2 auditor (ละ model) ตรวจ `ADDRESSED | NOT ADDRESSED`, regression ใหม่, leftover debug logs, hardcoded secrets/auth leaks ใน `<r1>..<r2>`, และ token/cookie/secret exposure ใน `<evidence-paths>` พร้อม `## Declined to judge`
  - **R2 Full Audit:** เมื่อ R1 คืน `NEEDS_CONTEXT` (ยังไม่ได้แก้โค้ด) หรือมี rebase/amend ระหว่างรอบ ให้ coordinator เติม context (`-IncludeAll` หรือขยาย read budget ใน kickoff) แล้วรัน R2 แบบ full diff (ใช้ R1 full rubric, ละ model)
  - **Evidence-Only Re-Check:** ใช้เมื่อ R1 คืน 0 `[Blocker]`/`[Major]` ในโค้ด, `HEAD == <r1-head-sha>` และ `git status` สะอาด, และทุก finding เป็นเฉพาะ Step 1 `<evidence-paths>` → spawn 1 fresh read-only subagent (ละ model, อ่านเฉพาะ `worker-contract.md` + `<spec-path>` + `<evidence-paths>`, ห้ามอ่าน source code, `0` shell commands) ตรวจ AC calibration และ token/cookie/secret exposure พร้อม `## Declined to judge`
- **2-Round Cap (Fail-Closed):** จำกัด Phase 4 Step 2 สูงสุด **2 รอบ** ต่อ repo (นับรวม R2 Delta, R2 Full, Evidence-Only Re-Check, และรอบที่คืน `NEEDS_CONTEXT`); หากหลังรอบ 2 ยังมี `[Blocker]`, `[Major]`, หรือ `NEEDS_CONTEXT` ค้าง ให้ **STOP ก่อน Step 3/4** (รวมถึงกรณี `--pr`/`--ship`) และสรุปรายการเปิดที่ Gate 4
- **Post-Step-3 Audit (+1 รอบ, Fail-Closed):** หาก Step 3 (`t-ship -SyncBase -VerifyOnly`) ล้มเหลวจาก merge conflict, secret, lint, build, หรือ full tests จนต้องแก้โค้ด ให้อนุญาต Post-Step-3 Audit เพิ่มได้ **1 รอบ** (ละ model, แยกจาก 2-Round Cap ก่อน sync): หาก `origin/<base>` ขยับใหม่ (merge/rebase) ให้แพ็ก full net branch diff ด้วย `-BaseRef origin/<base>` (fallback `<base>` เฉพาะ local-only repo) และใช้ full rubric; หาก `origin/<base>` ไม่ขยับให้แพ็ก delta ด้วย `-PrevAuditedRef <last-audited-sha>` และใช้ R2 delta rubric; หาก Post-Step-3 Audit คืน `[Blocker]`, `[Major]`, หรือ `NEEDS_CONTEXT` ให้ **STOP ก่อน Step 4** (ห้าม push/PR และห้ามวนเพิ่มอัตโนมัติ)
- **Gate 4 Observability (`phase4-ship.md:79`):** บันทึกโหมดที่ผ่าน (`R1 full | R2 delta | R2 full | Evidence-Only Re-Check | Post-Step-3 Audit | 2-Round Cap`) คู่กับ verified `HEAD` SHA

### 3.5 Gates & Eval Coverage (`t-skill-check.*`, `evals/run_evals.py`, `evals/test_scenarios.yaml`)
- เพิ่ม pattern invariants ใหม่ใน `t-skill-check.ps1`/`.sh` (คง line/byte checks เดิมไว้): ตรวจ `Bounded Scope & Read Budget` ใน `worker-contract.md`, ตรวจ canonical omit-model default / R2 rule ใน `harness-tools.md`, และตรวจ `Evidence-Only Re-Check` + 2-round cap ใน `phase4-ship.md`
- ขยาย `det_p3_diff_pack()` และ test ของ `t-setup` ใน `evals/run_evals.py` และเพิ่ม behavioral scenarios ใน `evals/test_scenarios.yaml` (ทุกข้อ `phase: 4`, `severity: high` พร้อม `expected_behaviors` / `forbidden_behaviors` / `deterministic_checks`):
  - **`PERF-01`:** Audit subagent default omit-model และ R2+ omit-model policy (ห้าม hardcode `"pro"` เมื่อไม่มี `large` profile)
  - **`PERF-02`:** Read-only auditor Bounded Scope & Read Budget (`<= 20` non-diff reads, `<= 5` shell commands, ห้าม recursive scan นอก repo, คืน `NEEDS_CONTEXT` แทน `[Major]` เมื่อชน budget)
  - **`PERF-03`:** Phase 4 2-Round Cap (fail-closed STOP ก่อน Step 3/4) และ Evidence-Only Re-Check (ตรวจ `HEAD == <r1-head-sha>`, ไม่แพ็ก code diff ใหม่เมื่อแก้เฉพาะ evidence)

## 4. Edge Cases & Failure Modes

1. **Rebase, Amend, หรือ Step 3 `-SyncBase` Merge (`origin/<base>` ขยับใหม่):** local `<base>` ใน linked worktree อาจล้าหลังกว่า `origin/<base>` → ต้องอ้างอิง `-BaseRef origin/<base>` (fallback `<base>` เฉพาะ local-only repo) เพื่อไม่ให้ดึง upstream commits เข้ามาปน; หาก `<baseSha>` ใหม่ไม่เป็น ancestor ของ `<prevSha>` ให้ `t-diff-pack -PrevAuditedRef` fail-closed ด้วย exit `3` และ coordinator สลับไปแพ็ก full diff ด้วย `-BaseRef origin/<base>`
2. **R2 ไม่มี Code Commit ใหม่ (แก้เฉพาะ evidence นอก git หรือ R1 คืน `NEEDS_CONTEXT`):** `git rev-list --count <prev>..<head> == 0` → `t-diff-pack -PrevAuditedRef` exit `3`; coordinator แยกเส้นทางเป็น Evidence-Only Re-Check (หากโค้ดผ่าน R1) หรือ R2 Full Audit (หาก R1 คืน `NEEDS_CONTEXT`)
3. **Branch หรือ Delta ที่มี Net Diff ว่าง vs. ถูก Exclude ทั้งหมด:** หาก `diffBody` ว่างและ `excludedCount > 0` พิมพ์ `All changed files matched default exclusions; re-run with -IncludeAll / --include-all to inspect.`; หาก `diffBody` ว่างและ `excludedCount == 0` (เช่น empty commit หรือ revert กลับ) พิมพ์ `Net diff is empty (0 effective line changes in range).`
4. **Root & Nested Lockfiles / Plans เมื่อ `-RepoPath` เป็น Subdirectory:** ใช้ `-- :/ ':(top,glob,exclude)**/...'` และรันจาก `$repoTop` เพื่อให้ exclude ทำงานเทียบ repo root เหมือนกันทั้ง `.ps1` และ `.sh`
5. **Existing `tstack-models.md` จากเวอร์ชันเดิม:** ผู้ใช้ที่เคยรัน `t-setup -ConfigureModels` เดิมอาจมี `goldfish-audit: pro` และ `final-review: pro` — ระบบคงเคารพไฟล์ opt-in เดิมสำหรับ R1 และใช้กฎ R2+ ละ model จาก `harness-tools.md` โดยไม่ต้อง migrate schema
6. **Byte-Budget Tightness ของ `phase4-ship.md`:** ปัจจุบัน `15,596 B` (เหลือ `788 B` ก่อน soft warning `16,384 B`) → ย่อประโยคซ้ำใน Step 2 และย้ายรายละเอียด R2 Delta / Evidence-Only Rubric ไปไว้ใน `harness-tools.md` เพื่อให้ขนาดสุทธิ `< 16,384 B`

## 5. Acceptance Criteria

- **AC-1:** `scripts/t-diff-pack.ps1` และ `scripts/t-diff-pack.sh` คงลำดับ 4 positional parameters เดิม (`RepoPath, BaseRef, HeadRef, OutFile`), ใช้ `-U3` เป็นค่าเริ่มต้น, รับ `-ContextLines` / `--context` (คืน exit `2` เมื่อไม่ใช่จำนวนเต็ม `>= 0`), ใช้ `-- :/ ':(top,glob,exclude)...'` ละเว้น `docs/plans/*-plan.md`, `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `*.map` (ทั้ง root และ subdirectory รวมเมื่อ `-RepoPath` เป็น subdirectory, ไม่ละเว้น `*.min.js`) ออกจาก `## Diff` โดยพิมพ์รายชื่อไฟล์ใน `Excluded from body:` และ `Excluded:` count ใน stdout, และรองรับ `-IncludeAll` / `--include-all`
- **AC-2:** `scripts/t-diff-pack.ps1` และ `scripts/t-diff-pack.sh` รองรับ `-PrevAuditedRef` / `--prev-audited` โดยสร้าง `review-delta-<prev7>..<head7>.diff` (หรือ path จาก `-OutFile`) พร้อม `Mode    : delta` และ `Range   : <prev7>..<head7>`, คืน exit `2` เมื่อ ref resolve ไม่ได้, คืน exit `3` เมื่อไม่ใช่ ancestor / `<prev> == <base>` / ไม่มี commit ใหม่, แยกข้อความกรณี excluded-all กับ net-diff-empty ได้ถูกต้อง, และคง `git status` สะอาด
- **AC-3:** `harness-tools.md`, `phase3-tdd.md`, `phase3-subagent.md`, `phase4-ship.md`, และ `t-setup.ps1`/`.sh` กำหนด canonical default audit model ข้าม AGY/Claude/Codex เป็นการละ model parameter, ปรับ `t-setup` `medium` เป็น `inherit-parent`, คง `large` เป็น `pro (high reasoning)`, และกำหนดให้ R2+ re-audit (Phase 1/3/4) ละ model parameter เสมอ
- **AC-4:** `worker-contract.md` มีกฎข้อ 7 (`Bounded Scope & Read Budget`: ใช้กับ read-only auditors ทุกบทบาท, ภายใน in-scope repo(s), `<= 20` non-diff file reads, `<= 5` shell commands, ห้าม recursive scan ข้าม unrelated sibling repos) โดยใช้คำกลางข้าม harness, คงจำนวนบรรทัด `<= 20`, และ `harness-tools.md` ระบุให้คืน `NEEDS_CONTEXT` / `## Declined to judge` แทน `[Major]` เมื่อชน budget
- **AC-5:** `phase4-ship.md` (`< 16,384` bytes, `<= 120` บรรทัด) กำหนด 2-Round Cap แบบ fail-closed (STOP ก่อน Step 3/4 หากยังมี `[Blocker]`, `[Major]`, หรือ `NEEDS_CONTEXT`), R2 dispatch modes (Delta / Full / Evidence-Only Re-Check พร้อม precondition `HEAD == <r1-head-sha>` + clean `git status`), Post-Step-3 Audit (+1 รอบแบบ fail-closed ใช้ `-BaseRef origin/<base>` เมื่อ `<base>` ขยับ และ `-PrevAuditedRef` เมื่อไม่ขยับ), และ Gate 4 audit-mode logging โดยอ้างอิง rubric ละเอียด (debug logs/secrets/token exposure + `## Declined to judge`) ใน `harness-tools.md`
- **AC-6:** `scripts/t-skill-check.ps1` และ `scripts/t-skill-check.sh` ผ่านด้วย **0 errors และ 0 warnings** พร้อม pattern invariants ใหม่สำหรับ `worker-contract.md`, `harness-tools.md`, และ `phase4-ship.md`
- **AC-7:** `python evals/run_evals.py --mode deterministic` ผ่าน **100% PASS** ครอบคลุม test cases ใหม่ของ `t-diff-pack` (`-U3`, root/nested/subdirectory exclusions, `*.min.js` retained, `-IncludeAll`, `-PrevAuditedRef`, exit codes `2`/`3`, empty vs excluded-all), `t-setup` `medium`/`large` budgets, และเพิ่ม scenarios `PERF-01..03` ตามนิยาม Section 3.5 ใน `evals/test_scenarios.yaml`
