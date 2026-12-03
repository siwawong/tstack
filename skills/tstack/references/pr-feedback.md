# Post-PR Review Feedback Protocol (On-Demand)

Load ONLY when addressing PR/MR review comments in a preserved `feat/<slug>` worktree (via `/tstack review [args]` or `/tstack-phase4 <slug> --feedback`).

## Core Principle
Code review requires **technical verification, not performative agreement**. Verify every suggestion against the real codebase (`Graphify`), spec, and tests before editing a single line.

## 6-Step Response Pattern
1. **READ:** Read every review comment completely before acting or replying. *(If `# jev: enabled`, optionally batch-triage redacted comments via `jev_choice` per `references/jev-routing.md` to prioritize verification order.)*
2. **CLARIFY FIRST:** If ANY item in a multi-item batch is unclear or contradictory, **STOP** and ask for clarification on the unclear items before implementing partial changes (related items often change the design).
3. **VERIFY AGAINST CODEBASE:** Check each suggestion via `Graphify` / targeted reads against:
   - Actual behavior and existing callers/tests (does it break existing functionality or platform compatibility?)
   - `docs/designs/<slug>-spec.md` (does it contradict approved scope or prior author decisions?)
   - **YAGNI Check:** If a reviewer asks to "implement properly" or add configurability/endpoints, check actual codebase usage first. If unused, push back or ask whether to remove it (YAGNI).
   - **Frozen Cross-Repo Contract Guard (`Distributed` Mode):** If a PR comment requests changing a `[FROZEN Contract-Rev]` interface, **NEVER** alter it unilaterally—log `- [CCR] [OPEN]` in `docs/plans/<slug>-plan.md` and stop for Master Spec sync across all affected repos.
4. **RESPOND WITHOUT FLATTERY:**
   - **Forbidden:** `"You're absolutely right!"`, `"Great point!"`, `"Excellent feedback!"`, `"Thanks for catching that!"`, or blind `"Let me implement that now"` before checking.
   - **Correct feedback:** State the technical fix plainly (`"Fixed in <file>:<line> — <what changed>."`) or start fixing directly.
   - **Questionable / wrong feedback:** Push back factually with code/test/spec evidence (no defensiveness). If you pushed back and were later proven wrong, acknowledge factually in 1 line (`"Verified — you were right because <reason>. Fixing now."`) without long apologies.
5. **IMPLEMENT IN ORDER (STRICT TDD):**
   - Apply verified items one at a time in order: **(a) Blocking (bugs/security/contract breaks) -> (b) Simple (typos/imports) -> (c) Complex (logic/refactor)**.
   - For every behavioral fix, run `scripts/t-test` (`-ExpectFail` RED -> minimal fix -> GREEN -> full suite) and commit atomically inside the `feat/<slug>` worktree.
6. **VERIFY, PUSH & REPLY INLINE:**
   - Re-run affected runtime ACs and `scripts/t-ship.ps1 -RepoPath <worktree> -SyncBase -VerifyOnly` (or `.sh`) before pushing (`git push`, never `--force`).
   - When replying to inline PR comments, reply inside the specific comment thread (e.g., GitHub: `gh api repos/{owner}/{repo}/pulls/{pr}/comments/{id}/replies`, or the forge's inline reply API/UI)—never dump all replies as one detached top-level comment.
