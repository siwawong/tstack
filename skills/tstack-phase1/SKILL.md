---
name: tstack-phase1
disable-model-invocation: true
description: Use when starting a new feature, requirement, or multi-repo design before creating branches or writing code, or when the user invokes /tstack-phase1.
---

# Execute tstack Phase 1

1. Locate the canonical `tstack` skill directory (`<tstack-root>`) using this fallback order: `../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` -> `~/.claude/skills/tstack/` -> `~/.codex/skills/tstack/`. Read `<tstack-root>/SKILL.md` and `<tstack-root>/references/phase1-req.md`.
2. Execute **Phase 1** strictly for the user's request (`$ARGUMENTS`): Graphify Auto-Sync (`scripts/t-graph`) & Graphify-First Recon (plus existing module semantic `README.md` contracts when present) -> Multi-Repo Ownership Classification (`Same-Owner` vs. `Distributed` with `Contract-Rev` & repo-tagged ACs) -> Adaptive Discovery & Approaches (load `<tstack-root>/references/phase1-deep-ideation.md` ONLY when `--reframe` / `--arena` or novel/contested architecture) -> Technical-Writing Spec (`docs/designs/<slug>-spec.md` with `Status: DRAFT_PENDING_GATE1`, `Author Decisions` / `Agent Calls` / `Left to Builder`) -> Deterministic Spec Lint (`scripts/t-spec-lint`) -> Zero-Context Dual Goldfish Audit (Adversarial Critic + Paraphrase-First Builder Check + 4-Way Triage following `references/worker-contract.md`).
3. Stop at **Gate 1 (HARD GATE)** once `docs/designs/<slug>-spec.md` passes lint and audit, and present it for user approval (AGY Desktop Artifact / Review pane, AGY CLI task artifact, or direct file links in Claude Code / Codex per `references/harness-tools.md`). Flip `Status: APPROVED` only after explicit approval—do NOT create worktrees or write code before Gate 1 approval.
