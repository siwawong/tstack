# แผนปรับปรุงของ Phase 0 (`t-stack` — กลุ่มที่ 1: Entry Point, Bootstrap & Orchestration)

> [!NOTE]
> แผนนี้แยกออกมาจากผลการ Benchmark **กลุ่มที่ 1: Entry Point, Bootstrap & Orchestration** ใน [`SKILLS_BENCHMARK.md`](./SKILLS_BENCHMARK.md) เพื่อครอบคลุมงานปรับปรุงระดับ **P0, P1, P2** ของ **Phase 0 (Doctor/Setup)** และ **Core Entry Point / Orchestrator** (`tstack`, `t-setup`, hooks, `harness-tools`, `t-skill-check`, manifests) โดยทำงานคู่กับแผนฝั่ง Phase 1 ใน [`PHASE1_IMPROVEMENT_PLAN.md`](./PHASE1_IMPROVEMENT_PLAN.md)

## มติที่ยืนยันแล้ว (Locked Decisions)
1. **Invocation Policy (P0-3):** ใส่ `disable-model-invocation: true` ที่ `tstack-phase1`, `tstack-phase2`, `tstack-phase3`, `tstack-phase4` และคง auto-invocation ไว้เฉพาะ `tstack` และ `t-setup`
2. **ลำดับความสำคัญของ Platform (P0-2 & P1-4):** เน้น **AGY Desktop / AGY CLI เป็นหลักก่อน (Primary)** พร้อมรองรับ **Claude Code** และ **Codex Desktop / CLI** ตั้งแต่รอบแรก *(ไม่ผูกกับ Cursor ในรอบแรก)*
3. **Optional Semantic Contract Bootstrap (P1-5):** ใส่เป็นคำแนะนำแบบ **Opt-In** ใน `skills/tstack/references/phase0-doctor.md` (คงจำนวน 6 สกิลเดิม ไม่เพิ่มคำสั่งใหม่) และให้ Phase 1 อ่านเมื่อมีอยู่ควบคู่กับ Graphify AST

---

## 1. ขอบเขตของแผนปรับปรุง Phase 0

ครอบคลุมไฟล์แกนกลางที่ทำหน้าที่เป็นประตูเข้าใช้งาน, การเตรียมสภาพแวดล้อม (Phase 0), การกำกับ subagent/harness และการคุมคุณภาพสกิล:
- Entry Point & Orchestrator: [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md)
- Phase 0 Doctor & Setup: [`skills/t-setup/SKILL.md`](../skills/t-setup/SKILL.md), [`skills/tstack/references/phase0-doctor.md`](../skills/tstack/references/phase0-doctor.md), [`t-doctor.ps1`](../skills/tstack/scripts/t-doctor.ps1) / [`t-doctor.sh`](../skills/tstack/scripts/t-doctor.sh), [`t-setup.ps1`](../skills/tstack/scripts/t-setup.ps1) / [`t-setup.sh`](../skills/tstack/scripts/t-setup.sh)
- Wrapper Invocation Alignment (Phase 2–4): [`skills/tstack-phase2/SKILL.md`](../skills/tstack-phase2/SKILL.md), [`skills/tstack-phase3/SKILL.md`](../skills/tstack-phase3/SKILL.md), [`skills/tstack-phase4/SKILL.md`](../skills/tstack-phase4/SKILL.md) *(ส่วน `tstack-phase1` อยู่ใน [`PHASE1_IMPROVEMENT_PLAN.md`](./PHASE1_IMPROVEMENT_PLAN.md))*
- Cross-Harness, Help, Worker & Multi-Repo Refs: [`harness-tools.md`](../skills/tstack/references/harness-tools.md) และ lazy references ใหม่ (`multi-repo.md`, `worker-contract.md`, `help-guide.md`)
- Hooks, Packaging & CI Gate: AGY root `hooks.json`, Claude Code `hooks/hooks.json` + `hooks/run-hook.cmd` + `hooks/post-compact`, [`install.ps1`](../scripts/install.ps1) / [`install.sh`](../scripts/install.sh), [`t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) / `t-skill-check.sh`, [`.antigravity-plugin/plugin.json`](../.antigravity-plugin/plugin.json), [`.claude-plugin/plugin.json`](../.claude-plugin/plugin.json), [`.codex-plugin/plugin.json`](../.codex-plugin/plugin.json)

---

## 2. ลำดับการปรับปรุงที่แนะนำ (Recommended Order: Wave 0 → Wave 3)

```mermaid
flowchart LR
    W0["Wave 0 (Pre / P2-8)\nเคลียร์พื้นที่ tstack/SKILL.md"] --> W1["Wave 1 (P0: ข้อ 1, 3, 2)\nSubagent Guard + Path/Invoke + Recovery Hooks (AGY->Claude/Codex)"]
    W1 --> W2["Wave 2 (P1: ข้อ 4, 5, 6)\nHarness Map (AGY/Claude/Codex) + Phase 0 Agentic + State-Aware Help"]
    W2 --> W3["Wave 3 (P2: ข้อ 7, 9)\nFast-Track/Autonomy + Manifest & Dual-OS CI Gate"]
```

### ตารางความครอบคลุม P0 / P1 / P2 (Phase 0 & Core Orchestrator)

| ระดับ | ข้ออ้างอิง | หัวข้อปรับปรุง | Wave | ไฟล์หลักที่เกี่ยวข้อง |
| :---: | :---: | :--- | :---: | :--- |
| **P2** *(Pre)* | **ข้อ 8** | ลดความหนาแน่น `tstack/SKILL.md` (`72/80` บรรทัด) | **Wave 0** | `skills/tstack/SKILL.md`, `references/multi-repo.md` *(ใหม่)* |
| **P0** | **ข้อ 1** | `<SUBAGENT-STOP>` + Shared Worker Contract | **Wave 1** | `skills/tstack/SKILL.md`, `references/worker-contract.md` *(ใหม่)* |
| **P0** | **ข้อ 3** | Wrapper Path Fallback + `disable-model-invocation: true` (`phase2..4`) + Packaging Guard | **Wave 1** | `skills/t-setup/SKILL.md`, `skills/tstack-phase2..4/SKILL.md`, `scripts/install.ps1/.sh` |
| **P0** | **ข้อ 2** | State-Aware Session/Compaction Recovery (AGY Native Primary → Claude Code → Codex) | **Wave 1** | `.antigravity-plugin/hooks.json` *(staged to plugin root)*, `hooks/hooks.json`, `hooks/run-hook.cmd`, `hooks/post-compact`, `.claude-plugin/plugin.json` |
| **P1** | **ข้อ 4** | ขยาย `harness-tools.md` (เน้น AGY Desktop/CLI ก่อน + Claude Code + Codex) + Model Fallback Chain | **Wave 2** | `skills/tstack/references/harness-tools.md` |
| **P1** | **ข้อ 5** | อัปเกรด `t-doctor` / `t-setup` เชิง Agentic + Opt-In Semantic Contract Note | **Wave 2** | `t-doctor.ps1/.sh`, `t-setup.ps1/.sh`, `references/phase0-doctor.md` |
| **P1** | **ข้อ 6** | State-Aware `/tstack help` + Troubleshooting | **Wave 2** | `references/help-guide.md` *(ใหม่)*, `skills/tstack/SKILL.md` |
| **P2** | **ข้อ 7** | Task-Type Fast-Track, Precedence & Autonomy | **Wave 3** | `skills/tstack/SKILL.md` |
| **P2** | **ข้อ 9** | Manifest Cleanup + `t-skill-check.sh` + Byte Gate | **Wave 3** | `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `t-skill-check.ps1/.sh` |

---

## 3. รายละเอียดงานราย Wave (Phase 0 Plan)

### Wave 0 (Prerequisite — P2 ข้อ 8): ปลดล็อกพื้นที่ `tstack/SKILL.md`
*ต้องทำก่อน Wave 1 เพราะ `tstack/SKILL.md` อยู่ที่ 72/80 บรรทัด (เหลือช่อง 8 บรรทัดก่อนผิด `SizeBudget`)*
1. **[NEW]** `skills/tstack/references/multi-repo.md` — ย้ายเนื้อหา `Distributed Options Quick-Ref (--handoff / --refine)` และ `Staged Multi-Repo Review & Resync (--repo / --staged / --resync-from)` ออกไปเป็น lazy reference
2. **[MODIFY]** `skills/tstack/SKILL.md` — แทนที่ 2 บล็อกดังกล่าวด้วย pointer สั้น 1–2 บรรทัด ลดขนาดไฟล์ลงเหลือ ~55 บรรทัด
3. **[MODIFY]** `skills/tstack/scripts/t-skill-check.ps1` — เพิ่มตรวจลิงก์และ budget ของ `references/multi-repo.md`

---

### Wave 1 (P0 — ข้อ 1, 3, 2): ปิดช่องโหว่ Subagent, Path/Invocation และ Session/Compaction Recovery

#### P0-1: Subagent Guard & Shared Worker Contract
1. **[NEW]** `skills/tstack/references/worker-contract.md` *(≤15 บรรทัด)* — กำหนดกติกากลางของ subagent ทุกตัว (แนว `poteto-mode/worker.md`):
   - ห้าม spawn subagent ซ้อน (`No-Subagents Contract`)
   - ห้ามเรียก tool ถามมนุษย์เอง (ตัดสินใจงาน reversible แล้วรายงานเหตุผล; หยุดเฉพาะงาน irreversible)
   - Bar ใน kickoff คือขอบเขตทั้งหมด ห้ามเพิ่ม gate หรือ review รอบพิเศษเอง
   - รายงาน pre-existing base bug แค่ 1 บรรทัดโดยไม่บล็อกงานปัจจุบัน
2. **[MODIFY]** `skills/tstack/SKILL.md` — เพิ่ม `<SUBAGENT-STOP>` บนสุดของไฟล์ และเพิ่มกฎอ้างอิง `references/worker-contract.md` ใน Global Guardrails
3. **[MODIFY]** `skills/tstack/references/phase3-subagent.md`, `phase3-tdd.md`, `phase4-ship.md` — อ้าง `references/worker-contract.md` แทนการเขียนซ้ำ *(ฝั่ง `phase1-req.md` อยู่ใน Phase 1 Plan)*

#### P0-3: Invocation Policy (`disable-model-invocation: true`), Path Fallback & Packaging Guard
1. **[MODIFY]** `skills/tstack-phase2/SKILL.md`, `skills/tstack-phase3/SKILL.md`, `skills/tstack-phase4/SKILL.md` *(และ `tstack-phase1/SKILL.md` ใน Phase 1 Plan)*:
   - เพิ่ม **`disable-model-invocation: true`** ใน YAML frontmatter ของ `tstack-phase1..4` ทุกตัว เพื่อให้ `tstack` (และ `t-setup`) เป็น auto-entry หลักและไม่เกิดการแย่ง trigger
   - เพิ่ม fallback path resolution หา `tstack` root ตามลำดับ (เน้น AGY ก่อน): `../tstack/` → `~/.gemini/config/plugins/t-stack/skills/tstack/` → `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` → `~/.claude/skills/tstack/` → `~/.codex/skills/tstack/`
2. **[MODIFY]** `skills/t-setup/SKILL.md` — คง auto-invocation ไว้ และเพิ่มลำดับ fallback path resolution ชุดเดียวกัน
3. **[MODIFY]** `scripts/install.ps1` & `scripts/install.sh`:
   - วาง native `hooks.json` ไว้ที่ **plugin root** ของ AGY (`~/.gemini/config/plugins/t-stack/hooks.json`) และคัดลอกโฟลเดอร์ `hooks/` ให้ทั้ง AGY และ Claude Code
   - เพิ่มคำเตือน/guard ตอนสร้าง per-skill zip (`-CreateZipForClaudeDesktop` / `--zip`) ว่า wrapper skill ต้องติดตั้งคู่กับ `tstack` หลัก (แนะนำ full plugin zip เป็นค่าหลัก)

#### P0-2: Session / Compaction Recovery (เน้น AGY Desktop/CLI ก่อน + Claude Code + Codex)
ออกแบบแบบ **Zero Ambient Noise** (ถ้าไม่มี active `tstack` state ใน workspace จะคืนค่าว่าง/เงียบ 0 token overhead):

1. **Primary — AGY Desktop / AGY CLI (Native Plugin Hook):**
   - **[NEW]** `.antigravity-plugin/hooks.json` *(install scripts คัดลอกไปวางที่ `<agy_plugin_root>/hooks.json` ซึ่งเป็นตำแหน่งบังคับของ AGY native plugin)* — ลงทะเบียน named hook `"tstack-recovery"` บน `SessionStart` (flat handler list ตาม AGY `hooks.json` contract) เรียก script ผ่าน `hooks/run-hook.cmd agy-session-resume` (หรือ `.ps1`/`.sh` ที่ทำงานได้ทั้ง Windows/Unix)
   - **[NEW]** `hooks/agy-session-resume` — อ่าน `cwd` / `workspacePaths` จาก stdin JSON (camelCase ตาม AGY spec) แล้วตรวจแบบ read-only เฉพาะเมื่อพบ:
     - `.tstack/*-progress.md` (Phase 3 ledger) **หรือ**
     - active branch `feat/*` ที่มี `docs/plans/*-plan.md` หรือ `docs/designs/*-spec.md` (`Status: DRAFT_PENDING_GATE1`)
     — หากพบ คืน `{"injectSteps": [{"systemMessage": {"systemMessage": "..."}}]}` สั้น 3–4 บรรทัดเตือนให้โหลด active phase/ledger กลับเข้าบริบท; หากไม่พบให้คืน `{}` เงียบ ๆ (0 token overhead)
2. **Secondary A — Claude Code (`compact` Hook):**
   - **[NEW]** `hooks/hooks.json` — จับเฉพาะ `SessionStart` matcher `"compact"` เรียก `hooks/run-hook.cmd post-compact`
   - **[NEW]** `hooks/run-hook.cmd` + `hooks/post-compact` — polyglot wrapper (Windows + Unix, zero-fork) ตรวจ active state ชุดเดียวกัน และคืน `{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "..."}}` เฉพาะเมื่อพบ active state; ไม่พบให้ exit 0 เงียบ ๆ
   - **[MODIFY]** `.claude-plugin/plugin.json` — ลงทะเบียน `hooks`
3. **Secondary B — Codex Desktop / CLI (Disk-State Recovery Protocol):**
   - เนื่องจาก Codex ไม่มี plugin `SessionStart`/`compact` hook ในรูปแบบเดียวกัน จึงรองรับผ่าน **Disk-State Recovery Rule** ใน `skills/tstack/SKILL.md` + `references/harness-tools.md`: เมื่อ resume session หรือหลัง compaction บน Codex ให้รัน `scripts/t-ledger -Action status` และตรวจ `docs/designs/*-spec.md` / `docs/plans/*-plan.md` บน `feat/*` ก่อนดำเนินการต่อเสมอ

---

### Wave 2 (P1 — ข้อ 4, 5, 6): Cross-Harness, Phase 0 Agentic Setup & State-Aware Help

#### P1-4: ขยาย `references/harness-tools.md` (AGY Primary → Claude Code → Codex)
- **[MODIFY]** `skills/tstack/references/harness-tools.md` *(คุมไม่เกิน 90 บรรทัด หรือแตก per-harness lazy refs หากเกิน)*:
  - **AGY Desktop & AGY CLI (Primary — แยกให้ชัดทั้ง 2 โหมด):**
    - **AGY Desktop (`antigravity/`):** `update_steps` + `update_focus`, `write_file` (`ArtifactMetadata.UserFacing: true`), `invoke_subagent` (`research`/`self`/`browser`), native plugin root `~/.gemini/config/plugins/t-stack/` (`hooks.json`, `plugin.json`)
    - **AGY CLI (`antigravity-cli/`):** กติกา task artifact checklist (เมื่อไม่มี `update_steps`), พาธ transcript ต่างกัน (`antigravity-cli/` vs `antigravity/`), และ `invoke_subagent`
  - **Claude Code:** `Agent` tool, `EnterWorktree`, `hooks/hooks.json` (`compact`), และ opt-in pattern สำหรับ nested mid-tier orchestrator subagent ในโหมด `--subagent`
  - **Codex Desktop / CLI:** prerequisite `[features] multi_agent = true` + `[agents] default_subagent_model`, `spawn_agent {fork_turns: "none"}`, ความต่าง V2 (`followup_task`, ไม่มี `close_agent`) vs V1 (`close_agent`), กฎตรวจ spawn allowlist ก่อนส่ง `model`, คำสั่งตรวจ linked worktree (`GIT_DIR != GIT_COMMON`), และ Detached HEAD / App UI finishing
  - **Model Slug Fallback Chain (ทุก Harness):** กติกา fallback เป็นลำดับเมื่อ tool ปฏิเสธชื่อ model slug (ห้ามส่งซ้ำ → role default → family equivalent → omit `model` พร้อมแจ้งผู้ใช้)

#### P1-5: ยกระดับ `t-doctor` / `t-setup` และ `phase0-doctor.md`
1. **[MODIFY]** `skills/tstack/scripts/t-doctor.ps1` & `t-doctor.sh`:
   - ตรวจ AGY plugin layout/hook health (`~/.gemini/config/plugins/t-stack/hooks.json` & `plugin.json`, ไม่มี shadowed standalone skills ใน `~/.gemini/config/skills/`)
   - ตรวจ `~/.codex/config.toml` เพิ่มเติม: `[features] multi_agent = true` และ `[agents] default_subagent_model`
   - ตรวจ **Project Verification / Test Runner** ที่พบใน repo (`package.json`, `pyproject.toml`, `*.csproj`, `go.mod`, `Cargo.toml`, หรือ project-local verify recipe) แบบ read-only
   - รายงานสถานะ user model budget profile (ถ้ามี)
2. **[MODIFY]** `skills/tstack/scripts/t-setup.ps1` & `t-setup.sh`:
   - เพิ่ม opt-in `-ConfigureModels` / `--configure-models` (กำหนด budget ladder `small` / `medium` / `large` + `inherit-parent` โดยไม่บังคับผู้ใช้ทั่วไป)
   - เพิ่ม opt-in ช่วยเปิด `[features] multi_agent = true` ใน `~/.codex/config.toml` (พร้อม `.bak` backup)
3. **[MODIFY]** `skills/tstack/references/phase0-doctor.md`:
   - อัปเดตตาราง status และ Opt-In Consent Menu ให้ครอบคลุม check ใหม่
   - **ใส่คำแนะนำแบบ Opt-In สำหรับ Semantic Contract Bootstrap:** แนะนำแบบไม่บังคับ (และไม่สร้างสกิลใหม่ เพื่อคงจำนวน 6 สกิลของ `t-stack`) ว่าสำหรับ repo ซับซ้อนที่ AST graph อย่างเดียวไม่พอบอก domain invariants ผู้ใช้สามารถ opt-in สร้าง/อัปเดต `README.md` สัญญา (`Interface / Invariants / Side Effects`) ซึ่ง Phase 1 Step 0 จะหยิบมาอ่านอัตโนมัติเมื่อมี

#### P1-6: State-Aware `/tstack help` + Troubleshooting Guide
1. **[NEW]** `skills/tstack/references/help-guide.md` *(≤80 บรรทัด)*:
   - กฎ **Help ≠ Execute** (ตอบคำถาม + ให้ตัวอย่าง prompt พร้อมส่ง 1 บล็อก ห้ามเผลอเริ่มรันงาน)
   - **Lightweight Workspace State Probe (Read-Only):** ตรวจ active `feat/*`, `Plan-Status` (`SEEDED`/`NEEDS_CLARIFICATION`/`BLOCKED_CCR`), `.tstack/*-progress.md`, `docs/designs/*-spec.md` (`DRAFT_PENDING_GATE1`), และสถานะ Phase 0 เบื้องต้น
   - **Troubleshooting Matrix (`Symptom → Fix`):** ครอบคลุมเคส compact กลางทาง (AGY / Claude Code / Codex), `Upstream-SHA` stale, ติด `[CCR]`, มีคอมเมนต์ PR (`/tstack review`), session พัง (`/tstack diagnose`), และลดต้นทุน token
2. **[MODIFY]** `skills/tstack/SKILL.md` — ชี้ `/tstack help` ให้โหลด `references/help-guide.md`

---

### Wave 3 (P2 — ข้อ 7, 9): ความยืดหยุ่นของ Orchestrator & CI/Metadata Hygiene

#### P2-7: Task-Type Fast-Track, Precedence & Autonomy Boundary
- **[MODIFY]** `skills/tstack/SKILL.md`:
  - **Task-Type Routing (Fast-Track):** แยกเส้นทางตั้งแต่หน้าประตูสำหรับ `Feature / Multi-Repo` (Full Phase 1–4), `Bugfix with clear repro` (Short Spec `<= 60` lines หรือเข้า TDD หลังยืนยัน scope), และ `Investigate / Read-Only` (Graphify recon + ตอบพร้อม `path:line` ไม่สร้าง worktree)
  - **User Instructions Precedence:** ระบุชัดว่า `GEMINI.md` / `AGENTS.md` / `CLAUDE.md` และคำสั่งตรงจากผู้ใช้ มีลำดับเหนือ skill เสมอ
  - **Autonomy Boundary:** งาน reversible ทำต่อได้ด้วย `"Rulings, not stalls"`, งาน irreversible (force-push shared branch, deploy, ลบข้อมูล, เปลี่ยน Frozen Contract) **ต้องหยุดถามเสมอ**, และยึดหลัก `"No is an acceptable answer"`

#### P2-9: Manifest Cleanup & Dual-OS Static Skill Gate
1. **[MODIFY]** `.claude-plugin/plugin.json` & `.codex-plugin/plugin.json` — ล้าง keywords ค้างจาก pstack (`"pstack"`, `"poteto-mode"`, `"agent-style"`) และใส่ keywords ของ `t-stack` แทน
2. **[NEW]** `skills/tstack/scripts/t-skill-check.sh` — พอร์ต logic ทั้งหมดจาก `t-skill-check.ps1` เป็น POSIX bash สำหรับ macOS/Linux CI
3. **[MODIFY]** `skills/tstack/scripts/t-skill-check.ps1` & `t-skill-check.sh` — เพิ่ม:
   - **Byte-Size Gate** (`<= 16 KB` warning / `<= 20 KB` hard error) สำหรับทุก `SKILL.md` และ `references/*.md`
   - ตรวจ `disable-model-invocation: true` บน `tstack-phase1..4`
   - ตรวจ invariants ของไฟล์ใหม่ทั้งหมด (`multi-repo.md`, `worker-contract.md`, `help-guide.md`, `<SUBAGENT-STOP>`, `.antigravity-plugin/hooks.json`, `hooks/hooks.json`)

---

## 4. เกณฑ์การตรวจสอบความสำเร็จ (Verification — Phase 0 Plan)

1. รัน `powershell -File skills/tstack/scripts/t-skill-check.ps1` และ `bash skills/tstack/scripts/t-skill-check.sh` ต้องผ่าน **0 errors** (รวม Byte-Size Gate, `disable-model-invocation: true` check, และลิงก์ทั้งหมด)
2. รัน `evals/run_evals.py` พร้อม fixture ใหม่สำหรับ:
   - **AGY Hook (`hooks/agy-session-resume`):** ส่ง camelCase stdin JSON (`cwd`, `workspacePaths`) — ไม่มี active state ต้องคืน `{}` / มี `.tstack/*-progress.md` หรือ `feat/*` ต้องคืน `{"injectSteps": [{"systemMessage": ...}]}` ที่ valid JSON
   - **Claude Code Hook (`hooks/post-compact`):** ไม่มี active state → เงียบ 0 bytes / มี active state → คืน `hookSpecificOutput.additionalContext` ที่ valid JSON
   - **`t-doctor.ps1` / `t-doctor.sh`:** ตรวจจับ AGY plugin hook layout, Codex `multi_agent`, และ project test runner แบบ read-only
   - **`t-skill-check.ps1` / `.sh`:** ดักจับไฟล์เกิน 20 KB, broken ref, และ wrapper ที่ขาด `disable-model-invocation: true`
3. ทดสอบ `install.ps1` / `install.sh` dry check ว่าวาง `hooks.json` ที่ AGY plugin root และคัดลอก `hooks/` ให้ AGY/Claude Code ได้ครบถ้วนโดยไม่กระทบ `backup/`
