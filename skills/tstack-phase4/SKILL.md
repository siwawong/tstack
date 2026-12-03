---
name: tstack-phase4
disable-model-invocation: true
description: Use when Phase 3 implementation and unit tests are complete and you need runtime AC verification, final diff audit, base sync, and PR/merge integration, or when the user invokes /tstack-phase4.
---

# Execute tstack Phase 4

1. Locate the canonical `tstack` skill directory (`<tstack-root>`) using this fallback order: `../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` -> `~/.claude/skills/tstack/` -> `~/.codex/skills/tstack/`. Read `<tstack-root>/SKILL.md` and `<tstack-root>/references/phase4-ship.md`. If `$ARGUMENTS` includes `--feedback`, load `<tstack-root>/references/pr-feedback.md` instead and follow the Post-PR Review Feedback protocol in the preserved `feat/<slug>` worktree.
2. Execute **Phase 4 (Runtime Verification, Goldfish Diff Audit & Ship)** strictly for the user's request (`$ARGUMENTS`):
   - If no `<slug>` is provided, locate the active Worktrunk worktree(s) (`feat/*`) and matching Master Spec `docs/designs/*-spec.md` (if multiple slugs exist, ask the user which slug to verify and ship). Support `--repo <name[,name2]>` to verify and ship a subset of repos early (e.g., upstream schema repo before downstream repos; cross-repo `AC-* [E2E]` marked `INCONCLUSIVE`), and stop on Stale Downstream `Upstream-SHA` mismatches unless resynced or `--allow-stale` is passed.
   - Verify every spec Acceptance Criterion (`AC-1..N`) against the real running artifact (**Prove It Works** — CLI, API, Browser, Storage, or Migration) and capture fresh evidence before claiming pass.
   - Run a **Zero-Context Goldfish Adversarial Diff Audit** (passing ONLY `docs/designs/<slug>-spec.md` and `git diff <base>..HEAD` plus `references/worker-contract.md`, never chat logs) to catch leftover debug logs, hardcoded secrets, or spec drift before `t-ship` — skip only if an earlier zero-context audit already passed `APPROVED` on the exact same `HEAD` + `<base>` merge-base SHA.
   - Run Claude-style pre-ship base sync & deterministic verification (`scripts/t-ship.ps1 -RepoPath <worktree> -SyncBase -VerifyOnly` on Windows or `scripts/t-ship.sh --repo <worktree> --sync-base --verify-only` on Unix) for every affected repo in cross-repo dependency order: `origin/<base>` fetch + conflict check/sync, secret & conflict-marker diff scan, lint, build, and full test suite.
   - Confirm the base branch and present the **3-option Integration Menu** (**Push & Create PR/MR**, **Merge Locally & Clean Up**, **Keep As-Is**) — skip the menu only if the user explicitly passed `--pr` / `--ship` in `$ARGUMENTS`. Option 1 ships via `scripts/t-ship` with a concise one-minute PR briefing across **GitHub, GitLab, Azure DevOps, or Bitbucket** and preserves the worktree for PR feedback; Option 2 refreshes `main`'s AST graph via `scripts/t-graph` after merged tests pass.
3. Stop at **Gate 4** once every affected repo has verified runtime evidence, a clean Goldfish diff audit verdict, clean base-synced pre-ship audit results, and a completed integration outcome (PR/MR URL, local merge SHA, or preserved worktree).
