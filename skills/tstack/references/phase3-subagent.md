# Phase 3 Subagent-Driven Mode (`--subagent`, On-Demand)

Load ONLY when `/tstack-phase3 <slug> --subagent` is invoked, or when an approved plan has **> 8 tasks** and the user chooses per-task subagent isolation to avoid context compaction. Always pair with `references/harness-tools.md` (especially Codex `fork_turns: "none"` + explicit `model` & `reasoning_effort`).

## 1. Shared Persistent Ledger (Inline ↔ `--subagent` Compaction-Safe)
- Both Inline mode and `--subagent` mode share the same git-ignored ledger at `.tstack/<slug>-progress.md` managed via `scripts/t-ledger.ps1` (Windows) or `scripts/t-ledger.sh` (Unix).
- **Before Task 1:** Run `scripts/t-ledger.ps1 -Action status -PlanFile docs/plans/<slug>-plan.md -RepoPath <worktree>` (or `.sh --action status`). Any task recorded as `Task <N>: complete` (with matching commits in `git log`) is **DONE**—never re-dispatch it after compaction. Initialize via `-Action init` if absent.
- Run the Phase 3 **Pre-Flight Interface Conflict Scan** once before Task 1 and record any pre-flight rulings via `scripts/t-ledger -Action ruling`.

## 2. Model Selection Tiers (Audit Model Policy & Implementer Tiers)
Select all implementer, review, and escalation tiers strictly from `references/model-routing.md` and `references/harness-tools.md` **Audit Model Policy** (never hardcode slugs; follow the R2+ Re-Audit Cap and Codex paired `model` + `reasoning_effort` rule):
- **Mechanical 1–2 file task** (`task-implementer-mechanical`): `fast` on `medium`, `lite` on `small`, `standard` on `large`.
- **Multi-file integration / debugging task** (`task-implementer-standard`): `standard` on `medium`/`large`, `fast` on `small`.
- **Task review & scoped re-review** (`task-review`): `fast` on `medium`, `lite` on `small`, `standard` on `large`; escalate `+1` tier when diff touches auth/security, concurrency/locking, or DB schema/migration (optionally assisted by opt-in `jev_evaluate` per `references/jev-routing.md` when not already deterministically matched). Scoped `R2+` re-review follows the **R2+ Re-Audit Cap**.
- **Fix-loop escalation (rounds 4–5):** `fix-escalation` (`high` on `medium`/`large`, `standard` on `small`); **Final Whole-Branch Review:** `final-review` per `references/model-routing.md`.

## 3. Per-Task Dispatch, Review & Bounded Fix Loop
Never dispatch two implementers in parallel on the same repo (merge conflicts). Never paste accumulated prior-task history into a dispatch prompt.

For each unchecked `- [ ] Task N`:
1. **Record `BASE`:** Capture `BASE=$(git rev-parse HEAD)` inside `<worktree>` before dispatching (never use `HEAD~1`).
2. **Dispatch Fresh Implementer (Zero Session History):** Pass ONLY: (a) first line `"Read <tstack-root>/references/worker-contract.md before acting."` + 1-line project fit, (b) this single task's text (`Files:`, `Contract:`, `Test:`) + Global Constraints + relevant prior `Ruling:` lines, (c) strict TDD Iron Laws (`scripts/t-test` `-ExpectFail` RED -> minimal GREEN -> commit), (d) **`No-Subagents Contract` & `Coordinator-Only External Boundary`** (per `worker-contract.md`—never spawn subagents, never run `t-ship`/`git push`/external writes, never read `.env`/secrets, never pass forge/API tokens), and (e) report file path `.tstack/task-N-report.md` (implementer writes full test evidence there and returns only status `DONE | DONE_WITH_CONCERNS | NEEDS_CONTEXT | BLOCKED`, commit SHAs, 1-line test summary, and concerns).
3. **Package Diff & Dispatch Task Reviewer:** On `DONE`, run `scripts/t-diff-pack.ps1 -RepoPath <worktree> -BaseRef <BASE>` (or `.sh`) and pass ONLY `references/worker-contract.md`, the printed diff package path, task requirements, `.tstack/task-N-report.md`, and Global Constraints to a fresh **Read-Only & No-Subagents** reviewer checking both **Spec Compliance** and **Task Quality** (with `Spec is a vision document` + `Declined to judge`).
4. **Bounded Fix Loop (Max 5 Rounds):** Trigger ONLY on spec ❌ or valid `[Blocker]`/`[Major]` findings (record `[Minor]` immediately via `scripts/t-ledger -Action minor`—minors never enter the loop):
   - **Rounds 1–3:** Resume the original implementer with findings verbatim; verify covering test evidence in `.tstack/task-N-report.md`.
   - **Rounds 4–5:** Escalate to a **fresh implementer on a higher-tier model** reading `.tstack/task-N-report.md` for what was tried.
   - **Scoped Re-Review:** Package `FIX_BASE..HEAD` via `scripts/t-diff-pack` and verify each finding `ADDRESSED | NOT ADDRESSED` plus new breakage in the fix diff only.
   - **Breaker at Round 5:** Stop dispatching; adjudicate remaining findings with `scripts/t-ledger -Action ruling` (park non-load-bearing issues for Final Review, or rule on load-bearing contract fixes). Never fix findings inline in the controller session.
5. **Complete Task:** Once review is clean (or adjudicated at cap), mark `- [x] Task N` in `docs/plans/<slug>-plan.md` and record completion via `scripts/t-ledger -Action done -TaskNumber N -BaseSha <BASE> -Summary "<test summary>"`.

## 4. Final Review, Exhaustive Rulings & Ledger Cleanup
- Run the repo's full test suite (`scripts/t-test`), package `<merge-base>..HEAD` via `scripts/t-diff-pack`, and dispatch **1 Final Whole-Branch Review** per `references/harness-tools.md` **Audit Model Policy** (passing `## Review Focus` + all ledger `Ruling:` and `minor (deferred)` lines).
- Handle final findings in **ONE** fix wave (1 fix subagent with the complete findings list, never 1 fixer per finding) + 1 scoped re-review.
- Before cleanup, collect **every** `Ruling:` (under **Rulings I made**, with cost if wrong) and every `minor (deferred)` line into Gate 3. Only after Gate 3 is clean, remove the ledger via `scripts/t-ledger -Action clean`.
