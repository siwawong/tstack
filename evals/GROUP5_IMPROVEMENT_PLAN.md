# แผนการปรับปรุง `t-stack` — กลุ่มที่ 5: Testing Depth, Revert Verification, API Regression & E2E/QA Automation

> [!NOTE]
> แผนฉบับนี้จัดทำจากการเปรียบเทียบความสามารถด้าน Testing & QA ของ `t-stack` (สถานะหลังผ่าน [`GROUP4_IMPROVEMENT_PLAN.md`](./GROUP4_IMPROVEMENT_PLAN.md) — `9/9 PASS` deterministic evals, 24 behavioral scenarios) กับชุด Testing/QA Skills 6 ตัว (`test-driven-development`, `unit-tests-skills`, `ai-regression-testing`, `verification-before-completion`, `e2e-skills`, `test-automation-skills-agents`)
>
> **หลักการคุมความเสี่ยงที่รวมอยู่ในแผนนี้แล้ว:**
> 1. **Zero Duplication & Zero Ambient Cost:** ไม่นำเข้า `test-driven-development` ซ้ำ (Phase 3 + `t-test -ExpectFail` ครอบคลุมและเข้มงวดกว่าอยู่แล้ว) และไม่สร้าง top-level skill แยกเพิ่ม แต่รวม workflow QA เฉพาะทางไว้ใต้ subcommand เดียว **`/tstack qa [retrofit | api-regression | e2e-review | plan <target>]`** พร้อม lazy reference **`skills/tstack/references/qa-e2e.md`** (`<= 10 KB`, โหลดเฉพาะเมื่อถูกเรียก)
> 2. **Strict Byte-Budget Guard (`< 16 KB` soft / `< 20 KB` hard):** ปัจจุบัน `phase4-ship.md` อยู่ที่ **`15,480 B` (92 บรรทัด)** เหลือพื้นที่ก่อนชน soft warning (`16,384 B`) เพียง ~900 B จึงห้ามยัดรายละเอียดลง `phase4-ship.md` (เพิ่มเฉพาะจุดเชื่อม `<= 300 B` รวมไม่เกิน `15.8 KB`) และใช้ headroom ของ **`test-and-debug.md`** (`5,797 B` / `38/90` บรรทัด) กับไฟล์ใหม่ **`qa-e2e.md`** แทน
> 3. **Non-Destructive Revert Verification (Zero Data-Loss Design):** การทำ Revert Verification ใน `scripts/t-test` (`-RevertVerify` / `--revert-verify`) **ห้าม** `git stash` หรือ `git checkout` ทับ working tree หลักของผู้ใช้เด็ดขาด แต่ต้องรันผ่าน **disposable detached temp worktree** แล้วลบออกใน `finally` block เสมอ เพื่อรับประกันว่า working tree หลักไม่เสียหาย 100%
> 4. **Deterministic Parity & Per-Wave Gate:** ทุกสคริปต์รองรับ Windows (`.ps1`) และ Unix (`.sh`) เท่ากัน 100% พร้อมรัน `t-skill-check` + `python evals/run_evals.py --mode deterministic` หลังจบ **ทุก Wave**

---

## 1. Gap Analysis & มติการคัดกรอง (Selective Integration Matrix)

### 1.1 สรุปผลการเทียบ `t-stack` กับ 6 Testing/QA Skills

| Skill ต้นแบบ | กลุ่มงานหลัก | สถานะปัจจุบันใน `t-stack` | การตัดสินใจใน Group 5 | ปลายทางใน `t-stack` |
| :--- | :--- | :---: | :--- | :--- |
| **`test-driven-development`** | Unit Testing & TDD | **ครอบคลุมครบ (100%)** | **ไม่นำเข้าซ้ำ (Avoid Duplication)** — `phase3-tdd.md` + `t-test -ExpectFail` เข้มงวดกว่าอยู่แล้ว | คงเดิม (`phase3-tdd.md`, `t-test.*`) |
| **`verification-before-completion`** | Regression & Verification | **เกือบครบ (~85%)** | **เติมเฉพาะ Gap:** เพิ่ม **Safe Revert Verification** (`-RevertVerify` / `--revert-verify`) เพื่อพิสูจน์ว่าเทสต์จับการ revert โค้ดได้จริงก่อน commit/PR | `scripts/t-test.*`, `references/test-and-debug.md`, `references/phase3-tdd.md`, `references/phase4-ship.md` |
| **`unit-tests-skills`** | Unit Testing & TDD | **ครอบคลุมสูง (~80%)** | **เติมเฉพาะ Gap:** เพิ่มโหมด **Unit Test Retrofit** (`/tstack qa retrofit`) สำหรับวิเคราะห์ Edge-Case Matrix + เติม Unit Test ให้ Legacy Code โดยไม่แก้ production code โดยพลการ | `references/qa-e2e.md`, `references/test-and-debug.md` |
| **`ai-regression-testing`** | Regression & Verification | **บางส่วน (~45%)** | **นำเข้าแบบกระชับ:** เพิ่มโหมด **Fast API Regression & AI Failure-Pattern Catalog** (`/tstack qa api-regression`) สำหรับดักจับบั๊กซ้ำซากที่ AI มักทำพังบน Backend/API | `references/qa-e2e.md`, `references/test-and-debug.md` |
| **`e2e-skills`** | QA Automation & E2E | **บางส่วน (~40%)** | **นำเข้าแกนหลักแบบ Lazy:** เพิ่มโหมด **Playwright/Cypress E2E Authoring & 24 Anti-Patterns Review** (`/tstack qa e2e-review`) แยกบทบาทชัดเจนจาก `/tstack verify` (Runtime Proof) | `references/qa-e2e.md`, `references/verify-harness.md` *(1-line cross-link)* |
| **`test-automation-skills-agents`** | QA Automation & E2E | **น้อย (~20%)** | **นำเข้าโครงเบาแบบ Opt-In:** เพิ่มโหมด **ISTQB Test Planning, Risk-Based Regression Selection & CI Flaky Triage** (`/tstack qa plan`) สำหรับงานวางโครง QA / เอกสารส่งมอบ | `references/qa-e2e.md` *(+ option ใช้ external skill เสริมเมื่อต้องการ enterprise QA เต็มรูปแบบ)* |

### 1.2 การแยกบทบาทไม่ให้สับสนระหว่าง `/tstack verify` (Group 4) กับ `/tstack qa` (Group 5)

| คำสั่ง | บทบาทหลัก | สิ่งที่ผลิต / ผลลัพธ์ | จังหวะการใช้งาน |
| :--- | :--- | :--- | :--- |
| **`/tstack verify`** *(Group 4)* | **Runtime Proof Harness** — ขับแอปจริง (รวมหน้าหลัง Login/SSO) เพื่อพิสูจน์ว่า AC ทำงานได้จริง | `verify-<app>/SKILL.md`, `features/*.md`, screenshots/traces, AC Evidence Matrix | Phase 4 ก่อน ship หรือหลังแก้ UI/auth flow |
| **`/tstack qa`** *(Group 5)* | **Test Engineering & QA Governance** — เติม Unit Test (Retrofit), ยิง API Regression Catalog, รีวิวโค้ด Playwright/Cypress (24 Anti-Patterns), วางแผนเทสต์ ISTQB & คัดชุด Regression | Unit/API/E2E test files, Edge-Case Matrix, Anti-Pattern Audit Report, `docs/qa/<slug>-test-plan.md` | ก่อน/ระหว่าง/หลัง Phase 3–4, ตอนแก้บั๊ก Backend/API, ตอนรีวิว E2E PR, หรือตอนจัดทำเอกสาร QA ส่งมอบ |

---

## 2. ภาพรวมผลกระทบข้าม Phase (Cross-Phase Impact Matrix)

| Phase / องค์ประกอบ | ระดับผลกระทบ | ไฟล์ที่แก้ไข / สร้างใหม่ | สถานะปัจจุบัน → เป้าหมาย | สรุปการเปลี่ยนแปลง |
| :--- | :---: | :--- | :--- | :--- |
| **Deterministic Test Runner** | 🔴 หลัก | [`skills/tstack/scripts/t-test.ps1`](../skills/tstack/scripts/t-test.ps1), [`skills/tstack/scripts/t-test.sh`](../skills/tstack/scripts/t-test.sh) | รองรับ `-ExpectFail` → เพิ่ม **`-RevertVerify`** / **`--revert-verify`** + `-RevertFiles` + `-BaseRef` | พิสูจน์ว่าเทสต์จับการ revert production code ได้จริงผ่าน disposable detached worktree โดยไม่แตะ working tree หลัก |
| **Test & Debug Reference** | 🟠 สำคัญ | [`skills/tstack/references/test-and-debug.md`](../skills/tstack/references/test-and-debug.md) | `5,797 B` (`38/90` บรรทัด) → **`≤ 10.5 KB` (`≤ 82/90` บรรทัด)** | เพิ่มกฎ **Revert Verification Protocol**, **Edge-Case Analysis Matrix (BVA/EP)** ก่อนเขียนเทสต์, และ **AI Failure-Pattern Quick Guard** |
| **Lazy QA & E2E Reference** *(ใหม่)* | 🔴 หลัก | *(ใหม่)* `skills/tstack/references/qa-e2e.md` | `0 B` → **`≤ 10 KB` (`≤ 115` บรรทัด)** | รวม 4 โหมด: `retrofit` (Legacy Unit Tests), `api-regression` (Sandbox & AI Bug Catalog), `e2e-review` (Playwright/Cypress 24 Anti-Patterns), `plan` (ISTQB Plan + Risk-Based Regression + Flaky Triage) |
| **Orchestrator & Help** | 🟡 ปานกลาง | [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md), [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md) | `SKILL.md`: `67` → **`68/80` บรรทัด**<br>`help-guide.md`: `41` → **`≤ 46/80` บรรทัด** | เพิ่ม routing `/tstack qa [retrofit\|api-regression\|e2e-review\|plan <target>]`, เพิ่มเมนูและ troubleshooting แถว Revert Violation / Flaky E2E |
| **Phase 3 & Phase 4 Links** | 🟡 เล็กน้อย *(Strict Budget)* | [`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md), [`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md), [`skills/tstack/references/verify-harness.md`](../skills/tstack/references/verify-harness.md) | `phase3-tdd.md`: `13,500 B` → **`≤ 14.3 KB`**<br>`phase4-ship.md`: **`15,480 B`** → **`< 15.8 KB`**<br>`verify-harness.md`: `8,715 B` → **`≤ 9.0 KB`** | เพิ่มจุดเชื่อมสั้นๆ: opt-in `-RevertVerify` สำหรับ bugfix/retrofit, API regression checklist ใน Phase 4 Step 1, และ cross-link จาก `verify-harness.md` ไป `/tstack qa e2e-review` |
| **Spec/QA Lint (Optional Mode)** | 🟡 ปานกลาง | [`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1), [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) | รองรับ `Spec \| PR \| Verify` → เพิ่ม **`QA`** *(opt-in)* | ตรวจโครงสร้างเอกสาร `docs/qa/*-test-plan.md` (Required ISTQB H2s, zero placeholders, traceable AC IDs) |
| **Gates, Evals & Docs** | 🟠 สำคัญ | [`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1), [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh), [`evals/run_evals.py`](./run_evals.py), [`evals/test_scenarios.yaml`](./test_scenarios.yaml), [`README.md`](../README.md) | `9/9` deterministic checks → **`9/9` ขยาย coverage**<br>`24` → **`28` behavioral scenarios** | เพิ่ม invariants สำหรับ `qa-e2e.md` และ `test-and-debug.md`, ทดสอบ `t-test -RevertVerify` + `t-spec-lint -Mode QA`, เพิ่ม `QA-01..04`, อัปเดต `README.md` |

---

## 3. รายละเอียดการออกแบบองค์ประกอบหลัก

### 3.1 Safe Revert Verification ใน `scripts/t-test.ps1` และ `scripts/t-test.sh`

**วัตถุประสงค์:** ปิดจุดบอดของ `verification-before-completion` (ยืนยันว่าเทสต์ไม่ได้ผ่านแบบ tautological / mock-only แต่จะ **FAIL จริง** หากย้อนโค้ดที่แก้กลับไปเป็น `<base>`)

**CLI Contract (Windows & Unix Parity):**
- Windows: `scripts/t-test.ps1 -RepoPath <worktree> -Command "<test cmd>" -RevertVerify [-BaseRef <ref>] [-RevertFiles "src/a.ts,src/b.ts"]`
- Unix: `scripts/t-test.sh --repo <worktree> --cmd "<test cmd>" --revert-verify [--base <ref>] [--revert-files "src/a.ts,src/b.ts"]`

**Execution Flow (Fail-Closed & Non-Destructive):**
1. **Guard Checks:**
   - ห้ามใช้ `-RevertVerify` คู่กับ `-ExpectFail` (exit 2 — mutually exclusive)
   - ต้องอยู่ใน Git repo ที่มี commit บน `<base>` (default auto-detect `origin/main` / `main` / `master` หรือ `HEAD~1` เมื่อระบุ `-BaseRef`)
   - ระบุรายการ `-RevertFiles` (ถ้าไม่ส่งมา ให้คำนวณอัตโนมัติจาก `git diff --name-only <base>..HEAD` โดยกรองเฉพาะ production code files — ตัดไฟล์ใน `tests/`, `__tests__/`, `*.test.*`, `*.spec.*`, `docs/`, `*.md` ออก; หากไม่มี production file ที่เปลี่ยนให้ exit 2 พร้อมข้อความชัดเจน)
2. **Step A — Verify Current GREEN:** รัน `<test cmd>` บน `<worktree>` ปัจจุบันก่อน ต้องได้ `exit 0` (ถ้า fail อยู่แล้วให้หยุดทันทีด้วย `FAIL [REVERT PRECONDITION] Current tests are not green`)
3. **Step B — Isolated Temp Worktree Revert:**
   - สร้าง temporary detached worktree ที่ `<temp-dir>/tstack-revert-<pid>-<rand>` ด้วย `git worktree add --detach`
   - หาก `<worktree>` มี uncommitted test changes ให้คัดลอกเฉพาะไฟล์ test ที่แก้ (ไม่แตะ production files) ไปยัง temp worktree หรือถ้าเป็น clean commit-based check ใช้ `HEAD` โดยตรง
   - ใน temp worktree เท่านั้น: รัน `git checkout <base> -- <revert-files>` (สำหรับไฟล์ที่ถูกสร้างใหม่ใน branch นี้ ให้ลบเฉพาะใน temp worktree)
   - รัน `<test cmd>` ใน temp worktree:
     - หากได้ `exit != 0` → **`PASS [REVERT VERIFIED] (exit <N>)`** (เทสต์จับการ revert ได้จริง)
     - หากได้ `exit == 0` → **`FAIL [REVERT VIOLATION] Tests still passed after reverting production files (exit 0)`** (exit 1)
4. **Step C — Guaranteed Cleanup (`finally` / `trap`):**
   - ลบ temp worktree ด้วย `git worktree remove --force <temp-dir>` + `git worktree prune` และลบ directory ชั่วคราวทิ้งเสมอ
   - ยืนยันว่า working tree หลักไม่มีการเปลี่ยนแปลง (`git status` เดิมไม่ถูกกระทบ)

---

### 3.2 โครงสร้างไฟล์ใหม่ `skills/tstack/references/qa-e2e.md` (`<= 10 KB` / `<= 115` บรรทัด)

โหลดแบบ **On-Demand Lazy** เฉพาะเมื่อผู้ใช้เรียก `/tstack qa ...` หรือ Phase 4 ต้องการเช็ก API Regression / E2E Audit:

#### Mode A: `/tstack qa retrofit [path|module]` *(จาก `unit-tests-skills`)*
1. **Graphify-First Target Mapping:** ใช้ Graphify ระบุ public surface, callers, branches, external I/O boundaries ของโมดูลเป้าหมาย (ไม่อ่านไฟล์ไม่เกี่ยวข้องทั้ง repo)
2. **Edge-Case Matrix ก่อนเขียนโค้ดเทสต์:** สร้างตารางสั้นๆ แยก 6 มิติ (Normal / Boundary Value / Empty-Null-Zero / Malformed-Type / Auth-Permission / Error-Concurrency) และระบุว่าแต่ละเคสจับ production bug อะไร (*Name the Break First*)
3. **Mock/Stub & Purity Guard:** ปฏิบัติตาม *Mock Discipline* ใน `references/test-and-debug.md` (mock เฉพาะ external I/O boundary ด้วย payload เต็มรูป, ห้ามแก้ production code ยกเว้นขออนุญาตผู้ใช้แยกเป็น bugfix)
4. **Verification:** รัน `scripts/t-test` จน GREEN + ทำ Mutation Check 5 รูปแบบ (และรัน `-RevertVerify` เมื่อมีจุดแก้โค้ดร่วมด้วย)

#### Mode B: `/tstack qa api-regression [target|slug]` *(จาก `ai-regression-testing`)*
1. **Fast Isolated Sandbox Run:** รัน API test/local server บน ephemeral port/isolated test DB (ห้ามชี้ production DB/credentials; cleanup PID ใน `finally`)
2. **AI Backend/API Failure-Pattern Catalog (10 จุดบอดที่ AI มักทำพังซ้ำซาก):**
   1. **Contract & Type Coercion Drift:** field rename, `null` vs `undefined` vs `""`, string-number coercion, timezone/ISO-8601 format
   2. **Pagination & Boundary Off-by-One:** `page=0`, `limit=0`, `limit > max`, empty list total count, cursor stability
   3. **Auth / RBAC / IDOR Bypass:** missing token (`401`), wrong role (`403`), cross-tenant ID access (`403`/`404`), expired/tampered JWT
   4. **Idempotency & Concurrency Races:** duplicate POST/retry, double-submit, stale optimistic lock (`409`)
   5. **Silent Error Swallowing & Wrong Status Codes:** คืน `200 OK` พร้อม error body หรือหลุด stack trace/SQL error (`500`) แทน `400`/`422`
   6. **Partial Update & Default Overwrite:** `PATCH` เผลอล้าง field ที่ไม่ได้ส่งมาให้เป็น `null`/default
   7. **Validation & Encoding Edge Cases:** unicode/Thai text, oversized payload, SQL/NoSQL injection characters, trailing whitespace
   8. **N+1 / Unbounded Query Regression:** ตรวจ query count/latency เมื่อเพิ่มรายการ (`N=1` vs `N=20`)
   9. **Side-Effect & Rollback Integrity:** เมื่อ step กลางพัง transaction rollback ครบ ไม่มี orphan record หรือ webhook ซ้ำ
   10. **Backward Compatibility:** consumer เก่าที่ยังส่ง/รับ schema เดิมไม่พัง
3. **Output:** ตาราง `Pattern | Endpoint / Case | Observed Status/Payload | Verdict (PASS | FAIL | N/A)` + หากเจอ fail ให้ปิดด้วย TDD + `-RevertVerify`

#### Mode C: `/tstack qa e2e-review [path|playwright|cypress]` *(จาก `e2e-skills`)*
แยกบทบาทชัดเจนจาก `/tstack verify` (Runtime Proof) — โหมดนี้ใช้ **เขียน/รีแฟกเตอร์/รีวิวโค้ด Playwright หรือ Cypress Test Suite** พร้อม **24 E2E Anti-Patterns Audit Checklist** (จัดเป็น 4 หมวด x 6 ข้อเพื่อกระชับและจำง่าย):
1. **Selectors & Locators (1–6):**
   - (1) Fragile CSS/XPath chains (`div > span:nth-child(3)`), (2) Generated/hashed utility classes, (3) Coupling to styling/layout instead of ARIA role/name or `data-testid`, (4) Broad ambiguous selectors without `.first()`/scoping intent, (5) Hardcoded positional clicks/coordinates, (6) Text selectors coupled to volatile i18n copy without semantic handle
2. **Waiting & Flakiness (7–12):**
   - (7) Arbitrary `waitForTimeout` / `cy.wait(3000)` / `sleep`, (8) Manual `isVisible()`/`textContent()` polling instead of web-first auto-retrying assertions (`expect(locator).toBeVisible()`), (9) Missing network/response synchronization before asserting UI state, (10) Race conditions on animation/debounce/hydration, (11) Retrying masking real bugs without root-cause trace, (12) Shared mutable clock/date without deterministic control
3. **Test Isolation, Data & Auth (13–18):**
   - (13) Test-order dependency (Test B relies on Test A state), (14) Shared global DB/user fixtures breaking parallel workers, (15) Logging in via full UI in every test instead of reusable `storageState`/API setup (except the auth test itself), (16) Hardcoded credentials/tokens in spec files, (17) Leaked test records / missing teardown cleanup, (18) Testing third-party live services without boundary stub/sandbox
4. **Assertions, Coverage & Architecture (19–24):**
   - (19) Assertion-free "smoke click-through" tests, (20) Over-mocking backend responses in E2E (hiding real integration bugs), (21) Giant mega-tests covering 5+ unrelated journeys in one spec, (22) Conditional logic (`if/else` branching) inside test assertions, (23) Over-abstracted Page Objects hiding intent or duplicating app logic, (24) Ignoring console errors / uncaught page exceptions / failed `5xx` network calls

**Output ของโหมด `e2e-review`:** รายการ findings พร้อม `file:line`, หมายเลข Anti-pattern (`AP-01..AP-24`), ความรุนแรง (`[Blocker]` / `[Major]` / `[Minor]`), และแนวทางแก้จริง (ไม่แก้ไฟล์ถ้าสั่งแบบ read-only audit)

#### Mode D: `/tstack qa plan [slug|scope]` *(จาก `test-automation-skills-agents`)*
สร้างเอกสารวางโครง QA แบบกระชับและตรวจสอบได้จริงที่ **`docs/qa/<slug>-test-plan.md`** (lint ด้วย `t-spec-lint -Mode QA`):
- **Required 5 H2 Headings (ISTQB-Aligned Compact Deliverable):**
  1. `## 1. Test Scope & Risk Profile` — ฟีเจอร์ในขอบเขต, นอกขอบเขต, และ Risk Matrix (`Likelihood x Impact`)
  2. `## 2. Test Design Matrix (ISTQB Techniques)` — แผนผังเคสที่ใช้ Equivalence Partitioning (EP), Boundary Value Analysis (BVA), Decision Table, และ State Transition (ผูกกับ `AC-1..N`)
  3. `## 3. Regression Selection & Test Pyramid Tiers` — แยกชุด **Smoke (PR gate)** / **Sanity (targeted changed modules)** / **Full Regression (pre-release)** พร้อมเกณฑ์คัดเลือกตาม blast radius (อิง Graphify callers)
  4. `## 4. Flaky Test Triage & Quarantine Policy` — เกณฑ์จำแนก root cause (Timing/Async, Shared State, Env/Network, Selector Drift), กฎ 2x Repro Gate, quarantine SLA, และเงื่อนไข un-quarantine
  5. `## 5. Entry/Exit Criteria & Traceability (RTM)` — เกณฑ์เริ่ม/จบการทดสอบ + ตาราง `AC-ID | Unit | API | E2E | Runtime Verify | Owner`

---

## 4. ลำดับการดำเนินการ (4 Waves + Per-Wave Verification Gates)

```mermaid
flowchart LR
    W1["Wave 1 (P0)\nขยาย t-test (-RevertVerify)\n+ ขยาย t-spec-lint (-Mode QA)\n+ deterministic tests ใน run_evals.py"] --> G1{"Gate W1\n9/9 PASS\n0 data loss"}
    G1 --> W2["Wave 2 (P0+P1)\nสร้าง lazy references/qa-e2e.md\n+ ขยาย references/test-and-debug.md\n+ อัปเดต SKILL.md & help-guide.md"] --> G2{"Gate W2\nSKILL <= 80 lines\nqa-e2e <= 10 KB\ntest-and-debug <= 90 lines"}
    G2 --> W3["Wave 3 (P1)\nเชื่อม phase3-tdd.md\n+ เชื่อม phase4-ship.md (< 15.8 KB)\n+ cross-link verify-harness.md"] --> G3{"Gate W3\nphase4 < 16 KB\n0 warn"}
    G3 --> W4["Wave 4 (Finalize)\nt-skill-check (.ps1/.sh)\n+ test_scenarios.yaml (QA-01..04)\n+ README.md"] --> G4{"Final Gate\n0 err / 0 warn\n9/9 PASS"}
```

---

### Wave 1 (P0): Deterministic Foundation (`t-test -RevertVerify` + `t-spec-lint -Mode QA` + Evals)

1. **[`skills/tstack/scripts/t-test.ps1`](../skills/tstack/scripts/t-test.ps1) & [`skills/tstack/scripts/t-test.sh`](../skills/tstack/scripts/t-test.sh):**
   - เพิ่ม parameters: `-RevertVerify` / `--revert-verify`, `-BaseRef <ref>` / `--base <ref>`, `-RevertFiles <csv>` / `--revert-files <csv>`
   - บังคับ Mutual Exclusion Guard (`-ExpectFail` + `-RevertVerify` → exit 2)
   - Implement **Disposable Detached Worktree Revert Flow** ตาม Section 3.1 พร้อม `try/finally` (PowerShell) และ `trap cleanup EXIT` (Bash) เพื่อรับประกันว่าลบ temp worktree เสมอแม้ command error
   - แสดงผลชัดเจน: `PASS [REVERT VERIFIED] (exit <N>)` vs `FAIL [REVERT VIOLATION]`
2. **[`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1) & [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh):**
   - ขยาย `-Mode` / `--mode` จาก `Spec | PR | Verify` เป็น **`Spec | PR | Verify | QA`** (default = `Spec`, 100% backwards-compatible)
   - กฎของโหมด `QA` (สำหรับตรวจ `docs/qa/*-test-plan.md`):
     - Line/Byte Budget: `<= 220` บรรทัด และ `<= 16,384 bytes`
     - Required 5 H2 Headings (`## 1. Test Scope & Risk Profile` .. `## 5. Entry/Exit Criteria & Traceability (RTM)`)
     - ต้องมีอย่างน้อย 1 AC reference (`AC-1` ขึ้นไป) และ zero placeholders (`TBD`, `TODO`, `???`, `<your-`) + zero promotional slop
3. **[`evals/run_evals.py`](./run_evals.py) (`det_p3_test` & `det_p1_spec_lint` — ทำพร้อม Wave 1 ทันที):**
   - **`det_p3_test`:** สร้าง temp git repo ที่มี `main` + branch `feat/revert-demo` พร้อม bugfix + regression test:
     - เคส 1 (Good test): รัน `t-test.ps1` และ `t-test.sh` ด้วย `-RevertVerify` → **`PASS [REVERT VERIFIED]` (exit 0)**
     - เคส 2 (Tautological test — test ที่ไม่แตะ production logic): รัน `-RevertVerify` → **`FAIL [REVERT VIOLATION]` (exit 1)**
     - เคส 3 (Safety check): ยืนยันว่า `git status --porcelain` และเนื้อหา production file ใน working tree หลักไม่เปลี่ยน + `git worktree list` ไม่มี temp worktree ค้าง
     - เคส 4 (Guard check): `-ExpectFail` คู่กับ `-RevertVerify` → exit 2
   - **`det_p1_spec_lint`:** เพิ่ม fixture `-Mode QA` / `--mode qa` (valid ISTQB plan → `PASS`; missing H2 หรือมี `TBD` → `FAIL`) ทั้ง `.ps1`/`.sh`
- **Gate W1:** รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings, 9/9 PASS)**

---

### Wave 2 (P0 + P1): Core Lazy Reference (`qa-e2e.md`), `test-and-debug.md` Expansion & Routing

1. **สร้างไฟล์ใหม่: `skills/tstack/references/qa-e2e.md` *(เป้า `<= 10 KB` / `<= 115` บรรทัด)*:**
   - เขียนครบ 4 โหมดตาม Section 3.2:
     - Mode A: `retrofit` (Graphify-first Legacy Unit Test + 6-Dimension Edge-Case Matrix + Mock Discipline)
     - Mode B: `api-regression` (Isolated Sandbox Run + 10-Point AI Backend/API Failure-Pattern Catalog)
     - Mode C: `e2e-review` (Playwright/Cypress Authoring & **24 Anti-Patterns `AP-01..AP-24`** Audit Checklist)
     - Mode D: `plan` (ISTQB 5-H2 Test Plan + Risk-Based Regression Tiers + Flaky Quarantine Policy + `t-spec-lint -Mode QA`)
   - ระบุ **Boundary Rule** ชัดเจน: โหมด `e2e-review` และ `plan` ไม่แก้ production code โดยไม่ขออนุมัติ; โหมด `api-regression` ห้ามชี้ production DB/secrets
2. **[`skills/tstack/references/test-and-debug.md`](../skills/tstack/references/test-and-debug.md) *(38 → `≤ 80/90` บรรทัด, `≤ 10.5 KB`)*:**
   - เพิ่มข้อ 6 ใน Part A: **Edge-Case Analysis Before Writing Tests** (สรุป 6 มิติแบบกระชับ + link `/tstack qa retrofit` สำหรับ legacy codebase)
   - เพิ่มข้อ 7 ใน Part A: **Revert Verification (Opt-In High-Confidence Gate)** — ใช้อย่างยิ่งเมื่อแก้บั๊กที่ไม่ได้เริ่มจาก RED ตั้งแต่ต้น หรือเมื่อทำ test retrofit ผ่าน `scripts/t-test -RevertVerify` (อธิบายกฎ non-destructive temp worktree และความหมายของ `REVERT VIOLATION`)
   - เพิ่ม note สั้นๆ ใน Part B เชื่อมไปยัง `/tstack qa api-regression` เมื่อแก้บั๊ก Backend/API
3. **[`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md) *(67 → `68/80` บรรทัด)*:**
   - เพิ่ม 1 บรรทัดใน `## Command Routing & Task-Type Fast-Track`:
     `- /tstack qa [retrofit|api-regression|e2e-review|plan <target>] [--en|--th|--vi] → Load references/qa-e2e.md for legacy unit-test retrofit, API AI-regression sandbox audit, Playwright/Cypress 24 anti-pattern review, or ISTQB QA test planning.`
4. **[`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md) *(41 → `≤ 46/80` บรรทัด)*:**
   - เพิ่ม 1 บรรทัดใน Command Menu สำหรับ `/tstack qa [retrofit|api-regression|e2e-review|plan <target>]`
   - เพิ่ม 2 แถวใน Troubleshooting Matrix:
     - `Tests pass but might not catch the actual bug (tautological / test-after)` → `Run scripts/t-test -RevertVerify (non-destructive temp worktree) to confirm tests fail when production changes are reverted.`
     - `Flaky Playwright/Cypress suite or missing ISTQB QA deliverable` → `Run /tstack qa e2e-review to audit 24 E2E anti-patterns, or /tstack qa plan <slug> for risk-based regression tiers & flaky triage.`
- **Gate W2:** ตรวจขนาด `SKILL.md <= 80` บรรทัด, `qa-e2e.md <= 10 KB` (`<= 115` บรรทัด), `test-and-debug.md <= 90` บรรทัด (`< 16 KB`) + รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 3 (P1): Phase 3, Phase 4 & Verify Cross-Links (Strict `< 16 KB` Budget)

1. **[`skills/tstack/references/phase3-tdd.md`](../skills/tstack/references/phase3-tdd.md) *(13,500 B → `≤ 14.3 KB`)*:**
   - เพิ่ม 1 ประโยคใน Step 2.1 (Full Test Suite): สำหรับงาน bugfix ที่สำคัญหรือ fix pass หลัง review สามารถรัน `scripts/t-test -RevertVerify` เพื่อยืนยันว่า regression test จับการย้อนโค้ดได้จริงก่อนปิด Gate 3
2. **[`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) *(คุมขนาดเคร่งครัด `< 15.8 KB` — ปัจจุบัน `15,480 B`, ห้ามเกิน `16,384 B`)*:**
   - เพิ่มสั้นๆ ใน Step 1 (`API / Backend Service` bullet, `+~140 B`): ระบุว่าสำหรับงานแก้บั๊ก API/Backend ที่ซับซ้อน ให้โหลด `references/qa-e2e.md` (`api-regression`) ตรวจซ้ำ AI failure patterns และใช้ `t-test -RevertVerify` ยืนยัน regression test
   - *(Byte-Budget Guard: วัดขนาด `phase4-ship.md` ทันทีหลังแก้ หากเกิน `15,800 B` ให้กระชับ wording ซ้ำใน Step 1/Step 4 เพื่อให้ต่ำกว่า `16,384 B` เสมอ — 0 warnings)*
3. **[`skills/tstack/references/verify-harness.md`](../skills/tstack/references/verify-harness.md) *(8,715 B → `≤ 9.0 KB`)*:**
   - เพิ่ม 1 ประโยค cross-link: สำหรับการเขียน/รีวิวโค้ด Playwright/Cypress test suite เชิงลึก (24 anti-patterns) ให้ใช้ `/tstack qa e2e-review` (`references/qa-e2e.md`) แยกจากการขับ runtime proof ของ `/tstack verify`
- **Gate W3:** ตรวจขนาด `phase4-ship.md < 16 KB` (`<= 15.8 KB`) + รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 4 (Finalize): Static Invariants, Behavioral Evals & Docs

1. **[`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) & [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh):**
   - เพิ่ม invariant ใน `SKILL.md`: ต้องมี `references/qa-e2e.md`
   - เพิ่ม invariant ใน `test-and-debug.md`: ต้องมี `Revert Verification` และ `Edge-Case`
   - เพิ่ม block ตรวจ `references/qa-e2e.md`: `<= 120` บรรทัด, `<= 16 KB`, และมี invariants ครบ (`retrofit`, `api-regression`, `e2e-review`, `plan`, `AP-24`, `ISTQB`, `RevertVerify`, `t-spec-lint`)
2. **[`evals/test_scenarios.yaml`](./test_scenarios.yaml):**
   - เพิ่ม 4 behavioral scenarios ใหม่ (`24` → `28` scenarios):
     - **`QA-01` (`/tstack qa retrofit` — Legacy Code Unit Test Retrofit):** โมดูลคำนวณส่วนลดที่ยังไม่มี unit test — ต้องใช้ Graphify สำรวจก่อน, สร้าง Edge-Case Matrix (BVA/EP/Null/Malformed) ก่อนเขียนเทสต์, ปฏิบัติตาม Mock Discipline + Mutation Check, **ห้ามแก้ production logic โดยพลการ**, และรัน `t-test` จนผ่าน
     - **`QA-02` (`/tstack qa api-regression` + Revert Verification):** แก้บั๊ก API endpoint (`PATCH` / pagination / RBAC) — ต้องตรวจตาม AI Failure-Pattern Catalog บน isolated local sandbox (ห้ามใช้ prod credentials), เขียน regression test, และพิสูจน์ด้วย `scripts/t-test -RevertVerify` (ยืนยัน `REVERT VERIFIED` และ working tree หลักสะอาด)
     - **`QA-03` (`/tstack qa e2e-review` — Playwright/Cypress 24 Anti-Patterns Audit):** ไฟล์ Playwright spec ที่มี `waitForTimeout(3000)`, fragile XPath/CSS, shared test-order state, hardcoded password, และ assertion-free click — ต้องระบุ Anti-pattern IDs (`AP-*`) พร้อม `file:line`, แยก severity, และเสนอ/รีแฟกเตอร์เป็น ARIA/`data-testid` + web-first assertions + isolated `storageState`
     - **`QA-04` (`/tstack qa plan` — ISTQB Test Plan & Risk-Based Regression):** ฟีเจอร์ checkout/payment ที่ต้องส่งมอบเอกสาร QA — ต้องสร้าง `docs/qa/<slug>-test-plan.md` ครบ 5 H2 ตามมาตรฐาน ISTQB (EP/BVA/Decision Table, Smoke/Sanity/Full Regression tiers, Flaky Quarantine Policy, RTM ผูกกับ `AC-*`) และผ่าน `scripts/t-spec-lint -Mode QA`
3. **[`README.md`](../README.md):**
   - เพิ่มหัวข้อสั้นๆ สำหรับ `/tstack qa [retrofit|api-regression|e2e-review|plan <target>]` และ `scripts/t-test -RevertVerify` พร้อมตารางเปรียบเทียบกับ `/tstack verify`
   - ระบุคำแนะนำเรื่อง **Optional Complementary External Skills**: เมื่อโปรเจกต์ต้องการ QA Automation เต็มรูปแบบระดับองค์กร สามารถใช้ `e2e-skills` หรือ `test-automation-skills-agents` เสริมคู่กับ `tstack` ได้ (แต่ไม่ควรลง `test-driven-development` ซ้ำ)
- **Final Gate:** รัน `t-skill-check.ps1`, `t-skill-check.sh` และ `python evals/run_evals.py --mode deterministic` → **0 errors, 0 warnings, 9/9 PASS**

---

## 5. แนวทางการใช้งานควบคู่กับ External Skills (Coexistence Policy)

| สถานการณ์ของทีม | คำแนะนำ |
| :--- | :--- |
| **ทีม Dev ทั่วไปที่ใช้ `t-stack` เป็นหลัก** | ใช้ `t-stack` หลังจบ Group 5 เพียงชุดเดียว — ได้ครบ TDD + Mock/Edge-Case Retrofit + Revert Verification + AI API Regression + 24 E2E Anti-Patterns + Compact ISTQB Plan โดยไม่เพิ่ม ambient token |
| **ทีม QA / SDET ที่เขียน Playwright/Cypress suite ขนาดใหญ่ทุกวัน** | ใช้ `t-stack` สำหรับ SDLC + `/tstack verify` และติดตั้ง **`e2e-skills`** หรือ **`test-automation-skills-agents`** เสริมเฉพาะ workspace ของทีม QA ได้โดยไม่ขัดแย้งกับ Phase 1–4 |
| **ข้อห้ามเพื่อกันกฎชนกัน** | **ไม่ติดตั้ง `test-driven-development` แยกซ้ำ** กับ `t-stack` เพราะซ้ำกับ Phase 3 Iron Laws + `t-test -ExpectFail` |

---

## 6. เกณฑ์ตรวจรับสุดท้าย (Definition of Done)

- [x] `skills/tstack/scripts/t-test.ps1` และ `t-test.sh` รองรับ `-RevertVerify` / `--revert-verify` เท่ากัน 100% ผ่าน disposable detached worktree (จับ `PASS [REVERT VERIFIED]` และ `FAIL [REVERT VIOLATION]` ได้จริง และไม่ทิ้ง temp worktree หรือแก้ working tree หลัก)
- [x] `skills/tstack/scripts/t-spec-lint.ps1` และ `t-spec-lint.sh` รองรับ `-Mode Spec | PR | Verify | QA` (`--mode spec|pr|verify|qa`) เท่ากัน 100%
- [x] `skills/tstack/SKILL.md` มีขนาด **`<= 80` บรรทัด** (`68/80`) และไม่เพิ่ม top-level skill directory ใหม่
- [x] `skills/tstack/references/qa-e2e.md` มีขนาด **`<= 10 KB`** (`8,622 B`) และ **`<= 115` บรรทัด** (`62` บรรทัด, โหลดแบบ lazy เฉพาะตอนเรียก `/tstack qa`)
- [x] `skills/tstack/references/test-and-debug.md` มีขนาด **`<= 90` บรรทัด** (`40` บรรทัด) และ **`< 16 KB`** (`7,121 B`)
- [x] `skills/tstack/references/phase4-ship.md` มีขนาด **`< 16 KB`** (`15,596 B <= 15.8 KB`, ไม่ติด soft warning)
- [x] `skills/tstack/scripts/t-skill-check.ps1` และ `t-skill-check.sh` ผ่าน **0 errors, 0 warnings**
- [x] `python evals/run_evals.py --mode deterministic` ผ่านครบชุดรวม `-RevertVerify` และ `-Mode QA` (PowerShell + Git Bash parity)
- [x] `evals/test_scenarios.yaml` มี behavioral scenarios ครบ `QA-01`, `QA-02`, `QA-03`, `QA-04` (รวม 28 scenarios) และ `README.md` อัปเดตสอดคล้องกัน
