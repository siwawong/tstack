---
name: tstack-phase3
disable-model-invocation: true
description: Use when an approved implementation plan exists in an isolated feat/<slug> worktree and you are ready to implement or resume tasks with TDD, or when the user invokes /tstack-phase3.
---

# Execute tstack Phase 3

1. Locate the canonical `tstack` skill directory (`<tstack-root>`) using this fallback order: `../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` -> `~/.claude/skills/tstack/` -> `~/.codex/skills/tstack/`. Read `<tstack-root>/SKILL.md` and `<tstack-root>/references/phase3-tdd.md`. If `$ARGUMENTS` includes `--subagent` (or the user approves subagent-per-task mode for a plan with `> 8` tasks), also load `<tstack-root>/references/phase3-subagent.md`.
2. Execute **Phase 3 (Disciplined TDD Implementation)** strictly for the user's request (`$ARGUMENTS`):
   - If no `<slug>` is provided, locate the active Worktrunk worktree(s) (`feat/*`) containing `docs/plans/*-plan.md` (if multiple slugs exist, ask the user which slug to implement).
   - Execute all unchecked tasks in `docs/plans/<slug>-plan.md` within this **same session** (preserving prompt/implicit caching) enforcing strict **RED -> Verify RED -> GREEN -> Verify GREEN -> REFACTOR -> Commit** per task via `scripts/t-test.ps1` (Windows) or `scripts/t-test.sh` (Unix).
   - For multi-repo projects, execute each in-scope repo's plan inside its own isolated `feat/<slug>` worktree in the declared cross-repo dependency order. Support `--repo <name[,name2]>` (restrict TDD + review + Gate 3 to specified repo(s)) and `--staged` (stop at a Per-Repo Review Checkpoint after each upstream repo).
   - Enforce **Stale Downstream Guard**: before starting any downstream repo, verify its recorded `Upstream-SHA` matches the upstream worktree's current clean `HEAD`; on mismatch, STOP and instruct the user to run `/tstack-phase2 <slug> --resync-from <upstream>` (unless `--allow-stale` is explicitly passed).
   - After all in-scope tasks complete and every in-scope repo's full test suite is green, run **1 fresh zero-context whole-branch diff review** subagent (following `references/worker-contract.md`) and perform at most **ONE** TDD fix pass for valid `[Blocker]`/`[Major]` findings.
3. Stop at **Gate 3** (or the Per-Repo Review Checkpoint under `--repo`/`--staged`) once every in-scope repo has clean atomic commits, 100% passing full unit test suites with fresh evidence, and a clean final review summary. Do NOT push branches, merge, or open PRs (those belong to Phase 4).
