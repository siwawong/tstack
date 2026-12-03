# tstack State-Aware Help & Troubleshooting (`/tstack help`, On-Demand)

Load ONLY when the user invokes `/tstack` (no args), `/tstack help [topic]`, or asks how to use/troubleshoot `tstack`. Honor `--en` (default), `--th`, or `--vi` for prose while keeping commands, flags, paths, and tags verbatim in English.

## Rule 0: Help != Execute
Answer the user's question concisely, show **at most one** copy-paste example prompt matching their need, and **STOP**. Do NOT load `references/phase*.md`, run mutating scripts, create worktrees, or start implementation during a help request. *(If the user is asking to do actual work, e.g. `"use tstack to fix X"`, route to the matching phase in `SKILL.md` instead.)*

## Step 1: Lightweight Read-Only Workspace Probe
Before replying, quickly inspect only what exists on disk (read-only, skip silently if outside a git repo):
- Active `feat/*` branch or `.worktrees/*` directory
- Pending Gate 1 spec: `docs/designs/*-spec.md` containing `Status: DRAFT_PENDING_GATE1`
- Active plan header (`Plan-Status: SEEDED | NEEDS_CLARIFICATION | BLOCKED_CCR | READY_FOR_DEV` and `Upstream-SHA`)
- Active Phase 3 ledger: `.tstack/*-progress.md`
- Mention detected state in **1–2 lines at the top** ONLY when it changes what the user should run next (e.g., `"Active ledger found for <slug> — resume with /tstack-phase3 <slug>"`).

## Step 2: Compact Command Menu (Filter by Topic if Passed)
If the user passed `--handoff`, `--refine`, `--staged`, or `--resync-from`, load `references/multi-repo.md` and answer ONLY that topic. Otherwise show the concise menu:
- **`/tstack <requirement> [--en|--th|--vi]`** — Run full E2E SDLC (auto-routes Feature / Bugfix Fast-Track / Read-Only Investigate).
- **`/tstack doctor`** / **`/t-setup [flags]`** — Phase 0 read-only environment doctor & opt-in setup (tools, PATH, MCP, AGY hooks, Codex `multi_agent`, model budget).
- **`/tstack-phase1 <req> [--reframe|--arena]`** — Phase 1: Graphify recon -> adaptive spec -> lint -> Dual Goldfish Audit (**Gate 1**).
- **`/tstack-phase2 <slug> [--handoff|--refine|--resync-from <repo>]`** — Phase 2: Worktree isolation + atomic plan (**Gate 2**).
- **`/tstack-phase3 <slug> [--repo <name>|--staged|--subagent]`** — Phase 3: Strict TDD + ledger + whole-branch review (**Gate 3**).
- **`/tstack-phase4 <slug> [--repo <name>|--feedback|--pr]`** — Phase 4: Runtime AC proof + Goldfish diff audit + base sync + PR/merge (**Gate 4**).
- **`/tstack review [slug]`** — Address PR/MR review comments in the preserved `feat/<slug>` worktree (`references/pr-feedback.md`).
- **`/tstack diagnose [session-id|symptom]`** — Read-only `path:line` post-mortem of a failed session (`references/diagnose-session.md`).
- **`/tstack usage [session-id|path] [--json]`** — Read-only per-phase token usage report (Phase 0–4 + subagents via `scripts/t-usage.ps1` / `.sh`; AGY auto-prints on phase transitions unless `TSTACK_USAGE_HOOK=off`).
- **`/tstack drift [path|slug]`** — Read-only Graphify-backed 2-way drift check between `docs/designs/` (or contract `README.md`) and live code (`references/drift-check.md`).
- **`/tstack verify [init|maintain|run <target>]`** — Generate, maintain, or execute a project-local `verify-<app>` runtime/UI verification harness with 3-tier auth support (`references/verify-harness.md`).
- **`/tstack qa [retrofit|api-regression|e2e-review|plan <target>]`** — Legacy unit-test retrofit, API AI-regression sandbox audit, Playwright/Cypress 24 anti-pattern review, or ISTQB QA test plan (`references/qa-e2e.md`).

## Step 3: Troubleshooting Matrix (`Symptom -> Fix`)
Include relevant rows when the user asks why a run stalled or went wrong:

| Symptom | Fix |
| :--- | :--- |
| Session compacted / lost context mid-run | On **AGY / Claude Code**, recovery hooks surface active ledger/spec automatically; on **Codex** (or any host), run `scripts/t-ledger -Action status` and resume with `/tstack-phase3 <slug>` (never re-run `- [x]` tasks). |
| Phase 3/4 stopped with `Stale Downstream Guard` | Upstream repo changed after downstream plan was generated. Run `/tstack-phase2 <slug> --resync-from <upstream-repo>` first (or pass `--allow-stale` only if zero contract impact). |
| Plan blocked with `BLOCKED_CCR` or `NEEDS_CLARIFICATION` | Resolve `[OPEN]` `[QUESTION]` / `[CCR]` entries under `## Dev Review & Comments` (bump `Contract-Rev` centrally for `[CCR]`), then run `/tstack-phase2 <slug> --refine`. |
| PR received human/bot review comments | Run `/tstack review <slug>` (or `/tstack-phase4 <slug> --feedback`) inside the preserved `feat/<slug>` worktree. |
| Agent skipped a gate, repeated work, or burned tokens | Run `/tstack diagnose <session-id>` for `path:line` root-cause evidence and optional `evals/` regression capture. |
| Token cost higher than expected | Keep default same-session inline Phase 3 (avoid `--subagent` unless `> 8` tasks), run `/t-setup -ConfigureModels` with `small`/`medium` budget or `inherit-parent`, and ensure Graphify + Headroom are installed. |
| Wrapper `/tstack-phase*` couldn't find `../tstack/` | Install the full `t-stack` plugin bundle via `scripts/install.ps1` / `.sh` (not a standalone wrapper zip without `tstack`). |
| UI behind login/SSO/MFA cannot be validated automatically | Run `/tstack verify init` to configure Tier 1 seeded auth/`storageState` or Tier 2 isolated/human-assisted browser profile; otherwise report `VERIFIED-UNREACHABLE` (Phase 4 auto-opens Draft PR—never bypass auth/CAPTCHA). |
| Tests pass but may be tautological (test-after / bugfix uncertainty) | Run `scripts/t-test -RevertVerify` (non-destructive disposable temp worktree) to prove tests fail when production edits are reverted (`REVERT VERIFIED`). |
| Flaky Playwright/Cypress suite or formal QA test plan needed | Run `/tstack qa e2e-review` to audit 24 E2E anti-patterns (`AP-01..AP-24`), or `/tstack qa plan <slug>` for an ISTQB test plan + regression tiers. |
