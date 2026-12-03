# แผนการปรับปรุง `t-stack` — กลุ่มที่ 2: Ideation, Brainstorming & Architecture

> [!NOTE]
> แผนฉบับนี้จัดทำจากการเปรียบเทียบ `t-stack` ปัจจุบันกับผล Benchmark **กลุ่มที่ 2: Ideation, Brainstorming & Architecture** ใน [`SKILLS_BENCHMARK.md`](./SKILLS_BENCHMARK.md) (EGM `egm-brainstorm`, Superpowers `brainstorming`, pstack `architect` / `arena` / `sharpen` / `reframe` + design principles) โดยต่อยอดจาก [`PHASE0_IMPROVEMENT_PLAN.md`](./PHASE0_IMPROVEMENT_PLAN.md) และ [`PHASE1_IMPROVEMENT_PLAN.md`](./PHASE1_IMPROVEMENT_PLAN.md)
>
> **การปิดจุดเสี่ยงสำคัญทั้ง 3 ข้อที่รวมอยู่ในแผนนี้แล้ว:**
> 1. **Byte-Budget Trim:** บีบอัด/ตัดข้อความซ้ำใน `skills/tstack/references/phase1-req.md` (ปัจจุบัน `14,617 B`, Soft Warning ที่ `16,384 B`) ก่อนเติมกฎใหม่ พร้อมแยกโหมดหนักแบบ opt-in ออกไปที่ `skills/tstack/references/phase1-deep-ideation.md` เพื่อคุม `phase1-req.md` ให้อยู่ **`≤ 15.5 KB` (`< 16,384 B`) และ `≤ 115` บรรทัด** (0 warnings)
> 2. **Atomic Wave 1 Compatibility:** อัปเดต `t-spec-lint` (`.ps1`/`.sh`) + Phase 2 (`Handoff-Seed` และ `--resync-from`) + `evals/run_evals.py` (`det_p1_spec_lint`) ไปพร้อมกันใน **Wave 1** เพื่อไม่ให้ Phase 2 หรือ 0-token eval แดงแม้แต่รอบเดียว
> 3. **Per-Wave Verification Gate:** รัน `t-skill-check` (`.ps1`/`.sh`) + `python evals/run_evals.py --mode deterministic` หลังจบ **ทุก Wave** ก่อนขึ้น Wave ถัดไป

---

## 1. สรุปช่องว่างจาก Benchmark กลุ่มที่ 2 เทียบกับ `t-stack` ปัจจุบัน

| มิติในกลุ่มที่ 2 | สิ่งที่ `t-stack` มีอยู่แล้ว | ช่องว่างที่ต้องเติมจาก Benchmark | ระดับความสำคัญ |
| :--- | :--- | :--- | :---: |
| **ความสอดคล้องของกฎและ Lint** | มี `t-spec-lint` ทั้ง `.ps1`/`.sh` และรองรับ `--en`/`--th`/`--vi` | `phase1-req.md` ยังขัดกันเรื่อง `Thai Default` / Goldfish `(in Thai)`, `t-spec-lint.sh` ขาด Em-dash check, และยังไม่ตรวจ `Status:` / Distributed headers / Decorative emojis | **P0** |
| **Discovery & Alignment Flow** | Non-sycophantic, open-ended questions, 2–3 Approaches, Small/Project sizing, Throwaway Spike | ขาด First-Turn Echo-Back, Implicit How Delegation, Incremental Playback + Readiness Summary, Multi-Project Split & Mid-Task Step-Up, Experiment-vs-Preference Split | **P1** |
| **Zero-Context Spec Audit & Triage** | Dual Goldfish (Adversarial Critic + Builder Check) + `worker-contract.md` | ขาด **Paraphrase-First (3–5 บรรทัด)** ก่อนชี้จุดโหว่ และขาด **4-Way Audit Triage** (`FIX` / `CONTEST` ด้วย `path:line` / `ESCALATE` นโยบายองค์กร / `AGENT CALL`) | **P1** |
| **ขอบเขตการตัดสินใจใน Spec** | Role B สั่งให้ข้ามส่วนที่ปล่อยให้ builder ตัดสินใจ | โครงสร้าง Spec ยังไม่มีช่องแยก **Author Decisions** vs **Agent Calls** vs **Left to Builder** และยังไม่ได้ส่งต่อขอบเขตนี้ไปยัง Phase 2–4 | **P1** |
| **Architecture Shape & TRIZ** | Approaches Gate ให้เทียบ 2–3 แนวทางและ trade-offs | ขาดเกณฑ์เทียบ Shape (types/boundaries, Single State Owner, Boundary-Only Validation, Invalid States Unrepresentable, Secondary Trade-off), มุมมอง **TRIZ False Compromise**, และ 2 เลนส์ใน Role A (**Cost/Quota**, **Observability/SRE**) | **P2** |
| **Problem Reframing & Bakeoff** | ยังไม่มีโหมดยกระดับโจทย์ดิบหรือเทียบสถาปัตยกรรมหลายโมเดล | ควรเพิ่มแบบ **Opt-In Lazy Ref** (`--reframe` จาก pstack `reframe`/`sharpen` และ `--arena` พร้อม Cross-Vendor Judge จาก pstack `arena`) โดยไม่เปิดเป็น default | **P2** |
| **Cross-Harness Visual Sketch** | ระบุเฉพาะ AGY `generative_ui` | ขาด fallback สำหรับ Claude Code / Codex และกฎ **Tool, Not Mode** (offer แยก 1 ข้อความ just-in-time, ไม่เสนอซ้ำถ้าปฏิเสธ, เช็ก per-question) | **P3** |

---

## 2. ภาพรวมผลกระทบข้าม Phase (Cross-Phase Impact Matrix)

| Phase / องค์ประกอบ | ระดับผลกระทบ | ไฟล์ที่แก้ไข | สรุปการเปลี่ยนแปลง |
| :--- | :---: | :--- | :--- |
| **Phase 0** *(Doctor/Setup)* | ⚪ ไม่กระทบ | — | ใช้ Model Profile เดิมจาก `-ConfigureModels` ได้ทันที |
| **Orchestrator & Shared** | 🟡 ปานกลาง | [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md), [`skills/tstack-phase1/SKILL.md`](../skills/tstack-phase1/SKILL.md), [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md), [`skills/tstack/references/harness-tools.md`](../skills/tstack/references/harness-tools.md) | เพิ่ม opt-in flags `--reframe` / `--arena`, แถว Visual Companion และ Cross-Vendor Judge ใน `harness-tools.md` |
| **Phase 1** *(Ideation & Spec)* | 🔴 หลัก | [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md), *(ใหม่)* `skills/tstack/references/phase1-deep-ideation.md`, [`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1), [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) | แก้บั๊กภาษา, บีบอัด byte budget, เติม Echo-Back/Playback/Multi-Project/Experiment-vs-Preference, Paraphrase-First + 4-Way Triage, Arch Shape Rubric + 2 เลนส์, แยก lazy `--reframe`/`--arena`/TRIZ, อัปเกรด `t-spec-lint` parity |
| **Phase 2** *(Worktree & Plan)* | 🟠 สำคัญ | [`skills/tstack/references/phase2-plan.md`](../skills/tstack/references/phase2-plan.md) | Guard `Status: APPROVED` ใน Pre-Condition, คง `Status: APPROVED` ใน Handoff-Seed & `--resync-from`, ส่งต่อ `Author Decisions`/`Left to Builder` และให้ `--refine` ใช้ `[LOCAL-ADJUST]` กับข้อที่เป็น `Left to Builder` |
| **Phase 3** *(TDD & Review)* | 🟢 เบา | [`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md) | `Rulings vs. Stops` และ Whole-Branch Reviewer เคารพขอบเขต `Left to Builder` vs `Author Decisions` |
| **Phase 4** *(Verify & Ship)* | 🟢 เบา | [`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) | Goldfish Diff Audit เคารพขอบเขต `Left to Builder` + ใช้ภาษาเดียวกับ Spec; PR `## Tradeoffs` ดึง Secondary Trade-off จาก Spec Section 2 |
| **Hooks** *(AGY/Claude)* | ⚪ ไม่ต้องแก้ | [`hooks/agy-session-resume`](../hooks/agy-session-resume), [`hooks/post-compact`](../hooks/post-compact) | รองรับ `Status: DRAFT_PENDING_GATE1` อยู่แล้ว ได้ประโยชน์อัตโนมัติจาก `t-spec-lint` ใหม่ |
| **Gates, Evals & Docs** | 🟠 สำคัญ | [`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1), [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh), [`evals/run_evals.py`](./run_evals.py), [`evals/test_scenarios.yaml`](./test_scenarios.yaml), [`README.md`](../README.md) | อัปเดต fixture ทันทีใน Wave 1, เพิ่ม invariants + behavioral scenarios + อัปเดต docs ใน Wave 4 |

---

## 3. ลำดับการดำเนินการ (4 Waves + Per-Wave Verification Gates)

```mermaid
flowchart LR
    W1["Wave 1 (P0)\nแก้บั๊กภาษา + t-spec-lint parity\n+ Phase 2 Status Guard/Handoff\n+ run_evals.py fixtures"] --> G1{"Gate W1\n0 err / 0 warn"}
    G1 --> W2["Wave 2 (P1)\nByte-Budget Trim phase1-req.md\n+ Echo-Back/Playback/Triage\n+ Left to Builder (P1→P2/P3/P4)"] --> G2{"Gate W2\nphase1 ≤ 15.5 KB"}
    G2 --> W3["Wave 3 (P2+P3)\nArch Rubric + 2 Lenses\n+ Lazy phase1-deep-ideation.md\n+ Orchestrator/Harness Visual"] --> G3{"Gate W3\nphase1 ≤ 15.5 KB\ndeep ≤ 10 KB"}
    G3 --> W4["Wave 4 (Finalize)\nt-skill-check invariants\n+ test_scenarios.yaml\n+ README.md"] --> G4{"Final Gate\nAll Green"}
```

---

### Wave 1 (P0): ปิดบั๊กภาษา + `t-spec-lint` Parity + Phase 2 & Eval Sync *(Atomic Batch)*

1. **[`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) (Phase 1):**
   - แก้หัวข้อ Step 2 (L33) จาก `(Thai Default + Technical Writing + Unslop)` → `(EN Default | --th | --vi + Technical Writing + Unslop)`
   - แก้ Role A (L63) และ Role B (L65) จาก `(in Thai matching the spec)` / `(in Thai)` → `(in the same language as the spec)`
2. **[`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1) & [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) (Phase 1 & 2):**
   - เพิ่ม **Em-dash chain check** (2+ `—` ใน 1 บรรทัด) ใน `t-spec-lint.sh` ให้ตรงกับ `.ps1`
   - เพิ่ม **Status Header check:** บังคับมี `- **Status:** DRAFT_PENDING_GATE1` หรือ `APPROVED` (นอก code block)
   - เพิ่ม **Distributed Multi-Repo Header check:** หากพบ `Ownership Mode: Distributed` ต้องมี `Contract-Rev:` และ `Affected Repos:`
   - เพิ่ม **Decorative Emoji check** (นอก code block) ให้ตรงกับกฎ Spec Writing Rules
3. **[`skills/tstack/references/phase2-plan.md`](../skills/tstack/references/phase2-plan.md) (Phase 2 — กัน Breaking Change):**
   - **Pre-Condition (L4–L9):** บังคับตรวจว่า Spec มี `Status: APPROVED` (หากยังเป็น `DRAFT_PENDING_GATE1` ให้ STOP และกลับไปผ่าน Gate 1)
   - **Step 2.2 Handoff-Seed (L24):** เพิ่ม `Status: APPROVED` ใน Header ของ Per-Repo English Handoff Spec
   - **Step 2c Upstream Resync (L51):** ระบุให้คง `- **Status:** APPROVED` เมื่ออัปเดต Master/Handoff Spec ก่อนรัน `t-spec-lint`
4. **[`evals/run_evals.py`](./run_evals.py) (`det_p1_spec_lint`, ทำพร้อม Wave 1 ทันที):**
   - เติม `- **Status:** DRAFT_PENDING_GATE1` ใน fixture `good_spec`
   - เพิ่ม fixture ทดสอบ: (a) Phase 2 Per-Repo Handoff Spec (`Status: APPROVED` + `Master-Spec-Ref` + `Contract-Rev`) → `PASS`, (b) ขาด `Status:` / มี decorative emoji / Distributed ขาด `Contract-Rev` → `FAIL`, (c) รัน `t-spec-lint.sh` ผ่าน Git Bash ตรวจ parity (Em-dash + Status)
- **Gate W1:** รัน `t-skill-check.ps1`/`.sh` และ `python evals/run_evals.py --mode deterministic` → ต้อง **PASS (0 errors, 0 warnings)**

---

### Wave 2 (P1): Byte-Budget Trim + Discovery/Audit Upgrade + Contract Boundary (Phase 1 → 2/3/4)

1. **Byte-Budget Trim ใน [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) *(ทำก่อนเติมกฎใหม่ เพื่อคืนพื้นที่ ~1.5–2 KB)*:**
   - กระชับ L59 ที่อธิบายรายละเอียด spawn tool / model tier ซ้ำกับ `references/harness-tools.md` ให้เหลือแค่อ้างอิง `references/harness-tools.md` + `references/worker-contract.md`
   - กระชับข้อความอธิบายภาษาไทยยาว ๆ ใน L45–L54 (ลด UTF-8 3-byte overhead โดยคงความหมายและคำหลักครบ 100%)
   - คงคำว่า `concise Thai` ไว้ตามข้อกำหนดภาษา `--th`
2. **เติมกฎ P1 ใน [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) (Phase 1):**
   - **Step 1 (Adaptive Discovery):**
     - **First-Turn Echo-Back** (~150–200 คำ สำหรับโจทย์/สเปกละเอียด) + **Implicit How Delegation** (พูดถึง outcome = ให้ agent เลือก how และประกาศเป็น agent call; ห้ามเขียนในสเปกเสมือน user เลือกเอง)
     - **Incremental Playback + Readiness Summary** (เฉพาะงาน `Project` ก่อนร่างสเปก)
     - **Multi-Project Split & Mid-Task Step-Up** (แตกโปรเจกต์อิสระทำทีละสเปก; ถ้า `Small` บานให้หยุดแจ้งแล้วขยับเป็น `Project`)
     - **Experiment vs. Preference Split** (แยกเรื่องที่วัดผล/ทดลองได้ด้วย probe/spike ออกจาก product/preference choice ที่ต้องถามผู้ใช้)
   - **Step 2 (`## 2. Approaches & Trade-offs`):**
     - แยกชัด 3 รายการ: **Author Decisions**, **Agent Calls**, และ **Left to Builder** + กฎห้ามอ้าง `Rejected by maintainer` โดยไม่มีลิงก์อ้างอิง
   - **Step 3 (Dual Goldfish Audit & 4-Way Triage):**
     - บังคับ **Paraphrase-First (3–5 บรรทัด)** ใน Role B (Builder Check): สรุป *What this proposes* + *Existing flow per spec* ก่อนตั้งคำถาม (สรุปผิดเจตนา = `[Blocker]`)
     - ขยาย Step 3.3 เป็น **4-Way Audit Triage** สำหรับทั้ง Role A และ Role B: `FIX` / `CONTEST (with path:line)` / `ESCALATE (org/policy to user)` / `AGENT CALL`
3. **Propagate `Author Decisions` vs `Left to Builder` ไปยัง Phase 2, 3, 4:**
   - **[`skills/tstack/references/phase2-plan.md`](../skills/tstack/references/phase2-plan.md) (Phase 2):** Step 2.2 ถ่ายทอด `Author Decisions` & `Left to Builder` ลง Per-Repo Handoff Spec; Step 2b (`--refine`) ระบุให้ข้อที่เป็น `Left to Builder` ใช้ `[LOCAL-ADJUST]` โดยไม่ต้องเปิด `[QUESTION]`
   - **[`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md) (Phase 3):** Step 1.7 (`Rulings vs. Stops`) ระบุข้อ `Left to Builder` ตัดสินใจต่อด้วย `Ruling:` ได้ทันที แต่ห้ามกลับลำ `Author Decision`; Step 2.2 Reviewer เคารพขอบเขตนี้
   - **[`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) (Phase 4):** Step 2 Goldfish Diff Audit เคารพขอบเขต `Left to Builder` และตอบในภาษาเดียวกับ Spec; Step 4.3 PR Briefing `## Tradeoffs` อ้าง Secondary Trade-off จาก Spec Section 2
- **Gate W2:** ตรวจขนาด `phase1-req.md` ต้อง **`≤ 15.5 KB` (`< 16,384 B`) และ `≤ 110` บรรทัด** + รัน `t-skill-check.ps1`/`.sh` และ `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 3 (P2 + P3): Architecture Depth, Lazy `phase1-deep-ideation.md` & Cross-Harness Visual

1. **[`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) (เติมเฉพาะแกนเบา ~6–8 บรรทัด):**
   - **Step 1.3 (Approaches Gate — `Project`):** เพิ่ม **Architecture Shape Rubric** แบบกระชับ (types/signatures/boundaries + *Single State Owner*, *Minimal Caller Surface / Boundary-Only Validation*, *Invalid States Unrepresentable*, *Secondary Operational Trade-off*, และคำถาม TRIZ 1 ข้อเรื่อง false compromise)
   - **Step 3.2 (Role A Prompt):** เพิ่ม 2 เลนส์ (**Cost/Quota/Latency economics**, **Observability/SRE debuggability**) + กฎ `"if balanced, do not invent speculative complexity"`
   - **Step 1.5 (Visual Sketch):** อ้าง `references/harness-tools.md` + กฎ **Tool, Not Mode** (offer แยก 1 ข้อความ just-in-time, ไม่เสนอซ้ำถ้าปฏิเสธ, เช็ก per-question)
   - **Opt-In Pointer:** เพิ่ม 1 บรรทัดชี้ไป `references/phase1-deep-ideation.md` เมื่อใช้ `--reframe` / `--arena` หรือเจอโจทย์ novel/contested architecture
2. **สร้างไฟล์ใหม่: `skills/tstack/references/phase1-deep-ideation.md` *(Lazy-Loaded, เป้าหมาย `≤ 90` บรรทัด / `≤ 10 KB`)*:**
   - **Module A — Problem Reframing & Sharpening (`--reframe`):** แยก 2–3 กรอบปัญหาที่เป็นไปได้ + ศัพท์เทคนิค/pattern ที่เปลี่ยนวิธีสร้างได้จริง + สิ่งที่ยังไม่ได้นึกถึง + rawest material & external proof criteria
   - **Module B — TRIZ Compact Pattern Catalog:** 6–8 transforms หลัก (Segmentation, Extraction, Preliminary Action, Beforehand Cushioning, Inversion, Intermediary) พร้อม Secondary Operational Trade-off
   - **Module C — Lite Architecture Arena (`--arena`, Opt-In Only):** Frame rubric 3–5 ข้อ → Fan-out 2 candidate proposals แบบ parallel (isolated paths) → Cross-Vendor Judge (ถ้า harness/model profile รองรับ) → Pick & Graft เข้าสู่ `## 2. Approaches & Trade-offs`
3. **อัปเดต Orchestrator & Shared Refs:**
   - [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md) (L20): เพิ่ม `(Phase 1: --reframe, --arena)` ในบรรทัด `/tstack phase <N>` (คง `≤ 80` บรรทัด)
   - [`skills/tstack-phase1/SKILL.md`](../skills/tstack-phase1/SKILL.md) (L10): อ้าง opt-in `--reframe` / `--arena` และ Paraphrase-First Audit
   - [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md) (L20): เพิ่ม `[--reframe|--arena]` ที่บรรทัด `/tstack-phase1` (คง `≤ 80` บรรทัด)
   - [`skills/tstack/references/harness-tools.md`](../skills/tstack/references/harness-tools.md) (L7–L26): เพิ่ม 1 แถว **Visual Sketch / Companion** (`AGY: generative_ui / Mermaid` | `Claude: ASCII/Mermaid/HTML` | `Codex: ASCII/Mermaid/HTML`) และหมายเหตุ **Cross-Vendor Judge** สำหรับ `--arena` (คง `≤ 90` บรรทัด)
- **Gate W3:** ตรวจขนาด `phase1-req.md` **`≤ 15.5 KB` (`< 16,384 B`) / `≤ 115` บรรทัด**, `phase1-deep-ideation.md` **`≤ 10 KB` / `≤ 90` บรรทัด**, `SKILL.md` **`≤ 80` บรรทัด**, `harness-tools.md` **`≤ 90` บรรทัด** + รัน `t-skill-check.ps1`/`.sh` และ `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 4 (Finalize): Static Skill Invariants, Behavioral Evals & Docs

1. **[`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) & [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh):**
   - อัปเดต Phase 1 invariants: เพิ่ม `Paraphrase-First`, `ESCALATE`, `Left to Builder`, `phase1-deep-ideation.md` และปรับชื่อ label `"Thai Default Prose"` → `"Multi-Language Prose"`
   - เพิ่ม block ตรวจสอบ `references/phase1-deep-ideation.md` (`≤ 90` บรรทัด, `≤ 16 KB` soft / `20 KB` hard, มี `--reframe`, `--arena`, `TRIZ`, `Cross-Vendor`)
   - ตรวจ link integrity จาก `SKILL.md` / `phase1-req.md` → `phase1-deep-ideation.md`
2. **[`evals/test_scenarios.yaml`](./test_scenarios.yaml):**
   - เพิ่ม Phase 1 behavioral scenarios ครอบคลุม:
     - Paraphrase-First + 4-Way Triage (`CONTEST` ด้วย `path:line` / `ESCALATE` นโยบายองค์กร) + `--en` default Goldfish language alignment
     - Experiment-vs-Preference split & `Author Decisions` vs `Left to Builder`
     - Opt-in `--reframe` / `--arena` (ไม่ถูกเปิดเองในงาน `Small`)
3. **[`README.md`](../README.md):**
   - อัปเดตรายการ reference (`references/phase1-deep-ideation.md`) และตัวเลือกคำสั่ง Phase 1 (`--reframe`, `--arena`)
- **Final Gate:** รัน `t-skill-check.ps1`, `t-skill-check.sh` และ `python evals/run_evals.py --mode deterministic` → **PASS ครบทุก suite, 0 errors, 0 warnings**

---

## 4. เกณฑ์ตรวจรับสุดท้าย (Definition of Done)

- [ ] `skills/tstack/scripts/t-skill-check.ps1` และ `t-skill-check.sh` ผ่าน **0 errors, 0 warnings**
- [ ] `skills/tstack/references/phase1-req.md` มีขนาด **`< 16 KB`** และ **`≤ 115` บรรทัด** (ไม่ติด soft warning `16 KB`)
- [ ] `skills/tstack/references/phase1-deep-ideation.md` มีขนาด **`≤ 10 KB`** และ **`≤ 90` บรรทัด** (โหลดเฉพาะเมื่อเรียก)
- [ ] `skills/tstack/scripts/t-spec-lint.ps1` และ `t-spec-lint.sh` ตรวจ rule เท่ากัน 100% (Status, Distributed Headers, Em-dash, Emoji, Unslop, AC, Links)
- [ ] `python evals/run_evals.py --mode deterministic` ผ่านครบทุก fixture (`SKILL-HYGIENE`, `P0`, `P1-02` รวมถึง Handoff Spec + negative fixtures, `P2`, `P3`, `P4`)
- [ ] คงหลัก Ultra-Lightweight ของ `t-stack`: ไม่เพิ่มจำนวน Goldfish subagent ในงานปกติ (คงไว้ที่ 1 ตัวสำหรับ Small / 2 ตัวสำหรับ Project) และไม่เปิด `--reframe` / `--arena` เป็น default
