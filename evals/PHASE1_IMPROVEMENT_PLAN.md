# แผนปรับปรุงของ Phase 1 (`t-stack` — กลุ่มที่ 1: Entry Point, Bootstrap & Orchestration)

> [!NOTE]
> แผนนี้ครอบคลุมจุดปรับปรุงในระดับ **P0, P1, P2** ที่กระทบต่อ **Phase 1 (`skills/tstack-phase1/SKILL.md` และ `skills/tstack/references/phase1-req.md`)** จากการ Benchmark **กลุ่มที่ 1: Entry Point, Bootstrap & Orchestration** ใน [`SKILLS_BENCHMARK.md`](./SKILLS_BENCHMARK.md) โดยทำงานต่อยอดจากโครงสร้างกลางใน [`PHASE0_IMPROVEMENT_PLAN.md`](./PHASE0_IMPROVEMENT_PLAN.md)
>
> **ขอบเขตสำคัญ:** แผนฉบับนี้โฟกัสเฉพาะ **จุดเชื่อมต่อของ Phase 1 กับกลุ่มที่ 1** (Wrapper Entry Point, Subagent Contract, Session/Compaction Handshake, Harness/Model Routing, Opt-In Semantic Contract Recon, Fast-Track Alignment และ Static Gate) — ส่วนเนื้อหาแกนหลักของ Phase 1 ด้าน Brainstorming / Spec Writing / Goldfish Audit (เช่น Paraphrase-First Check, `ESCALATE` Triage, TRIZ) จะเพิ่มเติมในรอบวิเคราะห์ **กลุ่มที่ 2, กลุ่มที่ 3 และกลุ่มที่ 7**

## มติที่ยืนยันแล้ว (Locked Decisions)
1. **Invocation Policy (P0-3):** ใส่ **`disable-model-invocation: true`** ใน [`skills/tstack-phase1/SKILL.md`](../skills/tstack-phase1/SKILL.md) (พร้อม `tstack-phase2..4`) เพื่อไม่ให้แย่ง auto-trigger กับ `tstack`
2. **ลำดับความสำคัญของ Platform (P0-2 & P1-4):** เน้น **AGY Desktop / AGY CLI เป็นหลักก่อน (Primary)** พร้อมรองรับ **Claude Code** และ **Codex Desktop / CLI** ตั้งแต่รอบแรก
3. **Optional Semantic Contract Bootstrap (P1-5):** รับช่วงต่อจากคำแนะนำ Opt-In ใน `phase0-doctor.md` — ให้ Phase 1 Step 0 อ่านเอกสารสัญญา `README.md` (`Interface / Invariants / Side Effects`) ของโมดูลที่เกี่ยวข้องอัตโนมัติ **เมื่อมีอยู่ใน repo** (ไม่บังคับสร้าง)

---

## 1. ขอบเขตของแผนปรับปรุง Phase 1

- Phase 1 Wrapper Entry Point: [`skills/tstack-phase1/SKILL.md`](../skills/tstack-phase1/SKILL.md)
- Phase 1 Protocol Reference: [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md)
- จุดตรวจ Invariant & Size Gate ของ Phase 1: [`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) / `t-skill-check.sh` และชุดทดสอบใน [`evals/test_scenarios.yaml`](./test_scenarios.yaml)

---

## 2. ลำดับการปรับปรุงที่แนะนำ (Recommended Order: P0 → P1 → P2)

> **Dependency:** ควรดำเนินการหลังจาก **Phase 0 Plan — Wave 0 & Wave 1** สร้าง `references/worker-contract.md`, AGY/Claude recovery hooks และอัปเดต `references/harness-tools.md` เรียบร้อยแล้ว

```mermaid
flowchart LR
    DEP["Dependency จาก Phase 0 Plan\n(worker-contract.md, AGY/Claude hooks, harness-tools.md)"] --> P0["Step 1 (P0)\nWrapper disable-model-invocation + Goldfish Contract + Gate 1 Handshake"]
    P0 --> P1["Step 2 (P1)\nAGY/Claude/Codex Model Fallback + Semantic Contract Recon + Help State"]
    P1 --> P2["Step 3 (P2)\nFast-Track/Autonomy Alignment + Phase 1 Byte/Invariant Gate"]
```

### ตารางความครอบคลุม P0 / P1 / P2 (Phase 1)

| ระดับ | อ้างอิงกลุ่มที่ 1 | หัวข้อปรับปรุงฝั่ง Phase 1 | ลำดับ | ไฟล์ที่แก้ไข |
| :---: | :---: | :--- | :---: | :--- |
| **P0** | **ข้อ 3** | ใส่ `disable-model-invocation: true` + Fallback Path Resolution (เน้น AGY → Claude/Codex) | **Step 1** | `skills/tstack-phase1/SKILL.md` |
| **P0** | **ข้อ 1** | เชื่อม Goldfish Critic & Builder Check เข้า `worker-contract.md` กลาง | **Step 1** | `skills/tstack/references/phase1-req.md` |
| **P0** | **ข้อ 2** | Session/Compaction Handshake สำหรับ Spec ที่ยังไม่ผ่าน Gate 1 (AGY / Claude / Codex) | **Step 1** | `skills/tstack/references/phase1-req.md` *(เชื่อมกับ AGY `hooks.json` & Claude `post-compact`)* |
| **P1** | **ข้อ 4 & 5** | ใช้ Model Budget Profile + Model Slug Fallback Chain (AGY Desktop/CLI → Claude → Codex) ใน Dual Goldfish Audit | **Step 2** | `skills/tstack/references/phase1-req.md` |
| **P1** | **ข้อ 5** | อ่าน Semantic Contract (`README.md` Peanuts/Hay) อัตโนมัติใน Step 0 Recon **เมื่อมีอยู่ใน repo** | **Step 2** | `skills/tstack/references/phase1-req.md` |
| **P1** | **ข้อ 6** | ระบุสถานะ Phase 1 (`DRAFT_PENDING_GATE1`) สำหรับ State-Aware `/tstack help` | **Step 2** | `skills/tstack/references/phase1-req.md` *(สอดประสานกับ `help-guide.md`)* |
| **P2** | **ข้อ 7** | จัดแนว Fast-Path Sizing กับ Task-Type Fast-Track, Precedence (`GEMINI.md`/`AGENTS.md`/`CLAUDE.md`) & Autonomy | **Step 3** | `skills/tstack/references/phase1-req.md` |
| **P2** | **ข้อ 9** | เพิ่ม Byte-Size Gate & Invariant Checks ของ Phase 1 ทั้ง `.ps1` / `.sh` | **Step 3** | `skills/tstack/scripts/t-skill-check.ps1`, `t-skill-check.sh` |

---

## 3. รายละเอียดงานราย Step (Phase 1 Plan)

### Step 1 (P0): ปิดช่องโหว่ Entry Point, Subagent Contract และ Session/Compaction ฝั่ง Phase 1

1. **`disable-model-invocation: true` & Path Fallback (`skills/tstack-phase1/SKILL.md`):**
   - เพิ่ม **`disable-model-invocation: true`** ใน YAML frontmatter ของ `tstack-phase1/SKILL.md` เพื่อไม่ให้แย่ง auto-trigger กับ `tstack` หลักเวลาผู้ใช้เริ่มคุยงานใหม่
   - เพิ่ม fallback path resolution ตามลำดับ (เน้น AGY ก่อน): `../tstack/` → `~/.gemini/config/plugins/t-stack/skills/tstack/` → `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` → `~/.claude/skills/tstack/` → `~/.codex/skills/tstack/`
   - ปรับ wording ของ Gate 1 ให้เน้น **AGY Desktop / AGY CLI** (`Artifact / Review pane` หรือ task artifact) พร้อมรองรับการแนบลิงก์ไฟล์ตรงสำหรับ **Claude Code** และ **Codex** ตาม `harness-tools.md`

2. **Goldfish Subagent Contract Alignment (`skills/tstack/references/phase1-req.md` Step 3):**
   - เปลี่ยนจากการเขียนกฎ subagent ซ้ำแบบ inline ใน Step 3.2 มาอ้าง **`references/worker-contract.md`** (บรรทัดแรกของ kickoff สำหรับทั้ง Role A: Adversarial Critic และ Role B: Builder Check)
   - คงกฎ `ZERO prior chat history` + AGY `invoke_subagent` (`TypeName: "research"`) / Claude `Agent` / Codex `spawn_agent {fork_turns: "none"}` + `read-only` ไว้อย่างเคร่งครัด

3. **Session / Compaction Handshake ก่อน Gate 1 (`skills/tstack/references/phase1-req.md` Step 2 & Gate 1):**
   - กำหนดให้ Spec ที่ร่างเสร็จและอยู่ระหว่างรอ lint / audit / Gate 1 บันทึกสถานะบนหัวไฟล์ `docs/designs/<slug>-spec.md` (`Status: DRAFT_PENDING_GATE1` → เปลี่ยนเป็น `APPROVED` หลังผ่าน Gate 1)
   - รองรับการกู้สถานะข้ามทั้ง 3 แพลตฟอร์ม: AGY native `SessionStart` hook (`agy-session-resume`), Claude Code `compact` hook (`post-compact`), และ Codex disk-state check — กัน agent ลืมแล้วข้าม Gate 1 ไปสร้าง worktree หรือเขียนโค้ด

---

### Step 2 (P1): เชื่อม Model Budget, Opt-In Semantic Contract Recon และ Help State

1. **Model Budget & Slug Fallback ใน Step 3.2 (`phase1-req.md`):**
   - อ้าง user model profile จาก Phase 0 (`-ConfigureModels`) และ **Model Slug Fallback Chain** ใน `references/harness-tools.md` แทนข้อความลอย ๆ `"on the most capable available model"` — ให้ระบุชัดเจนทั้ง AGY (`Model: "pro"` หรือ fallback), Claude Code (`model`), และ Codex (`model` + `reasoning_effort` จาก spawn allowlist)
2. **อ่าน Semantic Contract ใน Step 0 เมื่อมี (`phase1-req.md`):**
   - เพิ่มกฎใน Step 0 (Graphify-First Recon): ต่อยอดจากคำแนะนำ Opt-In ใน `phase0-doctor.md` — **หากพบ** เอกสารสัญญาโมดูล (`README.md` ที่มีหัวข้อ `Interface` / `Invariants` / `Side Effects`) ในโฟลเดอร์ที่ Graphify ชี้ว่าเกี่ยวข้อง ให้อ่านส่วนสัญญานั้นเสริมจาก AST graph เพื่อจับ domain invariants โดยไม่บังคับสร้างถ้ายังไม่มี
3. **State-Aware Help Alignment:**
   - ประสานสถานะ `Status: DRAFT_PENDING_GATE1` ใน `docs/designs/<slug>-spec.md` ให้ `/tstack help` (`references/help-guide.md`) รายงานได้ทันทีว่ามี Spec ค้างรอ Gate 1 พร้อมแนะนำคำสั่งถัดไป (`/tstack-phase1` หรือ `/tstack-phase2 <slug>`)

---

### Step 3 (P2): Fast-Track / Autonomy Alignment & Phase 1 Static Gate

1. **จัดแนว Fast-Path Sizing ใน Step 0.5 & Step 1 (`phase1-req.md`):**
   - เชื่อม `Fast-Path Sizing` ของ Phase 1 ให้สอดคล้อง 100% กับ **Task-Type Fast-Track** ของ Orchestrator (`Bugfix with clear repro` ใช้ Short Spec `<= 60` lines; `Investigate / Read-Only` จบที่ recon ไม่ต้องสร้าง spec/worktree)
   - ย้ำ **User Instructions Precedence** (`GEMINI.md` / `AGENTS.md` / `CLAUDE.md` เหนือ default ของ Phase 1) และกฎ `"No is an acceptable answer"` ใน Step 1 (Non-Sycophantic Socratic Posture)
2. **Phase 1 Static Skill Gate (`t-skill-check.ps1` & `t-skill-check.sh`):**
   - เพิ่ม **Byte-Size Gate (`<= 20 KB`)** ควบคู่กับ line budget (`<= 120` บรรทัด) ของ `phase1-req.md`
   - เพิ่ม invariant check ว่า `tstack-phase1/SKILL.md` มี `disable-model-invocation: true` + fallback path resolution และ `phase1-req.md` อ้าง `worker-contract.md` + `harness-tools.md` + `DRAFT_PENDING_GATE1` ครบถ้วน

---

## 4. เกณฑ์การตรวจสอบความสำเร็จ (Verification — Phase 1 Plan)

1. รัน `skills/tstack/scripts/t-skill-check.ps1` และ `t-skill-check.sh` ผ่าน **0 errors** โดย `phase1-req.md` ยังอยู่ภายใต้เพดาน `<= 120` บรรทัด และ `<= 16–20 KB`
2. ตรวจสอบ `evals/test_scenarios.yaml` / `evals/run_evals.py`:
   - `tstack-phase1` มี `disable-model-invocation: true` และไม่แย่ง auto-trigger กับ `tstack`
   - Goldfish Audit prompt ใน Phase 1 อ้าง `worker-contract.md` และรักษา Zero-Context Firewall บน AGY Desktop/CLI, Claude Code, และ Codex
   - เมื่อมี `docs/designs/<slug>-spec.md` (`Status: DRAFT_PENDING_GATE1`) ค้างอยู่ ทั้ง AGY `agy-session-resume` hook, Claude `post-compact` hook และ Codex disk check เตือนสถานะ Gate 1 ได้ถูกต้องและไม่ข้ามไปสร้าง worktree
3. ตรวจสอบความสอดคล้องของคำสั่ง, ชื่อไฟล์ และลิงก์ระหว่าง [`PHASE0_IMPROVEMENT_PLAN.md`](./PHASE0_IMPROVEMENT_PLAN.md) และ `PHASE1_IMPROVEMENT_PLAN.md` ให้ตรงกัน 100%
