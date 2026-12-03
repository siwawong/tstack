# แผนการปรับปรุง `t-stack` — กลุ่มที่ 3: Spec Drafting & Technical Writing

> [!NOTE]
> แผนฉบับนี้จัดทำจากการเปรียบเทียบ `t-stack` ปัจจุบัน (หลังผ่าน Group 2) กับผล Benchmark **กลุ่มที่ 3: Spec Drafting & Technical Writing** ใน [`SKILLS_BENCHMARK.md`](./SKILLS_BENCHMARK.md) (EGM `egm-draft`, `egm-drift-report`, `agents/style.md` และ pstack `technical-writing`, `unslop`, `bro`) โดยต่อยอดจาก [`GROUP2_IMPROVEMENT_PLAN.md`](./GROUP2_IMPROVEMENT_PLAN.md)
>
> **หลักการคุมความเสี่ยงที่รวมอยู่ในแผนนี้แล้ว:**
> 1. **Selective Hybrid Merge สำหรับ `unslop`:** ไม่สร้างสกิลแยก `t-unslop` (กัน skill sprawl) และคัดกรองเฉพาะกฎที่ไม่ชนศัพท์เทคนิค (`vector`, `primitive`, `surface`, `harness`) หรือ Exact H2 Title Case ของ `t-stack`
> 2. **Single-Source Deterministic Lint (`t-spec-lint -Mode Spec | PR`):** ใช้ชุด pattern เดียวกันตรวจทั้ง Spec (Phase 1) และ PR Briefing `<= 40` บรรทัด (Phase 4) ทั้ง `.ps1`/`.sh` พร้อม anti-false-positive fixtures ทันทีใน **Wave 1**
> 3. **Byte-Budget & Per-Wave Gate:** แยก `/tstack drift` ออกเป็น lazy reference (`references/drift-check.md`, `≤ 6 KB`), คุม `phase1-req.md` และ `phase4-ship.md` ให้อยู่ **`< 16 KB` (0 warnings)** และรัน `t-skill-check` + `evals/run_evals.py --mode deterministic` หลังจบ **ทุก Wave**

---

## 1. มติการประเมิน `unslop` ของ `pstack` (Selective Hybrid Merge)

**ข้อสรุป:** **ไม่รวมเป็นสกิลแยก (`/t-unslop`)** แต่ **รวมแบบ Selective Hybrid Merge** เข้าสู่ `t-spec-lint` + Prompt Rules ใน Phase 1 และ Phase 4

| กลุ่มการคัดเลือก | เลขข้อใน [`backup/pstack/skills/unslop/SKILL.md`](../backup/pstack/skills/unslop/SKILL.md) | รายละเอียด / เหตุผล | ปลายทางใน `t-stack` |
| :--- | :--- | :--- | :--- |
| **A. Deterministic Lint (0 False Positive)** | **7, 8, 13*(chain)*, 18, 20, 23, 26*(คัดคำ)*** | เพิ่ม AI vocab (`additionally`, `crucial`, `foster`), filler (`serves as`, `stands as`, `boasts`, `in order to`, `it is important to note`), chatbot phrases (`I hope this helps`, `Let me know if`), buzz-nouns ที่ไม่ใช่ศัพท์โค้ด (`paradigm`, `flywheel`, `north star`, `synergistic`, `nexus`), และคำไทย slop (`ครบวงจร`, `ตอบโจทย์`, `อย่างมีประสิทธิภาพ`) คู่กับ em-dash chain + decorative emojis เดิม | [`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1) & [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) *(รองรับ `-Mode Spec \| PR`)* |
| **B. Prompt Rules (เชิงความหมาย)** | **3, 5, 9, 11, 16, 22, 24, 25, 27, 28–30** | ตัด trailing `-ing` ที่ไม่เพิ่มข้อเท็จจริง, ห้าม vague attributions, ตัด `"not just X, but Y"`, ห้าม bold lead-in ซ้ำคำ, จำกัด hedge อย่างมาก 1 คำ (`may`), **Transferability Test** (*ตัดประโยคที่ก๊อปไปแปะโปรเจกต์อื่นได้โดยไม่แก้*), Active Voice + ตัวเลข/กลไกจริง | [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) Step 2 + [`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) Step 4.3 |
| **C. ไม่นำมารวม (Avoid)** | **10, 12, 13*(สุดโต่ง)*, 14, 15, 17, 19, 26*(ศัพท์โค้ด)*, 33** | • **Rule 17:** ขัด Exact Title-Case H2 (`## 1. Objective & Scope`)<br>• **Rule 26 (ศัพท์โค้ด):** ห้ามแบน `vector`, `primitive`, `surface`, `harness`, `scaffolding`, `substrate` (เป็นศัพท์เทคนิคจริง)<br>• **Rules 13*(ห้ามวงเล็บ/dash ทั้งหมด)*, 14, 15, 19, 33:** ขัดกับ Markdown spec/tags (`- **Status:**`, `RED -> GREEN`, `AC-1`, `PR`, `SHA`) และภาษาไทย/เวียดนาม | **ไม่นำเข้า** |

---

## 2. ภาพรวมผลกระทบข้าม Phase (Cross-Phase Impact Matrix)

| Phase / องค์ประกอบ | ระดับผลกระทบ | ไฟล์ที่แก้ไข | สรุปการเปลี่ยนแปลง |
| :--- | :---: | :--- | :--- |
| **Phase 0** *(Doctor/Setup)* | ⚪ ไม่กระทบ | — | ไม่มีผลกระทบ |
| **Orchestrator & Shared** | 🟡 ปานกลาง | [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md), [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md), *(ใหม่)* `skills/tstack/references/drift-check.md` | เพิ่ม read-only command `/tstack drift [path\|slug]` (ชี้ไป lazy ref `references/drift-check.md` เฉพาะตอนเรียก; `SKILL.md` เพิ่ม +1 บรรทัด → `66/80`) |
| **Phase 1** *(Spec Drafting & Audit)* | 🔴 หลัก | [`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md), [`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1), [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) | ขยาย `t-spec-lint` (`-Mode Spec\|PR` + Selective Unslop), เติม Predecessor Reconciliation, Claim Calibration (`DROP/CALIBRATE/RELOCATE/KEEP`), Transferability Test, Irreversible Arch + Failure Conditions, Provenance (`Author`/`Date`) + Opt-In Design Index |
| **Phase 2** *(Worktree & Plan)* | 🟢 เบา | [`skills/tstack/references/phase2-plan.md`](../skills/tstack/references/phase2-plan.md) | ระบุใน Handoff-Seed (Step 2.2) ให้ Per-Repo English Spec ปฏิบัติตามกฎ Unslop / Claim Calibration เดียวกัน |
| **Phase 3** *(TDD & Review)* | 🟢 เบา | [`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md) | เสริม 1 วลีใน Step 1.8 ให้ commit message กระชับตรงกลไกตามหลัก Unslop |
| **Phase 4** *(Verify & Ship)* | 🟠 สำคัญ | [`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) | บังคับ PR Briefing (`<= 40` lines) ใช้กฎ Unslop + ห้ามแปะ raw SHA/log dumps + รัน `scripts/t-spec-lint -Mode PR <body-file>` ก่อน `t-ship`; เพิ่ม Claim Calibration ใน Step 2 Goldfish Diff Audit |
| **Hooks** *(AGY/Claude)* | ⚪ ไม่กระทบ | — | ไม่มีผลกระทบ |
| **Gates, Evals & Docs** | 🟠 สำคัญ | [`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1), [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh), [`evals/run_evals.py`](./run_evals.py), [`evals/test_scenarios.yaml`](./test_scenarios.yaml), [`README.md`](../README.md) | เพิ่ม test fixtures สำหรับ `t-spec-lint -Mode PR` + Unslop ใหม่ + anti-false-positive (ศัพท์โค้ด `vector`/`primitive`/`harness` ต้อง `PASS`), เพิ่ม invariants ของ `drift-check.md` และ scenarios ใหม่ |

---

## 3. ลำดับการดำเนินการ (4 Waves + Per-Wave Verification Gates)

```mermaid
flowchart LR
    W1["Wave 1 (P0)\nขยาย t-spec-lint (-Mode Spec|PR)\n+ Selective Unslop (.ps1/.sh)\n+ run_evals.py (Spec/PR/FalsePos)"] --> G1{"Gate W1\n9/9 PASS"}
    G1 --> W2["Wave 2 (P1)\nPredecessor Reconciliation\n+ Claim Calibration (DROP/CALIBRATE/...)\n+ Transferability + Phase 2/3/4 Sync"] --> G2{"Gate W2\nphase1 ≤ 15.8 KB"}
    G2 --> W3["Wave 3 (P1+P2)\nสร้าง lazy references/drift-check.md\n+ /tstack drift ใน SKILL & help-guide\n+ Irreversible Arch + Provenance/Index"] --> G3{"Gate W3\nphase1 < 16 KB\ndrift ≤ 6 KB"}
    G3 --> W4["Wave 4 (Finalize)\nt-skill-check (.ps1/.sh)\n+ test_scenarios.yaml\n+ README.md"] --> G4{"Final Gate\n0 err / 0 warn\n9/9 PASS"}
```

---

### Wave 1 (P0): ขยาย `t-spec-lint` (`-Mode Spec | PR`) + Selective Unslop & Anti-False-Positive Tests *(Atomic Batch)*

1. **[`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1) & [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh):**
   - เพิ่ม parameter `-Mode Spec|PR` / `--mode spec|pr` (default = `Spec` เพื่อ backwards-compatible 100%)
   - **โหมด `Spec` (เดิม + เสริม):** เพิ่ม Selective Unslop pattern (`additionally`, `crucial`, `foster`, `serves as`, `stands as`, `boasts`, `in order to`, `it is important to note`, `I hope this helps`, `Let me know if`, `paradigm`, `flywheel`, `north star`, `synergistic`, `nexus`, และคำไทย `ครบวงจร`, `ตอบโจทย์`, `อย่างมีประสิทธิภาพ`) — **ห้ามแบน** `vector`, `primitive`, `surface`, `harness`, `scaffolding`, `substrate`
   - **โหมด `PR` (ใหม่สำหรับ Phase 4 PR Briefing):**
     - ตรวจ Line Budget **`<= 40` lines**
     - ตรวจว่ามีหัวข้อ `## Why` อย่างน้อย 1 หัวข้อ
     - ตรวจ Placeholder, Selective Unslop, Chained Em-dashes (`>= 2`), Decorative Emojis, และ Local Broken Links (ไม่บังคับ 5 H2 ของ Spec และไม่บังคับ `Status:` header)
2. **[`evals/run_evals.py`](./run_evals.py) (`det_p1_spec_lint` — ทำพร้อม Wave 1 ทันที):**
   - เพิ่ม **Anti-False-Positive Test:** Spec ที่มีศัพท์เทคนิคจริง (`vector index`, `primitive type`, `API surface`, `test harness`) ต้อง **`PASS`** ทั้ง `.ps1` และ `.sh`
   - เพิ่ม **Selective Unslop Negative Test:** จับ `serves as`, `it is important to note`, `north star`, `ครบวงจร` ได้ทั้ง `.ps1` และ `.sh`
   - เพิ่ม **`-Mode PR` / `--mode pr` Tests:** PR body `<= 40` บรรทัดที่สะอาดต้อง `PASS`; PR body ที่เกิน 40 บรรทัด หรือมี slop / placeholder / ขาด `## Why` ต้อง `FAIL` ทั้ง `.ps1` และ `.sh`
- **Gate W1:** รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 2 (P1): Predecessor Reconciliation, Claim Calibration & Cross-Phase Prose Sync

1. **[`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) (Phase 1 — คุมขนาดไม่เกิน `~15.2 KB`):**
   - **Step 2 (Predecessor Context Reconciliation):** เพิ่ม 1 ข้อก่อน Step 3: เมื่อร่าง Spec จากเอกสารตั้งต้น (PRD/RFC/ticket หรือผลจาก `--reframe`/`--arena`) ให้เทียบ Spec กับบริบทเดิมและลิสต์ **Contradictions** (จุดที่ขัดกับบริบทเดิมเพราะข้อเท็จจริงในโค้ด) และ **Material Additions** (การตัดสินใจระดับสถาปัตยกรรม/external interface/dependency ที่บริบทเดิมไม่ได้พูดถึง) ส่งขึ้น Gate 1 ให้ผู้ใช้ตัดสินใจ — ห้ามแก้กลับตามบริบทเดิมเงียบ ๆ
   - **Step 2 (Spec Writing Rules — Selective Unslop & Claim Calibration):**
     - เพิ่ม **Transferability Test & Active Voice:** ตัดประโยคกลวงที่แปะโปรเจกต์อื่นได้โดยไม่แก้, ตัด trailing `-ing` / filler (`in order to`, `serves as`, `not just X, but Y`), จำกัด hedge ไม่เกิน 1 คำ (`may`), ใช้ active voice
     - เพิ่ม **Claim Calibration (`DROP | CALIBRATE | RELOCATE | KEEP`):** ทุก caveat ต้องระบุการตัดสินใจของ operator/builder (`DROP` blanket disclaimer, `CALIBRATE` คำเคลมให้ตรงหลักฐานที่ตรวจแล้ว, `RELOCATE` คำเตือนไปวางหน้าขั้นตอนที่เกี่ยวข้อง)
   - **Step 3.2 (Role A Prompt):** เติม 1 วลีให้ตรวจ **uncalibrated claims / defensive caveats (`DROP`/`CALIBRATE`/`RELOCATE`)** ควบคู่กับเลนส์เดิม
2. **[`skills/tstack/references/phase2-plan.md`](../skills/tstack/references/phase2-plan.md) & [`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md) (Phase 2 & 3 — เบา):**
   - `phase2-plan.md` Step 2.2: ระบุให้ Per-Repo English Handoff Spec ปฏิบัติตาม Spec Writing / Unslop & Claim Calibration rules (บังคับด้วย `t-spec-lint`)
   - `phase3-tdd.md` Step 1.8: เพิ่ม 1 วลีให้ commit message กระชับตรงกลไก ไม่มี AI slop/filler
3. **[`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) (Phase 4 — สำคัญ):**
   - **Step 2 (Goldfish Diff Audit):** เพิ่มตรวจ uncalibrated runtime/AC claims (`CALIBRATE` ให้ตรงกับหลักฐาน Step 1 จริง)
   - **Step 4.3 (One-Minute PR Briefing):** เพิ่มกฎ Unslop & Anti-Dump (*no promotional filler, no generic claims, no raw SHA lists or swarm/test log dumps—link artifacts instead; every metric/count must come from fresh command output; spell out internal acronyms on first use*) และสั่งรัน `scripts/t-spec-lint.ps1 -Mode PR <body-file>` / `scripts/t-spec-lint.sh --mode pr <body-file>` ก่อนเรียก `t-ship`
- **Gate W2:** ตรวจขนาด `phase1-req.md` **`< 15.5 KB`** และ `phase4-ship.md` **`< 16 KB`** + รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 3 (P1 + P2): Graphify-Backed Drift Check (`/tstack drift`) + Irreversible Arch & Provenance

1. **สร้างไฟล์ใหม่ (Lazy Reference): `skills/tstack/references/drift-check.md` *(เป้าหมาย `≤ 70` บรรทัด / `≤ 6 KB`)*:**
   - โหลดเฉพาะเมื่อเรียก `/tstack drift [path|slug]` (0 ambient cost)
   - **Strict Read-Only Protocol:** ห้ามแก้โค้ดหรือเอกสารอัตโนมัติ (สร้างรายงานผลในแชต หรือบันทึกไฟล์เฉพาะเมื่อผู้ใช้ขอ)
   - **Step 1 — Graphify AST Sync & Target Discovery:** รัน `scripts/t-graph` เพื่ออัปเดต AST (0 LLM tokens), ระบุชุดเป้าหมาย (`docs/designs/*-spec.md` หรือ module contract `README.md` ที่ระบุ หรือทั้งหมดใน `docs/designs/`)
   - **Step 2 — 2-Way Drift Analysis (Graphify-First + Targeted Reads):** ตรวจทีละไฟล์ (sequential กัน context overflow) 2 ทิศทาง:
     - *Doc → Code:* Missing Features, Incomplete Models/Schemas (fields/endpoints ที่เอกสารระบุแต่โค้ดไม่มี), Logic Shortcuts (hardcode แทน logic), Architectural Divergence
     - *Code → Doc:* พฤติกรรม/contract สำคัญที่ถูกเพิ่มหรือแก้ในโค้ดแต่เอกสาร/README ยังเก่า
   - **Step 3 — Severity & Diff-Only Report:** รายงาน **เฉพาะส่วนต่าง** (ถ้าตรงกันตอบ `"No drift detected"`), แบ่ง 3 ระดับ (`[Breaking Contract Drift]`, `[Stale Doc]`, `[Undocumented Behavior]`) พร้อม `file:line` citation และแนะนำจุดที่เอกสารควรเพิ่มลิงก์ไปยังไฟล์โค้ดเพื่อให้ตรวจครั้งถัดไปถูกขึ้น
2. **อัปเดต Orchestrator & Help:**
   - [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md): เพิ่ม 1 บรรทัด `- /tstack drift [path|slug] [--en|--th|--vi] → Load references/drift-check.md ...` (`66/80` บรรทัด)
   - [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md): เพิ่ม 1 บรรทัด `/tstack drift [path|slug]` ใน Command Menu (`39/80` บรรทัด)
3. **[`skills/tstack/references/phase1-req.md`](../skills/tstack/references/phase1-req.md) (เติม P2 กระชับ ~450 B, คุมรวมให้ยัง `< 16 KB`):**
   - **Step 1.1 & 1.3 (Irreversible Architecture & Failure Conditions):** ระบุข้อยกเว้นของ Implicit How Delegation — สำหรับ **Irreversible Architectural Choices** (DB schema, storage, external API/protocol, auth boundary) ต้องให้ผู้ใช้ยืนยันพร้อมระบุ **Failure Conditions** ของแต่ละแนวทางใน Approaches Gate
   - **Step 2 (Header Provenance) & Gate 1 (Opt-In Design Index):** เพิ่ม recommended header `- **Author:** <git user.name> | **Date:** YYYY-MM-DD` (1 บรรทัด) และใน Gate 1 หลัง `Status: APPROVED` ระบุว่า *"If `docs/designs/SITEMAP.md` or `docs/designs/README.md` already exists, register the approved spec there (never create one unasked)."*
   - *(Byte-Budget Guard: หาก `phase1-req.md` เกิน `15.8 KB` ให้กระชับ wording ส่วนซ้ำใน Step 0/Step 2 ทันทีเพื่อให้ต่ำกว่า `16,384 B` เสมอ)*
- **Gate W3:** ตรวจขนาด `phase1-req.md` **`< 16 KB` / `≤ 115` บรรทัด**, `drift-check.md` **`≤ 6 KB` / `≤ 70` บรรทัด**, `SKILL.md` **`≤ 80` บรรทัด** + รัน `t-skill-check.ps1`/`.sh` + `run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 4 (Finalize): Static Invariants, Behavioral Evals & Docs

1. **[`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) & [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh):**
   - เพิ่ม invariant ใน `SKILL.md`: `references/drift-check.md`
   - เพิ่ม invariant ใน `phase1-req.md`: `Predecessor` (Reconciliation), `CALIBRATE` (Claim Calibration), `Failure Conditions`
   - เพิ่ม invariant ใน `phase4-ship.md`: `t-spec-lint` (`-Mode PR` / `--mode pr`)
   - เพิ่ม block ตรวจ `references/drift-check.md` (`≤ 70` บรรทัด, `≤ 16 KB`, มี `Graphify`, `No drift detected`, `Read-Only`, `Breaking Contract Drift`)
2. **[`evals/test_scenarios.yaml`](./test_scenarios.yaml):**
   - เพิ่ม behavioral scenarios:
     - `P1-07`: Predecessor Context Reconciliation (Contradictions & Material Additions) + Claim Calibration (`DROP/CALIBRATE/RELOCATE`) + Irreversible Arch Failure Conditions
     - `P4-05`: PR Briefing Anti-Slop & `t-spec-lint -Mode PR` Gate (reject >40 lines / slop / raw SHA dump)
     - `DRIFT-01`: Read-Only `/tstack drift` 2-Way Doc-vs-Code Detection (Graphify-first, diff-only, no file mutations)
3. **[`README.md`](../README.md):**
   - เพิ่ม `/tstack drift [path|slug]` ในตัวอย่างคำสั่ง และระบุ `t-spec-lint -Mode PR` + Selective Unslop + Predecessor Reconciliation ในภาพรวม Phase 1 & Phase 4
- **Final Gate:** รัน `t-skill-check.ps1`, `t-skill-check.sh` และ `python evals/run_evals.py --mode deterministic` → **0 errors, 0 warnings, 9/9 PASS**

---

## 4. เกณฑ์ตรวจรับสุดท้าย (Definition of Done)

- [ ] `skills/tstack/scripts/t-skill-check.ps1` และ `t-skill-check.sh` ผ่าน **0 errors, 0 warnings**
- [ ] `skills/tstack/references/phase1-req.md` และ `phase4-ship.md` มีขนาด **`< 16 KB`** และ **`≤ 115` บรรทัด** (ไม่ติด soft warning `16 KB`)
- [ ] `skills/tstack/references/drift-check.md` มีขนาด **`≤ 6 KB`** และ **`≤ 70` บรรทัด** (โหลดเฉพาะเมื่อเรียก `/tstack drift`)
- [ ] `skills/tstack/scripts/t-spec-lint.ps1` และ `t-spec-lint.sh` รองรับ `-Mode Spec | PR` เท่ากัน 100%, จับ Selective Unslop ได้แม่น และ **ไม่ false-positive** บนศัพท์เทคนิค (`vector`, `primitive`, `surface`, `harness`)
- [ ] `python evals/run_evals.py --mode deterministic` ผ่านครบทุก suite รวม PR mode + anti-false-positive + Git Bash parity
- [ ] ไม่สร้างสกิลแยก `t-unslop` และไม่นำ Section-by-Section modal friction ของ EGM เข้ามาเพิ่มภาระให้ผู้ใช้
