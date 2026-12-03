# Implementation Plan: t-usage CLI & AGY Usage Hook

- **Spec:** `docs/designs/t-usage-hook-spec.md`
- **Branch:** `feat/t-usage-hook`
- **Plan-Status:** READY_FOR_DEV

## Review Focus
- Zero parser drift: all CLI wrappers and AGY hook delegate to `skills/tstack/scripts/t-usage-core.py`.
- Zero ambient noise and fail-open (`{}` + exit `0`) for `hooks/agy-usage-summary` and `hooks/run-hook.cmd`.
- Accurate phase boundary attribution and non-double-counted recursive subagent aggregation.
- Strict compliance with `t-skill-check` line/byte budgets (`SKILL.md <= 80`, `help-guide.md <= 80`).

## Atomic Tasks

- [x] **Task 1: Core Python Parser (`skills/tstack/scripts/t-usage-core.py`) + CLI Wrappers (`t-usage.ps1`, `t-usage.sh`)**
  - Implement stdlib-only streaming JSONL parser supporting `agy`, `claude`, and `codex` harnesses + auto-discovery.
  - Implement phase state machine (`PRE`, `P0`..`P4`, `AUX`), boundary attribution, visit counting, recursive AGY subagent linking with cycle/duplicate guard, partial-line resilience, optional `--pricing`, and `table|json|md` outputs.
  - Implement `--hook-mode` with incremental `$PLUGIN_DATA/usage-cache/<id>.json` (fallback OS temp) `byte_offset` + `child_offsets`, `TSTACK_USAGE_HOOK=off|turn|phase`, phase-transition & `t-ship` triggers, and zero-model-token `metadata.user_markdown` JSON output.
  - Add thin cross-platform wrappers `t-usage.ps1` and `t-usage.sh`.

- [x] **Task 2: AGY `PostInvocation` Hook (`hooks/agy-usage-summary`, `hooks/run-hook.cmd`, `.antigravity-plugin/hooks.json`)**
  - Add `hooks/agy-usage-summary` bash entrypoint invoking `t-usage-core.py --hook-mode` (resolving plugin root via `PLUGIN_ROOT` or relative path), fail-open `{}` + exit `0` when Python or core script is absent or fails.
  - Update `hooks/run-hook.cmd` fallback (Windows & POSIX) to emit `{}` for `agy-usage-summary` if bash is unavailable.
  - Register `tstack-usage` `PostInvocation` (`timeout: 5`) in `.antigravity-plugin/hooks.json`.

- [x] **Task 3: Orchestrator Routing, Help Guide, Installer & Skill-Check Invariants**
  - Add `/tstack usage` route in `skills/tstack/SKILL.md` (`<= 80` lines) and command menu entry in `skills/tstack/references/help-guide.md` (`<= 80` lines).
  - Add `chmod +x` for `hooks/agy-usage-summary` in `scripts/install.sh` (verify `install.ps1` already copies `hooks/` and `skills/tstack/scripts/` recursively).
  - Update `skills/tstack/scripts/t-skill-check.ps1` and `t-skill-check.sh` to verify `hooks/agy-usage-summary` and `t-usage` scripts.

- [x] **Task 4: Deterministic Evals (`evals/run_evals.py`) & Runtime Verification**
  - Add `P0-USAGE` deterministic check in `evals/run_evals.py` verifying AC-1 through AC-8 (AGY multi-phase + duplicate-resumed subagents, partial JSONL + missing child, pricing null vs custom, hook idle/off/transition/no-repeat/fail-open, Claude & Codex fixtures, install bundle presence).
  - Run `t-skill-check.ps1`, `t-skill-check.sh`, `evals/run_evals.py --mode deterministic`, and live read-only test of `t-usage.ps1` on a real AGY transcript.
