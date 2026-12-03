# Phase 3: Disciplined TDD Implementation (Superpowers)

## Pre-Condition & Multi-Repo Worktree Guard
1. **Repo Scope & Staged Execution (`--repo` / `--staged`):**
   - **Default (all affected repos):** Execute every affected repo in `Cross-Repo Order/Dependencies` order.
   - **`--repo <name[,name2]>`:** Restrict Phase 3 execution, full test suite, whole-branch diff review, and Gate 3 strictly to the named repo(s)—leave all other repos' worktrees untouched.
   - **`--staged`:** Execute **one repo at a time** in `Cross-Repo Order/Dependencies` order, stopping at a **Per-Repo Review Checkpoint (Gate 3)** after completing each upstream repo so the user can review/revise it and run `/tstack-phase2 <slug> --resync-from <repo>` before downstream repos begin.
   - **`--subagent` (Optional Scale-Up):** Same-session inline execution is the default (fastest, preserves prompt caching). When `--subagent` is passed—or when a plan exceeds **8 tasks** and risks context compaction—offer/load `references/phase3-subagent.md` for per-task fresh subagent execution + per-task review sharing the exact same ledger.
2. **Locate Plans & Spec + Handoff Guard:** Verify every in-scope repo's isolated `feat/<slug>` worktree has `docs/plans/<slug>-plan.md` and `docs/designs/<slug>-spec.md` (either the Master Spec or the repo's self-contained English Handoff Spec — the binding authority on any conflict). If any worktree or plan is missing, stop and run `/tstack-phase2` first.
   - If `Plan-Status` is `NEEDS_CLARIFICATION` or `BLOCKED_CCR` (any `[OPEN]` `[QUESTION]`/`[CCR]` under `## Dev Review & Comments`), **STOP** and resolve via `/tstack-phase2 <slug> --refine` first.
   - If `Baseline: DEFERRED_TO_DEV` (from central Handoff-Seed), run the repo's full test suite via `scripts/t-test` before Task 1 and update the header to `Baseline: PASS` (or stop and report failures).
3. **Stale Downstream Guard (HARD STOP):** Before executing Task 1 of any downstream repo whose plan header declares `Depends on: <upstream-repo>` or `Upstream-SHA: <upstream-repo>@<recorded-sha>`:
   - Check `<upstream-repo>`'s `feat/<slug>` worktree `git status --porcelain` and `git rev-parse --short HEAD` (`<current-sha>`).
   - If `<upstream-repo>` has uncommitted edits, OR `<current-sha>` differs from `<recorded-sha>` (including when `<recorded-sha>` is `PENDING_UPSTREAM` and `<upstream-repo>` now has commits ahead of `<base>`), **STOP immediately**—do NOT implement against a potentially stale plan.
   - Report the mismatch (`<upstream-repo>: recorded <recorded-sha> vs. current <current-sha>`) and instruct the user to run `/tstack-phase2 <slug> --resync-from <upstream-repo>` first (skip only if the user explicitly passes `--allow-stale` confirming the upstream change has zero contract impact).
4. **Branch Isolation & Coordinator-Only External Boundary (Fail-Closed):** Confirm all edits, test runs, and commits target each in-scope repo's isolated `feat/<slug>` worktree—**never** modify `main` or `master`. Any spawned subagent (implementer, debugger, or reviewer) is strictly barred from running `t-ship`, `git push`, opening/commenting on PRs/Issues, calling external write APIs, or reading `.env`/credential files; never pass forge/API tokens (`GH_TOKEN`, `BITBUCKET_TOKEN`, etc.) into subagent prompts. Only the main coordinator executes external writes or shipping.
5. **Multi-Repo Order & Compaction-Safe Resume:** Respect `Cross-Repo Order/Dependencies` from the plan headers (build shared contracts/upstream repos before consumers). Check `- [x]` checkboxes, `git log`, and the shared progress ledger via `scripts/t-ledger.ps1 -Action status -PlanFile docs/plans/<slug>-plan.md -RepoPath <worktree>` (or `scripts/t-ledger.sh --action status --plan docs/plans/<slug>-plan.md --repo <worktree>`)—skip already-completed tasks whose commits exist; never re-implement them after compaction or when switching between inline and `--subagent` mode.

## The Three Iron Laws
1. **Iron Law of TDD:** `NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST`. If production code was written before a failing test, delete it and implement fresh from the test.
2. **Iron Law of Evidence:** `NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE`. Run the exact test command after the final edit and read its output before claiming pass or done. Never write `"should pass"` or rely on earlier runs.
3. **Iron Law of Root Cause (Systematic Debugging):** `NO FIXES WITHOUT ROOT CAUSE INVESTIGATION FIRST`. On any unexpected failure, read the full error, trace data flow via Graphify, form one hypothesis, and make one minimal fix. Never patch symptoms or weaken assertions to make a test pass. If **3 fix attempts fail** on the same issue, STOP and escalate the architectural mismatch to the user.

## Step 1: Same-Session Continuous Execution Loop
Before Task 1, run a quick **Pre-Flight Interface Conflict Scan**: inspect every pair of tasks sharing a file or `Contract:` (`Produces` vs. `Consumes`) and resolve any mismatch against `docs/designs/<slug>-spec.md` with a recorded `Ruling:` before writing code.
Execute all unchecked tasks in `docs/plans/<slug>-plan.md` sequentially in this **same session** (preserving prompt/implicit caching; no per-task implementer subagents). Do NOT pause between tasks to ask `"should I continue?"`.

For each `- [ ] Task N`:
1. **Graphify-First Context:** Query **Graphify** MCP/CLI for exact symbol definitions, types, and callers referenced by the task's `Files:` and `Contract:`. Read only targeted line ranges—never dump unrelated full files.
2. **RED — Write Failing Test:** Write minimal, behavior-focused unit test(s) for the task's `Contract:` and edge cases. Name the exact production break each test catches, derive expected values independently (no mirror assertions), and test real behavior (mock only unavoidable external boundaries with complete real shapes). Load `references/test-and-debug.md` on-demand when writing complex mocks/tests or when a failure recurs `>= 2` times / is flaky / spans multiple layers.
3. **Verify RED (Mandatory):** Run the task's exact `Test:` command using `scripts/t-test.ps1` (Windows) or `scripts/t-test.sh` (Unix) from the `tstack` skill directory with `-ExpectFail` / `--expect-fail`:
   - Windows: `scripts/t-test.ps1 -RepoPath <worktree> -Command "<task test cmd>" -ExpectFail [-UseRtk]`
   - Unix: `scripts/t-test.sh --repo <worktree> --cmd "<task test cmd>" --expect-fail [--use-rtk]`
   - *(Opt-in `-UseRtk`/`--use-rtk` wraps supported runners safely and bypasses metacharacters/`-RevertVerify` automatically.)*
   - Confirm failure is due to the **missing feature/behavior**, NOT syntax, import, or typo errors. If the test passes immediately (`[RED VIOLATION]`), fix the test before writing production code.
4. **GREEN — Minimal Production Code:** Write the simplest production code that satisfies the failing test and `Contract:`. Enforce strict YAGNI—no unrequested features, abstractions, or drive-by refactors.
5. **Verify GREEN (Mandatory):** Run the task's exact `Test:` command via `scripts/t-test.ps1` / `scripts/t-test.sh` (without `-ExpectFail`). Confirm `0` failures and clean output. If it fails, fix production code (not the test) using Systematic Debugging.
6. **REFACTOR (Green-Only):** Clean up duplication or naming while keeping behavior unchanged, then re-run `scripts/t-test` to confirm green.
7. **Rulings vs. Stops:**
   - *Plan defect / minor ambiguity / `Left to Builder`:* Resolve against `docs/designs/<slug>-spec.md` (items explicitly marked `Left to Builder` are autonomous decisions), append a 1-line `Ruling: <decision> — <why> — <cost if wrong>` under the task in `docs/plans/<slug>-plan.md`, and continue.
   - *Stop and ask ONLY for:* destructive/irreversible actions, reversing an explicit `Author Decision` in the spec, security/auth boundary changes absent from the spec, **Frozen Cross-Repo Contract (`Contract-Rev`) changes** (log `[CCR] [OPEN]` in `docs/plans/<slug>-plan.md` and STOP for Master Spec sync—never alter via `Ruling:`), external side effects outside the worktree, or 3+ failed debugging attempts.
8. **Atomic Commit & Progress Update:** Mark `- [x] Task N` in that repo's `docs/plans/<slug>-plan.md`, record completion in the shared ledger (`scripts/t-ledger` `-Action done` / `--action done`), and commit only this task's scoped changes inside that repo's worktree (`feat(<slug>): <concise task title>` or the repo's commit convention—mechanism-specific, zero AI slop/filler).

## Step 2: Full-Suite Verification & Fresh Whole-Branch Review
1. **Full Test Suite (Every Affected Repo):** A passing single-task filter is NOT a green suite. After all tasks in a repo are `- [x]`, run the repo's **full** test suite (and build/typecheck if applicable) with compressed output:
   - Windows: `scripts/t-test.ps1 -RepoPath <worktree>`
   - Unix: `scripts/t-test.sh --repo <worktree>`
   - Report any failing test by name; never omit or ignore a red test. For high-risk bugfixes or review fix passes, optionally run `scripts/t-test -RevertVerify` (`--revert-verify`) to prove regression tests fail when production edits are reverted in a disposable worktree.
2. **Zero-Context Whole-Branch Diff Review (1 Fresh Subagent):**
   First package each affected repo's diff to a git-ignored file via `scripts/t-diff-pack.ps1 -RepoPath <worktree> -BaseRef <base>` (Windows) or `scripts/t-diff-pack.sh --repo <worktree> --base <base>` (Unix)—never use `HEAD~1`, and never paste raw diffs into this session. Spawn **1 fresh subagent** per `references/harness-tools.md` **Audit Model Policy** & `references/model-routing.md` (`final-review`, R2+ cap) with **ZERO prior chat history** (e.g., Codex `fork_turns: "none"`) passing ONLY: `references/worker-contract.md`, `<spec-path>`, each repo's `<plan-path>` (including `## Review Focus` and any `Ruling:` lines), and the printed diff package file path(s).
   > "Audit the branch diff strictly against `<spec-path>` and `<plan-path>` (including every `## Review Focus` item). **Read-Only & No-Subagents:** do NOT modify the working tree/index/HEAD and do NOT spawn subagents. **Spec is a vision document:** for behavior the spec is silent on, judge by what a reasonable user expects and grade by real user/system effect (do not downgrade real breakage to `[Minor]` solely because the spec omitted the trigger); respect items marked `Left to Builder` unless they violate an `Author Decision` or cause real user/system breakage. Check: (1) Spec/AC, `Review Focus`, and edge-case coverage, (2) cross-repo contract alignment, (3) security/concurrency/error-handling flaws, (4) test honesty (real behavior vs. mock-testing or weakened assertions), (5) Rulings made, and (6) YAGNI / unrequested scope creep. Before your verdict, include a **`## Declined to judge`** section listing every behavior you considered and set aside as out-of-scope (1 line each, or `None`) so nothing is dropped silently. Output a bullet list tagged `[Blocker]`, `[Major]`, or `[Minor]` with `file:line` references. If zero Blocker/Major exist, output `APPROVED`."
   *(If no subagent tool is available, run this audit as a separate self-review pass and mark `Self-review (no subagent)` in Gate 3.)*
3. **Single Fix Pass (No Second Review Loop):**
   - Re-grade every finding by real user/system effect (not by spec silence), and rule on every **`Declined to judge`** line (either promote into the fix pass or record a `Ruling: <item> — <why it stands> — <cost if wrong>`).
   - Fix all valid `[Blocker]` / `[Major]` findings in **ONE** TDD pass: reproducing failing test (`-ExpectFail`) -> minimal fix -> full suite green -> atomic commit.
   - **Cross-Phase Delta Handoff:** Record the Phase 3 reviewed SHA (the commit audited in Step 2.2) in the ledger via `scripts/t-ledger.ps1 -Action review -PlanFile docs/plans/<slug>-plan.md -RepoPath <worktree> -BaseSha <reviewed-sha> -Summary "<APPROVED|CHANGES_FIXED>" [-Note "<findings>"]` (or `.sh --action review --base <reviewed-sha>`) so Phase 4 can run `P3->P4 delta` instead of re-auditing the whole branch.
   - Record any declined finding as a `Ruling:` (with cost if wrong) and list `[Minor]` items as deferred—never expand scope on polish.

## Gate 3: Clean Commits & 100% Passing Unit Tests
- Present a concise Gate 3 summary table covering every in-scope repo (when `--repo` or `--staged` is active, list both completed repo(s) with `HEAD` SHA and remaining pending repos):
  - Repo, Branch (`feat/<slug>`), Worktree path, Tasks (`N/N`), Commit range (`<base7>..<head7>`)
  - Full test suite command & fresh result (`PASS`, 0 failures)
  - Final Review outcome, **Rulings made** (with cost if wrong), **Deferred Minors**, 1-line `Next-Phase Model Hint (budget: <tier>)` per `references/model-routing.md`, and (on Claude Code/Codex only) `scripts/t-usage --harness <claude|codex> --phase-summary P3`
- **Per-Repo Review Checkpoint (`--repo` / `--staged` when downstream repos remain):** Pause for human review of the completed upstream repo(s). Note clear next steps: (1) request revisions in this repo first if needed, (2) if revisions changed schemas/contracts, run `/tstack-phase2 <slug> --resync-from <repo>` to update Master Spec + downstream plans, (3) continue downstream via `/tstack-phase3 <slug> [--staged|--repo <next>]`, or (4) ship this repo early via `/tstack-phase4 <slug> --repo <repo>`.
- **Full Gate 3:** Stop and request confirmation to proceed to **Phase 4 (Runtime Verification & Ship)**. Do NOT push branches, merge, or open PRs in Phase 3.

### Red Flags — STOP (Anti-Rationalization)
| Excuse / Thought | Reality |
| :--- | :--- |
| `"Code is trivial—write test after"` | Tests written after prove nothing. Delete premature code and run `-ExpectFail` RED first. |
| `"Keep pre-written code as reference"` | Adapting it is test-after. Delete means delete; implement fresh from the failing test. |
| `"One more quick fix" (after 2+ fails)` | 3+ failed fixes signal an architectural flaw. Load `references/test-and-debug.md` / escalate to user. |
| `"Reviewer called it Minor, skip it"` | Reviewers often downgrade unstated spec gaps. Re-grade by real user effect before gating. |
| `"Fix is obvious—skip reproducing test"` | A fix without a failing test first is unverified. Every fix pass is RED -> GREEN -> full suite. |
