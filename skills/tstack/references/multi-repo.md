# Multi-Repo Distributed Handoff & Staged Resync Quick-Ref (On-Demand)

Load ONLY when working on a multi-repo project (`> 1` repo affected), running `--handoff` / `--refine` / `--staged` / `--resync-from`, or answering `/tstack help` for those flags. Full protocols live in `references/phase2-plan.md`, `references/phase3-tdd.md`, and `references/phase4-ship.md`.

## Distributed Options (`--handoff` / `--refine`)
- **`--handoff` (Central Team — Multi-Repo Seed):** Run `/tstack-phase2 <slug> --handoff` after approving a `Distributed` Master Spec (`Contract-Rev: v1`, `[FROZEN]` contracts, repo-tagged ACs). Isolates `feat/<slug>` per affected repo (`-SkipTests` -> `Baseline: DEFERRED_TO_DEV`), generates a linted **100% English Per-Repo Spec** (`docs/designs/<slug>-spec.md`) + **English Plan** (`docs/plans/<slug>-plan.md`, `Plan-Status: SEEDED`), and after Gate 2 offers to commit & push ONLY those handoff docs on `feat/<slug>`.
- **`--refine` (Per-Repo Dev — Review & Adjust):** Run `/tstack-phase2 <slug> --refine [notes]` inside a single repo (auto-tracks `origin/feat/<slug>` via `t-init`, runs real local baseline tests, validates paths via Graphify). Logs adjustments under `## Dev Review & Comments`:
  - `[LOCAL-ADJUST]`: Dev edits local tasks/paths/test filters directly (repo ACs & Frozen Contracts intact) -> `Plan-Status: READY_FOR_DEV`.
  - `[QUESTION] [OPEN]`: Spec/plan ambiguity (do not guess) -> `Plan-Status: NEEDS_CLARIFICATION` (blocks Phase 3 until central team marks `[RESOLVED]`).
  - `[CCR] [OPEN]`: Frozen Contract defect (**HARD STOP**—never alter Frozen Contract unilaterally) -> `Plan-Status: BLOCKED_CCR` until central team bumps `Contract-Rev` and syncs all repos.

## Staged Multi-Repo Review & Resync (`--repo` / `--staged` / `--resync-from`)
- **Per-Repo / Staged TDD:** Run `/tstack-phase3 <slug> --repo <upstream>` (one repo only) or `--staged` (pause after each upstream repo for human review/fixes before downstream repos start).
- **Upstream Resync & Stale Guard:** After revising an upstream repo (e.g., DB schema), run `/tstack-phase2 <slug> --resync-from <upstream>` to sync its `git diff` into Master Spec + downstream plans and stamp `Upstream-SHA`. Phase 3/4 **Stale Downstream Guard** stops if a downstream plan's `Upstream-SHA` lags behind upstream `HEAD` (override only with explicit `--allow-stale`).
- **Per-Repo Ship:** Run `/tstack-phase4 <slug> --repo <repo>` to verify and open PR for one repo early (marking cross-repo `AC-* [E2E]` as `INCONCLUSIVE`).
