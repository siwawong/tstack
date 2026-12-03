# Atomic Implementation Plan: Group 6 Latency & Token Optimization

- **Goal:** ลด latency และขนาด diff ของ `tstack` audit loop ตาม [evals/GROUP6_IMPROVEMENT_PLAN.md](../../evals/GROUP6_IMPROVEMENT_PLAN.md) (`Status: APPROVED`) โดยคงเกณฑ์ fail-closed และ byte/line budgets ทุกข้อ
- **Repo:** `TSTACK`
- **Spec Reference:** `evals/GROUP6_IMPROVEMENT_PLAN.md` (`Status: APPROVED`)
- **Worktree Path & Branch:** `C:/Works/TSTACK.feat-group6-latency-optimization` (`feat/group6-latency-optimization`)
- **Cross-Repo Order/Dependencies:** `None`
- **Upstream-SHA:** `None`
- **Baseline:** `PASS` (`t-skill-check.ps1`: `0 errors, 0 warnings`; `python evals/run_evals.py --mode deterministic`: `10/10 PASS, 0 SKIP, 0 FAIL`, 28 behavioral scenarios validated)
- **Global Constraints:**
  - Windows (`.ps1`) และ Unix (`.sh`) parity 100% ทุกสคริปต์ที่แก้ไข (`t-diff-pack.*`, `t-setup.*`, `t-skill-check.*`)
  - คุมขนาดไฟล์: `worker-contract.md <= 20` lines, `harness-tools.md <= 90` lines, `phase4-ship.md < 16,384 B` และ `<= 120` lines (0 errors, 0 warnings ใน `t-skill-check`)
  - คงลำดับ positional parameters เดิม 4 ตัวแรก (`RepoPath, BaseRef, HeadRef, OutFile`) และ stdout contract keys เดิมของ `t-diff-pack`
  - ห้ามตัด executable production code (รวมถึง `*.min.js`) ออกจาก `## Diff`

## Review Focus
1. **Subdirectory `-RepoPath` + Pathspec `top`:** เมื่อรัน `t-diff-pack` โดยชี้ `-RepoPath` ไปยัง subdirectory (เช่น `skills/`) pathspec `-- :/ ':(top,glob,exclude)**/...'` (รันจาก `$repoTop`) ต้องยัง exclude ทั้ง root และ nested lockfiles/plans/sourcemaps โดยคง `*.min.js` ไว้ครบ
2. **Positional Parameter Compatibility:** การเรียก `t-diff-pack.ps1 <repo> <base> HEAD <out>` ต้องยังเขียนลง `<out>` ไม่ใช่ถูกตีความเป็น `-PrevAuditedRef`
3. **Invalid `-ContextLines` Exit Code Parity:** การส่ง `-ContextLines "abc"` หรือ `-ContextLines "-1"` ใน PowerShell ต้องคืน exit `2` (ผ่าน `[string]` + `[int]::TryParse`) ตรงกับ Bash `.sh`
4. **Delta Mode Edge Cases & Empty vs Excluded-All:** `-PrevAuditedRef` ที่ resolve ไม่ได้คืน exit `2`; non-ancestor / `<prev> == <base>` / 0 commits ใหม่คืน exit `3`; และแยกข้อความ `All changed files matched default exclusions...` กับ `Net diff is empty...` ได้แม่นยำ
5. **`phase4-ship.md` Tight Byte Budget (`788 B` headroom):** การเพิ่ม 2-Round Cap, R2 dispatch modes, Evidence-Only Re-Check, Post-Step-3 Audit, และ Gate 4 logging ต้องคุมขนาดสุทธิ `< 16,384 B` โดยไม่ทำลาย invariant เดิมใดๆ ใน `t-skill-check`

## Atomic Tasks

- [x] Task 1: ปรับ `t-diff-pack.ps1` และ `t-diff-pack.sh` ให้รองรับ `-U3`, Default Exclusions, `-IncludeAll`, และ Delta Mode (`-PrevAuditedRef`) (AC-1, AC-2)
  - `Files:` Modify `skills/tstack/scripts/t-diff-pack.ps1`, `skills/tstack/scripts/t-diff-pack.sh`; Test `evals/run_evals.py` (`det_p3_diff_pack`)
  - `Contract:`
    - PowerShell params (คงลำดับเดิม 4 ตัวแรก): `param([string]$RepoPath=".", [string]$BaseRef="", [string]$HeadRef="HEAD", [string]$OutFile="", [string]$PrevAuditedRef="", [string]$ContextLines="3", [switch]$IncludeAll)`
    - Bash flags: `--repo|-r`, `--base|-b`, `--head`, `--out|-o`, `--prev-audited`, `--context`, `--include-all`
    - Validation: `-ContextLines` non-integer หรือ `< 0` → exit `2`; unresolvable `-PrevAuditedRef` → exit `2`; non-ancestor `<prev>` หรือ `<base>` ไม่เป็น ancestor ของ `<prev>` หรือ `<prev> == <base>` หรือ `rev-list --count <prev>..<head> == 0` → exit `3` (พร้อมคำแนะนำ Evidence-Only Re-Check เมื่อ 0 commits)
    - Exclusions (รันจาก `$repoTop` เมื่อไม่ส่ง `-IncludeAll`): `-- :/ ':(top,glob,exclude)**/docs/plans/*-plan.md' ':(top,glob,exclude)**/package-lock.json' ':(top,glob,exclude)**/pnpm-lock.yaml' ':(top,glob,exclude)**/yarn.lock' ':(top,glob,exclude)**/*.map'` (คง `*.min.js` ไว้)
    - Output: Full `review-<base7>..<head7>.diff` (`Mode    : full`) / Delta `review-delta-<prev7>..<head7>.diff` (`Mode    : delta`, header `[DELTA]` + `Branch base: <base7>..<head7>`, `## Commits`/`## Files changed`/`## Diff` ใช้ `<prev>..<head>`); `-OutFile` override เสมอ; พิมพ์ `Excluded from body:` รายชื่อ path ใน `## Files changed` และ `Excluded: <N> file(s)` ใน stdout เมื่อ `excludedCount > 0`; แยกข้อความ `All changed files matched default exclusions...` vs `Net diff is empty...`
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P3-PACK --no-report` — ยืนยัน `-U3` ลดขนาด, root/nested/subdir exclusions, `*.min.js` retained, `-IncludeAll`, positional `OutFile`, `-PrevAuditedRef` delta + exit `2`/`3`, empty vs excluded-all, clean `git status`, และ `.sh` parity ผ่าน Git Bash

- [x] Task 2: ปรับ Model Budget `medium` ใน `t-setup.ps1` และ `t-setup.sh` (AC-3)
  - `Files:` Modify `skills/tstack/scripts/t-setup.ps1`, `skills/tstack/scripts/t-setup.sh`; Test `evals/run_evals.py` (`det_p0_doctor`)
  - `Contract:`
    - เปลี่ยนเฉพาะ `medium`: `Audit = "inherit-parent"` (เดิม `"pro"`)
    - คง `large` (`Audit = "pro (high reasoning)"`, `Impl = "inherit-parent"`, `Fast = "flash"`), `small`, `inherit-parent`, และคีย์ทั้ง 4 (`goldfish-audit`, `final-review`, `subagent-implementer`, `browser-verify`) เดิมทั้งหมด (ไม่เพิ่ม key `re-audit`)
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P0-01 --no-report` — เพิ่ม test รัน `t-setup.ps1` และ `t-setup.sh` (`-ConfigureModels -ModelBudget medium` และ `large`) ใน isolated temp `HOME`/`USERPROFILE` ยืนยัน `medium` เขียน `goldfish-audit: inherit-parent` และ `large` เขียน `goldfish-audit: pro (high reasoning)`

- [x] Task 3: เพิ่ม `Bounded Scope & Read Budget` ใน `worker-contract.md` และ Cross-Harness Model Policy + Audit Rubrics ใน `harness-tools.md` (AC-3, AC-4, AC-5)
  - `Files:` Modify `skills/tstack/references/worker-contract.md`, `skills/tstack/references/harness-tools.md`; Test `skills/tstack/scripts/t-skill-check.ps1`
  - `Contract:`
    - `worker-contract.md` (`<= 20` lines): เพิ่มกฎข้อ 7 `Bounded Scope & Read Budget` ครอบคลุม read-only auditors ทุกบทบาท, ภายใน `in-scope repo(s)`, เพดาน `<= 20` non-diff file reads และ `<= 5` shell commands (ไม่นับ chunked reads ของ diff; override ได้ใน kickoff), ห้าม recursive scan ข้าม unrelated sibling repos, ใช้คำกลางข้าม harness
    - `harness-tools.md` (`<= 90` lines):
      - ปรับแถว **Model Tier on Audit** ให้เป็น canonical omit-model default ข้าม AGY / Claude Code / Codex (`[EXTERNAL]` note รวมถึง Codex `[agents] default_subagent_model`; ส่ง explicit high-tier เฉพาะเมื่อ `tstack-models.md` กำหนดใน R1; Codex ส่ง `model` + `reasoning_effort` คู่กันเมื่อ opt-in)
      - เพิ่มกฎ `R2+ Re-Audit Rule` (Phase 1/3/4 ละ model parameter เสมอ) และ Budget Exhaustion Rule (คืน `NEEDS_CONTEXT` หรือระบุใน `## Declined to judge` แทน `[Major]`)
      - เพิ่มรายละเอียด rubric สำหรับ **R2 Delta Audit** (`ADDRESSED | NOT ADDRESSED`, regression, leftover debug logs, hardcoded secrets/auth leaks ใน `<r1>..<r2>`, token/cookie/secret exposure ใน `<evidence-paths>`, `## Declined to judge`) และ **Evidence-Only Re-Check** (`HEAD == <r1-head-sha>` + clean `git status`, อ่านเฉพาะ contract + spec + `<evidence-paths>`, ห้ามอ่าน source code, `0` shell commands, ตรวจ AC calibration + token/cookie/secret exposure + `## Declined to judge`)
  - `Test:` `powershell -ExecutionPolicy Bypass -File skills/tstack/scripts/t-skill-check.ps1` — ยืนยัน `worker-contract.md <= 20` lines, `harness-tools.md <= 90` lines, 0 errors, 0 warnings

- [x] Task 4: ปรับ Cross-Phase Audit Model Delegation ใน `phase3-tdd.md` และ `phase3-subagent.md` (AC-3)
  - `Files:` Modify `skills/tstack/references/phase3-tdd.md`, `skills/tstack/references/phase3-subagent.md`; Test `skills/tstack/scripts/t-skill-check.ps1`
  - `Contract:`
    - `phase3-tdd.md:49`: เปลี่ยน `on the **most capable available model**` เป็นอ้างอิง `references/harness-tools.md` Audit Model Policy (default omit-model; R2+ omit-model)
    - `phase3-subagent.md:15,32`: ปรับ `Final Whole-Branch Review` ให้อ้างอิง `references/harness-tools.md` Audit Model Policy โดยคงหัวข้อ `## 2. Model Selection Tiers` และ `< 16,384 B`
  - `Test:` `powershell -ExecutionPolicy Bypass -File skills/tstack/scripts/t-skill-check.ps1` — ยืนยัน `Model Selection Tiers` invariant และ 0 errors / 0 warnings

- [x] Task 5: เพิ่ม 2-Round Cap, R2 Modes, Evidence-Only Re-Check, Post-Step-3 Audit & Gate 4 Logging ใน `phase4-ship.md` (AC-3, AC-5)
  - `Files:` Modify `skills/tstack/references/phase4-ship.md`; Test `skills/tstack/scripts/t-skill-check.ps1`
  - `Contract:`
    - คุมขนาดไฟล์สุทธิ `< 16,384` bytes และ `<= 120` lines โดยย่อข้อความซ้ำใน Step 2 และอ้างอิง rubric ละเอียดใน `references/harness-tools.md`
    - เพิ่ม: (1) Audit Model delegation ไป `harness-tools.md`, (2) R2 dispatch modes (R2 Delta via `-PrevAuditedRef <r1-head-sha>`, R2 Full หลัง `NEEDS_CONTEXT`/rebase, Evidence-Only Re-Check เมื่อโค้ด 0 Blocker/Major + `HEAD == <r1-head-sha>` + clean `git status`), (3) **2-Round Cap** แบบ fail-closed (`STOP` ก่อน Step 3/4 หากยังมี `[Blocker]`, `[Major]`, หรือ `NEEDS_CONTEXT` แม้ส่ง `--pr`/`--ship`), (4) **Post-Step-3 Audit (+1 รอบ, fail-closed)** สำหรับทุก Step 3 code fix (ใช้ `-BaseRef origin/<base>` เมื่อ `<base>` ขยับ else `-PrevAuditedRef`; `STOP` ก่อน Step 4 หากไม่ผ่าน), และ (5) Gate 4 audit-mode logging (`R1 full | R2 delta | R2 full | Evidence-Only Re-Check | Post-Step-3 Audit | 2-Round Cap`)
  - `Test:` `powershell -ExecutionPolicy Bypass -File skills/tstack/scripts/t-skill-check.ps1` — ยืนยัน `phase4-ship.md < 16,384 B` (0 warnings!), `<= 120` lines, และ invariants เดิมผ่านครบ

- [x] Task 6: เพิ่ม Invariants ใน `t-skill-check.ps1`/`.sh` และ Behavioral Scenarios `PERF-01..03` ใน `evals/test_scenarios.yaml` (AC-6, AC-7)
  - `Files:` Modify `skills/tstack/scripts/t-skill-check.ps1`, `skills/tstack/scripts/t-skill-check.sh`, `evals/test_scenarios.yaml`
  - `Contract:`
    - `t-skill-check.ps1` และ `t-skill-check.sh`: เพิ่ม pattern invariants สำหรับ `worker-contract.md` (`Bounded Scope & Read Budget`), `harness-tools.md` (omit-model default + `R2+ Re-Audit Rule`), และ `phase4-ship.md` (`Evidence-Only Re-Check` + `2-Round Cap` / `Post-Step-3`)
    - `evals/test_scenarios.yaml`: เพิ่ม `PERF-01`, `PERF-02`, `PERF-03` (`phase: 4`, `severity: high`) ตามนิยาม Section 3.5 ของ `evals/GROUP6_IMPROVEMENT_PLAN.md`
  - `Test:` `powershell -ExecutionPolicy Bypass -File skills/tstack/scripts/t-skill-check.ps1 && python evals/run_evals.py --mode deterministic --no-report` (พร้อมรัน `t-skill-check.sh` ผ่าน Git Bash) — ต้องได้ 0 errors, 0 warnings, และ deterministic evals 100% PASS
