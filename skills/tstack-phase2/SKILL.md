---
name: tstack-phase2
disable-model-invocation: true
description: Use when an approved spec exists and you need isolated worktree(s) and an implementation plan, or when running distributed --handoff, --refine, or --resync-from workflows via /tstack-phase2.
---

# Execute tstack Phase 2

1. Locate the canonical `tstack` skill directory (`<tstack-root>`) using this fallback order: `../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` -> `~/.claude/skills/tstack/` -> `~/.codex/skills/tstack/`. Read `<tstack-root>/SKILL.md` and `<tstack-root>/references/phase2-plan.md` (plus `<tstack-root>/references/multi-repo.md` when multi-repo).
2. Execute **Phase 2 (Worktree Isolation & Atomic Plan)** strictly for the user's request (`$ARGUMENTS`):
   - If no `<slug>` is provided, locate the latest approved `docs/designs/*-spec.md` (if multiple exist, ask the user which slug to plan).
   - Language flags: English by default (`--en` / `--lang en`); supports `--th` / `--lang th` (Thai) and `--vi` / `--lang vi` (Tiếng Việt) for narrative prose in Standard Mode and chat summaries in `--handoff`/`--refine` (committed distributed handoff artifacts stay English; paths, branch names, signatures, tags, and test commands stay verbatim).
   - For multi-repo `Distributed` projects (`--handoff` or `Ownership Mode: Distributed`), isolate `feat/<slug>` per affected repo, distill a linted **English Per-Repo Handoff Spec** (`docs/designs/<slug>-spec.md`) + `docs/plans/<slug>-plan.md` (`Plan-Status: SEEDED`) inside each repo's worktree, and offer to commit & push handoff docs after Gate 2 approval.
   - For per-repo dev refinement (`--refine` or existing `SEEDED`/`NEEDS_CLARIFICATION`/`BLOCKED_CCR` plan), run local baseline tests, refine local tasks (`[LOCAL-ADJUST]`), or log `[QUESTION]` / `[CCR]` under `## Dev Review & Comments` without altering Frozen Cross-Repo Contracts.
   - For upstream change propagation (`--resync-from <repo>`), inspect `<repo>`'s `git diff <base>..HEAD` on `feat/<slug>`, sync Master Spec (and per-repo Handoff Specs / `Contract-Rev` if `Distributed`), update downstream plans (edit unchecked `- [ ]` tasks or append Resync Delta Tasks after `- [x]` work), and stamp fresh `Upstream-SHA`.
3. Stop at **Gate 2** once every affected repo's Worktrunk branch is verified and its `docs/plans/<slug>-plan.md` is self-reviewed and presented for approval (AGY Artifact / Review pane, or direct file links in Claude Code / Codex).
