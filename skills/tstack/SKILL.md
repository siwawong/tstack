---
name: tstack
description: Use when starting or orchestrating a feature, bugfix, cross-repo change, or environment pre-flight under the tstack SDLC workflow, or when the user invokes /tstack or asks for tstack help.
metadata:
  compatibility: Requires git, Worktrunk (git-wt / wt), Graphify, RTK (optional Headroom/JEV), and forge CLI/token (gh, glab, az, or bkt/BITBUCKET_TOKEN).
---

<SUBAGENT-STOP>
If you were dispatched as a subagent (Goldfish Critic, Builder Check, Implementer, Debugger, Diff Reviewer), ignore this orchestrator skill and follow `references/worker-contract.md` plus your kickoff prompt.
</SUBAGENT-STOP>

# tstack: Token-Optimized E2E SDLC Orchestrator

Execute phases strictly in sequence. Load ONLY the active phase reference file (`references/phase*.md`) when entering that phase—never load all files upfront.

## Command Routing & Task-Type Fast-Track
- `/tstack [--en|--th|--vi]` *(no args / language flag only)* or `/tstack help [--handoff|--refine|--staged|--resync-from] [--en|--th|--vi]` → Load `references/help-guide.md` for a state-aware Command Menu, active-state hint, and troubleshooting table in the selected language, and stop—do NOT load `references/phase*.md` or modify files.
- `/tstack doctor [--en|--th|--vi]` → Execute **Phase 0 (Environment Doctor)** (read-only check + opt-in remediation menu).
- `/t-setup [flags]` or `/tstack setup [flags]` → Execute **Phase 0 Opt-In Setup** via `scripts/t-setup.ps1` (or `.sh`) after confirming scope with the user.
- `/tstack phase <N> [args] [--en|--th|--vi]` → Jump directly to **Phase N**'s reference protocol (Phase 1: `--reframe`, `--arena`; Phase 2: `--handoff`, `--refine`, `--resync-from <repo>`; Phase 3: `--repo <name>`, `--staged`, `--subagent`; Phase 4: `--repo <name>`, `--feedback`).
- `/tstack review [slug|comments] [--en|--th|--vi]` → Load `references/pr-feedback.md` to verify and address PR/MR review comments in the preserved `feat/<slug>` worktree with strict TDD and technical pushback.
- `/tstack diagnose [session-id|path|symptom] [--en|--th|--vi]` → Load `references/diagnose-session.md` for read-only, `path:line` evidence-based post-mortem analysis of a failed `tstack` session (and optional eval conversion).
- `/tstack usage [session-id|path] [--json] [--en|--th|--vi]` → Run read-only `scripts/t-usage.ps1` (or `scripts/t-usage.sh`) to report per-phase token usage (Phase 0–4 + child subagents, optional `--pricing <json>`).
- `/tstack drift [path|slug] [--en|--th|--vi]` → Load `references/drift-check.md` for read-only, Graphify-backed 2-way drift detection between `docs/designs/` (or module contract `README.md`) and live code.
- `/tstack verify [init|maintain|run <target>] [--en|--th|--vi]` → Load `references/verify-harness.md` to generate, maintain, or run a project-local `verify-<app>` harness (including auth-gated UI proof & feature map).
- `/tstack qa [retrofit|api-regression|e2e-review|plan <target>] [--en|--th|--vi]` → Load `references/qa-e2e.md` for legacy unit-test retrofit, API AI-regression sandbox audit, Playwright/Cypress 24 anti-pattern review, or ISTQB QA test planning.
- `/tstack <requirement> [--en|--th|--vi]` → Route by task type after Phase 0 (if not yet verified/skipped this session):
  - **Feature / Multi-Repo:** Full Phase 1 → 4 sequence (load `references/multi-repo.md` when `> 1` repo or `--handoff`/`--refine`/`--staged`/`--resync-from` is used).
  - **Bugfix with Clear Repro:** Short Spec (`<= 60` lines) via Phase 1 Fast-Path Sizing, or jump directly to Phase 2/3 TDD + `references/test-and-debug.md` after user confirms scope.
  - **Investigate / Read-Only:** Graphify-First recon + `path:line` evidence answer only—do NOT create worktrees or edit files.

### Language Options (`--en` Default | `--th` | `--vi`)
- **Default:** **English** (`--en` / `--lang en`). Pass **`--th`** (`--lang th`) for **ภาษาไทย** or **`--vi`** (`--lang vi`) for **Tiếng Việt** on any `/tstack*` command. Always keep CLI commands, flags, file paths, branch names, code identifiers, exact H2 spec headings, and tags (`AC-1`, `[FROZEN]`, `[LOCAL-ADJUST]`, `[QUESTION]`, `[CCR]`) verbatim in English; committed distributed handoff specs & plans stay English.

## Precedence, Autonomy & Global Guardrails
1. **Precedence & Autonomy:** User instructions (`GEMINI.md`, `AGENTS.md`, `CLAUDE.md`, direct requests) override this skill. Proceed autonomously on reversible work (`"Rulings, not stalls"`), **always pause** for irreversible actions (force-push shared branch, deploy, data deletion, Frozen Contract edits), and practice candor over sycophancy (`"No is an acceptable answer"`).
2. **Graphify-First Exploration & Zero-Token AST Sync:** Sync AST graph via `scripts/t-graph.ps1` (or `.sh`) before Phase 1 recon and after Phase 4 local merge. Query Graphify instead of broad `grep` or full-file reads; read only targeted line ranges.
3. **RTK CLI Compression, Optional Headroom & Worktrunk Isolation:** Compress CLI/test outputs via **RTK** (bypass machine-parsed `tstack` scripts/`--json`) or script filters (Headroom is optional for non-CLI/CCR payloads). Never modify `main`/`master` directly—isolate work via Worktrunk (`git-wt` / `wt`).
4. **Artifact-Only Handoff (Context Firewall) & Worker Contract:** Pass state across gates strictly via compact Markdown artifacts (`docs/designs/<slug>-spec.md`, `docs/plans/<slug>-plan.md`). Every spawned subagent MUST follow `references/worker-contract.md` and `references/harness-tools.md` (AGY Desktop/CLI, Claude Code, Codex `fork_turns: "none"`).
5. **Disk-State Recovery (AGY / Claude / Codex):** On session resume or post-compaction (automatically surfaced by hooks on AGY/Claude; checked explicitly on Codex), inspect `.tstack/*-progress.md` via `scripts/t-ledger` and any active `feat/*` worktree or `Status: DRAFT_PENDING_GATE1` spec before acting. Never re-run completed ledger tasks or bypass Gate 1.

---

## 4-Phase State Machine (+ Pre-Flight Doctor)

### Phase 0: Environment Doctor & Opt-In Setup (Pre-Flight)
- **Trigger:** Automatically before Phase 1 (first run in session) or explicitly via `/tstack doctor` / `/tstack setup`.
- **Load:** `references/phase0-doctor.md`
- **Action:** Run read-only `scripts/t-doctor.ps1` (or `.sh`) to verify `git`, `git-wt`/`wt`, `graphify`, `rtk` (optional `headroom`/`jev-proxy`), AGY plugin hooks, Codex `multi_agent`, project test runner, Forge CLI/auth, MCP configs, and Graphify freshness. Present the 3-option Opt-In Consent Menu (never install or mutate silently).

### Phase 1: Brainstorming, Spec & Automated Audit (EGM + Superpowers + p-stack)
- **Load:** `references/phase1-req.md` *(plus `references/phase1-deep-ideation.md` ONLY when `--reframe` / `--arena` or novel/contested architecture)*
- **Action:** Sync AST graph via `scripts/t-graph`, run Graphify-First recon, conduct adaptive non-sycophantic discovery + 2–3 Approaches, draft `docs/designs/<slug>-spec.md` using Technical Writing + Unslop rules, run `scripts/t-spec-lint`, and audit via zero-context **Goldfish Critic + Builder Check** subagents until clean.
- **Gate 1:** Approved `docs/designs/<slug>-spec.md` (HARD GATE—no worktree or code before approval).

### Phase 2: Worktree Isolation, Distributed Handoff & Atomic Plan (Superpowers + Worktrunk)
- **Load:** `references/phase2-plan.md` *(plus `references/multi-repo.md` when multi-repo)*
- **Action:** Run `scripts/t-init.ps1 <slug>` (or `.sh`) to isolate/track `feat/<slug>` and verify baseline tests, then write/sync `docs/plans/<slug>-plan.md` (`Standard`, `--handoff`, `--refine`, or `--resync-from <repo>`).
- **Gate 2:** Active Worktrunk branch + reviewed/seeded/resynced `docs/plans/<slug>-plan.md`.

### Phase 3: Disciplined TDD Implementation (Superpowers)
- **Load:** `references/phase3-tdd.md` *(plus `references/phase3-subagent.md` when `--subagent`)*
- **Action:** Check **Stale Downstream Guard** (`Upstream-SHA`), execute tasks in `docs/plans/<slug>-plan.md` in this **same session** enforcing strict **Red-Green-Refactor** via `scripts/t-test` (`-ExpectFail` RED -> minimal code -> GREEN -> full suite) + shared `scripts/t-ledger`, then run **1 fresh zero-context whole-branch diff review**.
- **Gate 3:** Clean commits + 100% passing full unit tests + clean final review (full or per-repo checkpoint).

### Phase 4: Runtime Verification, Goldfish Diff Audit & Ship (p-stack + EGM + Superpowers)
- **Load:** `references/phase4-ship.md`
- **Action:** Verify real runtime behavior (**Prove It Works**: CLI/API/Browser/Storage) against `AC-*`, run **Zero-Context Goldfish Adversarial Diff Audit** (same-SHA token guard), then execute `scripts/t-ship` for `origin/<base>` sync, secret/`graphify-out/` hygiene, lint, build, full tests, and the Integration Menu (GitHub/GitLab/Azure DevOps/Bitbucket PR, local merge + `scripts/t-graph` refresh, or keep as-is).
- **Gate 4:** Verified runtime AC evidence + Goldfish diff audit + synced pre-ship audit + PR/MR URL or integration outcome.
