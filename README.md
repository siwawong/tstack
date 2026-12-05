# t-stack

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Platforms](https://img.shields.io/badge/Platforms-AGY%20%7C%20Claude%20Code%20%7C%20Codex-6366F1)](#installation--updating-skills)

**Ultra-lightweight, token-optimized End-to-End Agentic SDLC Skill Plugin** for **AGY Desktop**, **Claude Co-work / Claude Code**, and **Codex Desktop**.

`t-stack` unifies the best engineering disciplines from **EGM (Elephant-Goldfish Model)**, **Superpowers**, and **p-stack** into a compact, fast, deterministic 4-phase workflow—taking you from initial requirement analysis to verified pull request deployment with minimal token overhead.

---

## Core Architecture & Philosophy

Most agentic coding frameworks bloat context windows with massive system prompts and redundant tool outputs. `t-stack` solves this through **Progressive Disclosure** and **External Tool Offloading**:

1. **Micro-Footprint Skill Files:** Core `SKILL.md` stays under **800 tokens**. Phase-specific rules (`references/phase*.md`) are loaded strictly on-demand and discarded across phase gates.
2. **Artifact-Only Handoffs:** Phases communicate via compact Markdown artifacts (`docs/designs/` and `docs/plans/`), preserving prompt/implicit caches and preventing context drift.
3. **Zero-Token Tool Offloading:**
   - **Graphify:** Auto-checks freshness and runs zero-token incremental AST updates (`scripts/t-graph`) before Phase 1 recon and after Phase 4 local merge, querying symbol graphs instead of scanning full files.
   - **Headroom:** Compresses terminal output and test stack traces before they enter the LLM context.
   - **Worktrunk (`wt`):** Manages isolated Git worktrees in single deterministic commands.

---

## The 4-Phase SDLC Pipeline (+ Phase 0 Pre-Flight)

| Phase | Origin | Responsibility | Key Artifact / Action |
| :--- | :--- | :--- | :--- |
| **0. Doctor & Setup** | **t-stack** | Read-only environment check (`git`, `wt`, `graphify`, `headroom`, Forge CLI/auth, MCP configs, AST graph freshness, project `verify-*` harnesses across all skill roots) + opt-in guided setup via `/t-setup`. | Status table + interactive Opt-In Consent Menu |
| **1. Spec & Audit** | **EGM + Superpowers + p-stack** | Clarify requirements (Echo-Back, Playback, Experiment-vs-Preference, Architecture Shape Rubric + Failure Conditions, optional `--reframe` / `--arena` via lazy `references/phase1-deep-ideation.md`), classify single/multi-repo (`Same-Owner` vs. `Distributed` with `Contract-Rev`), draft compact spec (`Author Decisions` / `Agent Calls` / `Left to Builder`, Selective Unslop, Claim Calibration, Predecessor Reconciliation), lint deterministically (`t-spec-lint`), and run fresh **Dual Goldfish subagents** (Adversarial Critic + Paraphrase-First Builder Check + 4-Way Triage). | `docs/designs/<slug>-spec.md` |
| **2. Isolate & Plan** | **Superpowers + Worktrunk** | Spin up isolated Git worktree(s) (`wt switch -c` or track remote `origin/feat/<slug>`) and decompose into atomic 2–5 min tasks (`Standard`, `--handoff` central seed, `--refine` per-repo dev review, or `--resync-from <repo>` upstream diff ripple-update). | `.worktrees/<slug>` + `docs/plans/<slug>-plan.md` |
| **3. Disciplined TDD** | **Superpowers** | Execute strict **Red-Green-Refactor** loops with **Stale Downstream Guard** (`Upstream-SHA`), optional `--repo <name>` / `--staged` per-repo review checkpoints, and Frozen Cross-Repo Contract protection. | Clean commits + 100% passing unit tests |
| **4. Verify & Ship** | **p-stack + Ship** | Verify runtime ACs via project `verify-*` harness (`/tstack verify`, 3-tier auth & fail-closed `VERIFIED-UNREACHABLE` -> auto-Draft PR, optional visual parity; supports `--repo <name>` early per-repo ship), run calibrated Goldfish Diff Audit, lint PR Briefing via `t-spec-lint -Mode PR`, sync `origin/<base>`, audit secrets/lint/build/tests, and open PR (GitHub, GitLab, Azure DevOps, Bitbucket) or merge locally. | Verified runtime + PR/MR URL |

---

## Multi-Repo Distributed Handoff (Central Req/Plan -> Per-Repo Devs)

When one project spans multiple repositories (e.g., 2–3 repos) with requirements authored by a central team and implementation owned by separate per-repo developers, `t-stack` supports a contract-safe **Handoff-Seed -> Dev Refine** workflow:

1. **Phase 1 — Central Master Spec (Multi-Repo Workspace):**
   - Run `/tstack-phase1 <requirement>` on a workspace with local clones of the project's repos.
   - Select **`Ownership Mode: Distributed`** and a central Master Spec location.
   - The Master Spec pins **`Contract-Rev: v1`**, marks shared interfaces **`[FROZEN Contract-Rev: v1]`**, lists **Repo Ownership & Merge Order**, and tags Acceptance Criteria by scope (`AC-1 [<repo>]`, `AC-N [E2E]`).
2. **Phase 2 (`--handoff`) — Central Per-Repo English Spec & Plan Seed:**
   - Run `/tstack-phase2 <slug> --handoff` to isolate `feat/<slug>` across every affected repo (supports `-SkipTests` / `--skip-tests` when test runtimes are deferred to repo owners, recording `Baseline: DEFERRED_TO_DEV`).
   - Inside each repo's `feat/<slug>` worktree, `t-stack` generates a linted **100% English Per-Repo Handoff Spec** (`docs/designs/<slug>-spec.md`) and **English Atomic Plan** (`docs/plans/<slug>-plan.md`, `Plan-Status: SEEDED`) with a `## Dev Review & Comments` section.
   - After Gate 2 approval, commit and push ONLY those handoff docs on `feat/<slug>` to each repo's `origin`.
3. **Phase 2 (`--refine`) — Per-Repo Dev Review & Plan Adjustment:**
   - Each repo developer opens only their own repo and runs `/tstack-phase2 <slug> --refine [notes]`.
   - `scripts/t-init` automatically fetches and tracks `origin/feat/<slug>` into a local worktree and runs real baseline tests on the developer's environment.
   - Adjustments and comments are recorded under `## Dev Review & Comments` with strict contract governance:
     - **`[LOCAL-ADJUST]`** — Safe internal task/path/test-filter refinements (dev edits tasks directly, keeping repo ACs & Frozen Contracts intact).
     - **`[QUESTION] [OPEN]`** — Spec/plan ambiguity (`Plan-Status: NEEDS_CLARIFICATION`; push comment back for central clarification before coding).
     - **`[CCR] [OPEN]`** — Contract Change Request (`Plan-Status: BLOCKED_CCR`; **HARD STOP**—never alter a Frozen Contract unilaterally; central team updates Master Spec, bumps `Contract-Rev`, and syncs all affected repos).
   - Once zero `[OPEN]` items remain and baseline tests pass, `Plan-Status` becomes `READY_FOR_DEV`.
4. **Phase 3 & Phase 4 — Per-Repo TDD & Ship:**
   - Run `/tstack-phase3 <slug>` (strict TDD; blocks if `NEEDS_CLARIFICATION` or `BLOCKED_CCR`) and `/tstack-phase4 <slug>` (verifies repo-scoped `AC-N [<repo>]`, logs cross-repo `AC-N [E2E]` as post-merge E2E, and cites `Contract-Rev` / `Merge-Order` in the PR briefing).

---

## Staged Multi-Repo Review & Upstream Resync (`--repo` / `--staged` / `--resync-from`)

When a change spans multiple dependent repos (e.g., `repo-db` table structure -> `repo-api` -> `repo-web`), you often want to **review and revise an upstream repo first**, then **propagate those changes into downstream plans** before implementing downstream code—avoiding wasted rework:

| Flag / Guard | Phase | Purpose |
| :--- | :--- | :--- |
| **`--repo <name[,name2]>`** | Phase 3, Phase 4 | Restricts TDD execution, tests, diff review, runtime AC verification, and PR ship to the specified repo(s) only—leaving other repos untouched. |
| **`--staged`** | Phase 3 | Runs one repo at a time in `Cross-Repo Order/Dependencies` order, stopping at a **Per-Repo Review Checkpoint (Gate 3)** after each upstream repo. |
| **`--resync-from <repo>`** | Phase 2 | Reads the revised upstream repo's `git diff <base>..HEAD`, updates the Master Spec (and `Contract-Rev` / per-repo Handoff Specs if `Distributed`), propagates changes into downstream `docs/plans/<slug>-plan.md` files, and stamps fresh `Upstream-SHA`. |
| **Stale Downstream Guard** | Phase 3, Phase 4 | Downstream plans record `Upstream-SHA: <upstream-repo>@<sha7>`. Before running Phase 3 (or shipping in Phase 4) on a downstream repo, `t-stack` compares that stamp against the upstream worktree's clean `HEAD`—**stopping immediately** on mismatch and instructing you to run `--resync-from <upstream>` (override only with explicit `--allow-stale`). |

### How `--resync-from` Updates Downstream Plans
- **Zero-Rework Path (downstream tasks still `- [ ]`):** Updates affected tasks' `Files:`, `Contract:`, and `Test:` in place before any downstream code is written.
- **Post-Implementation Path (downstream tasks already `- [x]`):** Preserves completed `- [x]` history and appends new **`- [ ] Task N+1 (Resync from <repo>@<sha7>)`** Delta Tasks so `/tstack-phase3` only executes the delta via Resume Safety.

### Typical 3-Repo Staged Flow (`repo-db` -> `repo-api` -> `repo-web`)
1. `/tstack-phase1 <requirement>` — Draft & audit Master Spec covering all 3 repos.
2. `/tstack-phase2 <slug>` — Create `feat/<slug>` worktrees and per-repo plans (stamping `Upstream-SHA` on downstream plans).
3. `/tstack-phase3 <slug> --repo repo-db` *(or `--staged`)* — Implement & review **only `repo-db`**; pause at the Per-Repo Review Checkpoint.
4. Review `repo-db` and apply any requested table/schema revisions inside `repo-db`'s worktree.
5. `/tstack-phase2 <slug> --resync-from repo-db` — Sync `repo-db`'s actual `git diff` back into Master Spec and update `repo-api` & `repo-web` plans + `Upstream-SHA`.
6. `/tstack-phase3 <slug>` — Resume downstream (`repo-db` is skipped via `- [x]` Resume Safety; `repo-api` and `repo-web` execute against the synced plans).
7. `/tstack-phase4 <slug> --repo repo-db` *(optional early PR)* or `/tstack-phase4 <slug>` — Verify ACs and ship one repo first or all repos in `Merge-Order`.

---

## Runtime Verification Harness & Authenticated UI Proof (`/tstack verify`)

Unit tests and green builds do not prove live UI behavior. `/tstack verify` generates, maintains, and runs a project-local verification skill (`<skills>/verify-<app>/SKILL.md` + 4-H2 `features/` map, defaulting to `.agents/skills/verify-<app>/`) so agents can drive your real app—including screens behind authentication—and capture concrete evidence (screenshots, ARIA snapshots, traces).

| Command | Purpose |
| :--- | :--- |
| **`/tstack verify init [app-name]`** | Interviews the repo (Graphify-first), generates `<skills>/verify-<app>/SKILL.md` (`Launch`, `Doctor`, `Drive`, `Evidence`, `Cleanup`) + feature map, lints it via `scripts/t-spec-lint -Mode Verify` (catching missing sections, placeholders, and hardcoded secrets), and runs 1 end-to-end self-proof (confirming evidence survives cleanup). |
| **`/tstack verify run [feature\|all]`** | Runs `Doctor` (process + build + **auth validity**) -> `Drive` (real user path; 2 consecutive clean passes for UI bug fixes; opt-in Visual Parity baseline diff for pixel-exact migrations) -> `Evidence` -> `Cleanup`, returning an AC Evidence Matrix. Also auto-invoked by Phase 4 Step 1 when a `verify-*` skill exists. |
| **`/tstack verify maintain [verify-<app>]`** | Audits source vs. feature map via read-only readers + 1 live coordinator pass. Fixes `doc drift` and `harness gap` strictly inside `verify-<app>/` (**never edits product code**) and reports real bugs as `product gap` (`clean` \| `changed` \| `blocked`). |

### Validating UI Screens Behind Login (3-Tier Auth Strategy)

| Tier | When to Use | How It Works |
| :--- | :--- | :--- |
| **Tier 1 — Deterministic Local Auth** *(Recommended)* | Local dev/staging where you control seed data or test accounts | `Launch` seeds a disposable test user and signs in through the real login UI (or writes a git-ignored Playwright `storageState` under `.tstack/verify-state/`). Credentials come from env vars (`$TEST_USER_EMAIL`, `$TEST_USER_PASSWORD`), never hardcoded in `SKILL.md`. |
| **Tier 2 — Isolated Profile / Human-Assisted SSO** | Corporate SSO, OAuth, or MFA that cannot be automated | Uses a dedicated browser `user-data-dir` isolated from your personal profile. On **AGY Desktop**, the `browser` subagent opens the login screen, pauses for you to sign in inside the browser pane, and resumes in the same tab once you confirm. `Doctor` checks that the session is still active before driving. |
| **Tier 3 — Fail-Closed (`VERIFIED-UNREACHABLE`)** | Blocked by MFA, CAPTCHA, or missing entitlement in the current environment | Refuses to bypass auth/CAPTCHA or inject fake DOM/storage state. Marks the AC `INCONCLUSIVE (VERIFIED-UNREACHABLE: <prerequisite> @ <route>)`, which automatically downgrades the Phase 4 PR to **Draft** (`-Draft` / `--draft`). |

### Quick Usage Flow (Auth-Gated UI)

```text
# 1. First time per repo — choose Tier 1 (local test user) OR Tier 2 (SSO/MFA human login)
/tstack verify init web-app --th Use Tier 1 auth with env vars ($TEST_USER_EMAIL / $TEST_USER_PASSWORD) or Playwright storageState covering /dashboard
/tstack verify init web-app --th Use Tier 2 auth (human-assisted SSO login) and pause at /login before verifying /dashboard

# 2. Validate modified UI after edits (directly or as part of Phase 4)
/tstack verify run dashboard --th
/tstack-phase4 <slug> --th

# 3. Keep selectors & feature map in sync after UI or login flow changes
/tstack verify maintain --th
```

> **Security & Evidence Guardrails:** Never paste raw passwords, cookies, or bearer tokens into chat, `SKILL.md`, or PR descriptions (use env vars or git-ignored local state; `scripts/t-spec-lint -Mode Verify` fails closed on hardcoded secrets). Evidence artifacts are written to git-ignored paths (e.g. `.tstack/evidence/<slug>/`) and verified to survive `Cleanup`.

---

## QA Automation, Unit Retrofit, API Regression & Revert Verification (`/tstack qa`)

While `/tstack verify` proves live runtime/UI behavior, **`/tstack qa`** provides on-demand test engineering and QA governance without adding top-level skill sprawl or ambient token cost (`references/qa-e2e.md`):

| Command | Purpose |
| :--- | :--- |
| **`/tstack qa retrofit [path\|module]`** | Maps legacy code (Graphify-first), builds a 6-dimension Edge-Case Matrix before coding tests, enforces Mock Discipline + Mutation Check, and keeps production code untouched unless a bugfix is approved. |
| **`/tstack qa api-regression [target]`** | Exercises changed Backend/API endpoints in an isolated local sandbox against a **10-point AI Failure-Pattern Catalog** (contract/coercion drift, pagination, RBAC/IDOR, idempotency, `PATCH` overwrites, N+1, rollback). |
| **`/tstack qa e2e-review [path]`** | Audits or refactors Playwright/Cypress suites against **24 E2E Anti-Patterns (`AP-01..AP-24`)** across selectors, waits/flakiness, test isolation/auth, and assertions. |
| **`/tstack qa plan [slug]`** | Generates a compact **ISTQB**-aligned test plan (`docs/qa/<slug>-test-plan.md`: risk profile, EP/BVA/Decision Table matrix, Smoke/Sanity/Full regression tiers, flaky quarantine policy, RTM) validated by `scripts/t-spec-lint -Mode QA`. |
| **`scripts/t-test -RevertVerify`** *(or `--revert-verify`)* | Non-destructive **Revert Verification**: confirms tests pass now, reverts only production files inside a **disposable detached temp worktree** (never mutating your working tree), proves tests fail (`PASS [REVERT VERIFIED]`), and cleans up automatically. |

> **Coexistence with External QA Skills:** `t-stack` already supersedes standalone `test-driven-development` skills via Phase 3 + `t-test -ExpectFail` (do not install duplicate TDD skills). Teams running large dedicated Playwright/Cypress or enterprise ISTQB workflows can optionally pair `t-stack` with external E2E/QA skills without conflict.

---

## Prerequisites & Guided Setup (`/t-setup`)

`t-stack` separates pre-flight checks from installation so nothing is modified silently:

- **Required:** **Git** (with `user.name` & `user.email` configured)
- **Recommended (with automatic safe fallbacks if omitted):**
  - **Worktrunk (`git-wt` / `wt`)** for parallel Git worktree management *(fallback: `git worktree add`)*
  - **Graphify** (CLI + MCP server for zero-token AST dependency queries) *(fallback: targeted `rg` search)*
  - **Headroom** (CLI + MCP server for context/output compression) *(fallback: script line filters)*
- **Phase 4 Forge CLI / Token (checked automatically against your repo's `origin` remote):**
  - **GitHub (`gh`)**, **GitLab (`glab`)**, **Azure DevOps (`az` + `azure-devops`)**, or **Bitbucket (`bkt` / `BITBUCKET_TOKEN`)**

### Phase 0 Flow (`/t-setup`)
1. Run **`/t-setup`** (or **`/tstack doctor`**, or let it auto-run before Phase 1) directly in your agent chat. It executes a **read-only** environment check first to detect tools, available package managers (`winget`, `brew`, `uv`, `pipx`, `cargo`), Forge CLI/auth, MCP config registration, and workspace AST graph freshness.
2. If anything is `MISSING`, `INSTALLED (Unlinked)`, or `Not set`, `/t-setup` presents a **3-option Opt-In Consent Menu**—choose your option directly from the menu (no manual CLI commands needed):
   1. **Auto-setup all missing items** — install missing recommended tools, link unlinked `PATH` entries, register MCP configs (with `.bak` backup), and re-verify automatically
   2. **Choose specific items** — pick only the tools, `PATH` link, MCP config, or AST graph pre-warming you want
   3. **Skip for now** — proceed to Phase 1 immediately in Fallback mode

---

## Installation & Updating Skills

Install or update the `tstack` skill for **AGY Desktop**, **Claude Co-work (Claude Code / Claude Desktop)**, and **Codex Desktop** using the included install scripts.

### 1. Clone (First Time) or Pull Latest Changes (Update)

```bash
# First-time setup
git clone https://github.com/siwawong/tstack.git
cd tstack

# Or, if already cloned, pull the latest skill updates
git pull
```

### 2. Run the Install / Update Script

Re-running the script automatically removes the old skill directory and copies the latest version cleanly—use the exact same command for both initial installation and updates.

#### Windows (PowerShell)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

#### macOS / Linux

```bash
bash ./scripts/install.sh
```

> **Note:** On macOS/Linux, you can also make the script executable once (`chmod +x ./scripts/install.sh`) and run `./scripts/install.sh`.

### Installed Target Locations (Default: Global Scope)

The install script automatically discovers all canonical skills under `skills/*` (e.g., `tstack`, `t-setup`, `tstack-phase1`, `tstack-phase2`, `tstack-phase3`, `tstack-phase4`), packages the platform plugin manifests and icons (`assets/logo.png` & `assets/logo.svg`), and installs them cleanly for each platform:

| Platform | Target Path | Icon / Plugin Support |
| :--- | :--- | :--- |
| **AGY Desktop** | `~/.gemini/config/plugins/t-stack/` | Installed as a native Antigravity Plugin (`plugin.json` + `assets/logo.png` + `skills/`); cleans up shadowed standalone copies in `~/.gemini/config/skills/` |
| **Claude Co-work / Claude Code** | `~/.claude/skills/<skill>` (or `claude --plugin-dir .`) | Ships `.claude-plugin/plugin.json` & `.claude-plugin/marketplace.json` + `assets/logo.png` (and optional `t-stack-claude-plugin.zip`) |
| **Codex Desktop** | `~/.codex/skills/<skill>` | Ships `agents/openai.yaml` (`icon_small` / `icon_large` / `brand_color`) + `assets/logo.svg` & `logo.png`, plus `.codex-plugin/plugin.json` |

### Optional Flags

- **Package `.zip` for Claude Desktop / Claude Co-work UI Upload** (`Customize -> Plugins -> Upload` or `Customize -> Skills -> Upload`):
  - **Windows:**
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -CreateZipForClaudeDesktop
    ```
  - **macOS / Linux:**
    ```bash
    bash ./scripts/install.sh --zip
    ```
  This generates `t-stack-claude-plugin.zip` (full plugin bundle with logo) and per-skill `<skill>-claude-desktop.zip` packages in the repository root.

- **Install / Update for a Specific Workspace Only:**
  - **Windows:**
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Scope Workspace -TargetWorkspace C:\path\to\project
    ```
  - **macOS / Linux:**
    ```bash
    bash ./scripts/install.sh --scope workspace --target /path/to/project
    ```

### 3. Verify Installation

Restart or start a new session in **AGY Desktop**, **Claude Co-work**, or **Codex Desktop**, then run:

```text
# Show compact command menu or option help (read-only, no scripts run)
# Language flags: --en (default), --th (ภาษาไทย), --vi (Tiếng Việt)
/tstack
/tstack --th
/tstack --vi
/tstack help --handoff --th
/tstack help --refine --vi
/tstack help --staged --th
/tstack help --resync-from --th

# Pre-flight check & guided setup
/tstack doctor
/t-setup

# Pre-Spec Greenfield / System Architecture (On-Prem | AWS | Azure)
/tstack-architect <requirement> [--target on-prem|aws|azure|compare] [--reframe] [--arena] [--en|--th|--vi]

# Legacy Codebase Maintenance Playbook (Day-0 Onboard, Triage, Safety-Net Retrofit, 4-Track, Handoff)
/tstack-maintain [onboard|triage|review|handoff|<customer-request>] [--en|--th|--vi]

# Clean Code, Bad Smells, AI-Slop & TS/.NET/Python Best Practices Audit (Read-Only by Default; Opt-In --fix)
/tstack-unslop [diff|<path>|docs|--fix] [--stack auto|ts|dotnet|python|none] [--strict] [--en|--th|--vi]

# Standard (single-repo or same-owner multi-repo)
/tstack-phase1 <your feature or requirement> [--reframe] [--arena] [--en|--th|--vi]
/tstack-phase2 <slug> [--en|--th|--vi]
/tstack-phase3 <slug> [--subagent] [--en|--th|--vi]
/tstack-phase4 <slug> [--feedback] [--en|--th|--vi]

# Post-PR review feedback, runtime/UI verify harness, QA automation, drift check & diagnostics
/tstack review [slug|comments] [--en|--th|--vi]
/tstack verify init [app-name] [--en|--th|--vi]            # Generate & self-prove verify-<app> (supports Tier 1/2 auth)
/tstack verify run [feature|all] [--en|--th|--vi]          # Run Doctor -> Drive -> Evidence -> Cleanup
/tstack verify maintain [verify-<app>] [--en|--th|--vi]    # Sync feature map & selectors (never edits product code)
/tstack qa retrofit [path|module] [--en|--th|--vi]         # Legacy unit-test retrofit + 6-dimension Edge-Case Matrix
/tstack qa api-regression [target] [--en|--th|--vi]        # Sandbox API audit (10 AI failure patterns) + -RevertVerify
/tstack qa e2e-review [path] [--en|--th|--vi]              # Playwright/Cypress 24 E2E anti-patterns audit (AP-01..AP-24)
/tstack qa plan [slug] [--en|--th|--vi]                    # Compact ISTQB test plan (linted via t-spec-lint -Mode QA)
/tstack drift [path|slug] [--en|--th|--vi]
/tstack diagnose [session-id|path|symptom] [--en|--th|--vi]

# Staged multi-repo review & upstream resync (e.g., DB schema repo -> API -> Web)
/tstack-phase3 <slug> --repo repo-db                      # Implement & stop for review on upstream repo only (or use --staged)
/tstack-phase2 <slug> --resync-from repo-db               # Sync revised upstream diff -> Master Spec + downstream plans
/tstack-phase3 <slug>                                     # Continue downstream repos (Stale Downstream Guard checks Upstream-SHA)
/tstack-phase4 <slug> --repo repo-db                      # Verify & open PR for one repo early (or omit --repo to ship all)

# Multi-repo distributed handoff (Central Req/Plan -> Per-Repo Dev)
/tstack-phase1 <cross-repo requirement> --th              # Central team: Master Spec (Ownership Mode: Distributed)
/tstack-phase2 <slug> --handoff --th                      # Central team: Seed EN per-repo spec & plan on feat/<slug>
/tstack-phase2 <slug> --refine --vi [notes/questions]     # Per-repo dev: Track origin/feat/<slug>, verify baseline, adjust/comment
/tstack-phase3 <slug> --vi                                # Per-repo dev: Disciplined TDD
/tstack-phase4 <slug> --vi                                # Per-repo dev: Verify repo ACs & open PR
```

---

## Offline Behavioral Evals (Maintainers)

Offline regression scenarios, automated runner, and cross-model scoring rubrics (e.g., **Gemini 4 Neon**, **Qwen3**, **Gemma 4**) live under [`evals/`](./evals/) (`evals/test_scenarios.yaml`, `evals/run_evals.py`, `evals/run-evals.ps1`, and `evals/EVAL_CHECKLIST.md`). They are intentionally excluded from `skills/` and install scripts to preserve runtime micro-token budgets (enforced by `skills/tstack/scripts/t-skill-check.ps1`).

```powershell
# Fast deterministic script & fixture regression (0 LLM tokens)
powershell -ExecutionPolicy Bypass -File .\evals\run-evals.ps1

# Live agent behavioral evals (agy | claude | codex | openai-compat)
powershell -ExecutionPolicy Bypass -File .\evals\run-evals.ps1 -Mode agent -Runner agy -Scenarios P1-01,P1-03,P4-02
```

---

## Contributing

Contributions, bug reports, and skill improvements are welcome via GitHub Issues and Pull Requests.

Before opening a pull request, please run the local static checks and deterministic regression suite (0 LLM tokens):

```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File .\skills\tstack\scripts\t-skill-check.ps1
powershell -ExecutionPolicy Bypass -File .\evals\run-evals.ps1
```

```bash
# macOS / Linux
bash ./skills/tstack/scripts/t-skill-check.sh
python3 ./evals/run_evals.py
```

---

## Acknowledgments & Third-Party Notices

`t-stack` is an independent open-source project. Its 4-phase engineering discipline is inspired by the following open-source communities and methodologies:

- **[Elephant-Goldfish Model (EGM)](https://github.com/google/elephant-goldfish-model)** (Apache License 2.0) — fresh-context Goldfish spec review, author-decides-architecture discipline, and drift detection.
- **[Superpowers](https://github.com/obra/superpowers)** (MIT License) — disciplined Red-Green-Refactor TDD, Git worktree isolation, systematic debugging, and cross-platform hook wrapper patterns. Portions of `hooks/run-hook.cmd` and JSON shell helpers in `hooks/post-compact` / `hooks/agy-session-resume` are adapted from `obra/superpowers`.
- **[p-stack](https://github.com/cursor/plugins/tree/main/pstack)** (MIT License) — empirical runtime verification harnesses, technical writing & anti-slop craft, and streamlined PR shipping.

`t-stack` also integrates optionally with external CLI/MCP tools installed separately by users under their respective licenses, including **Graphify**, **Headroom**, and **Worktrunk (`wt`)**.

See [`THIRD_PARTY_NOTICES.md`](./THIRD_PARTY_NOTICES.md) for full third-party attribution and license notices.

---

## License

This project is licensed under the **MIT License** — see the [`LICENSE`](./LICENSE) file for details.
