# Phase 4: Runtime Verification, Goldfish Diff Audit & Ship (p-stack + EGM + Superpowers)

## Pre-Condition & Multi-Repo Guard
1. **Repo Scope (`--repo <name[,name2]>`):** Default verifies & ships every affected repo. When `--repo <name>` is passed (e.g., shipping an upstream schema/contract repo before downstream repos are built), scope Gate 3 readiness, Runtime AC checks, Goldfish Diff Audit, `t-ship`, and Gate 4 strictly to the named repo(s)—other affected repos may remain pending.
2. **Verify Gate 3 Readiness:** Locate the Master Spec `docs/designs/<slug>-spec.md` and every in-scope repo's isolated `feat/<slug>` worktree (with `docs/plans/<slug>-plan.md` all `- [x]`). If any task is unchecked or any worktree is missing, stop and complete Phase 3 first.
3. **Stale Downstream Guard Check:** If shipping a downstream repo whose plan header declares `Upstream-SHA: <upstream-repo>@<recorded-sha>` that differs from `<upstream-repo>`'s current `HEAD` SHA, **STOP** and instruct the user to run `/tstack-phase2 <slug> --resync-from <upstream-repo>` first (unless explicitly overridden with `--allow-stale`).
4. **Clean Worktree & Branch Guard:** Confirm each in-scope worktree has a clean `git status` and is checked out on `feat/<slug>`—**never** ship or force-push directly from `main`/`master`.
5. **Cross-Repo Dependency Order:** For multi-repo changes, verify and ship upstream/shared-contract repos before downstream consumer repos.

## Core Principles
1. **Prove It Works (p-stack):** `"It compiles"` and unit tests alone do not prove runtime behavior. Exercise the real artifact against every spec Acceptance Criterion (`AC-1..N`) and capture concrete evidence. If a check cannot run in this environment, mark it `INCONCLUSIVE` with the exact blocker—never fabricate or extrapolate a pass.
2. **Base-Synced & Zero-Secret Gate (Fail-Closed):** Sync `feat/<slug>` with the latest `origin/<base>` before final verification (Claude `/ship` discipline). When `-SyncBase` / `--sync-base` is enabled, `git fetch` failure **fails closed** (stop immediately unless the user explicitly overrides offline with `-SkipFetch` / `--skip-fetch`). Every conflict check, secret diff audit, lint, build, and full test suite must pass fresh on synced `HEAD` before pushing or merging. Never print raw secret values into chat or PR descriptions.
3. **Human Owns Integration & Fail-Closed Draft PR:** Never merge or discard work silently. Present the 3-option Integration Menu by default (skip the menu only if the user explicitly passed `--pr` / `--ship` in `$ARGUMENTS`). Automatically pass `-Draft` / `--draft` to `t-ship` whenever: (a) any repo-scoped AC is `INCONCLUSIVE`, (b) shipping unattended (`--pr` / `--ship` without interactive menu review), or (c) shipping multiple repos in one batch (open all PRs as Draft first so a mid-sequence failure never leaves an orphaned Ready PR; promote to Ready only after every repo in `Merge-Order` succeeds).

## Step 1: Runtime Verification Against Acceptance Criteria (p-stack)
Map every `AC-*` in `docs/designs/<slug>-spec.md` to a real-artifact check matching the change type:
- **CLI / Script:** Run the real command with representative and edge-case inputs; verify exit codes and exact stdout/stderr.
- **API / Backend Service:** Start the local service (or target test environment), call real endpoints (HTTP client / `curl`), verify status codes, payloads, auth boundaries, and side effects, then stop background servers cleanly. For complex API bugfixes, also run `/tstack qa api-regression` (`references/qa-e2e.md`) and `t-test -RevertVerify`.
- **UI / Web App:** If the repo has a `verify-*` skill, load `references/verify-harness.md` (`run` mode: `Doctor -> Drive -> Evidence -> Cleanup` + post-cleanup evidence check, plus Opt-In Visual Parity when pixel-exact equivalence is required). Otherwise drive the changed flow via AGY `browser` subagent or Playwright and capture screenshot/ARIA evidence (note `/tstack verify init` for repeatable proof). For auth/SSO/MFA-gated screens, use the harness Auth Strategy or human-assisted browser login; if blocked, mark `INCONCLUSIVE (VERIFIED-UNREACHABLE: <prerequisite> @ <route>)` (auto-Draft PR—never bypass auth/CAPTCHA or inject state). For UI/visual or flaky runtime bug fixes, confirm **2 consecutive clean passes** and retain before/after evidence paths for Step 2 cross-check.
- **Storage / Migration / Parser:** Execute the real migration/write and read back the persisted record, or replay saved fixture inputs.
- **Distributed / Per-Repo (`--repo`) Multi-Repo Scope:** Verify every repo-scoped criterion (`AC-N [<this-repo>]`) directly against the real artifact. Mark cross-repo `AC-N [E2E]` items as `INCONCLUSIVE (Post-Merge Cross-Repo E2E — requires <other-repos>)` rather than fabricating a pass or blocking an upstream/single-repo PR when all repo-scoped ACs and contract tests pass.

Build a compact **AC Evidence Matrix** (`AC-ID | Check Type | Command / Flow | Observed Result | Verdict`).
- If any AC fails: diagnose via Phase 3 **Systematic Debugging**, fix via **TDD** (`RED -> GREEN -> atomic commit`), and re-run the AC check from scratch.

## Step 2: Zero-Context Goldfish Adversarial Diff Audit (Pre-Ship)
Package each repo's diff via `scripts/t-diff-pack.ps1 -RepoPath <worktree> -BaseRef <base>` (Windows) or `scripts/t-diff-pack.sh --repo <worktree> --base <base>` (Unix), then spawn **1 fresh subagent** per `references/harness-tools.md` **Audit Model Policy** & `references/model-routing.md` (`goldfish-diff-audit`) with **ZERO prior chat history** per repo (e.g., Codex `fork_turns: "none"`)—pass ONLY `references/worker-contract.md`, `docs/designs/<slug>-spec.md`, the diff package path, and Step 1 evidence paths (never chat logs or credentials).
> "Audit `git diff <base>..HEAD` strictly against `<spec-path>` (same language as spec). **Read-Only, No-Subagents & Coordinator-Only External Boundary:** never modify working tree/index/HEAD, spawn subagents, or run `t-ship`/`git push`/external writes. **Spec is a vision document:** judge unstated edge cases by real user/system effect; respect `Left to Builder` unless it contradicts `Author Decision` or causes breakage. Report ONLY concrete findings for: (1) leftover debug logs/instrumentation, (2) hardcoded secrets/credentials, auth boundary leaks, or token/cookie exposure in Step 1 evidence (redact values), (3) spec drift, missing AC/edge-case behavior, or unintended scope creep, and (4) uncalibrated claims between Step 1 evidence and spec ACs (`CALIBRATE`). Include `## Declined to judge` (1 line each, or `None`), then `[Blocker]`/`[Major]`/`[Minor]` bullets with `file:line`, or `APPROVED` if zero Blocker/Major."
- **Token Guard & Cross-Phase Delta Handoff:** Skip code audit only if Phase 3 or an earlier Phase 4 audit returned `APPROVED` on exact `HEAD` + `<base>` merge-base SHA (cite in Gate 4). If `scripts/t-ledger` (`status`) has `Reviewed : <p3-sha>` and `HEAD` advanced via Phase 3's fix pass, run Step 2 R1 as **Cross-Phase Delta Handoff** (`-PrevAuditedRef <p3-sha>`, `P3->P4 delta`, per `references/harness-tools.md`). *(No subagent tool: self-audit, mark `Self-audit (no subagent)`.)*
- **R2 Dispatch Modes & 2-Round Cap (Fail-Closed):** Re-grade findings and adjudicate `Declined to judge`. Cap Step 2 at **2 rounds** per repo (rubrics in `references/harness-tools.md`, R2+ per `references/model-routing.md`): (a) code `[Blocker]`/`[Major]` -> TDD fix (`RED -> GREEN -> atomic commit`) + **R2 Delta** via `-PrevAuditedRef <r1-head-sha>`, (b) `NEEDS_CONTEXT` or rebase -> supply context (`-IncludeAll` / kickoff read-budget override) + **R2 Full**, (c) 0 code `[Blocker]`/`[Major]` with `HEAD == <r1-head-sha>` & clean `git status`, only Step 1 evidence findings -> **Evidence-Only Re-Check**. If `[Blocker]`, `[Major]`, or `NEEDS_CONTEXT` remains after Round 2, **STOP before Step 3/4** (even with `--pr`/`--ship`) and present open findings at Gate 4.

## Step 3: Pre-Ship Base Sync & Deterministic Audit (`t-ship`)
Run `scripts/t-ship.ps1` (Windows) or `scripts/t-ship.sh` (Unix) from the `tstack` skill directory with base sync enabled in verify-only mode for each affected repo:
- Windows: `scripts/t-ship.ps1 -RepoPath <worktree> -SyncBase -VerifyOnly`
- Unix: `scripts/t-ship.sh --repo <worktree> --sync-base --verify-only`

The script deterministically executes in one compressed run:
1. **Branch & Cleanliness Guard:** Rejects `main`/`master`, detached HEAD, or dirty working trees.
2. **Claude-Style Base Sync:** Fetches `origin/<base>`, runs a non-destructive merge conflict check (`git merge-tree`), and merges `origin/<base>` cleanly into `feat/<slug>` (aborting cleanly if conflicts exist).
3. **Secret & Diff Hygiene Audit:** Scans `<base>..HEAD` for private keys, API tokens, credentialed URLs, committed `.env`/key files, accidentally committed `graphify-out/` artifacts, and merge conflict markers.
4. **Quality Gates:** Runs auto-detected (or explicit `-LintCommand` / `-BuildCommand` / `-TestCommand`) **Lint**, **Build**, and **Full Test Suite** on the synced tree.

If any step fails (including base merge conflicts), stop immediately—resolve cleanly in the worktree, re-verify affected runtime ACs, run 1 fail-closed **Post-Step-3 Audit** if code changed (separate from 2-Round Cap; R2+ cap per `references/model-routing.md`; `-BaseRef origin/<base>` + full rubric if `origin/<base>` advanced, else `-PrevAuditedRef <last-audited-sha>` + R2 delta rubric; **STOP before Step 4** on `[Blocker]`/`[Major]`/`NEEDS_CONTEXT`), and re-run `-SyncBase -VerifyOnly` until green.

## Step 4: Integration Menu & Multi-Forge Automated Ship (Superpowers + p-stack)
1. **Detect Environment & Confirm Base Branch:** Check whether the worktree is on a named branch (`feat/<slug>`) or an externally managed **Detached HEAD** (`git branch --show-current` empty), and confirm the fork base (`main`, `master`, or the plan's declared base) before executing.
2. **Present Integration Menu** *(keep as default; skip menu only if the user explicitly passed `--pr` / `--ship`)*:
   - *Named branch (default 3 options):*
     1. **Push & Create Pull/Merge Request (Recommended)**
     2. **Merge Locally to `<base>` & Clean Up**
     3. **Keep Branch & Worktree As-Is**
   - *Detached HEAD / externally managed worktree (2 options — no local merge, leave host workspace in place):*
     1. **Push as New Branch (`git push origin HEAD:refs/heads/feat/<slug>`) & Create Pull/Merge Request** *(or hand off via App UI if sandbox blocks push, per `references/harness-tools.md`)*
     2. **Keep As-Is**
   *(Discard is never offered in the menu; execute only if the user explicitly asks to discard, show branch + commits + worktree path, and require typing the exact word `discard` to confirm before deleting.)*
3. **Execute Selected Option:**
   - **Option 1 — Push & Create PR (Multi-Forge):**
     - Draft a concise **One-Minute PR Briefing** (`<= 40` lines, omit empty sections) in a body file with title `type(scope): subject` and exact headings in order: `## Why`, `## What changed`, `## Scope`, `## Tradeoffs`, `## Blast Radius`, `## Verification` (when `Contract-Rev` or `Merge-Order` exists in the spec/plan header, cite them in `## Scope`; cite the selected approach and secondary operational trade-offs from Spec Section 2 in `## Tradeoffs`). Apply Selective Unslop & Anti-Dump rules: no promotional filler, generic claims, or raw SHA lists/test log dumps (link artifacts instead); ground every count/metric in fresh command output; spell out internal acronyms on first use. Lint the body file via `scripts/t-spec-lint.ps1 <body-path> -Mode PR` (Windows) or `scripts/t-spec-lint.sh <body-path> --mode pr` (Unix) until `PASS` before calling `t-ship`.
     - Run `scripts/t-ship.ps1 -RepoPath <worktree> -BaseBranch <base> -Title "<title>" -BodyFile <body-path> [-Draft]` (or `scripts/t-ship.sh --repo <worktree> --base <base> --title "<title>" --body-file <body-path> [--draft]`; pass `-Draft` / `--draft` whenever any Fail-Closed Draft PR trigger applies or `--draft` was requested, and pass `-Forge` / `--forge` only if self-hosted URL cannot be auto-detected).
     - **Partial-Ship Rollback Hygiene (Multi-Repo):** When shipping multiple repos in `Merge-Order`, if Repo 1 creates a (Draft) PR and a later repo fails pre-ship/push, STOP immediately, record every already-created PR URL in Gate 4 (and `.tstack/<slug>-progress.md` if present), and keep all opened PRs in **Draft** until every repo succeeds.
     - Pushes via `git push -u origin <branch>` (never `--force`) and auto-detects the forge to create (or return existing) PR/MR:
       - **GitHub:** `gh pr create`
       - **GitLab:** `glab mr create`
       - **Azure DevOps:** `az repos pr create`
       - **Bitbucket (Cloud & Server/DC):** `bkt pr create` or REST API (`BITBUCKET_TOKEN`, or `BITBUCKET_USERNAME` + `BITBUCKET_APP_PASSWORD`)
       - *(Fallback: if CLI/token is unavailable, prints the forge PR creation URL without failing after push.)*
     - **Preserve worktree** so PR review feedback can be addressed directly there (use `/tstack review` or `/tstack-phase4 <slug> --feedback` via `references/pr-feedback.md`). Do NOT update `main`'s Graphify graph before the PR is merged (Phase 1 Step 0 auto-refreshes after merge).
   - **Option 2 — Merge Locally & Clean Up:**
     - From main repo root: `git checkout <base>` -> `git pull --ff-only` -> `git merge <branch>` -> re-run full test suite via `scripts/t-test.ps1` / `scripts/t-test.sh`.
     - If merged tests fail: STOP immediately, keep branch and worktree intact, and investigate.
     - Only after merged tests pass: refresh `main`'s AST graph via `scripts/t-graph.ps1 -RepoPath <main-repo>` (Windows) or `scripts/t-graph.sh --repo <main-repo>` (Unix) (pass `-Force` / `--force` if code files were deleted), then remove worktree (`git-wt remove` / `git worktree remove` — never `--force` if untracked files remain; show files and ask first) and delete branch (`git branch -d <branch>`).
   - **Option 3 — Keep As-Is:**
     - Make no push or merge; report preserved branch name(s) and worktree path(s).

## Gate 4: Verified Runtime & Shipped Artifact
Present a concise Gate 4 summary table covering every in-scope repo:
- Repo, Forge, Branch (`feat/<slug>`), Base Branch, Base Sync Status
- Runtime AC Matrix summary (`N/N PASS`, or explicit `INCONCLUSIVE` blockers)
- Goldfish Diff Audit verdict & mode (`R1 full | P3->P4 delta | R2 delta | R2 full | Evidence-Only Re-Check | Post-Step-3 Audit | 2-Round Cap`, plus verified `HEAD` SHA)
- Pre-Ship Audit (`Secrets / Lint / Build / Full Tests`)
- Integration Outcome (Pull/Merge Request URL, Local Merge SHA, or Kept As-Is), Worktree Status, and (on Claude Code/Codex only) `scripts/t-usage --harness <claude|codex> --phase-summary P4`
- *(When `--repo` shipped a subset of affected repos: list remaining unshipped repos and note that if PR review edits upstream contracts, run `/tstack-phase2 <slug> --resync-from <repo>` before implementing/shipping downstream repos.)*

### Red Flags — STOP (Anti-Rationalization)
| Excuse / Thought | Reality |
| :--- | :--- |
| `"Unit tests passed, so runtime AC passes"` | Unit tests do not prove live runtime behavior. Exercise the real artifact or mark `INCONCLUSIVE`. |
| `"Small last-minute tweak—should still pass"` | "Should" is not evidence. Re-run `t-ship -SyncBase -VerifyOnly` and affected ACs on final `HEAD`. |
| `"They obviously want a PR / local merge"` | Integration belongs to the human. Present the menu and wait (unless `--pr` / `--ship` was passed). |
| `"Worktree removal refused—add --force"` | Untracked/uncommitted files exist only there. List them and ask the user first. |
| `"Echo the secret line to explain the failure"` | Never print raw secret values in chat or PR bodies—report `file:line` and rule tag only. |
| `"Repo AC is INCONCLUSIVE, open Ready PR anyway"` | Fail-closed: auto-downgrade to Draft PR (`-Draft` / `--draft`) and record the exact blocker in `## Verification`. |
