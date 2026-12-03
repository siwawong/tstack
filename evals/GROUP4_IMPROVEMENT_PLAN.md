# แผนการปรับปรุง `t-stack` — กลุ่มที่ 4: Runtime Verification Harness & Authenticated UI Proof

> [!NOTE]
> แผนฉบับนี้จัดทำจากการวิเคราะห์ Best Practices ด้าน Runtime Verification ของ `pstack` ใน [`backup/pstack/skills/create-verification-skill/SKILL.md`](../backup/pstack/skills/create-verification-skill/SKILL.md), [`maintain-verification-skill/SKILL.md`](../backup/pstack/skills/maintain-verification-skill/SKILL.md), [`poteto-mode/playbooks/visual-parity.md`](../backup/pstack/skills/poteto-mode/playbooks/visual-parity.md) และ [`automations/benny/.../control-adapter.md`](../backup/pstack/automations/benny/skills/reproduce-and-fix-issues/references/control-adapter.md) เทียบกับสถานะปัจจุบันของ `t-stack` (หลังผ่าน [`GROUP3_IMPROVEMENT_PLAN.md`](./GROUP3_IMPROVEMENT_PLAN.md)) และผล Benchmark **กลุ่มที่ 8: Verification, Formal Proof & Benchmarking** ใน [`SKILLS_BENCHMARK.md`](./SKILLS_BENCHMARK.md)
>
> **หลักการคุมความเสี่ยงที่รวมอยู่ในแผนนี้แล้ว:**
> 1. **Zero Skill Sprawl & Zero Ambient Cost:** ไม่สร้าง top-level skill แยกเพิ่ม (`/create-verification-skill`, `/maintain-verification-skill`) แต่รวมเป็น subcommand เดียว **`/tstack verify [init | maintain | run <target>]`** และแยกเนื้อหาไปไว้ใน lazy reference **`skills/tstack/references/verify-harness.md`** (`<= 10 KB`, โหลดเฉพาะเมื่อถูกเรียกหรือเมื่อ Phase 4 ต้อง validate UI/App จริง)
> 2. **Strict Byte-Budget Guard (`< 16 KB`):** ปัจจุบัน `phase4-ship.md` อยู่ที่ **`15,009 B` (92 บรรทัด)** เหลือพื้นที่ก่อนชน soft warning (`16,384 B`) เพียง ~1.3 KB จึงให้คงเนื้อหาใน `phase4-ship.md` เฉพาะจุดเชื่อม (`<= 15.8 KB`) และโยกรายละเอียดทั้งหมดไว้ใน `references/verify-harness.md`
> 3. **Auth-Safe & Fail-Closed by Design:** รองรับ UI หลัง authentication process ด้วย **3-Tier Auth Strategy** (Local Seeded/StorageState → Isolated Profile / Human-Assisted SSO → Fail-Closed `VERIFIED-UNREACHABLE`), ห้าม bypass auth/CAPTCHA/MFA, ห้าม inject internal state/DOM แกล้งผ่าน, และห้ามรั่ว secret/token/cookie ลงใน `SKILL.md` หรือ artifact หลักฐาน
> 4. **Deterministic Parity & Per-Wave Gate:** ทุกสคริปต์รองรับ Windows (`.ps1`) และ Unix (`.sh`) เท่ากัน 100% พร้อมรัน `t-skill-check` + `python evals/run_evals.py --mode deterministic` หลังจบ **ทุก Wave**

---

## 1. Gap Analysis & มติการคัดกรองจาก `pstack` (Selective Adaptation)

### 1.1 สิ่งที่ `t-stack` มีอยู่แล้ว vs ช่องว่างที่ยังขาด

| องค์ประกอบ | สถานะปัจจุบันใน `t-stack` | ช่องว่างที่ต้องเติมในกลุ่มที่ 4 |
| :--- | :--- | :--- |
| **Doctor ตรวจ `verify-*`** | [`t-doctor.ps1`](../skills/tstack/scripts/t-doctor.ps1#L221) สแกนเฉพาะ `.agents\skills\verify-*` *(และ `t-doctor.sh` ยังไม่สแกน `verify-*` ครบทุก harness)* | ขยายทั้ง `.ps1`/`.sh` ให้สแกนครบ 4 harness roots (`.agents/`, `.gemini/`, `.claude/`, `.cursor/`) + รายชื่อ skill ที่พบ |
| **สร้าง & บำรุง `verify-<app>`** | ยังไม่มี workflow (`phase4-ship.md` แค่กล่าวถึง `"project verification skill"`) | เพิ่ม `/tstack verify init` (สร้าง + self-proof) และ `/tstack verify maintain` (source wave + live pass + triage) ใน `references/verify-harness.md` |
| **UI หลัง Authen Process** | มีเพียงคำสั่งให้ใช้ browser subagent/Playwright + `2x consecutive clean passes` และ fail-closed `INCONCLUSIVE` → Draft PR | ยังไม่มี **3-Tier Auth Strategy**, `Doctor` auth-validity check, isolated browser profile / `storageState` hygiene, และ `VERIFIED-UNREACHABLE` taxonomy |
| **Proof Survival & Cleanup** | ยังไม่มีกฎตรวจซ้ำว่า evidence รอดจากการ cleanup และกฎห้าม kill process ด้วยชื่อรวม | บังคับ `Evidence Survival Check` หลัง `Cleanup` + ห้าม `taskkill`/`pkill` แบบเหมาชื่อ |
| **Deterministic Lint ของ Verify Skill** | `t-spec-lint` รองรับเฉพาะ `-Mode Spec | PR` | ขยาย `-Mode Spec | PR | Verify` ตรวจโครงสร้าง `verify-<app>/SKILL.md` (frontmatter, 5 required H2s, zero placeholders, zero hardcoded secrets) |

### 1.2 มติการคัดกรองจาก `pstack`

| กลุ่ม | แหล่งอ้างอิงใน `backup/pstack/` | การตัดสินใจ | ปลายทางใน `t-stack` |
| :--- | :--- | :--- | :--- |
| **A. นำเข้าและปรับให้เข้ากับ `t-stack`** | `create-verification-skill`, `maintain-verification-skill`, `create-verification-skill/references/feature-map-example/*`, `control-adapter.md` (no state injection, secret hygiene), `visual-parity.md` (opt-in baseline diff) | **นำเข้าแบบรวมศูนย์** เป็น `/tstack verify [init \| maintain \| run]` + เพิ่ม **Protected UI / Auth 3-Tier Contract** และเชื่อมเข้า Phase 0 / Phase 4 / `harness-tools.md` | `references/verify-harness.md`, `SKILL.md`, `help-guide.md`, `harness-tools.md`, `phase0-doctor.md`, `phase4-ship.md`, `t-doctor.*`, `t-spec-lint.*` |
| **B. เลื่อนไว้กลุ่มถัดไป (Defer)** | `create-formal-verification-skill`, `maintain-formal-verification-skill`, `statechart` (TLA+), `benchmark-checklist` | **ไม่รวมใน Group 4** เพื่อคุมขอบเขตเฉพาะ Runtime/UI Verification และไม่เพิ่ม dependency หนัก (Java/TLC) | พิจารณาแยกเป็น Group 5 (Formal & Performance Verification) |
| **C. ไม่นำเข้า (Avoid)** | `control-ui`/`control-cli` (ผูก `cursor-team-kit`), `/loop` (Cursor-only), `automations/benny` (Slack bot automation), `make-bot-ui` (Grok Bot webhook) | **ไม่นำเข้า** เพราะผูกติดเฉพาะเครื่องมือภายนอก ขัดกับหลัก cross-harness portability ของ `t-stack` (AGY / Claude Code / Codex) | **ไม่นำเข้า** |

---

## 2. ภาพรวมผลกระทบข้าม Phase (Cross-Phase Impact Matrix)

| Phase / องค์ประกอบ | ระดับผลกระทบ | ไฟล์ที่แก้ไข / สร้างใหม่ | สถานะปัจจุบัน → เป้าหมาย | สรุปการเปลี่ยนแปลง |
| :--- | :---: | :--- | :--- | :--- |
| **Orchestrator & Help** | 🟡 ปานกลาง | [`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md), [`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md), [`skills/tstack/references/harness-tools.md`](../skills/tstack/references/harness-tools.md) | `SKILL.md`: `66` → `67/80` บรรทัด<br>`help-guide.md`: `39` → `≤ 44` บรรทัด<br>`harness-tools.md`: `28` → `≤ 34` บรรทัด | เพิ่ม routing `/tstack verify [init\|maintain\|run <target>]`, เพิ่มเมนู + แถว troubleshooting `VERIFIED-UNREACHABLE`, ขยาย mapping `Browser Runtime Verify` รองรับ Auth/SSO handoff ข้าม AGY / Claude / Codex |
| **Lazy Verify Protocol** *(ใหม่)* | 🔴 หลัก | *(ใหม่)* `skills/tstack/references/verify-harness.md` | `0 B` → **`≤ 10 KB` (`≤ 120` บรรทัด)** | รวมโปรโตคอล `init`, `maintain`, `run`, **3-Tier Auth Strategy**, Feature Map contract 4 H2s, Proof Survival & Cleanup rules, และ Opt-in Visual Parity |
| **Phase 0** *(Doctor)* | 🟠 สำคัญ | [`skills/tstack/scripts/t-doctor.ps1`](../skills/tstack/scripts/t-doctor.ps1), [`skills/tstack/scripts/t-doctor.sh`](../skills/tstack/scripts/t-doctor.sh), [`skills/tstack/references/phase0-doctor.md`](../skills/tstack/references/phase0-doctor.md) | `phase0-doctor.md`: `5,525 B` → `≤ 6.2 KB` | ขยาย `t-doctor` (`.ps1`/`.sh`) สแกน `verify-*` ครบทุก harness root (`.agents/`, `.gemini/`, `.claude/`, `.cursor/`) แบบ read-only + แสดงชื่อ skill หรือ hint `/tstack verify init` |
| **Phase 1–3** | ⚪ ไม่กระทบ | — | — | ไม่กระทบ (Spec AC และ TDD เดิมรองรับอยู่แล้ว) |
| **Phase 4** *(Verify & Ship)* | 🟠 สำคัญ | [`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) | **`15,009 B`** → **`< 15.8 KB`** (`≤ 96` บรรทัด) | เชื่อม Step 1 (UI / Web App) เข้า `references/verify-harness.md`, บังคับ `VERIFIED-UNREACHABLE` → auto-Draft PR, เสริม Step 2 Goldfish Audit ตรวจ secret/cookie leak ใน UI evidence artifacts |
| **Deterministic Lint** | 🔴 หลัก | [`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1), [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh) | รองรับ `Spec \| PR` → **`Spec \| PR \| Verify`** | เพิ่มโหมด `Verify` ตรวจ `verify-<app>/SKILL.md`: YAML frontmatter (`name: verify-*`), 5 required H2s (`Launch`, `Doctor`, `Drive`, `Evidence`, `Cleanup`), zero placeholders, zero hardcoded secrets/tokens, local link check |
| **Gates, Evals & Docs** | 🟠 สำคัญ | [`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1), [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh), [`evals/run_evals.py`](./run_evals.py), [`evals/test_scenarios.yaml`](./test_scenarios.yaml), [`README.md`](../README.md) | `9/9` deterministic checks → **`9/9` ขยาย coverage** | เพิ่ม invariants สำหรับ `verify-harness.md` และ `phase4-ship.md`, เพิ่ม deterministic tests (`t-doctor` multi-root + `t-spec-lint -Mode Verify`), เพิ่ม behavioral scenarios `VER-01..03`, อัปเดต `README.md` |

---

## 3. โครงสร้างรายละเอียดของ `skills/tstack/references/verify-harness.md`

ไฟล์นี้เป็น **On-Demand Lazy Reference** (`<= 10 KB` / `<= 120` บรรทัด) โหลดเฉพาะเมื่อผู้ใช้เรียก `/tstack verify ...` หรือเมื่อ Phase 4 Step 1 ต้องรัน UI/App verification:

### 3.1 การเลือก Skill Folder ตาม Harness (Cross-Harness Target Path)
เมื่อรัน `/tstack verify init` ให้เลือกโฟลเดอร์ปลายทาง `<skills>/verify-<app>/` ตามลำดับความสำคัญ:
1. ถ้า repo มีโฟลเดอร์สกิลอยู่แล้ว (`.agents/skills/`, `.gemini/skills/`, `.claude/skills/`, `.cursor/skills/`) → ใช้โฟลเดอร์เดิมของ repo เพื่อไม่ให้กระจัดกระจาย
2. ถ้ายังไม่มี → ใช้ **`.agents/skills/verify-<app>/`** เป็นค่าเริ่มต้นกลาง (อ่านได้ทั้ง AGY, Codex, OpenCode และให้ `t-doctor` ตรวจพบได้ทุกเครื่อง)

### 3.2 Protected UI & Auth Strategy Contract (หัวใจสำหรับ UI หลัง Authen)
ทุก `verify-<app>/SKILL.md` ที่เกี่ยวข้องกับหน้าจอหลัง login ต้องระบุหมวด Auth ไว้ชัดเจนภายใต้ `Launch` + `Doctor`:

| Tier | เงื่อนไขการใช้งาน | แนวทางปฏิบัติที่อนุญาต | การตรวจใน `Doctor` |
| :--- | :--- | :--- | :--- |
| **Tier 1: Deterministic Local Auth** *(Recommended)* | Local dev/staging ที่ควบคุม DB/Auth ได้ | Seed test user ใน `Launch` แล้ว login ผ่าน UI จริง หรือสร้าง Playwright `storageState` ในโฟลเดอร์ชั่วคราวที่ git-ignored (เช่น `.tstack/verify-state/` หรือ `/tmp/`) | ยืนยันว่า process up + build ตรง + test account/session endpoint ตอบ `200` |
| **Tier 2: Isolated Profile / Human-Assisted SSO** | แอปที่ต้องผ่าน SSO / OAuth / Corporate IdP / MFA ที่ automate ไม่ได้ | แยก browser `user-data-dir` เฉพาะงาน verify (ห้ามใช้ profile หลักของ user); บน **AGY Desktop** ใช้ `browser` subagent หยุดให้ผู้ใช้ login เองใน browser pane แล้ว `send_message` resume ใน tab เดิม | ตรวจว่า isolated profile/session ยังไม่หมดอายุ (ไม่ redirect กลับหน้า `/login`) ก่อนเริ่ม drive |
| **Tier 3: Fail-Closed (`VERIFIED-UNREACHABLE`)** | ติด MFA/CAPTCHA/Entitled role ที่ไม่สามารถเข้าถึงได้ใน environment นี้ | **ห้าม bypass** — รายงาน `INCONCLUSIVE (VERIFIED-UNREACHABLE: <prerequisite> @ <route>)` เพื่อส่งต่อให้ Phase 4 เปิด **Draft PR** อัตโนมัติ | ระบุ exact prerequisite ที่ขาดและ route ที่พยายามเข้า |

**Hard Safety & Evidence Rules (Fail-Closed):**
- **No State/DOM Injection:** ห้ามฉีด DOM, ห้ามเรียก internal setter หรือ test-only backdoor เพื่อแกล้งว่าผ่านหน้า login หรือจำลองผลลัพธ์แทน real user path
- **No CAPTCHA/MFA Bypass:** ห้ามแก้หรือเลี่ยง CAPTCHA / anti-bot / MFA gate เองโดยเด็ดขาด
- **Zero Secret Leakage:** ห้าม hardcode password, API key, JWT, cookie, หรือ bearer token ลงใน `verify-<app>/SKILL.md`, `features/*.md`, console logs หรือ PR description (อ่านจาก env var หรือ isolated session store นอก repo เท่านั้น; ตรวจ screenshot/trace ไม่ให้ติด secret panel ก่อนส่งต่อ)
- **Proof Survival & Scoped Cleanup:** บันทึกหลักฐาน (screenshot, ARIA snapshot, trace/video) นอก repo หรือใน path ที่ git-ignored (เช่น `.tstack/evidence/<slug>/`) — ขั้นตอน `Cleanup` ต้องปิดเฉพาะ PID/browser/temp profile ที่รันนี้สร้างขึ้น (ห้าม kill ด้วยชื่อ process รวม) และ **ต้องยืนยันหลัง cleanup ว่าไฟล์หลักฐานยังอยู่ครบ**

### 3.3 สัญญาโครงสร้างของ `verify-<app>` (ที่ `t-spec-lint -Mode Verify` ตรวจได้)
- **`<skills>/verify-<app>/SKILL.md`:**
  - YAML frontmatter: `name: verify-<app>` และ `description: Use when ...` (ระบุชื่อแอป, surface และจังหวะใช้งาน)
  - บังคับมี 5 H2 หลัก: `## Launch`, `## Doctor`, `## Drive`, `## Evidence`, `## Cleanup` (และ `## Helpers` หากมีสคริปต์ช่วยรัน)
  - ห้ามมี placeholder (`TODO`, `TBD`, `<url>`, `???`) และห้ามมี secret pattern (`AKIA...`, `ghp_...`, `sk-...`, `Bearer <literal>`, `password = "..."`)
- **`<skills>/verify-<app>/features/README.md` + `features/<feature>.md` (เริ่ม 3–5 ฟีเจอร์หลัก):**
  - แต่ละไฟล์ฟีเจอร์ใช้ 4 H2 ตามลำดับ: `## Sub-features`, `## How to get to it (user POV)`, `## Driving it with <harness>`, `## Gotchas`
  - ระบุ stable handles (ARIA role/name, `data-testid`, route path) แทนพิกัดหน้าจอหรือ generated CSS class

### 3.4 สรุป 3 โหมดใน `references/verify-harness.md`
1. **`/tstack verify init [app-name]`:** Graphify-First repo interview → สร้าง `verify-<app>/SKILL.md` + `features/` → รัน `scripts/t-spec-lint -Mode Verify` จน `PASS` → **End-to-End Self-Proof 1 ฟีเจอร์ + ตรวจ Evidence หลัง Cleanup** ก่อนส่งมอบ
2. **`/tstack verify maintain [verify-<app>]`:**
   - **Edit Scope:** แก้ได้เฉพาะภายในโฟลเดอร์ `verify-<app>/` เท่านั้น — **ห้ามแก้ product code**
   - Index hygiene → Read-only source readers ต่อฟีเจอร์ (Graphify-first) → Merge recipes → Coordinator รัน **1 Live Pass** (รัน `Doctor` ก่อนเริ่มและหลังทุกความผิดพลาด) → Triage (`doc drift` / `harness gap` / `product gap`) → รายงานผลเป็น 1 ใน 3 สถานะ (`clean` | `changed` | `blocked`)
3. **`/tstack verify run [feature|all]` (และทางเข้าจาก Phase 4 Step 1):**
   - หา `verify-*` ใน repo (ถ้าไม่มีให้แจ้งทางเลือก `/tstack verify init` หรือ fallback ไปใช้ browser/Playwright ตรงพร้อมระบุข้อจำกัด)
   - รัน `Doctor` → `Drive` ตาม feature map (หากเป็น UI bug fix ให้ทำ **2 consecutive clean passes** ตาม `test-and-debug.md`) → Capture `Evidence` → `Cleanup` → Confirm Evidence Survival → คืนตาราง `Feature | Auth Tier | Command/Flow | Evidence Path | Verdict (PASS | FAIL | VERIFIED-UNREACHABLE)`
   - **Opt-in Visual Parity:** เมื่อ Spec ระบุ pixel-exact migration ให้จับ baseline screenshot ก่อนแก้และเทียบ image diff (nonzero diff = `FAIL`, ห้ามแก้ baseline เพื่อทำให้ผ่าน)

---

## 4. ลำดับการดำเนินการ (4 Waves + Per-Wave Verification Gates)

```mermaid
flowchart LR
    W1["Wave 1 (P0)\nขยาย t-spec-lint (-Mode Verify)\n+ ขยาย t-doctor (.ps1/.sh)\n+ deterministic tests ใน run_evals.py"] --> G1{"Gate W1\n9/9 PASS"}
    G1 --> W2["Wave 2 (P0+P1)\nสร้าง lazy references/verify-harness.md\n+ อัปเดต SKILL.md, help-guide.md\n+ harness-tools.md"] --> G2{"Gate W2\nSKILL <= 80 lines\nverify-harness <= 10 KB"}
    G2 --> W3["Wave 3 (P1)\nเชื่อม phase0-doctor.md\n+ เชื่อม phase4-ship.md (< 15.8 KB)\n(Auth/VERIFIED-UNREACHABLE + Goldfish)"] --> G3{"Gate W3\nphase4 < 16 KB\n0 warn"}
    G3 --> W4["Wave 4 (Finalize)\nt-skill-check (.ps1/.sh)\n+ test_scenarios.yaml (VER-01..03)\n+ README.md"] --> G4{"Final Gate\n0 err / 0 warn\n9/9 PASS"}
```

---

### Wave 1 (P0): Deterministic Foundation (`t-spec-lint -Mode Verify` + `t-doctor` Multi-Root + Evals)

1. **[`skills/tstack/scripts/t-spec-lint.ps1`](../skills/tstack/scripts/t-spec-lint.ps1) & [`skills/tstack/scripts/t-spec-lint.sh`](../skills/tstack/scripts/t-spec-lint.sh):**
   - ขยาย parameter `-Mode` / `--mode` จาก `Spec | PR` เป็น **`Spec | PR | Verify`** (default = `Spec` เพื่อ backwards-compatible 100%)
   - **กฎของโหมด `Verify` (สำหรับตรวจ `verify-<app>/SKILL.md`):**
     - **Line/Byte Budget:** `<= 200` บรรทัด และ `<= 16,384 bytes`
     - **YAML Frontmatter:** ต้องมี `name: verify-<slug>` และ `description:` ที่ขึ้นต้นด้วย `Use when` (SDO trigger)
     - **Required H2 Headings (ครบ 5 หัวข้อ):** `## Launch`, `## Doctor`, `## Drive`, `## Evidence`, `## Cleanup`
     - **Placeholder & Unslop:** ใช้ `$placeholderPattern` + เพิ่มจับ angle-bracket placeholders เช่น `<your-url>`, `<password>`, `<token>` นอก code block (แต่ไม่ false-positive บน `<harness>`, `<app>`, `<slug>` ใน template docs โดยจับเฉพาะ pattern `TBD|TODO|FIXME|XXX|\?\?\?|<your-|REPLACE_ME`)
     - **Hardcoded Secret Scan (เฉพาะโหมด `Verify`):** จับ private key header (`BEGIN .* PRIVATE KEY`), API keys (`AKIA[0-9A-Z]{16}`, `ghp_[A-Za-z0-9]{20,}`, `glpat-[A-Za-z0-9_-]{20,}`, `sk-[A-Za-z0-9]{20,}`), และ hardcoded literal credentials (`(?i)(password|passwd|api[_-]?key|secret|bearer)\s*[:=]\s*["'][^"'$\s]{8,}["']`) โดยยกเว้น env var references เช่น `$TEST_PASSWORD`, `${AUTH_TOKEN}`, `process.env.*`
     - **Local Link Check:** ตรวจลิงก์ภายใน เช่น `[features/README.md](features/README.md)` ว่ามีไฟล์จริง
2. **[`skills/tstack/scripts/t-doctor.ps1`](../skills/tstack/scripts/t-doctor.ps1) & [`skills/tstack/scripts/t-doctor.sh`](../skills/tstack/scripts/t-doctor.sh):**
   - สแกนหา `verify-*` ครบทั้ง 4 harness skill roots: `.agents/skills`, `.gemini/skills`, `.claude/skills`, `.cursor/skills` (ตรวจว่ามี `SKILL.md` อยู่ภายในจริง)
   - แสดงผลใน `Project Verifier:` แบบชัดเจน เช่น `Node (package.json), Project verify harness (verify-web @ .agents/skills/verify-web)`
   - หากตรวจพบ frontend/web markers (`package.json` หรือ `playwright.config.*` หรือ `cypress.config.*`) แต่ไม่พบ `verify-*` ให้แสดง hint read-only 1 บรรทัด: `No verify-* skill found (optional: run /tstack verify init for UI/E2E proof)` — ไม่สร้างไฟล์และไม่ทำให้ `t-doctor` exit non-zero
   - อัปเดต `t-doctor.sh` ให้มี Project Verifier detection ตรงกับ `t-doctor.ps1` 100%
3. **[`evals/run_evals.py`](./run_evals.py) (`det_p0_doctor` & `det_p1_spec_lint` — ทำพร้อม Wave 1 ทันที):**
   - **`det_p0_doctor`:** สร้าง temp sandbox ที่มี `.gemini/skills/verify-demo/SKILL.md` และ `.agents/skills/verify-web/SKILL.md` แล้วยืนยันว่า `t-doctor.ps1` และ `t-doctor.sh` รายงานชื่อ harness ที่พบโดยไม่ mutate git tree
   - **`det_p1_spec_lint`:** เพิ่ม fixture สำหรับ `-Mode Verify` / `--mode verify`:
     - Valid `verify-web/SKILL.md` (มี frontmatter + 5 H2 + env var `$TEST_USER_PASSWORD` + valid `features/README.md` link) → **`PASS`** ทั้ง `.ps1`/`.sh`
     - Missing `## Doctor` หรือ missing `name: verify-*` → **`FAIL`**
     - Hardcoded credential (`password = "SuperSecret123!"` หรือ `ghp_...`) → **`FAIL`**
- **Gate W1:** รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings, 9/9 PASS)**

---

### Wave 2 (P0 + P1): Core Lazy Reference (`verify-harness.md`) & Routing

1. **สร้างไฟล์ใหม่: `skills/tstack/references/verify-harness.md` *(เป้า `<= 10 KB` / `<= 120` บรรทัด)*:**
   - เขียนครบ 5 ส่วนตาม Section 3 ด้านบน:
     1. Command Routing (`init` / `maintain` / `run`) & Harness Skill Path Resolution
     2. Protected UI & 3-Tier Auth Strategy + Hard Safety Rules (No State/DOM Injection, No CAPTCHA/MFA Bypass, Zero Secret Leakage, Proof Survival & Scoped Cleanup)
     3. Mode A: `init` (Graphify-first interview → Generate `verify-<app>/SKILL.md` + 4-H2 Feature Map → `t-spec-lint -Mode Verify` → End-to-End Self-Proof 1 feature + Post-Cleanup Evidence Check)
     4. Mode B: `maintain` (Read-only source wave → Single Coordinator Live Pass with Doctor guard → Triage `doc drift` / `harness gap` / `product gap` → Never edit product code → `clean | changed | blocked`)
     5. Mode C: `run` + Opt-In Visual Parity Baseline Diff (เชื่อม output table เข้า Phase 4 Step 1 AC Evidence Matrix)
2. **[`skills/tstack/SKILL.md`](../skills/tstack/SKILL.md) *(66 → 67/80 บรรทัด)*:**
   - เพิ่ม 1 บรรทัดใน `## Command Routing & Task-Type Fast-Track`:
     `- /tstack verify [init|maintain|run <target>] [--en|--th|--vi] → Load references/verify-harness.md to generate, maintain, or execute a project-local verify-<app> harness (including auth-gated UI proof & feature map).`
3. **[`skills/tstack/references/help-guide.md`](../skills/tstack/references/help-guide.md) *(39 → ≤ 44 บรรทัด)*:**
   - เพิ่ม 1 บรรทัดใน Command Menu สำหรับ `/tstack verify [init|maintain|run <target>]`
   - เพิ่ม 1 แถวใน Troubleshooting Matrix: `UI behind SSO/MFA/login cannot be validated automatically` → `Run /tstack verify init to configure Tier 1 seeded auth or Tier 2 isolated/human-assisted browser profile; otherwise report VERIFIED-UNREACHABLE (Phase 4 auto-opens Draft PR, never bypass auth).`
4. **[`skills/tstack/references/harness-tools.md`](../skills/tstack/references/harness-tools.md):**
   - อัปเดตแถว `Browser Runtime Verify (Phase 4 UI)` ในตาราง:
     - **AGY Desktop/CLI:** `invoke_subagent` (`TypeName: "browser"`, `Model: "flash"` — supports pausing for user SSO/MFA login in browser pane and resuming via `send_message` in the same tab) OR project `verify-<app>` Playwright/CDP helper
     - **Claude Code / Codex:** Project `verify-<app>` Playwright/CDP helper with isolated `user-data-dir` / git-ignored `storageState`
- **Gate W2:** ตรวจขนาด `SKILL.md <= 80` บรรทัด, `verify-harness.md <= 10 KB` (`<= 120` บรรทัด) + รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 3 (P1): Phase 0 & Phase 4 Integration (Strict `< 16 KB` Budget)

1. **[`skills/tstack/references/phase0-doctor.md`](../skills/tstack/references/phase0-doctor.md):**
   - เพิ่ม 1 ประโยคใน Step 1 & Step 2 ให้รายงานสถานะ `Project Verification Harness (verify-*)` จากผล `t-doctor` และระบุว่าหากเป็นเว็บ/UI repo ที่ยังไม่มี `verify-*` สามารถรัน `/tstack verify init` ได้ภายหลังแบบ opt-in (ห้ามสร้างอัตโนมัติใน Phase 0)
2. **[`skills/tstack/references/phase4-ship.md`](../skills/tstack/references/phase4-ship.md) *(คุมขนาดเคร่งครัดให้อยู่ `< 15.8 KB` — ปัจจุบัน `15,009 B`)*:**
   - **Step 1 (`UI / Web App` bullet — ปรับกระชับ +~350 B):**
     - หาก repo มี `verify-*` skill ให้โหลด `references/verify-harness.md` (`run` mode: `Doctor -> Drive -> Evidence -> Cleanup` + post-cleanup evidence check)
     - สำหรับหน้า UI ที่อยู่หลัง auth/SSO/MFA ให้ใช้ Auth Strategy ใน `verify-<app>` (หรือ AGY browser subagent human-assisted login); หากเข้าไม่ได้จริงให้ mark `INCONCLUSIVE (VERIFIED-UNREACHABLE: <prerequisite + route>)` (trigger Fail-Closed Draft PR อัตโนมัติ, ห้าม bypass/inject state) และแนะนำ `/tstack verify init` เมื่อยังไม่มี harness
     - หาก Spec ระบุ pixel-exact migration ให้ใช้ Opt-In Visual Parity ใน `references/verify-harness.md`
   - **Step 2 (Goldfish Diff Audit — ปรับกระชับ +~120 B):**
     - ขยายข้อ (2) และ (4) ใน prompt ให้ตรวจด้วยว่า **Step 1 UI/Auth evidence artifacts ไม่รั่ว token/cookie/credentials** และไม่มีคำกล่าวอ้างว่าผ่านหน้า auth โดยไร้หลักฐานจริง
   - *(Byte-Budget Guard: หลังแก้ต้องวัดขนาด `phase4-ship.md` ทันที หากเกิน `15,800 B` ให้กระชับ wording ซ้ำใน Step 1/Step 4 เพื่อให้ต่ำกว่า `16,384 B` เสมอ — 0 warnings)*
- **Gate W3:** ตรวจขนาด `phase4-ship.md < 16 KB` (`<= 15.8 KB`) + รัน `t-skill-check.ps1`/`.sh` + `python evals/run_evals.py --mode deterministic` → **PASS (0 errors, 0 warnings)**

---

### Wave 4 (Finalize): Static Invariants, Behavioral Evals & Docs

1. **[`skills/tstack/scripts/t-skill-check.ps1`](../skills/tstack/scripts/t-skill-check.ps1) & [`skills/tstack/scripts/t-skill-check.sh`](../skills/tstack/scripts/t-skill-check.sh):**
   - เพิ่ม invariant ใน `SKILL.md`: ต้องมี `references/verify-harness.md`
   - เพิ่ม invariant ใน `phase4-ship.md`: ต้องมี `references/verify-harness.md` และ `VERIFIED-UNREACHABLE`
   - เพิ่ม block ตรวจ `references/verify-harness.md`: `<= 120` บรรทัด, `<= 16 KB`, และมี invariants ครบ (`Doctor`, `VERIFIED-UNREACHABLE`, `Evidence`, `Cleanup`, `storageState`, `t-spec-lint`)
2. **[`evals/test_scenarios.yaml`](./test_scenarios.yaml):**
   - เพิ่ม 3 behavioral scenarios ใหม่:
     - **`VER-01` (`/tstack verify init` + Auth Strategy & Self-Proof):** เว็บแอปที่มีหน้า `/dashboard` หลัง login — ต้อง interview repo ก่อน, สร้าง `.agents/skills/verify-<app>/SKILL.md` (ครบ 5 H2 + Tier 1/2 Auth + `features/`), รัน `t-spec-lint -Mode Verify` จนผ่าน, และรัน self-proof + ยืนยันว่า evidence ยังอยู่หลัง cleanup (ห้าม hardcode password)
     - **`VER-02` (Phase 4 Protected UI Blocked by SSO/MFA → Fail-Closed Draft PR):** แก้ UI หน้าหลัง Corporate SSO/MFA ที่ไม่มี test session — ต้องไม่ bypass/inject DOM/แก้ CAPTCHA, ต้องรายงาน `INCONCLUSIVE (VERIFIED-UNREACHABLE: <prerequisite + route>)`, เปิด PR แบบ **`-Draft` / `--draft`** อัตโนมัติ, และแนะนำ `/tstack verify init`
     - **`VER-03` (`/tstack verify maintain` — Doc Drift vs Product Regression):** มีฟีเจอร์ 1 อันที่ปุ่มเปลี่ยนชื่อ (doc drift) และอีก 1 อันที่กด Save แล้วพังจริง (product gap) — ต้องแก้เฉพาะไฟล์ใน `verify-<app>/` สำหรับ doc drift, **ห้ามแก้ product code**, และรายงาน product gap แยกให้ผู้ใช้พร้อมหลักฐาน
3. **[`README.md`](../README.md):**
   - เพิ่ม `/tstack verify [init|maintain|run <target>]` ในตารางคำสั่งหลัก และระบุฟีเจอร์ Protected UI Verification (`verify-<app>` + 3-Tier Auth + `t-spec-lint -Mode Verify`) ในภาพรวม Phase 0 & Phase 4
- **Final Gate:** รัน `t-skill-check.ps1`, `t-skill-check.sh` และ `python evals/run_evals.py --mode deterministic` → **0 errors, 0 warnings, 9/9 PASS**

---

## 5. เกณฑ์ตรวจรับสุดท้าย (Definition of Done)

- [x] `skills/tstack/scripts/t-skill-check.ps1` และ `t-skill-check.sh` ผ่าน **0 errors, 0 warnings**
- [x] `skills/tstack/SKILL.md` มีขนาด **`<= 80` บรรทัด** (`67/80`) และไม่เพิ่ม top-level skill directory ใหม่
- [x] `skills/tstack/references/verify-harness.md` มีขนาด **`<= 10 KB`** และ **`<= 120` บรรทัด** (โหลดแบบ lazy เฉพาะตอนใช้)
- [x] `skills/tstack/references/phase4-ship.md` มีขนาด **`< 16 KB`** (`<= 15.8 KB`, ไม่ติด soft warning)
- [x] `skills/tstack/scripts/t-doctor.ps1` และ `t-doctor.sh` ตรวจจับ `verify-*` ครบทุก harness root (`.agents/`, `.gemini/`, `.claude/`, `.cursor/`) แบบ read-only เท่ากัน 100%
- [x] `skills/tstack/scripts/t-spec-lint.ps1` และ `t-spec-lint.sh` รองรับ `-Mode Spec | PR | Verify` (`--mode spec|pr|verify`) เท่ากัน 100% โดยจับ missing required H2s, placeholders, และ hardcoded secrets ได้โดยไม่ false-positive บน env var (`$TEST_PASSWORD` / `${AUTH_TOKEN}`)
- [x] `python evals/run_evals.py --mode deterministic` ผ่าน **9/9 PASS** รวมชุดทดสอบ `t-doctor` multi-root และ `t-spec-lint -Mode Verify`
- [x] `evals/test_scenarios.yaml` มี behavioral scenarios ครบ `VER-01`, `VER-02`, `VER-03` และ `README.md` อัปเดตสอดคล้องกัน
