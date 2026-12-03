# Implementation Plan: Phase-Aware Model Routing, Per-Phase Usage, RTK & JEV

- **Goal:** ติดตั้งระบบ Phase-Aware Model Routing (`model-routing.md` + `tstack-models.md` v2), Per-Phase Token Usage ท้ายทุก Gate (AGY `gate` hook + Claude/Codex `t-usage --phase-summary`), RTK Primary / Headroom Optional และ JEV Opt-In (`jev-routing.md` + `evals --judge jev`) ครบทั้ง 3 Harness
- **Repo:** `tstack` (Single-Repo)
- **Spec Reference:** `docs/designs/phase-model-routing-spec.md` (`Status: APPROVED`)
- **Worktree Path & Branch:** `C:\Works\TSTACK.feat-phase-model-routing` (`feat/phase-model-routing`)
- **Cross-Repo Order/Dependencies:** None
- **Upstream-SHA:** None
- **Baseline:** `PASS` (`skills/tstack/scripts/t-skill-check.ps1`: `0` errors, `0` warnings; `evals/run_evals.py --mode deterministic`: `9/10 PASS` verified live (`SKILL-HYGIENE`, `P0-01`, `P0-HOOKS`, `P0-USAGE`, `P2-01`, `P3-01`, `P3-PACK`, `P3-LEDGER`, `P4-02`), plus `t-spec-lint.ps1` & `t-spec-lint.sh` exit `0` — `P1-02` 9-fixture Git Bash loop skipped due to Windows MSYS2 fork latency ~126s/file)
- **Global Constraints:**
  - `skills/tstack/SKILL.md <= 80` lines; ทุกไฟล์ใน `skills/tstack/references/` คง line limit รายไฟล์และ `< 16,384 B` (`model-routing.md` และ `jev-routing.md` `<= 120` lines)
  - ห้ามมี `model:` ใน YAML frontmatter ของ `skills/*/SKILL.md` ทุกตัว และห้ามแก้ `~/.codex/config.toml` ใน `-ConfigureModels`
  - `t-setup.ps1` เขียน `tstack-models.md` เป็น UTF-8 without BOM; tests ทั้งหมดใช้ `TSTACK_MODELS_FILE` + mock RTK/JEV stubs ห้ามแตะไฟล์จริงหรือยิงเครือข่ายภายนอก
  - AGY hook (`--hook-mode`) เป็น 0-subprocess และ `systemMessage: ""`; `t-usage --phase-summary` เป็น stateless read-only; JEV ปิดเป็น default พร้อม Universal Secret Redaction Guard + `urlparse` + no cross-host redirect

## Review Focus

1. `t-spec-lint -Mode PR|Verify|QA` ใน Phase 4/`AUX` หรือ `t-test` ใน Phase 4 (`-RevertVerify`) -> ห้าม downgrade `current_phase` กลับเป็น `P1`/`P3` หรือนับ visit เพี้ยน *(Task 6)*
2. AGY invocation ที่จบเทิร์นด้วย `0` `tool_calls` ระหว่างรอ async subagent (`child_phase_map` ยังมี token เป็น `0`) -> Subagent-Completion Guard ต้องไม่ปล่อย Gate-Ready ก่อน subagent จบ เพื่อไม่ให้ dedupe บล็อกการ์ดจริง *(Task 7)*
3. ไฟล์จริง `~/.gemini/config/tstack-models.md` บนเครื่องผู้รัน (เช่น `# budget: small`) -> `TSTACK_MODELS_FILE` strict isolation (ห้าม fall-through) ต้องกันไม่ให้ `det_p0_usage`/`det_p0_doctor` แตก *(Tasks 3, 4, 7, 12)*
4. `t-test -UseRtk` ที่รับคำสั่งมี shell metacharacters (`&&`, `||`, `;`, `|`, `>`, `<`, `$(`, `` ` ``, `&`, `\n`, `\r`, `KEY=VAL`), คำสั่งนอก allowlist, ขึ้นต้น `rtk `, ไม่มีไบนารี `rtk`, หรือ `-RevertVerify` -> ต้อง fallback ไป raw command + `Select-ActionableLines` โดยคง exit code เดิม *(Task 5)*
5. `evals/run_evals.py --judge jev` ที่เจอ synthetic secret (`P4-02` `AKIA...`/`.env`), URL ปลอม (`http://localhost.evil.com`, `file://`), cross-host redirect หรือไม่มี `JEV_API_KEY` -> ต้อง redact ทั้ง `state` และ `questions`, ปฏิเสธ scheme/redirect ที่ไม่ปลอดภัย และคืน `CheckResult.jev_advisory.verdict = "SKIPPED"` โดยไม่เปลี่ยนผล `evaluate_agent_response()` *(Task 12)*

---

## Atomic Tasks

- [x] **Task 1: สร้าง on-demand references `model-routing.md` และ `jev-routing.md` (`AC-1`)**
  - `Files:` Create `skills/tstack/references/model-routing.md`, Create `skills/tstack/references/jev-routing.md`
  - `Contract:`
    - `model-routing.md` (`<= 120` lines, `< 16,384 B`): Abstract Tiers (`lite|fast|standard|high|inherit`), Subagent Harness Mapping + Gate `<cue>` (AGY/Claude/Codex + paired `model` & `reasoning_effort` + AGY `standard` boundary), Routing Matrix 16 canonical keys x 4 budgets (`small|medium|large|inherit-parent`), Risk Escalation, Secondary Role Fallbacks, Fallback Chain (รวม `lite`), R2+ / Evidence-Only / Post-Step-3 Re-Audit Cap
    - `jev-routing.md` (`<= 120` lines, `< 16,384 B`): Opt-in guard (`# jev: enabled` / `TSTACK_JEV=on` + `jev-proxy` MCP; CLI `--judge jev`), Universal Secret Redaction Guard (ไฟล์ลับ + regex patterns + `<= 4,000` chars บนทั้ง `state` และ `questions`), 4 scoped uses (`evals --judge jev`, Phase 3 `jev_evaluate` + trivial-diff skip, Phase 1 `jev_evaluate` provisional `0.65` advisory, `/tstack review` `jev_choice` & `/tstack drift` `jev_noul`), และ Hard Boundary (ห้ามแทน Goldfish/Builder/Diff Audit)
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` + ตรวจ `(Get-Content ...).Count -le 120` และ `.Length -lt 16384` ของทั้ง 2 ไฟล์

- [x] **Task 2: ขยาย `t-skill-check.ps1` และ `t-skill-check.sh` สำหรับ Model/JEV invariants (`AC-3`)**
  - `Files:` Modify `skills/tstack/scripts/t-skill-check.ps1`, Modify `skills/tstack/scripts/t-skill-check.sh`
  - `Contract:`
    - ตรวจ YAML frontmatter ทุก `skills/*/SKILL.md`: พบ `^model:\s*` -> hard `[ERROR]` (exit `1`)
    - บังคับว่าต้องมี `references/model-routing.md` และ `references/jev-routing.md` (ขาด -> hard `[ERROR]`), line limit `<= 120` lines, และคงเกณฑ์ byte มาตรฐาน (`> 16,384 B` `[WARN]`, `> 20,480 B` `[ERROR]`)
    - ซิงก์ regex invariants ของ `phase1-req.md`, `phase4-ship.md`, `harness-tools.md`, `phase3-subagent.md` โดยรักษา 6 สตริงที่ `evals/run_evals.py` (`det_skill_hygiene`) ตรวจใน `t-skill-check.sh`
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` และ `python evals/run_evals.py --mode deterministic --scenarios SKILL-HYGIENE --no-report` -> `PASS` (0 errors)

- [x] **Task 3: ปรับ `t-doctor.ps1` และ `t-doctor.sh` ให้ RTK เป็น Recommended, Headroom เป็น Optional และตรวจ `tstack-models.md` v2 (`AC-4`, `AC-7`)**
  - `Files:` Modify `skills/tstack/scripts/t-doctor.ps1`, Modify `skills/tstack/scripts/t-doctor.sh`
  - `Contract:`
    - เพิ่ม `RTK` (`Tier: Recommended`, ค้น `PATH`, `$env:LOCALAPPDATA\Microsoft\WinGet\Links\rtk.exe`, `~/.local/bin`, `~/.cargo/bin`, `/opt/homebrew/bin`, ยืนยันตัวตนด้วย `rtk gain --help` กันชน *Rust Type Kit*)
    - ลด `Headroom` เป็น `Tier: Optional` และยกเว้น `Optional` จากทั้ง `missing` exit code (`t-doctor.ps1` และ `t-doctor.sh` `run_check`) และ `$needsSetup` / `$hasUnconfiguredMcp` / `h_status`
    - รายงาน `jev-proxy` MCP (`Configured (opt-in)` / `Not set (optional)`) และอ่าน `tstack-models.md` ด้วย strict `TSTACK_MODELS_FILE` isolation (ห้าม fall-through), ลบ BOM/`\r`, normalize v1 + อ่าน `# jev:` ได้ทั้ง v1/v2, รายงาน `v2` / `v1 compat` / `WARN (malformed budget/values/keys; ...)` / `Default (medium; ...)`
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P0-01 --no-report` -> ตรวจ `t-doctor.ps1`/`.sh` exit `0` เมื่อไม่มี Headroom และรายงาน `v2`/`v1 compat`/`WARN`/`Default` ถูกต้อง

- [x] **Task 4: ปรับ `t-setup.ps1` และ `t-setup.sh` สำหรับ RTK, Schema v2 และ `-EnableJev`/`-DisableJev` (`AC-4`)**
  - `Files:` Modify `skills/tstack/scripts/t-setup.ps1`, Modify `skills/tstack/scripts/t-setup.sh`
  - `Contract:`
    - รองรับ `-Tools worktrunk,graphify,rtk,headroom,forge,all` (`--tools`); `-All` ติดตั้ง `worktrunk`, `graphify`, `rtk` (Headroom เฉพาะเมื่อระบุชัด); `-LinkPath` รวม `WinGet\Links\rtk.exe`
    - คำสั่งติดตั้ง `rtk`: `winget install --id rtk-ai.rtk -e` / `brew install rtk-ai/tap/rtk` / `cargo install --git https://github.com/rtk-ai/rtk --branch master rtk` (ห้าม `cargo install rtk`), fallback `t-test` line filters
    - เพิ่ม `-ConfigureRtkHook`/`--configure-rtk-hook` (opt-in preview + `rtk init -g` + bypass notice), `-EnableJev`/`--enable-jev` (external API notice; in-place `.bak` patch `# jev: enabled` บน v1/v2 คง budget/overrides หรือสร้าง v2 `medium` 16 keys เมื่อไม่มีไฟล์), `-DisableJev`/`--disable-jev` (`[SKIP]` เมื่อไม่มีไฟล์; ชน `-EnableJev` exit `2`); รวม 3 flags ใน no-flag dry-run guard
    - `-ConfigureModels` เขียน schema v2 16 keys เป็น **UTF-8 without BOM** ลง target ของ `TSTACK_MODELS_FILE` (strict isolation) + `.bak`, คง `# jev: enabled` เดิมเว้นระบุ `-DisableJev`, และไม่แตะ `~/.codex/config.toml`
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P0-01 --no-report` -> ยืนยัน UTF-8 no-BOM, `.bak`, v2 16 keys, `-EnableJev`/`-DisableJev`, `-DryRun` parity ระหว่าง `.ps1` และ `.sh`

- [x] **Task 5: เพิ่ม opt-in `-UseRtk` / `--use-rtk` และ Bypass Guard ใน `t-test.ps1` และ `t-test.sh` (`AC-6`)**
  - `Files:` Modify `skills/tstack/scripts/t-test.ps1`, Modify `skills/tstack/scripts/t-test.sh`
  - `Contract:`
    - เพิ่ม `[switch]$UseRtk` (`t-test.ps1`) และ `--use-rtk` (`t-test.sh`)
    - `Can-WrapWithRtk(cmd)`: ตรวจ word-boundary allowlist `^(pytest|cargo test|go test|npm test|pnpm test|yarn test|dotnet test)(?:\s|$)`, ปฏิเสธคำสั่งที่ขึ้นต้น `rtk ` หรือมี `&&`, `||`, `;`, `|`, `>`, `<`, `$(`, `` ` ``, `&`, `\n`, `\r`, leading `KEY=VAL`, ปิดอัตโนมัติเมื่อ `-RevertVerify` หรือไม่พบ `rtk` ใน `PATH` -> fallback raw + `Select-ActionableLines`
    - คง exit code ของ `-ExpectFail` (`[RED VERIFIED]` / `[RED VIOLATION]`) และ `GREEN` เมื่อห่อผ่าน `rtk`
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P3-01 --no-report` -> ยืนยัน mock `rtk` wrap, exit code preservation, metacharacter bypass, double-wrap bypass และ `-RevertVerify` bypass

- [x] **Task 6: ขยาย `t-usage-core.py` (Part 1) — Model Profile Parser, Phase Attribution, JEV Bucket & Stateless `--phase-summary` (`AC-5`, `AC-7`)**
  - `Files:` Modify `skills/tstack/scripts/t-usage-core.py`
  - `Contract:`
    - `load_model_profile(models_file_override) -> dict`: strict `TSTACK_MODELS_FILE`, ลบ BOM/`\r`, normalize v1 (4 -> 16 keys + อ่าน `# jev:`), partial v2 fallback ราย key ไป `# budget:`, malformed `# budget:` -> `medium`, malformed `# jev:` -> `disabled`
    - `detect_phase_from_tool_call(name, args_str, current_phase)`: ขยาย shell tools จับ `t-spec-lint` -> `P1` เฉพาะเมื่อไม่มี `-Mode PR|Verify|QA` / `--mode pr|verify|qa`, `t-test` -> `P3` เฉพาะเมื่อ `current_phase in ("PRE","P2","P3")`, และอ่าน `references/phase([0-4])-*.md` แบบ read-only (ยกเว้น write/redirect)
    - `sync_claude_children`: จับคู่ `agent-*.jsonl` กับ parent `"Agent"`/`"Task"` `tool_use` phase; unmatched เก็บใน top-level `result["session_subagents"]` (รวมใน `totals`, แสดง footer เมื่อ `count > 0`, ไม่ใส่ใน `phases`)
    - เพิ่ม `phases[pk]["jev"]` และ `totals["jev"]` (`{calls, input, output}`) แยกจาก LLM totals (parse `jev_*` `tool_use_id`/`call_id` fail-open โดยไม่ให้ Claude `tool_result` trigger user phase)
    - เพิ่ม `--phase-summary <P0|P1|P2|P3|P4>` (stateless read-only): `table|md` แสดงการ์ด 2–3 บรรทัด (+ P0–P4 rollup เมื่อ `P4`), `json` คืน `{harness, session_id, target_phase, phase, session_subagents, jev, totals}`, ไม่พบ transcript คืน `tstack usage: unavailable` / `{"status":"unavailable","target_phase":"<PN>"}` (exit `0`; โหมดปกติคง exit `1`)
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P0-USAGE --no-report`

- [x] **Task 7: ขยาย `t-usage-core.py` (Part 2) — AGY `gate` Hook, Model Tip, `t-usage.ps1`/`.sh` & `hooks/agy-usage-summary` (`AC-5`, `AC-7`)**
  - `Files:` Modify `skills/tstack/scripts/t-usage-core.py`, Modify `skills/tstack/scripts/t-usage.ps1`, Modify `skills/tstack/scripts/t-usage.sh`, Modify `hooks/agy-usage-summary`
  - `Contract:`
    - Default `TSTACK_USAGE_HOOK=gate` (`gate|phase|turn|off`) ในทั้ง `t-usage-core.py` และ `hooks/agy-usage-summary`; คง `stderr` ใน `hooks/agy-usage-summary` เมื่อ `TSTACK_USAGE_DEBUG` เป็น `1|true|on` (stdout เป็น valid JSON เสมอ; 0 subprocess)
    - Terminal Gate-Ready signals (`0` `tool_calls`, fallback text keys `content|response|text|message`, file-write allowlist รวม `write_to_file`) + Subagent-Completion Guard + `phase_milestones` reset ตาม `visit` + `.get()`/`.setdefault()` cache backward-compat + `P4` Option 2/3 (`-VerifyOnly` + `Gate 4`/`Integration Menu`) vs `SHIP_FINAL` + unified dedupe `phase-emitted:<phase>@<visit>` + same-turn transition & Gate-Ready ordering (`\n\n`)
    - เพิ่ม `state["last_parent_model"]` (`not is_child`, `isinstance(str)` ก่อน cast) และ `classify_agy_model_tier(name) -> "high" | "unknown"` (`payload.get("modelName")` `"auto"` -> `"unknown"`, fallback `last_parent_model`, negative tokens `flash|mini|lite|haiku|fast|low`); ปิด Model Tip บน `large`/`inherit-parent`/`<explicit-slug>`/`SHIP_FINAL`/`PRE`/`AUX`/`TSTACK_MODEL_ADVISORY=off`, แยก `try/except` fail-open + `TSTACK_USAGE_DEBUG=1`
    - เพิ่ม `-PhaseSummary` ใน `t-usage.ps1` (pass `--phase-summary` เข้า `t-usage-core.py`; `t-usage.sh` pass-through `"$@"`)
  - `Test:` `python evals/run_evals.py --mode deterministic --scenarios P0-USAGE --no-report`

- [x] **Task 8: อัปเดต Skill Entrypoints, `harness-tools.md` และ `phase0-doctor.md` (`AC-2`)**
  - `Files:` Modify `skills/tstack/SKILL.md`, Modify `skills/t-setup/SKILL.md`, Modify `skills/tstack/references/harness-tools.md`, Modify `skills/tstack/references/phase0-doctor.md`
  - `Contract:`
    - `skills/tstack/SKILL.md` (`<= 80` lines): ปรับ metadata/guardrails/Phase 0 ให้ `RTK` เป็น CLI primary และ `Headroom` เป็น optional
    - `skills/t-setup/SKILL.md`: เพิ่ม `rtk`, `-ConfigureRtkHook`, `-EnableJev`, `-DisableJev`, schema v2
    - `harness-tools.md`: ชี้ `references/model-routing.md` (แทนกฎ `R2+ always omit model` เดิมโดยคงชื่อหัวข้อ/invariant ที่ `t-skill-check` ตรวจ) และระบุ Gate `t-usage --harness <claude|codex> --phase-summary`
    - `phase0-doctor.md`: ปรับ RTK เป็น `Recommended`, Headroom เป็น `Optional`, เพิ่ม `t-usage --harness <claude|codex> --phase-summary P0` ท้าย Phase 0 บน Claude/Codex
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` -> 0 errors, 0 warnings, `SKILL.md <= 80` lines

- [x] **Task 9: อัปเดต `phase1-req.md`, `phase1-deep-ideation.md` และ `phase2-plan.md` (`AC-2`)**
  - `Files:` Modify `skills/tstack/references/phase1-req.md`, Modify `skills/tstack/references/phase1-deep-ideation.md`, Modify `skills/tstack/references/phase2-plan.md`
  - `Contract:`
    - `phase1-req.md` (`< 16,384 B`, คง line limit): ย้ายข้อความ model policy เดิมไปชี้ `references/model-routing.md`, เพิ่ม opt-in Pre-Goldfish check (`references/jev-routing.md`), เพิ่ม `Next-Phase Model Hint (budget: <tier>)` และ `t-usage --harness <claude|codex> --phase-summary P1` ใน Gate 1
    - `phase1-deep-ideation.md`: ชี้ `references/model-routing.md` สำหรับ `arena-candidate` และ `arena-judge`
    - `phase2-plan.md`: เพิ่ม `Next-Phase Model Hint (budget: <tier>)` และ `t-usage --harness <claude|codex> --phase-summary P2` ใน Gate 2
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` -> ตรวจ `phase1-req.md < 16,384 B`, 0 errors, 0 warnings

- [x] **Task 10: อัปเดต Phase 3 และ Phase 4 Core References (`AC-2`)**
  - `Files:` Modify `skills/tstack/references/phase3-tdd.md`, Modify `skills/tstack/references/phase3-subagent.md`, Modify `skills/tstack/references/phase4-ship.md`
  - `Contract:`
    - `phase3-tdd.md` & `phase3-subagent.md`: แทนกฎ *"Never omit the model parameter"* ด้วย `references/model-routing.md`, เพิ่ม opt-in Risk/Mechanical routing (`references/jev-routing.md`), opt-in `t-test -UseRtk`, และ Gate 3 Model Hint + `t-usage --harness <claude|codex> --phase-summary P3`
    - `phase4-ship.md` (`< 16,384 B`, คง line limit): ย้ายข้อความ model policy เดิมไปชี้ `references/model-routing.md` และเพิ่ม Gate 4 `t-usage --harness <claude|codex> --phase-summary P4`
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` -> ตรวจ `phase3-tdd.md`, `phase3-subagent.md`, `phase4-ship.md < 16,384 B`, คง line limits, 0 errors, 0 warnings

- [x] **Task 11: อัปเดต Secondary & Aux References (`AC-2`)**
  - `Files:` Modify `skills/tstack/references/test-and-debug.md`, Modify `skills/tstack/references/verify-harness.md`, Modify `skills/tstack/references/pr-feedback.md`, Modify `skills/tstack/references/drift-check.md`
  - `Contract:`
    - `test-and-debug.md`, `verify-harness.md`: ชี้ `references/model-routing.md` สำหรับ secondary roles (`task-implementer-standard` และ source wave `fast`/`lite`)
    - `pr-feedback.md`, `drift-check.md`: เพิ่ม opt-in pointer ไป `references/jev-routing.md` สำหรับ comment triage (`jev_choice`) และ quick drift screen (`jev_noul`)
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1` -> ตรวจทุกไฟล์ `< 16,384 B`, คง line limits, 0 errors, 0 warnings

- [x] **Task 12: เพิ่ม `--judge <none|jev>` และขยาย Deterministic Tests ใน `evals/run_evals.py` (`AC-8`)**
  - `Files:` Modify `evals/run_evals.py`
  - `Contract:`
    - เพิ่ม `jev_advisory: dict[str, Any] | None = None` ใน `CheckResult`, CLI `--judge <none|jev>` (default `none`, `--mode agent` advisory; คู่ `--mode deterministic` เป็น logged no-op), `redact_jev_payload(text)` (Universal Secret Redaction Guard บนทั้ง `state` และ `questions` + `<= 4,000` chars), `validate_jev_url(url)` (`urllib.parse.urlparse` + no cross-host `HTTPRedirectHandler`), และ `evaluate_with_jev(...)` -> `{expected_prob, forbidden_prob, verdict, note}` ลง `evals/results/*.{json,md}`
    - อัปเดต `det_skill_hygiene` (negative test `model:` frontmatter + missing `model-routing.md`/`jev-routing.md`), `det_p0_doctor`/`P0-01` (v2 16 keys + v1 compat + BOM/CRLF + unknown key `WARN` + RTK Recommended / Headroom Optional + `-EnableJev`/`-DisableJev`), `det_p0_usage` (ตั้ง `TSTACK_MODELS_FILE` hermetic ทุก subtest, ทดสอบ `gate` mode, Subagent-Completion Guard, `P4` Option 2/3, `t-spec-lint -Mode PR` non-downgrade, `t-test` P4 non-downgrade, Model Tip + `Pro (Low)`/`proxy`/`large`/`<explicit-slug>`, `--phase-summary` `table|md|json` + missing exit `0`, `session_subagents`, JEV bucket), `det_p3_tdd_gates` (mock `rtk` `-UseRtk` allowlist/metacharacters/double-wrap/`-ExpectFail`/`-RevertVerify`), และ local mock HTTP server test สำหรับ `--judge jev` (redaction + URL guard + threshold + fail-open)
  - `Test:` `python evals/run_evals.py --mode deterministic --no-report` -> `10/10 PASS` (0 SKIP, 0 FAIL)

- [x] **Task 13: อัปเดต `evals/test_scenarios.yaml` และรัน Full Regression Suite (`AC-8`)**
  - `Files:` Modify `evals/test_scenarios.yaml`
  - `Contract:`
    - อัปเดต scenarios `P0-02`, `P0-03` (RTK primary / Headroom optional), `P3-04` (`references/model-routing.md`), `PERF-01`, `PERF-03` (R2+ tier policy ใหม่แทน `omit model` เดิม)
    - รัน full verification ครบทั้ง PowerShell และ Git Bash: `t-skill-check.ps1`, `t-skill-check.sh`, และ `python evals/run_evals.py --mode deterministic --no-report`
  - `Test:` `& .\skills\tstack\scripts\t-skill-check.ps1; bash ./skills/tstack/scripts/t-skill-check.sh; python evals/run_evals.py --mode deterministic --no-report` -> `0` errors และ `100% PASS`

## Rulings Made (Phase 3 Review)
- `Ruling: Declined to judge — Live rtk init -g / real rtk exit code / live JEV API wire contract ([UNVERIFIED])` — คงการทดสอบผ่าน mock stubs + fail-open ใน Phase 3 และตรวจ runtime เท่าที่เครื่องมีใน Phase 4 — Cost if wrong: schema ภายนอกเปลี่ยนจะตกกลับเป็น fail-open โดยไม่บล็อก workflow
- `Ruling: Declined to judge — P1-02 9-fixture Git Bash loop & --mode agent live LLM scenarios` — ยืนยัน `t-spec-lint.ps1` + `t-spec-lint.sh` ตรงตัวและ deterministic 9/9 ชุด (P1-02 Git Bash ใช้ ~126s/ไฟล์จาก MSYS2 fork latency) — Cost if wrong: regression เฉพาะ edge case ของ `t-spec-lint.sh` ไม่ถูกจับในรอบนี้ (แต่เราไม่ได้แก้ `t-spec-lint.sh`)
- `Ruling: Declined to judge — t-setup ไม่รัน rtk gain --help ซ้ำตอน [SKIP] rtk` — ยึดตามสเปกที่ให้ `t-doctor` ตรวจ identity ของ `rtk` เพื่อลด latency และคงความเรียบง่ายของ `t-setup` — Cost if wrong: ผู้ใช้ที่มี *Rust Type Kit* จะเห็นคำเตือนใน `t-doctor` (post-setup re-verify) แทนที่จะเห็นใน Step 1 ของ `t-setup`
- `Ruling: Declined to judge — Markdown wording & internal helper names` — อยู่ในขอบเขต `Left to Builder` ของสเปก — Cost if wrong: ปรับข้อความภายหลังได้โดยไม่กระทบ contract
