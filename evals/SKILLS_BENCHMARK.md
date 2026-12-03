# รายงานเปรียบเทียบและ Benchmark ชุดสกิลใน `backup/` (EGM vs Superpowers vs pstack)

> [!NOTE]
> รายงานนี้วิเคราะห์จากไฟล์จริงทั้งหมดใน [`backup/`](../backup) จำนวน **85 `SKILL.md` files** (EGM 8 สกิล, Superpowers 15 สกิล, pstack 62 สกิล) พร้อมโครงสร้าง `agents/`, `scripts/`, `hooks/`, `tests/` และเทียบเกณฑ์เพื่อใช้เป็น **Engineering Benchmark** สำหรับการพัฒนาและปรับปรุง `t-stack` ต่อไป

---

## 1. ภาพรวมเชิงปริมาณและสถาปัตยกรรม (Suite-Level Overview)

| มิติการเปรียบเทียบ | EGM (`v0.1.1`) | Superpowers (`v7.0.2`) | pstack (`v0.15.48` mirror) | *(อ้างอิง)* `t-stack` ปัจจุบัน |
| :--- | :--- | :--- | :--- | :--- |
| **ที่มา / ปรัชญาหลัก** | Spec-Driven + แยกบริบท **Elephant vs Goldfish** เพื่อลด Confirmation Bias | **Methodology-as-Skills** บังคับวินัย SDLC ผ่าน Behavioral Guardrails + TDD | **Anti-Slop, Depth-First & Empirical Proof** ปฏิเสธ upfront plan เน้นรันพิสูจน์จริง | **Ultra-Lightweight 4-Phase SDLC** เน้น Progressive Disclosure + Tool Offloading |
| **จำนวน `SKILL.md`** | **8** สกิล (`1,407` บรรทัด / `105.7 KB`) | **15** สกิล (`2,553` บรรทัด / `143.1 KB`) | **62** สกิล (`35` ops + `24` principles + `3` benny / `1,946` บรรทัด / `225.8 KB`) | **6** สกิล (`113` บรรทัด / `19.1 KB` + `8` lazy refs) |
| **ขอบเขต SDLC** | Pre-code หนักมาก (Bootstrap → Brainstorm → Draft → 5-Stage Review → Drift; มี `egm-lite` สำหรับงานเล็ก) | End-to-End (Brainstorm → Plan → Worktree → SDD/Inline TDD → Debug → Review → Finish Branch → Forensics) | เกือบครบวงจร **ยกเว้น Formal Spec/PRD** เด่นมากด้าน Runtime/Formal Verification, Shipping, Overnight Ops, Self-Learning | End-to-End 4 Phase + Phase 0 Setup + Multi-Repo Distributed Handoff & Staged Resync |
| **สัดส่วน Determinism vs Prompt** | **~5% Deterministic / ~95% Prompt** (สคริปต์มีเฉพาะ packaging/CI ไม่มี runtime helper) | **~30% Deterministic / ~70% Prompt** (มี `sdd-*`, `task-brief`, `review-package`, `task-done`, `server.cjs`, hooks) | **~35% Deterministic / ~65% Prompt** (มี `statechart` TS compiler, `watch-pr` CLI, `worktree-audit.sh`, `log.sh` แต่ orchestration ยังใช้ prompt) | **~55% Deterministic / ~45% Prompt** (มี `t-doctor`, `t-graph`, `t-init`, `t-spec-lint`, `t-test`, `t-diff-pack`, `t-ship` ทั้ง `.ps1`/`.sh`) |
| **Ambient Token Cost (ตอนเปิด Session)** | **ต่ำมาก** (`disable-model-invocation: true` ทั้ง 8 สกิล) | **ปานกลาง** (ฉีด `using-superpowers` ~500 คำผ่าน `SessionStart` hook) | **ต่ำมาก** (`disable-model-invocation: true` 58/59 สกิล ยกเว้น `setup-pstack`) | **ต่ำมาก** (Micro-footprint `SKILL.md` โหลด `references/` เฉพาะตอนใช้) |
| **Active Compute / Token Cost** | **สูงมาก** (Brainstorm 7 ตัว, Review 9–18+ ตัว, ใช้ ~8–10 นาที) | **ปานกลาง–สูงมาก** (Inline คุ้มค่า แต่ SDD สูงสุดถึง ~12 subagents/task; Diagnose ยิง 7 ตัวเสมอ) | **สูงมาก** (Multi-model `xhigh` panels, `arena`/`interrogate` 3+ worktrees, verification swarms) | **ต่ำ–ปานกลาง** (Offload AST ไป Graphify, บีบ output ผ่าน Headroom, ยิง Goldfish เฉพาะจุด) |
| **Cross-Harness Portability** | **ดีมาก (8+ hosts)** แพ็กจากแหล่งเดียว แต่บล็อกเมื่อ host ไม่มี subagent | **ดีที่สุด (16 harnesses)** มี hook, plugin, tool-mapping refs ครบ | **ต่ำ–ปานกลาง** เกิดมาเพื่อ Cursor (Custom Mode, `/loop`, Cloud Agents, `cursor-team-kit`, `benny`) มี adapter เฉพาะบางส่วน | **ดี (AGY, Claude, Codex)** + สคริปต์คู่ขนาน native `.ps1`/`.sh` |
| **Windows Native Readiness** | **ดี** (Python packaging/CI รองรับ Windows; ไม่มี bash runtime helper) | **ปานกลาง** (พึ่ง Git Bash / MSYS2 ผ่าน `run-hook.cmd` และ bash/awk helpers) | **ต่ำ** (`log.sh`, `worktree-audit.sh`, `statechart` wrapper เป็น POSIX bash) | **ดีเยี่ยม** (ทุก runtime script มีทั้ง PowerShell `.ps1` และ Bash `.sh`) |
| **Testing & Eval Maturity** | Unit tests โครงสร้าง/packaging แน่น (19 modules) + live probes บางส่วน แต่ `test_scenarios.yaml` ยังไม่รันอัตโนมัติ | **ดีที่สุด** (Static lint gates + script tests + live CLI token/trigger tests + external Quorum eval harness + pressure scenarios) | แน่นเฉพาะ deterministic tools (`statechart` 356 corpus fixtures + Java oracle, `watch-pr` unit tests) + มี `playbooks/eval.md` | มี offline fixture regression (0 tokens) + live multi-runner behavioral evals (`evals/`) |

### แผนผังเปรียบเทียบความครอบคลุม SDLC

```mermaid
flowchart LR
    S0["0. Setup / Onboarding"] --> S1["1. Ideation / Discovery"]
    S1 --> S2["2. Spec & Design Audit"]
    S2 --> S3["3. Planning & Isolation"]
    S3 --> S4["4. Impl / TDD / Debug"]
    S4 --> S5["5. Diff & Code Review"]
    S5 --> S6["6. Runtime / Formal Proof"]
    S6 --> S7["7. PR Ship & Overnight Ops"]
    S7 --> S8["8. Drift / Forensics / Meta"]

    subgraph EGM["EGM (Spec & Audit Specialist)"]
      E1["Strong: S1-S2, S5-Spec, S8-Drift"]
      E2["Weak/Absent: S3-Worktree, S4-TDD, S6, S7"]
    end

    subgraph SP["Superpowers (Disciplined Execution Specialist)"]
      SP1["Strong: S1-S5, S7-Finish, S8-Forensics/Meta"]
      SP2["Weak/Absent: S6-Runtime/Formal E2E, Multi-Repo"]
    end

    subgraph PS["pstack (Verification & Autonomous Ops Specialist)"]
      PS1["Strong: S1-Deepen, S4-Craft, S5-Run-Proof, S6, S7-Autopilot, S8-Learn"]
      PS2["Weak/Absent: S2-Formal Spec, Cross-Harness/Windows"]
    end
```

---

## 2. เปรียบเทียบข้ามค่ายตามกลุ่มงาน SDLC (Head-to-Head Comparison)

### กลุ่มที่ 1: Entry Point, Bootstrap & Orchestration
* **EGM:** ใช้ Explicit Slash Commands ทั้งหมด (`disable-model-invocation: true`) ไม่มี Master Router แต่มี [egm-bootstrap](../backup/egm/skills/egm-bootstrap/SKILL.md) เพื่อสร้างเอกสารสัญญา `README.md` (Peanuts & Hay) ให้ codebase ก่อนเริ่มงาน
* **Superpowers:** ใช้ [using-superpowers](../backup/superpowers/skills/using-superpowers/SKILL.md) ฉีดผ่าน `SessionStart` hook เพื่อบังคับเช็กสกิลตั้งแต่เริ่ม ("even a 1% chance") ทำให้ zero-config แต่เสี่ยงสร้างความรำคาญในงานเล็ก และ `<SUBAGENT-STOP>` เคยรั่วจนต้องแก้เชิงโครงสร้างใน OpenCode plugin
* **pstack:** รวมศูนย์ที่ประตูเดียว [poteto-mode](../backup/pstack/skills/poteto-mode/SKILL.md) (122 บรรทัด) ที่จับคู่กับ 22 playbooks + 24 principle index + บังคับ `worker.md` ให้ subagent ทุกตัว มี [poteto-help](../backup/pstack/skills/poteto-help/SKILL.md) ช่วยนำทาง และ [setup-pstack](../backup/pstack/skills/setup-pstack/SKILL.md) จัดการ model budget ladder
* **ผู้ชนะด้าน Benchmark:** **pstack** ชนะด้าน **Progressive-Disclosure Router + Zero Ambient Noise** ส่วน **Superpowers** ชนะด้าน **Zero-Fork Cross-Platform Hook & Tool Mapping** (`references/*-tools.md`)

### กลุ่มที่ 2: Ideation, Brainstorming & Architecture
* **EGM ([egm-brainstorm](../backup/egm/skills/egm-brainstorm/SKILL.md)):** เด่นมากเรื่องการคุยแบบปลายเปิดก่อนยิง 7 Goldfish lenses (รวม TRIZ `inventive_catalyst` หา false compromise) และบังคับบันทึก `Alternatives Weighed` แต่แพงมาก (7 subagents ทุกครั้ง) และ `agents/style.md` ลืมต่อสายเข้า brainstorm
* **Superpowers ([brainstorming](../backup/superpowers/skills/brainstorming/SKILL.md)):** ผ่านการขัดเกลาจาก transcript จริง (v7.0.2) อ่านโค้ดก่อนถาม แยก "why" ออกจาก "how" เล่าทวนทีละ 200–300 คำ มี `builder-check-prompt.md` ตรวจ spec จากมุมคนลงมือสร้าง และมี **Visual Companion** (`server.cjs` zero-dep HTTP/WS) สำหรับออกแบบ UI ในเบราว์เซอร์ แต่ไฟล์ยาว (2,658 คำ) เงื่อนไขซับซ้อน
* **pstack ([architect](../backup/pstack/skills/architect/SKILL.md), [arena](../backup/pstack/skills/arena/SKILL.md), [sharpen](../backup/pstack/skills/sharpen/SKILL.md), [reframe](../backup/pstack/skills/reframe/SKILL.md)):** ไม่เขียน spec ยาว แต่ใช้ `reframe`/`sharpen` ยกระดับโจทย์ก่อนเริ่ม ใช้ `architect` (11 บรรทัด) ร่าง 2 shapes หรือเปิดศึก `arena` ให้หลาย model แข่งกันแล้วให้ cross-vendor judge ตัดสินและคัดจุดเด่นมา graft
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะด้านความสมดุลใช้งานจริง (อ่านโค้ดก่อน + builder check + opt-out ได้), **EGM** ชนะด้าน **TRIZ / Alternatives Weighed**, และ **pstack** ชนะด้าน **Prompt Deepening (`sharpen`/`reframe`) & Multi-Model Bakeoff (`arena`)**

### กลุ่มที่ 3: Spec Drafting & Technical Writing
* **EGM ([egm-draft](../backup/egm/skills/egm-draft/SKILL.md), [egm-drift-report](../backup/egm/skills/egm-drift-report/SKILL.md)):** โดดเด่นสุดด้านโครงสร้าง Design Doc — บังคับ "Author Decides Architecture" (ห้าม `"just pick one"`), แยก `FeatureRange` vs `DetailedRange`, มี Step 6.1 **Predecessor Context Reconciliation** ตรวจความขัดแย้งกับ brief เดิม แต่ friction สูงมาก (อย่างน้อย 6+ รอบอนุมัติ) และไม่มีตัวบังคับเชิงเทคนิคไม่ให้แก้โค้ด
* **Superpowers:** รวมการเขียน spec ไว้ปลายทางของ `brainstorming` ทำให้กระชับกว่า EGM แต่ไม่มีมาตรฐานเอกสารหลายระดับหรือตัวตรวจ drift ภายหลัง
* **pstack ([technical-writing](../backup/pstack/skills/technical-writing/SKILL.md), [unslop](../backup/pstack/skills/unslop/SKILL.md), [bro](../backup/pstack/skills/bro/SKILL.md)):** ไม่มี spec drafting workflow แต่มีมาตรฐานการเขียนที่ดีที่สุดใน 3 ค่าย (Diátaxis + Google Dev Style + STE + Global English + `unslop` บัญชีดำคำ AI slop ที่มีเลขข้อถาวร 3–33)
* **ผู้ชนะด้าน Benchmark:** **EGM** ชนะด้าน **Spec Governance & Reconciliation**, **pstack** ชนะด้าน **Prose Quality & Anti-Slop Craft**

### กลุ่มที่ 4: Planning & Workspace Isolation
* **EGM:** ไม่มีระบบ Git Worktree Isolation และไม่มี Atomic Task Plan (มีเพียง checklist ภายใน `egm-lite`)
* **Superpowers ([writing-plans](../backup/superpowers/skills/writing-plans/SKILL.md), [using-git-worktrees](../backup/superpowers/skills/using-git-worktrees/SKILL.md)):** วางโครงสร้างแผนได้ดีเยี่ยม — บังคับ `Global Constraints`, `Review Focus` (5 edge/failure classes), `Interfaces` (`Consumes`/`Produces`), และหลัก **"unambiguous, not complete"** เพื่อไม่ให้แผนบวม พร้อม `using-git-worktrees` ที่มี submodule guard, เช็ก `.gitignore`, ให้สิทธิ์ native worktree tool ก่อน fallback แต่ dependency auto-detect ยังล้าสมัย (`npm`/`poetry` hardcoded)
* **pstack (`worktree-audit.sh`, `playbooks/multi-phase-plan.md`):** ปฏิเสธการวางแผนล่วงหน้าในงานปกติ (ใช้เฉพาะ multi-PR stacked work) แต่มี `worktree-audit.sh` ที่เช็กขนาดดิสก์, สถานะ merge/PR และ transcript ล่าสุดได้แบบ deterministic
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะขาดในด้าน **Atomic Planning + Safe Worktree Setup** (เสริมด้วยแนวคิด `worktree-audit` ของ pstack)

### กลุ่มที่ 5: Execution, Coding Craft & Multi-Agent Parallelism
* **EGM ([egm-lite](../backup/egm/skills/egm-lite/SKILL.md)):** เป็นสกิลเดียวที่เขียนโค้ดได้ ข้อดีคือจับ baseline ของ dirty git tree ก่อนรันและใช้แท็ก `[⚠️ UNVERIFIED]`/`[⏳ ACK]` แต่ไฟล์บวมถึง 24.4 KB (ชนเพดาน Antigravity 24 KB), แยกขาดจาก `agents/*.md` และต้องป้อนคำสั่งเปลี่ยน state ทีละเทิร์น
* **Superpowers ([subagent-driven-development](../backup/superpowers/skills/subagent-driven-development/SKILL.md), [executing-plans](../backup/superpowers/skills/executing-plans/SKILL.md), [dispatching-parallel-agents](../backup/superpowers/skills/dispatching-parallel-agents/SKILL.md)):** ออกแบบ Execution Engine แข็งแกร่งมาก — มี 2 แทร็ก (SDD vs Inline) ใช้ ledger `.superpowers/sdd/<slug>/progress.md` ร่วมกันเพื่อให้ทนต่อ compaction และสลับโหมดกลางทางได้, ใช้สคริปต์ `task-brief` / `review-package` / `task-done` แยก diff และ log ออกจาก context หลัก, ยึดหลัก **"Rulings, not stalls"** + model tiering แต่ SDD ใกล้ชนเพดาน 20 KB (`19,740 B`), บังคับรัน task แบบ serial และค่า token สูงเมื่อเข้า fix-loop
* **pstack ([swarm](../backup/pstack/skills/swarm/SKILL.md), [typescript-best-practices](../backup/pstack/skills/typescript-best-practices/SKILL.md), [no-comments](../backup/pstack/skills/no-comments/SKILL.md)):** เด่นเรื่องความกล้าขนานงานใน isolated worktrees/cloud agents พร้อมเช็ก SHA receipt, มี `no-comments` (`comment-sicko`) ใช้คอมเมนต์เป็นเรดาร์หา root-cause workaround/lint-suppression และ `typescript-best-practices` ที่คมมาก แต่ผูกกับ Cursor cloud agents และมีเฉพาะภาษา TS
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะด้าน **Compaction-Safe Execution Architecture (Ledger + Scripted Handoffs + Dual Track)**, **pstack** ชนะด้าน **Parallel Swarm Receipt Checks & Root-Cause Code Craft**

### กลุ่มที่ 6: Testing, TDD & Debugging
* **EGM:** ไม่มี TDD หรือ Systematic Debugging workflow (`egm-lite` รัน test หลังเขียนโค้ดเสร็จ)
* **Superpowers ([test-driven-development](../backup/superpowers/skills/test-driven-development/SKILL.md), [systematic-debugging](../backup/superpowers/skills/systematic-debugging/SKILL.md)):** มาตรฐานทองคำด้านวินัย — TDD มี Iron Law + delete-and-restart + `writing-good-tests.md` (Mutation Check, ห้าม mirror assertions); Debugging มี 4 เฟส + **3-Fix Architectural Circuit Breaker** + `root-cause-tracing`, `defense-in-depth`, `condition-based-waiting` แต่เข้มงวดแบบ dogmatic ในงาน UI/glue และ `find-polluter.sh` ผูกกับ `npm test` แบบ linear scan
* **pstack ([tdd](../backup/pstack/skills/tdd/SKILL.md), `playbooks/bug-fix`, `runtime-forensics`, `trace-forensics`, `principle-attack-the-premise`):** ปรับ TDD ให้ pragmatic กว่า (*"Prefer no new test over a bad test"*) มุ่งเฉพาะ bug fix ที่คุ้มค่า และมี `attack-the-premise` (แก้พลาด 2 ครั้งให้ตั้งคำถามกับสมมติฐานร่วม)
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะด้าน **Structured Debugging + Anti-Rationalization TDD** (ควรผสานความ pragmatic ของ **pstack** เพื่อลด test theater ในงานที่ทดสอบด้วย unit test ไม่เหมาะ)

### กลุ่มที่ 7: Spec/Code Review & Resolution
* **EGM ([egm-review](../backup/egm/skills/egm-review/SKILL.md), [egm-review-loop](../backup/egm/skills/egm-review-loop/SKILL.md), [egm-resolve](../backup/egm/skills/egm-resolve/SKILL.md)):** ลึกที่สุดด้าน **Spec Review Pedagogy** — Stage 6 บังคับ paraphrase-first แบบไม่มี context, Stage 8 ตรวจ complexity regression หลังแก้รอบแรก, `egm-review-loop` คิด convergence (2 clean rounds + churn detection + explicit `not run`), และ `egm-resolve` แยก `CONTEST` (ต้องมีหลักฐานตรวจได้) / `ESCALATE` / `PROPOSE FIX` / `DECLINE` แต่สถานะ loop เก็บไว้แค่ในความจำแชตและกิน token มหาศาล
* **Superpowers ([requesting-code-review](../backup/superpowers/skills/requesting-code-review/SKILL.md), [receiving-code-review](../backup/superpowers/skills/receiving-code-review/SKILL.md)):** เด่นเรื่อง **"The spec is a vision document"** + บังคับลิสต์ `"Declined to judge"` + กันประจบประแจงเมื่อรับ review (`receiving-code-review`) พร้อม YAGNI grep check แต่ reviewer ใน SDD ไม่รันเทสต์เอง (เชื่อ log implementer) และการแบนคำว่า `"Thanks"` ทั้งหมดอาจดูแข็งเกินไปใน PR ทีมมนุษย์
* **pstack ([interrogate](../backup/pstack/skills/interrogate/SKILL.md), [blast-radius](../backup/pstack/skills/blast-radius/SKILL.md)):** ตัด noise รีวิวได้เด็ดขาดที่สุด — ทุก finding ใน `interrogate` ต้อง **พิสูจน์ด้วยคำสั่งที่รันจริง** และ parent รันซ้ำเพื่อยืนยัน; `blast-radius` บังคับหาจุดพังนอก diff ที่ grep ไม่เจอแล้วพิสูจน์บนบันไดหลักฐาน 5 ขั้น แต่ไม่จับปัญหา maintainability/style และแพงมาก
* **ผู้ชนะด้าน Benchmark:** **EGM** ชนะด้าน **Spec Audit & Triage Taxonomy**, **pstack** ชนะด้าน **Zero-Hallucination Run-Proven Review**, **Superpowers** ชนะด้าน **Anti-Sycophancy Feedback Handling**

### กลุ่มที่ 8: Verification, Formal Proof & Benchmarking
* **EGM:** ไม่มี runtime หรือ formal verification
* **Superpowers ([verification-before-completion](../backup/superpowers/skills/verification-before-completion/SKILL.md)):** กะทัดรัด (580 คำ) และได้ผลสูงมากในการหยุดการมโนว่าเทสต์ผ่าน แต่ยังเป็น prompt rule ล้วนและหยุดแค่ระดับ unit/build command
* **pstack ([create/maintain-verification-skill](../backup/pstack/skills/create-verification-skill/SKILL.md), [create/maintain-formal-verification-skill](../backup/pstack/skills/create-formal-verification-skill/SKILL.md), [statechart](../backup/pstack/skills/statechart/SKILL.md), [benchmark-checklist](../backup/pstack/skills/benchmark-checklist/SKILL.md), [show-me-your-work](../backup/pstack/skills/show-me-your-work/SKILL.md)):** **ทิ้งห่างอีก 2 ค่ายชัดเจน** — สร้างและบำรุงรักษา `verify-<app>` skill เฉพาะโปรเจกต์ที่ต้องรันผ่านจริงก่อนส่งมอบ, สร้าง formal verifier (TLA+) ที่บังคับ mutation test (*"Able to fail"*), มี compiler `statechart` แปลง TLC เป็น Mermaid + bug paths, มี 7-point benchmark vetting และ TSV decision log (`log.sh` กัน formula injection) + cross-model audit
* **ผู้ชนะด้าน Benchmark:** **pstack** ชนะขาดลอย (โดยใช้ `verification-before-completion` ของ Superpowers เป็น baseline rule ประจำวัน)

### กลุ่มที่ 9: Branch Finishing, PR Shipping & Async Operations
* **EGM:** ห้าม commit/PR โดยเด็ดขาด (โยนให้มนุษย์ทั้งหมด)
* **Superpowers ([finishing-a-development-branch](../backup/superpowers/skills/finishing-a-development-branch/SKILL.md)):** ปลอดภัยด้าน Git สูงมาก (ตรวจ detached HEAD, ตรวจ worktree ownership provenance, ไม่ใส่ `Discard` ในเมนูอัตโนมัติ, ห้าม `--force` ถ้ามีไฟล์ค้าง, รันเทสต์ซ้ำหลัง merge) แต่ยังขาด pre-PR secret/hygiene scan และ base-branch sync/rebase
* **pstack (`opening-a-pr`, `babysit`, `shipping`, `autopilot-full`, `watch-pr`, [ketchup](../backup/pstack/skills/ketchup/SKILL.md), [ketchup-video](../backup/pstack/skills/ketchup-video/SKILL.md), [make-bot-ui](../backup/pstack/skills/make-bot-ui/SKILL.md), `automations/benny`):** ออกแบบเพื่อ **Overnight / Multi-PR Shipping** ตัวจริง — มี `watch-pr` TS CLI ตามสถานะ CI/stack, เก็บ verdict ผ่าน `git patch-id`, เขียน PR briefing ≤40 บรรทัด, สรุปงานค้างผ่าน `ketchup` ที่ไม่ตัด action items, และ `benny` มี Slack triage → 2x UI repro → draft PR แต่ผูกกับ GitHub + Cursor แน่นมาก
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะด้าน **Git/Worktree Safety Invariants**, **pstack** ชนะด้าน **PR Lifecycle Automation & Async Catch-up UX**

### กลุ่มที่ 10: Codebase Understanding, Forensics, Meta-Skills & Continuous Learning
* **EGM ([egm-bootstrap](../backup/egm/skills/egm-bootstrap/SKILL.md)):** สร้างเอกสาร Peanuts/Hay `README.md` ถาวรใน repo แต่ไม่มี meta-skill หรือ transcript forensics
* **Superpowers ([writing-skills](../backup/superpowers/skills/writing-skills/SKILL.md), [diagnosing-superpowers](../backup/superpowers/skills/diagnosing-superpowers/SKILL.md)):** บุกเบิก **TDD-for-Skills**, ค้นพบหลัก **SDO** (`Use when...` โดยไม่สรุปขั้นตอนใน description) และ **Match the Form to the Failure** (ห้ามใช้ข้อห้ามกับงาน shaping); `diagnosing-superpowers` มี context-safety กัน JSONL บรรทัดยักษ์ + 2-pass secret scrub/audit + บังคับ `path:line` citation แต่บังคับยิง 7 analyst subagents เสมอ
* **pstack ([how](../backup/pstack/skills/how/SKILL.md), [why](../backup/pstack/skills/why/SKILL.md), [teach](../backup/pstack/skills/teach/SKILL.md), [recall](../backup/pstack/skills/recall/SKILL.md), [reflect](../backup/pstack/skills/reflect/SKILL.md), [correct](../backup/pstack/skills/correct/SKILL.md), [automate-me](../backup/pstack/skills/automate-me/SKILL.md), 24 `principle-*`):** ครบเครื่องด้าน Institutional Memory & Structural Learning — `why` บังคับสืบจาก git/PR ห้ามเดาจากโค้ด, `recall` กู้บริบทจาก transcript+live git, และ `correct` เปลี่ยนความผิดซ้ำ ≥2 ครั้งให้กลายเป็น lint/type/CI เชิงโครงสร้าง (`encode-lessons-in-structure`)
* **ผู้ชนะด้าน Benchmark:** **Superpowers** ชนะด้าน **Skill Engineering & Forensic Scrubbing**, **pstack** ชนะด้าน **Codebase Archaeology (`why`/`recall`) & Structural Self-Correction (`correct`)**

---

## 3. เจาะลึกข้อดี ข้อเสีย จุดแข็ง จุดอ่อน รายชุดและรายสกิล

### 3.1 EGM (`backup/egm` — 8 สกิล)

* **จุดแข็ง (Strengths):**
  1. แยก Epistemic Role ระหว่าง **Elephant** (ผู้เขียนที่มีบริบท) กับ **Goldfish** (ผู้ตรวจอ่านอย่างเดียวแบบศูนย์บริบท) อย่างเคร่งครัด ลดอาการ AI อวยงานตัวเองได้จริง
  2. คุณภาพงานตรวจเอกสารเหนือชั้นมาก (Comprehension paraphrase-first, Style caveat triage `DROP/CALIBRATE/RELOCATE/KEEP`, TRIZ `inventive_catalyst`, Step 6.1 Brief Reconciliation, `egm-resolve` 4 หมวด)
  3. สถาปัตยกรรม Single-Source Multi-Harness สะอาดมาก (8+ hosts) พร้อม `pack_plugin.py` แบบ deterministic, 19 unit test modules และความซื่อสัตย์ใน `TESTING.md`/`docs/harnesses.md`
  4. ยึดหลัก Artifact-First (ไม่พ่นเอกสารยาวลงแชต) และ Author Decides Architecture
* **จุดอ่อน (Weaknesses):**
  1. **ไร้ Deterministic Runtime Scripts 100%** — กฎห้ามแก้โค้ด, การไล่ BFS, การคำนวณเลขบรรทัด, การจำ settled findings ข้าม 5 รอบ และ drift check อาศัยความเชื่อฟังของ LLM ล้วน ๆ
  2. **ไม่ครอบคลุมหลัง Spec** — จงใจไม่ทำ TDD, Debugging, Worktree, Runtime Verification, และ PR Shipping
  3. **ความไม่สม่ำเสมอภายในชุด** — `egm-lite` (24.4 KB) ฉีกกรอบจากสกิลอื่น (ใช้ `[P0]`–`[P3]` แทน `Blocker/Major/Nit`, ไม่อ่าน `agents/*.md`, ไม่ถูกนับใน docs), `agents/style.md` มีโหมด Brainstorm ที่ไม่ถูกเรียกใช้ และคัดลอกกฎซ้ำหลายไฟล์
  4. `test_scenarios.yaml` ถูกเช็กแค่ schema ยังไม่มีตัวรัน behavioral eval อัตโนมัติ
* **ข้อดี (Pros):** หยิบใช้เฉพาะสกิลได้ทันที (เช่น `/egm-review` หรือ `/egm-drift-report`), ปลอดภัยสำหรับองค์กร (`disable-model-invocation: true`, ไม่ auto-commit), เอกสารที่ได้เก็บเป็น institutional memory ได้จริง
* **ข้อเสีย (Cons):** เปลือง token และเวลามาก (~8–10 นาทีต่อรอบ review เต็ม), บล็อกทันทีบน host ที่ไม่มี subagent และถ้า host ไม่รองรับ nested subagent ข้อมูลดิบจะทะลักเข้าบริบทหลัก, พิธีรีตองสูงใน `egm-draft`/`egm-review` โหมด interactive

| สกิลใน EGM | หน้าที่หลัก | จุดแข็งเฉพาะสกิล | จุดอ่อน / ข้อจำกัด |
| :--- | :--- | :--- | :--- |
| [egm-bootstrap](../backup/egm/skills/egm-bootstrap/SKILL.md) | สร้าง Peanuts/Hay `README.md` ทั้ง repo | มี >15-dir gate, ≤5 worker cap, ~1,500-line chunking, รักษาโน้ตเดิม | บีบพรอมต์แน่นมาก ไม่มี AST/FS script ช่วย เปลือง token ตอนอ่านทวนทั้งหมด |
| [egm-brainstorm](../backup/egm/skills/egm-brainstorm/SKILL.md) | ระดมสมอง + ยิง 7 Goldfish lenses → `concepts_brief.md` | Anti-sycophancy เข้ม, TRIZ catalyst, บันทึก `Alternatives Weighed` | แพงเสมอ (7 subagents), ลืมต่อ `style.md`, ซ้ำซ้อนกับ `execution_instructions.md` |
| [egm-draft](../backup/egm/skills/egm-draft/SKILL.md) | ร่าง Design Doc ทีละหัวข้อ | Author Decides Architecture, Step 6.1 brief reconciliation, แยก `DetailedRange` | Friction สูงมาก (6+ approval turns), ห้ามแก้โค้ดได้แค่ด้วย prompt |
| [egm-drift-report](../backup/egm/skills/egm-drift-report/SKILL.md) | เทียบ Docs/README กับโค้ดจริง | เบามาก (3.1 KB), ไม่ต้องใช้ subagent, เช็ก 2 ทิศทาง, รายงานเฉพาะส่วนต่าง | รันใน context เดียว เต็มไวใน repo ใหญ่, ไม่มี severity หรือแยก doc เก่า |
| [egm-lite](../backup/egm/skills/egm-lite/SKILL.md) | State machine 5 ขั้นสำหรับงานเล็ก + แก้โค้ด | ครบจบสุดใน EGM, จับ dirty git baseline, ระบบแท็ก `[⚠️ UNVERIFIED]`/`[⏳ ACK]` | ไฟล์ใหญ่ 24.4 KB ชนเพดาน, แยกขาดจาก `agents/*.md`, ไม่มี TDD, กดเทิร์นมือเยอะ |
| [egm-resolve](../backup/egm/skills/egm-resolve/SKILL.md) | คัดกรอง findings + แก้เอกสารตามมติมนุษย์ | กฎ epistemic คมมาก (`CONTEST` ต้องตรวจได้, `ESCALATE` แยกความรู้องค์กร) | Elephant เป็นคนจัดหมวดความผิดตัวเอง, ไม่มี diff/rollback preview |
| [egm-review](../backup/egm/skills/egm-review/SKILL.md) | ไปป์ไลน์ตรวจ spec 5 ขั้น (Stage 5–9) | Stage 6 paraphrase-first, Stage 8 กัน bloat regression, มี presets ยืดหยุ่น | แพงมาก (9–18+ subagents), เลขขั้น 5–9 ชวนงง, resolution gate ซ้อนกับ review-loop |
| [egm-review-loop](../backup/egm/skills/egm-review-loop/SKILL.md) | วนตรวจเอกสารใดก็ได้จน converge | สูตร 2 clean rounds + churn detection + explicit `not run` + re-scan บรรทัดใหม่ | จำ settled findings ในแชต (เสี่ยงหายตอน compact), เอกสารดีอยู่แล้วยังต้องรัน 2 รอบ |

---

### 3.2 Superpowers (`backup/superpowers` — 15 สกิล)

* **จุดแข็ง (Strengths):**
  1. **ผ่านการทดสอบจากความพังจริง (Empirically Hardened)** — แทบทุกกฎอ้างอิงจาก transcript จริง (เช่น 20 KB compaction cut, ledger กันรัน task ซ้ำ, กัน worker สปอว์น reviewer ซ้อน, prompt-cache preservation ใน OpenCode/Pi)
  2. **พกพาข้าม Harness ได้ดีที่สุดใน 3 ค่าย (16 Harnesses)** พร้อม polyglot `run-hook.cmd` + zero-fork `session-start` + `references/*-tools.md`
  3. **ผสม Deterministic Helpers ในจุดที่ Prompt เปราะบาง** (`sdd-workspace`, `task-brief`, `review-package`, `task-done`, `server.cjs`, static CI lint gates)
  4. **SDLC ครบวงจรพร้อม 2 แทร็กการรัน** (`subagent-driven-development` vs `executing-plans`) ที่แชร์ ledger ร่วมกัน และยึดหลัก "Rulings, not stalls"
  5. **Behavioral Engineering & Eval ระดับแนวหน้า** (Iron Laws, Rationalization Tables, SDO, Match the Form to the Failure, Quorum evals, pressure tests)
* **จุดอ่อน (Weaknesses):**
  1. **ขนาดพรอมต์บวมใกล้ชนเพดาน Compaction** — ทั้งที่ `discovery.md` แนะนำ `<500` คำ แต่ 13/15 สกิลเกิน 500 คำ (`subagent-driven-development` อยู่ที่ `19,740 B` เหลือพื้นที่แค่ 260 B ก่อนถูก Claude Code ตัดตอน compact)
  2. **ผูกกับ Bash/POSIX บน Windows** — helper scripts เกือบทั้งหมดต้องพึ่ง Git Bash/MSYS2 + `awk`/`sed` (ถ้าไม่มี Git Bash ตัว `SessionStart` hook จะเงียบหายไปเลย)
  3. **ช่องโหว่ SDLC สำคัญ** — ไม่มี Runtime/E2E Verification beyond unit tests, ไม่มี AST/Codebase Indexing หรือ Output Compression, ไม่มี Pre-PR Secret/Base-Sync Gate, และไม่รองรับ Multi-Repo
  4. **คอขวดการรันแบบ Serial** — SDD ห้ามรัน implementer ขนานกัน ส่วน `dispatching-parallel-agents` ไม่มี worktree isolation
  5. จุดหลุดเล็กน้อยข้ามสกิล (`task-start`/`task-done` เรียก helper โดยไม่ครอบ `bash` เสี่ยงพังถ้า `+x` หลุด, `requesting-code-review` ยังมี `HEAD~1` และ `{BRACES}` ไม่ตรงกับ `[BRACKETS]`, `using-superpowers` ลืมลิสต์ `gemini-tools.md`)
* **ข้อดี (Pros):** ลดอาการ vibe-coding drift ได้ชัดเจน, รันงานยาวหลายชั่วโมงได้เองและฟื้นจาก compaction ได้พร้อมสรุป `"Rulings I made"`, ปรับระดับต้นทุน/ความเข้มข้นได้ (Native vs SDD + model tiering), ความปลอดภัยด้าน Git สูงมาก
* **ข้อเสีย (Cons):** SDD กิน token/เวลาสูงมากเมื่อติด fix-loop (สูงสุด 12 subagent contexts/task), `diagnosing-superpowers` ยิง 7 ตัวเสมอ, พิธีกรรมหนักไปสำหรับงานแก้ด่วน/prototype, ประสิทธิภาพตกเมื่อไปอยู่บน harness ที่ไม่มี post-compaction hook หรือ subagent resume

| สกิลใน Superpowers | หน้าที่หลัก | จุดแข็งเฉพาะสกิล | จุดอ่อน / ข้อจำกัด |
| :--- | :--- | :--- | :--- |
| [using-superpowers](../backup/superpowers/skills/using-superpowers/SKILL.md) | Meta-router บังคับเช็กสกิลตั้งแต่เริ่ม | กระชับ (492 คำ), แยก platform tool refs ออกไปโหลดเฉพาะใช้ | พึ่ง hook (บน Antigravity/Hermes-compact อ่อนลง), `<SUBAGENT-STOP>` เคยรั่ว |
| [brainstorming](../backup/superpowers/skills/brainstorming/SKILL.md) | คุยหา "why" → ออกแบบ → builder-check | อ่านโค้ดก่อนถาม, opt-out 1 บรรทัด, Visual Companion zero-dep | ไฟล์ยาว 2,658 คำ, background server ต่างกันมากในแต่ละ OS/harness |
| [using-git-worktrees](../backup/superpowers/skills/using-git-worktrees/SKILL.md) | แยก worktree + เช็ก baseline test | มี submodule guard, เลือก native tool ก่อน, fallback กรณี sandbox บล็อก | Auto-install deps hardcode แค่ `npm`/`poetry` ขาด `pnpm`/`uv`/Gradle/.NET |
| [writing-plans](../backup/superpowers/skills/writing-plans/SKILL.md) | แตก spec เป็นแผนงานแบบ atomic | มี `Global Constraints`, `Review Focus`, `Interfaces`, หลัก unambiguous-not-complete | Self-review ในบริบทเดิม, awk parser แตกถ้าแปลคำว่า `"Task"` |
| [subagent-driven-development](../backup/superpowers/skills/subagent-driven-development/SKILL.md) | รันแผนด้วย implementer + reviewer แยกทุก task | แกร่งสุดในชุด: ledger ทน compact, `task-brief`/`review-package`, model tiering, 5-round cap | ชนเพดาน 20 KB (`19,740 B`), serial เท่านั้น, reviewer ไม่รันเทสต์เอง, แพง |
| [executing-plans](../backup/superpowers/skills/executing-plans/SKILL.md) | รันแผนใน session เดียว + final review 1 รอบ | คุ้ม token (mid model + top final reviewer), `task-done` ผูก ledger กับ exit 0 | คำเยอะสุดในชุด (2,985 คำ), บริบทเสื่อมเมื่อแผนยาว, ไม่ re-review หลัง fix pass |
| [test-driven-development](../backup/superpowers/skills/test-driven-development/SKILL.md) | บังคับ RED-GREEN-REFACTOR | Rationalization table คม, `writing-good-tests.md` (Mutation Check) ดีมาก | Prompt-only, ตึงเกินสำหรับ UI/infra/spike, delete-and-restart เปลือง token |
| [systematic-debugging](../backup/superpowers/skills/systematic-debugging/SKILL.md) | สืบหา root cause 4 เฟสก่อนแก้ | 3-Fix Architectural Circuit Breaker, `condition-based-waiting`, boundary tracing | `find-polluter.sh` ผูก `npm test` และเป็น linear scan, หนักไปสำหรับ typo |
| [verification-before-completion](../backup/superpowers/skills/verification-before-completion/SKILL.md) | ห้ามเคลมว่าเสร็จถ้าไม่รันพิสูจน์ใหม่ | สั้น (580 คำ) คุ้มค่าสูงสุด ปิดช่อง AI มโนผลเทสต์ | Prompt-only, ไม่แยกน้ำหนักความแพงของ test suite |
| [dispatching-parallel-agents](../backup/superpowers/skills/dispatching-parallel-agents/SKILL.md) | ส่งหลาย subagents แก้ปัญหาอิสระพร้อมกัน | สอน mechanic same-turn parallel ชัดและสั้น (865 คำ) | เน้นแต่แก้ test ล้ม, ไม่มี worktree isolation กันเขียนทับไฟล์ |
| [requesting-code-review](../backup/superpowers/skills/requesting-code-review/SKILL.md) | ส่ง diff ให้ fresh reviewer ตรวจ | สั้น (425 คำ), `"spec is a vision document"`, บังคับ `"Declined to judge"` | ยังมี `HEAD~1` และ `{BRACES}` ขัดกับ `[BRACKETS]` ใน template |
| [receiving-code-review](../backup/superpowers/skills/receiving-code-review/SKILL.md) | รับฟีดแบ็กอย่างมีวิจารณญาณ | กันประจบประแจง, YAGNI grep check, เคลียร์ทุกข้อก่อนลงมือ | แบน `"Thanks"` ทุกกรณีดูแข็งเกินใน PR มนุษย์, คำสั่งตอบกลับมีแค่ `gh api` |
| [finishing-a-development-branch](../backup/superpowers/skills/finishing-a-development-branch/SKILL.md) | ตรวจผลลัพธ์ + merge/PR + เก็บกวาด worktree | ความปลอดภัย Git ยอดเยี่ยม (provenance check, ไม่มี discard อัตโนมัติ, กู้ไฟล์ค้าง) | ไม่มี base-sync rebase/conflict flow และไม่มี pre-PR secret/hygiene scan |
| [writing-skills](../backup/superpowers/skills/writing-skills/SKILL.md) | Meta-skill สอนเขียนสกิลแบบ TDD | หลัก SDO + Match the Form to the Failure มีหลักฐานเชิงประจักษ์รองรับ | ขัดกับตัวเองเรื่องงบ `<500` คำ (ตัวมันเอง 2,409 คำ), ขั้นตอนเทสต์แพงแม้แก้นิดเดียว |
| [diagnosing-superpowers](../backup/superpowers/skills/diagnosing-superpowers/SKILL.md) | ชันสูตร transcript + แพ็ก bug report | Context-safety (cap 500 chars), 2-pass scrub+audit กัน secret รั่ว, `path:line` gate | บังคับยิง 7 analysts เสมอ (fixed cost สูง), ห้ามให้คำแนะนำแก้เฉพาะหน้า |

---

### 3.3 pstack (`backup/pstack` — 62 สกิล)

* **จุดแข็ง (Strengths):**
  1. **มาตรฐานการพิสูจน์เชิงประจักษ์และ Formal Methods สูงสุด** — รันพิสูจน์ของจริง (`prove-it-works`, `blast-radius`), รีวิวต้องรันให้พังจริง (`interrogate`), mutation-tested formal verification, และมี compiler `statechart` ระดับโปรดักชันพร้อม 356 corpus tests
  2. **เครื่องมือ Deterministic คุณภาพสูงในจุดยุทธศาสตร์** (`statechart`, `watch-pr` TS CLI, `worktree-audit.sh`, `show-me-your-work/scripts/log.sh` ที่กัน TSV formula injection)
  3. **การกำกับ Multi-Model & Author-Verifier Governance เหนือชั้น** — ใช้ cross-vendor judge กันอคติโมเดลค่ายเดียวกัน (`arena`, `show-me-your-work`), แยกผู้เขียนกับผู้ตรวจเด็ดขาด, บังคับ `worker.md` และ blinded skill evals
  4. **คุณภาพการสื่อสารและ Async Human UX ดีมาก** (`unslop`, `technical-writing`, `ketchup`, `teach`, PR briefing ≤40 บรรทัด)
  5. **วงจรพัฒนาตัวเองเชิงโครงสร้าง** (`correct` + `reflect` + `automate-me` + `encode-lessons-in-structure`)
* **จุดอ่อน (Weaknesses):**
  1. **ผูกติดกับ Cursor และปลั๊กอินภายนอกลึกมาก** — พึ่ง Custom Mode, `/loop`, Cloud Agents (`environment: "cloud"`), `cursor-team-kit` (`deslop`, `control-ui`/`cli`), Bugbot, `/automate`, Cursor Webhook Routines และ model slugs เฉพาะของ Cursor (`claude-opus-5-5-xhigh-fast`, `claude-fable-5-2-high`, `gemini-4-neon-xhigh`)
  2. **Skill Sprawl และขนาดไม่สมดุล** — มี 59 สกิลที่ปนตั้งแต่ไฟล์ 6 บรรทัด (`bro`, `in-your-own-words`) + 24 โฟลเดอร์ `principle-*` ที่ทับซ้อนกันบ้าง ไปจนถึงคอมไพเลอร์ 411 ไฟล์ (`statechart`) และของเฉพาะตัว (`make-bot-ui`, `ketchup-video`)
  3. **จงใจตัด Formal Spec/PRD ออก** — เหมาะกับ Senior Engineer ทำงานไวบนโค้ด แต่อันตรายสำหรับโปรเจกต์หลายทีม/หลาย stakeholder หรือ multi-repo ที่ต้องล็อก contract ล่วงหน้า
  4. กฎความปลอดภัยสำคัญหลายข้อยังพึ่ง prompt compliance (เช่น ข้อห้ามเขียน Slack ของ subagent ใน `benny` หรือกฎ read-before-cite ของ `principle-*`)
* **ข้อดี (Pros):** ใช้งานง่ายผ่านประตูเดียว `/poteto-mode`, น่าเชื่อถือสูงสำหรับงานข้ามคืน/อัตโนมัติ (มี decision log + cross-model audit + `ketchup`), แทบไม่กิน ambient context (`disable-model-invocation: true` 58/59 สกิล), เลือกหยิบสกิลเดี่ยวไปใช้ได้ 19 ตัว
* **ข้อเสีย (Cons):** เผา token และความหน่วงสูงมาก (default `xhigh` + 3-model panels + verification swarms), ลดทอนประสิทธิภาพบน single-vendor harness (เช่น Claude Code ขาด Gemini judge), เสื่อมสถานะถ้ารันด้วย Enter ธรรมดาแทน Custom Mode, 408 ไฟล์ใน `statechart` ทำให้ชุดติดตั้งบวม, สคริปต์เป็น POSIX bash ล้วน (ไม่เป็นมิตรกับ Windows native)

| หมวดหมู่สกิลใน pstack | รายชื่อสกิลทั้งหมด (ครบ 62 สกิล) | จุดแข็งหลักของหมวด | จุดอ่อน / ข้อจำกัดหลัก |
| :--- | :--- | :--- | :--- |
| **A. Orchestration & Parallel (5)** | [poteto-mode](../backup/pstack/skills/poteto-mode/SKILL.md), [poteto-help](../backup/pstack/skills/poteto-help/SKILL.md), [figure-it-out](../backup/pstack/skills/figure-it-out/SKILL.md), [arena](../backup/pstack/skills/arena/SKILL.md), [swarm](../backup/pstack/skills/swarm/SKILL.md) | Router 22 playbooks + `worker.md` + `watch-pr`/`worktree-audit` + cross-vendor bakeoff + SHA receipt | แพงมาก, พึ่ง Cursor cloud agents/`/loop`/`cursor-team-kit`, เสียความหลากหลายบน single-vendor host |
| **B. Verification & Risk (8)** | [create-verification-skill](../backup/pstack/skills/create-verification-skill/SKILL.md), [maintain-verification-skill](../backup/pstack/skills/maintain-verification-skill/SKILL.md), [create-formal-verification-skill](../backup/pstack/skills/create-formal-verification-skill/SKILL.md), [maintain-formal-verification-skill](../backup/pstack/skills/maintain-formal-verification-skill/SKILL.md), [statechart](../backup/pstack/skills/statechart/SKILL.md), [interrogate](../backup/pstack/skills/interrogate/SKILL.md), [blast-radius](../backup/pstack/skills/blast-radius/SKILL.md), [benchmark-checklist](../backup/pstack/skills/benchmark-checklist/SKILL.md) | หลักฐานรันจริงล้วน ๆ, mutation-tested formal proof, 5-rung blast-radius ladder, 7-point perf vetting, TS TLA+ compiler | `statechart` บวม 411 ไฟล์และต้องลง Java/TLC ผ่าน `mise`, `interrogate` แพงและมองข้ามปัญหาโครงสร้างที่รันให้พังไม่ได้ |
| **C. Design, Prompting & Research (7)** | [architect](../backup/pstack/skills/architect/SKILL.md), [how](../backup/pstack/skills/how/SKILL.md), [why](../backup/pstack/skills/why/SKILL.md), [teach](../backup/pstack/skills/teach/SKILL.md), [in-your-own-words](../backup/pstack/skills/in-your-own-words/SKILL.md), [sharpen](../backup/pstack/skills/sharpen/SKILL.md), [reframe](../backup/pstack/skills/reframe/SKILL.md) | `why` ห้ามมโนจากโค้ด (บังคับสืบ git/PR), `reframe`/`sharpen` ยกระดับโจทย์ก่อนเผา token, `teach` กัน wall-of-text | `in-your-own-words`/`why`/`architect` บางมาก (6–11 บรรทัด), `reframe` ต้องเปิดเว็บเช็กลิงก์จริง |
| **D. Coding, Craft & TDD (3)** | [tdd](../backup/pstack/skills/tdd/SKILL.md), [typescript-best-practices](../backup/pstack/skills/typescript-best-practices/SKILL.md), [no-comments](../backup/pstack/skills/no-comments/SKILL.md) | Pragmatic TDD (ไม่บังคับ bad test), `comment-sicko` ใช้คอมเมนต์ล่า workaround, กฎ TS คมมาก | ครอบคลุมแค่ TypeScript, `tdd` เน้น bug fix มากกว่า feature ใหม่, `no-comments` เสี่ยงลบ domain nuance |
| **E. Communication, Memory & Audit (7)** | [unslop](../backup/pstack/skills/unslop/SKILL.md), [technical-writing](../backup/pstack/skills/technical-writing/SKILL.md), [bro](../backup/pstack/skills/bro/SKILL.md), [recall](../backup/pstack/skills/recall/SKILL.md), [ketchup](../backup/pstack/skills/ketchup/SKILL.md), [ketchup-video](../backup/pstack/skills/ketchup-video/SKILL.md), [show-me-your-work](../backup/pstack/skills/show-me-your-work/SKILL.md) | แก้ปัญหา AI slop + async catch-up ได้ตรงจุด, `log.sh` ปลอดภัยจาก formula injection + cross-model audit, `recall` แยก workspace | `unslop` ตึงบางข้อ, `ketchup-video` เปราะบางเรื่อง encoder/player, `recall` พึ่ง format transcript ภายในของแต่ละ harness |
| **F. Principles Library (24)** | Core (10): `laziness-protocol`, `foundational-thinking`, `redesign-from-first-principles`, `attack-the-premise`, `subtract-before-you-add`, `minimize-reader-load`, `outcome-oriented-execution`, `experience-first`, `exhaust-the-design-space`, `build-the-lever` · Arch (6): `model-the-domain`, `boundary-discipline`, `type-system-discipline`, `make-operations-idempotent`, `migrate-callers-then-delete-legacy-apis`, `separate-before-serializing-shared-state` · Verify (5): `prove-it-works`, `fix-root-causes`, `sequence-verifiable-units`, `test-behavior-not-implementation`, `explain-the-number` · Delegation (2): `guard-the-context-window`, `never-block-on-the-human` · Meta (1): `encode-lessons-in-structure` | โหลดทีละ 9–21 บรรทัดตาม trigger, มีกฎ read-before-cite กันมั่ว, ใช้สั่งพวงมาลัยกลางเทิร์นได้ | สร้าง skill sprawl (24 โฟลเดอร์) และมีเนื้อหาทับซ้อนกันหลายคู่ (เช่น laziness/subtract/minimize-reader-load) |
| **G. Setup, Learning & Custom Ops (5)** | [setup-pstack](../backup/pstack/skills/setup-pstack/SKILL.md), [automate-me](../backup/pstack/skills/automate-me/SKILL.md), [reflect](../backup/pstack/skills/reflect/SKILL.md), [correct](../backup/pstack/skills/correct/SKILL.md), [make-bot-ui](../backup/pstack/skills/make-bot-ui/SKILL.md) | `correct` แปลงบั๊กซ้ำเป็น lint/type/CI (พิสูจน์ fail บนเคสเก่า), `reflect` ระวัง prompt injection ใน transcript | `setup-pstack` ผูก Cursor model slugs, `make-bot-ui` ใช้ได้เฉพาะ Cursor Routines + Tailscale |
| **H. Benny Automations (3)** | [setup-benny](../backup/pstack/automations/benny/skills/setup-benny/SKILL.md), [triage-issue-reports](../backup/pstack/automations/benny/skills/triage-issue-reports/SKILL.md), [reproduce-and-fix-issues](../backup/pstack/automations/benny/skills/reproduce-and-fix-issues/SKILL.md) | ออกแบบ fail-closed ระดับ production (rollback ticket, immutable thread coords, 2x UI repro + media reviewer, draft PR only) | ผูก Cursor Automations + Slack 100%, สเปกยาว 240–310 บรรทัด, กฎความปลอดภัยหลายส่วนพึ่ง LLM ปฏิบัติตาม |

---

## 4. Benchmark Framework สำหรับการทำงานต่อ

### 4.1 ตารางคะแนน Benchmark 8 มิติ (เต็ม 5.0)

| มิติ Benchmark | EGM | Superpowers | pstack | เกณฑ์ระดับ Gold Standard ที่ควรตั้งเป้า |
| :--- | :---: | :---: | :---: | :--- |
| **1. Ambient Context & Prompt Budget** | 4.0 | 2.5 | 4.0 | โหลด `SKILL.md` หลัก `<1,000` คำ, `disable-model-invocation` หรือ lazy refs, ไม่เข้าใกล้เพดาน 20 KB |
| **2. Active Token / Compute Efficiency** | 2.0 | 3.0 | 2.0 | แยกโหมดเบา/หนักได้ (inline vs subagent), offload AST/diff/log ออกนอก LLM context |
| **3. Determinism & Script Offloading** | 1.5 | 3.5 | 3.5 | งานซ้ำ/เปราะบาง (lint, diff-pack, ledger, worktree, PR/CI poll, log) ต้องเป็น script ที่ทดสอบได้ |
| **4. Behavioral Guardrails & Epistemic Rigor** | 4.5 | 5.0 | 4.5 | ผสม Epistemic Separation (Goldfish) + Match-Form-to-Failure + Read-Before-Cite + Anti-Sycophancy |
| **5. Verification & Proof Rigor** | 2.0 | 3.5 | 5.0 | Unit TDD + Runtime E2E บน artifact จริง + Blast-Radius Proof + (Optional) Formal/Mutation Check |
| **6. Cross-Harness & Windows Portability** | 4.0 | 4.5 | 2.0 | ทำงานได้ครบทั้ง AGY / Claude / Codex / Cursor และมี native Windows (`.ps1`) + Unix (`.sh`) |
| **7. Human-in-the-Loop Ergonomics** | 3.0 | 4.5 | 4.0 | ถามเฉพาะจุดตัดสินใจใหญ่ (Author Decides Architecture), รันต่อเนื่องด้วย "Rulings, not stalls", สรุปจบสั้นแบบ `ketchup` |
| **8. Testing, Eval & Maintainability** | 3.5 | 5.0 | 3.5 | Static CI lints (size/links/layout) + 0-token script regression + Live behavioral & pressure evals |
| **คะแนนเฉลี่ยรวม (เต็ม 40)** | **24.5** | **31.5** | **28.5** | **เป้าหมาย Benchmark สำหรับงานต่อไป: ≥ 35.0 / 40** |

### 4.2 Best-of-Breed Patterns ที่ควร "รับมาเป็นมาตรฐาน (Adopt)" vs "หลีกเลี่ยง (Avoid)"

#### ควรรับมาใช้ (Adopt as Benchmark Standard)
1. **จาก EGM:**
   * **Zero-Context Goldfish Audit + Paraphrase-First Check** (ให้ Goldfish สรุปความเข้าใจจาก spec โดยไม่เห็นแชตเดิม เพื่อจับความกำกวมที่ผู้เขียนมองไม่เห็น)
   * **4-Way Review Triage (`PROPOSE FIX` / `CONTEST` ที่มีหลักฐานตรวจได้ / `ESCALATE` / `DECLINE`)** + **Predecessor Context Reconciliation** (เช็กว่า spec ไม่ขัดกับ brief ตั้งต้น)
   * **Single-Source Packaging & Static Integrity Tests** (เช็กลิงก์, frontmatter, ขนาดไฟล์, reproducibility)
2. **จาก Superpowers:**
   * **Compaction-Safe Disk Ledger + Scripted File Handoffs** (`progress.md`, `task-brief`, `review-package`, `task-done` ที่ล็อก ledger เฉพาะเมื่อ test exit 0)
   * **"Unambiguous, not complete" Plan Contract** (`Global Constraints`, `Review Focus`, `Interfaces: Consumes/Produces`)
   * **"Rulings, not stalls" + Exhaustive `"Rulings I made"` Report** และ **3-Fix Architectural Circuit Breaker**
   * **Git/Worktree Safety Invariants** (provenance check, ห้าม `--force` เมื่อมีไฟล์ค้าง, ไม่มีปุ่ม discard อัตโนมัติ)
   * **Skill Authoring Discipline:** **SDO** (`Use when...` ไม่สรุป workflow ใน description) + **Match the Form to the Failure** (ใช้ข้อห้ามกับ discipline failure แต่ใช้โครงสร้างเชิงบวกกับ output-shaping failure) + **20 KB Size Gate**
3. **จาก pstack:**
   * **Run-Proven Evidence & Blast-Radius Ladder** (finding/ความเสี่ยงต้องรันพิสูจน์บนของจริง ไม่เขียนวิเคราะห์ลอย ๆ)
   * **Project-Local Verification Skill Lifecycle** (`create/maintain-verification-skill` + กฎ "ต้องรันผ่านจริงก่อนส่งมอบ")
   * **Pragmatic TDD + `encode-lessons-in-structure` (`correct`)** (เปลี่ยนความผิดซ้ำ ≥2 ครั้งให้เป็น lint/type/script ถาวรแทนการเพิ่มพรอมต์)
   * **Anti-Slop Briefing Standard** (`unslop` + PR body ≤40 บรรทัด + `ketchup` catch-up ที่ไม่ตัด action items)
   * **Decision Trail (`show-me-your-work` TSV + formula-injection sanitization)** สำหรับงานอัตโนมัติระยะยาว

#### ควรหลีกเลี่ยง (Avoid Anti-Patterns)
* ❌ **Pure-Prompt Runtime Enforcement (จุดอ่อน EGM):** ปล่อยให้ LLM นับเลขบรรทัด, จำ state ข้ามรอบ, หรือห้ามแก้โค้ดด้วยข้อความล้วน
* ❌ **Skill Bloat ใกล้เพดาน Compaction (จุดอ่อน Superpowers `19.7 KB` & EGM `egm-lite 24.4 KB`):** ยัดทุก edge case ลง `SKILL.md` หลักแทนการแตกเป็น lazy `references/` หรือ script
* ❌ **Unconditional Subagent Fan-Out (จุดอ่อน EGM 7–18 ตัว, Superpowers Diagnose 7 ตัว, pstack Arena/Interrogate):** ยิงฝูง subagent เต็มพิกัดแม้ในงานเล็ก
* ❌ **Harness & OS Lock-In (จุดอ่อน pstack Cursor-only & POSIX-only scripts):** ผูกสกิลกับ proprietary model slugs, IDE-only primitives, หรือ bash-only scripts บนเครื่อง Windows
* ❌ **Skill Catalog Sprawl (จุดอ่อน pstack 24 micro-principle folders + 6-line wrappers):** แตกสกิลยิบย่อยเกินจำเป็นจนผู้ใช้หาไม่เจอและต้องสร้าง meta-help skill มาคอยอธิบาย

---

### 4.3 Gap Analysis เทียบกับ `t-stack` ปัจจุบัน (แนวทางต่อยอดในงานถัดไป)

จากการเทียบกับ [README.md](../README.md) และโครงสร้างใน `skills/tstack*` ปัจจุบัน พบว่า:

> [!TIP]
> **จุดที่ `t-stack` นำหน้า Benchmark ของทั้ง 3 ค่ายอยู่แล้ว:**
> 1. **Micro-Footprint + Progressive Disclosure:** `SKILL.md` ทุกตัวเล็กมาก (1–9.6 KB) แยก `references/phase*.md` โหลดตามเฟส
> 2. **Native Dual-OS Determinism:** มีสคริปต์ runtime ทั้ง `.ps1` และ `.sh` ครบทุกเฟส (`t-doctor`, `t-graph`, `t-init`, `t-spec-lint`, `t-test`, `t-diff-pack`, `t-ship`)
> 3. **Zero-Token Tool Offloading:** ใช้ Graphify AST + Headroom compression + Worktrunk (`wt`) ลด active token ได้เหนือกว่าทั้ง 3 ค่าย
> 4. **Multi-Repo Distributed Handoff & Staged Upstream Resync (`--handoff`, `--refine`, `--staged`, `--resync-from`, `Upstream-SHA`):** เป็นความสามารถระดับองค์กรที่ทั้ง EGM, Superpowers และ pstack ยังไม่มีเลย

> [!IMPORTANT]
> **5 ช่องว่างสำคัญจาก Benchmark ที่คุ้มค่าที่สุดหากนำมาเติมให้ `t-stack` ในระยะถัดไป (เรียงตาม ROI):**
> 1. **Compaction-Safe Disk Ledger & Test-Gated Progress (จาก Superpowers `executing-plans`/`task-done`):** บันทึก state การรัน Phase 3 (`progress.md`) และอัปเดต checkbox/ledger ผ่าน `t-test` เฉพาะเมื่อ exit 0 เพื่อกันอาการลืม task หรือรันซ้ำหลัง context compact พร้อมสรุป `"Rulings I made"`
> 2. **Run-Proven Blast-Radius & Lightweight Verification Skill Hook ใน Phase 4 (จาก pstack `blast-radius` & `create-verification-skill`):** ให้ Phase 4 ตรวจหา/เรียกใช้ project-local verification recipe (ถ้ามี) และบังคับพิสูจน์ 1 จุดเสี่ยงหลักนอก diff ด้วยการรันจริง แทนการพึ่งแค่ unit test
> 3. **Paraphrase-First Goldfish Check + `ESCALATE` Triage ใน Phase 1 (จาก EGM Stage 6 & `egm-resolve`):** เพิ่มกติกาให้ Goldfish ใน Phase 1 สรุปความเข้าใจสเปกเป็นคำพูดตัวเอง 3–5 บรรทัดก่อนชี้จุดโหว่ และแยกประเด็นที่ต้องถามความรู้องค์กร (`ESCALATE`) ออกจากบั๊กในสเปก
> 4. **Pre-PR Git/Worktree Provenance Safety & Anti-Slop Briefing ใน Phase 4 (จาก Superpowers `finishing-a-development-branch` + pstack `unslop`/PR briefing):** ตรวจ uncommitted/untracked safety ก่อนลบ worktree และคุม PR summary ให้อยู่ในรูปแบบ briefing กระชับ ≤40 บรรทัด
> 5. **Skill & Rule Maintenance Loop (`t-correct` / Pressure Evals จาก pstack `correct` & Superpowers `writing-skills`):** เพิ่ม static gate เช็ก `SKILL.md` size + broken links (เหมือน EGM/Superpowers CI) และใช้หลัก **Match the Form to the Failure** เวลาปรับปรุง `references/phase*.md` พร้อมเพิ่ม pressure-test scenarios ใน `evals/`
