# t-stack Concept Charter (Semantic Audit Rubric)

Single source of truth for Layer 2 (`--semantic`) concept-alignment audits of edited or newly authored `t-stack` skills and references.

## Core Identity
`t-stack` is an **ultra-lightweight, token-optimized, cross-harness End-to-End Agentic SDLC plugin** for **AGY Desktop/CLI**, **Claude Code/Co-work**, and **Codex Desktop/CLI**. Every change MUST preserve context efficiency, deterministic offloading, strict isolation/gates, and multi-harness portability.

---

## 7 Core Pillars (Score Each: `ALIGNED` | `WARN` | `DRIFT`)

### P1. Micro-Footprint & Progressive Disclosure
- **Aligned:** `SKILL.md` stays lean and acts as a compact router/playbook. Detailed procedures, checklists, and target playbooks live in lazy-loaded `references/*.md` loaded ONLY when entering that phase/subcommand.
- **Drift:** Stuffing verbose templates, tutorials, long code dumps, or multi-phase rules directly into `SKILL.md`, or instructing agents to preload all references upfront.

### P2. No Skill Sprawl & DRY Delegation
- **Aligned:** Prefer an on-demand `references/*.md` + subcommand under `/tstack` unless the workflow truly warrants a standalone entry point (e.g., distinct lifecycle like `/tstack-architect` or `/tstack-maintain`). Sibling skills delegate core TDD, Worktrunk, Goldfish, and Worker rules to canonical `references/*.md` instead of rewriting them.
- **Drift:** Adding redundant top-level skills that overlap Phase 1–4 or duplicating core guardrails inline where they can diverge.

### P3. Zero-Token Deterministic Offloading
- **Aligned:** Offload repeatable checks, linting, AST sync, worktree setup, diff packing, test gating, and usage reporting to deterministic scripts (`scripts/t-*.{ps1,sh}`), **Graphify** (AST queries over broad grep/full-file reads), and **RTK** (CLI compression).
- **Drift:** Asking the LLM to manually scan entire repositories, grep blindly, hand-lint schemas/secrets, or repeat mechanical shell bookkeeping that belongs in a script.

### P4. Artifact-Only Handoff & Context Firewall
- **Aligned:** State passes across phase gates through compact Markdown artifacts (`docs/designs/`, `docs/plans/`, `.tstack/*-progress.md`). Subagents are zero-context workers bound by `references/worker-contract.md` (read-only/no nested subagents/coordinator-only external boundary) and `<SUBAGENT-STOP>`.
- **Drift:** Relying on chat history across phases, allowing subagents to spawn nested subagents, or leaking full orchestrator instructions into worker prompts.

### P5. Isolation, Hard Gates & Non-Destructive Defaults
- **Aligned:** Never modify `main`/`master` directly (isolate via Worktrunk/`t-init`). Preserve Hard Gates (Gate A, Gate 1–4), TDD RED (`-ExpectFail`), opt-in consent before installs/config edits, and reversible/fail-closed defaults (e.g., `VERIFIED-UNREACHABLE` -> Draft PR, never bypass auth/CAPTCHA).
- **Drift:** Allowing direct edits on protected branches, weakening or skipping Hard Gates, silent package/config mutation, or weakening/skipping failing tests.

### P6. Evidence-First Verification & Non-Sycophantic Candor
- **Aligned:** Enforce `path:line` citations, fresh same-session verification evidence ("Prove It Works"), honest `INCONCLUSIVE` reporting when unrunnable, concise prose free of fluff/slop, and technical candor ("Rulings, not stalls"; challenge flawed assumptions directly).
- **Drift:** Performative agreement, unverified "should work" completion claims, vague/untestable criteria, or verbose filler prose.

### P7. Cross-Harness & Cross-Platform Portability
- **Aligned:** Works cleanly across **AGY**, **Claude Code**, and **Codex** (standard `<tstack-root>` fallback paths, `references/harness-tools.md`, no hardcoded YAML `model:` pinning) and across **Windows (`.ps1`) + macOS/Linux (`.sh`)**, with `--en` (default), `--th`, `--vi` prose support while preserving English identifiers/tags.
- **Drift:** Locking a workflow to one vendor's proprietary tool without fallback, hardcoding vendor model names in frontmatter, or omitting Windows/Unix script parity.

---

## Verdict & Finding Rules
- **`ALIGNED`:** Zero `DRIFT` pillars and zero `WARN` findings requiring refactor.
- **`WARN`:** Zero `DRIFT` pillars, but 1+ `WARN` items (minor bloat, overlap, or tightening opportunity).
- **`DRIFT`:** 1+ `DRIFT` pillar violating a core `t-stack` principle above.
- **Evidence Rule:** Every finding MUST cite a concrete `file:line` (or `file`) from the provided diff/target content and give an actionable shrink/refactor recommendation. Do NOT invent violations absent from the input.
