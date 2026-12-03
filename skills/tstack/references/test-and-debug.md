# Test Honesty & Deep Debugging Guide (On-Demand)

Load ONLY when writing/changing complex tests or mocks, OR when a bug/test fails `>= 2` times, is flaky/timing-dependent, or spans multiple layers.

## Part A: Test Honesty Rules (Before Writing or Changing Any Test)
1. **Name the Break First:** Before writing assertions, name the exact production bug (wrong branch, missing side effect, broken contract, boundary case) that should fail this test. If only an intentional decision (constant value, wording, private layout) fails it, it is a **change detector**—test the consumer-visible behavior instead.
2. **No Mirror Assertions:** Derive expected values independently as literals or hand-checked fixtures. Never compute `expected` using the production function or helper under test.
3. **Test Your Code, Not the Framework / Source Text:** Assert your boundary contract (route registered, query emitted, exit code, output, side effect). Never grep source text to "test" a script or document—run it on controlled inputs.
4. **Exercise the Real Thing (Mock Discipline):**
   - **Never assert on a mock itself** (`*-mock` test IDs or mock existence). Unmock or delete the assertion.
   - **Mock at the right level:** List the real dependency's side effects; keep side effects the test relies on real and mock only the slow/external I/O boundary beneath them.
   - **Mirror real data completely:** Mock payloads must include all documented fields—partial mocks hide integration bugs.
   - **Keep test-only code out of production:** Cleanup/reset helpers used only by tests belong in test utilities, never on production classes.
   - If mock setup exceeds half the test, switch to an integration test with real components.
5. **The Mutation Check (Before Finishing a Test File):** Mentally mutate production code for each realistic break—(a) wrong constant/argument, (b) wrong branch, (c) missing state/side effect, (d) empty/default return, (e) missing validation for zero/empty/nil/unauthorized/malformed input. If no test fails, the behavior is unprotected or the test is tautological.
6. **Edge-Case Analysis Before Writing Tests:** Before coding assertions (especially when adding coverage to existing/legacy modules), enumerate the 6 edge-case classes: (1) normal paths, (2) boundary values (min/max/zero/off-by-one), (3) empty/null/missing keys, (4) malformed types/encoding, (5) auth/role/tenant boundaries, and (6) error/concurrency/idempotency. For standalone legacy unit-test coverage, use `/tstack qa retrofit` (`references/qa-e2e.md`).
7. **Revert Verification (Opt-In High-Confidence Gate):** For critical bugfixes, PR fix passes, or test-after retrofits where you need mechanical proof that tests fail without the fix, run `scripts/t-test.ps1 -RepoPath <worktree> -Command "<test cmd>" -RevertVerify [-BaseRef <base>]` (or `scripts/t-test.sh --repo <worktree> --cmd "<test cmd>" --revert-verify [--base <base>]`). It verifies current tests pass, reverts ONLY production files inside a **disposable detached temp worktree** (never mutating or stashing your active working tree), confirms tests fail (`PASS [REVERT VERIFIED]`), and cleans up automatically. If tests still pass (`FAIL [REVERT VIOLATION]`), strengthen assertions before committing.

## Part B: 4-Phase Deep Debugging (When Failures Recur or Span Layers)
Complete each phase before moving on—**never propose a fix before Phase 1 completes**. *(For recurring Backend/API regressions, also run the 10-point AI Failure-Pattern Catalog in `references/qa-e2e.md` via `/tstack qa api-regression`.)*

1. **Phase 1 — Root Cause Investigation:**
   - Read full error messages, stack traces, exit codes, and recent `git diff` without skipping lines.
   - **2x Real-Artifact Repro Gate (UI / Flaky / Runtime Bugs):** For UI, async/flaky, or runtime-only bug reports not yet pinned by a deterministic unit test, reproduce the exact symptom **2 consecutive times** on the real artifact (capturing screenshot, trace, or HTTP log evidence) before editing production code. After fixing, verify **2 consecutive clean passes** on the same flow (skip 2x ceremony for deterministic pure-unit bugs already pinned by `-ExpectFail`).
   - **Multi-Component Boundary Instrumentation:** For multi-layer failures (UI -> API -> Service -> DB, or CI -> build -> sign), log inputs/outputs/env at each component boundary, run once, and isolate the exact failing layer before touching logic.
   - **Backward Root-Cause Tracing:** When an error manifests deep in the call stack, trace backward caller-by-caller (`Graphify` callers + stack trace) to where the invalid value originated. Fix at the source, never at the downstream symptom.
2. **Phase 2 — Pattern Analysis:** Find working reference code in the repo, read it completely (do not skim), and list every concrete difference in inputs, state, config, or dependencies.
3. **Phase 3 — Single Hypothesis & Minimal Test:** State one falsifiable hypothesis (`"Root cause is X because Y"`), change one variable at a time, and verify. If disproved, revert and form a new hypothesis—never stack speculative edits.
4. **Phase 4 — Root-Cause Fix & Hardening:**
   - Write a minimal failing reproduction test (`scripts/t-test` with `-ExpectFail`) -> implement one root-cause fix -> verify full suite green.
   - **Defense-in-Depth:** After fixing the source, add validation at key boundaries (entry point, business logic, persistence/guard) so invalid data cannot re-enter silently.
   - **Condition-Based Waiting (Flaky / Async Tests):** Replace arbitrary `sleep` / fixed timeouts with polling a concrete observable condition (with a clear failure timeout message) so tests stop racing.
   - **3-Fix Architecture Escalation:** If **3 fix attempts fail** on the same issue (or each fix breaks a different layer), **STOP**—treat it as an architectural defect and discuss with the user before Attempt #4.

## Part C: Parallel Independent Debugging (`>= 3` Independent Failures)
Use ONLY when **3+ test files or subsystems** fail from **independent root causes** with zero shared mutable state or overlapping edited files. **Do NOT use** when failures are related, require whole-system context, or would cause agents to edit the same files.

1. **Partition Domains:** Group failures by isolated test file/subsystem (confirm no shared files or fixtures).
2. **Dispatch Scoped Agents in Parallel:** Spawn one fresh subagent per independent domain in a single turn (per `references/harness-tools.md` & `references/model-routing.md` `task-implementer-standard`, e.g., Codex `fork_turns: "none"`), giving each: exact failing test names + error output, strict file scope (`Do NOT edit outside <files>`), **`Coordinator-Only External Boundary`** (no `git push`, `t-ship`, external write APIs, `.env`/secret reads, or forge tokens), TDD root-cause requirement, and required summary output (root cause + changes made).
3. **Integrate & Verify Whole Suite:** Review all returned summaries for unexpected file overlap or conflicting assumptions, then run the repo's **full test suite** (`scripts/t-test`) to confirm everything passes together.
