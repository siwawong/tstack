# Phase-Aware Cost-Optimized Model Routing (On-Demand)

Load ONLY when selecting subagent models, printing Gate 1–3 Model Hints, or handling model fallback across AGY Desktop/CLI, Claude Code, and Codex. Single State Owner for all model tiers and role mappings. Never hardcode `model:` in any `skills/*/SKILL.md` YAML frontmatter.

## 1. Abstract Capability Tiers & Cross-Harness Mapping

| Abstract Tier | AGY (`invoke_subagent` `Model`) | Claude Code (`Agent` `model`) | Codex (`spawn_agent` `model` + `reasoning_effort`) | Main-Session Gate `<cue>` *(AGY \| Claude \| Codex)* |
| :--- | :--- | :--- | :--- | :--- |
| `lite` | `"flash_lite"` | `"haiku"` | lightest allowlisted slug + `reasoning_effort: "low"` | `flash-lite \| haiku \| mini+low` |
| `fast` | `"flash"` | `"haiku"` | fast/mini allowlisted slug + `reasoning_effort: "low"` | `flash \| haiku \| fast/mini+low` |
| `standard` | omit `Model` *(inherits parent; never pass `"standard"`)* | `"sonnet"` *(or omit if parent is sonnet)* | default allowlisted slug + `reasoning_effort: "medium"` | `balanced/non-pro \| sonnet \| default+medium` |
| `high` | `"pro"` | `"opus"` | top reasoning allowlisted slug + `reasoning_effort: "high"` | `pro/high \| opus \| reasoning+high` |
| `inherit` | omit `Model` | omit `model` | omit both `model` and `reasoning_effort` | *(omit Gate hint line)* |

### Harness Boundary Rules
- **AGY `standard` Boundary:** AGY `invoke_subagent` accepts only `omit (inherit) | "flash_lite" | "flash" | "pro"`. When the parent is on a `high` model, `standard` roles inherit parent on AGY (switching budget to `small` automatically drops them to `"flash"`).
- **Codex Paired-Parameter Rule:** Whenever passing `model` to `spawn_agent` on Codex, ALWAYS pass `reasoning_effort` alongside it (never send `model` alone) after checking the current session allowlist.
- **Model Slug Fallback Chain:** If a subagent tool rejects a model slug, never send that slug again in the session: (1) step down one tier in the current allowlist (if `lite` was rejected, skip directly to step 2) -> (2) omit `model` (inherit parent) and log 1 line in the Gate summary.
- **R2+ Re-Audit Cap:** Every re-audit round (`R2+` across Phase 1, Phase 3, and Phase 4), `Evidence-Only Re-Check`, and `Post-Step-3 Audit` uses:
  - `small` / `medium`: `fast`
  - `large`: `standard` (never pass explicit `pro`, `opus`, or `reasoning_effort: "high"`)
  - `inherit-parent`: `inherit` (omit model parameter)

## 2. Phase-to-Role Routing Matrix (16 Canonical v2 Keys)

Read user profile from `TSTACK_MODELS_FILE` (strict isolation if set; no fall-through) or `~/.gemini/config/tstack-models.md` -> `~/.agents/tstack-models.md` -> built-in default `medium`.

| Phase / Role Key | `small` | `medium` *(Default)* | `large` | `inherit-parent` |
| :--- | :---: | :---: | :---: | :---: |
| `phase0-main` *(Hint)* | `fast` | `fast` | `fast` | `inherit` |
| `phase1-main` *(Hint; `medium` Small spec: `standard` OK)* | `standard` | `high` | `high` | `inherit` |
| `phase2-main` *(Hint)* | `fast` | `standard` | `standard` | `inherit` |
| `phase3-main` *(Hint)* | `standard` | `standard` | `standard` | `inherit` |
| `phase4-main` *(Hint)* | `fast` | `fast` | `standard` | `inherit` |
| `builder-check` *(P1 Subagent)* | `lite` | `fast` | `standard` | `inherit` |
| `goldfish-critic` *(P1 R1 Subagent)* | `fast` | `standard` | `high` | `inherit` |
| `arena-candidate` *(P1 `--arena`)* | `fast` | `standard` | `standard` | `inherit` |
| `arena-judge` *(P1 `--arena`)* | `standard` | `high` | `high` | `inherit` |
| `task-implementer-mechanical` *(P3 `--subagent`, 1–2 files)* | `lite` | `fast` | `standard` | `inherit` |
| `task-implementer-standard` *(P3 `--subagent`, multi-file)* | `fast` | `standard` | `standard` | `inherit` |
| `task-review` *(P3 `--subagent`; +1 tier on risk)* | `lite` | `fast` | `standard` | `inherit` |
| `fix-escalation` *(P3 Rounds 4–5)* | `standard` | `high` | `high` | `inherit` |
| `final-review` *(P3 Whole-Branch)* | `fast` | `standard` | `high` | `inherit` |
| `browser-verify` *(P4 UI Subagent)* | `fast` | `fast` | `fast` | `inherit` |
| `goldfish-diff-audit` *(P4 R1 Subagent)* | `fast` | `standard` | `high` | `inherit` |

## 3. Risk Escalation & Secondary Role Fallbacks

- **Risk Escalation (`task-review`):** Escalate `task-review` by `+1` tier (`lite -> fast`, `fast -> standard`, `standard -> high`) whenever the task diff touches **auth/security**, **concurrency/locking**, or **DB schema/migration** (may consult opt-in JEV per `references/jev-routing.md` when not already deterministically matched).
- **Secondary Roles (No Separate Key):**
  - `Small` spec combined Goldfish + Builder (`phase1-req.md`) -> `goldfish-critic`
  - Claude Code mid-tier `--subagent` orchestrator (`harness-tools.md`) -> `standard` (`fast` on `small`, `inherit` on `inherit-parent`)
  - Parallel independent debugger (`test-and-debug.md`) -> `task-implementer-standard`
  - Read-only source wave (`verify-harness.md`) -> `fast` (`lite` on `small`, `inherit` on `inherit-parent`)
- **Cross-Vendor Judge (`--arena`):** When available in profile/allowlist, prefer a vendor distinct from the parent model for `arena-judge`; otherwise note `Single-vendor judge`.

## 4. Main-Session Gate Hint & AGY Zero-Token Advisory

- **Cross-Harness Gate Hint (Gate 1, Gate 2, Gate 3):** Print 1 line using `<cue>` from Section 1 (omit when budget is `inherit-parent`):
  `Next-Phase Model Hint (budget: <tier>): Phase <N+1> -> <tier> (AGY: <cue> | Claude: <cue> | Codex: <cue>)`
- **AGY Zero-Token Over-Provisioned Tip:** Handled automatically by `scripts/t-usage-core.py --hook-mode` (`systemMessage: ""`, `metadata.user_markdown`). Suppress via `TSTACK_MODEL_ADVISORY=off` or `TSTACK_USAGE_HOOK=off`. Always silent on `large`, `inherit-parent`, explicit slug overrides, `PRE`, `AUX`, `auto`, and after `SHIP_FINAL`.
